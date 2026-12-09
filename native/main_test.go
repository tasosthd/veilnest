package main

import (
	"crypto/x509"
	"encoding/pem"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

func TestConfig(t *testing.T) {
	k := strings.Repeat("A", 43) + "="
	s := "[Interface]\nPrivateKey = " + k + "\nAddress = 10.77.1.2/32, fd77:766e:1::2/128\nDNS = 10.77.1.1\n\n[Peer]\nPublicKey = " + k + "\nEndpoint = 203.0.113.1:51820\nAllowedIPs = 0.0.0.0/1, 128.0.0.0/1, ::/1, 8000::/1\nPersistentKeepalive = 25\n"
	if e := validateConfig(s, false); e != nil {
		t.Fatal(e)
	}
	if e := validateConfig(s+"PostUp = arbitrary\n", false); e == nil {
		t.Fatal("accepted injected directive")
	}
	if e := validateConfig(strings.Replace(s, "203.0.113.1", "999.0.0.1", 1), false); e == nil {
		t.Fatal("accepted invalid address")
	}
	if runtime.GOOS != "windows" {
		s = strings.Replace(s, "0.0.0.0/1, 128.0.0.0/1, ::/1, 8000::/1", "0.0.0.0/0, ::/0", 1)
		if e := validateConfig(s, true); e == nil {
			t.Fatal("accepted unsupported kill switch")
		}
	}
}
func TestCertificate(t *testing.T) {
	root = t.TempDir()
	if e := initCert(); e != nil {
		t.Fatal(e)
	}
	b, e := os.ReadFile(filepath.Join(root, "cert.pem"))
	if e != nil {
		t.Fatal(e)
	}
	p, _ := pem.Decode(b)
	c, e := x509.ParseCertificate(p.Bytes)
	if e != nil {
		t.Fatal(e)
	}
	if e = c.VerifyHostname("127.0.0.1"); e != nil {
		t.Fatal(e)
	}
	if e = initCert(); e == nil {
		t.Fatal("overwrote credentials")
	}
}

func TestTransfer(t *testing.T) {
 rx, tx, ok := parseTransfer("peer 100 200\npeer2 50 20")
 if !ok || rx != 150 || tx != 220 { t.Fatal("incorrect transfer") }
 if _, _, ok := parseTransfer("peer -1 20"); ok { t.Fatal("accepted invalid counter") }
}
