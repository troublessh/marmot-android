// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"context"
	"log"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/AFK-in-RL/yamabiko/internal/subscribe"
)

// Server and further-way (also=) names are resolved before the tunnel is
// built, and the last-known addresses are kept: on a reconnect, or a move
// to another node with the tunnel up, DNS for the server itself must not
// depend on the half-open tunnel it is trying to rebuild. A fresh lookup
// is tried first (bounded); the cache answers when it fails. On Android
// the app is outside its own VPN, so this is belt and braces there; on a
// desktop adapter, where the resolver may sit inside the tunnel, it is
// what keeps a move from deadlocking on its own DNS.
var (
	hostCacheMu sync.Mutex
	hostCache   = map[string][]netip.Addr{}
	// lookupHost is swapped in tests.
	lookupHost = func(ctx context.Context, host string) ([]netip.Addr, error) {
		return net.DefaultResolver.LookupNetIP(ctx, "ip", host)
	}
)

// resolveHost returns the host's addresses: fresh if DNS answers within
// the bound, else the last-known ones. An IP literal answers itself.
func resolveHost(ctx context.Context, host string) []netip.Addr {
	host = strings.ToLower(strings.TrimSpace(host))
	if a, err := netip.ParseAddr(host); err == nil {
		return []netip.Addr{a.Unmap()}
	}
	cctx, cancel := context.WithTimeout(ctx, 3*time.Second)
	ips, err := lookupHost(cctx, host)
	cancel()
	if err == nil && len(ips) > 0 {
		out := make([]netip.Addr, 0, len(ips))
		for _, ip := range ips {
			out = append(out, ip.Unmap())
		}
		hostCacheMu.Lock()
		hostCache[host] = out
		hostCacheMu.Unlock()
		return out
	}
	hostCacheMu.Lock()
	defer hostCacheMu.Unlock()
	if known := hostCache[host]; len(known) > 0 {
		log.Printf("yamabiko: resolving %s failed (%v): using its last-known addresses %v", host, err, known)
		return known
	}
	return nil
}

// cachedHost is the last-known addresses only: no DNS. Builds that happen
// with the tunnel up use this, so they never wait on a resolver inside it;
// prepare (before the tunnel) is what fills the cache.
func cachedHost(host string) []netip.Addr {
	host = strings.ToLower(strings.TrimSpace(host))
	if a, err := netip.ParseAddr(host); err == nil {
		return []netip.Addr{a.Unmap()}
	}
	hostCacheMu.Lock()
	defer hostCacheMu.Unlock()
	return hostCache[host]
}

// preResolve fills the last-known cache for the nodes' servers and named
// further ways, and the exits, before any tunnel exists.
func preResolve(ctx context.Context, nodes []subscribe.Node, addrs []*net.UDPAddr) {
	var wg sync.WaitGroup
	seen := map[string]bool{}
	var mu sync.Mutex
	one := func(host string) {
		host = strings.ToLower(strings.TrimSpace(host))
		if host == "" {
			return
		}
		if _, err := netip.ParseAddr(host); err == nil {
			return
		}
		mu.Lock()
		if seen[host] {
			mu.Unlock()
			return
		}
		seen[host] = true
		mu.Unlock()
		wg.Add(1)
		go func() {
			defer wg.Done()
			resolveHost(ctx, host)
		}()
	}
	for _, n := range nodes {
		if host, _, err := net.SplitHostPort(n.Server); err == nil {
			one(host)
		}
		for _, h := range n.AlsoHosts() {
			one(h.Host)
		}
	}
	wg.Wait()
}

// resolvedWays is a node's further ways as addresses: the IP entries, and
// the named ones at their last-known addresses (preResolve filled those
// before the tunnel; a name never resolved contributes nothing rather
// than a DNS wait inside the tunnel).
func resolvedWays(n subscribe.Node) []netip.AddrPort {
	out := n.Ways()
	for _, h := range n.AlsoHosts() {
		for _, ip := range cachedHost(h.Host) {
			out = append(out, netip.AddrPortFrom(ip, h.Port))
		}
	}
	return out
}

// resolveServerAddr is net.ResolveUDPAddr with the last-known cache
// behind it: a server name whose DNS fails (or would walk into the
// tunnel) still yields the address it had.
func resolveServerAddr(ctx context.Context, addr string) (*net.UDPAddr, error) {
	host, port, err := net.SplitHostPort(addr)
	if err != nil {
		return net.ResolveUDPAddr("udp", addr)
	}
	if _, err := netip.ParseAddr(host); err == nil {
		return net.ResolveUDPAddr("udp", addr)
	}
	ips := resolveHost(ctx, host)
	if len(ips) == 0 {
		return net.ResolveUDPAddr("udp", addr) // the resolver's own error, verbatim
	}
	pn, _ := strconv.Atoi(port)
	ip := ips[0]
	for _, c := range ips {
		if c.Is4() {
			ip = c
			break
		}
	}
	return net.UDPAddrFromAddrPort(netip.AddrPortFrom(ip, uint16(pn))), nil
}
