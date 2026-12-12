package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/rsa"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"
)

var root string
var mu sync.Mutex
var last time.Time
var started time.Time
var active bool

func command(path string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 18*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, path, args...)
	if runtime.GOOS == "darwin" {
		cmd.Env = []string{"PATH=" + filepath.Join(root, "tools") + ":/usr/bin:/bin:/usr/sbin:/sbin", "HOME=/var/root"}
	}
	out, err := cmd.CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("native command failed: %s", filepath.Base(path))
	}
	return strings.TrimSpace(string(out)), nil
}
func windowsTools(name string) string {
	bundled := filepath.Join(root, "tools", name)
	if _, err := os.Stat(bundled); err == nil {
		return bundled
	}
	// Legacy manual installs continue working until migrated by the installer.
	return filepath.Join(os.Getenv("ProgramFiles"), "WireGuard", name)
}
func wgQuick() string    { return filepath.Join(root, "tools", "wg-quick") }
func configPath() string { return filepath.Join(root, "veilnest.conf") }
func iface() string {
	if runtime.GOOS == "darwin" {
		b, e := os.ReadFile("/var/run/wireguard/veilnest.name")
		if e == nil && regexp.MustCompile(`^utun[0-9]+$`).MatchString(strings.TrimSpace(string(b))) {
			return strings.TrimSpace(string(b))
		}
		return ""
	}
	return "veilnest"
}
func wg() string {
	if runtime.GOOS == "windows" {
		return windowsTools("wg.exe")
	}
	return filepath.Join(root, "tools", "wg")
}
func validateConfig(s string, kill bool) error {
	if len(s) > 2048 || strings.Contains(s, "\r") {
		return errors.New("Invalid tunnel configuration")
	}
	lines := strings.Split(strings.TrimSpace(s), "\n")
	if len(lines) != 10 || lines[0] != "[Interface]" || lines[4] != "" || lines[5] != "[Peer]" || lines[9] != "PersistentKeepalive = 25" {
		return errors.New("Invalid configuration structure")
	}
	patterns := map[int]string{1: `^PrivateKey = [A-Za-z0-9+/]{43}=$`, 2: `^Address = 10\.77\.[0-9]{1,3}\.[0-9]{1,3}/32, fd[0-9a-f]{2}:[0-9a-f]+:[0-9a-f]+::[0-9a-f]+/128$`, 3: `^DNS = 10\.(77|78)\.[0-9]{1,3}\.1$`, 6: `^PublicKey = [A-Za-z0-9+/]{43}=$`, 7: `^Endpoint = [0-9.]+:[0-9]{1,5}$`}
	for i, p := range patterns {
		if !regexp.MustCompile(p).MatchString(lines[i]) {
			return errors.New("Invalid tunnel field")
		}
	}
	address := strings.Split(strings.TrimPrefix(lines[2], "Address = "), ", ")[0]
	ip, _, err := net.ParseCIDR(address)
	dns := net.ParseIP(strings.TrimPrefix(lines[3], "DNS = "))
	if err != nil || ip.To4() == nil || dns.To4() == nil || ip.To4()[2] != dns.To4()[2] {
		return errors.New("DNS must belong to the selected node")
	}
	host, port, e := net.SplitHostPort(strings.TrimPrefix(lines[7], "Endpoint = "))
	p, _ := strconv.Atoi(port)
	if e != nil || net.ParseIP(host) == nil || p < 1 || p > 65535 {
		return errors.New("Invalid endpoint")
	}
	allowed := "AllowedIPs = 0.0.0.0/1, 128.0.0.0/1, ::/1, 8000::/1"
	if kill {
		if runtime.GOOS != "windows" {
			return errors.New("Kill switch not supported on this OS")
		}
		allowed = "AllowedIPs = 0.0.0.0/0, ::/0"
	}
	if lines[8] != allowed {
		return errors.New("Invalid allowed routes")
	}
	return nil
}
func windowsServiceExists() (bool, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, err := exec.CommandContext(ctx, filepath.Join(os.Getenv("SystemRoot"), "System32", "sc.exe"), "query", "WireGuardTunnel$veilnest").CombinedOutput()
	if err == nil { return true, nil }
	var exit *exec.ExitError
	if errors.As(err, &exit) {
		if exit.ExitCode() == 1060 { return false, nil }
		if exit.ExitCode() == 1072 { return true, nil }
	}
	return false, errors.New("Cannot verify Veilnest tunnel service state")
}
func stop() error {
	if runtime.GOOS == "windows" {
		exists, e := windowsServiceExists()
		if e != nil { return e }
		if exists {
			_, _ = command(windowsTools("wireguard.exe"), "/uninstalltunnelservice", "veilnest")
			for i := 0; i < 20; i++ {
				exists, e = windowsServiceExists()
				if e != nil { return e }
				if !exists { break }
				time.Sleep(500 * time.Millisecond)
			}
			if exists { return errors.New("Tunnel service could not be removed") }
		}
	} else if runtime.GOOS == "darwin" {
		if iface() != "" {
			if _, e := command(wgQuick(), "down", configPath()); e != nil {
				return e
			}
		}
	} else {
		return errors.New("Unsupported operating system")
	}
	active = false
	started = time.Time{}
	if e := os.Remove(configPath()); e != nil && !os.IsNotExist(e) {
		return errors.New("Could not remove tunnel configuration")
	}
	return nil
}
func connect(c string, kill bool) error {
	if e := validateConfig(c, kill); e != nil {
		return e
	}
	if _, e := os.Stat(configPath()); e == nil || active {
		if e = stop(); e != nil {
			return e
		}
	}
	if e := os.WriteFile(configPath(), []byte(tunnelDNS(c)), 0600); e != nil {
		return errors.New("Cannot write protected config")
	}
	var e error
	if runtime.GOOS == "windows" {
		_, e = command(windowsTools("wireguard.exe"), "/installtunnelservice", configPath())
	} else if runtime.GOOS == "darwin" {
		_, e = command(wgQuick(), "up", configPath())
	} else {
		e = errors.New("Unsupported OS")
	}
	if e != nil {
		_ = stop()
		return e
	}
	active = true
	started = time.Now()
	last = started
	return nil
}
func status() (bool, bool) {
	i := iface()
	if i == "" {
		return false, false
	}
	out, e := command(wg(), "show", i, "latest-handshakes")
	if e != nil {
		return false, false
	}
	for _, line := range strings.Split(out, "\n") {
		f := strings.Fields(line)
		if len(f) == 2 {
			t, _ := strconv.ParseInt(f[1], 10, 64)
			if t > 0 && time.Since(time.Unix(t, 0)) < 180*time.Second && time.Unix(t, 0).After(started.Add(-10*time.Second)) {
				return true, true
			}
		}
	}
	return true, false
}
// Read counters only; no destinations, browsing history or private keys.
func parseTransfer(out string) (uint64, uint64, bool) {
	var rx, tx uint64
	for _, line := range strings.Split(out, "\n") {
		f := strings.Fields(line)
		if len(f) != 3 { return 0, 0, false }
		r, e := strconv.ParseUint(f[1], 10, 64)
		t, e2 := strconv.ParseUint(f[2], 10, 64)
		if e != nil || e2 != nil || r > ^uint64(0)-rx || t > ^uint64(0)-tx { return 0, 0, false }
		rx += r; tx += t
	}
	return rx, tx, true
}
func initCert() error {
	if e := os.MkdirAll(root, 0700); e != nil {
		return e
	}
	if _, e := os.Stat(filepath.Join(root, "token")); e == nil {
		return errors.New("Helper already initialized")
	}
	k, e := rsa.GenerateKey(rand.Reader, 3072)
	if e != nil {
		return e
	}
	serial, e := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 128))
	if e != nil {
		return e
	}
	cert := x509.Certificate{SerialNumber: serial, Subject: pkix.Name{CommonName: "Veilnest local helper"}, NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().AddDate(10, 0, 0), IPAddresses: []net.IP{net.ParseIP("127.0.0.1")}, KeyUsage: x509.KeyUsageDigitalSignature | x509.KeyUsageKeyEncipherment | x509.KeyUsageCertSign, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}, BasicConstraintsValid: true, IsCA: true}
	der, e := x509.CreateCertificate(rand.Reader, &cert, &cert, &k.PublicKey, k)
	if e != nil {
		return e
	}
	b := make([]byte, 32)
	if _, e = rand.Read(b); e != nil {
		return e
	}
	files := map[string][]byte{"cert.pem": pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), "key.pem": pem.EncodeToMemory(&pem.Block{Type: "RSA PRIVATE KEY", Bytes: x509.MarshalPKCS1PrivateKey(k)}), "token": []byte(hex.EncodeToString(b))}
	for n, v := range files {
		if e = os.WriteFile(filepath.Join(root, n), v, 0600); e != nil {
			return e
		}
	}
	return nil
}
func run() error {
	token, e := os.ReadFile(filepath.Join(root, "token"))
	if e != nil {
		return e
	}
	if e = stop(); e != nil {
		fmt.Fprintln(os.Stderr, "Startup cleanup requires attention")
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Cache-Control", "no-store")
		// Read the whole request before answering: Windows resets a connection closed
		// with unread data, which can lose the reply.
		body, _ := io.ReadAll(io.LimitReader(r.Body, 8192))
		r.Body = io.NopCloser(bytes.NewReader(body))
		reply := func(code int, v any) { w.WriteHeader(code); _ = json.NewEncoder(w).Encode(v) }
		if r.Method != "POST" || subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), []byte("Bearer "+string(token))) != 1 {
			reply(401, map[string]string{"error": "Unauthorized"})
			return
		}
		mu.Lock()
		defer mu.Unlock()
		last = time.Now()
		switch r.URL.Path {
		case "/status":
			up, hs := status()
			result := map[string]any{"up": up, "handshake": hs}
			if up {
				if i := iface(); i != "" {
					if out, err := command(wg(), "show", i, "transfer"); err == nil {
						if rx, tx, ok := parseTransfer(out); ok { result["rx"] = rx; result["tx"] = tx }
					}
				}
			}
			reply(200, result)
		case "/shield-status":
			reply(200, getShield())
		case "/shield-set":
			var req struct{ Level *int `json:"level"` }
			d := json.NewDecoder(io.LimitReader(r.Body, 128))
			d.DisallowUnknownFields()
			if d.Decode(&req) != nil || req.Level == nil {
				reply(400, map[string]string{"error": "Invalid Shield request"})
				return
			}
			state, err := setShield(*req.Level)
			if err != nil {
				reply(500, map[string]string{"error": err.Error()})
				return
			}
			reply(200, state)
		case "/local-shield-status":
            state, err := getLocalShield()
            if err != nil { reply(500, map[string]string{"error": err.Error()}); return }
            reply(200, state)
        case "/local-shield-set":
            var req struct { Enabled *bool `json:"enabled"` }
            d := json.NewDecoder(io.LimitReader(r.Body, 128))
            d.DisallowUnknownFields()
            if d.Decode(&req) != nil || req.Enabled == nil || d.Decode(new(any)) != io.EOF {
                reply(400, map[string]string{"error": "Invalid Local Shield request"}); return
            }
            state, err := setLocalShield(*req.Enabled)
            if err != nil { reply(500, map[string]string{"error": err.Error()}); return }
            reply(200, state)
        case "/disconnect":
			if e := stop(); e != nil {
				reply(500, map[string]string{"error": e.Error()})
				return
			}
			reply(200, map[string]bool{"ok": true})
		case "/connect":
			var req struct {
				Config string `json:"config"`
				Kill   bool   `json:"kill"`
			}
			d := json.NewDecoder(io.LimitReader(r.Body, 4096))
			d.DisallowUnknownFields()
			if d.Decode(&req) != nil {
				reply(400, map[string]string{"error": "Invalid request"})
				return
			}
			if e := connect(req.Config, req.Kill); e != nil {
				reply(400, map[string]string{"error": e.Error()})
				return
			}
			reply(200, map[string]bool{"ok": true})
		default:
			reply(404, map[string]string{"error": "Unknown action"})
		}
	})
	mu.Lock()
	go resumeShield()
	go func() {
		for range time.NewTicker(5 * time.Second).C {
			mu.Lock()
			if active && time.Since(last) > 90*time.Second {
				_ = stop()
			}
			mu.Unlock()
		}
	}()
	s := &http.Server{Addr: "127.0.0.1:47683", Handler: mux, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 25 * time.Second, WriteTimeout: 40 * time.Second, IdleTimeout: 30 * time.Second, TLSConfig: &tls.Config{MinVersion: tls.VersionTLS13}}
	return s.ListenAndServeTLS(filepath.Join(root, "cert.pem"), filepath.Join(root, "key.pem"))
}
func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: veilnest-helper init|serve|recover ABSOLUTE_ROOT")
		os.Exit(2)
	}
	root = os.Args[2]
	if !filepath.IsAbs(root) {
		os.Exit(2)
	}
	var e error
	switch os.Args[1] {
	case "init":
		e = initCert()
	case "serve":
		e = run()
	case "recover":
		e = stop()
	case "shield-off":
		e = shieldOff()
    case "local-shield-on":
        _, e = setLocalShield(true)
    case "local-shield-off":
        _, e = setLocalShield(false)
	default:
		e = errors.New("unknown command")
	}
	if e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
