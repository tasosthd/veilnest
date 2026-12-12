//go:build windows

package main

import (
 "bytes"
 "errors"
 "os"
 "path/filepath"
 "syscall"
 "unsafe"
)

func shieldHostsPath() (string, error) {
 var buf [32768]uint16
 proc := syscall.NewLazyDLL("kernel32.dll").NewProc("GetSystemWindowsDirectoryW")
 n, _, _ := proc.Call(uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)))
 if n == 0 || n >= uintptr(len(buf)) { return "", errors.New("Windows directory is unavailable") }
 systemRoot := syscall.UTF16ToString(buf[:n])
 if !filepath.IsAbs(systemRoot) { return "", errors.New("Windows directory is invalid") }
 path := filepath.Join(systemRoot, "System32", "drivers", "etc", "hosts")
 for _, p := range []string{filepath.Dir(path), path} {
  info, err := os.Lstat(p)
  if err != nil { return "", errors.New("Cannot inspect Windows hosts path: " + err.Error()) }
  if info.Mode()&os.ModeSymlink != 0 { return "", errors.New("Unexpected hosts path") }
  // Lstat rejects symbolic links; refuse other reparse points as well.
  attrs, err := syscall.GetFileAttributes(syscall.StringToUTF16Ptr(p))
  if err != nil || attrs & 0x400 != 0 { return "", errors.New("Unsafe hosts file or directory") }
 }
 info, err := os.Stat(path)
 if err != nil || !info.Mode().IsRegular() || info.Size() > 4*1024*1024 {
  return "", errors.New("Hosts file is missing, invalid or too large")
 }
 return path, nil
}

func getLocalShield() (localShieldState, error) {
 path, err := shieldHostsPath()
 if err != nil { return localShieldState{}, err }
 data, err := os.ReadFile(path)
 if err != nil { return localShieldState{}, err }
 _, enabled, err := splitShield(data)
 if err != nil { return localShieldState{}, err }
 count := 0
 if enabled { count = len(shieldDomains) }
 return localShieldState{true, enabled, count}, nil
}

// ReplaceFileW preserves destination security attributes; never truncate in place.
func replaceShieldHosts(path string, before, after []byte) error {
 if bytes.Equal(before, after) { return nil }
 f, err := os.CreateTemp(filepath.Dir(path), ".veilnest-shield-*")
 if err != nil { return err }
 tmp := f.Name()
 defer os.Remove(tmp)
 if _, err = f.Write(after); err != nil { f.Close(); return err }
 if err = f.Sync(); err != nil { f.Close(); return err }
 if err = f.Close(); err != nil { return err }
 current, err := os.ReadFile(path)
 if err != nil || !bytes.Equal(current, before) {
  return errors.New("Hosts file changed while preparing update; retry")
 }
 dest, err := syscall.UTF16PtrFromString(path)
 if err != nil { return err }
 src, err := syscall.UTF16PtrFromString(tmp)
 if err != nil { return err }
 proc := syscall.NewLazyDLL("kernel32.dll").NewProc("ReplaceFileW")
 result, _, _ := proc.Call(uintptr(unsafe.Pointer(dest)), uintptr(unsafe.Pointer(src)), 0, 0, 0, 0)
 if result == 0 { return errors.New("Windows could not safely replace the hosts file") }
 return nil
}

func setLocalShield(enable bool) (localShieldState, error) {
 path, err := shieldHostsPath()
 if err != nil { return localShieldState{}, err }
 before, err := os.ReadFile(path)
 if err != nil { return localShieldState{}, err }
 after, err := transformShield(before, enable)
 if err != nil { return localShieldState{}, err }
 if err = replaceShieldHosts(path, before, after); err != nil { return localShieldState{}, err }
 if !bytes.Equal(before, after) {
  if _, err = command(filepath.Join(filepath.Dir(filepath.Dir(filepath.Dir(path))), "ipconfig.exe"), "/flushdns"); err != nil {
   return localShieldState{}, errors.New("Hosts file updated but DNS cache flush failed; restart affected applications")
  }
 }
 return getLocalShield()
}
