package main

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func frozen() (*relay, func(time.Duration)) {
	s := newRelay()
	var clock atomic.Int64
	s.now = func() time.Time { return time.UnixMilli(clock.Load()) }
	return s, func(d time.Duration) { clock.Add(d.Milliseconds()) }
}

func create(c *client) object {
	c.send(object{"type":"create", "nickname":"  가나다  "})
	return c.receive("welcome")
}

func auth(kind string, welcome object) object {
	return object{"type":kind, "roomToken":welcome["roomToken"], "memberToken":welcome["memberToken"]}
}

const uri = "spotify:track:1234567890abcdefghijAB"

func syncMessage(w object) object {
	return object{
		"type":"sync", "roomToken":w["roomToken"], "memberToken":w["memberToken"],
		"seq":42, "trackUri":uri, "trackTitle":"T\nitle", "artistName":"Art\tist",
		"trackState":"playable", "positionMs":61200, "durationMs":210000,
		"isPlaying":true, "playbackRate":1.0, "sentAtMs":123456,
	}
}

func TestHostAuthorityAndLifecycle(t *testing.T) {
	s, advance := frozen()
	ts := serve(t, s)
	h := dial(t, ts, 101)
	w := create(h)
	for key, pattern := range map[string]string{
		"roomToken":`^[a-f0-9]{32}$`, "memberToken":`^[a-f0-9]{32}$`, "memberId":`^[a-f0-9]{16}$`,
		"roomCode":`^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$`,
	} {
		if !regexp.MustCompile(pattern).MatchString(w[key].(string)) {
			t.Fatalf("wrong %s format", key)
		}
	}
	if w["role"] != "host" || w["maxMembers"] != 32.0 || w["playback"] != nil ||
		w["roomToken"] == w["memberToken"] || w["members"].([]any)[0].(map[string]any)["nickname"] != "가나다" {
		t.Fatal("invalid creator welcome")
	}
	g := dial(t, ts, 101)
	code := strings.ReplaceAll(strings.ToLower(w["roomCode"].(string)), "-", "")
	g.send(object{"type":"join", "code":code, "nickname":"listener", "role":"host"})
	gw := g.receive("welcome")
	if gw["role"] != "guest" || gw["memberToken"] == w["memberToken"] || gw["roomToken"] != w["roomToken"] {
		t.Fatal("wrong guest identity")
	}
	for _, entry := range h.receive("members")["members"].([]any) {
		if len(entry.(map[string]any)) != 3 {
			t.Fatal("unexpected roster fields")
		}
	}
	g.send(syncMessage(gw))
	g.failure("unauthorized")
	g.send(syncMessage(w))
	g.failure("unauthorized")
	bad := auth("leave", gw)
	bad["roomToken"] = "wrong"
	g.send(bad)
	g.failure("unauthorized")
	advance(time.Second)
	h.send(syncMessage(w))
	h.receive("state")
	state := g.receive("state")
	v := state["playback"].(map[string]any)
	if len(v) != 11 || v["serverTimeMs"] != 1000.0 || state["serverTimeMs"] != 1000.0 ||
		v["trackUri"] != uri || v["artistName"] != "Artist" || v["trackTitle"] != "Title" ||
		v["seq"] != 42.0 || state["roomToken"] != nil || state["memberToken"] != nil {
		t.Fatal("incorrect snapshot")
	}
	next := dial(t, ts, 101)
	bad = auth("resume", w)
	bad["memberToken"] = "wrong"
	next.send(bad)
	next.failure("unauthorized")
	advance(time.Second)
	next.send(auth("resume", w))
	resumed := next.receive("welcome")
	if resumed["role"] != "host" || resumed["memberId"] != w["memberId"] ||
		resumed["playback"].(map[string]any)["serverTimeMs"] != 1000.0 {
		t.Fatal("resume lost host or snapshot")
	}
	h.frame(0x88)
	next.send(syncMessage(w))
	next.failure("invalid_message")
	g.send(auth("leave", gw))
	if len(next.receive("members")["members"].([]any)) != 1 {
		t.Fatal("guest still present")
	}
	g.send(auth("resume", gw))
	g.failure("unauthorized")
	g.send(object{"type":"join", "roomToken":w["roomToken"], "nickname":"again"})
	g.receive("welcome")
	next.receive("members")
	next.send(auth("leave", resumed))
	if g.receive("closed")["reason"] != "host_left" {
		t.Fatal("host leave did not close room")
	}
}

func TestSyncValidation(t *testing.T) {
	s, advance := frozen()
	h := dial(t, serve(t, s), 101)
	w := create(h)
	for _, tc := range []struct{
		field string
		value any
	}{
		{"positionMs",-1}, {"durationMs",-1}, {"seq",-1}, {"sentAtMs",-1},
		{"playbackRate",-1}, {"playbackRate","NaN"}, {"trackState","unknown"},
		{"trackTitle",strings.Repeat("x",257)}, {"artistName",strings.Repeat("x",257)},
	} {
		advance(time.Second)
		q := syncMessage(w)
		q[tc.field] = tc.value
		h.send(q)
		h.failure("invalid_message")
	}
	for _, field := range []string{"seq","trackUri","trackState","trackTitle","artistName","positionMs","durationMs","isPlaying","playbackRate","sentAtMs"} {
		advance(time.Second)
		q := syncMessage(w)
		delete(q, field)
		h.send(q)
		h.failure("invalid_message")
	}
	for _, bad := range []string{"", "spotify:local:path", "spotify:ad:123", "file:///track", uri+"x", uri[:len(uri)-1], uri[:len(uri)-1]+"!"} {
		advance(time.Second)
		q := syncMessage(w)
		q["trackUri"] = bad
		h.send(q)
		h.failure("invalid_uri")
	}
	for i, state := range []string{"local_excluded","ad","unavailable","idle"} {
		advance(time.Second)
		q := syncMessage(w)
		q["seq"], q["trackState"] = i, state
		h.send(q)
		h.failure("invalid_uri")
		q["trackUri"] = ""
		h.send(q)
		if h.receive("state")["playback"].(map[string]any)["trackState"] != state {
			t.Fatal("wrong state")
		}
	}
}

func TestNicknameAndRoomLimits(t *testing.T) {
	s, advance := frozen()
	s.maxRooms = 1
	ts := serve(t, s)
	h := dial(t, ts, 101)
	for _, name := range []string{"   ", "bad\x00name", strings.Repeat("a",25), strings.Repeat("한",22)} {
		h.send(object{"type":"create", "nickname":name})
		h.failure("invalid_message")
	}
	advance(time.Second)
	for _, n := range []int{15,33} {
		h.send(object{"type":"create", "nickname":"h", "maxMembers":n})
		h.failure("invalid_message")
	}
	h.send(object{"type":"create", "nickname":strings.Repeat("a",24), "maxMembers":16})
	w := h.receive("welcome")
	c := dial(t, ts, 101)
	c.send(object{"type":"create", "nickname":"h"})
	c.failure("rate_limited")
	c.send(object{"type":"join", "code":w["roomCode"], "roomToken":"wrong", "nickname":"g"})
	c.failure("room_not_found")
	for range 15 {
		g := dial(t, ts, 101)
		g.send(object{"type":"join", "code":w["roomCode"], "roomToken":w["roomToken"], "nickname":"g"})
		g.receive("welcome")
	}
	c.send(object{"type":"join", "roomToken":w["roomToken"], "nickname":"extra"})
	c.failure("room_full")
}

func TestIdleExpirationAndHealth(t *testing.T) {
	s, advance := frozen()
	ts := serve(t, s)
	c := dial(t, ts, 101)
	create(c)
	health := func(expect float64) {
		res, err := http.Get(ts.URL+"/healthz")
		if err != nil {
			t.Fatal(err)
		}
		defer res.Body.Close()
		b, err := io.ReadAll(res.Body)
		var v object
		if err != nil || json.Unmarshal(b,&v) != nil || len(v) != 2 || v["status"] != "ok" || v["rooms"] != expect {
			t.Fatal("unexpected health summary")
		}
	}
	advance(30*time.Minute-time.Millisecond)
	c.send(object{"type":"ping", "clientTimeMs":1, "seq":1})
	c.receive("pong")
	s.sweep()
	health(1)
	advance(time.Millisecond)
	s.sweep()
	if c.receive("closed")["reason"] != "idle_timeout" {
		t.Fatal("wrong timeout reason")
	}
	health(0)
}

func TestDisconnectGrace(t *testing.T) {
	s, advance := frozen()
	ts := serve(t, s)
	h := dial(t, ts, 101)
	w := create(h)
	h.write(masked(0x88, ""))
	h.frame(0x88)
	advance(59*time.Second)
	s.sweep()
	next := dial(t, ts, 101)
	next.send(auth("resume", w))
	next.receive("welcome")
	next.write(masked(0x88, ""))
	next.frame(0x88)
	advance(time.Minute)
	s.sweep()
	c := dial(t, ts, 101)
	c.send(auth("resume", w))
	c.failure("room_not_found")
}

func TestRateLimits(t *testing.T) {
	s, advance := frozen()
	ts := serve(t, s)
	c := dial(t, ts, 101)
	ping := object{"type":"ping","seq":0,"clientTimeMs":0}
	for range 5 {
		c.send(ping)
		c.receive("pong")
	}
	advance(199*time.Millisecond)
	c.send(ping)
	c.failure("rate_limited")
	advance(time.Millisecond)
	c.send(ping)
	c.receive("pong")
	for range 79 {
		dial(t, ts, 101)
	}
	dial(t, ts, 429)
	advance(200*time.Millisecond)
	c.send(object{"type":"join", "nickname":"guest", "code":"ZZZZ-ZZZZ"})
	c.failure("rate_limited")
	advance(100*time.Millisecond)
	dial(t, ts, 101)
}

func TestProxyTrust(t *testing.T) {
	s := newRelay()
	r := httptest.NewRequest("GET", "/ws", nil)
	r.RemoteAddr = "127.0.0.1:1111"
	r.Header.Set("X-Real-IP", "192.0.2.1")
	if s.address(r).String() != "127.0.0.1" {
		t.Fatal("default trusted proxy header")
	}
	s.trustProxy = true
	if s.address(r).String() != "192.0.2.1" {
		t.Fatal("loopback proxy ignored")
	}
	r.RemoteAddr = "192.0.2.2:1111"
	if s.address(r).String() != "192.0.2.2" {
		t.Fatal("nonlocal proxy trusted")
	}
}

func TestConcurrentJoin(t *testing.T) {
	ts := serve(t, newRelay())
	h := dial(t, ts, 101)
	w := create(h)
	t.Run("connections", func(t *testing.T) {
		for range 31 {
			t.Run("guest", func(t *testing.T) {
				t.Parallel()
				c := dial(t, ts, 101)
				c.send(object{"type":"join", "code":w["roomCode"], "nickname":"guest"})
				c.receive("welcome")
			})
		}
	})
	for n := 2; n <= 32; n++ {
		if len(h.receive("members")["members"].([]any)) != n {
			t.Fatal("roster updates not ordered")
		}
	}
}
