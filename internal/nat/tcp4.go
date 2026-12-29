// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package nat

import "encoding/binary"

// Reset4 builds the TCP reset that a host with nothing listening would send
// back for the IPv4 TCP segment pkt (RFC 9293 section 3.10.7.1), as if from
// the address the segment was going to. It is the IPv4 twin of Reset6: a
// connection attempt that meets one is refused at once on every stack,
// instead of retransmitting until its own timeout.
//
// It returns nil when pkt is not a TCP segment inside a well-formed IPv4
// packet between unicast addresses, or is itself a reset.
func Reset4(pkt []byte) []byte {
	const tcpHdr = 20
	if len(pkt) < 20+tcpHdr || pkt[0]>>4 != 4 || pkt[9] != 6 {
		return nil
	}
	ihl := int(pkt[0]&0x0f) * 4
	if ihl < 20 || len(pkt) < ihl+tcpHdr || int(be16(pkt[2:4])) != len(pkt) {
		return nil
	}
	if pkt[6]&0x3f != 0 || pkt[7] != 0 {
		return nil // fragmented: no whole segment to answer
	}
	src, dst := pkt[12:16], pkt[16:20]
	if dst[0] >= 224 || src[0] >= 224 || allZero(src) {
		return nil // multicast/reserved either way, or the unspecified source
	}
	seg := pkt[ihl:]
	off := int(seg[12]>>4) * 4
	const fin, syn, rst, ack = 0x01, 0x02, 0x04, 0x10
	flags := seg[13]
	if off < tcpHdr || off > len(seg) || flags&rst != 0 {
		return nil
	}

	out := make([]byte, 20+tcpHdr)
	out[0] = 0x45
	putBE16(out[2:4], uint16(len(out)))
	out[8], out[9] = 64, 6 // TTL, protocol TCP
	copy(out[12:16], dst)
	copy(out[16:20], src)
	fixIPv4Checksum(out, 20)
	t := out[20:]
	copy(t[0:2], seg[2:4]) // from the port the segment was going to
	copy(t[2:4], seg[0:2])
	if flags&ack != 0 {
		// The segment acknowledges something: the reset takes its sequence
		// number from that, so the sender accepts it.
		copy(t[4:8], seg[8:12])
		t[13] = rst
	} else {
		// Otherwise it acknowledges everything the segment occupied.
		n := uint32(len(seg) - off)
		if flags&syn != 0 {
			n++
		}
		if flags&fin != 0 {
			n++
		}
		binary.BigEndian.PutUint32(t[8:12], binary.BigEndian.Uint32(seg[4:8])+n)
		t[13] = rst | ack
	}
	t[12] = tcpHdr / 4 << 4
	fixL4Checksum(out, 20, 6)
	return out
}
