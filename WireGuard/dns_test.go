package main

import (
	"context"
	"errors"
	"io"
	"net"
	"net/netip"
	"slices"
	"testing"
	"testing/synctest"
	"time"

	"golang.org/x/net/dns/dnsmessage"
)

type familyReply struct {
	ip    string
	delay time.Duration
	code  dnsmessage.RCode
}

func dnsFixture(t *testing.T, v4, v6 familyReply) *Engine {
	// Let canceled DNS lanes and their pipe servers drain while t is still live.
	t.Cleanup(synctest.Wait)
	return &Engine{
		hasV4: true, hasV6: true,
		dnsServers: []netip.Addr{netip.MustParseAddr("10.0.0.1")},
		stack: fixtureStack{dial: func(ctx context.Context, dst string) (net.Conn, error) {
			if dst != "10.0.0.1:53" {
				return nil, errors.New("unexpected DNS destination")
			}
			client, server := net.Pipe()
			go func() {
				defer server.Close()
				buf := make([]byte, 512)
				n, err := server.Read(buf)
				if err != nil {
					if err == io.EOF && ctx.Err() != nil {
						return
					}
					t.Error(err)
					return
				}
				var msg dnsmessage.Message
				if err := msg.Unpack(buf[:n]); err != nil {
					t.Error(err)
					return
				}
				q := msg.Questions[0]
				reply := v4
				if q.Type == dnsmessage.TypeAAAA {
					reply = v6
				}
				select {
				case <-ctx.Done():
					return
				case <-time.After(reply.delay):
				}
				msg.Response, msg.RCode = true, reply.code
				if reply.ip != "" {
					ip := netip.MustParseAddr(reply.ip)
					rr := dnsmessage.Resource{Header: dnsmessage.ResourceHeader{Name: q.Name, Class: q.Class}}
					if ip.Is4() {
						rr.Body = &dnsmessage.AResource{A: ip.As4()}
					} else {
						rr.Body = &dnsmessage.AAAAResource{AAAA: ip.As16()}
					}
					msg.Answers = []dnsmessage.Resource{rr}
				}
				wire, err := msg.Pack()
				if err != nil {
					t.Error(err)
					return
				}
				if _, err := server.Write(wire); err != nil {
					t.Error(err)
				}
			}()
			return client, nil
		}},
	}
}

func TestDNSFamilyGrace(t *testing.T) {
	const a, aaaa = "1.1.1.1", "2606:4700:4700::1111"
	stall := familyReply{delay: time.Minute}
	late := familyReply{ip: a, delay: time.Second}
	for _, tc := range []struct {
		name   string
		v4, v6 familyReply
		want   []string
	}{
		{"stalled AAAA", familyReply{ip: a}, stall, []string{a}},
		{"stalled A", stall, familyReply{ip: aaaa}, []string{aaaa}},
		{"IPv6 first", familyReply{ip: a}, familyReply{ip: aaaa, delay: 25 * time.Millisecond}, []string{aaaa, a}},
		{"NODATA", late, familyReply{}, []string{a}},
		{"NXDOMAIN", late, familyReply{code: dnsmessage.RCodeNameError}, []string{a}},
		{"SERVFAIL", late, familyReply{code: dnsmessage.RCodeServerFailure}, []string{a}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				e := dnsFixture(t, tc.v4, tc.v6)
				start := time.Now()
				got, err := e.Resolve("fixture.test", 15*time.Second)
				if err != nil || !slices.Equal(got, tc.want) {
					t.Fatalf("got %v, %v; want %v", got, err, tc.want)
				}
				if tc.v4 == stall || tc.v6 == stall {
					synctest.Wait()
					if elapsed := time.Since(start); elapsed < 50*time.Millisecond || elapsed > 300*time.Millisecond {
						t.Fatalf("stalled family held lookup for %v", elapsed)
					}
				}
			})
		})
	}
}

func TestDNSMixedAnswerWithinGrace(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		e := dnsFixture(t, familyReply{ip: "1.1.1.1"}, familyReply{ip: "::1", delay: 25 * time.Millisecond})
		if _, err := e.destinationAddresses(t.Context(), "fixture.test"); !errors.Is(err, errDestination) {
			t.Fatalf("mixed answer: %v", err)
		}
	})
}

func TestDNSDeadlinePreservesNotFound(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		e := dnsFixture(t, familyReply{code: dnsmessage.RCodeNameError}, familyReply{delay: time.Minute})
		var dnsErr *net.DNSError
		if _, err := e.Resolve("fixture.test", 8*time.Second); !errors.As(err, &dnsErr) || !dnsErr.IsNotFound {
			t.Fatalf("deadline discarded NXDOMAIN: %v", err)
		}
	})
}

func TestDNSDeadlineDuringGrace(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		e := dnsFixture(t, familyReply{ip: "1.1.1.1"}, familyReply{delay: time.Minute})
		start := time.Now()
		got, err := e.Resolve("fixture.test", 25*time.Millisecond)
		if err != nil || !slices.Equal(got, []string{"1.1.1.1"}) || time.Since(start) != 25*time.Millisecond {
			t.Fatalf("deadline during grace: %v, %v after %v", got, err, time.Since(start))
		}
	})
}

func TestDNSDeadlineWithoutResults(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		stall := familyReply{delay: time.Minute}
		e := dnsFixture(t, stall, stall)
		if _, err := e.Resolve("fixture.test", time.Second); !errors.Is(err, context.DeadlineExceeded) {
			t.Fatalf("expected deadline without results, got %v", err)
		}
	})
}

func TestDNSCancelDuringGrace(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		e := dnsFixture(t, familyReply{ip: "1.1.1.1"}, familyReply{delay: time.Minute})
		ctx, cancel := context.WithCancel(context.Background())
		start := time.Now()
		time.AfterFunc(25*time.Millisecond, cancel)
		got, err := e.lookupHostContext(ctx, "fixture.test")
		if !errors.Is(err, context.Canceled) || len(got) != 0 || time.Since(start) != 25*time.Millisecond {
			t.Fatalf("canceled lookup: %v, %v after %v", got, err, time.Since(start))
		}
	})
}

func TestDNSNoAnswers(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		e := dnsFixture(t, familyReply{}, familyReply{code: dnsmessage.RCodeNameError})
		var dnsErr *net.DNSError
		if _, err := e.Resolve("fixture.test", time.Second); !errors.As(err, &dnsErr) || !dnsErr.IsNotFound {
			t.Fatalf("expected not found, got %v", err)
		}
	})
}

func TestDNSSingleFamily(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		e := dnsFixture(t, familyReply{ip: "1.1.1.1"}, familyReply{delay: time.Minute})
		e.hasV6 = false
		start := time.Now()
		got, err := e.Resolve("fixture.test", time.Second)
		if err != nil || !slices.Equal(got, []string{"1.1.1.1"}) || time.Since(start) != 0 {
			t.Fatalf("single family: %v, %v after %v", got, err, time.Since(start))
		}
	})
}
