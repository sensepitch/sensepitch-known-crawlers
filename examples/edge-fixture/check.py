#!/usr/bin/env python3
"""Check that expectations.json matches the prefixes in the fixture ZIPs.

The tier ZIPs and the complete ZIP are checked separately and must both match."""
import ipaddress
import json
import sys
from pathlib import Path
from zipfile import ZipFile

FIXTURE = Path(__file__).resolve().parent


def read_feeds(path):
    feeds = []
    with ZipFile(path) as archive:
        for name in archive.namelist():
            if not name.startswith("lists/"):
                continue
            info = json.loads(archive.read("info/" + name[len("lists/"):]))
            prefixes = json.loads(archive.read(name))["prefixes"]
            networks = [ipaddress.ip_network(next(iter(p.values()))) for p in prefixes]
            feed = {"vendor": info["vendor"], "listname": info["listname"], "tier": info["tier"]}
            feeds.append((feed, networks))
    return feeds


def load_feeds(directory):
    tiers = [feed for tier in (1, 2, 3)
             for feed in read_feeds(directory / f"sensepitch-known-crawlers-tier{tier}.zip")]
    complete = read_feeds(directory / "sensepitch-known-crawlers-complete.zip")
    return {"tier ZIPs": tiers, "complete ZIP": complete}


def matches(feeds, ip):
    address = ipaddress.ip_address(ip)
    found = [feed for feed, networks in feeds
             if any(address.version == n.version and address in n for n in networks)]
    return sorted(found, key=lambda f: (f["tier"], f["vendor"], f["listname"]))


def main(directory):
    sets = load_feeds(directory)
    expected = json.loads((FIXTURE / "expectations.json").read_text())
    failed = False
    for label, feeds in sets.items():
        for case in expected:
            actual = matches(feeds, case["ip"])
            if actual != case["matches"]:
                print(f"{label}: {case['ip']}: expected {case['matches']}, got {actual}", file=sys.stderr)
                failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]) if len(sys.argv) > 1 else FIXTURE))
