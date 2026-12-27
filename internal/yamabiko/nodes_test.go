// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

package yamabiko

import (
	"bytes"
	"fmt"
	"testing"

	"github.com/AFK-in-RL/tsubasa/conf"
	"github.com/AFK-in-RL/tsubasa/crypto"
	"github.com/AFK-in-RL/tsubasa/relay"
	"github.com/AFK-in-RL/yamabiko/internal/approute"
	"github.com/AFK-in-RL/yamabiko/internal/subscribe"
)

func TestNodesFromDocAndPick(t *testing.T) {
	doc, err := conf.Parse([]byte(
		`nodes = ["tsubasa://pw1@a.example:443?transport=tcp&obfs=tls&sni=www.x.com#Tokyo", ` +
			`"tsubasa://pw2@b.example:15300#Osaka"]`))
	if err != nil {
		t.Fatal(err)
	}
	nodes, err := nodesFromDoc(doc)
	if err != nil {
		t.Fatal(err)
	}
	if len(nodes) != 2 || nodes[0].Name != "Tokyo" || nodes[1].Name != "Osaka" {
		t.Fatalf("nodes = %+v", nodes)
	}
	if nodes[0].Transport != "udp" || nodes[0].SNI != "" || !nodes[0].Obfs { // transport=tcp of before 312 reads as udp
		t.Errorf("Tokyo parsed wrong: %+v", nodes[0])
	}

	if n, ok := pickNode(nodes, "Osaka"); !ok || n.Name != "Osaka" {
		t.Errorf("pick Osaka = %+v ok=%v", n, ok)
	}
	if n, _ := pickNode(nodes, ""); n.Name != "Tokyo" {
		t.Errorf("pick empty should be first (Tokyo), got %s", n.Name)
	}
	if _, ok := pickNode(nodes, "missing"); ok {
		t.Error("pick missing should fail instead of silently selecting the first node")
	}
	if _, ok := pickNode(nil, "x"); ok {
		t.Error("pick from empty should be !ok")
	}
}

func TestNodesFromDocRejectsInvalidURI(t *testing.T) {
	doc, err := conf.Parse([]byte(`nodes = ["other://bad"]`))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := nodesFromDoc(doc); err == nil {
		t.Fatal("expected invalid node URI to error")
	}
}

func TestApplyRulesRejectsMalformedRules(t *testing.T) {
	p := approute.NewPolicy(nil, nil, nil)
	if err := applyRules(p, []string{"cidr,8.8.8.0/24,direct"}); err != nil {
		t.Fatal(err)
	}
	for _, rule := range []string{
		"domain-only",
		"cidr,not-a-cidr,direct",
		"bogus,example.com,direct",
		"cidr,10.0.0.0/8,wat",
	} {
		if err := applyRules(p, []string{rule}); err == nil {
			t.Fatalf("expected error for rule %q", rule)
		}
	}
}

func TestApplyNode(t *testing.T) {
	base := relay.Config{MaxWire: 1452, FEC: relay.FECConfig{Enabled: true}}
	global := crypto.DerivePSK("global password, sufficiently long for test")

	// Node with its own password and TLS obfuscation.
	a := applyNode(base, subscribe.Node{
		Name: "A", Server: "a:443", Password: "nodepw", Transport: "udp",
		Obfs: true, ObfsPrefix: "tls",
	}, global)
	if a.Addr != "a:443" {
		t.Errorf("A build = %+v", a)
	}
	if !a.Cfg.Obfs || a.Cfg.ObfsPrefix != "tls" {
		t.Errorf("A obfs not applied: %+v", a.Cfg)
	}
	if bytes.Equal(a.Cfg.PSK, global) {
		t.Error("A should use its node password, not the global PSK")
	}
	if !bytes.Equal(a.Cfg.PSK, crypto.DerivePSK("nodepw")) {
		t.Error("A PSK should derive from its node password")
	}
	if a.Cfg.MaxWire != 1452 || !a.Cfg.FEC.Enabled {
		t.Error("A should inherit base config (MaxWire/FEC)")
	}

	// Node without a password -> global PSK; UDP; no obfs.
	b := applyNode(base, subscribe.Node{Name: "B", Server: "b:15300", Transport: "udp", Also: "2001:db8::7"}, global)
	if len(b.Cfg.Also) != 1 || b.Cfg.Also[0].String() != "[2001:db8::7]:0" {
		t.Errorf("B also = %v, want the node's further way in the relay config", b.Cfg.Also)
	}
	if !bytes.Equal(b.Cfg.PSK, global) {
		t.Error("B (no password) should use the global PSK")
	}
	if b.Cfg.Obfs {
		t.Error("B has no obfs configured")
	}

	// fake-TCP nodes use the datagram client with a fake-TCP relay transport.
	c := applyNode(base, subscribe.Node{Name: "C", Server: "c:15300", Transport: "faketcp-auto"}, global)
	if c.Cfg.Transport != "auto" {
		t.Fatalf("C relay transport = %q, want auto", c.Cfg.Transport)
	}

	// A node with the look: its handshake asks for the node's sni, and nothing
	// else wraps the wire, whatever the config says of obfuscation.
	withObfs := base
	withObfs.Obfs, withObfs.ObfsPrefix = true, "tls"
	d := applyNode(withObfs, subscribe.Node{Name: "D", Server: "d:443", Transport: "udp", Look: "quic", SNI: "www.example.org"}, global)
	if d.Cfg.Look != "quic" || d.Cfg.LookName != "www.example.org" || d.Cfg.Obfs {
		t.Fatalf("D: look %q, name %q, obfs %v", d.Cfg.Look, d.Cfg.LookName, d.Cfg.Obfs)
	}
	if err := d.Cfg.Validate(); err != nil { // the node's key is the global one, and with it the configuration stands
		t.Fatalf("D's configuration: %v", err)
	}
	// Under TCP headers the look is the TLS one, and the node's sni is the
	// look's name.
	f := applyNode(base, subscribe.Node{Name: "F", Server: "f:443", Transport: "faketcp", Look: "tls", SNI: "www.example.org"}, global)
	if f.Cfg.Look != "tls" || f.Cfg.LookName != "www.example.org" || f.Cfg.Transport != "faketcp" {
		t.Fatalf("F: look %q, name %q, transport %q", f.Cfg.Look, f.Cfg.LookName, f.Cfg.Transport)
	}
	// A top-level also is the exits': a node without one of its own (a via
	// node above all) must not inherit it.
	withAlso := base
	withAlso.Also = subscribe.Node{Also: "192.0.2.8"}.Ways()
	g := applyNode(withAlso, subscribe.Node{Name: "G", Server: "g:15300", Transport: "udp", Via: "chain"}, global)
	if len(g.Cfg.Also) != 0 {
		t.Fatalf("G also = %v, want none: the config's also is not a node's", g.Cfg.Also)
	}
	// The look is the node's own: under a config whose exits have it, a node
	// without it has none.
	withLook := base
	withLook.Look, withLook.LookName = "quic", "www.example.org"
	e := applyNode(withLook, subscribe.Node{Name: "E", Server: "e:15300", Transport: "udp", Obfs: true, ObfsPrefix: "tls"}, global)
	if e.Cfg.Look != "" || e.Cfg.LookName != "" || !e.Cfg.Obfs {
		t.Fatalf("E: look %q, name %q, obfs %v; the node has no look and has obfuscation", e.Cfg.Look, e.Cfg.LookName, e.Cfg.Obfs)
	}
}

func TestMergeNodeURIs(t *testing.T) {
	got := mergeNodeURIs(
		[]string{"tsubasa://a@h1#A", "tsubasa://b@h2#B", " "},
		[]string{"tsubasa://b@h2#B", "tsubasa://c@h3#C", ""}, // B duplicate, blanks
	)
	want := []string{"tsubasa://a@h1#A", "tsubasa://b@h2#B", "tsubasa://c@h3#C"}
	if len(got) != len(want) {
		t.Fatalf("merged = %v, want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("merged[%d] = %q, want %q", i, got[i], want[i])
		}
	}
}

// Where a node is behind a chain, the adapter's MTU is what a carried session
// takes in one datagram of the hop's mtu: smaller with a smaller mtu.
func TestTheAdapterOfAChainedNodeFollowsTheMTU(t *testing.T) {
	via := subscribe.Node{Name: "far", Server: "192.0.2.1:15300", Password: "own", Via: "chain"}
	for _, mtu := range []int{1452, 1280} {
		doc, err := conf.Parse([]byte(fmt.Sprintf("mtu = %d\nnodes = [%q]\n", mtu, via.URI())))
		if err != nil {
			t.Fatal(err)
		}
		if _, want := relay.CarriedSizes(mtu); tunMTU(doc) != want {
			t.Fatalf("mtu %d: the adapter's MTU is %d, want %d", mtu, tunMTU(doc), want)
		}
	}
	if _, small := relay.CarriedSizes(1280); small >= 1343 {
		t.Fatalf("a hop of 1280 leaves the adapter %d, no less than at 1452", small)
	}
}
