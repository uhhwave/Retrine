package main

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"flag"
	"log"
	"math"
	"net/http"
	"net/netip"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf8"
)

const (
	alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	maxMembers = 32
	idleTTL = 30 * time.Minute
	grace = time.Minute
)

var trackURI = regexp.MustCompile(`^spotify:track:[A-Za-z0-9]{22}$`)

type bucket struct {
	last time.Time
	balance float64
}

func (b *bucket) take(now time.Time, rate, burst float64) bool {
	if b.last.IsZero() {
		b.balance = burst
	}
	b.balance = min(burst, b.balance+now.Sub(b.last).Seconds()*rate)
	b.last = now
	if b.balance < 1 {
		return false
	}
	b.balance--
	return true
}

type object map[string]any

type playback struct {
	Seq *int64 `json:"seq"`
	URI *string `json:"trackUri"`
	Title *string `json:"trackTitle"`
	Artist *string `json:"artistName"`
	State string `json:"trackState"`
	Position *int64 `json:"positionMs"`
	Duration *int64 `json:"durationMs"`
	Playing *bool `json:"isPlaying"`
	Rate *float64 `json:"playbackRate"`
	Sent *int64 `json:"sentAtMs"`
	Server int64 `json:"serverTimeMs"`
}

type request struct {
	Type string `json:"type"`
	Nickname string `json:"nickname"`
	Max *int `json:"maxMembers"`
	Code string `json:"code"`
	Room string `json:"roomToken"`
	Member string `json:"memberToken"`
	Client *int64 `json:"clientTimeMs"`
	playback
}

func (v *playback) validate(previous *playback) string {
	if v.Seq == nil || *v.Seq < 0 || previous != nil && *v.Seq <= *previous.Seq ||
		v.Position == nil || *v.Position < 0 || v.Duration == nil || *v.Duration < 0 ||
		v.Sent == nil || *v.Sent < 0 || v.Playing == nil || v.Rate == nil ||
		math.IsInf(*v.Rate, 0) || math.IsNaN(*v.Rate) || *v.Rate < 0 ||
		v.Title == nil || v.Artist == nil || v.URI == nil {
		return "invalid_message"
	}
	for _, field := range []*string{v.Title, v.Artist} {
		if len(*field) > 256 {
			return "invalid_message"
		}
		*field = strings.Map(func(r rune) rune {
			if unicode.IsControl(r) {
				return -1
			}
			return r
		}, *field)
	}
	switch v.State {
	case "playable":
		if !trackURI.MatchString(*v.URI) {
			return "invalid_uri"
		}
	case "local_excluded", "ad", "unavailable", "idle":
		if *v.URI != "" {
			return "invalid_uri"
		}
	default:
		return "invalid_message"
	}
	return ""
}

type peer struct {
	ip netip.Addr
	out chan frame
	closed bool
	messages bucket
	member *member
}

// All sends are serialized by relay.mu; reserve one slot to close slow peers.
func (p *peer) send(f frame) {
	if p.closed {
		return
	}
	if len(p.out) == cap(p.out)-1 {
		f = frame{8, closePayload(1008)}
	}
	p.closed = f.op == 8
	p.out <- f
}

func text(v object) frame {
	data, err := json.Marshal(v)
	if err != nil {
		panic(err)
	}
	return frame{1, data}
}

func (p *peer) fail(code string) {
	p.send(text(object{"type":"error", "code":code, "message":strings.ReplaceAll(code, "_", " ")}))
}

type member struct {
	ID string `json:"id"`
	Nickname string `json:"nickname"`
	Role string `json:"role"`
	token string
	peer *peer
	room *room
	disconnected time.Time
}

type room struct {
	code, token string
	max int
	members []*member
	last time.Time
	playback *playback
}

func (r *room) broadcast(v object, except *peer) {
	f := text(v)
	for _, m := range r.members {
		if m.peer != nil && m.peer != except {
			m.peer.send(f)
		}
	}
}

func (r *room) roster(except *peer) {
	r.broadcast(object{"type":"members", "members":r.members}, except)
}

type relay struct {
	mu sync.Mutex
	rooms map[string]*room
	tokens map[[32]byte]*room
	ips map[netip.Addr]*bucket
	connections, maxConnections, maxRooms int
	trustProxy bool
	now func() time.Time
}

func newRelay() *relay {
	return &relay{
		rooms:make(map[string]*room), tokens:make(map[[32]byte]*room),
		ips:make(map[netip.Addr]*bucket), now:time.Now,
		maxConnections:8192, maxRooms:4096,
	}
}

func (s *relay) address(r *http.Request) netip.Addr {
	addr, _ := netip.ParseAddrPort(r.RemoteAddr)
	ip := addr.Addr().Unmap()
	if s.trustProxy && ip.IsLoopback() {
		if real, err := netip.ParseAddr(r.Header.Get("X-Real-IP")); err == nil && real.Zone() == "" {
			return real.Unmap()
		}
	}
	return ip
}

func (s *relay) allowIP(ip netip.Addr, now time.Time) bool {
	b := s.ips[ip]
	if b == nil {
		if len(s.ips) >= 65536 {
			return false
		}
		b = new(bucket)
		s.ips[ip] = b
	}
	return b.take(now, 2, 80)
}

func (s *relay) closeRoom(r *room, reason string) {
	delete(s.rooms, r.code)
	delete(s.tokens, sha256.Sum256([]byte(r.token)))
	r.broadcast(object{"type":"closed", "reason":reason}, nil)
	for _, m := range r.members {
		if m.peer != nil {
			m.peer.member = nil
			m.peer.send(frame{8, closePayload(1000)})
		}
	}
}

func (s *relay) expire(r *room, now time.Time) bool {
	if now.Sub(r.last) >= idleTTL {
		s.closeRoom(r, "idle_timeout")
		return true
	}
	expired := func(m *member) bool {
		return m.peer == nil && now.Sub(m.disconnected) >= grace
	}
	if expired(r.members[0]) {
		s.closeRoom(r, "room_closed")
		return true
	}
	before := len(r.members)
	r.members = slices.DeleteFunc(r.members, expired)
	if before != len(r.members) {
		r.roster(nil)
	}
	return false
}

func (s *relay) sweep() {
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	for _, r := range s.rooms {
		s.expire(r, now)
	}
	for ip, b := range s.ips {
		if now.Sub(b.last) >= time.Minute {
			delete(s.ips, ip)
		}
	}
}

func randomHex(n int) string {
	b := make([]byte, n)
	rand.Read(b)
	return hex.EncodeToString(b)
}

func (s *relay) newCode() string {
	for {
		var b [8]byte
		rand.Read(b[:])
		for i := range b {
			b[i] = alphabet[int(b[i])%len(alphabet)]
		}
		code := string(b[:4]) + "-" + string(b[4:])
		if s.rooms[code] == nil {
			return code
		}
	}
}

func equal(a, b string) bool {
	return subtle.ConstantTimeCompare([]byte(a), []byte(b)) == 1
}

func (s *relay) lookup(q request) *room {
	var r *room
	if q.Type == "join" && q.Code != "" {
		code := strings.ToUpper(strings.ReplaceAll(q.Code, "-", ""))
		if len(code) != 8 {
			return nil
		}
		r = s.rooms[code[:4]+"-"+code[4:]]
	} else {
		r = s.tokens[sha256.Sum256([]byte(q.Room))]
	}
	if r != nil && q.Room != "" && !equal(q.Room, r.token) {
		return nil
	}
	return r
}

func (s *relay) enter(p *peer, q request, now time.Time) {
	if p.member != nil {
		p.fail("invalid_message")
		return
	}
	if !s.allowIP(p.ip, now) {
		p.fail("rate_limited")
		return
	}
	name := strings.TrimSpace(q.Nickname)
	if q.Type != "resume" && (name == "" || len(name) > 64 || utf8.RuneCountInString(name) > 24 ||
		strings.IndexFunc(name, unicode.IsControl) >= 0) {
		p.fail("invalid_message")
		return
	}
	var r *room
	if q.Type == "create" {
		limit := maxMembers
		if q.Max != nil {
			limit = *q.Max
		}
		if limit < 16 || limit > maxMembers {
			p.fail("invalid_message")
			return
		}
		if len(s.rooms) >= s.maxRooms {
			p.fail("rate_limited")
			return
		}
		r = &room{code:s.newCode(), token:randomHex(16), max:limit}
		s.rooms[r.code] = r
		s.tokens[sha256.Sum256([]byte(r.token))] = r
	} else {
		r = s.lookup(q)
		if r == nil || s.expire(r, now) {
			p.fail("room_not_found")
			return
		}
	}
	var m *member
	if q.Type == "resume" {
		for _, candidate := range r.members {
			if equal(candidate.token, q.Member) {
				m = candidate
			}
		}
		if m == nil {
			p.fail("unauthorized")
			return
		}
		if m.peer != nil {
			m.peer.member = nil
			m.peer.send(frame{8, closePayload(1000)})
		}
	} else {
		if len(r.members) >= r.max {
			p.fail("room_full")
			return
		}
		m = &member{ID:randomHex(8), Nickname:name, Role:"guest", token:randomHex(16), room:r}
		if q.Type == "create" {
			m.Role = "host"
		}
		r.members = append(r.members, m)
		r.roster(p)
	}
	m.peer, p.member = p, m
	r.last = now
	p.send(text(object{
		"type":"welcome", "roomCode":r.code, "roomToken":r.token, "memberId":m.ID,
		"memberToken":m.token, "role":m.Role, "maxMembers":r.max, "members":r.members,
		"playback":r.playback, "serverTimeMs":now.UnixMilli(),
	}))
}

func (s *relay) handle(p *peer, data []byte) {
	if p.closed {
		return
	}
	var q request
	if json.Unmarshal(data, &q) != nil {
		p.fail("invalid_message")
		return
	}
	now := s.now()
	switch q.Type {
	case "create", "join", "resume":
		s.enter(p, q, now)
	case "ping":
		if q.Seq == nil || q.Client == nil || *q.Seq < 0 || *q.Client < 0 {
			p.fail("invalid_message")
			return
		}
		p.send(text(object{"type":"pong", "seq":q.Seq, "clientTimeMs":q.Client, "serverTimeMs":now.UnixMilli()}))
	case "sync", "leave":
		m := p.member
		if m == nil || !equal(m.token, q.Member) || !equal(m.room.token, q.Room) {
			p.fail("unauthorized")
			return
		}
		r := m.room
		if s.expire(r, now) {
			return
		}
		if q.Type == "leave" {
			if m == r.members[0] {
				s.closeRoom(r, "host_left")
			} else {
				p.member = nil
				r.members = slices.DeleteFunc(r.members, func(v *member) bool { return m == v })
				r.roster(nil)
			}
			return
		}
		if m != r.members[0] {
			p.fail("unauthorized")
			return
		}
		if code := q.validate(r.playback); code != "" {
			p.fail(code)
			return
		}
		q.Server = now.UnixMilli()
		snapshot := q.playback
		r.last, r.playback = now, &snapshot
		r.broadcast(object{"type":"state", "roomCode":r.code, "members":r.members,
			"playback":r.playback, "serverTimeMs":q.Server}, nil)
	default:
		p.fail("invalid_message")
	}
}

func (s *relay) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /ws", s.upgrade)
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		s.mu.Lock()
		n := len(s.rooms)
		s.mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(object{"status":"ok", "rooms":n})
	})
	return mux
}

func main() {
	s := newRelay()
	flag.BoolVar(&s.trustProxy, "trust-loopback-proxy", false, "accept X-Real-IP from loopback only")
	flag.Parse()
	go func() {
		for range time.Tick(time.Second) {
			s.sweep()
		}
	}()
	server := http.Server{Addr:"127.0.0.1:8742", Handler:s.routes(),
		ReadHeaderTimeout:5*time.Second, IdleTimeout:30*time.Second, MaxHeaderBytes:8192}
	log.Fatal(server.ListenAndServe())
}
