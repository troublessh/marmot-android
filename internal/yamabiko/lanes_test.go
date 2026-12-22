// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/binary"
	"errors"
	"net"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/AFK-in-RL/tsubasa/relay"
)

func tcpPktTo(dst string, sport uint16, flags byte) []byte {
	p := tcpPkt(sport, flags)
	copy(p[16:20], net.ParseIP(dst).To4())
	binary.BigEndian.PutUint16(p[22:], 443)
	return p
}

// A lane's connections go by the node it is set to, and by no other: while
// that node has not answered they are refused, the default lane's go on as
// they did, and nothing of the lane's reaches the exit in use. Set to another
// node, the lane's new connections go there once it answers and those under
// way finish where they were; set to one that does not answer, it stays.
// Lanes set to the same node share its client, and a client is stopped only
// when no lane is set to it.
func TestALaneGoesByItsOwnExitOrNotAtAll(t *testing.T) {
	defer func(q, c time.Duration) { liveQuiet, liveRetireCheck = q, c }(liveQuiet, liveRetireCheck)
	liveQuiet, liveRetireCheck = 300*time.Millisecond, 50*time.Millisecond
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	dev := &fakeDev{in: make(chan []byte, 16), out: make(chan []byte, 16)}
	mux := newTunMux(dev)
	go func() { _ = mux.Run(ctx) }()

	port := mux.Port()
	mux.Activate(port)
	tokyo := &fakeRun{port: port}
	actx, stopA := context.WithCancel(ctx)
	if err := tokyo.Start(actx); err != nil {
		t.Fatal(err)
	}
	var mu sync.Mutex
	runs, builds := map[string]*fakeRun{}, map[string]int{}
	run := func(name string) *fakeRun { mu.Lock(); defer mu.Unlock(); return runs[name] }
	built := func(name string) int { mu.Lock(); defer mu.Unlock(); return builds[name] }
	answer := make(chan struct{})
	l := newLiveClient(ctx, mux, []string{"tokyo", "osaka", "kobe", "nowhere"}, true, tokyo, port, stopA, "tokyo")
	l.build = func(name string, p *tunPort) (relay.Transport, int, error) {
		mu.Lock()
		defer mu.Unlock()
		r := &fakeRun{port: p, fail: name == "nowhere"}
		if name == "osaka" {
			r.hold = answer
		}
		runs[name], builds[name] = r, builds[name]+1
		return r, 0, nil
	}
	lane := func() laneView {
		t.Helper()
		ls := l.Lanes()
		if len(ls) != 1 || ls[0].Name != "work" {
			t.Fatalf("lanes: %+v", ls)
		}
		return ls[0]
	}
	const theirs = "203.0.113.5" // an address the rules send by the lane

	nets, rest, err := splitLaneRules([]string{"cidr,203.0.113.0/24,work", "cidr,8.8.8.0/24,direct"}, map[string]string{"work": "osaka"})
	if err != nil || len(nets) != 1 || len(rest) != 1 {
		t.Fatalf("splitLaneRules: %v %v %v", nets, rest, err)
	}
	l.setLanes(map[string]string{"work": "osaka"}, &laneRouting{nets: nets})
	mux.Place(l.place)

	// osaka has not answered: the lane is closed.
	dev.in <- tcpPktTo(theirs, 41000, 0x02)
	dev.in <- tcpPkt(40000, 0x02)
	waitFor(t, "tokyo carrying the default lane's connection", func() bool { return tokyo.carried.Load() == 1 })
	if v := lane(); !v.Closed || v.On != "" || v.Exit != "osaka" || v.Refused != 1 || !v.Starting {
		t.Fatalf("a lane whose node has not answered: %+v", v)
	}
	if _, err := l.OpenStream(theirs + ":443"); !errors.Is(err, errLaneClosed) {
		t.Fatalf("a stream by a closed lane: %v", err)
	}
	if n := tokyo.carried.Load(); n != 1 {
		t.Fatalf("the exit in use carried %d packets, the lane's among them", n)
	}

	close(answer) // osaka answers
	waitFor(t, "the lane opening on osaka", func() bool { return lane().On == "osaka" })
	osaka := run("osaka")
	dev.in <- tcpPktTo(theirs, 41001, 0x02)
	waitFor(t, "osaka carrying the lane's connection", func() bool { return osaka.carried.Load() == 1 })

	// Set to kobe: new connections there, the one under way stays, osaka stops when it is quiet.
	res, err := l.MoveLane("work", "kobe")
	if err != nil || res.From != "osaka" || res.To != "kobe" || res.Lane != "work" || res.Carried != 1 {
		t.Fatalf("setting the lane to kobe: %+v %v", res, err)
	}
	kobe := run("kobe")
	kobe.streams.Store(1) // a stream open on it, so that it is not stopped below
	dev.in <- tcpPktTo(theirs, 41001, 0x10)
	dev.in <- tcpPktTo(theirs, 41002, 0x02)
	waitFor(t, "the connection under way staying on osaka", func() bool { return osaka.carried.Load() == 2 })
	waitFor(t, "the new connection going to kobe", func() bool { return kobe.carried.Load() == 1 })
	dev.in <- tcpPkt(40001, 0x02) // and one of no lane: by the exit in use, as before
	waitFor(t, "a connection of no lane staying on tokyo", func() bool { return tokyo.carried.Load() == 2 })
	if l.ActiveName() != "tokyo" || kobe.carried.Load() != 1 {
		t.Fatalf("setting a lane moved the exit in use: on %q, kobe carried %d", l.ActiveName(), kobe.carried.Load())
	}
	waitFor(t, "osaka stopping once no lane is set to it and it is quiet", func() bool { return osaka.stopped.Load() })

	// A node that does not answer, a lane there is not: nothing changes.
	if _, err := l.MoveLane("work", "nowhere"); err == nil || !strings.Contains(err.Error(), "still on kobe") {
		t.Fatalf("setting the lane to a node that does not answer: %v", err)
	}
	if v := lane(); v.On != "kobe" || v.Exit != "kobe" || v.Closed {
		t.Fatalf("the lane after that: %+v", v)
	}
	if _, err := l.MoveLane("rest", "kobe"); !errors.Is(err, errUnknownLane) {
		t.Fatalf("setting a lane there is not: %v", err)
	}

	// Set to the exit in use: the lane shares tokyo's client.
	if _, err := l.MoveLane("work", "tokyo"); err != nil || built("tokyo") != 0 {
		t.Fatalf("setting the lane to the exit in use: %v; %d clients built for it", err, built("tokyo"))
	}
	dev.in <- tcpPktTo(theirs, 41003, 0x02)
	waitFor(t, "tokyo carrying the lane's connection", func() bool { return tokyo.carried.Load() == 3 })
	// The exit in use moves to kobe, whose client still runs: no second one. tokyo is the lane's still.
	if _, err := l.Move("kobe"); err != nil || built("kobe") != 1 || l.ActiveName() != "kobe" {
		t.Fatalf("moving to kobe: %v; %d clients built for it; on %q", err, built("kobe"), l.ActiveName())
	}
	kobe.streams.Store(0)
	time.Sleep(2 * liveQuiet)
	if tokyo.stopped.Load() || kobe.stopped.Load() {
		t.Fatalf("a client some lane is set to was stopped (tokyo %v, kobe %v)", tokyo.stopped.Load(), kobe.stopped.Load())
	}
	// The config has no lanes any more: the address goes by the exit in use, and tokyo is left to stop.
	l.setLanes(nil, &laneRouting{})
	dev.in <- tcpPktTo(theirs, 41004, 0x02)
	waitFor(t, "an address of no lane going by the exit in use", func() bool { return kobe.carried.Load() == 2 })
	waitFor(t, "tokyo stopping once nothing is set to it", func() bool { return tokyo.stopped.Load() })
	if len(l.Lanes()) != 0 {
		t.Fatalf("lanes after the config dropped them: %+v", l.Lanes())
	}
}

// [lanes] is read with the rules that name its lanes, survives the form, and
// is refused where it cannot work.
func TestLanesInTheConfig(t *testing.T) {
	t.Setenv("TSUBASA_PASSWORD", "")
	const head = `
nodes = ["tsubasa://pw@198.51.100.1:443#tokyo", "tsubasa://pw@198.51.100.2:443#osaka"]
tun-addr = "10.9.0.2/24"
`
	good := head + `
[lanes]
Work = "osaka"

[route]
rules = ["suffix,example.org,work", "cidr,203.0.113.0/24,work", "cidr,8.8.8.0/24,direct", "suffix,example.com,direct"]
`
	d := mustDoc(t, good)
	if err := validateYamabikoDoc(d); err != nil {
		t.Fatalf("a config with a lane: %v", err)
	}
	lanes, routing, err := laneRoutingOf(d, nil)
	if err != nil || len(lanes) != 1 || lanes["work"] != "osaka" || len(routing.nets) != 1 {
		t.Fatalf("laneRoutingOf: %v %+v %v", lanes, routing, err)
	}
	if rules, err := nameRules(d, ""); err != nil {
		t.Fatalf("nameRules: %v", err)
	} else if _, rule := rules.Match("www.example.org"); rule == nil || rule.Lane != "work" {
		t.Fatalf("the rule on a name of the lane: %+v", rule)
	}
	// Through the form and back: the lane is still there, and the config still valid.
	d2 := mustDoc(t, composeTOML(fieldsFromDoc(d), ""))
	if err := validateYamabikoDoc(d2); err != nil {
		t.Fatalf("the config the form wrote: %v", err)
	}
	if lanes2, _ := lanesFromDoc(d2); len(lanes2) != 1 || lanes2["work"] != "osaka" {
		t.Fatalf("the lanes the form wrote: %v", lanes2)
	}
	// A lane set to a node the config has not is not refused: it is closed when run.
	if err := validateYamabikoDoc(mustDoc(t, head+"[lanes]\nwork = \"kobe\"\n")); err != nil {
		t.Fatalf("a lane set to a node that is not there: %v", err)
	}
	for name, bad := range map[string]string{
		"a rule naming a lane there is not": head + "[lanes]\nwork = \"osaka\"\n[route]\nrules = [\"suffix,example.org,play\"]\n",
		"an address rule naming one":        head + "[route]\nrules = [\"cidr,203.0.113.0/24,work\"]\n",
		"a lane named as a verdict":         head + "[lanes]\nproxy = \"osaka\"\n",
		"a lane set to nothing":             head + "[lanes]\nwork = \"\"\n",
		"lanes without nodes":               "password = \"pw\"\nserver = \"198.51.100.1:443\"\ntun-addr = \"10.9.0.2/24\"\n[lanes]\nwork = \"osaka\"\n",
		"lanes with the proxy":              "password = \"pw\"\nserver = \"198.51.100.1:443\"\nsocks-listen = \"127.0.0.1:1080\"\n[lanes]\nwork = \"osaka\"\n",
	} {
		if err := validateYamabikoDoc(mustDoc(t, bad)); err == nil {
			t.Errorf("%s: the config was let through", name)
		}
	}
}
