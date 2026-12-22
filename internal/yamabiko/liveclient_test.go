// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"encoding/binary"
	"errors"
	"net"
	"sync/atomic"
	"testing"
	"time"

	"github.com/AFK-in-RL/tsubasa/link"
	"github.com/AFK-in-RL/tsubasa/relay"
)

// fakeDev feeds packets to a TunMux and takes what it writes.
type fakeDev struct{ in, out chan []byte }

func (f *fakeDev) ReadPacket() ([]byte, error) {
	select {
	case p := <-f.in:
		return p, nil
	case <-time.After(20 * time.Millisecond):
		return nil, relay.ErrNoPacket
	}
}
func (f *fakeDev) WritePacket(p []byte) error { f.out <- append([]byte(nil), p...); return nil }
func (f *fakeDev) Close() error               { return nil }

// fakeRun is a client: it reads its port, counting what it carries, until
// stopped; Start fails when told to.
type fakeRun struct {
	port    *tunPort
	fail    bool
	hold    chan struct{} // when set, Start waits for it to close: an exit that has not answered yet
	carried atomic.Int64
	stopped atomic.Bool
	streams atomic.Int64
}

func (f *fakeRun) StreamsOpen() int { return int(f.streams.Load()) }

func (f *fakeRun) Start(ctx context.Context) error {
	if f.fail {
		return errors.New("no answer")
	}
	if f.hold != nil {
		select {
		case <-f.hold:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	context.AfterFunc(ctx, func() { f.stopped.Store(true) })
	go func() {
		for ctx.Err() == nil {
			if _, err := f.port.ReadPacket(); err == nil {
				f.carried.Add(1)
			}
		}
	}()
	return nil
}
func (f *fakeRun) Stats() relay.Stats     { return relay.Stats{} }
func (f *fakeRun) Hops() []link.HopStatus { return nil }
func (f *fakeRun) ActiveServer() int      { return 0 }
func (f *fakeRun) ServerCount() int       { return 1 }
func (f *fakeRun) SwitchTo(int) error     { return nil }

func tcpPkt(sport uint16, flags byte) []byte {
	p := make([]byte, 40)
	p[0], p[9] = 0x45, 6
	copy(p[12:16], net.ParseIP("10.9.0.2").To4())
	copy(p[16:20], net.ParseIP("1.1.1.1").To4())
	binary.BigEndian.PutUint16(p[20:], sport)
	binary.BigEndian.PutUint16(p[22:], 443)
	p[32], p[33] = 5<<4, flags
	return p
}

func waitFor(t *testing.T, what string, ok func() bool) {
	t.Helper()
	for end := time.Now().Add(3 * time.Second); time.Now().Before(end); time.Sleep(10 * time.Millisecond) {
		if ok() {
			return
		}
	}
	t.Fatalf("%s did not happen", what)
}

// A move to an exit that does not answer changes nothing; one to an exit
// that does takes new connections there, leaves those under way on the old
// client, and stops the old client once they have gone quiet.
func TestLiveClientMovesBeforeItBreaks(t *testing.T) {
	defer func(q, c time.Duration) { liveQuiet, liveRetireCheck = q, c }(liveQuiet, liveRetireCheck)
	liveQuiet, liveRetireCheck = 300*time.Millisecond, 50*time.Millisecond
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	dev := &fakeDev{in: make(chan []byte, 16), out: make(chan []byte, 16)}
	mux := newTunMux(dev)
	go func() { _ = mux.Run(ctx) }()

	port := mux.Port()
	mux.Activate(port)
	a := &fakeRun{port: port}
	actx, stopA := context.WithCancel(ctx)
	if err := a.Start(actx); err != nil {
		t.Fatal(err)
	}
	runs := map[string]*fakeRun{}
	l := newLiveClient(ctx, mux, []string{"tokyo", "osaka", "nowhere"}, true, a, port, stopA, "tokyo")
	l.build = func(name string, p *tunPort) (relay.Transport, int, error) {
		r := &fakeRun{port: p, fail: name == "nowhere"}
		runs[name] = r
		return r, 0, nil
	}

	dev.in <- tcpPkt(40000, 0x02) // a download begins on tokyo
	waitFor(t, "tokyo carrying the first connection", func() bool { return a.carried.Load() == 1 })

	if _, err := l.Move("nowhere"); err == nil || l.ActiveName() != "tokyo" {
		t.Fatalf("a move to an exit that does not answer: %v, now on %q", err, l.ActiveName())
	}
	dev.in <- tcpPkt(39999, 0x02) // a connection begun after it still goes to tokyo
	waitFor(t, "a new connection staying on tokyo after a failed move", func() bool { return a.carried.Load() == 2 })
	if _, err := l.Move("kyoto"); !errors.Is(err, errUnknownTarget) {
		t.Fatalf("a move to a name that is not there: %v", err)
	}
	a.streams.Store(1) // and one that the exit opened: a stream, no flow of packets
	res, err := l.Move("osaka")
	if err != nil || l.ActiveName() != "osaka" || res.From != "tokyo" || res.Carried != 3 {
		t.Fatalf("move: %+v, %v, now on %q", res, err, l.ActiveName())
	}
	osaka := runs["osaka"]
	dev.in <- tcpPkt(40000, 0x10) // the download goes on, on tokyo
	dev.in <- tcpPkt(40001, 0x02) // a new connection, on osaka
	waitFor(t, "the download staying on tokyo", func() bool { return a.carried.Load() == 3 })
	waitFor(t, "the new connection going to osaka", func() bool { return osaka.carried.Load() == 1 })
	// Two flows and the stream are finishing on tokyo.
	if f := l.Finishing(); len(f) != 1 || f[0]["name"] != "tokyo" || f[0]["connections"] != 3 {
		t.Fatalf("finishing: %v", f)
	}
	// A stream still open on tokyo keeps it, quiet or not.
	time.Sleep(2 * liveQuiet)
	if a.stopped.Load() {
		t.Fatal("tokyo stopped with a stream open on it")
	}
	a.streams.Store(0)
	// Quiet for longer than liveQuiet: tokyo is stopped.
	waitFor(t, "tokyo stopping once quiet", func() bool { return a.stopped.Load() })
	if len(l.Finishing()) != 0 {
		t.Fatalf("still finishing: %v", l.Finishing())
	}
	dev.in <- tcpPkt(40000, 0x10) // the old connection wakes: it goes to osaka now
	waitFor(t, "a woken connection going to osaka", func() bool { return osaka.carried.Load() == 2 })
	if res, err := l.Move("osaka"); err != nil || !res.Already {
		t.Fatalf("a move to where it is: %+v %v", res, err)
	}
}
