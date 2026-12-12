//go:build darwin

package main

import (
	"errors"
	"net"
	"strconv"
	"strings"
)

const shieldSupported = true
const networksetup = "/usr/sbin/networksetup"

func addresses(out string) []string {
	list := []string{}
	for _, line := range strings.Fields(out) {
		if net.ParseIP(line) != nil {
			list = append(list, line)
		}
	}
	return list
}

func systemInterfaces() ([]netIface, error) {
	out, err := command(networksetup, "-listallnetworkservices")
	if err != nil {
		return nil, errors.New("Cannot read macOS network services")
	}
	// Addresses the current networks handed out, used if encrypted DNS is blocked.
	var dhcp []string
	for i := 0; i < 8; i++ {
		if reply, e := command("/usr/sbin/ipconfig", "getoption", "en"+strconv.Itoa(i), "domain_name_server"); e == nil {
			dhcp = append(dhcp, addresses(reply)...)
		}
	}
	var list []netIface
	for _, name := range strings.Split(out, "\n") {
		// The first line is a note; an asterisk marks a disabled service.
		if name == "" || strings.HasPrefix(name, "*") || strings.HasPrefix(name, "An asterisk") {
			continue
		}
		reply, e := command(networksetup, "-getdnsservers", name)
		if e != nil {
			continue
		}
		list = append(list, netIface{ID: name, Static: addresses(reply), DHCP: dhcp})
	}
	return list, nil
}

func systemSetDNS(id string, servers []string) error {
	args := []string{"-setdnsservers", id}
	if len(servers) == 0 {
		args = append(args, "Empty")
	} else {
		args = append(args, servers...)
	}
	if _, err := command(networksetup, args...); err != nil {
		return errors.New("Could not change DNS for " + id)
	}
	return nil
}

func systemFlush() {
	_, _ = command("/usr/bin/dscacheutil", "-flushcache")
	_, _ = command("/usr/bin/killall", "-HUP", "mDNSResponder")
}
