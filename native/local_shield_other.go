//go:build !windows && !darwin

package main

import "errors"

func getLocalShield() (localShieldState, error) { return localShieldState{}, nil }
func setLocalShield(enable bool) (localShieldState, error) {
 return localShieldState{}, errors.New("Local Shield is currently supported on Windows and macOS only")
}
