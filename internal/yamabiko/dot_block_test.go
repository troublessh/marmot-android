package yamabiko

import "testing"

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
