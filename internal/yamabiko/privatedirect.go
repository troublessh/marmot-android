// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import "net/netip"

// privateDirectCIDRs are the private and reserved IPv4 networks that always
// stay outside the tunnel, whatever route.china-direct says and whichever
// application sent the packet: a LAN address (192.168.0.0/16 and friends)
// can only be answered on the local network, and sending it to an exit
// overseas can never work. They belong to no country's registration table,
// so domesticCIDRs never holds them; they are added unconditionally where
// the direct set is built (tunnel.go, main.go).
//
// The tunnel's own network is carved out: tun-addr 10.9.0.2/24 sits inside
// 10.0.0.0/8, and packets for the adapter's own subnet must not be sent
// back out of the physical interface.
func privateDirectCIDRs(tun netip.Prefix) []string {
	private := []string{
		"192.168.0.0/16",
		"10.0.0.0/8",
		"172.16.0.0/12",
		"169.254.0.0/16",
		"100.64.0.0/10",
		"224.0.0.0/4",
		"255.255.255.255/32",
		"127.0.0.0/8",
	}
	if !tun.IsValid() || !tun.Addr().Is4() {
		return private
	}
	tun = tun.Masked()
	out := make([]string, 0, len(private)+16)
	for _, s := range private {
		p := netip.MustParsePrefix(s)
		for _, q := range carvePrefix(p, tun) {
			out = append(out, q.String())
		}
	}
	return out
}

// carvePrefix is p with the part that overlaps cut removed, as the networks
// beside it. No overlap: p itself. cut inside p: p is split until the piece
// holding cut can be dropped whole.
func carvePrefix(p, cut netip.Prefix) []netip.Prefix {
	if !p.Overlaps(cut) {
		return []netip.Prefix{p}
	}
	if cut.Bits() <= p.Bits() {
		return nil // cut covers p whole
	}
	lo, hi := halves(p)
	return append(carvePrefix(lo, cut), carvePrefix(hi, cut)...)
}

func halves(p netip.Prefix) (lo, hi netip.Prefix) {
	lo = netip.PrefixFrom(p.Addr(), p.Bits()+1)
	b := lo.Addr().As4()
	b[(lo.Bits()-1)/8] |= 1 << (7 - (lo.Bits()-1)%8)
	hi = netip.PrefixFrom(netip.AddrFrom4(b), lo.Bits())
	return lo.Masked(), hi.Masked()
}
