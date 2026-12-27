// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"errors"
	"net/netip"
	"testing"

	"github.com/AFK-in-RL/yamabiko/internal/subscribe"
)

// A named further way and a named server resolve before the tunnel and
// answer from the last-known cache when DNS later fails — the reconnect
// whose resolver sits inside the half-open tunnel.
func TestResolveHostLastKnownCache(t *testing.T) {
	old := lookupHost
	defer func() { lookupHost = old }()
	hostCacheMu.Lock()
	hostCache = map[string][]netip.Addr{}
	hostCacheMu.Unlock()

	lookupHost = func(ctx context.Context, host string) ([]netip.Addr, error) {
		return []netip.Addr{netip.MustParseAddr("192.0.2.9"), netip.MustParseAddr("2001:db8::9")}, nil
	}
	if got := resolveHost(context.Background(), "Ways.Example"); len(got) != 2 {
		t.Fatalf("fresh resolve = %v", got)
	}
	lookupHost = func(ctx context.Context, host string) ([]netip.Addr, error) {
		return nil, errors.New("dns inside the tunnel")
	}
	if got := resolveHost(context.Background(), "ways.example"); len(got) != 2 || got[0].String() != "192.0.2.9" {
		t.Fatalf("last-known = %v, want the cached pair", got)
	}
	// resolvedWays: IP entries as-is, named ones at last-known, the
	// port kept; an unknown name contributes nothing, never a DNS wait.
	n := subscribe.Node{Also: "198.51.100.7,ways.example:15300,never.example"}
	ways := resolvedWays(n)
	if len(ways) != 3 {
		t.Fatalf("resolvedWays = %v, want IP + v4 + v6 of the named way", ways)
	}
	if ways[1].String() != "192.0.2.9:15300" || ways[2].String() != "[2001:db8::9]:15300" {
		t.Fatalf("named ways = %v", ways[1:])
	}
	// A named server likewise answers from cache.
	a, err := resolveServerAddr(context.Background(), "ways.example:15300")
	if err != nil || a.String() != "192.0.2.9:15300" {
		t.Fatalf("resolveServerAddr = %v, %v", a, err)
	}
}
