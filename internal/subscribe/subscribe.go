// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// Package subscribe handles tsubasa node share-links and subscriptions — the
// dominant way people distribute and import proxy nodes. A node is encoded as a
// tsubasa:// URI; a subscription is a (usually base64-wrapped) list of them,
// fetched from a URL. The client imports a subscription into its exit list.
//
//	tsubasa://PASSWORD@host:port?obfs=tls#Main
package subscribe

import (
	"context"
	"encoding/base64"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"
)

const (
	maxSubscriptionBody  = 4 << 20
	maxSubscriptionNodes = 4096
)

// Node is one importable tsubasa exit.
type Node struct {
	Name       string `json:"name"`
	Server     string `json:"server"` // host:port
	Password   string `json:"password"`
	Transport  string `json:"transport"`   // "udp" (default), "faketcp", or "faketcp-auto"
	Obfs       bool   `json:"obfs"`        // outer obfuscation on
	ObfsPrefix string `json:"obfs_prefix"` // "tls" / "none"
	SNI        string `json:"sni"`         // the server name the look asks for
	Look       string `json:"look"`        // "", "quic" (over UDP) or "tls" (under TCP headers): the browser's handshake a session opens as, in the obfuscation's place
	// Also is further ways to the server, by commas: an address of its own,
	// an IPv6 one beside its IPv4 one say, or IP:PORT of what forwards to
	// it. The session's paths are tried on them too. A bare address takes
	// the server's own ports (the hop range included, where the client
	// spreads one); an address with a port is that one way only.
	Also string `json:"also,omitempty"`
	// Via is the password of a chain of relays that carries the session: Server
	// is then its first relay, and the session under Password is with the server
	// at its end. Transport, obfuscation and look are the first hop's.
	Via string `json:"via,omitempty"`
}

// ParseURI parses one tsubasa:// share-link.
func ParseURI(s string) (Node, error) {
	u, err := url.Parse(strings.TrimSpace(s))
	if err != nil {
		return Node{}, err
	}
	if u.Scheme != "tsubasa" {
		return Node{}, fmt.Errorf("subscribe: not a tsubasa:// URI (%q)", u.Scheme)
	}
	if u.Host == "" {
		return Node{}, fmt.Errorf("subscribe: missing host in %q", s)
	}
	host, port, err := net.SplitHostPort(u.Host)
	if err != nil || host == "" {
		return Node{}, fmt.Errorf("subscribe: server must be host:port in %q", s)
	}
	pn, err := strconv.Atoi(port)
	if err != nil || pn <= 0 || pn > 0xFFFF {
		return Node{}, fmt.Errorf("subscribe: bad port %q in %q", port, s)
	}
	q := u.Query()
	n := Node{
		Name:       u.Fragment,
		Server:     u.Host,
		Transport:  strings.ToLower(q.Get("transport")),
		ObfsPrefix: strings.ToLower(q.Get("obfs")),
		SNI:        q.Get("sni"),
		Look:       strings.ToLower(q.Get("look")),
		Via:        q.Get("via"),
		Also:       q.Get("also"),
	}
	if u.User != nil {
		n.Password = u.User.Username()
		if suffix, ok := u.User.Password(); ok {
			n.Password += ":" + suffix
		}
	}
	if n.Transport == "" {
		n.Transport = "udp"
	}
	if n.Transport == "tcp" || n.Transport == "auto" {
		// The TCP channel of releases before 312 is gone: the same server
		// over UDP, and its TLS look as the QUIC one.
		n.Transport = "udp"
		if n.Look == "tls" {
			n.Look = "quic"
		}
	}
	if n.Look == "" {
		n.SNI = "" // that channel's
	}
	switch n.Transport {
	case "udp", "faketcp", "faketcp-auto":
	default:
		return Node{}, fmt.Errorf("subscribe: bad transport %q", n.Transport)
	}
	if n.Also != "" {
		if !n.AlsoValid() {
			return Node{}, fmt.Errorf("subscribe: also=%q: want IP addresses, hostnames, or either with :PORT, by commas", n.Also)
		}
		if n.Transport != "udp" && n.Transport != "faketcp-auto" || n.Via != "" {
			return Node{}, fmt.Errorf("subscribe: also is further ways over UDP to a server itself: not for transport=%s, nor beside via", n.Transport)
		}
	}
	// "quic" is the client's name for obfuscation whose prefix is a random
	// piece of a QUIC-looking first datagram (the config's prefix none): the
	// link carries it as obfs=quic so that "on, prefix none" has a spelling.
	switch n.ObfsPrefix {
	case "", "none":
		n.Obfs = false
	case "tls":
		n.Obfs = true
	case "quic":
		n.Obfs = true
		n.ObfsPrefix = "none"
	default:
		return Node{}, fmt.Errorf("subscribe: bad obfs %q", n.ObfsPrefix)
	}
	switch n.Look {
	case "":
	case "quic", "tls":
		// The look is a browser's handshake to a site's name, QUIC over UDP and
		// TLS under TCP headers, and stands where the obfuscation would: a link
		// that says more than one of these is mistaken, and a client that
		// guessed which was meant would dial the wrong thing.
		transports := map[string][]string{"quic": {"udp", "faketcp-auto"}, "tls": {"faketcp"}}[n.Look]
		switch {
		case n.SNI == "":
			return Node{}, fmt.Errorf("subscribe: look=%s needs sni, the server name to ask for", n.Look)
		case !slices.Contains(transports, n.Transport):
			return Node{}, fmt.Errorf("subscribe: look=%s is for the transports %v, not %q", n.Look, transports, n.Transport)
		case n.Obfs:
			return Node{}, fmt.Errorf("subscribe: look=%s takes the obfuscation's place; the link has both", n.Look)
		}
	default:
		return Node{}, fmt.Errorf("subscribe: bad look %q", n.Look)
	}
	if n.Name == "" {
		n.Name = u.Host // include the port so unnamed nodes on one host stay distinct
	}
	return n, nil
}

// AlsoHost is a named further way: resolved before the tunnel is built,
// with the last-known addresses kept for a reconnect whose DNS would
// otherwise walk into a half-open tunnel.
type AlsoHost struct {
	Host string
	Port uint16 // 0: the server's own ports, as a bare address
}

// AlsoValid reports whether every also= entry is an IP, an IP:PORT, a
// hostname, or a hostname:PORT.
func (n Node) AlsoValid() bool {
	if strings.TrimSpace(n.Also) == "" {
		return true
	}
	for _, e := range strings.Split(n.Also, ",") {
		if _, ok := parseAlsoEntry(e); !ok {
			return false
		}
	}
	return true
}

func parseAlsoEntry(e string) (AlsoHost, bool) {
	e = strings.TrimSpace(e)
	if e == "" {
		return AlsoHost{}, false
	}
	if a, err := netip.ParseAddr(e); err == nil {
		return AlsoHost{Host: a.Unmap().String()}, true
	}
	if p, err := netip.ParseAddrPort(e); err == nil {
		if p.Port() == 0 {
			return AlsoHost{}, false
		}
		return AlsoHost{Host: p.Addr().Unmap().String(), Port: p.Port()}, true
	}
	host, port := e, uint16(0)
	if h, ps, err := net.SplitHostPort(e); err == nil {
		pn, err := strconv.Atoi(ps)
		if err != nil || pn <= 0 || pn > 0xFFFF {
			return AlsoHost{}, false
		}
		host, port = h, uint16(pn)
	} else if strings.Contains(e, ":") {
		return AlsoHost{}, false
	}
	if !validHostname(host) {
		return AlsoHost{}, false
	}
	return AlsoHost{Host: strings.ToLower(host), Port: port}, true
}

func validHostname(h string) bool {
	if len(h) == 0 || len(h) > 253 || strings.HasPrefix(h, ".") || strings.HasSuffix(h, ".") {
		return false
	}
	for _, label := range strings.Split(h, ".") {
		if label == "" || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, c := range label {
			if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return true
}

// AlsoHosts is the named further ways, in order. IP entries are Ways().
func (n Node) AlsoHosts() []AlsoHost {
	var out []AlsoHost
	for _, e := range strings.Split(n.Also, ",") {
		if h, ok := parseAlsoEntry(e); ok {
			if _, err := netip.ParseAddr(h.Host); err != nil {
				out = append(out, h)
			}
		}
	}
	return out
}

// Ways is Also, taken apart; port 0 is the server's own ports.
func (n Node) Ways() []netip.AddrPort {
	var out []netip.AddrPort
	for _, s := range strings.Split(n.Also, ",") {
		if a, err := netip.ParseAddr(s); err == nil {
			out = append(out, netip.AddrPortFrom(a.Unmap(), 0))
		} else if p, err := netip.ParseAddrPort(s); err == nil && p.Port() != 0 {
			out = append(out, netip.AddrPortFrom(p.Addr().Unmap(), p.Port()))
		}
	}
	return out
}

// URI renders the node as a tsubasa:// share-link (inverse of ParseURI).
func (n Node) URI() string {
	u := url.URL{Scheme: "tsubasa", Host: n.Server, Fragment: n.Name}
	if n.Password != "" {
		u.User = url.User(n.Password)
	}
	q := url.Values{}
	if n.Transport != "" && n.Transport != "udp" {
		q.Set("transport", n.Transport)
	}
	if n.Obfs {
		p := n.ObfsPrefix
		switch p {
		case "":
			p = "tls"
		case "none":
			p = "quic" // ParseURI reads quic as obfuscation with the prefix none
		}
		q.Set("obfs", p)
	}
	if n.SNI != "" {
		q.Set("sni", n.SNI)
	}
	if n.Look != "" {
		q.Set("look", n.Look)
	}
	if n.Via != "" {
		q.Set("via", n.Via)
	}
	if n.Also != "" {
		q.Set("also", n.Also)
	}
	u.RawQuery = q.Encode()
	return u.String()
}

// ParseSubscription parses a subscription body: optionally base64-wrapped,
// newline-separated tsubasa:// URIs. Non-tsubasa and blank lines are skipped.
func ParseSubscription(body []byte) ([]Node, error) {
	text := strings.TrimSpace(string(body))
	if decoded, ok := tryBase64(text); ok {
		text = decoded
	}
	var nodes []Node
	for _, line := range strings.FieldsFunc(text, func(r rune) bool { return r == '\n' || r == '\r' }) {
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, "tsubasa://") {
			continue
		}
		n, err := ParseURI(line)
		if err != nil {
			return nil, err
		}
		nodes = append(nodes, n)
		if len(nodes) > maxSubscriptionNodes {
			return nil, fmt.Errorf("subscribe: node count exceeds %d", maxSubscriptionNodes)
		}
	}
	if len(nodes) == 0 {
		return nil, fmt.Errorf("subscribe: no tsubasa:// nodes found")
	}
	return nodes, nil
}

// Fetch downloads a subscription URL and parses it.
func Fetch(ctx context.Context, subURL string) ([]Node, error) {
	ctx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, subURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "yamabiko")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("subscribe: HTTP %d", resp.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxSubscriptionBody+1))
	if err != nil {
		return nil, err
	}
	if len(body) > maxSubscriptionBody {
		return nil, fmt.Errorf("subscribe: body exceeds %d bytes", maxSubscriptionBody)
	}
	return ParseSubscription(body)
}

// tryBase64 attempts to decode text as base64 (any common variant). It only
// reports success if the decoded bytes actually look like a node list, so a
// plaintext subscription is left untouched.
func tryBase64(text string) (string, bool) {
	compact := strings.Join(strings.Fields(text), "") // base64 may be wrapped
	for _, enc := range []*base64.Encoding{
		base64.StdEncoding, base64.RawStdEncoding,
		base64.URLEncoding, base64.RawURLEncoding,
	} {
		if dec, err := enc.DecodeString(compact); err == nil && strings.Contains(string(dec), "tsubasa://") {
			return string(dec), true
		}
	}
	return "", false
}
