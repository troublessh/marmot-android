// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/binary"
	"errors"
	"net"
	"net/netip"
	"sync"
	"testing"
	"time"

	"github.com/AFK-in-RL/tsubasa/relay"
)

// streamFakeRun is a fakeRun whose exit takes streams and datagrams, unless
// told not to, and remembers what it opened.
type streamFakeRun struct {
	fakeRun
	avail     bool
	dgAvail   bool
	opened    []string
	udpOpened []string
}

func (f *streamFakeRun) StreamsAvailable() bool { return f.avail }
func (f *streamFakeRun) OpenStream(addr string) (net.Conn, error) {
	f.opened = append(f.opened, addr)
	a, b := net.Pipe()
	b.Close()
	return a, nil
}
func (f *streamFakeRun) DatagramsAvailable() bool { return f.dgAvail }
func (f *streamFakeRun) OpenUDP(addr string) (relay.DatagramFlow, error) {
	f.udpOpened = append(f.udpOpened, addr)
	return fakeDatagramFlow{}, nil
}

type fakeDatagramFlow struct{}

func (fakeDatagramFlow) SendDatagram([]byte) error       { return nil }
func (fakeDatagramFlow) ReadDatagram() ([]byte, error)   { return []byte("back"), nil }
func (fakeDatagramFlow) SetReadDeadline(time.Time) error { return nil }
func (fakeDatagramFlow) Close() error                    { return nil }

// streamLaneClient is appLaneClient with stream-taking exits: tokyo in use,
// osaka and kobe to bring up beside it. holdOsaka keeps osaka from
// answering; noStreams names exits that take no streams.
func streamLaneClient(t *testing.T, holdOsaka chan struct{}, noStreams map[string]bool) (*liveClient, func(string) *streamFakeRun) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	dev := &fakeDev{in: make(chan []byte, 16), out: make(chan []byte, 16)}
	mux := newTunMux(dev)
	go func() { _ = mux.Run(ctx) }()
	port := mux.Port()
	mux.Activate(port)
	var mu sync.Mutex
	runs := map[string]*streamFakeRun{}
	mk := func(name string, p *tunPort) *streamFakeRun {
		r := &streamFakeRun{fakeRun: fakeRun{port: p}, avail: !noStreams[name], dgAvail: true}
		if name == "osaka" && holdOsaka != nil {
			r.hold = holdOsaka
		}
		mu.Lock()
		runs[name] = r
		mu.Unlock()
		return r
	}
	tokyo := mk("tokyo", port)
	actx, stop := context.WithCancel(ctx)
	if err := tokyo.Start(actx); err != nil {
		t.Fatal(err)
	}
	l := newLiveClient(ctx, mux, []string{"tokyo", "osaka", "kobe"}, true, tokyo, port, stop, "tokyo")
	l.build = func(name string, p *tunPort) (relay.Transport, int, error) {
		return mk(name, p), 0, nil
	}
	return l, func(name string) *streamFakeRun {
		mu.Lock()
		defer mu.Unlock()
		return runs[name]
	}
}

// pinnedTo is an application-lane callback that pins the flows from the
// given source ports to app-edge, as the system's would a pinned
// application's.
func pinnedTo(ports ...uint16) func([]byte) string {
	return func(pkt []byte) string {
		if len(pkt) < 22 {
			return ""
		}
		for _, p := range ports {
			if binary.BigEndian.Uint16(pkt[20:22]) == p {
				return "app-edge"
			}
		}
		return ""
	}
}

// A pinned application's new TCP connection is taken by the stream router,
// as before, but its stream opens by its lane's exit -- over the config
// lane its destination names -- and its UDP flow's datagrams likewise. An
// unpinned connection goes by its destination's lane, and one of no lane
// by the exit in use, as before.
func TestStreamRouterAppLaneOpensByLane(t *testing.T) {
	l, run := streamLaneClient(t, nil, nil)
	routing := &laneRouting{nets: []laneNet{
		{net: netip.MustParsePrefix("203.0.113.0/24"), lane: "work"},
	}}
	routing.setAppLane(pinnedTo(41000, 41002))
	l.setLanes(map[string]string{"work": "osaka"}, routing)
	if err := l.setAppLanes(map[string]string{"app-edge": "kobe"}); err != nil {
		t.Fatal(err)
	}
	waitLaneOn(t, l, "work", "osaka")
	waitLaneOn(t, l, "app-edge", "kobe")

	inj := &fakeInjector{}
	r := newStreamRouter(inj, true, true)
	r.setOpener(l)
	r.setLaneRouting(routing)
	ctx := context.Background()
	dial := func(network, local, addr string) {
		t.Helper()
		c, err := r.DialFlow(ctx, network, local, addr)
		if err != nil {
			t.Fatalf("DialFlow %s %s -> %s: %v", network, local, addr, err)
		}
		c.Close()
	}

	// The pinned application, to an address the work rule names: the
	// stream is kobe's, not osaka's, and not tokyo's.
	if r.RouteOutbound(tcp4("10.9.0.2", "203.0.113.7", 41000, 443, tcpSYN)) {
		t.Fatal("a pinned application's SYN went to the tunnel as a packet")
	}
	dial("tcp", "10.9.0.2:41000", "203.0.113.7:443")
	if got := run("kobe").opened; len(got) != 1 || got[0] != "203.0.113.7:443" {
		t.Fatalf("kobe opened %v, want the pinned application's stream", got)
	}
	if len(run("osaka").opened) != 0 || len(run("tokyo").opened) != 0 {
		t.Fatalf("the pinned stream opened elsewhere: osaka %v, tokyo %v", run("osaka").opened, run("tokyo").opened)
	}

	// The same destination, unpinned: the work lane's exit, as before.
	if r.RouteOutbound(tcp4("10.9.0.2", "203.0.113.7", 41001, 443, tcpSYN)) {
		t.Fatal("an unpinned SYN went to the tunnel as a packet")
	}
	dial("tcp", "10.9.0.2:41001", "203.0.113.7:443")
	if got := run("osaka").opened; len(got) != 1 || got[0] != "203.0.113.7:443" {
		t.Fatalf("osaka opened %v, want the unpinned stream by the work lane", got)
	}

	// No lane at all: the exit in use.
	if r.RouteOutbound(tcp4("10.9.0.2", "198.51.100.9", 41003, 443, tcpSYN)) {
		t.Fatal("a SYN of no lane went to the tunnel as a packet")
	}
	dial("tcp", "10.9.0.2:41003", "198.51.100.9:443")
	if got := run("tokyo").opened; len(got) != 1 || got[0] != "198.51.100.9:443" {
		t.Fatalf("tokyo opened %v, want the stream of no lane", got)
	}

	// The pinned application's UDP flow: datagrams by its lane too.
	if r.RouteOutbound(udp4("10.9.0.2", "198.51.100.9", 41002, 443)) {
		t.Fatal("a pinned application's UDP flow went to the tunnel as packets")
	}
	dial("udp", "10.9.0.2:41002", "198.51.100.9:443")
	if got := run("kobe").udpOpened; len(got) != 1 || got[0] != "198.51.100.9:443" {
		t.Fatalf("kobe opened datagrams %v, want the pinned application's flow", got)
	}

	// Asked at each new flow's first packet, and counted: the pinned two
	// are stream hits, the rest empty, nothing fell back.
	stats, on := l.appLaneStats()
	if !on || stats.Calls != 4 || stats.Hits != 2 || stats.Empty != 2 || stats.StreamHits != 2 || stats.Fallback != 0 {
		t.Fatalf("app lane stats: %+v (on %v), want calls/hits/empty/stream_hits/fallback 4/2/2/2/0", stats, on)
	}
}

// A closed application lane -- set to a node the config has not -- falls
// back to the default lane for its streams too, counted once at the
// opening, over the config lane its destination names; a closed config
// lane's stream is still refused.
func TestStreamRouterClosedAppLaneFallsBack(t *testing.T) {
	hold := make(chan struct{})
	defer close(hold)
	l, run := streamLaneClient(t, hold, nil)
	routing := &laneRouting{nets: []laneNet{
		{net: netip.MustParsePrefix("203.0.113.0/24"), lane: "work"},
	}}
	routing.setAppLane(pinnedTo(41000))
	l.setLanes(map[string]string{"work": "osaka"}, routing) // osaka never answers: work is closed
	if err := l.setAppLanes(map[string]string{"app-edge": "ghost"}); err != nil {
		t.Fatal(err)
	}

	inj := &fakeInjector{}
	r := newStreamRouter(inj, true, true)
	r.setOpener(l)
	r.setLaneRouting(routing)

	// The pinned application, to the work rule's address: a stream still,
	// by the default lane, as its packets would go.
	if r.RouteOutbound(tcp4("10.9.0.2", "203.0.113.7", 41000, 443, tcpSYN)) {
		t.Fatal("a closed application lane's SYN went to the tunnel as a packet")
	}
	c, err := r.DialFlow(context.Background(), "tcp", "10.9.0.2:41000", "203.0.113.7:443")
	if err != nil {
		t.Fatalf("a closed application lane's stream: %v", err)
	}
	c.Close()
	if got := run("tokyo").opened; len(got) != 1 || got[0] != "203.0.113.7:443" {
		t.Fatalf("tokyo opened %v, want the fallen-back stream", got)
	}
	stats, _ := l.appLaneStats()
	if stats.StreamHits != 1 || stats.Fallback != 1 {
		t.Fatalf("app lane stats: %+v, want stream_hits/fallback 1/1", stats)
	}
	if v, _ := laneViewOf(l, "app-edge"); !v.Closed || v.Fallback != 1 {
		t.Fatalf("the closed application lane: %+v", v)
	}

	// The config lane closed: no stream, the packet goes on to be refused,
	// and opening by it outright is refused, TCP and UDP alike. The
	// application lane's datagrams fall back as its streams do.
	if !r.RouteOutbound(tcp4("10.9.0.2", "203.0.113.7", 41001, 443, tcpSYN)) {
		t.Fatal("a closed config lane's SYN was taken as a stream")
	}
	if _, err := l.OpenStreamLane("work", "203.0.113.7:443"); !errors.Is(err, errLaneClosed) {
		t.Fatalf("a stream by a closed config lane: %v, want errLaneClosed", err)
	}
	if _, err := l.OpenUDPLane("work", "203.0.113.7:443"); !errors.Is(err, errLaneClosed) {
		t.Fatalf("datagrams by a closed config lane: %v, want errLaneClosed", err)
	}
	f, err := l.OpenUDPLane("app-edge", "198.51.100.9:443")
	if err != nil {
		t.Fatalf("a closed application lane's datagrams: %v", err)
	}
	f.Close()
	if got := run("tokyo").udpOpened; len(got) != 1 || got[0] != "198.51.100.9:443" {
		t.Fatalf("tokyo opened datagrams %v, want the fallen-back flow", got)
	}
	if stats, _ := l.appLaneStats(); stats.Fallback != 2 {
		t.Fatalf("app lane stats: %+v, want fallback 2", stats)
	}
}

// An application lane open on an exit that takes no streams keeps its
// connections as packets by that exit -- place puts them there -- rather
// than streams by the default lane; nothing falls back.
func TestStreamRouterAppLaneWithoutStreamsStaysPackets(t *testing.T) {
	l, run := streamLaneClient(t, nil, map[string]bool{"kobe": true})
	routing := &laneRouting{}
	routing.setAppLane(pinnedTo(41000))
	l.setLanes(nil, routing)
	if err := l.setAppLanes(map[string]string{"app-edge": "kobe"}); err != nil {
		t.Fatal(err)
	}
	waitLaneOn(t, l, "app-edge", "kobe")

	inj := &fakeInjector{}
	r := newStreamRouter(inj, true, true)
	r.setOpener(l)
	r.setLaneRouting(routing)
	if !r.RouteOutbound(tcp4("10.9.0.2", "198.51.100.9", 41000, 443, tcpSYN)) {
		t.Fatal("a pinned SYN whose lane takes no streams was taken as a stream")
	}
	if len(inj.got) != 0 || len(run("tokyo").opened) != 0 {
		t.Fatalf("the connection went elsewhere: engine %d packets, tokyo opened %v", len(inj.got), run("tokyo").opened)
	}
	// As a packet, place puts it on its lane's port.
	port, placed := l.place(tcp4("10.9.0.2", "198.51.100.9", 41000, 443, tcpSYN))
	if !placed || port == nil || port != run("kobe").port {
		t.Fatalf("place put the pinned packet on %v, %v; want kobe's port", port, placed)
	}
	stats, _ := l.appLaneStats()
	if stats.Calls != 2 || stats.Hits != 2 || stats.StreamHits != 1 || stats.Fallback != 0 {
		t.Fatalf("app lane stats: %+v, want calls/hits/stream_hits/fallback 2/2/1/0", stats)
	}
}
