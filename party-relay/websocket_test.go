package main

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

type client struct {
	net.Conn
	r *bufio.Reader
	t *testing.T
}

func serve(t *testing.T, s *relay) *httptest.Server {
	ts := httptest.NewServer(s.routes())
	t.Cleanup(ts.Close)
	return ts
}

func dial(t *testing.T, ts *httptest.Server, status int) *client {
	c, err := net.DialTimeout("tcp", ts.Listener.Addr().String(), 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	c.SetDeadline(time.Now().Add(10 * time.Second))
	fmt.Fprint(c, "GET /ws HTTP/1.1\r\nHost: party.retrine.app\r\nConnection: keep-alive, Upgrade\r\n"+
		"Upgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n")
	r := bufio.NewReader(c)
	res, err := http.ReadResponse(r, nil)
	if err != nil {
		t.Fatal(err)
	}
	if res.StatusCode != status || status == 101 && res.Header.Get("Sec-WebSocket-Accept") != "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=" {
		t.Fatalf("unexpected handshake: %d", res.StatusCode)
	}
	return &client{c, r, t}
}

func masked(op byte, data string) []byte {
	b := []byte{op}
	if len(data) < 126 {
		b = append(b, 128|byte(len(data)))
	} else {
		b = binary.BigEndian.AppendUint16(append(b, 254), uint16(len(data)))
	}
	mask := []byte{1, 2, 3, 4}
	b = append(b, mask...)
	for i := 0; i < len(data); i++ {
		b = append(b, data[i]^mask[i%4])
	}
	return b
}

func (c *client) write(data []byte) {
	c.t.Helper()
	if _, err := c.Write(data); err != nil {
		c.t.Fatal(err)
	}
}

func (c *client) send(v object) {
	c.t.Helper()
	b, err := json.Marshal(v)
	if err != nil {
		c.t.Fatal(err)
	}
	c.write(masked(0x81, string(b)))
}

func (c *client) frame(op byte) []byte {
	c.t.Helper()
	read := func(n int) []byte {
		b := make([]byte, n)
		if _, err := io.ReadFull(c.r, b); err != nil {
			c.t.Fatal(err)
		}
		return b
	}
	h := read(2)
	if h[0] != op || h[1] >= 127 {
		c.t.Fatalf("unexpected frame header %x", h)
	}
	n := int(h[1])
	if n == 126 {
		n = int(binary.BigEndian.Uint16(read(2)))
	}
	return read(n)
}

func (c *client) receive(kind string) object {
	c.t.Helper()
	var v object
	if err := json.Unmarshal(c.frame(0x81), &v); err != nil {
		c.t.Fatal(err)
	}
	if v["type"] != kind {
		c.t.Fatalf("want %s, got %v (%v)", kind, v["type"], v["code"])
	}
	return v
}

func (c *client) failure(code string) {
	c.t.Helper()
	if got := c.receive("error")["code"]; got != code {
		c.t.Fatalf("want %s, got %v", code, got)
	}
}

func TestFragmentedPingAndClose(t *testing.T) {
	s := newRelay()
	s.now = func() time.Time { return time.UnixMilli(123456) }
	c := dial(t, serve(t, s), 101)
	msg := `{"type":"ping","seq":1,"clientTimeMs":456}`
	c.write(masked(1, msg[:5]))
	c.write(masked(9|128, "abc"))
	if string(c.frame(0x8a)) != "abc" {
		t.Fatal("wrong control pong")
	}
	c.write(masked(0x80, msg[5:]+strings.Repeat(" ", 2048-len(msg))))
	v := c.receive("pong")
	if v["seq"] != 1.0 || v["serverTimeMs"] != 123456.0 || v["clientTimeMs"] != 456.0 {
		t.Fatal("wrong RTT echo")
	}
	c.write(masked(0x88, "\x03\xe8bye"))
	if string(c.frame(0x88)) != "\x03\xe8bye" {
		t.Fatal("wrong close reply")
	}
}

func TestFrameRejections(t *testing.T) {
	ts := serve(t, newRelay())
	for _, tc := range []struct {
		name string
		wire []byte
		code uint16
	}{
		{"unmasked", []byte{0x81, 0}, 1002},
		{"reserved", masked(0xc1, ""), 1002},
		{"orphan continuation", masked(0x80, ""), 1002},
		{"nested text", append(masked(1, ""), masked(0x81, "")...), 1002},
		{"fragmented ping", masked(9, ""), 1002},
		{"long control", masked(0x89, strings.Repeat("a", 126)), 1002},
		{"invalid close", masked(0x88, "\x03\xed"), 1002},
		{"invalid reason", masked(0x88, "\x03\xe8\xff"), 1007},
		{"invalid text", masked(0x81, "\xff"), 1007},
		{"binary", masked(0x82, ""), 1003},
		{"nonminimal", []byte{0x81, 254, 0, 1}, 1002},
		{"oversize header", []byte{0x81, 254, 8, 1}, 1009},
		{"64-bit size", []byte{0x81, 255, 0, 0, 0, 0, 0, 1, 0, 0}, 1009},
		{"fragment overflow", append(masked(1, strings.Repeat("a", 2048)), 0x80, 129), 1009},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := dial(t, ts, 101)
			c.write(tc.wire)
			if tc.code == 1009 {
				c.failure("message_too_large")
			}
			if !bytes.Equal(c.frame(0x88), binary.BigEndian.AppendUint16(nil, tc.code)) {
				t.Fatalf("expected close %d", tc.code)
			}
		})
	}
}

func TestUpgradeAndConnectionLimit(t *testing.T) {
	s := newRelay()
	s.maxConnections = 1
	ts := serve(t, s)
	res, err := http.Get(ts.URL + "/ws")
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	if res.StatusCode != 400 {
		t.Fatal("plain GET accepted")
	}
	dial(t, ts, 101)
	dial(t, ts, 429)
}
