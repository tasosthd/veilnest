package main

import (
 "bytes"
 "testing"
)

func TestLocalShieldRoundTrip(t *testing.T) {
 for _, original := range [][]byte{nil, []byte("# custom\r\n127.0.0.1 localhost\r\n"), []byte("192.0.2.1 custom.example"), []byte("\ufeff# custom\n")} {
  enabled, err := transformShield(original, true)
  if err != nil { t.Fatal(err) }
  clean, active, err := splitShield(enabled)
  if err != nil || !active || !bytes.Equal(clean, original) { t.Fatal("original not preserved", err) }
  again, err := transformShield(enabled, true)
  if err != nil || !bytes.Equal(again, enabled) { t.Fatal("enable not idempotent") }
  off, err := transformShield(enabled, false)
  if err != nil || !bytes.Equal(off, original) { t.Fatal("disable not reversible", err) }
 }
}

func TestLocalShieldRejectsConflictingAndEditedRules(t *testing.T) {
 for _, original := range [][]byte{[]byte("192.0.2.1 AD.DOUBLECLICK.NET\n"), []byte(shieldStart), []byte(shieldEnd), []byte{0}} {
  if _, err := transformShield(original, true); err == nil { t.Fatal("unsafe update accepted") }
 }
 data, err := transformShield([]byte("# safe"), true)
 if err != nil { t.Fatal(err) }
 data = bytes.Replace(data, []byte("0.0.0.0 "), []byte("127.0.0.1 "), 1)
 if _, err := transformShield(data, false); err == nil { t.Fatal("edited block removed") }
}

func TestLocalShieldPreservesTrailingForeignRules(t *testing.T) {
 data, err := transformShield([]byte("# original\n"), true)
 if err != nil { t.Fatal(err) }
 data = append(data, []byte("192.0.2.2 another.example\n")...)
 off, err := transformShield(data, false)
 if err != nil || string(off) != "# original\n192.0.2.2 another.example\n" { t.Fatal("foreign rule lost", err) }
}
