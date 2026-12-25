// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"net/netip"
	"testing"
)

func TestAppLaneStandsOverNetRules(t *testing.T) {
	r := &laneRouting{
		nets:    []laneNet{{net: netip.MustParsePrefix("203.0.113.0/24"), lane: "work"}},
		appLane: func([]byte) string { return "app-edge" },
	}
	pkt := make([]byte, 20)
	pkt[0] = 0x45
	copy(pkt[16:20], []byte{203, 0, 113, 7})
	if got := r.ofPacket(pkt); got != "app-edge" {
		t.Errorf("ofPacket = %q, want app-edge (application over network rule)", got)
	}
	r.appLane = func([]byte) string { return "" }
	if got := r.ofPacket(pkt); got != "work" {
		t.Errorf("ofPacket = %q, want work (network rule when no app lane)", got)
	}
}
