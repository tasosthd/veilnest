//go:build windows

package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"
	"unicode/utf16"
)

const shieldSupported = true

var adapterID = regexp.MustCompile(`^\{[0-9A-Fa-f-]{36}\}$`)

func powershell(script string) (string, error) {
	exe := filepath.Join(os.Getenv("SystemRoot"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
	// An encoded command keeps quotes intact through Windows argument parsing.
	var encoded []byte
	for _, unit := range utf16.Encode([]rune("$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue';" + script)) {
		encoded = binary.LittleEndian.AppendUint16(encoded, unit)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 18*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, exe, "-NoProfile", "-NonInteractive", "-OutputFormat", "Text", "-EncodedCommand", base64.StdEncoding.EncodeToString(encoded))
	var problem bytes.Buffer
	cmd.Stderr = &problem
	out, err := cmd.Output()
	if err != nil {
		detail := strings.Join(strings.Fields(problem.String()), " ")
		if len(detail) > 600 {
			detail = detail[:600]
		}
		return "", errors.New("PowerShell failed: " + detail)
	}
	return strings.TrimSpace(string(out)), nil
}

func systemInterfaces() ([]netIface, error) {
	out, err := powershell(`$base='HKLM:\SYSTEM\CurrentControlSet\Services'
function words($s){@("$s" -split '[^0-9A-Fa-f.:]+' | Where-Object {$_})}
# Bridged and teamed adapters have no DNS settings of their own.
$bound=@(Get-DnsClientServerAddress | ForEach-Object {$_.InterfaceIndex})
$list=@(Get-NetAdapter | Where-Object {$_.Status -eq 'Up' -and $_.Name -ne 'veilnest' -and $bound -contains $_.ifIndex} | ForEach-Object {
 $g=$_.InterfaceGuid
 $a=Get-ItemProperty "$base\Tcpip\Parameters\Interfaces\$g" -ErrorAction SilentlyContinue
 $b=Get-ItemProperty "$base\Tcpip6\Parameters\Interfaces\$g" -ErrorAction SilentlyContinue
 [pscustomobject]@{id=$g;static=@(words "$($a.NameServer),$($b.NameServer)");dhcp=@(words $a.DhcpNameServer)}
})
ConvertTo-Json -InputObject $list -Depth 3 -Compress`)
	var list []netIface
	if err != nil || json.Unmarshal([]byte(out), &list) != nil {
		return nil, errors.New("Cannot read Windows network adapters")
	}
	for i := range list {
		list[i].Static, list[i].DHCP = validServers(list[i].Static), validServers(list[i].DHCP)
	}
	return list, nil
}

func systemSetDNS(id string, servers []string) error {
	if !adapterID.MatchString(id) {
		return errors.New("Invalid network adapter")
	}
	var quoted []string
	for _, s := range servers {
		if net.ParseIP(s) == nil {
			return errors.New("Invalid DNS server")
		}
		quoted = append(quoted, "'"+s+"'")
	}
	// Reset first: setting only IPv4 servers would leave ::1 behind on IPv6.
	change := "Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses"
	if len(quoted) > 0 {
		change += "\nSet-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses @(" + strings.Join(quoted, ",") + ")"
	}
	// An adapter that no longer exists has nothing to change.
	_, err := powershell(`$a=Get-NetAdapter -IncludeHidden | Where-Object {$_.InterfaceGuid -eq '` + id + `'} | Select-Object -First 1
if($a -and (Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ErrorAction SilentlyContinue)){
` + change + `
}`)
	if err != nil {
		return errors.New("Windows could not change DNS settings. " + err.Error())
	}
	return nil
}

// ipconfig starts far faster than PowerShell.
func systemFlush() {
	_, _ = command(filepath.Join(os.Getenv("SystemRoot"), "System32", "ipconfig.exe"), "/flushdns")
}
