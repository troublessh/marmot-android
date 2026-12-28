// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Package yamabiko is tsubasa's client, the whole of the command of that name
// (cmd/yamabiko calls Main) and what other programs build on (RunProxy): a TUN
// split-tunnel VPN, or a SOCKS/HTTP proxy, configured from a
// TOML file. It carries the whole IP flow over the tsubasa wire (dodging the
// path's drop window, recovering loss with FEC), and keeps domestic addresses
// (a built-in list) on the direct path while sending everything else through
// the tunnel — so routing
// "just works" for the common case. Rules by application and by name refine
// it (see the README).
//
// Linux (/dev/net/tun) and Windows (Wintun) are supported; needs root on Linux
// or Administrator on Windows. On Windows, place wintun.dll (from wintun.net)
// next to yamabiko.exe.
//
//	TSUBASA_PASSWORD=… yamabiko -config /etc/tsubasa/yamabiko.toml
//
// (named after the Tōhoku Shinkansen やまびこ — a mountain echo — to match tsubasa.)
package yamabiko

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"net/netip"
	"os"
	"os/signal"
	"runtime"
	"runtime/debug"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/AFK-in-RL/tsubasa/conf"
	"github.com/AFK-in-RL/tsubasa/metrics"
	"github.com/AFK-in-RL/tsubasa/netcfg"
	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/tsubasa/tun"
	"github.com/AFK-in-RL/tsubasa/version"
	"github.com/AFK-in-RL/yamabiko/internal/appengine"
	"github.com/AFK-in-RL/yamabiko/internal/approute"
	"github.com/AFK-in-RL/yamabiko/internal/names"
	"github.com/AFK-in-RL/yamabiko/internal/netstack"
	"github.com/AFK-in-RL/yamabiko/internal/procmatch"
	"github.com/AFK-in-RL/yamabiko/internal/subscribe"
)

// knownKeys is every config key yamabiko reads. Unknown keys are rejected so a
// typo cannot silently disable a security or routing setting.
var knownKeys = map[string]bool{
	"password": true, "server": true, "tun-addr": true, "tun": true,
	"tun-mtu": true, "mtu": true, "window": true, "policy": true,
	"calibrate": true, "pmtu": true, "keepalive": true, "report": true, "hop": true,
	"autotune": true, "verbose": true, "metrics": true, "max-rate": true,
	"exits": true, "active": true, "control": true, "nodes": true,
	"fec.enabled": true, "fec.gen": true, "fec.min": true, "fec.target": true, "fec.harq": true,
	"cc.enabled": true, "cc.compete": true,
	"obfs.enabled": true, "obfs.prefix": true,
	"look": true, "look-name": true,
	"route.china-direct": true, "route.domestic": true, "route.direct": true, "route.rules": true, "route.refresh": true, "route.ipv6": true, "route.split": true,
	"dns":          true,
	"apps.enabled": true, "apps.smart-dns": true,
	"apps.direct": true, "apps.smart": true, "apps.proxy": true,
	"transport": true, "tcp-sni": true, "tcp-insecure": true, // the last two of the TCP channel that is gone: passed over
	"also":         true, // further ways to the exits' server, as also= in a link (exits mode; nodes carry their own)
	"socks-listen": true, "reorder": true, "paths": true,
	"subscription.url": true, "subscription.updated": true, "subscription.nodes": true,
	"names.enabled": true, "names.auto": true, "names.domestic": true, "names.probe": true, "names.subnet": true,
	"names.remember": true, "names.serve-stale": true,
	"streams.tcp": true, "streams.udp": true,
	"traffic.lookup": true,
	"socks.allow":    true, "socks.no-key": true, // and socks-keys.<device>, lanes.<lane>
	"gateway.enabled": true, "gateway.lan": true,
}

// prepared is what a configuration comes to before anything is started.
type prepared struct {
	cfg             relay.Config
	nodes           []subscribe.Node
	exitNames       []string
	addrs           []*net.UDPAddr
	tunAddr         string
	tunName         string
	tp              string
	activeNode      subscribe.Node
	haveNode        bool
	activeNodeBuild nodeBuild
}

// sendBufferFor is how many bytes a stream may hold unsent in a process whose
// runtime was told to keep within limit bytes of memory (math.MaxInt64: it
// was told nothing). A phone's VPN service is told, because the system stops
// one that holds too much, and GOMEMLIMIT tells any run. An upload is written
// faster than the path carries, so each stream that uploads holds as much
// as it may: 8 MB by the stream layer's own setting, which 0 leaves in place.
// Here it is a thirty-second of the limit, so that eight uploads at once
// hold a quarter of it between them, and never less than the 64 kB the
// stream layer is tested with. The rate does not pay for it: over a
// simulated path of 100 Mbit/s and 160 ms, 96 MB went in 9.2 s with 64 kB,
// with 1.1 MB and with 8 MB alike. An Android build holds 1 MiB per stream
// whatever the limit (see sendBufferForOS).
func sendBufferFor(limit int64) int { return sendBufferForOS(runtime.GOOS, limit) }

func sendBufferForOS(goos string, limit int64) int {
	const own = 8 << 20
	// Android: the OS stops a VPN service that holds too much memory, and a
	// phone path never needs the desktop bound. 1 MiB per upload stream is
	// what the stream layer was tested at with the same rate; the rest of
	// the buffer is left to the path.
	if goos == "android" {
		return 1 << 20
	}
	if limit/32 >= own {
		return 0
	}
	return int(max(limit/32, 64<<10))
}

// prepare checks a configuration and works out what it asks for: the relay's
// settings, the exits or nodes, the node in use. It starts nothing, and what
// is wrong with the configuration is returned, not printed: the command
// prints it and exits, a program using the package decides for itself.
func prepare(doc *conf.Doc, verbose bool) (*prepared, error) {
	if err := validateYamabikoDoc(doc); err != nil {
		return nil, fmt.Errorf("invalid config: %v", err)
	}

	// Password: env wins over the file, so it can stay out of the config.
	pw := configPassword(doc)

	// Exits come from either the structured `nodes` list (each node self-contained
	// — its own server/password/transport/obfs) or the legacy `exits`/`server`
	// keys (sharing the global password). `nodes` takes precedence.
	nodes, err := nodesFromDoc(doc)
	if err != nil {
		return nil, err
	}
	if pw == "" {
		if len(nodes) == 0 {
			return nil, errors.New("password required (TSUBASA_PASSWORD env or password= in config)")
		}
		for _, n := range nodes {
			if n.Password == "" {
				return nil, fmt.Errorf("node %q has no password and no global password is configured", n.Name)
			}
		}
	}
	var exitNames []string
	var addrs []*net.UDPAddr
	if len(nodes) > 0 {
		for _, n := range nodes {
			exitNames = append(exitNames, n.Name)
		}
	} else {
		var err error
		exitNames, addrs, err = parseExits(doc)
		if err != nil {
			return nil, err
		}
	}
	tunAddr := doc.Str("tun-addr", "")
	if tunAddr == "" && strings.TrimSpace(doc.Str("socks-listen", "")) == "" {
		return nil, errors.New("tun-addr required (e.g. tun-addr = \"10.9.0.2/24\")")
	}

	win, err := relay.ParseWindowIPTotal(doc.Str("window", "auto"))
	if err != nil {
		return nil, fmt.Errorf("window: %v", err)
	}
	maxRate, err := relay.ParseRate(doc.Str("max-rate", ""))
	if err != nil {
		return nil, fmt.Errorf("max-rate: %v", err)
	}
	pol, err := relay.ParsePolicy(doc.Str("policy", "auto"))
	if err != nil {
		return nil, fmt.Errorf("policy: %v", err)
	}
	tp, err := parseYamabikoTransport(doc.Str("transport", "udp"))
	if err != nil {
		return nil, err
	}
	oldTransport(doc)
	// Names first, while no tunnel exists to swallow their DNS: the
	// servers' and the named further ways', kept last-known for moves
	// and reconnects (resolve.go).
	preResolve(context.Background(), nodes, addrs)
	for _, h := range (subscribe.Node{Also: doc.Str("also", "")}).AlsoHosts() {
		resolveHost(context.Background(), h.Host)
	}
	also, err := configAlso(doc)
	if err != nil {
		return nil, err
	}
	if len(also) > 0 && tp != yamabikoTransportUDP && tp != yamabikoTransportFakeTCPAuto {
		return nil, fmt.Errorf("also is further ways over UDP to a server itself: not for transport=%s", tp)
	}

	cfg := relay.Config{
		PSK: pskFor(pw), Win: win, MaxWire: doc.Int("mtu", 1452), Policy: pol, MaxRate: maxRate,
		Calibrate: doc.Bool("calibrate", true),
		FEC:       relay.FECConfig{Enabled: doc.Bool("fec.enabled", false), MaxGen: doc.Int("fec.gen", 16), MinRedundancy: doc.Int("fec.min", 0), ResidualTarget: doc.Float("fec.target", 0), HARQ: doc.Bool("fec.harq", true)},
		CC:        doc.Bool("cc.enabled", false),
		Obfs:      doc.Bool("obfs.enabled", false), ObfsPrefix: doc.Str("obfs.prefix", "none"),
		Look: configLook(doc), LookName: configLookName(doc),
		Reorder:   doc.Bool("reorder", true),
		Paths:     doc.Int("paths", 1),
		Hop:       doc.Dur("hop", 0),
		BlockIPv6: blockIPv6(doc),
		Transport: relayTransportForYamabiko(tp),
		Also:      also,
		// All that is open in the session is streams and datagram exchanges
		// this end began, where TCP goes as streams: under the QUIC look the
		// session's flows may then rest and come back as a browser's do.
		Rests:    doc.Bool("streams.tcp", true),
		Autotune: doc.Dur("autotune", 0), Report: doc.Dur("report", 0),
	}
	cfg.Measure = cfg.CC || cfg.Autotune > 0 || cfg.Report > 0
	// A process told how much memory to keep within holds less of what its
	// streams have not sent: see sendBufferFor.
	cfg.StreamSendBuffer = sendBufferFor(debug.SetMemoryLimit(-1))
	cfg.Calib.DiscoverMTU = doc.Bool("pmtu", true)
	if verbose || doc.Bool("verbose", false) {
		cfg.Logger = log.New(log.Writer(), "yamabiko ", log.LstdFlags|log.Lmsgprefix)
		cfg.Calib.Logger = cfg.Logger
	}
	if cfg.Report > 0 {
		cfg.OnReport = func(s string) { fmt.Print(s) }
	}
	// With the adapter, the host's traffic goes into the tunnel, and the
	// tunnel's own wire must not: see wireControl.
	tunName := doc.Str("tun", "yamabiko0")
	if strings.TrimSpace(doc.Str("socks-listen", "")) == "" {
		cfg.Control = wireControl(tunName)
		probeControl = cfg.Control
	}
	activeNode, haveNode := pickNode(nodes, doc.Str("active", ""))
	if len(nodes) > 0 && !haveNode {
		return nil, fmt.Errorf("active node %q does not exist", doc.Str("active", ""))
	}
	activeNodeBuild := nodeBuild{}
	if haveNode {
		activeNodeBuild = applyNode(cfg, activeNode, cfg.PSK)
		if err := activeNodeBuild.Cfg.Validate(); err != nil {
			return nil, fmt.Errorf("node %q config: %v", activeNode.Name, err)
		}
	} else if err := cfg.Validate(); err != nil {
		return nil, err
	}

	return &prepared{cfg: cfg, nodes: nodes, exitNames: exitNames, addrs: addrs, tunAddr: tunAddr, tunName: tunName,
		tp: tp, activeNode: activeNode, haveNode: haveNode, activeNodeBuild: activeNodeBuild}, nil
}

func Main() {
	cfgPath := flag.String("config", "", "path to yamabiko.toml (default: ./yamabiko.toml then /etc/tsubasa/yamabiko.toml)")
	verbose := flag.Bool("v", false, "verbose logging (also config: verbose = true)")
	showVersion := flag.Bool("version", false, "print the version and the wire protocol it speaks, and exit")
	newKey := flag.String("new-key", "", "make a key for the named device to use the SOCKS/HTTP proxy from the local network, add it to the config, print it, and exit")
	flag.Parse()
	if *showVersion {
		version.Print("yamabiko")
		return
	}
	log.SetOutput(logOutput(os.Stderr))

	path := *cfgPath
	if path == "" {
		path = findConfig()
	}
	if path == "" {
		log.Fatal("yamabiko: no config found (pass -config, or put yamabiko.toml in . or /etc/tsubasa/)")
	}
	if *newKey != "" {
		if err := newSocksKey(path, *newKey); err != nil {
			log.Fatalf("yamabiko: -new-key: %v", err)
		}
		return
	}
	doc, err := conf.ParseFile(path)
	if err != nil {
		log.Fatalf("yamabiko: %v", err)
	}
	pre, err := prepare(doc, *verbose)
	if err != nil {
		log.Fatalf("yamabiko: %v", err)
	}
	cfg, nodes, exitNames, addrs := pre.cfg, pre.nodes, pre.exitNames, pre.addrs
	tunAddr, tunName, tp := pre.tunAddr, pre.tunName, pre.tp
	activeNode, haveNode, activeNodeBuild := pre.activeNode, pre.haveNode, pre.activeNodeBuild

	// SOCKS/HTTP "system proxy" mode: no TUN, no admin — a netstack originates
	// proxied connections over the tunnel. Mutually exclusive with the TUN path.
	if socksAddr := strings.TrimSpace(doc.Str("socks-listen", "")); socksAddr != "" {
		ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
		defer stop()
		if err := runSocksMode(ctx, doc, cfg, addrs, exitNames, socksAddr, path, nil); err != nil {
			log.Fatalf("yamabiko: socks mode: %v", err)
		}
		return
	}

	dev, err := tun.Open(tunName)
	if err != nil {
		log.Fatalf("yamabiko: open TUN (needs root on Linux / Administrator on Windows): %v", err)
	}
	defer dev.Close()
	mtu := tunMTU(doc)
	if err := netcfg.SetupTun(dev.Name(), tunAddr, mtu); err != nil {
		log.Fatalf("yamabiko: configure %s: %v", dev.Name(), err)
	}
	log.Printf("yamabiko: %s up, addr %s mtu %d", dev.Name(), tunAddr, mtu)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	// Per-app routing (model B), opt-in via apps.enabled. When on, each TUN
	// packet is classified by its owning app (procmatch) into a bucket
	// (approute): smart flows get their DNS steered to an overseas resolver;
	// direct flows bypass the tunnel through the native netstack; if the physical
	// interface cannot be resolved they safely fall back to the tunnel.
	// Off (default) => the plain split tunnel, byte-for-byte unchanged.
	var engine *appengine.Engine
	var nsEngine *netstack.Engine
	// The physical interface is found now, before routes.Split makes the
	// TUN the default route, so that the lookup still resolves to it.
	physIdx, physName := physicalInterface()
	rulesRaw, _ := splitRules(doc.Strs("route.rules"))
	lanes, _ := lanesFromDoc(doc)                    // validated at startup
	_, rulesRaw, _ = splitLaneRules(rulesRaw, lanes) // the address rules that name a lane are not the engine's
	if doc.Bool("apps.enabled", false) || len(rulesRaw) > 0 {
		pol := approute.NewPolicy(doc.Strs("apps.direct"), doc.Strs("apps.smart"), doc.Strs("apps.proxy"))
		if err := applyRules(pol, rulesRaw); err != nil {
			log.Fatalf("yamabiko: %v", err)
		}
		if !pol.Empty() && !procmatch.Supported() {
			// Without a way to tell whose a connection is, and without a way to
			// send one out of the physical interface, the rules would be
			// ignored or loop back into the tunnel. Say so now.
			log.Fatalf("yamabiko: routing by application ([apps], and the rules in route.rules that are not about names) is not available on %s; route.direct keeps networks off the tunnel", runtime.GOOS)
		}
		if !pol.Empty() {
			resolver, err := parseIPv4ConfigAddr("apps.smart-dns", doc.Str("apps.smart-dns", "1.1.1.1"), "1.1.1.1")
			if err != nil {
				log.Fatalf("yamabiko: %v", err)
			}
			sinks := appengine.Sinks{}
			// Native "direct" engine: a gVisor netstack terminates direct flows
			// and re-dials them out the physical NIC, bypassing the TUN.
			if idx, name := physIdx, physName; idx > 0 {
				ns, nserr := netstack.New(uint32(mtu),
					netstack.NewBoundDialer(idx, name),
					func(p []byte) error { _, e := dev.Write(p); return e })
				if nserr != nil {
					log.Printf("yamabiko: netstack init: %v (direct -> proxy)", nserr)
				} else {
					nsEngine = ns
					go ns.Run(ctx)
					sinks.ToDirect = func(p []byte) error { ns.Inject(p); return nil }
					log.Printf("yamabiko: native direct engine on physical iface %s (#%d)", name, idx)
				}
			} else {
				log.Print("yamabiko: no physical interface found; direct -> proxy")
			}
			engine = appengine.New(approute.NewRouter(pol, procmatch.New()), netip.Addr{}, resolver, sinks)
			log.Printf("yamabiko: per-app routing ON — smart-dns=%s", resolver)
		}
	}
	if nsEngine != nil {
		defer nsEngine.Close()
	}

	// The node's server is resolved now, once: the split routes pin this
	// address outside the tunnel, and the names desk must leave it alone.
	if haveNode {
		a, rerr := resolveServerAddr(ctx, activeNodeBuild.Addr)
		if rerr != nil {
			log.Fatalf("yamabiko: node %q address %q: %v", activeNode.Name, activeNodeBuild.Addr, rerr)
		}
		addrs = []*net.UDPAddr{a}
	}
	// What the split routes keep outside the tunnel: the exits, or every node
	// that resolves now, so that a move to another node needs no route then.
	pinned := slices.Clone(addrs)
	if !haveNode {
		for _, w := range cfg.Also { // the exits' further ways stay outside too
			pinned = append(pinned, net.UDPAddrFromAddrPort(w))
		}
	}
	if haveNode {
		pinned = append(pinned, resolveNodes(ctx, nodes, activeNode.Name)...)
	}
	// Split tunnel: the domestic networks and the config's own stay direct;
	// everything else goes through the tunnel.
	direct := append(domesticCIDRs(doc), doc.Strs("route.direct")...)
	tunV4, _ := tunAddrs(doc)
	direct = append(direct, privateDirectCIDRs(tunV4)...)

	// The names desk reads the DNS questions on the adapter and sends each name
	// the way its rule or a probe says (internal/names).
	var desk *names.Desk
	var deskHosts *netcfg.HostRoutes // the desk's single-address routes, which a move to a new node shares
	var routes *netcfg.Routes
	var routesErr error
	getRoutes := func() (*netcfg.Routes, error) {
		if routes == nil && routesErr == nil {
			routes, routesErr = netcfg.NewRoutes(dev.Name())
		}
		return routes, routesErr
	}
	var waitDesk = func() {}
	nc, err := parseNamesConfig(doc) // validated at startup
	if err != nil {
		log.Fatalf("yamabiko: %v", err)
	}
	if nc.SystemDomestic {
		nc.Domestic = systemDomestic(physIdx, physName)
	}
	if nc.Enabled {
		rules, err := nameRules(doc, path)
		if err != nil {
			log.Fatalf("yamabiko: %v", err)
		}
		r, err := getRoutes()
		if err != nil {
			log.Fatalf("yamabiko: names: %v", err)
		}
		hosts := r.Hosts()
		deskHosts = hosts
		skip := append(resolverAddrs(nc.Domestic, nc.Probe), dnsOrNone(doc)...)
		for _, a := range pinned {
			if ip, ok := netip.AddrFromSlice(a.IP.To4()); ok {
				skip = append(skip, ip)
			}
		}
		desk, err = newDesk(deskParts{
			cfg: nc, rules: rules, direct: direct, skip: skip, refuse6: blockIPv6(doc), carry6: carryIPv6(doc),
			physIndex: physIdx, physName: physName,
			write: func(p []byte) error { _, e := dev.Write(p); return e },
			hosts: hosts,
			logf:  log.Printf,
		})
		if err != nil {
			log.Fatalf("yamabiko: names: %v", err)
		}
		cacheData, cacheKeyPath := cachePaths(dev.Name())
		cache := openNamesCache(desk, nc, direct, cacheData, cacheKeyPath)
		waitDesk = runDesk(ctx, desk, hosts, cache)
		log.Printf("yamabiko: names desk ON — %d rules, domestic %v, %s, tunnel answers kept %v past their TTL",
			rules.Len(), nc.Domestic, nc.probing(), nc.ServeStale)
	}
	defer func() { stop(); waitDesk() }()
	// New TCP connections bound for the tunnel go as streams when the exit
	// takes them: a userspace stack ends them here and the exit opens its own.
	// streams.tcp / streams.udp: false keeps TCP / UDP in the tunnel as packets,
	// as before streams, whatever the exit takes. UDP stays a packet by default:
	// the tunnel's FEC and HARQ recover its losses, which datagrams on streams,
	// sent once, do not (on an emulated path losing 7.5% each way, 14-18% of
	// echoed datagrams lost against none in the tunnel).
	streamsTCP, streamsUDP := doc.Bool("streams.tcp", true), doc.Bool("streams.udp", false)
	streams := newStreamRouter(nil, streamsTCP, streamsUDP)
	own4, own6 := tunAddrs(doc)
	streams.own = own4.Masked()
	if own6.IsValid() {
		streams.own6 = own6.Masked()
	}
	streamEngine, err := netstack.New(uint32(mtu), streams,
		func(p []byte) error { _, e := dev.Write(p); return e })
	if err != nil {
		log.Fatalf("yamabiko: stream engine: %v", err)
	}
	streams.engine = streamEngine
	go streamEngine.Run(ctx)
	defer streamEngine.Close()
	// The desk sees a question before the per-application engine may steer it,
	// and an answer after the engine has undone that; the streams take what
	// both leave for the tunnel.
	routers := relay.Routers{}
	if carryIPv6(doc) {
		routers = append(routers, linkOnly6{})
	}
	if desk != nil {
		routers = append(routers, desk)
	}
	if engine != nil {
		routers = append(routers, engine)
	}
	cfg.Router = append(routers, streams)
	if haveNode {
		// activeNodeBuild was derived before the routers existed; keep the
		// per-node copy in sync so nodes mode does not bypass them.
		activeNodeBuild.Cfg.Router = cfg.Router
	}

	// One reader of the device for every client this run will have: a move
	// to another exit or node leaves the connections under way on the client
	// they began on (tunMux, liveClient).
	mux := newTunMux(relay.TunPacketIO(dev, cfg))
	port := mux.Port()
	mux.Activate(port)
	go func() {
		if err := mux.Run(ctx); err != nil && ctx.Err() == nil {
			log.Printf("yamabiko: reading %s: %v", dev.Name(), err)
		}
	}()
	clientCtx, stopFirst := context.WithCancel(ctx)
	keepalive := doc.Dur("keepalive", 15*time.Second)

	// The transport value was validated before any TUN or route changes.
	var client relay.Transport
	if !haveNode {
		if w := relay.ObfsWarning(cfg.Obfs || cfg.Look != "", addrs[0].String()); w != "" {
			log.Printf("yamabiko: %s", w)
		}
		if w := relay.PrefixWarning(cfg.Transport, cfg.Obfs, cfg.ObfsPrefix, cfg.Look, addrs[0].String()); w != "" {
			log.Printf("yamabiko: %s", w)
		}
	}
	if haveNode {
		// Structured per-node path: build from the active node's own server/
		// password/transport/obfs. A move to another node builds its client
		// beside this one (liveClient).
		n, nb := activeNode, activeNodeBuild
		client = nodeClient(nb, addrs[0], port, keepalive)
		exitNames = []string{n.Name}
		log.Printf("yamabiko: node %q via %s (transport=%s obfs=%v)", n.Name, nb.Addr, n.Transport, nb.Cfg.Obfs)
	} else {
		client = relay.NewPacketClient(port, addrs, cfg, keepalive)
		if tp != yamabikoTransportUDP {
			log.Printf("yamabiko: transport=%s -> %s", tp, addrs[0])
		}
	}
	log.Printf("yamabiko: %s <-> exits %v (active %s, calibrate=%v fec=%v obfs=%v)", dev.Name(), exitNames, exitNames[0], cfg.Calibrate, cfg.FEC.Enabled, cfg.Obfs)
	if err := client.Start(clientCtx); err != nil {
		log.Fatalf("yamabiko: %v", err)
	}
	live := newMovingTunnel(ctx, mux, client, port, stopFirst, movingParts{
		doc: doc, cfgPath: path, cfg: cfg, nodes: nodes, haveNode: haveNode, active: exitNames[0],
		exitNames: exitNames, addrs: addrs, pinned: pinned, keepalive: keepalive,
		hosts: func() *netcfg.HostRoutes { return deskHosts }, devName: dev.Name(),
	})
	streams.setOpener(live) // the streams of the client a connection goes by
	if len(lanes) > 0 || desk != nil {
		// Lanes: each is set to a node whose client runs beside the active
		// one, and a rule that names a lane sends its names there. Without
		// lanes the desk's lists may still name networks to refuse.
		_, routing, _ := laneRoutingOf(doc, desk) // validated at startup
		if len(lanes) > 0 && desk == nil && len(routing.nets) == 0 {
			log.Print("yamabiko: [lanes]: names are not read (names.enabled = false) and no address rule names a lane: nothing goes by one")
		}
		if desk != nil {
			live.moved = func(string) { desk.DropAnswers() } // asked from the lane's old exit
		}
		live.setLanes(lanes, routing)
		streams.setLaneRouting(routing) // no application-lane callback on a desktop: flows go as they did
		mux.Place(live.place)
		for _, name := range laneNames(lanes) {
			log.Printf("yamabiko: lane %q is set to %q", name, lanes[name])
		}
	}
	if so, ok := client.(streamOpener); ok {
		if so.StreamsAvailable() {
			do, _ := so.(datagramOpener)
			log.Printf("yamabiko: the exit takes streams: new TCP connections %s; UDP flows %s",
				map[bool]string{true: "end here and the exit opens them", false: "go as packets (streams.tcp = false)"}[streamsTCP],
				map[bool]string{true: "go as datagrams on streams", false: "go as packets"}[streamsUDP && do != nil && do.DatagramsAvailable()])
		}
	}
	if engine != nil {
		go func() {
			t := time.NewTicker(30 * time.Second)
			defer t.Stop()
			for {
				select {
				case <-ctx.Done():
					return
				case <-t.C:
					engine.Maintain(5 * time.Minute)
				}
			}
		}()
	}
	if addr := doc.Str("metrics", ""); addr != "" {
		stop, err := metrics.Serve(addr, live.Stats, live.Hops)
		if err != nil {
			log.Fatalf("yamabiko: metrics: %v", err)
		}
		defer stop()
		log.Printf("yamabiko: metrics at http://%s/ (Prometheus at /metrics)", addr)
	}
	if addr := doc.Str("control", ""); addr != "" {
		stopControl, err := runControl(addr, live, live.names, path, engine, nsEngine, desk, stop)
		if err != nil {
			log.Fatalf("yamabiko: control: %v", err)
		}
		defer stopControl()
		log.Printf("yamabiko: control plane at http://%s/ (/status · POST /switch?exit=NAME · /logs · POST /quit)", addr)
	}

	// Existing on-link routes (LAN, the tun subnet) are more specific than the
	// tunnel's /1 halves, so they keep working untouched.
	r, err := getRoutes()
	if err != nil {
		log.Fatalf("yamabiko: split-route setup: %v", err)
	}
	defer r.Close()
	if err := r.Split(direct, pinned); err != nil {
		log.Fatalf("yamabiko: split-route setup: %v", err)
	}
	home, _ := domesticOf(doc)
	log.Printf("yamabiko: split tunnel up — %d direct CIDRs (domestic: %s), default via %s",
		len(direct), home, dev.Name())
	if desk != nil {
		desk.TunnelUp()
	}
	for _, a := range pinned {
		logWirePath(cfg.Control, a, dev.Name())
	}
	if desk != nil {
		// The networks of the lists have routes of their own beside these,
		// set again whenever a list changes.
		if rr := r.Ranges(); rr == nil {
			log.Printf("yamabiko: names: the lists' networks get no routes of their own (range routes unavailable)")
		} else {
			listRoutes.Store(&listRouting{routes: rr, through: throughResolvers(doc)})
			defer func() { listRoutes.Store(nil); rr.Close() }()
			routeLists(desk)
		}
	}

	// Unless told otherwise, keep the host's IPv6 from leaving beside the
	// tunnel: route it into the TUN, where the client refuses it and
	// applications fall back to IPv4, or, with route.ipv6 = "tunnel", carries
	// it. The route is the same one.
	if blockIPv6(doc) || carryIPv6(doc) {
		if undo, err := netcfg.SinkIPv6(dev.Name()); err != nil {
			log.Printf("yamabiko: IPv6 is NOT kept off the physical interface (%v); if this host has IPv6, it bypasses the tunnel", err)
		} else {
			defer undo()
			if carryIPv6(doc) {
				log.Printf("yamabiko: IPv6 (%s) goes through the tunnel, from %v; what goes direct goes by IPv4", netcfg.GlobalIPv6, own6.Addr())
			} else {
				log.Printf("yamabiko: IPv6 (%s) is refused while the tunnel is up; route.ipv6 = \"direct\" lets it bypass the tunnel instead", netcfg.GlobalIPv6)
			}
		}
	}
	// And names must resolve through the tunnel, or a wrong answer from the
	// local resolver is all the tunnel ever gets to connect to.
	if desk != nil && len(dnsOrNone(doc)) == 0 {
		log.Printf("yamabiko: names: dns = [] leaves the system's resolvers as they are; names are sorted only for questions asked of a resolver the tunnel carries")
	}
	if servers, _ := dnsServers(doc); len(servers) > 0 { // validated at startup
		if undo, err := netcfg.SetupDNS(dev.Name(), servers); err != nil {
			log.Printf("yamabiko: DNS is left as the system has it (%v); names resolve through the tunnel only if the system's resolver is an address routed into it", err)
		} else {
			defer undo()
			log.Printf("yamabiko: DNS via the tunnel: %v (dns = [] leaves the system's resolvers alone)", servers)
		}
	}
	if desk != nil {
		go keepLists(ctx, listKeeper{cfgPath: path, desk: desk}) // lists named by their addresses, fetched now that names resolve
	}
	// A gateway for the devices at home: those that use this machine as their
	// gateway go into the tunnel, or out directly, as this machine's own
	// traffic does, their DNS through the names desk.
	if doc.Bool("gateway.enabled", false) {
		undo, err := setupLANGateway(doc, dev.Name(), tunAddr, physName)
		if err != nil {
			log.Fatalf("yamabiko: gateway: %v", err)
		}
		defer undo()
	}

	<-ctx.Done()
	waitDesk() // its resolvers' connections close while the routes still stand
	waitWires(live.transports()...)
}

// parseExits builds the ordered exit list from the config: either `exits`
// ("name=host:port" entries) or a plain `server` (scalar/array; name = addr).
// If `active` names one of them, it is moved first so the client starts there.
func parseExits(d *conf.Doc) (names []string, addrs []*net.UDPAddr, err error) {
	type ex struct{ name, addr string }
	var list []ex
	if d.Has("exits") {
		for _, e := range d.Strs("exits") {
			name, addr, ok := strings.Cut(e, "=")
			name, addr = strings.TrimSpace(name), strings.TrimSpace(addr)
			if !ok || name == "" || addr == "" {
				return nil, nil, fmt.Errorf("exit %q must be name=host:port", e)
			}
			list = append(list, ex{name, addr})
		}
	} else {
		for _, s := range d.Strs("server") {
			if s = strings.TrimSpace(s); s != "" {
				list = append(list, ex{s, s}) // name = address
			}
		}
	}
	if len(list) == 0 {
		return nil, nil, fmt.Errorf(`no exits configured (set exits=["name=host:port",...] or server="host:port")`)
	}
	if active := strings.TrimSpace(d.Str("active", "")); active != "" {
		found := false
		for i := range list {
			if list[i].name == active {
				list[0], list[i] = list[i], list[0]
				found = true
				break
			}
		}
		if !found {
			return nil, nil, fmt.Errorf("active exit %q does not exist", active)
		}
	}
	for _, e := range list {
		a, rerr := resolveServerAddr(context.Background(), e.addr)
		if rerr != nil {
			return nil, nil, fmt.Errorf("resolve exit %q (%s): %w", e.name, e.addr, rerr)
		}
		names = append(names, e.name)
		addrs = append(addrs, a)
	}
	return names, addrs, nil
}

// physicalInterface finds the interface index and name that currently reaches
// the internet — used to pin the native direct engine's sockets to the physical
// NIC. It must be called before the TUN becomes the default route. Returns
// index 0 if it cannot be determined.
func physicalInterface() (index int, name string) {
	c, err := net.Dial("udp", "8.8.8.8:80") // no packets sent; just picks a source
	if err != nil {
		return 0, ""
	}
	defer c.Close()
	local := c.LocalAddr().(*net.UDPAddr).IP
	ifaces, err := net.Interfaces()
	if err != nil {
		return 0, ""
	}
	for _, ifc := range ifaces {
		addrs, _ := ifc.Addrs()
		for _, a := range addrs {
			var ip net.IP
			switch v := a.(type) {
			case *net.IPNet:
				ip = v.IP
			case *net.IPAddr:
				ip = v.IP
			}
			if ip != nil && ip.Equal(local) {
				return ifc.Index, ifc.Name
			}
		}
	}
	return 0, ""
}

// defaultDNS are the resolvers the TUN adapter is given when the config names
// none: two public resolvers, which are cut out of the domestic networks
// (domesticCIDRs), so queries to them are routed into the tunnel.
var defaultDNS = []string{"1.1.1.1", "8.8.8.8"}

// dnsOrNone is dnsServers for a config already validated.
func dnsOrNone(d *conf.Doc) []netip.Addr {
	s, _ := dnsServers(d)
	return s
}

// dnsServers is the `dns` key: the resolvers to hand the TUN adapter. Unset means
// defaultDNS; an empty list leaves the system's DNS alone.
func dnsServers(d *conf.Doc) ([]netip.Addr, error) {
	raw := defaultDNS
	if d.Has("dns") {
		raw = d.Strs("dns")
	}
	var out []netip.Addr
	for _, s := range raw {
		if s = strings.TrimSpace(s); s == "" {
			continue
		}
		a, err := parseIPv4ConfigAddr("dns", s, "")
		if err != nil {
			return nil, err
		}
		out = append(out, a)
	}
	return out, nil
}

const (
	routeIPv6Block  = "block"  // refuse IPv6 while the tunnel is up (the default)
	routeIPv6Direct = "direct" // leave IPv6 to the physical interface, outside the tunnel
	routeIPv6Tunnel = "tunnel" // carry it: tun-addr has the adapter's IPv6 address
)

// parseRouteIPv6 is the `route.ipv6` key.
func parseRouteIPv6(raw string) (string, error) {
	switch v := strings.ToLower(strings.TrimSpace(raw)); v {
	case "", routeIPv6Block:
		return routeIPv6Block, nil
	case routeIPv6Direct, routeIPv6Tunnel:
		return v, nil
	default:
		return "", fmt.Errorf("route.ipv6 must be %q, %q or %q, got %q", routeIPv6Block, routeIPv6Direct, routeIPv6Tunnel, raw)
	}
}

func blockIPv6(d *conf.Doc) bool {
	v, _ := parseRouteIPv6(d.Str("route.ipv6", "")) // validated at startup
	return v == routeIPv6Block
}

func carryIPv6(d *conf.Doc) bool {
	v, _ := parseRouteIPv6(d.Str("route.ipv6", ""))
	return v == routeIPv6Tunnel
}

// tunAddrs are the adapter's addresses, as validated: the IPv4 one and,
// where IPv6 is carried, the IPv6 one.
func tunAddrs(d *conf.Doc) (v4, v6 netip.Prefix) {
	raw := strings.TrimSpace(d.Str("tun-addr", ""))
	if raw == "" {
		raw = socksTunAddr
	}
	v4, v6, _ = netcfg.TunAddrs(raw)
	return v4, v6
}

// linkOnly6 drops what an adapter's own IPv6 says to its link -- multicast,
// and what is for a link-local address -- where IPv6 is carried: nobody
// beyond the link can answer it, and an idle machine says it all the time.
type linkOnly6 struct{}

func (linkOnly6) RouteOutbound(pkt []byte) bool {
	return len(pkt) < 40 || pkt[0]>>4 != 6 || pkt[24] != 0xff && (pkt[24] != 0xfe || pkt[25]&0xc0 != 0x80)
}

func (linkOnly6) RouteInbound([]byte) bool { return true }

func parseIPv4ConfigAddr(key, raw, def string) (netip.Addr, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		raw = def
	}
	addr, err := netip.ParseAddr(raw)
	if err != nil || !addr.Is4() {
		return netip.Addr{}, fmt.Errorf("%s must be an IPv4 address, got %q", key, raw)
	}
	return addr, nil
}

const (
	yamabikoTransportUDP         = "udp"
	yamabikoTransportFakeTCP     = "faketcp"
	yamabikoTransportFakeTCPAuto = "faketcp-auto"
)

// oldTransport says what became of the TCP channel, if the configuration asks for it.
func oldTransport(d *conf.Doc) {
	const gone = "asks for the TCP channel, which is gone: UDP is used. Where UDP does not get through, make it faketcp-auto"
	if tp := strings.ToLower(strings.TrimSpace(d.Str("transport", ""))); tp == "tcp" || tp == "auto" {
		log.Printf("yamabiko: transport = %q %s", tp, gone)
	}
	for _, n := range d.Strs("nodes") {
		if strings.Contains(n, "transport=tcp") || strings.Contains(n, "transport=auto") {
			_, name, _ := strings.Cut(n, "#")
			log.Printf("yamabiko: the link of node %q %s", name, gone)
		}
	}
}

func parseYamabikoTransport(raw string) (string, error) {
	tp := strings.ToLower(strings.TrimSpace(raw))
	if tp == "" {
		tp = yamabikoTransportUDP
	}
	switch tp {
	case yamabikoTransportUDP, yamabikoTransportFakeTCP, yamabikoTransportFakeTCPAuto:
		return tp, nil
	case "tcp", "auto": // the TCP channel of releases before 312 (oldTransport says so)
		return yamabikoTransportUDP, nil
	default:
		return "", fmt.Errorf("invalid transport %q (want udp, faketcp, or faketcp-auto)", raw)
	}
}

// configTransport is the config's transport as it is used, or as it stands where it is none.
func configTransport(d *conf.Doc) string {
	raw := d.Str("transport", "")
	if tp, err := parseYamabikoTransport(raw); err == nil {
		return tp
	}
	return raw
}

// configAlso is the config's also: further ways to the exits' server, by
// commas as in a link's also= — an address of its own (the server's own
// ports, the hop range the app spreads included), or IP:PORT of what
// forwards to it (that one way only). Nodes carry their own in their
// links; this one is the exits' and never a node's (shapeNode).
func configAlso(d *conf.Doc) ([]netip.AddrPort, error) {
	raw := strings.TrimSpace(d.Str("also", ""))
	if raw == "" {
		return nil, nil
	}
	n := subscribe.Node{Also: raw}
	if !n.AlsoValid() {
		return nil, fmt.Errorf("also=%q: want IP addresses, hostnames, or either with :PORT, by commas", raw)
	}
	// Named ways answer at their last-known addresses: prepare resolved
	// them before the tunnel, and validation must not do DNS. One never
	// resolved is dropped, the other ways stand.
	return resolvedWays(n), nil
}

// configLook is the config's look: "quic", or "" for none (which may be written
// "none", as the panel's form does).
func configLook(d *conf.Doc) string {
	switch v := strings.ToLower(strings.TrimSpace(d.Str("look", ""))); v {
	case "none":
		return ""
	case "tls":
		if configTransport(d) == yamabikoTransportUDP {
			return "quic" // of the TCP channel, whose place UDP takes
		}
		return v
	default:
		return v
	}
}

// configLookName is the server name the config's look asks for. Without a look
// there is none, whatever the file keeps under look-name: the panel's form
// leaves what was typed there when the look is turned off.
func configLookName(d *conf.Doc) string {
	if configLook(d) == "" {
		return ""
	}
	return strings.TrimSpace(d.Str("look-name", ""))
}

func relayTransportForYamabiko(tp string) string {
	switch tp {
	case yamabikoTransportFakeTCP:
		return "faketcp"
	case yamabikoTransportFakeTCPAuto:
		return "auto"
	default:
		return "udp"
	}
}

// findConfig looks for yamabiko.toml in the cwd, then /etc/tsubasa.
func findConfig() string {
	for _, p := range []string{"yamabiko.toml", "/etc/tsubasa/yamabiko.toml"} {
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	return ""
}
