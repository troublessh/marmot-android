// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"testing"

	"github.com/AFK-in-RL/tsubasa/relay"
)

func TestAppLaneStandsOverNetRules(t *testing.T) {
	r := &laneRouting{
		nets:    []laneNet{{net: netip.MustParsePrefix("203.0.113.0/24"), lane: "work"}},
		appLane: func([]byte) string { return "app-edge" },
	}
	pkt := make([]byte, 20)
	pkt[0] = 0x45
	copy(pkt[16:20], []byte{203, 0, 113, 7})
	if got := r.ofPacket(pkt); got != "app-edge" {
		t.Errorf("ofPacket = %q, want app-edge (application over network rule)", got)
	}
	r.appLane = func([]byte) string { return "" }
	if got := r.ofPacket(pkt); got != "work" {
		t.Errorf("ofPacket = %q, want work (network rule when no app lane)", got)
	}
}

// The callback's answers are counted: asked, named a lane, named none. A
// binding that never reaches the callback leaves calls at zero.
func TestAppLaneCounters(t *testing.T) {
	lane := "app-edge"
	r := &laneRouting{
		nets: []laneNet{{net: netip.MustParsePrefix("203.0.113.0/24"), lane: "work"}},
	}
	r.setAppLane(func([]byte) string { return lane })
	pkt := tcpPktTo("203.0.113.7", 41000, 0x02)
	if got := r.ofPacket(pkt); got != "app-edge" {
		t.Fatalf("ofPacket = %q, want app-edge", got)
	}
	lane = ""
	if got := r.ofPacket(pkt); got != "work" {
		t.Fatalf("ofPacket = %q, want work (empty falls back to the rules)", got)
	}
	if c := r.counters; c.calls.Load() != 2 || c.hits.Load() != 1 || c.empty.Load() != 1 {
		t.Fatalf("counters: calls %d hits %d empty %d, want 2/1/1",
			c.calls.Load(), c.hits.Load(), c.empty.Load())
	}
}

// appLaneClient is a liveClient on tokyo, with osaka and kobe to bring up
// beside it. holdOsaka, where given, keeps osaka from answering.
func appLaneClient(t *testing.T, holdOsaka chan struct{}) *liveClient {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	dev := &fakeDev{in: make(chan []byte, 16), out: make(chan []byte, 16)}
	mux := newTunMux(dev)
	go func() { _ = mux.Run(ctx) }()
	port := mux.Port()
	mux.Activate(port)
	tokyo := &fakeRun{port: port}
	actx, stop := context.WithCancel(ctx)
	if err := tokyo.Start(actx); err != nil {
		t.Fatal(err)
	}
	l := newLiveClient(ctx, mux, []string{"tokyo", "osaka", "kobe"}, true, tokyo, port, stop, "tokyo")
	l.build = func(name string, p *tunPort) (relay.Transport, int, error) {
		r := &fakeRun{port: p}
		if name == "osaka" && holdOsaka != nil {
			r.hold = holdOsaka
		}
		return r, 0, nil
	}
	return l
}

func laneViewOf(l *liveClient, name string) (laneView, bool) {
	for _, v := range l.Lanes() {
		if v.Name == name {
			return v, true
		}
	}
	return laneView{}, false
}

func waitLaneOn(t *testing.T, l *liveClient, lane, exit string) {
	t.Helper()
	waitFor(t, "lane "+lane+" on "+exit, func() bool {
		v, ok := laneViewOf(l, lane)
		return ok && v.On == exit && !v.Closed
	})
}

// A hot update sets, changes and removes application lanes alone: the
// config's lanes, the default lane and the routing stand, a config reload
// does not drop the application lanes or the callback, and app-* entries in
// the config only seed the set until the control plane first speaks.
func TestSetAppLanesMergesAndPreservesConfigLanes(t *testing.T) {
	l := appLaneClient(t, nil)
	routing := &laneRouting{
		nets: []laneNet{{net: netip.MustParsePrefix("203.0.113.0/24"), lane: "work"}},
	}
	routing.setAppLane(func([]byte) string { return "app-edge" })
	pkt := tcpPkt(41000, 0x02)

	// The config seeds an application lane; the hot update then owns the set.
	l.setLanes(map[string]string{"work": "osaka", "app-edge": "kobe"}, routing)
	waitLaneOn(t, l, "work", "osaka")
	waitLaneOn(t, l, "app-edge", "kobe")
	if err := l.setAppLanes(map[string]string{}); err != nil {
		t.Fatal(err)
	}
	if _, ok := laneViewOf(l, "app-edge"); ok {
		t.Fatal("an empty set did not remove the seeded application lane")
	}
	if v, _ := laneViewOf(l, "work"); v.On != "osaka" {
		t.Fatalf("the config lane after clearing the application lanes: %+v", v)
	}

	// Set, change and add application lanes; work and the routing stand.
	if err := l.setAppLanes(map[string]string{"app-edge": "kobe"}); err != nil {
		t.Fatal(err)
	}
	waitLaneOn(t, l, "app-edge", "kobe")
	if err := l.setAppLanes(map[string]string{"app-edge": "tokyo", "app-mail": "kobe"}); err != nil {
		t.Fatal(err)
	}
	waitLaneOn(t, l, "app-edge", "tokyo")
	waitLaneOn(t, l, "app-mail", "kobe")
	if v, _ := laneViewOf(l, "work"); v.On != "osaka" || v.Exit != "osaka" {
		t.Fatalf("the config lane after hot updates: %+v", v)
	}
	if l.ActiveName() != "tokyo" {
		t.Fatalf("the default lane moved: on %q", l.ActiveName())
	}
	if l.routing.Load() != routing || routing.ofPacket(pkt) != "app-edge" {
		t.Fatal("the routing or its callback was lost to a hot update")
	}
	calls := routing.counters.calls.Load()

	// A config reload: the config's lanes are the file's, the application
	// lanes, the callback and its counters survive it, and a stale app-*
	// entry in the file does not override the hot set.
	reloaded := &laneRouting{nets: routing.nets} // as reloadNames builds it: no callback
	l.setLanes(map[string]string{"work": "tokyo", "app-edge": "osaka"}, reloaded)
	waitLaneOn(t, l, "work", "tokyo")
	if v, ok := laneViewOf(l, "app-edge"); !ok || v.Exit != "tokyo" || v.On != "tokyo" {
		t.Fatalf("the application lane after a config reload: %+v (there %v)", v, ok)
	}
	if _, ok := laneViewOf(l, "app-mail"); !ok {
		t.Fatal("a config reload dropped an application lane")
	}
	if reloaded.appLane == nil || reloaded.ofPacket(pkt) != "app-edge" {
		t.Fatal("a config reload dropped the application-lane callback")
	}
	if reloaded.counters == nil || reloaded.counters.calls.Load() != calls+1 {
		t.Fatal("a config reload dropped the application-lane counters")
	}

	// A set that is not application lanes, or sets one to no node, is
	// refused whole: nothing changes.
	for _, bad := range []map[string]string{
		{"work": "kobe"},
		{"app-": "kobe"},
		{"app-edge": ""},
		{"app-edge": "  "},
	} {
		if err := l.setAppLanes(bad); err == nil {
			t.Errorf("setAppLanes(%v) was let through", bad)
		}
	}
	if v, _ := laneViewOf(l, "app-edge"); v.Exit != "tokyo" {
		t.Fatalf("a refused set changed the application lanes: %+v", v)
	}
}

// A closed application lane -- set to a node the config has not -- falls
// back to the default lane, by packet and by connection, and is counted; a
// closed config lane is still refused.
func TestClosedAppLaneFallsBackToDefault(t *testing.T) {
	hold := make(chan struct{})
	defer close(hold)
	l := appLaneClient(t, hold)
	routing := &laneRouting{nets: []laneNet{
		{net: netip.MustParsePrefix("203.0.113.0/24"), lane: "work"},
		{net: netip.MustParsePrefix("198.51.100.0/24"), lane: "app-edge"},
	}}
	// The pinned application, except where the work rule is to speak.
	routing.setAppLane(func(pkt []byte) string {
		if len(pkt) >= 20 && pkt[16] == 203 {
			return ""
		}
		return "app-edge"
	})
	l.setLanes(map[string]string{"work": "osaka"}, routing) // osaka never answers: work is closed
	if err := l.setAppLanes(map[string]string{"app-edge": "ghost"}); err != nil {
		t.Fatalf("a lane set to a node the config has not: %v", err)
	}

	// By packet: the default lane's, which the mux has already.
	if port, placed := l.place(tcpPkt(41000, 0x02)); placed || port != nil {
		t.Fatalf("a closed application lane's packet placed on %v, %v; want the default lane", port, placed)
	}
	// By connection: the default lane's client.
	r, err := l.runTo("198.51.100.7:443")
	if err != nil || r == nil || r.name != "tokyo" {
		t.Fatalf("a closed application lane's connection: %v, %v; want tokyo", r, err)
	}
	stats, on := l.appLaneStats()
	if !on || stats.Calls != 1 || stats.Hits != 1 || stats.Empty != 0 || stats.Fallback != 2 {
		t.Fatalf("app lane stats: %+v (on %v), want calls/hits/empty/fallback 1/1/0/2", stats, on)
	}
	if v, _ := laneViewOf(l, "app-edge"); !v.Closed || v.Fallback != 2 || v.Refused != 0 || v.Problem != "not a node of the config" {
		t.Fatalf("the closed application lane: %+v", v)
	}

	// The config lane closed is refused, by packet and by connection.
	if port, placed := l.place(tcpPktTo("203.0.113.5", 41001, 0x02)); !placed || port != nil {
		t.Fatalf("a closed config lane's packet placed on %v, %v; want refused", port, placed)
	}
	if _, err := l.runTo("203.0.113.5:443"); !errors.Is(err, errLaneClosed) {
		t.Fatalf("a closed config lane's connection: %v, want errLaneClosed", err)
	}
	if v, _ := laneViewOf(l, "work"); !v.Closed || v.Refused != 2 || v.Fallback != 0 {
		t.Fatalf("the closed config lane: %+v", v)
	}
	if stats, _ := l.appLaneStats(); stats.Fallback != 2 {
		t.Fatalf("a refused config lane counted a fallback: %+v", stats)
	}
}

// POST /app-lanes over the control plane: the whole set at once, the status
// back, the config's lanes preserved, and a bad set refused 400.
func TestAppLanesControlEndpoint(t *testing.T) {
	l := appLaneClient(t, nil)
	routing := &laneRouting{}
	routing.setAppLane(func([]byte) string { return "app-edge" })
	l.setLanes(map[string]string{"work": "osaka"}, routing)
	waitLaneOn(t, l, "work", "osaka")
	h := newControl(l, []string{"tokyo", "osaka", "kobe"}, "", nil, nil, nil, nil, nil, nil)
	do := func(method, target, body string) (int, map[string]any) {
		t.Helper()
		req := httptest.NewRequest(method, "http://127.0.0.1"+target, strings.NewReader(body))
		req.RemoteAddr = "127.0.0.1:1234"
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		var m map[string]any
		_ = json.Unmarshal(rec.Body.Bytes(), &m)
		return rec.Code, m
	}

	code, m := do(http.MethodPost, "/app-lanes", `{"lanes":{"app-edge":"kobe"}}`)
	if code != http.StatusOK {
		t.Fatalf("POST /app-lanes: %d %v", code, m)
	}
	if _, ok := m["app_lane"]; !ok {
		t.Fatalf("the status has no app_lane: %v", m)
	}
	if lanes, ok := m["lanes"].([]any); !ok || len(lanes) != 2 {
		t.Fatalf("the status lanes: %v, want work and app-edge", m["lanes"])
	}
	waitLaneOn(t, l, "app-edge", "kobe")
	if v, _ := laneViewOf(l, "work"); v.On != "osaka" {
		t.Fatalf("the config lane after POST /app-lanes: %+v", v)
	}

	for _, bad := range []string{
		`{"lanes":{"work":"kobe"}}`,    // not an application lane
		`{"lanes":{"app-edge":""}}`,    // set to no node
		`{}`,                           // no lanes at all
		`{"lanes":null}`,               // nor here: {} of lanes is the clear
		`{"lanes":{"app-edge":1}}`,     // not a node name
		`{"lane":{"app-edge":"kobe"}}`, // unknown field
		`not json`,
	} {
		if code, _ := do(http.MethodPost, "/app-lanes", bad); code != http.StatusBadRequest {
			t.Errorf("POST /app-lanes %s: %d, want 400", bad, code)
		}
	}
	if code, _ := do(http.MethodGet, "/app-lanes", ""); code != http.StatusMethodNotAllowed {
		t.Errorf("GET /app-lanes: %d, want 405", code)
	}
	if v, _ := laneViewOf(l, "app-edge"); v.Exit != "kobe" {
		t.Fatalf("a refused POST changed the application lanes: %+v", v)
	}

	// Clearing, then a packet of the pinned application falls back, and the
	// status counts it.
	if code, _ := do(http.MethodPost, "/app-lanes", `{"lanes":{}}`); code != http.StatusOK {
		t.Fatalf("POST /app-lanes clearing: %d", code)
	}
	if _, ok := laneViewOf(l, "app-edge"); ok {
		t.Fatal("clearing left the application lane")
	}
	if _, placed := l.place(tcpPkt(41000, 0x02)); placed {
		t.Fatal("a packet of an application lane no longer set was not the default lane's")
	}
	code, m = do(http.MethodGet, "/status", "")
	stats, _ := m["app_lane"].(map[string]any)
	if code != http.StatusOK || stats["calls"] != float64(1) || stats["hits"] != float64(1) || stats["stream_hits"] != float64(0) || stats["fallback"] != float64(1) {
		t.Fatalf("GET /status app_lane: %d %v, want calls/hits/stream_hits/fallback 1/1/0/1", code, m["app_lane"])
	}
}
