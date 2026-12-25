// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"fmt"
	"log"
	"net/netip"
	"sort"
	"strings"
	"sync/atomic"

	"github.com/AFK-in-RL/tsubasa/conf"
	"github.com/AFK-in-RL/yamabiko/internal/names"
)

// Lanes: the config's [lanes] names choices of exit, each set to a node, and
// a rule of route.rules that names one in place of "proxy" sends what it
// rules through the tunnel by that node:
//
//	[lanes]
//	work = "backup"
//
//	[route]
//	rules = ["suffix,example.org,work", "cidr,203.0.113.0/24,work"]
//
// Which lane a name goes by is decided where every other rule about names is,
// at the DNS question (internal/names): the question itself goes by the
// lane's exit, and the addresses it is answered with are the lane's. Which
// client has a lane's connections is liveClient's.

// lanesTable is the config table of the lanes: lanes.<name> = "<node>".
const lanesTable = "lanes."

// lanesFromDoc reads [lanes]: lane -> the node it is set to.
func lanesFromDoc(d *conf.Doc) (map[string]string, error) {
	var out map[string]string
	for _, key := range d.Keys() {
		raw, ok := strings.CutPrefix(key, lanesTable)
		if !ok {
			continue
		}
		name, err := names.LaneName(raw)
		if err != nil {
			return nil, fmt.Errorf("[lanes]: %v", err)
		}
		exit := strings.TrimSpace(d.Str(key, ""))
		if exit == "" {
			return nil, fmt.Errorf("[lanes]: lane %q is set to no node", name)
		}
		if _, dup := out[name]; dup {
			return nil, fmt.Errorf("[lanes]: lane %q is there twice", name)
		}
		if out == nil {
			out = map[string]string{}
		}
		out[name] = exit
	}
	return out, nil
}

// laneNames lists the lanes, in order.
func laneNames(lanes map[string]string) []string {
	out := make([]string, 0, len(lanes))
	for name := range lanes {
		out = append(out, name)
	}
	sort.Strings(out)
	return out
}

// validateLanes checks [lanes] as far as a config alone can say: the names,
// and that the mode is one lanes work in. A lane set to a node the config
// does not have is not refused here: a subscription may drop a node, and the
// lane is then closed, and says so, while the rest of the tunnel runs.
func validateLanes(d *conf.Doc) (map[string]string, error) {
	lanes, err := lanesFromDoc(d)
	if err != nil || len(lanes) == 0 {
		return nil, err
	}
	if strings.TrimSpace(d.Str("socks-listen", "")) != "" {
		return nil, fmt.Errorf("[lanes] needs the network adapter (tun-addr), not socks-listen")
	}
	if len(d.Strs("nodes")) == 0 {
		return nil, fmt.Errorf("[lanes] sets each lane to a node: list the exits in nodes, as tsubasa:// links")
	}
	return lanes, nil
}

// setLaneInConfig records the node a lane is set to, for the next run. The
// caller holds the config lock.
func setLaneInConfig(cfgPath, lane, node string) error {
	d, err := conf.ParseFile(cfgPath)
	if err != nil {
		return err
	}
	f := fieldsFromDoc(d)
	if _, ok := f.Lanes[lane]; !ok {
		return fmt.Errorf("the config has no lane %q", lane)
	}
	f.Lanes[lane] = node
	toml := composeTOML(f, d.Str("password", ""))
	d2, err := conf.Parse([]byte(toml))
	if err == nil {
		err = validateYamabikoDoc(d2)
	}
	if err != nil {
		return fmt.Errorf("composed config invalid: %w", err)
	}
	return writeFileAtomic(cfgPath, []byte(toml), 0o600)
}

// laneNet is an address rule that names a lane.
type laneNet struct {
	net  netip.Prefix
	lane string
}

// splitLaneRules parts the rules about addresses into those that name a lane
// and the rest, which are the per-application engine's.
func splitLaneRules(addrRules []string, lanes map[string]string) (nets []laneNet, rest []string, err error) {
	for _, line := range addrRules {
		parts := strings.SplitN(line, ",", 3)
		if len(parts) == 3 {
			lane := strings.ToLower(strings.TrimSpace(parts[2]))
			if _, ok := lanes[lane]; ok {
				switch strings.ToLower(strings.TrimSpace(parts[0])) {
				case "cidr", "ip-cidr", "ip":
				default:
					return nil, nil, fmt.Errorf("route rule %q has invalid type %q", line, strings.TrimSpace(parts[0]))
				}
				// Of either family: an IPv6 one is met where IPv6 is carried.
				pfx, perr := netip.ParsePrefix(strings.TrimSpace(parts[1]))
				if perr != nil {
					return nil, nil, fmt.Errorf("route rule %q has invalid CIDR %q", line, strings.TrimSpace(parts[1]))
				}
				nets = append(nets, laneNet{pfx.Masked(), lane})
				continue
			}
		}
		rest = append(rest, line)
	}
	// The narrowest first: the first that holds an address is the one that
	// names it most closely.
	sort.SliceStable(nets, func(i, j int) bool { return nets[i].net.Bits() > nets[j].net.Bits() })
	return nets, rest, nil
}

// blockedLane is where a network a list blocks goes: a lane no config can
// name, which is therefore never open, and whose connections are refused as a
// closed lane's are.
const blockedLane = "block"

// appLanePrefix names a per-application lane: app-<folded package>, set to a
// node by the application over the control plane (POST /app-lanes), not by
// the config's [lanes]. An application lane stands over every other rule,
// and where its node has not answered yet -- or is not a node of the config
// at all -- its connections go by the default lane meanwhile, never refused:
// the user pinned an application to a node, not to a dead end. A config lane
// keeps the old meaning: closed is refused.
const appLanePrefix = "app-"

func isAppLane(lane string) bool { return strings.HasPrefix(lane, appLanePrefix) }

// validateAppLanes checks a set of application lanes as the control plane is
// given it: every name an application lane's, every one set to some node. A
// node the config has not is not refused here: the lane is closed, its
// connections fall back to the default lane, and the status says why.
func validateAppLanes(lanes map[string]string) error {
	for lane, exit := range lanes {
		if !isAppLane(lane) || len(lane) == len(appLanePrefix) {
			return fmt.Errorf("lane %q is not an application lane (app-<app>)", lane)
		}
		if strings.TrimSpace(exit) == "" {
			return fmt.Errorf("lane %q is set to no node", lane)
		}
	}
	return nil
}

// laneRouting is which lane a packet, or a destination, goes by: the lane of
// its name where the names desk knows one, or else of the narrowest network
// that holds its address, in an address rule or in a list.
type laneRouting struct {
	desk *names.Desk // nil: names are not read (names.enabled = false)
	nets []laneNet
	// appLane, where the system can say whose a packet is (Android's
	// ConnectivityManager.getConnectionOwnerUid, reached through the VPN
	// service), names the lane of the application that sent it, or "".
	// It stands over the name and network rules: an application the user
	// pinned to a node goes by that node whatever it asks for. Private
	// networks never reach here: the direct router takes them first.
	appLane func(pkt []byte) string
	// counters is what appLane has answered, for the status: how often it
	// was asked, and how often it named a lane or none. Shared, not copied,
	// when a config reload replaces the routing around the same callback.
	counters *appLaneCounters
}

// appLaneCounters counts the application-lane callback's answers. A run
// whose appLane was never reached -- the binding dropped it -- shows calls
// at zero, which is how that failure is told from "no application pinned".
// streamHits is the hits among them that the stream router asked about, at
// a new flow's first packet: a pinned application's TCP goes as streams, so
// hits without streamHits would say the streams never asked whose it was.
type appLaneCounters struct {
	calls      atomic.Uint64 // packets asked about
	hits       atomic.Uint64 // answered with a lane
	empty      atomic.Uint64 // answered with none
	streamHits atomic.Uint64 // hits the stream router asked about
}

// setAppLane gives the routing its application-lane callback and the
// counters that go with it. Before the routing is published, or not at all:
// ofPacket reads both without a lock.
func (r *laneRouting) setAppLane(fn func(pkt []byte) string) {
	r.appLane = fn
	if fn != nil && r.counters == nil {
		r.counters = &appLaneCounters{}
	}
}

// askAppLane is the application part of ofPacket alone: the lane of the
// application that sent pkt, or "", counted either way. stream: the stream
// router is asking, at a new flow's first packet, before it takes the flow
// out of the packets place would have asked about.
func (r *laneRouting) askAppLane(pkt []byte, stream bool) string {
	if r == nil || r.appLane == nil {
		return ""
	}
	lane := r.appLane(pkt)
	if r.counters != nil {
		r.counters.calls.Add(1)
		switch {
		case lane == "":
			r.counters.empty.Add(1)
		case stream && r.counters.streamHits.Add(1) == 1:
			r.counters.hits.Add(1)
			log.Printf("yamabiko: app lane %q first hit on a stream flow; a pinned application's streams open by its lane", lane)
		default:
			r.counters.hits.Add(1)
		}
	}
	return lane
}

func (r *laneRouting) ofPacket(pkt []byte) string {
	if lane := r.askAppLane(pkt, false); lane != "" {
		return lane
	}
	if r.desk != nil {
		if lane := r.desk.Lane(pkt); lane != "" {
			return lane
		}
	}
	if dst, ok := names.Destination(pkt); ok {
		return r.ofNet(dst)
	}
	return ""
}

func (r *laneRouting) ofAddr(addr netip.Addr) string {
	if r.desk != nil {
		if lane := r.desk.LaneOf(addr); lane != "" {
			return lane
		}
	}
	return r.ofNet(addr)
}

// ofNet is the lane of the narrowest network that holds addr. A rule written
// out stands over a list's network of the same width.
func (r *laneRouting) ofNet(addr netip.Addr) string {
	lane, bits := "", -1
	for _, n := range r.nets {
		if n.net.Contains(addr) {
			lane, bits = n.lane, n.net.Bits()
			break
		}
	}
	if r.desk == nil {
		return lane
	}
	rule, width := r.desk.Net(addr)
	switch {
	case rule == nil || width <= bits:
		return lane
	case rule.Verdict == names.Block:
		return blockedLane
	case rule.Verdict == names.Proxy:
		return rule.Lane
	}
	return "" // direct, and here all the same: its route was not made
}

// laneRoutingOf reads a config's lanes and the address rules that name them.
func laneRoutingOf(d *conf.Doc, desk *names.Desk) (lanes map[string]string, routing *laneRouting, err error) {
	if lanes, err = lanesFromDoc(d); err != nil {
		return nil, nil, err
	}
	addrRules, _ := splitRules(d.Strs("route.rules"))
	nets, _, err := splitLaneRules(addrRules, lanes)
	if err != nil {
		return nil, nil, err
	}
	return lanes, &laneRouting{desk: desk, nets: nets}, nil
}
