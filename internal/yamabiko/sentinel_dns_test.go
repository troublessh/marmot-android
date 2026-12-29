package yamabiko

import (
	"net/netip"
	"testing"
)

func TestSentinelDNSRewriteRoundTrip(t *testing.T) {
	var s sentinelDNS
	fake := netip.MustParseAddr("10.9.0.1")
	real := netip.MustParseAddr("1.1.1.1")
	s.configure(fake, real)

	// Build minimal IPv4/UDP query 10.9.0.2:45678 -> 10.9.0.1:53
	q := make([]byte, 28)
	q[0] = 0x45
	q[9] = 17
	copy(q[12:16], []byte{10, 9, 0, 2})
	copy(q[16:20], []byte{10, 9, 0, 1})
	q[20], q[21] = 45678>>8, 45678&0xff
	q[22], q[23] = 0, 53

	if !s.rewriteOutbound(q) {
		t.Fatal("expected outbound sentinel query to be rewritten")
	}
	if got := netip.AddrFrom4([4]byte(q[16:20])); got != real {
		t.Fatalf("dst = %v, want %v", got, real)
	}

	// Build matching reply 1.1.1.1:53 -> 10.9.0.2:45678
	r := make([]byte, 28)
	r[0] = 0x45
	r[9] = 17
	copy(r[12:16], []byte{1, 1, 1, 1})
	copy(r[16:20], []byte{10, 9, 0, 2})
	r[20], r[21] = 0, 53
	r[22], r[23] = 45678>>8, 45678&0xff

	if !s.rewriteInbound(r) {
		t.Fatal("expected inbound reply to be rewritten back to sentinel")
	}
	if got := netip.AddrFrom4([4]byte(r[12:16])); got != fake {
		t.Fatalf("src = %v, want %v", got, fake)
	}

	// Non-tracked reply should not be rewritten.
	if s.rewriteInbound(r) {
		t.Fatal("expected already-consumed reply not to be rewritten again")
	}
}

func TestSentinelDNSTCPFallback(t *testing.T) {
	var s sentinelDNS
	fake := netip.MustParseAddr("10.9.0.1")
	real := netip.MustParseAddr("1.1.1.1")
	s.configure(fake, real)

	// TCP SYN 10.9.0.2:45679 -> 10.9.0.1:53 (40-byte packet)
	q := make([]byte, 40)
	q[0] = 0x45
	q[9] = 6
	copy(q[12:16], []byte{10, 9, 0, 2})
	copy(q[16:20], []byte{10, 9, 0, 1})
	q[20], q[21] = 45679>>8, 45679&0xff
	q[22], q[23] = 0, 53
	q[32] = 0x50 // data offset 5
	q[33] = 0x02 // SYN
	if !s.rewriteOutbound(q) {
		t.Fatal("expected TCP sentinel packet to be rewritten")
	}
	if got := netip.AddrFrom4([4]byte(q[16:20])); got != real {
		t.Fatalf("dst = %v, want %v", got, real)
	}
	if q[36] == 0 && q[37] == 0 {
		t.Fatal("TCP checksum left zero")
	}

	// Two inbound segments of the same flow both rewrite back (not consumed).
	for i := 0; i < 2; i++ {
		r := make([]byte, 40)
		r[0] = 0x45
		r[9] = 6
		copy(r[12:16], []byte{1, 1, 1, 1})
		copy(r[16:20], []byte{10, 9, 0, 2})
		r[20], r[21] = 0, 53
		r[22], r[23] = 45679>>8, 45679&0xff
		r[32] = 0x50
		if !s.rewriteInbound(r) {
			t.Fatalf("inbound segment %d not rewritten", i)
		}
		if got := netip.AddrFrom4([4]byte(r[12:16])); got != fake {
			t.Fatalf("src = %v, want %v", got, fake)
		}
	}
}
