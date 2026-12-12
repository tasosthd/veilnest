# Local Shield Windows preview

This experimental feature does not require an account, VPN tunnel, or Veilnest node. It uses a small embedded list of 16 exact hostnames through the Windows hosts file. It does not filter URLs, hide IPs, encrypt traffic, detect all malware, or count ads. Browser-controlled DNS and first-party ad delivery may bypass domain filtering. The OS may cache previous DNS responses.

The privileged helper accepts only a boolean toggle via the existing authenticated loopback TLS API. The managed section is reversible, rejects conflicting pre-existing host entries and refuses to guess at malformed managed rules. Windows file replacement and cache flushing need real-device testing. Rules persist across app exit, VPN disconnect, and reboot; uninstall includes explicit cleanup. Existing VPN Shield remains separate.

Release gates: test on a disposable Windows VM with real installer and helper; verify DNS lookup and allowed domains; test disable, preexisting hosts mappings, concurrent file edits, upgrade, uninstall, cache behavior, coexistence with VPN and other VPN software, and administrative permissions. Do not merge until these are verified. No system hosts writes are made by unit tests. Future versions should replace this small exact-host list with a carefully reviewed licensed list and robust local resolver if needed.
