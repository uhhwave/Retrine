package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net"
	"net/netip"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"testing"
	"testing/synctest"
	"time"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

type pauseDevice struct {
	mu      sync.Mutex
	failUp  atomic.Bool
	failBnd atomic.Bool
	ups     atomic.Int32
	downs   atomic.Int32
	binds   atomic.Int32
	onUp    func() error
	onDown  func() error
	onBind  func() error
}

func (d *pauseDevice) Up() error {
	d.ups.Add(1)
	if d.onUp != nil {
		return d.onUp()
	}
	if d.failUp.Load() {
		return errors.New("fixture up failed")
	}
	return nil
}

func (d *pauseDevice) Down() error {
	d.downs.Add(1)
	if d.onDown != nil {
		return d.onDown()
	}
	return nil
}

func (d *pauseDevice) BindUpdate() error {
	d.binds.Add(1)
	if d.onBind != nil {
		return d.onBind()
	}
	if d.failBnd.Load() {
		return errors.New("fixture bind failed")
	}
	return nil
}

func (*pauseDevice) Close()                  {}
func (*pauseDevice) IpcGet() (string, error) { return "", nil }

func TestPauseStopsRealWireGuardKeepaliveAndResumesOnSamePort(t *testing.T) {
	// Set up a real local WireGuard peer so handshake succeeds and
	// PersistentKeepalive=1 genuinely fires every second while running.
	clientPriv, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	serverPriv, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	serverTun, _, err := netstack.CreateNetTUN(
		[]netip.Addr{netip.MustParseAddr("10.2.0.1")},
		[]netip.Addr{netip.MustParseAddr("10.2.0.1")},
		1280,
	)
	if err != nil {
		t.Fatal(err)
	}
	serverDev := device.NewDevice(serverTun, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	defer serverDev.Close()
	serverUAPI := fmt.Sprintf(
		"private_key=%s\nlisten_port=0\npublic_key=%s\nallowed_ip=10.2.0.2/32\n",
		hex.EncodeToString(serverPriv.Bytes()),
		hex.EncodeToString(clientPriv.PublicKey().Bytes()),
	)
	if err := serverDev.IpcSetOperation(bytes.NewReader([]byte(serverUAPI))); err != nil {
		t.Fatal(err)
	}
	if err := serverDev.Up(); err != nil {
		t.Fatal(err)
	}
	ipcOut, err := serverDev.IpcGet()
	if err != nil {
		t.Fatal(err)
	}
	var serverPort int
	for _, line := range strings.Split(ipcOut, "\n") {
		if k, v, ok := strings.Cut(line, "="); ok && k == "listen_port" {
			serverPort, _ = strconv.Atoi(v)
		}
	}
	if serverPort == 0 {
		t.Fatal("failed to discover local peer listen_port")
	}
	serverAddr := &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: serverPort}

	// Bidirectional loopback UDP relay to observe exact client->server packets.
	relay, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer relay.Close()
	var clientToServer atomic.Int64
	var lastClient atomic.Pointer[net.UDPAddr]
	relayDone := make(chan struct{})
	go func() {
		defer close(relayDone)
		buf := make([]byte, 4096)
		for {
			n, from, err := relay.ReadFromUDP(buf)
			if err != nil {
				return
			}
			if from.Port == serverAddr.Port {
				if c := lastClient.Load(); c != nil {
					_, _ = relay.WriteToUDP(buf[:n], c)
				}
			} else {
				cp := *from
				lastClient.Store(&cp)
				clientToServer.Add(1)
				_, _ = relay.WriteToUDP(buf[:n], serverAddr)
			}
		}
	}()

	profileText := fmt.Sprintf(
		"[Interface]\nPrivateKey = %s\nAddress = 10.2.0.2/32\nDNS = 10.2.0.1\n\n"+
			"[Peer]\nPublicKey = %s\nAllowedIPs = 0.0.0.0/0\nEndpoint = %s\nPersistentKeepalive = 1\n",
		base64.StdEncoding.EncodeToString(clientPriv.Bytes()),
		base64.StdEncoding.EncodeToString(serverPriv.PublicKey().Bytes()),
		relay.LocalAddr().String(),
	)
	p, err := ParseProfile(profileText)
	if err != nil {
		t.Fatal(err)
	}
	events := make(chan int, 16)
	expectEvent := func(want int) {
		t.Helper()
		deadline := time.After(4 * time.Second)
		for {
			select {
			case got := <-events:
				if got == want {
					return
				}
			case <-deadline:
				t.Fatalf("timed out waiting for event %d", want)
			}
		}
	}

	e, err := StartEngine(p, "user-test", "pass-test", EngineOptions{
		Listen:       func() (net.Listener, error) { return net.Listen("tcp4", "127.0.0.1:0") },
		StateChanged: func(state int) { events <- state },
	})
	if err != nil {
		t.Fatal(err)
	}
	defer e.Close()
	expectEvent(engineAvailable)
	initialPort := e.Port()

	// Wait for real WireGuard handshake completion.
	handshakeDeadline := time.Now().Add(3 * time.Second)
	for {
		if age, ok := e.Status()["handshakeAgeSec"].(int64); ok && age >= 0 {
			break
		}
		if time.Now().After(handshakeDeadline) {
			t.Fatal("real loopback WireGuard handshake did not complete")
		}
		time.Sleep(25 * time.Millisecond)
	}
	// Confirm PersistentKeepalive=1 actively emits packets while running.
	beforeActive := clientToServer.Load()
	activeDeadline := time.Now().Add(2500 * time.Millisecond)
	for clientToServer.Load() <= beforeActive {
		if time.Now().After(activeDeadline) {
			t.Fatal("active tunnel did not emit 1s keepalive packet")
		}
		time.Sleep(50 * time.Millisecond)
	}

	if err := e.SetPaused(true); err != nil {
		t.Fatal(err)
	}
	expectEvent(enginePaused)

	st := e.Status()
	if running, _ := st["running"].(bool); !running {
		t.Fatalf("expected running=true while paused, got %v", st["running"])
	}
	if paused, _ := st["paused"].(bool); !paused {
		t.Fatalf("expected paused=true while paused, got %v", st["paused"])
	}
	if e.Port() != initialPort {
		t.Fatalf("port changed across pause: got %d want %d", e.Port(), initialPort)
	}

	// Loopback listener remains bound and rejects connections fail-closed while paused.
	conn, err := net.DialTimeout("tcp4", fmt.Sprintf("127.0.0.1:%d", initialPort), time.Second)
	if err != nil {
		t.Fatalf("loopback listener not bound while paused: %v", err)
	}
	conn.SetReadDeadline(time.Now().Add(time.Second))
	if _, err := conn.Read(make([]byte, 1)); err != io.EOF {
		conn.Close()
		t.Fatalf("paused listener did not reject client fail-closed: %v", err)
	}
	conn.Close()

	// Tunnel DNS helpers fail immediately with errPaused while paused.
	if _, _, err := e.Lookup("example.com", time.Second); !errors.Is(err, errPaused) {
		t.Fatalf("Lookup while paused = %v, want errPaused", err)
	}
	if _, err := e.Resolve("example.com", time.Second); !errors.Is(err, errPaused) {
		t.Fatalf("Resolve while paused = %v, want errPaused", err)
	}

	// After settling any in-flight loopback packet, staying silent for 2.2s with an
	// established session and PersistentKeepalive=1 proves keepalive timers stopped.
	time.Sleep(100 * time.Millisecond)
	afterPause := clientToServer.Load()
	time.Sleep(2200 * time.Millisecond)
	if got := clientToServer.Load(); got != afterPause {
		t.Fatalf("wireguard-go emitted %d packet(s) while paused", got-afterPause)
	}

	// Resume brings device back up on the same listener port and restores keepalive.
	if err := e.SetPaused(false); err != nil {
		t.Fatal(err)
	}
	expectEvent(engineAvailable)
	if e.Port() != initialPort {
		t.Fatalf("port changed across resume: got %d want %d", e.Port(), initialPort)
	}
	if paused, _ := e.Status()["paused"].(bool); paused {
		t.Fatal("expected paused=false after resume")
	}
	resumeDeadline := time.Now().Add(3 * time.Second)
	for clientToServer.Load() <= afterPause {
		if time.Now().After(resumeDeadline) {
			t.Fatal("wireguard-go did not resume sending packets after SetPaused(false)")
		}
		time.Sleep(50 * time.Millisecond)
	}

	// Confirm acceptLoop remained alive across pause/resume by running a SOCKS auth handshake.
	conn, err = net.DialTimeout("tcp4", fmt.Sprintf("127.0.0.1:%d", initialPort), time.Second)
	if err != nil {
		t.Fatalf("listener unreachable after resume: %v", err)
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(2 * time.Second))
	if reply := socksHandshake(t, conn, []byte{2}, "user-test", "pass-test"); reply[1] != 0 {
		t.Fatalf("SOCKS auth failed after resume: %v", reply)
	}

	e.Close()
	expectEvent(engineStopped)
	relay.Close()
	<-relayDone
}

func TestPauseCancelsRealInFlightTunnelDNSWithoutRetries(t *testing.T) {
	tunDev, stack, err := netstack.CreateNetTUN(
		[]netip.Addr{netip.MustParseAddr("10.2.0.2")},
		[]netip.Addr{netip.MustParseAddr("10.2.0.1"), netip.MustParseAddr("10.2.0.3")},
		1280,
	)
	if err != nil {
		t.Fatal(err)
	}
	defer tunDev.Close()

	// Observe outgoing IP packets from the real gVisor netstack without answering DNS.
	firstQuery := make(chan struct{})
	var once sync.Once
	var dnsQueries atomic.Int32
	stopDrain := make(chan struct{})
	go func() {
		bufs := [][]byte{make([]byte, 2048)}
		sizes := []int{0}
		for {
			n, err := tunDev.Read(bufs, sizes, 0)
			if err != nil {
				return
			}
			for i := 0; i < n; i++ {
				pkt := bufs[i][:sizes[i]]
				// IPv4 UDP packet to port 53
				if len(pkt) >= 28 && pkt[0]>>4 == 4 && pkt[9] == 17 {
					ihl := int(pkt[0]&0x0f) * 4
					if len(pkt) >= ihl+4 && int(pkt[ihl+2])<<8|int(pkt[ihl+3]) == 53 {
						dnsQueries.Add(1)
						once.Do(func() { close(firstQuery) })
					}
				}
			}
			select {
			case <-stopDrain:
				return
			default:
			}
		}
	}()
	defer close(stopDrain)

	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	var destFailures atomic.Int32
	events := make(chan int, 8)
	e := &Engine{
		dev:         &pauseDevice{},
		stack:       stack,
		listener:    l,
		clients:     map[net.Conn]struct{}{},
		dnsServers:  []netip.Addr{netip.MustParseAddr("10.2.0.1"), netip.MustParseAddr("10.2.0.3")},
		hasV4:       true,
		dialTimeout: 15 * time.Second,
		stateChanged: func(state int) {
			if state == engineDestinationFailed {
				destFailures.Add(1)
			}
			events <- state
		},
	}
	defer e.Close()
	e.setUnavailable(listenerUnavailable, false)
	<-events

	dialDone := make(chan error, 1)
	go func() {
		_, err := e.dial("unanswered.example", 443)
		dialDone <- err
	}()
	select {
	case <-firstQuery:
	case <-time.After(3 * time.Second):
		t.Fatal("real tunnel DNS query was never transmitted")
	}

	pauseAt := time.Now()
	if err := e.SetPaused(true); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-dialDone:
		if !errors.Is(err, context.Canceled) {
			t.Fatalf("cancelled real DNS dial error = %v, want context.Canceled", err)
		}
		if elapsed := time.Since(pauseAt); elapsed > 500*time.Millisecond {
			t.Fatalf("real DNS lookup took %v to cancel after pause", elapsed)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("real in-flight tunnel DNS lookup was not cancelled by pause")
	}
	if e.failed.Load() != 0 || destFailures.Load() != 0 {
		t.Fatalf("cancelled DNS recorded failure: failed=%d events=%d", e.failed.Load(), destFailures.Load())
	}
	afterCancel := dnsQueries.Load()
	time.Sleep(300 * time.Millisecond)
	if got := dnsQueries.Load(); got != afterCancel {
		t.Fatalf("resolver kept retrying after pause: before=%d after=%d", afterCancel, got)
	}
}

func TestListenerRepairDuringResumeWhileDownDoesNotPublishAvailable(t *testing.T) {
	t.Run("shutdown confirmed", func(t *testing.T) {
		checkListenerRepairDuringResume(t, nil)
	})
	t.Run("shutdown failed", func(t *testing.T) {
		checkListenerRepairDuringResume(t, errors.New("close failed"))
	})
}

func checkListenerRepairDuringResume(t *testing.T, downErr error) {
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	rearm1Entered, rearm1Release := make(chan struct{}), make(chan struct{})
	downEntered, downRelease := make(chan struct{}), make(chan struct{})
	upEntered, upRelease := make(chan struct{}), make(chan struct{})
	rearm2Done := make(chan struct{})
	var rearmCalls atomic.Int32
	dev := &pauseDevice{
		onDown: func() error { close(downEntered); <-downRelease; return downErr },
		onUp:   func() error { close(upEntered); <-upRelease; return nil },
	}
	events := make(chan int, 16)
	e := &Engine{
		dev:          dev,
		listener:     l,
		clients:      map[net.Conn]struct{}{},
		stateChanged: func(s int) { events <- s },
		rearm: func() (net.Listener, error) {
			if rearmCalls.Add(1) == 1 {
				close(rearm1Entered)
				<-rearm1Release
				return nil, errors.New("transient rearm failure")
			}
			nl, err := net.Listen("tcp4", "127.0.0.1:0")
			if err == nil {
				close(rearm2Done)
			}
			return nl, err
		},
	}
	defer e.Close()
	e.setUnavailable(listenerUnavailable, false)
	if got := <-events; got != engineAvailable {
		t.Fatalf("initial event = %d, want engineAvailable", got)
	}

	// Fail the listener first so deadListener is already pending when doDown starts.
	e.listenerFailed(l)
	if got := <-events; got != engineUnavailable {
		t.Fatalf("listener fail event = %d, want engineUnavailable", got)
	}
	<-rearm1Entered
	// Request pause while rearm #1 is running so Down and rearm run in the same pass.
	if err := e.SetPaused(true); err != nil {
		t.Fatal(err)
	}
	close(rearm1Release)
	<-downEntered
	// Resume before Down returns so the pause acknowledgement is superseded.
	if err := e.SetPaused(false); err != nil {
		t.Fatal(err)
	}
	// Rearm #2 completes before the next iteration blocks inside Up().
	close(downRelease)
	<-rearm2Done
	<-upEntered

	for len(events) > 0 {
		if got := <-events; got == engineAvailable {
			t.Error("published engineAvailable before Up() succeeded")
		}
	}
	close(upRelease)
	deadline := time.After(2 * time.Second)
	for {
		select {
		case got := <-events:
			if got == engineAvailable {
				return
			}
		case <-deadline:
			t.Fatal("missing engineAvailable after Up() succeeded")
		}
	}
}

func TestStartEngineUDPFdExhaustionReturnsResourceUnavailable(t *testing.T) {
	if os.Getenv("SGWG_TEST_UDP_EMFILE") == "" {
		cmd := exec.Command(os.Args[0], "-test.run=^TestStartEngineUDPFdExhaustionReturnsResourceUnavailable$", "-test.timeout=15s")
		cmd.Env = append(os.Environ(), "SGWG_TEST_UDP_EMFILE=1")
		if output, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%v: %s", err, output)
		}
		return
	}
	p, err := ParseProfile(validProfile())
	if err != nil {
		t.Fatal(err)
	}
	var limit syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &limit); err != nil {
		t.Fatal(err)
	}
	old := limit
	// Reserve one descriptor to discover the highest open FD, then exhaust the table.
	probe, err := syscall.Socket(syscall.AF_INET, syscall.SOCK_DGRAM, 0)
	if err != nil {
		t.Fatal(err)
	}
	limit.Cur = uint64(probe + 2)
	if err := syscall.Setrlimit(syscall.RLIMIT_NOFILE, &limit); err != nil {
		syscall.Close(probe)
		t.Fatal(err)
	}
	var held []int
	held = append(held, probe)
	for {
		fd, err := syscall.Dup(probe)
		if err == syscall.EMFILE {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		held = append(held, fd)
	}
	defer func() {
		for _, fd := range held {
			syscall.Close(fd)
		}
		_ = syscall.Setrlimit(syscall.RLIMIT_NOFILE, &old)
	}()

	_, err = StartEngine(p, "user-test", "pass-test", EngineOptions{
		Listen: func() (net.Listener, error) { t.Fatal("Listen called despite dev.Up() EMFILE"); return nil, nil },
	})
	if !errors.Is(err, errResourceExhausted) {
		t.Fatalf("StartEngine under UDP EMFILE = %v, want errResourceExhausted", err)
	}
}

func TestPauseClosesActiveStreamsAndCancelsDialWithoutFailure(t *testing.T) {
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	dev := &pauseDevice{}
	dialEntered := make(chan struct{})
	var destFailures atomic.Int32
	events := make(chan int, 8)
	e := &Engine{
		dev:         dev,
		listener:    l,
		port:        l.Addr().(*net.TCPAddr).Port,
		clients:     map[net.Conn]struct{}{},
		user:        []byte("u"),
		pass:        []byte("p"),
		pendingAuth: make(chan struct{}, maxUnauthenticatedClients),
		dialTimeout: 5 * time.Second,
		stack: fixtureStack{
			lookup: func(context.Context) ([]string, error) { return []string{"1.1.1.1"}, nil },
			dial: func(ctx context.Context, _ string) (net.Conn, error) {
				close(dialEntered)
				<-ctx.Done()
				return nil, ctx.Err()
			},
		},
		stateChanged: func(state int) {
			if state == engineDestinationFailed {
				destFailures.Add(1)
			}
			events <- state
		},
	}
	defer e.Close()
	e.setUnavailable(listenerUnavailable, false)
	<-events // engineAvailable

	// Start an active piped stream and an in-flight dial.
	clientA, localA := net.Pipe()
	remoteA, peerA := net.Pipe()
	defer clientA.Close()
	defer peerA.Close()
	if !e.track(localA) {
		t.Fatal("track localA failed")
	}
	pipeDone := make(chan struct{})
	go func() {
		defer e.untrack(localA)
		defer localA.Close()
		e.pipe(localA, bufio.NewReader(localA), remoteA)
		close(pipeDone)
	}()

	dialErr := make(chan error, 1)
	go func() {
		_, err := e.dial("1.1.1.1", 443)
		dialErr <- err
	}()
	<-dialEntered

	if err := e.SetPaused(true); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-dialErr:
		if !errors.Is(err, context.Canceled) {
			t.Fatalf("in-flight dial error = %v, want context.Canceled", err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("in-flight dial was not cancelled on pause")
	}
	select {
	case <-pipeDone:
	case <-time.After(2 * time.Second):
		t.Fatal("active proxied stream was not closed on pause")
	}
	select {
	case got := <-events:
		if got != enginePaused {
			t.Fatalf("event = %d, want enginePaused", got)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("missing enginePaused event")
	}
	if e.failed.Load() != 0 || destFailures.Load() != 0 {
		t.Fatalf("pause cancellation recorded destination failure: failed=%d events=%d", e.failed.Load(), destFailures.Load())
	}
}

func TestPauseResumeCoalescingForcesAvailabilityAck(t *testing.T) {
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	entered := make(chan struct{})
	release := make(chan struct{})
	var first sync.Once
	dev := &pauseDevice{}
	dev.onBind = func() error {
		first.Do(func() {
			close(entered)
			<-release
		})
		return nil
	}
	events := make(chan int, 16)
	e := &Engine{
		dev:          dev,
		listener:     l,
		clients:      map[net.Conn]struct{}{},
		stateChanged: func(s int) { events <- s },
	}
	defer e.Close()
	e.setUnavailable(listenerUnavailable, false)
	if got := <-events; got != engineAvailable {
		t.Fatalf("initial event = %d, want engineAvailable", got)
	}

	// Start a BindUpdate, then coalesce SetPaused(true) + SetPaused(false) while it runs.
	if err := e.Rebind(); err != nil {
		t.Fatal(err)
	}
	<-entered
	if err := e.SetPaused(true); err != nil {
		t.Fatal(err)
	}
	if err := e.SetPaused(false); err != nil {
		t.Fatal(err)
	}
	e.mu.Lock()
	done := e.repairDone
	e.mu.Unlock()
	close(release)
	<-done

	// Pre-pause BindUpdate must NOT satisfy the post-pause resume; a second BindUpdate
	// must run and force an engineAvailable acknowledgment even though state was available.
	if dev.binds.Load() != 2 {
		t.Fatalf("BindUpdate calls = %d, want 2 (pre-pause + post-resume)", dev.binds.Load())
	}
	if dev.downs.Load() != 0 || dev.ups.Load() != 0 {
		t.Fatalf("coalesced pause/resume unexpectedly toggled device: downs=%d ups=%d", dev.downs.Load(), dev.ups.Load())
	}
	select {
	case got := <-events:
		if got != engineAvailable {
			t.Fatalf("forced resume ack event = %d, want engineAvailable", got)
		}
	default:
		t.Fatal("missing forced engineAvailable acknowledgment after coalesced pause/resume")
	}
}

func TestPauseDownFailureBlocksWorkWithoutAcknowledgingPause(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		dev := &pauseDevice{onDown: func() error { return errors.New("close failed") }}
		events := make(chan int, 4)
		e := &Engine{dev: dev, listener: make(fixtureListener), stateChanged: func(s int) { events <- s }}
		defer e.Close()
		if err := e.SetPaused(true); err != nil {
			t.Fatal(err)
		}
		if got := <-events; got != engineUnavailable || e.Status()["paused"] != false {
			t.Fatalf("unconfirmed pause reported as healthy: event %d", got)
		}
		if _, err := e.Resolve("1.1.1.1", time.Second); !errors.Is(err, errPaused) {
			t.Fatalf("resolve admitted after failed shutdown: %v", err)
		}
		synctest.Wait()
		dev.onDown = nil
		if err := e.SetPaused(true); err != nil {
			t.Fatal(err)
		}
		if got := <-events; got != enginePaused || dev.downs.Load() != 2 {
			t.Fatalf("pause acknowledged without confirmed shutdown: event %d", got)
		}
	})
}

func TestBindAndUpPublishRecoveryAfterTransientFailure(t *testing.T) {
	for _, resume := range []bool{false, true} {
		t.Run(fmt.Sprintf("resume=%t", resume), func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				dev := &pauseDevice{}
				events := make(chan int, 4)
				e := &Engine{dev: dev, listener: make(fixtureListener), stateChanged: func(s int) { events <- s }}
				defer e.Close()
				fail := &dev.failBnd
				if resume {
					if err := e.SetPaused(true); err != nil || <-events != enginePaused {
						t.Fatal("pause failed")
					}
					fail = &dev.failUp
				}
				fail.Store(true)
				if err := e.SetPaused(false); err != nil || <-events != engineUnavailable {
					t.Fatal("missing transient outage")
				}
				fail.Store(false)
				if got := <-events; got != engineAvailable {
					t.Fatalf("recovery event = %d", got)
				}
				bind := e.Status()["bind"].(map[string]int64)
				if bind["updates"] != 1 || bind["failures"] != 1 {
					t.Fatalf("unexpected recovery counters: %v", bind)
				}
			})
		})
	}
}

func TestFailedResumeRejectsWorkUntilRecoveryAck(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		l, err := net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		dev := &pauseDevice{}
		events := make(chan int, 8)
		e := &Engine{
			dev: dev, listener: l, hasV4: true,
			dnsServers:   []netip.Addr{netip.MustParseAddr("10.0.0.1")},
			stateChanged: func(s int) { events <- s },
		}
		defer e.Close()
		if err := e.SetPaused(true); err != nil {
			t.Fatal(err)
		}
		if got := <-events; got != enginePaused {
			t.Fatalf("pause event = %d", got)
		}
		dev.failUp.Store(true)
		if err := e.SetPaused(false); err != nil {
			t.Fatal(err)
		}
		if got := <-events; got != engineUnavailable {
			t.Fatalf("failed resume event = %d", got)
		}
		if _, err := e.Resolve("1.1.1.1", time.Second); !errors.Is(err, errPaused) {
			t.Fatalf("resolve while down: %v", err)
		}
		if _, err := e.dial("1.1.1.1", 443); !errors.Is(err, errPaused) {
			t.Fatalf("dial while down: %v", err)
		}
		dev.failUp.Store(false)
		if got := <-events; got != engineAvailable {
			t.Fatalf("resume ACK = %d", got)
		}
		if _, err := e.Resolve("1.1.1.1", time.Second); err != nil {
			t.Fatalf("work rejected after ACK: %v", err)
		}
		synctest.Wait()
		if len(events) != 0 {
			t.Fatalf("unexpected extra event = %d", <-events)
		}
	})
}

func TestResumeUsesUpWithBoundedRetriesAndNeverBindUpdateWhenDown(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		l, err := net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		dev := &pauseDevice{}
		events := make(chan int, 16)
		e := &Engine{
			dev:          dev,
			listener:     l,
			clients:      map[net.Conn]struct{}{},
			stateChanged: func(s int) { events <- s },
		}
		defer e.Close()
		e.setUnavailable(listenerUnavailable, false)
		if got := <-events; got != engineAvailable {
			t.Fatalf("initial event = %d, want engineAvailable", got)
		}

		if err := e.SetPaused(true); err != nil {
			t.Fatal(err)
		}
		if got := <-events; got != enginePaused {
			t.Fatalf("pause event = %d, want enginePaused", got)
		}
		if dev.downs.Load() != 1 {
			t.Fatalf("downs = %d, want 1", dev.downs.Load())
		}

		dev.failUp.Store(true)
		if err := e.SetPaused(false); err != nil {
			t.Fatal(err)
		}
		e.mu.Lock()
		done := e.repairDone
		e.mu.Unlock()
		<-done
		if dev.ups.Load() != 5 {
			t.Fatalf("failed resume Up attempts = %d, want 5", dev.ups.Load())
		}
		if dev.binds.Load() != 0 {
			t.Fatalf("BindUpdate called %d times while devDown, want 0", dev.binds.Load())
		}
		if got := <-events; got != engineUnavailable {
			t.Fatalf("failed resume event = %d, want engineUnavailable", got)
		}

		// Subsequent Rebind while still devDown must retry Up(), not BindUpdate().
		dev.failUp.Store(false)
		if err := e.Rebind(); err != nil {
			t.Fatal(err)
		}
		e.mu.Lock()
		done = e.repairDone
		e.mu.Unlock()
		<-done
		if dev.ups.Load() != 6 || dev.binds.Load() != 0 {
			t.Fatalf("recovery from down used wrong call: ups=%d binds=%d", dev.ups.Load(), dev.binds.Load())
		}
		if got := <-events; got != engineAvailable {
			t.Fatalf("recovered event = %d, want engineAvailable", got)
		}
	})
}

func TestListenerFailureOverridesPauseAndRepairsBackToPaused(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		l, err := net.Listen("tcp4", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		dev := &pauseDevice{}
		var rearmCalls atomic.Int32
		var allowRearm atomic.Bool
		events := make(chan int, 16)
		e := &Engine{
			dev:          dev,
			listener:     l,
			clients:      map[net.Conn]struct{}{},
			stateChanged: func(s int) { events <- s },
			rearm: func() (net.Listener, error) {
				rearmCalls.Add(1)
				if !allowRearm.Load() {
					return nil, syscall.EMFILE
				}
				return net.Listen("tcp4", "127.0.0.1:0")
			},
		}
		defer e.Close()
		e.setUnavailable(listenerUnavailable, false)
		<-events // engineAvailable

		// A prior bind failure clears when pausing.
		dev.failBnd.Store(true)
		e.Rebind()
		if got := <-events; got != engineUnavailable {
			t.Fatalf("bind failure event = %d, want engineUnavailable", got)
		}
		e.SetPaused(true)
		if got := <-events; got != enginePaused {
			t.Fatalf("pause did not clear obsolete bind failure: got %d want enginePaused", got)
		}

		// A real listener failure overrides pause.
		e.listenerFailed(l)
		if got := <-events; got != engineUnavailable {
			t.Fatalf("listener failure during pause = %d, want engineUnavailable", got)
		}
		// Repeated SetPaused(true) must NOT mask listenerUnavailable.
		e.SetPaused(true)
		synctest.Wait()
		select {
		case got := <-events:
			t.Fatalf("repeated pause masked listenerUnavailable with event %d", got)
		default:
		}

		// When listener repairs while still paused, return to enginePaused (never engineAvailable).
		allowRearm.Store(true)
		select {
		case got := <-events:
			if got != enginePaused {
				t.Fatalf("listener repair while paused = %d, want enginePaused", got)
			}
		case <-time.After(2 * time.Minute):
			t.Fatal("listener did not repair while paused")
		}
	})
}

func TestPauseIdempotencyAndConcurrentClose(t *testing.T) {
	for _, phase := range []string{"down", "up"} {
		t.Run(phase, func(t *testing.T) {
			l, err := net.Listen("tcp4", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			entered := make(chan struct{})
			release := make(chan struct{})
			dev := &pauseDevice{}
			if phase == "down" {
				dev.onDown = func() error { close(entered); <-release; return nil }
			} else {
				dev.onUp = func() error { close(entered); <-release; return nil }
			}
			var mu sync.Mutex
			var log []int
			e := &Engine{
				dev:      dev,
				listener: l,
				clients:  map[net.Conn]struct{}{},
				stateChanged: func(s int) {
					mu.Lock()
					log = append(log, s)
					mu.Unlock()
				},
			}
			e.setUnavailable(listenerUnavailable, false)
			if phase == "up" {
				if err := e.SetPaused(true); err != nil {
					t.Fatal(err)
				}
				e.mu.Lock()
				done := e.repairDone
				e.mu.Unlock()
				if done != nil {
					<-done
				}
				// Idempotent duplicate pause.
				if err := e.SetPaused(true); err != nil {
					t.Fatal(err)
				}
				e.mu.Lock()
				done = e.repairDone
				e.mu.Unlock()
				if done != nil {
					<-done
				}
				if dev.downs.Load() != 1 {
					t.Fatalf("duplicate pause called Down %d times, want 1", dev.downs.Load())
				}
				if err := e.SetPaused(false); err != nil {
					t.Fatal(err)
				}
			} else {
				if err := e.SetPaused(true); err != nil {
					t.Fatal(err)
				}
			}
			<-entered

			closed := make(chan struct{})
			go func() { e.Close(); close(closed) }()
			// Listener closes before blocked device call returns.
			c, err := l.Accept()
			if err == nil {
				c.Close()
				t.Fatal("listener still accepting during Close")
			}
			close(release)
			<-closed

			if err := e.SetPaused(false); !errors.Is(err, net.ErrClosed) {
				t.Fatalf("SetPaused after Close = %v, want net.ErrClosed", err)
			}
			mu.Lock()
			defer mu.Unlock()
			if len(log) == 0 || log[len(log)-1] != engineStopped {
				t.Fatalf("events after Close did not end with engineStopped: %v", log)
			}
		})
	}
}
