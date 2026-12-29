// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"net/netip"
	"sync"
	"time"
)

const sentinelQueryTTL = 30 * time.Second

// sentinelDNS rewrites plain UDP/53 (and TCP/53 fallback) queries aimed at a private TUN-subnet
// sentinel address (e.g. 10.9.0.1) to the real IPv4 upstream DNS after
// desk.RouteOutbound has had the first look (so .internal, block, and cache
// answers stay direct from sentinel:53). Because Android receives only the
// sentinel address, neither Private DNS (DoT) nor browsers (DoH auto-upgrade)
// match public resolvers like 1.1.1.1 or 8.8.8.8.
type sentinelDNS struct {
	mu      sync.Mutex
	enabled bool
	fake    [4]byte
	real    [4]byte
	pending map[uint32]time.Time // protocol<<16 | client port
}

func (s *sentinelDNS) configure(fake, real netip.Addr) {
	if !fake.Is4() || !real.Is4() || fake == real {
		return
	}
	s.mu.Lock()
	s.enabled = true
	s.fake = fake.As4()
	s.real = real.As4()
	s.pending = make(map[uint32]time.Time)
	s.mu.Unlock()
}

// rewriteOutbound rewrites UDP/53 packets aimed at s.fake to s.real in place.
// RouteOutbound sits in the router chain right after the desk: questions the
// desk answers itself never reach here, and the rest are pointed at the real
// upstream before the direct and streams routers can take them for the
// sentinel address itself (streams.udp would otherwise open a stream to it).
func (s *sentinelDNS) RouteOutbound(pkt []byte) bool {
	s.rewriteOutbound(pkt)
	return true
}

func (s *sentinelDNS) RouteInbound([]byte) bool { return true }

func (s *sentinelDNS) rewriteOutbound(pkt []byte) bool {
	if len(pkt) < 28 || pkt[0]>>4 != 4 || pkt[9] != 17 && pkt[9] != 6 {
		return false
	}
	ihl := int(pkt[0]&0x0f) * 4
	if ihl < 20 || len(pkt) < ihl+8 {
		return false
	}
	dstPort := uint16(pkt[ihl+2])<<8 | uint16(pkt[ihl+3])
	if dstPort != 53 {
		return false
	}
	s.mu.Lock()
	if !s.enabled || [4]byte(pkt[16:20]) != s.fake {
		s.mu.Unlock()
		return false
	}
	srcPort := uint16(pkt[ihl])<<8 | uint16(pkt[ihl+1])
	now := time.Now()
	if len(s.pending) > 256 {
		for k, exp := range s.pending {
			if now.After(exp) {
				delete(s.pending, k)
			}
		}
	}
	s.pending[uint32(pkt[9])<<16|uint32(srcPort)] = now.Add(sentinelQueryTTL)
	real := s.real
	s.mu.Unlock()

	copy(pkt[16:20], real[:])
	if pkt[9] == 17 {
		// Clear UDP checksum (RFC 768 allows zero for IPv4 UDP).
		pkt[ihl+6], pkt[ihl+7] = 0, 0
	} else {
		updateTCPChecksum(pkt, ihl)
	}
	updateIPv4HeaderChecksum(pkt[:ihl])
	return true
}

// rewriteInbound restores s.fake as source IP for replies to tracked sentinel queries.
func (s *sentinelDNS) rewriteInbound(pkt []byte) bool {
	if len(pkt) < 28 || pkt[0]>>4 != 4 || pkt[9] != 17 && pkt[9] != 6 {
		return false
	}
	ihl := int(pkt[0]&0x0f) * 4
	if ihl < 20 || len(pkt) < ihl+8 {
		return false
	}
	srcPort := uint16(pkt[ihl])<<8 | uint16(pkt[ihl+1])
	if srcPort != 53 {
		return false
	}
	dstPort := uint16(pkt[ihl+2])<<8 | uint16(pkt[ihl+3])
	s.mu.Lock()
	if !s.enabled || [4]byte(pkt[12:16]) != s.real {
		s.mu.Unlock()
		return false
	}
	key := uint32(pkt[9])<<16 | uint32(dstPort)
	exp, ok := s.pending[key]
	if !ok || time.Now().After(exp) {
		delete(s.pending, key)
		s.mu.Unlock()
		return false
	}
	if pkt[9] == 17 {
		delete(s.pending, key) // one question, one answer
	} else {
		s.pending[key] = time.Now().Add(sentinelQueryTTL) // a TCP flow: keep it while it talks
	}
	fake := s.fake
	s.mu.Unlock()

	copy(pkt[12:16], fake[:])
	if pkt[9] == 17 {
		pkt[ihl+6], pkt[ihl+7] = 0, 0
	} else {
		updateTCPChecksum(pkt, ihl)
	}
	updateIPv4HeaderChecksum(pkt[:ihl])
	return true
}

func updateIPv4HeaderChecksum(h []byte) {
	h[10], h[11] = 0, 0
	var sum uint32
	for i := 0; i+1 < len(h); i += 2 {
		sum += uint32(h[i])<<8 | uint32(h[i+1])
	}
	if len(h)%2 == 1 {
		sum += uint32(h[len(h)-1]) << 8
	}
	for sum>>16 != 0 {
		sum = (sum & 0xffff) + (sum >> 16)
	}
	cs := ^uint16(sum)
	h[10], h[11] = byte(cs>>8), byte(cs)
}

// updateTCPChecksum recomputes the TCP checksum (pseudo-header included)
// after an address rewrite; unlike UDP it may not be left zero.
func updateTCPChecksum(pkt []byte, ihl int) {
	if len(pkt) < ihl+20 {
		return
	}
	seg := pkt[ihl:]
	seg[16], seg[17] = 0, 0
	var sum uint32
	for i := 12; i < 20; i += 2 {
		sum += uint32(pkt[i])<<8 | uint32(pkt[i+1])
	}
	sum += 6 + uint32(len(seg))
	for i := 0; i+1 < len(seg); i += 2 {
		sum += uint32(seg[i])<<8 | uint32(seg[i+1])
	}
	if len(seg)%2 == 1 {
		sum += uint32(seg[len(seg)-1]) << 8
	}
	for sum>>16 != 0 {
		sum = (sum & 0xffff) + (sum >> 16)
	}
	cs := ^uint16(sum)
	seg[16], seg[17] = byte(cs>>8), byte(cs)
}
