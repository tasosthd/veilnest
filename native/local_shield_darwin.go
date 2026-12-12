//go:build darwin

package main

import (
 "bytes"
 "errors"
 "os"
 "path/filepath"
 "syscall"
)

const macHosts = "/private/etc/hosts"

func checkMacHosts(path string) (os.FileInfo, error) {
 info, err := os.Lstat(path)
 if err != nil { return nil, err }
 st, ok := info.Sys().(*syscall.Stat_t)
 if !ok || !info.Mode().IsRegular() || st.Uid != 0 || st.Nlink != 1 || info.Mode().Perm()&0022 != 0 || info.Size() > 4*1024*1024 {
  return nil, errors.New("Hosts file must be a regular, root-owned file with no writable group or other permissions")
 }
 return info, nil
}

func getLocalShield() (localShieldState, error) {
 if _, err := checkMacHosts(macHosts); err != nil { return localShieldState{}, err }
 data, err := os.ReadFile(macHosts)
 if err != nil { return localShieldState{}, err }
 _, enabled, err := splitShield(data)
 if err != nil { return localShieldState{}, err }
 count := 0
 if enabled { count = len(shieldDomains) }
 return localShieldState{true, enabled, count}, nil
}

// Copy metadata first, then replace via rename in the same root-controlled
// directory. Never truncate the active hosts file or touch foreign entries.
func replaceMacHosts(path string, original os.FileInfo, before, after []byte) error {
 if bytes.Equal(before, after) { return nil }
 f, err := os.CreateTemp(filepath.Dir(path), ".veilnest-shield-*")
 if err != nil { return err }
 tmp := f.Name()
 defer os.Remove(tmp)
 if err = f.Close(); err != nil { return err }
 if _, err = command("/bin/cp", "-p", path, tmp); err != nil { return err }
 f, err = os.OpenFile(tmp, os.O_WRONLY|os.O_TRUNC, 0)
 if err != nil { return err }
 if _, err = f.Write(after); err != nil { f.Close(); return err }
 if err = f.Sync(); err != nil { f.Close(); return err }
 if err = f.Close(); err != nil { return err }
 fresh, err := checkMacHosts(path)
 if err != nil || !os.SameFile(original, fresh) || original.Mode() != fresh.Mode() || !original.ModTime().Equal(fresh.ModTime()) {
  return errors.New("Hosts file changed while preparing update; retry")
 }
 current, err := os.ReadFile(path)
 if err != nil || !bytes.Equal(current, before) { return errors.New("Hosts file changed while preparing update; retry") }
 if err = os.Rename(tmp, path); err != nil { return errors.New("macOS could not safely replace the hosts file") }
 return nil
}

func setLocalShield(enable bool) (localShieldState, error) {
 original, err := checkMacHosts(macHosts)
 if err != nil { return localShieldState{}, err }
 before, err := os.ReadFile(macHosts)
 if err != nil { return localShieldState{}, err }
 after, err := transformShield(before, enable)
 if err != nil { return localShieldState{}, err }
 if err = replaceMacHosts(macHosts, original, before, after); err != nil { return localShieldState{}, err }
 if !bytes.Equal(before, after) {
  _, e1 := command("/usr/bin/dscacheutil", "-flushcache")
  _, e2 := command("/usr/bin/killall", "-HUP", "mDNSResponder")
  if e1 != nil || e2 != nil { return localShieldState{}, errors.New("Hosts file updated but DNS cache flush failed; restart affected applications") }
 }
 return getLocalShield()
}
