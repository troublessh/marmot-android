package yamabiko

import (
	"testing"
	"time"
)

func TestIsDoT853Packet(t *testing.T) {
	// IPv4 TCP dst port 853
	v4tcp853 := make([]byte, 24)
	v4tcp853[0] = 0x45
	v4tcp853[9] = 6
	v4tcp853[22], v4tcp853[23] = 853>>8, 853&0xff
	if !isDoT853Packet(v4tcp853) {
		t.Fatal("expected IPv4 TCP/853 to match")
	}

	// IPv4 UDP dst port 853
	v4udp853 := make([]byte, 24)
	v4udp853[0] = 0x45
	v4udp853[9] = 17
	v4udp853[22], v4udp853[23] = 853>>8, 853&0xff
	if !isDoT853Packet(v4udp853) {
		t.Fatal("expected IPv4 UDP/853 to match")
	}

	// IPv4 TCP dst port 443 (must not match)
	v4tcp443 := make([]byte, 24)
	v4tcp443[0] = 0x45
	v4tcp443[9] = 6
	v4tcp443[22], v4tcp443[23] = 443>>8, 443&0xff
	if isDoT853Packet(v4tcp443) {
		t.Fatal("expected IPv4 TCP/443 not to match")
	}

	// IPv6 TCP dst port 853
	v6tcp853 := make([]byte, 44)
	v6tcp853[0] = 0x60
	v6tcp853[6] = 6
	v6tcp853[42], v6tcp853[43] = 853>>8, 853&0xff
	if !isDoT853Packet(v6tcp853) {
		t.Fatal("expected IPv6 TCP/853 to match")
	}

	// Truncated packet
	if isDoT853Packet([]byte{0x45, 0x00}) {
		t.Fatal("expected truncated packet not to match")
	}
}

func TestRefuseDoT(t *testing.T) {
	var r v6Refuser
	now := time.Unix(1700000000, 0)

	// IPv4 TCP SYN to 853 -> RST+ACK back from 853, ack = seq+1.
	syn := make([]byte, 40)
	syn[0] = 0x45
	syn[2], syn[3] = 0, 40
	syn[9] = 6
	copy(syn[12:16], []byte{10, 0, 0, 2})
	copy(syn[16:20], []byte{1, 1, 1, 1})
	syn[20], syn[21] = 0xc0, 0x00 // src port 49152
	syn[22], syn[23] = 853>>8, 853&0xff
	syn[27] = 100 // seq low byte
	syn[32] = 5 << 4
	syn[33] = 0x02 // SYN
	rst := r.refuseDoT(syn, now)
	if rst == nil || len(rst) != 40 || rst[9] != 6 {
		t.Fatalf("expected IPv4 TCP RST, got %v", rst)
	}
	if rst[20] != 853>>8 || rst[21] != 853&0xff || rst[33]&0x04 == 0 || rst[33]&0x10 == 0 {
		t.Fatalf("RST ports/flags wrong: %v", rst[20:40])
	}
	if rst[31] != 101 {
		t.Fatalf("RST ack = %d, want 101", rst[31])
	}

	// IPv4 UDP to 853 -> ICMP port unreachable.
	udp := make([]byte, 28)
	udp[0] = 0x45
	udp[3] = 28
	udp[9] = 17
	copy(udp[12:16], []byte{10, 0, 0, 2})
	copy(udp[16:20], []byte{8, 8, 8, 8})
	udp[22], udp[23] = 853>>8, 853&0xff
	icmp := r.refuseDoT(udp, now)
	if icmp == nil || icmp[9] != 1 || icmp[20] != 3 || icmp[21] != 3 {
		t.Fatalf("expected ICMP port unreachable, got %v", icmp)
	}
}
