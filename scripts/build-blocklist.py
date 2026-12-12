"""Build the device Shield database from public-domain and MIT lists.

Format: b"VNSB", u32 count, count x u64 FNV-1a hashes (sorted), count x u8 category bits.
Categories: 1 ads/malware, 2 trackers, 4 adult.
Sources: The Block List Project (Unlicense), StevenBlack/hosts (MIT).
"""
import re, struct, subprocess, sys
from pathlib import Path

BLP = "https://raw.githubusercontent.com/blocklistproject/Lists/master/"
SB = "https://raw.githubusercontent.com/StevenBlack/hosts/master/"
SOURCES = [
    (BLP + "ads.txt", 1, 100_000), (BLP + "malware.txt", 1, 500_000), (SB + "hosts", 1, 30_000),
    (BLP + "tracking.txt", 2, 50_000),
    (BLP + "porn.txt", 4, 300_000), (SB + "alternates/porn-only/hosts", 4, 30_000),
]
# Never block these or their subdomains: a mistake here breaks phones.
ALLOW = """apple.com icloud.com apple-dns.net mzstatic.com cdn-apple.com aaplimg.com
google.com googleapis.com gstatic.com youtube.com googlevideo.com ytimg.com
microsoft.com live.com microsoftonline.com windows.com windowsupdate.com
github.com githubusercontent.com whatsapp.net whatsapp.com viber.com gov.gr
veilnest-backend-production.up.railway.app""".split()
NAME = re.compile(r"[a-z0-9_-]+(\.[a-z0-9_-]+)+")
# A broad allow entry must not re-enable these well-known ad and tracker hosts.
STILL_BLOCK = ("adservice.google.", "ads.", "analytics.", "adservices.", "iadsdk.", "metrics.")

def fnv(name):
    h = 0xcbf29ce484222325
    for b in name.encode():
        h = ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return h

def allowed(name):
    if name.startswith(STILL_BLOCK):
        return False
    return any(name == a or name.endswith("." + a) for a in ALLOW)

def main(target):
    entries = {}
    for url, bit, minimum in SOURCES:
        text = subprocess.run(["curl", "-fsSL", "--retry", "3", "--max-time", "600", url],
                              check=True, capture_output=True).stdout.decode("utf-8", "ignore")
        count = 0
        for line in text.splitlines():
            parts = line.split("#", 1)[0].split()
            if not parts:
                continue
            name = parts[-1].lower().strip(".")
            if not NAME.fullmatch(name) or not any(c.isalpha() for c in name) or allowed(name):
                continue
            h = fnv(name)
            entries[h] = entries.get(h, 0) | bit
            count += 1
        if count < minimum:
            sys.exit(f"Refusing a truncated list: {url} has {count} entries")
        print(f"{count:>9}  {url}")
    keys = sorted(entries)
    out = Path(target)
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("wb") as f:
        f.write(b"VNSB" + struct.pack("<I", len(keys)))
        f.write(struct.pack(f"<{len(keys)}Q", *keys))
        f.write(bytes(entries[k] for k in keys))
    print(f"{len(keys)} domains -> {out} ({out.stat().st_size / 1e6:.1f} MB)")

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "shield-dist/blocklist.bin")
