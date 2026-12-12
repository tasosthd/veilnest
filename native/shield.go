package main

import (
	"encoding/json"
	"errors"
	"net"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// A network connection (macOS service or Windows adapter) and its DNS settings.
type netIface struct {
	ID     string   `json:"id"`
	Static []string `json:"static"` // manually set servers; empty means automatic
	DHCP   []string `json:"dhcp"`
}

type shieldSaved struct {
	Level    int                 `json:"level"`
	Original map[string][]string `json:"original"`
	Fallback []string            `json:"fallback"`
}

type shieldState struct {
	Supported bool `json:"supported"`
	Level     int  `json:"level"`
	Domains   int  `json:"domains"`
	Running   bool `json:"running"`
}

var shieldListen = []string{"127.0.0.1:53", "[::1]:53"}
var shieldLoopback = []string{"127.0.0.1", "::1"}
var shield *shieldDNS // guarded by mu
var shieldConfig shieldSaved

func shieldPath() string { return filepath.Join(root, "shield-state.json") }

// validServers drops anything that is not an address. Windows can pad registry
// values with NUL characters.
func validServers(raw []string) []string {
	list := []string{}
	for _, s := range raw {
		s = strings.Trim(s, "\x00 \t\r\n,")
		if net.ParseIP(s) != nil {
			list = append(list, s)
		}
	}
	return list
}

func hasLoopback(servers []string) bool {
	for _, s := range servers {
		if ip := net.ParseIP(s); ip != nil && ip.IsLoopback() {
			return true
		}
	}
	return false
}

func readShield() shieldSaved {
	saved := shieldSaved{Original: map[string][]string{}}
	if data, err := os.ReadFile(shieldPath()); err == nil {
		_ = json.Unmarshal(data, &saved)
	}
	if saved.Original == nil {
		saved.Original = map[string][]string{}
	}
	return saved
}

func writeShield() error {
	data, err := json.Marshal(shieldConfig)
	if err == nil {
		err = os.WriteFile(shieldPath()+".tmp", data, 0600)
	}
	if err == nil {
		err = os.Rename(shieldPath()+".tmp", shieldPath())
	}
	if err != nil {
		return errors.New("Cannot save Shield settings")
	}
	return nil
}

// applyDNS points every connection at Veilnest, remembering what each one had.
func applyDNS() error {
	interfaces, err := systemInterfaces()
	if err != nil {
		return err
	}
	fallback := map[string]bool{}
	for _, f := range shieldConfig.Fallback {
		fallback[f] = true
	}
	var pending []string
	for _, i := range interfaces {
		for _, s := range append(append([]string{}, i.Static...), i.DHCP...) {
			if ip := net.ParseIP(s); ip != nil && !ip.IsLoopback() {
				fallback[s] = true
			}
		}
		if !hasLoopback(i.Static) {
			shieldConfig.Original[i.ID] = i.Static
			pending = append(pending, i.ID)
		}
	}
	shieldConfig.Fallback = shieldConfig.Fallback[:0]
	for f := range fallback {
		shieldConfig.Fallback = append(shieldConfig.Fallback, f)
	}
	sort.Strings(shieldConfig.Fallback)
	shield.fallback.Store(append([]string{}, shieldConfig.Fallback...))
	// Save before changing anything, so a crash can always be undone.
	if err = writeShield(); err != nil {
		return err
	}
	for _, id := range pending {
		if err = systemSetDNS(id, shieldLoopback); err != nil {
			return err
		}
	}
	if len(pending) > 0 {
		systemFlush()
	}
	return nil
}

// restoreDNS gives every connection back its previous settings.
func restoreDNS() error {
	saved := readShield()
	interfaces, err := systemInterfaces()
	if err != nil {
		return err
	}
	current := map[string][]string{}
	for _, i := range interfaces {
		current[i.ID] = i.Static
	}
	targets := map[string]bool{}
	for id := range saved.Original {
		targets[id] = true
	}
	for id, servers := range current {
		if hasLoopback(servers) && saved.Level > 0 {
			targets[id] = true
		}
	}
	var failed error
	for id := range targets {
		servers, listed := current[id]
		// Leave a connection alone if someone changed it after us.
		if listed && !hasLoopback(servers) {
			continue
		}
		if e := systemSetDNS(id, saved.Original[id]); e != nil {
			failed = e
		}
	}
	systemFlush()
	return failed
}

func shieldOff() error {
	if err := restoreDNS(); err != nil {
		return err
	}
	if shield != nil {
		shield.close()
		shield = nil
	}
	shieldConfig = shieldSaved{}
	if err := os.Remove(shieldPath()); err != nil && !os.IsNotExist(err) {
		return errors.New("Cannot remove Shield settings")
	}
	return nil
}

func startShield(level int) error {
	if shield == nil {
		list, err := loadBlocklist(filepath.Join(root, "shield.bin"))
		if err != nil {
			return err
		}
		server := newShieldDNS(list)
		// Listen before touching system DNS: never point the computer at nothing.
		if err = server.listen(shieldListen); err != nil {
			return err
		}
		shield = server
		shieldConfig = readShield()
	}
	shield.level.Store(int32(level))
	shieldConfig.Level = level
	if err := applyDNS(); err != nil {
		_ = shieldOff()
		return err
	}
	systemFlush()
	return nil
}

func getShield() shieldState {
	state := shieldState{Supported: shieldSupported}
	if shield != nil {
		state.Level = int(shield.level.Load())
		state.Domains = shield.list.count
		state.Running = true
	}
	return state
}

func setShield(level int) (shieldState, error) {
	if !shieldSupported {
		return shieldState{}, errors.New("Shield is supported on Windows and macOS only")
	}
	if level < 0 || level > 3 {
		return shieldState{}, errors.New("Invalid Shield level")
	}
	// The tunnel remembers the DNS it started with, so changes need a disconnect.
	if _, err := os.Stat(configPath()); err == nil {
		return shieldState{}, errors.New("Disconnect the VPN before changing the Shield level.")
	}
	// Retire the older hosts-file filter.
	if old, err := getLocalShield(); err == nil && old.Enabled {
		if _, err = setLocalShield(false); err != nil {
			return shieldState{}, err
		}
	}
	var err error
	if level == 0 {
		err = shieldOff()
	} else {
		err = startShield(level)
	}
	if err != nil {
		return shieldState{}, err
	}
	return getShield(), nil
}

// tunnelDNS keeps the Shield in the path while the VPN is connected.
func tunnelDNS(config string) string {
	if shield == nil {
		return config
	}
	lines := strings.Split(config, "\n")
	for i, line := range lines {
		if strings.HasPrefix(line, "DNS = ") {
			lines[i] = "DNS = " + strings.Join(shieldLoopback, ", ")
		}
	}
	return strings.Join(lines, "\n")
}

func networkSignature() string {
	addresses, err := net.InterfaceAddrs()
	if err != nil {
		return ""
	}
	parts := make([]string, len(addresses))
	for i, a := range addresses {
		parts[i] = a.String()
	}
	sort.Strings(parts)
	return strings.Join(parts, ",")
}

// resumeShield restores protection after a reboot and follows network changes.
// The caller holds mu, so no request can observe a half-restored state.
func resumeShield() {
	if level := readShield().Level; level >= 1 && level <= 3 && shieldSupported {
		if err := startShield(level); err != nil {
			_ = restoreDNS()
		}
	}
	mu.Unlock()
	go func() {
		last := networkSignature()
		for range time.NewTicker(5 * time.Second).C {
			now := networkSignature()
			if now == last {
				continue
			}
			mu.Lock()
			if shield == nil || active || applyDNS() == nil {
				last = now
			}
			mu.Unlock()
		}
	}()
}
