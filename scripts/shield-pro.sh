#!/usr/bin/env bash
# Upgrade only the existing opt-in Veilnest DNS resolver. No WireGuard or firewall changes.
set -Eeuo pipefail
umask 022
[[ $EUID == 0 ]] || { echo "Run as root"; exit 1; }
for cmd in curl awk sort dig unbound-checkconf systemctl flock; do command -v "$cmd" >/dev/null; done
dir=/etc/unbound/veilnest-shield
unit=veilnest-shield.service
source=https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/wildcard/pro-onlydomains.txt
[[ -f "$dir/zones.conf" && -f "$dir/unbound.conf" ]] || { echo "Install Shield first"; exit 1; }
systemctl is-active --quiet "$unit"
exec 9>/run/veilnest-shield-update.lock
flock -n 9 || { echo "Shield update already running"; exit 1; }
tmp=$(mktemp -d "$dir/.update.XXXXXX")
changed=0
success=0
cleanup() {
  rc=$?
  trap - EXIT
  if [[ $changed == 1 && $success != 1 ]]; then
    echo "Update failed; restoring previous DNS rules"
    if cp -p "$tmp/old-zones" "$dir/zones.conf.restore" && mv -f "$dir/zones.conf.restore" "$dir/zones.conf"; then
      systemctl restart "$unit" || echo "ERROR: restart Shield manually"
    else
      echo "ERROR: restore $tmp/old-zones manually"; exit 1
    fi
  fi
  rm -rf "$tmp"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
echo "Downloading HaGeZi Pro..."
curl --fail --silent --show-error --location --retry 2 --proto '=https' --proto-redir '=https' --max-time 120 --max-filesize 30000000 "$source" -o "$tmp/list"
[[ -f "$dir/allowlist.txt" ]] || install -m 644 /dev/null "$dir/allowlist.txt"
LC_ALL=C awk '
function domain(d, n,a,i) {
  sub(/\r$/,"",d); sub(/^[ \t]+/,"",d); sub(/[ \t]+$/,"",d)
  d=tolower(d); sub(/\.$/,"",d)
  if(length(d)>253 || d !~ /^[a-z0-9][a-z0-9.-]*\.[a-z][a-z0-9-]*$/) return ""
  n=split(d,a,".")
  for(i=1;i<=n;i++) if(length(a[i])>63 || a[i] !~ /^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/) return ""
  return d
}
FILENAME==ARGV[1] {
  if($0~/^[ \t]*(#|$)/) next
  d=domain($0); if(d=="") {bad=1; next}; allow[d]=1; next
}
{
  d=domain($0); if(d=="") next
  p=d
  while(1) {if(p in allow) next; if(!sub(/^[^.]+\./,"",p)) break}
  print d
}
END {if(bad) exit 2}
' "$dir/allowlist.txt" "$tmp/list" | sort -u > "$tmp/domains"
count=$(wc -l < "$tmp/domains")
[[ $count -ge 100000 && $count -le 500000 ]] || { echo "Unexpected Pro list size: $count"; exit 1; }
awk '{printf "local-zone: \"%s.\" always_nxdomain\n",$0}' "$tmp/domains" > "$tmp/zones.conf"
# More-specific transparent zones override a blocked ancestor.
LC_ALL=C awk '
/^[ \t]*(#|$)/ {next}
{sub(/\r$/,""); sub(/^[ \t]+/,""); sub(/[ \t]+$/,""); d=tolower($0); sub(/\.$/,"",d); if(!seen[d]++) printf "local-zone: \"%s.\" transparent\n",d}
' "$dir/allowlist.txt" >> "$tmp/zones.conf"
grep -F 'include: "/etc/unbound/veilnest-shield/zones.conf"' "$dir/unbound.conf" >/dev/null
sed "s|/etc/unbound/veilnest-shield/zones.conf|$tmp/zones.conf|" "$dir/unbound.conf" > "$tmp/unbound.conf"
unbound-checkconf "$tmp/unbound.conf"
cp -p "$dir/zones.conf" "$tmp/old-zones"
install -m 644 "$tmp/zones.conf" "$dir/zones.conf.new"
changed=1
mv -f "$dir/zones.conf.new" "$dir/zones.conf"
systemctl restart "$unit"
blocked=$(head -n 1 "$tmp/domains")
for attempt in 1 2 3 4 5; do
  if dig @10.78.1.1 "$blocked" A +time=2 +tries=1 | grep -F 'status: NXDOMAIN' >/dev/null &&
     dig @10.78.1.1 example.org A +short +time=3 +tries=1 | grep -E '^[0-9]+(\.[0-9]+){3}$' >/dev/null &&
     dig @10.77.1.1 example.org A +short +time=3 +tries=1 | grep -E '^[0-9]+(\.[0-9]+){3}$' >/dev/null; then
    success=1; break
  fi
  sleep 2
done
[[ $success == 1 ]] || { echo "DNS health checks failed"; exit 1; }
cp -p "$tmp/old-zones" "$dir/zones.conf.previous"
install -m 644 "$tmp/list" "$dir/domains-source.txt"
printf '%s\n' "$source" > "$dir/source.txt"
echo "SHIELD PRO ACTIVE: $count blocked domains; both resolvers passed."
if [[ "${1:-}" == --install ]]; then
  install -m 755 "$0" /usr/local/sbin/veilnest-shield-update
  cat > /etc/systemd/system/veilnest-shield-update.service <<'UNIT'
[Unit]
Description=Refresh Veilnest Shield Pro blocklist
After=network-online.target veilnest-shield.service
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/sbin/veilnest-shield-update
UNIT
  cat > /etc/systemd/system/veilnest-shield-update.timer <<'UNIT'
[Unit]
Description=Daily Veilnest Shield Pro refresh
[Timer]
OnCalendar=*-*-* 04:00:00
RandomizedDelaySec=30m
Persistent=true
[Install]
WantedBy=timers.target
UNIT
  systemctl daemon-reload
  systemctl enable --now veilnest-shield-update.timer
  echo "Daily refresh enabled."
fi
