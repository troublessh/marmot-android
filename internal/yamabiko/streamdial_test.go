// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"testing"

	"github.com/AFK-in-RL/tsubasa/relay"
)

type fakeOpener struct {
	avail  bool
	err    error
	opened []string
}

func (f *fakeOpener) StreamsAvailable() bool { return f.avail }
func (f *fakeOpener) OpenStream(addr string) (net.Conn, error) {
	f.opened = append(f.opened, addr)
	if f.err != nil {
		return nil, f.err
	}
	a, b := net.Pipe()
	b.Close()
	return a, nil
}

type countingDialer struct{ n int }

func (d *countingDialer) DialContext(context.Context, string, string) (net.Conn, error) {
	d.n++
	a, b := net.Pipe()
	b.Close()
	return a, nil
}

func TestSocksDialsGoAsStreamsWhenTheExitTakesThem(t *testing.T) {
	for _, tc := range []struct {
		name          string
		opener        *fakeOpener
		wantStreams   int
		wantNetstack  int
		wantErr       bool
		network, addr string
	}{
		{"exit takes streams", &fakeOpener{avail: true}, 1, 0, false, "tcp", "example.com:443"},
		{"exit does not", &fakeOpener{avail: false}, 0, 1, false, "tcp", "example.com:443"},
		{"taken back meanwhile", &fakeOpener{avail: true, err: relay.ErrNoStreams}, 1, 1, false, "tcp", "example.com:443"},
		{"stream refused", &fakeOpener{avail: true, err: errors.New("address too long")}, 1, 0, true, "tcp", "example.com:443"},
		{"not tcp", &fakeOpener{avail: true}, 0, 1, false, "udp", "example.com:53"},
	} {
		ns := &countingDialer{}
		d := streamDialer{streams: tc.opener, fallback: ns}
		c, err := d.DialContext(context.Background(), tc.network, tc.addr)
		if (err != nil) != tc.wantErr {
			t.Fatalf("%s: err %v", tc.name, err)
		}
		if c != nil {
			c.Close()
		}
		if len(tc.opener.opened) != tc.wantStreams || ns.n != tc.wantNetstack {
			t.Fatalf("%s: %d streams, %d netstack dials; want %d, %d", tc.name, len(tc.opener.opened), ns.n, tc.wantStreams, tc.wantNetstack)
		}
		if tc.wantStreams > 0 && tc.opener.opened[0] != tc.addr {
			t.Fatalf("%s: stream to %q, want %q", tc.name, tc.opener.opened[0], tc.addr)
		}
	}
	ns := &countingDialer{}
	if _, err := (streamDialer{fallback: ns}).DialContext(context.Background(), "tcp", "x:1"); err != nil || ns.n != 1 {
		t.Fatalf("a transport without streams: err %v, %d netstack dials", err, ns.n)
	}
}

// What is for the adapter's own network goes as packets whatever the exit
// takes: a stream is opened by the exit, and whoever is at the other end
// would see the exit's address where this end's belongs.
func TestTheAdaptersOwnNetworkGoesAsPackets(t *testing.T) {
	r := newStreamRouter(nil, true, false)
	r.setOpener(&fakeOpener{avail: true})
	r.own = netip.MustParsePrefix("10.9.0.0/24")
	if r.available(false, netip.MustParseAddr("10.9.0.3"), "") {
		t.Fatal("a connection to the adapter's own network would go as a stream")
	}
	if !r.available(false, netip.MustParseAddr("192.0.2.1"), "") {
		t.Fatal("a connection beyond the adapter's network would not go as a stream")
	}
	// Its IPv6 network too, where IPv6 is carried.
	if !r.available(false, netip.MustParseAddr("fd09::3"), "") {
		t.Fatal("with no IPv6 network of the adapter's, a connection to an IPv6 address would not go as a stream")
	}
	r.own6 = netip.MustParsePrefix("fd09::/64")
	if r.available(false, netip.MustParseAddr("fd09::3"), "") || !r.available(false, netip.MustParseAddr("2001:db8::1"), "") {
		t.Fatal("the adapter's IPv6 network is not what goes as packets")
	}
}
