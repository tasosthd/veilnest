package main

import (
 "bytes"
 "errors"
 "strings"
)

const shieldStart = "# BEGIN VEILNEST LOCAL SHIELD V1"
const shieldEnd = "# END VEILNEST LOCAL SHIELD V1"

// Deliberately small, locally curated exact-host list; no downloads or telemetry.
var shieldDomains = []string{
 "ad.doubleclick.net", "googleads.g.doubleclick.net", "stats.g.doubleclick.net",
 "pagead2.googlesyndication.com", "tpc.googlesyndication.com",
 "www.googleadservices.com", "adservice.google.com",
 "adnxs.com", "ib.adnxs.com", "secure.adnxs.com",
 "ads.pubmatic.com", "pixel.rubiconproject.com", "securepubads.g.doubleclick.net",
 "ads.yahoo.com", "bat.bing.com", "analytics.twitter.com",
}

type localShieldState struct {
 Supported bool `json:"supported"`
 Enabled bool `json:"enabled"`
 Domains int `json:"domains"`
}

func shieldBlock() []byte {
 var b strings.Builder
 b.WriteString("\r\n" + shieldStart + "\r\n")
 for _, domain := range shieldDomains {
  b.WriteString("0.0.0.0 " + domain + "\r\n:: " + domain + "\r\n")
 }
 b.WriteString(shieldEnd + "\r\n")
 return []byte(b.String())
}

// Never remove foreign rules or guess at malformed/edited managed blocks.
func splitShield(data []byte) ([]byte, bool, error) {
 if len(data) > 4*1024*1024 || bytes.IndexByte(data, 0) >= 0 {
  return nil, false, errors.New("Hosts file format or size is unsupported")
 }
 starts := bytes.Count(data, []byte(shieldStart))
 ends := bytes.Count(data, []byte(shieldEnd))
 if starts == 0 && ends == 0 { return data, false, nil }
 block := shieldBlock()
 at := bytes.Index(data, block)
 if starts != 1 || ends != 1 || at < 0 {
  return nil, false, errors.New("Existing Veilnest hosts section was edited; no changes made")
 }
 clean := append(append([]byte(nil), data[:at]...), data[at+len(block):]...)
 return clean, true, nil
}

func transformShield(data []byte, enable bool) ([]byte, error) {
 clean, enabled, err := splitShield(data)
 if err != nil { return nil, err }
 if enable == enabled { return data, nil }
 if !enable { return clean, nil }
 domains := make(map[string]bool)
 for _, d := range shieldDomains { domains[d] = true }
 for _, line := range strings.Split(strings.TrimPrefix(string(clean), "\ufeff"), "\n") {
  fields := strings.Fields(strings.SplitN(line, "#", 2)[0])
  if len(fields) < 2 { continue }
  for _, name := range fields[1:] {
   if domains[strings.TrimSuffix(strings.ToLower(name), ".")] {
    return nil, errors.New("A pre-existing hosts mapping conflicts with Local Shield; no changes made")
   }
  }
 }
 return append(append([]byte(nil), clean...), shieldBlock()...), nil
}
