#!/usr/bin/env bash
# Veilnest DE node 1: install opt-in filtered DNS without restarting WireGuard.
set -Eeuo pipefail
umask 022
[[ $EUID == 0 ]] || { echo "Run as root"; exit 1; }
for cmd in curl nft unbound unbound-checkconf dig ip systemctl awk sort; do command -v "$cmd" >/dev/null; done
fw=/etc/veilnest/firewall.nft
dir=/etc/unbound/veilnest-shield
unit=/etc/systemd/system/veilnest-shield.service
[[ -f "$fw" && ! -e "$dir" && ! -e "$unit" ]] || { echo "Unexpected configuration or Shield already installed; stopping."; exit 1; }
ip -4 addr show dev wg0 | grep -F '10.77.1.1/24' >/dev/null
systemctl is-active --quiet unbound
systemctl is-active --quiet wg-quick@wg0
if ip -4 addr show | grep -F '10.78.1.1/' >/dev/null; then echo "Shield address already exists"; exit 1; fi
nft -c -f "$fw"
tmp=$(mktemp -d)
backup=$(mktemp /etc/veilnest/firewall.nft.pre-shield.XXXXXX)
cp -p "$fw" "$backup"
success=0
changed=0
created=0
cleanup() {
  rc=$?
  trap - EXIT
  if [[ $success != 1 ]]; then
    echo "Installation did not complete; restoring previous configuration."
    if [[ $created == 1 ]]; then
      systemctl disable --now veilnest-shield.service >/dev/null 2>&1 || true
      rm -f "$unit"
      rm -rf "$dir"
      systemctl daemon-reload || true
    fi
    if [[ $changed == 1 ]]; then
      cp -p "$backup" "$fw" || echo "ERROR: restore $backup manually"
      nft -f "$backup" || echo "ERROR: restore active firewall manually"
    fi
  fi
  rm -rf "$tmp"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
echo "Downloading HaGeZi Light domain list from its documented CDN..."
source=https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/wildcard/light-onlydomains.txt
curl --fail --silent --show-error --location --retry 2 --proto '=https' --max-time 120 --max-filesize 30000000 "$source" -o "$tmp/list"
LC_ALL=C awk '
{
  sub(/\r$/,""); sub(/^[ \t]+/,""); sub(/[ \t]+$/,"");
  if ($0=="" || $0~/^#/) next;
  d=tolower($0); sub(/\.$/,"",d);
  if(length(d)>253 || d !~ /^[a-z0-9][a-z0-9.-]*\.[a-z][a-z0-9-]*$/) next;
  n=split(d,a,"."); valid=1;
  for(i=1;i<=n;i++) if(length(a[i])>63 || a[i] !~ /^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/) valid=0;
  if(valid) print d
}' "$tmp/list" | sort -u > "$tmp/domains"
count=$(wc -l < "$tmp/domains")
[[ $count -ge 1000 && $count -le 500000 ]] || { echo "Unexpected blocklist size: $count"; exit 1; }
awk '{printf "local-zone: \"%s.\" always_nxdomain\n",$0}' "$tmp/domains" > "$tmp/zones.conf"
# Insert narrowly scoped rules before the existing WireGuard input drop.
awk '
/^[[:space:]]*iifname "wg0" drop[[:space:]]*$/ && !done {
  print "        iifname \"wg0\" ip saddr 10.77.1.0/24 ip daddr 10.78.1.1 udp dport 53 accept";
  print "        iifname \"wg0\" ip saddr 10.77.1.0/24 ip daddr 10.78.1.1 tcp dport 53 accept";
  print "        iifname != \"lo\" ip daddr 10.78.1.1 drop";
  done=1
}
{print}
END {if(!done) exit 1}
' "$fw" > "$tmp/firewall.nft"
nft -c -f "$tmp/firewall.nft"
# Check normal DNS before touching anything.
dig @10.77.1.1 example.org A +short +time=5 +tries=2 | grep -E '^[0-9]+(\.[0-9]+){3}$' >/dev/null
created=1
install -d -m 755 "$dir"
install -m 644 "$tmp/zones.conf" "$dir/zones.conf"
install -m 644 "$tmp/list" "$dir/domains-source.txt"
printf '%s\n' "$source" > "$dir/source.txt"
cat > "$dir/unbound.conf" <<'CONF'
server:
 interface: 10.78.1.1
 access-control: 0.0.0.0/0 refuse
 access-control: 10.77.1.0/24 allow
 access-control: 127.0.0.0/8 allow
 access-control: 10.78.1.1/32 allow
 do-ip6: no
 chroot: ""
 username: "unbound"
 directory: "/etc/unbound"
 pidfile: ""
 verbosity: 0
 log-queries: no
 log-replies: no
 hide-identity: yes
 hide-version: yes
 include: "/etc/unbound/veilnest-shield/zones.conf"
CONF
unbound-checkconf "$dir/unbound.conf"
cat > "$unit" <<'CONF'
[Unit]
Description=Veilnest opt-in filtered DNS
After=network.target wg-quick@wg0.service
[Service]
Type=simple
ExecStartPre=/usr/sbin/ip address add 10.78.1.1/32 dev lo
ExecStart=/usr/sbin/unbound -d -c /etc/unbound/veilnest-shield/unbound.conf
ExecStopPost=-/usr/sbin/ip address del 10.78.1.1/32 dev lo
Restart=on-failure
RestartSec=3
[Install]
WantedBy=multi-user.target
CONF
# nft applies the candidate atomically; preserve all other tables.
changed=1
nft -f "$tmp/firewall.nft"
install -m 600 "$tmp/firewall.nft" "$fw.new"
mv -f "$fw.new" "$fw"
systemctl daemon-reload
systemctl enable --now veilnest-shield.service
sleep 3
systemctl is-active --quiet veilnest-shield.service
blocked=$(head -n 1 "$tmp/domains")
dig @10.78.1.1 "$blocked" A +time=5 +tries=2 | grep -F 'status: NXDOMAIN' >/dev/null
dig @10.78.1.1 example.org A +short +time=5 +tries=2 | grep -E '^[0-9]+(\.[0-9]+){3}$' >/dev/null
dig @10.77.1.1 example.org A +short +time=5 +tries=2 | grep -E '^[0-9]+(\.[0-9]+){3}$' >/dev/null
success=1
echo "SHIELD INSTALLED: $count blocked domains; both DNS resolvers passed local tests."
echo "Firewall backup: $backup"
echo "Next: test from a connected VPN client before enabling SHIELD_NODES in Railway."
