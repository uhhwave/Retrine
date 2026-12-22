package main

import (
	"context"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/netip"
	"strings"
	"time"

	"golang.org/x/net/dns/dnsmessage"
)

const dnsAttemptTimeout = 5 * time.Second
const dnsFamilyGrace = 200 * time.Millisecond

var (
	errDNSNoSuchHost    = errors.New("no such host")
	errDNSBadMessage    = errors.New("invalid DNS message")
	errDNSServerFailure = errors.New("server misbehaving")
	errDNSNoAnswer      = errors.New("no answer from DNS server")
)

func (e *Engine) lookupHostContext(ctx context.Context, host string) ([]string, error) {
	if len(e.dnsServers) == 0 {
		return e.stack.LookupContextHost(ctx, host)
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if host == "" || (!e.hasV4 && !e.hasV6) {
		return nil, &net.DNSError{Err: errDNSNoSuchHost.Error(), Name: host, IsNotFound: true}
	}
	zlen := len(host)
	if zidx := strings.IndexByte(host, '%'); zidx != -1 {
		zlen = zidx
	}
	if ip, err := netip.ParseAddr(host[:zlen]); err == nil {
		return []string{ip.String()}, nil
	}
	fqdn := strings.TrimSuffix(host, ".") + "."
	if !isHostname(strings.TrimSuffix(fqdn, ".")) {
		return nil, &net.DNSError{Err: errDNSNoSuchHost.Error(), Name: host, IsNotFound: true}
	}

	type laneResult struct {
		addrs []netip.Addr
		err   error
	}
	lanes := 0
	if e.hasV4 {
		lanes++
	}
	if e.hasV6 {
		lanes++
	}
	queryCtx, cancel := context.WithCancel(ctx)
	defer cancel()
	ch := make(chan laneResult, lanes)
	if e.hasV4 {
		go func() {
			addrs, err := e.queryDNS(queryCtx, host, fqdn, dnsmessage.TypeA)
			ch <- laneResult{addrs: addrs, err: err}
		}()
	}
	if e.hasV6 {
		go func() {
			addrs, err := e.queryDNS(queryCtx, host, fqdn, dnsmessage.TypeAAAA)
			ch <- laneResult{addrs: addrs, err: err}
		}()
	}

	var addrsV4, addrsV6 []netip.Addr
	var lastErr error
	var grace <-chan time.Time
collect:
	for remaining := lanes; remaining > 0; remaining-- {
		var res laneResult
		select {
		case <-ctx.Done():
			break collect
		case res = <-ch:
		case <-grace:
			// Include a response already buffered when the timer won the select.
			select {
			case res = <-ch:
			default:
				break collect
			}
		}
		if res.err != nil {
			if errors.Is(res.err, context.Canceled) {
				lastErr = res.err
			} else if lastErr == nil {
				lastErr = res.err
			}
			continue
		}
		if len(res.addrs) > 0 && remaining > 1 {
			grace = time.After(dnsFamilyGrace)
		}
		for _, a := range res.addrs {
			if a.Is4() {
				addrsV4 = append(addrsV4, a)
			} else {
				addrsV6 = append(addrsV6, a)
			}
		}
	}
	if err := ctx.Err(); errors.Is(err, context.Canceled) {
		return nil, err
	}
	var addrs []netip.Addr
	if e.hasV6 {
		addrs = append(addrsV6, addrsV4...)
	} else {
		addrs = append(addrsV4, addrsV6...)
	}
	if len(addrs) == 0 {
		if lastErr != nil {
			return nil, lastErr
		}
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		return nil, &net.DNSError{Err: errDNSNoSuchHost.Error(), Name: host, IsNotFound: true}
	}
	out := make([]string, 0, len(addrs))
	for _, a := range addrs {
		out = append(out, a.String())
	}
	return out, nil
}

func (e *Engine) queryDNS(ctx context.Context, host, fqdn string, qtype dnsmessage.Type) ([]netip.Addr, error) {
	name, err := dnsmessage.NewName(fqdn)
	if err != nil {
		return nil, &net.DNSError{Err: errDNSBadMessage.Error(), Name: host}
	}
	q := dnsmessage.Question{Name: name, Type: qtype, Class: dnsmessage.ClassINET}

	var lastErr error
	for attempt := 0; attempt < 2; attempt++ {
		for _, server := range e.dnsServers {
			if err := ctx.Err(); err != nil {
				return nil, err
			}
			addrs, notFound, err := e.exchangeDNS(ctx, server, host, q)
			if err == nil {
				return addrs, nil
			}
			if errors.Is(err, context.Canceled) || errors.Is(ctx.Err(), context.Canceled) {
				return nil, context.Canceled
			}
			if notFound {
				return nil, err
			}
			lastErr = err
		}
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return nil, lastErr
}

func (e *Engine) exchangeDNS(ctx context.Context, server netip.Addr, host string, q dnsmessage.Question) ([]netip.Addr, bool, error) {
	var idBuf [2]byte
	if _, err := rand.Read(idBuf[:]); err != nil {
		return nil, false, err
	}
	id := binary.LittleEndian.Uint16(idBuf[:])
	b := dnsmessage.NewBuilder(make([]byte, 2, 514), dnsmessage.Header{ID: id, RecursionDesired: true})
	b.EnableCompression()
	if err := b.StartQuestions(); err != nil {
		return nil, false, err
	}
	if err := b.Question(q); err != nil {
		return nil, false, err
	}
	tcpReq, err := b.Finish()
	if err != nil {
		return nil, false, err
	}
	udpReq := tcpReq[2:]
	reqLen := len(udpReq)
	tcpReq[0] = byte(reqLen >> 8)
	tcpReq[1] = byte(reqLen)

	serverAddr := net.JoinHostPort(server.String(), "53")
	for _, useUDP := range []bool{true, false} {
		if err := ctx.Err(); err != nil {
			return nil, false, err
		}
		exCtx, cancel := context.WithTimeout(ctx, dnsAttemptTimeout)
		network := "udp"
		if !useUDP {
			network = "tcp"
		}
		c, err := e.stack.DialContext(exCtx, network, serverAddr)
		if err != nil {
			cancel()
			if ctx.Err() != nil {
				return nil, false, ctx.Err()
			}
			return nil, false, &net.DNSError{Err: err.Error(), Name: host, Server: server.String()}
		}
		// Use one timer: a separate socket deadline can fire before ctx.Err() is set.
		// Closing also unblocks gVisor reads on pause or cancellation.
		stopClose := context.AfterFunc(exCtx, func() { c.Close() })
		var p dnsmessage.Parser
		var hdr dnsmessage.Header
		if useUDP {
			p, hdr, err = dnsUDPRoundTrip(c, id, q, udpReq)
		} else {
			p, hdr, err = dnsTCPRoundTrip(c, id, q, tcpReq)
		}
		stopClose()
		c.Close()
		exErr := exCtx.Err()
		cancel()
		if err != nil {
			if errors.Is(ctx.Err(), context.Canceled) {
				return nil, false, context.Canceled
			}
			dnsErr := &net.DNSError{Err: err.Error(), Name: host, Server: server.String()}
			if errors.Is(exErr, context.DeadlineExceeded) {
				dnsErr.IsTimeout = true
			} else if ne, ok := err.(net.Error); ok && ne.Timeout() {
				dnsErr.IsTimeout = true
			}
			return nil, false, dnsErr
		}
		if err := p.SkipQuestion(); err != dnsmessage.ErrSectionDone {
			return nil, false, &net.DNSError{Err: errDNSBadMessage.Error(), Name: host, Server: server.String()}
		}
		if hdr.Truncated {
			continue
		}
		if hdr.RCode == dnsmessage.RCodeNameError {
			return nil, true, &net.DNSError{Err: errDNSNoSuchHost.Error(), Name: host, Server: server.String(), IsNotFound: true}
		}
		if hdr.RCode != dnsmessage.RCodeSuccess {
			return nil, false, &net.DNSError{Err: errDNSServerFailure.Error(), Name: host, Server: server.String()}
		}
		var addrs []netip.Addr
		for {
			ah, err := p.AnswerHeader()
			if err == dnsmessage.ErrSectionDone {
				break
			}
			if err != nil {
				return nil, false, &net.DNSError{Err: errDNSBadMessage.Error(), Name: host, Server: server.String()}
			}
			switch ah.Type {
			case dnsmessage.TypeA:
				a, err := p.AResource()
				if err != nil {
					return nil, false, &net.DNSError{Err: errDNSBadMessage.Error(), Name: host, Server: server.String()}
				}
				if q.Type == dnsmessage.TypeA {
					addrs = append(addrs, netip.AddrFrom4(a.A))
				}
			case dnsmessage.TypeAAAA:
				aaaa, err := p.AAAAResource()
				if err != nil {
					return nil, false, &net.DNSError{Err: errDNSBadMessage.Error(), Name: host, Server: server.String()}
				}
				if q.Type == dnsmessage.TypeAAAA {
					addrs = append(addrs, netip.AddrFrom16(aaaa.AAAA))
				}
			default:
				if err := p.SkipAnswer(); err != nil {
					return nil, false, &net.DNSError{Err: errDNSBadMessage.Error(), Name: host, Server: server.String()}
				}
			}
		}
		if len(addrs) == 0 {
			return nil, true, &net.DNSError{Err: errDNSNoSuchHost.Error(), Name: host, Server: server.String(), IsNotFound: true}
		}
		return addrs, false, nil
	}
	return nil, false, &net.DNSError{Err: errDNSNoAnswer.Error(), Name: host, Server: server.String()}
}

func dnsResponseMatches(id uint16, req dnsmessage.Question, hdr dnsmessage.Header, resp dnsmessage.Question) bool {
	if !hdr.Response || hdr.ID != id || req.Type != resp.Type || req.Class != resp.Class {
		return false
	}
	return strings.EqualFold(req.Name.String(), resp.Name.String())
}

func dnsUDPRoundTrip(c net.Conn, id uint16, q dnsmessage.Question, req []byte) (dnsmessage.Parser, dnsmessage.Header, error) {
	if _, err := c.Write(req); err != nil {
		return dnsmessage.Parser{}, dnsmessage.Header{}, err
	}
	buf := make([]byte, 1232)
	for {
		n, err := c.Read(buf)
		if err != nil {
			return dnsmessage.Parser{}, dnsmessage.Header{}, err
		}
		var p dnsmessage.Parser
		hdr, err := p.Start(buf[:n])
		if err != nil {
			continue
		}
		respQ, err := p.Question()
		if err != nil || !dnsResponseMatches(id, q, hdr, respQ) {
			continue
		}
		return p, hdr, nil
	}
}

func dnsTCPRoundTrip(c net.Conn, id uint16, q dnsmessage.Question, req []byte) (dnsmessage.Parser, dnsmessage.Header, error) {
	if _, err := c.Write(req); err != nil {
		return dnsmessage.Parser{}, dnsmessage.Header{}, err
	}
	buf := make([]byte, 1280)
	if _, err := io.ReadFull(c, buf[:2]); err != nil {
		return dnsmessage.Parser{}, dnsmessage.Header{}, err
	}
	msgLen := int(buf[0])<<8 | int(buf[1])
	if msgLen > len(buf) {
		buf = make([]byte, msgLen)
	}
	n, err := io.ReadFull(c, buf[:msgLen])
	if err != nil {
		return dnsmessage.Parser{}, dnsmessage.Header{}, err
	}
	var p dnsmessage.Parser
	hdr, err := p.Start(buf[:n])
	if err != nil {
		return dnsmessage.Parser{}, dnsmessage.Header{}, errDNSBadMessage
	}
	respQ, err := p.Question()
	if err != nil || !dnsResponseMatches(id, q, hdr, respQ) {
		return dnsmessage.Parser{}, dnsmessage.Header{}, errDNSBadMessage
	}
	return p, hdr, nil
}
