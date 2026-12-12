package main

import (
	"encoding/binary"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"sort"
	"testing"
	"time"
)

func testList(t *testing.T) *blocklist {
	entries := map[uint64]byte{fnv1a("ads.example"): 1, fnv1a("track.example"): 2, fnv1a("adult.example"): 4}
	var keys []uint64
	for k := range entries {
		keys = append(keys, k)
	}
	sort.Slice(keys, func(i, j int) bool { return keys[i] < keys[j] })
	data := binary.LittleEndian.AppendUint32([]byte("VNSB"), uint32(len(keys)))
	for _, k := range keys {
		data = binary.LittleEndian.AppendUint64(data, k)
	}
	for _, k := range keys {
		data = append(data, entries[k])
	}
	list, err := parseBlocklist(data)
	if err != nil {
		t.Fatal(err)
	}
	return list
}

func dnsQuery(name ...string) []byte {
	m := []byte{0x12, 0x34, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0}
	for _, label := range name {
		m = append(append(m, byte(len(label))), label...)
	}
	return append(m, 0, 0, 1, 0, 1)
}

func TestShieldLevels(t *testing.T) {
	list := testList(t)
	for _, c := range []struct {
		name  string
		level int
		want  bool
	}{
		{"ads.example", 0, false}, {"ads.example", 1, true}, {"x.ADS.example.", 1, true},
		{"track.example", 1, false}, {"track.example", 2, true},
		{"adult.example", 2, false}, {"adult.example", 3, true}, {"site.xxx", 3, true}, {"site.xxx", 2, false},
		{"example", 3, false}, {"good.example", 3, false}, {"use-application-dns.net", 1, true},
	} {
		if got := list.blocks(c.name, c.level); got != c.want {
			t.Errorf("%s level %d: got %v", c.name, c.level, got)
		}
	}
	for _, bad := range [][]byte{nil, []byte("VNSB\x01\x00\x00\x00"), []byte("nope0000")} {
		if _, err := parseBlocklist(bad); err == nil {
			t.Error("invalid database accepted")
		}
	}
}

func TestShieldDNSServer(t *testing.T) {
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		m, _ := io.ReadAll(r.Body)
		m[2] |= 0x80
		_, _ = w.Write(append(m, make([]byte, 600)...)) // larger than plain UDP allows
	}))
	defer upstream.Close()
	s := newShieldDNS(testList(t))
	s.doh = []string{upstream.URL}
	s.level.Store(1)
	probe, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	address := probe.LocalAddr().String()
	probe.Close()
	if err := s.listen([]string{address}); err != nil {
		t.Fatal(err)
	}
	defer s.close()
	ask := func(network string, query []byte) []byte {
		conn, err := net.Dial(network, address)
		if err != nil {
			t.Fatal(err)
		}
		defer conn.Close()
		_ = conn.SetDeadline(time.Now().Add(5 * time.Second))
		if network == "tcp" {
			query = append(binary.BigEndian.AppendUint16(nil, uint16(len(query))), query...)
		}
		if _, err = conn.Write(query); err != nil {
			t.Fatal(err)
		}
		buffer := make([]byte, 4096)
		if network == "tcp" {
			var size uint16
			if err = binary.Read(conn, binary.BigEndian, &size); err == nil {
				_, err = io.ReadFull(conn, buffer[:size])
			}
			if err != nil {
				t.Fatal(err)
			}
			return buffer[:size]
		}
		n, err := conn.Read(buffer)
		if err != nil {
			t.Fatal(err)
		}
		return buffer[:n]
	}
	if m := ask("udp", dnsQuery("ads", "example")); m[3]&0x0f != 3 || m[2]&0x80 == 0 {
		t.Fatal("blocked name was not refused")
	}
	if m := ask("udp", dnsQuery("good", "example")); m[2]&0x02 == 0 || len(m) > 512 {
		t.Fatal("oversized answer was not truncated")
	}
	if m := ask("tcp", dnsQuery("good", "example")); len(m) < 600 || m[2]&0x02 != 0 {
		t.Fatal("TCP retry did not return the full answer")
	}
	s.doh = []string{"http://127.0.0.1:1"}
	if m := ask("udp", dnsQuery("good", "example")); m[3]&0x0f != 2 {
		t.Fatal("unreachable resolvers must report a server failure")
	}
	for i := 0; i < len(dnsQuery("a", "b")); i++ {
		s.answer(dnsQuery("a", "b")[:i])
	}
}

func TestTunnelDNSFollowsShield(t *testing.T) {
	config := "[Interface]\nDNS = 10.77.0.1\n[Peer]\n"
	shield = nil
	if tunnelDNS(config) != config {
		t.Fatal("config changed while Shield is off")
	}
	shield = &shieldDNS{}
	defer func() { shield = nil }()
	if tunnelDNS(config) != "[Interface]\nDNS = 127.0.0.1, ::1\n[Peer]\n" {
		t.Fatal("Shield not placed in the DNS path")
	}
}

func TestPaddedRegistryServers(t *testing.T) {
	got := validServers([]string{"127.0.0.1\x00\x00", "::1\x00", "\x00", "junk"})
	if len(got) != 2 || got[0] != "127.0.0.1" || !hasLoopback(got) {
		t.Fatalf("padded values not cleaned: %q", got)
	}
}

// Runs only when CI provides the real database.
func TestRealBlocklist(t *testing.T) {
	path := os.Getenv("VEILNEST_BLOCKLIST")
	if path == "" {
		t.Skip("VEILNEST_BLOCKLIST not set")
	}
	list, err := loadBlocklist(path)
	if err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"doubleclick.net", "pagead2.googlesyndication.com", "google-analytics.com"} {
		if !list.blocks(name, 1) {
			t.Error("not blocked:", name)
		}
	}
	for _, name := range []string{"pornhub.com", "www.xvideos.com"} {
		if !list.blocks(name, 3) || list.blocks(name, 2) {
			t.Error("adult level wrong for", name)
		}
	}
	for _, name := range []string{"google.com", "www.youtube.com", "apple.com", "github.com", "microsoft.com", "gov.gr", "nbg.gr", "wikipedia.org", "example.com", "veilnest-backend-production.up.railway.app"} {
		if list.blocks(name, 3) {
			t.Error("false positive:", name)
		}
	}
}
