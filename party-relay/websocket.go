package main

import (
	"bufio"
	"crypto/sha1"
	"encoding/base64"
	"encoding/binary"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"
)

const maxMessage = 2048

type frame struct {
	op   byte
	data []byte
}

func headerHas(h http.Header, key, token string) bool {
	for _, value := range h.Values(key) {
		for _, part := range strings.Split(value, ",") {
			if strings.EqualFold(strings.TrimSpace(part), token) {
				return true
			}
		}
	}
	return false
}

func (s *relay) upgrade(w http.ResponseWriter, r *http.Request) {
	key := r.Header.Get("Sec-WebSocket-Key")
	raw, err := base64.StdEncoding.Strict().DecodeString(key)
	if r.Method != "GET" || r.Proto != "HTTP/1.1" || r.ContentLength != 0 ||
		!headerHas(r.Header, "Connection", "upgrade") || !headerHas(r.Header, "Upgrade", "websocket") ||
		len(r.Header.Values("Sec-WebSocket-Key")) != 1 || err != nil || len(raw) != 16 {
		http.Error(w, "invalid upgrade", 400)
		return
	}
	if r.Header.Get("Sec-WebSocket-Version") != "13" || len(r.Header.Values("Sec-WebSocket-Version")) != 1 {
		w.Header().Set("Sec-WebSocket-Version", "13")
		http.Error(w, "unsupported version", 426)
		return
	}
	ip := s.address(r)
	s.mu.Lock()
	ok := s.connections < s.maxConnections && s.allowIP(ip, s.now())
	if ok {
		s.connections++
	}
	s.mu.Unlock()
	if !ok {
		http.Error(w, "busy", 429)
		return
	}
	defer func() {
		s.mu.Lock()
		s.connections--
		s.mu.Unlock()
	}()
	conn, rw, err := http.NewResponseController(w).Hijack()
	if err != nil {
		return
	}
	defer conn.Close()
	accept := sha1.Sum([]byte(key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"))
	conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
	rw.WriteString("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " +
		base64.StdEncoding.EncodeToString(accept[:]) + "\r\n\r\n")
	if rw.Flush() != nil {
		return
	}
	p := &peer{ip: ip, out: make(chan frame, 64)}
	done := make(chan struct{})
	go func() {
		defer close(done)
		defer conn.Close()
		writeFrames(conn, rw.Writer, p.out)
	}()
	s.readMessages(p, conn, rw.Reader)
	s.mu.Lock()
	s.disconnect(p)
	close(p.out)
	s.mu.Unlock()
	<-done
}

func (s *relay) disconnect(p *peer) {
	if p.member != nil {
		p.member.disconnected = s.now()
		p.member.peer = nil
		p.member = nil
	}
}

func writeFrames(c net.Conn, w *bufio.Writer, out <-chan frame) {
	heartbeat := time.NewTicker(25 * time.Second)
	defer heartbeat.Stop()
	for {
		var f frame
		select {
		case v, ok := <-out:
			if !ok {
				return
			}
			f = v
		case <-heartbeat.C:
			f.op = 9
		}
		c.SetWriteDeadline(time.Now().Add(5 * time.Second))
		w.WriteByte(0x80 | f.op)
		n := len(f.data)
		if n < 126 {
			w.WriteByte(byte(n))
		} else {
			w.Write([]byte{126, byte(n >> 8), byte(n)})
		}
		w.Write(f.data)
		if w.Flush() != nil || f.op == 8 {
			return
		}
	}
}

func closePayload(code uint16) []byte {
	return binary.BigEndian.AppendUint16(nil, code)
}

func validClose(code uint16) bool {
	return code >= 3000 && code <= 4999 ||
		code >= 1000 && code <= 1014 && code != 1004 && code != 1005 && code != 1006
}

// Read directly into the remaining message space; control frames never consume it.
func readFrame(r io.Reader, dst []byte, fragmented bool) (frame, uint16, error) {
	var h [8]byte
	if _, err := io.ReadFull(r, h[:2]); err != nil {
		return frame{}, 0, err
	}
	op := h[0] & 15
	final := h[0]&128 != 0
	n := uint64(h[1] & 127)
	if h[0]&0x70 != 0 || h[1]&128 == 0 || op > 10 || op >= 3 && op <= 7 ||
		op == 0 && !fragmented || (op == 1 || op == 2) && fragmented ||
		op >= 8 && (!final || n > 125) {
		return frame{}, 1002, nil
	}
	switch n {
	case 126:
		if _, err := io.ReadFull(r, h[:2]); err != nil {
			return frame{}, 0, err
		}
		n = uint64(binary.BigEndian.Uint16(h[:2]))
		if n < 126 {
			return frame{}, 1002, nil
		}
	case 127:
		if _, err := io.ReadFull(r, h[:]); err != nil {
			return frame{}, 0, err
		}
		n = binary.BigEndian.Uint64(h[:])
		if n <= 65535 || n>>63 != 0 {
			return frame{}, 1002, nil
		}
	}
	if op >= 8 {
		dst = make([]byte, n)
	} else if n > uint64(len(dst)) {
		return frame{}, 1009, nil
	} else if op == 2 {
		return frame{}, 1003, nil
	}
	if _, err := io.ReadFull(r, h[:4]); err != nil {
		return frame{}, 0, err
	}
	data := dst[:n]
	if _, err := io.ReadFull(r, data); err != nil {
		return frame{}, 0, err
	}
	for i := range data {
		data[i] ^= h[i%4]
	}
	if op == 8 {
		if n == 1 || n >= 2 && !validClose(binary.BigEndian.Uint16(data)) {
			return frame{}, 1002, nil
		}
		if n >= 2 && !utf8.Valid(data[2:]) {
			return frame{}, 1007, nil
		}
	}
	if !final {
		op = 0
	} else if op == 0 {
		op = 1
	}
	return frame{op, data}, 0, nil
}

func (s *relay) readMessages(p *peer, c net.Conn, r io.Reader) {
	var buf [maxMessage]byte
	var used int
	var fragmented bool
	var frames bucket
	for {
		c.SetReadDeadline(time.Now().Add(75 * time.Second))
		f, code, err := readFrame(r, buf[used:], fragmented)
		if err != nil {
			return
		}
		if code == 0 && !frames.take(s.now(), 64, 128) {
			code = 1008
		}
		if code != 0 {
			s.mu.Lock()
			if code == 1009 {
				p.fail("message_too_large")
			}
			p.send(frame{8, closePayload(code)})
			s.mu.Unlock()
			return
		}
		if f.op == 0 {
			used += len(f.data)
			fragmented = true
			continue
		}
		s.mu.Lock()
		switch f.op {
		case 8:
			s.disconnect(p)
			p.send(f)
		case 9:
			p.send(frame{10, f.data})
		case 1:
			data := buf[:used+len(f.data)]
			if !utf8.Valid(data) {
				p.send(frame{8, closePayload(1007)})
			} else if !p.messages.take(s.now(), 5, 5) {
				p.fail("rate_limited")
			} else {
				s.handle(p, data)
			}
			used, fragmented = 0, false
		}
		closed := p.closed
		s.mu.Unlock()
		if closed {
			return
		}
	}
}
