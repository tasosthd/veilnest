package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
	"sync/atomic"
	"time"
)

var dohServers = []string{"https://1.1.1.1/dns-query", "https://9.9.9.9/dns-query"}

// shieldDNS answers this computer's DNS queries: listed names are refused,
// everything else is resolved over encrypted DNS. Nothing is logged.
type shieldDNS struct {
	list     *blocklist
	level    atomic.Int32
	fallback atomic.Value // []string: the network's own resolvers
	client   *http.Client
	doh      []string
	slots    chan struct{}
	closers  []io.Closer
}

func newShieldDNS(list *blocklist) *shieldDNS {
	s := &shieldDNS{list: list, doh: dohServers, slots: make(chan struct{}, 256), client: &http.Client{
		Timeout:   4 * time.Second,
		Transport: &http.Transport{ForceAttemptHTTP2: true, IdleConnTimeout: 30 * time.Second, MaxIdleConnsPerHost: 4},
	}}
	s.fallback.Store([]string{})
	return s
}

// listen binds UDP and TCP on every address. The first address is required.
func (s *shieldDNS) listen(addresses []string) error {
	for i, address := range addresses {
		packet, err := net.ListenPacket("udp", address)
		var stream net.Listener
		if err == nil {
			stream, err = net.Listen("tcp", address)
			if err != nil {
				packet.Close()
			}
		}
		if err != nil {
			if i == 0 {
				return errors.New("Port 53 is in use by another program (DNS tool or Internet Sharing). Close it and try again.")
			}
			continue // IPv6 loopback can be disabled.
		}
		s.closers = append(s.closers, packet, stream)
		go s.serveUDP(packet)
		go s.serveTCP(stream)
	}
	return nil
}

func (s *shieldDNS) close() {
	for _, c := range s.closers {
		_ = c.Close()
	}
	s.closers = nil
	s.client.CloseIdleConnections()
}

func (s *shieldDNS) serveUDP(conn net.PacketConn) {
	buffer := make([]byte, 4096)
	for {
		n, from, err := conn.ReadFrom(buffer)
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return
			}
			time.Sleep(10 * time.Millisecond) // Windows reports ICMP errors here.
			continue
		}
		query := append([]byte(nil), buffer[:n]...)
		s.slots <- struct{}{}
		go func() {
			defer func() { <-s.slots }()
			if answer := s.answer(query); answer != nil {
				_, _ = conn.WriteTo(fitUDP(query, answer), from)
			}
		}()
	}
}

func (s *shieldDNS) serveTCP(listener net.Listener) {
	for {
		conn, err := listener.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return
			}
			time.Sleep(10 * time.Millisecond)
			continue
		}
		s.slots <- struct{}{}
		go func() {
			defer func() { conn.Close(); <-s.slots }()
			_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
			var size uint16
			if binary.Read(conn, binary.BigEndian, &size) != nil || size > 4096 {
				return
			}
			query := make([]byte, size)
			if _, err := io.ReadFull(conn, query); err != nil {
				return
			}
			if answer := s.answer(query); answer != nil {
				_, _ = conn.Write(append(binary.BigEndian.AppendUint16(nil, uint16(len(answer))), answer...))
			}
		}()
	}
}

// question returns the queried name and the offset just past the question.
func question(m []byte) (string, int, bool) {
	if len(m) < 17 || m[2]&0x80 != 0 || binary.BigEndian.Uint16(m[4:6]) != 1 {
		return "", 0, false
	}
	var labels []string
	i := 12
	for i < len(m) && m[i] != 0 {
		n := int(m[i])
		if n > 63 || i+1+n >= len(m) {
			return "", 0, false
		}
		labels = append(labels, string(m[i+1:i+1+n]))
		i += 1 + n
	}
	if i+5 > len(m) {
		return "", 0, false
	}
	return strings.Join(labels, "."), i + 5, true
}

// reply builds an answer without records: code 3 is NXDOMAIN, 2 is SERVFAIL.
func dnsReply(query []byte, end int, code byte) []byte {
	m := append([]byte(nil), query[:end]...)
	m[2] = 0x80 | (m[2] & 0x01)
	m[3] = 0x80 | code
	for i := 6; i < 12; i++ {
		m[i] = 0
	}
	return m
}

// fitUDP asks the client to retry over TCP when the answer exceeds what it accepts.
func fitUDP(query, answer []byte) []byte {
	_, end, ok := question(query)
	if !ok {
		return answer
	}
	limit := 512
	// An EDNS OPT record: root name, type 41, then the accepted size.
	if len(query) >= end+5 && query[end] == 0 && binary.BigEndian.Uint16(query[end+1:]) == 41 {
		if size := int(binary.BigEndian.Uint16(query[end+3:])); size > limit {
			limit = size
		}
	}
	if len(answer) <= limit {
		return answer
	}
	short := dnsReply(query, end, answer[3]&0x0f)
	short[2] |= 0x02
	return short
}

func isLocalName(name string) bool {
	name = strings.ToLower(strings.TrimRight(name, "."))
	if !strings.Contains(name, ".") {
		return true
	}
	for _, suffix := range []string{".lan", ".home", ".local", ".internal", ".localdomain", ".arpa"} {
		if strings.HasSuffix(name, suffix) {
			return true
		}
	}
	return false
}

func (s *shieldDNS) answer(query []byte) []byte {
	name, end, ok := question(query)
	if !ok {
		return nil
	}
	if s.list.blocks(name, int(s.level.Load())) {
		return dnsReply(query, end, 3)
	}
	// Router and company names only exist on the network's own resolver.
	if isLocalName(name) {
		if m := s.plain(query); m != nil {
			return m
		}
	}
	for _, server := range s.doh {
		if m := s.encrypted(server, query); m != nil {
			return m
		}
	}
	// Captive portals and networks that block encrypted DNS still have to work.
	if m := s.plain(query); m != nil {
		return m
	}
	return dnsReply(query, end, 2)
}

func validAnswer(query, answer []byte) bool {
	return len(answer) >= 12 && answer[0] == query[0] && answer[1] == query[1] && answer[2]&0x80 != 0
}

func (s *shieldDNS) encrypted(server string, query []byte) []byte {
	request, err := http.NewRequestWithContext(context.Background(), http.MethodPost, server, bytes.NewReader(query))
	if err != nil {
		return nil
	}
	request.Header.Set("Content-Type", "application/dns-message")
	request.Header.Set("Accept", "application/dns-message")
	response, err := s.client.Do(request)
	if err != nil {
		return nil
	}
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, 65535))
	if err != nil || response.StatusCode != http.StatusOK || !validAnswer(query, body) {
		return nil
	}
	return body
}

func (s *shieldDNS) plain(query []byte) []byte {
	for _, server := range s.fallback.Load().([]string) {
		if _, _, err := net.SplitHostPort(server); err != nil {
			server = net.JoinHostPort(server, "53")
		}
		conn, err := net.DialTimeout("udp", server, 2*time.Second)
		if err != nil {
			continue
		}
		_ = conn.SetDeadline(time.Now().Add(2 * time.Second))
		buffer := make([]byte, 4096)
		n := 0
		if _, err = conn.Write(query); err == nil {
			n, err = conn.Read(buffer)
		}
		conn.Close()
		if err == nil && validAnswer(query, buffer[:n]) {
			return buffer[:n]
		}
	}
	return nil
}
