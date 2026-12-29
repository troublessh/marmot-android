// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package nat

// Unreachable4 builds an ICMP "destination unreachable / port unreachable"
// for the IPv4 UDP datagram pkt, from the address it was going to, so the
// application that sent pkt fails at once instead of waiting out a timeout.
// It is the IPv4 twin of Unreachable6. (TCP is better answered with Reset4.)
//
// It returns nil when no error may be sent for pkt (RFC 792/1812): it is not
// a well-formed unfragmented IPv4 UDP datagram between unicast addresses.
func Unreachable4(pkt []byte) []byte {
	const icmpHdr = 8
	if len(pkt) < 20+8 || pkt[0]>>4 != 4 || pkt[9] != 17 {
		return nil
	}
	ihl := int(pkt[0]&0x0f) * 4
	if ihl < 20 || len(pkt) < ihl+8 || int(be16(pkt[2:4])) != len(pkt) {
		return nil
	}
	if pkt[6]&0x3f != 0 || pkt[7] != 0 {
		return nil // fragmented
	}
	src, dst := pkt[12:16], pkt[16:20]
	if dst[0] >= 224 || src[0] >= 224 || allZero(src) {
		return nil // multicast/reserved either way, or the unspecified source
	}
	// Quote the original IP header plus the first 8 bytes of the datagram.
	quote := pkt[:ihl+8]
	out := make([]byte, 20+icmpHdr+len(quote))
	out[0] = 0x45
	putBE16(out[2:4], uint16(len(out)))
	out[8], out[9] = 64, 1 // TTL, protocol ICMP
	copy(out[12:16], dst)  // from the address the packet was going to
	copy(out[16:20], src)  // back to its sender
	fixIPv4Checksum(out, 20)
	out[20] = 3 // type: destination unreachable
	out[21] = 3 // code: port unreachable
	copy(out[20+icmpHdr:], quote)
	putBE16(out[22:24], fold(sum16(out[20:], 0)))
	return out
}
