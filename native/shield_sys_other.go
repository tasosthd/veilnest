//go:build !windows && !darwin

package main

import "errors"

const shieldSupported = false

func systemInterfaces() ([]netIface, error) { return nil, errors.New("Unsupported operating system") }
func systemSetDNS(id string, servers []string) error {
	return errors.New("Unsupported operating system")
}
func systemFlush() {}
