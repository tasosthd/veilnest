package main

import (
	"encoding/binary"
	"errors"
	"os"
	"sort"
	"strings"
)

// Shield levels: 0 off, 1 ads/malware, 2 plus trackers, 3 plus adult content.
var shieldMasks = [4]byte{0, 1, 3, 7}

// blocklist is the database written by scripts/build-blocklist.py:
// "VNSB", u32 count, sorted u64 FNV-1a hashes, one category byte per hash.
type blocklist struct {
	data  []byte
	count int
}

func parseBlocklist(data []byte) (*blocklist, error) {
	if len(data) < 8 || string(data[:4]) != "VNSB" {
		return nil, errors.New("Shield blocklist is invalid")
	}
	n := int(binary.LittleEndian.Uint32(data[4:8]))
	if n < 1 || n > 20_000_000 || len(data) != 8+n*9 {
		return nil, errors.New("Shield blocklist is truncated")
	}
	return &blocklist{data, n}, nil
}

func loadBlocklist(path string) (*blocklist, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, errors.New("Shield blocklist is missing. Repair or update Veilnest.")
	}
	return parseBlocklist(data)
}

func fnv1a(name string) uint64 {
	h := uint64(0xcbf29ce484222325)
	for i := 0; i < len(name); i++ {
		h = (h ^ uint64(name[i])) * 0x100000001b3
	}
	return h
}

func (b *blocklist) bits(key uint64) byte {
	at := func(i int) uint64 { return binary.LittleEndian.Uint64(b.data[8+i*8:]) }
	i := sort.Search(b.count, func(i int) bool { return at(i) >= key })
	if i == b.count || at(i) != key {
		return 0
	}
	return b.data[8+b.count*8+i]
}

// blocks checks the name and every parent domain.
func (b *blocklist) blocks(domain string, level int) bool {
	if level < 1 || level > 3 {
		return false
	}
	name := strings.TrimRight(strings.ToLower(domain), ".")
	// Stops browsers and Private Relay from silently resolving around the filter.
	switch name {
	case "use-application-dns.net", "mask.icloud.com", "mask-h2.icloud.com":
		return true
	}
	if level == 3 {
		switch name[strings.LastIndexByte(name, '.')+1:] {
		case "xxx", "porn", "adult", "sex":
			return true
		}
	}
	for strings.Contains(name, ".") {
		if b.bits(fnv1a(name))&shieldMasks[level] != 0 {
			return true
		}
		name = name[strings.IndexByte(name, '.')+1:]
	}
	return false
}
