// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"bytes"
	"context"
	"log"
	"net"
	"net/netip"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/AFK-in-RL/tsubasa/crypto"
	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/tsubasa/sizing"
	"github.com/AFK-in-RL/yamabiko/internal/netstack"
)

type lockedBuffer struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (w *lockedBuffer) Write(p []byte) (int, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.b.Write(p)
}

func (w *lockedBuffer) String() string {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.b.String()
}

// SOCKS mode, idle: a proxy with nothing to send must keep its session. The
// originator reports an idle second with ErrNoPacket; a client that took that
// for a failed application side would end the session and handshake afresh
// every idle second. (This was the stream transport's bug; the packet client
// is the one that remains.)
func TestIdleSocksProxyKeepsItsSession(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	cfg := relay.Config{PSK: crypto.DerivePSK("idle socks test key, long enough"), MaxWire: 1452, Policy: sizing.Auto}

	sink, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer sink.Close()
	srvConn, err := net.ListenUDP("udp", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer srvConn.Close()
	go func() { _ = relay.NewServer(srvConn, sink.LocalAddr().(*net.UDPAddr), cfg).Run(ctx) }()

	ns, err := netstack.NewOriginator(1380, netip.MustParseAddr("10.9.0.2"), netip.MustParseAddr("1.1.1.1"),
		func([]byte) error { return nil })
	if err != nil {
		t.Fatal(err)
	}
	defer ns.Close()
	var logs lockedBuffer
	ccfg := cfg
	ccfg.Logger = log.New(&logs, "", 0)
	sc := relay.NewPacketClient(&originatorApp{ns: ns, q: make(chan []byte, 1)},
		[]*net.UDPAddr{srvConn.LocalAddr().(*net.UDPAddr)}, ccfg, 15*time.Second)
	if err := sc.Start(ctx); err != nil {
		t.Fatal(err)
	}
	time.Sleep(3 * time.Second) // three of the originator's idle periods
	if !sc.Stats().Secured {
		t.Fatalf("an idle proxy lost its session:\n%s", logs.String())
	}
	if n := strings.Count(logs.String(), "reconnected"); n != 0 {
		t.Fatalf("an idle proxy re-handshaked %d times in 3s:\n%s", n, logs.String())
	}
}
