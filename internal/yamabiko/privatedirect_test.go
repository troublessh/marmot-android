// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"net/netip"
	"testing"
)

func TestPrivateDirectCIDRs(t *testing.T) {
	tun := netip.MustParsePrefix("10.9.0.2/24")
	cidrs := privateDirectCIDRs(tun)
	contains := func(s string) bool {
		a := netip.MustParseAddr(s)
		for _, c := range cidrs {
			if netip.MustParsePrefix(c).Contains(a) {
				return true
			}
		}
		return false
	}
	for _, s := range []string{
		"192.168.1.1", "10.0.0.5", "10.9.1.5", "172.16.0.1", "172.31.255.1",
		"169.254.1.1", "100.64.0.1", "224.0.0.251", "255.255.255.255", "127.0.0.1",
	} {
		if !contains(s) {
			t.Errorf("%s should be direct", s)
		}
	}
	for _, s := range []string{"10.9.0.2", "10.9.0.1", "8.8.8.8", "172.32.0.1", "100.128.0.1"} {
		if contains(s) {
			t.Errorf("%s should not be direct (tun subnet or public)", s)
		}
	}
	// No tun prefix: the plain list.
	if got := privateDirectCIDRs(netip.Prefix{}); len(got) != 8 {
		t.Errorf("no tun: got %d networks, want 8", len(got))
	}
}
