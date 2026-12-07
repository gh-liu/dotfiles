#!/usr/bin/env python3
"""Keep subscription nodes whose observed egress country matches their label."""

import ipaddress
import json
import os
import re
import subprocess
import sys
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

TRACE_URL = "https://www.cloudflare.com/cdn-cgi/trace"
FLAGS = re.compile(r"[\U0001F1E6-\U0001F1FF]{2}")
STATUS = re.compile(r"剩余|流量|重置|到期|官网|expire|traffic|subscription|website|url", re.I)
ALIASES = {
    "US": r"United States|America|美国|美國|圣何塞|洛杉矶|西雅图|纽约|芝加哥|波特兰|达拉斯|\bUSA\b",
    "HK": r"Hong Kong|香港|港",
    "MO": r"Macau|Macao|澳门|澳門",
    "TW": r"Taiwan|Taipei|台湾|台灣|台北|台中",
    "JP": r"Japan|日本|东京|東京|大阪|埼玉",
    "KR": r"Korea|首尔|首爾|韩国|韓國",
    "SG": r"Singapore|新加坡|狮城|獅城",
    "PH": r"Philippines|菲律宾|菲律賓",
    "DE": r"Germany|Deutschland|德国|德國",
    "GB": r"United Kingdom|Britain|英国|英國|伦敦|倫敦|\bUK\b",
    "MY": r"Malaysia|马来西亚|馬來西亞|马国|馬國",
    "NL": r"Netherlands|荷兰|荷蘭|阿姆斯特丹",
}


def expected_country(tag):
    flags = {"".join(chr(ord(c) - 0x1F1E6 + ord("A")) for c in flag) for flag in FLAGS.findall(tag)}
    if flags:
        return next(iter(flags)) if len(flags) == 1 else None
    matches = [code for code, alias in ALIASES.items() if re.search(rf"(?<![a-z]){code}(?![a-z])|{alias}", tag, re.I)]
    return matches[0] if len(matches) == 1 else None


def normalized_tag(tag, country):
    tag = FLAGS.sub(lambda _: country + "-", tag).strip()
    tag = re.sub(r"[-\s]+", "-", tag)
    if country == "US" and tag.lower().startswith("united-states-"):
        tag = f"US-{tag}"
    return tag


def probe(binary, folder, index, node):
    config = {
        "log": {"disabled": True},
        "dns": {"servers": [{"type": "local", "tag": "system"}]},
        "route": {"default_domain_resolver": "system"},
        "outbounds": [node],
    }
    payload = json.dumps(config)
    path = folder / f"probe-{index}.json"
    path.write_text(payload)
    try:
        result = subprocess.run(
            [binary, "tools", "fetch", "-c", str(path), "-o", node["tag"], TRACE_URL],
            capture_output=True, text=True, timeout=12, check=True,
        )
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
        return None
    finally:
        path.unlink(missing_ok=True)
    fields = dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)
    try:
        ipaddress.ip_address(fields["ip"])
        country = fields["loc"]
    except (KeyError, ValueError):
        return None
    return country if re.fullmatch(r"[A-Z]{2}", country) else None


def main(binary, source):
    with source.open() as file:
        config = json.load(file)
    if not isinstance(config, dict) or not isinstance(config.get("outbounds"), list):
        raise ValueError("subscription must contain an outbounds array")
    candidates = []
    tags = {"direct", "block"}
    for node in config["outbounds"]:
        if not isinstance(node, dict):
            raise ValueError("each outbound entry must be a JSON object")
        tag = node.get("tag")
        if not isinstance(tag, str):
            raise ValueError("each outbound entry must include a string tag")
        if not node.get("server") or not node.get("server_port") or node.get("type") in {"hysteria2", "tuic"} or STATUS.search(tag):
            continue
        country = expected_country(tag)
        if country is None:
            print(f"skip {tag!r}: cannot identify a single country from its label", file=sys.stderr)
            continue
        if node.get("detour"):
            print(f"skip {tag!r}: chained outbounds cannot be probed in isolation", file=sys.stderr)
            continue
        normalized = normalized_tag(tag, country)
        exclude_var = f"SINGBOX_{country}_EXCLUDE"
        excluded = {value.strip() for value in os.environ.get(exclude_var, "").split(",")}
        if tag in excluded or normalized in excluded:
            print(f"skip {normalized!r}: excluded by {exclude_var}", file=sys.stderr)
            continue
        if normalized in tags or normalized == country:
            raise ValueError(f"duplicate or reserved outbound tag: {normalized!r}")
        tags.add(normalized)
        candidates.append((country, dict(node, tag=normalized)))

    subprocess.run([binary, "tools", "fetch", "--help"], stdout=subprocess.DEVNULL, check=True)
    groups = defaultdict(list)
    outbounds = []
    with ThreadPoolExecutor(max_workers=4) as pool:
        probes = [pool.submit(probe, binary, source.parent, i, node) for i, (_, node) in enumerate(candidates)]
        for (expected, node), future in zip(candidates, probes):
            actual = future.result()
            tag = node["tag"]
            if actual != expected:
                print(f"skip {tag!r}: expected {expected}, observed {actual or 'unknown'}", file=sys.stderr)
                continue
            print(f"verified {tag!r}: {actual}", file=sys.stderr)
            groups[actual].append(tag)
            outbounds.append(node)
    print(json.dumps({"outbounds": outbounds, "groups": groups}))


if __name__ == "__main__":
    try:
        main(sys.argv[1], Path(sys.argv[2]))
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"configgen: country verification failed: {exc}")
