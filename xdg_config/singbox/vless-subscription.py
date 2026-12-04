#!/usr/bin/env python3
"""Read the local TCP + VLESS Reality subscription as sing-box outbounds."""

import base64
import json
import os
import subprocess
import sys
from urllib.parse import parse_qs, unquote, urlsplit


def main():
    raw = subprocess.run(
        ["curl", "-fsSL", "--max-time", "30", "--", os.environ["SUB_URL"]],
        capture_output=True,
        check=True,
    ).stdout.strip()
    if not raw.startswith(b"vless://"):
        raw = b"".join(raw.split())
        raw = base64.b64decode(raw + b"=" * (-len(raw) % 4), validate=True)

    nodes = {}
    for line in raw.decode().splitlines():
        line = line.strip()
        if not line.startswith("vless://"):
            continue
        link = urlsplit(line)
        tag = unquote(link.fragment).strip()
        query = {key: values[0] for key, values in parse_qs(link.query).items()}
        if query.get("security") != "reality" or query.get("type", "tcp") != "tcp":
            continue
        sni = query.get("sni") or query.get("servername")
        if not all((tag, link.hostname, link.username, sni, query.get("pbk"))):
            raise ValueError("selected node is missing required fields")
        if tag in nodes:
            raise ValueError("duplicate node tag")
        node = {
            "type": "vless", "tag": tag, "server": link.hostname,
            "server_port": link.port if link.port is not None else 443,
            "uuid": unquote(link.username),
            "tls": {
                "enabled": True, "server_name": sni,
                "utls": {"enabled": True, "fingerprint": query.get("fp", "chrome")},
                "reality": {"enabled": True, "public_key": query["pbk"], "short_id": query.get("sid", "")},
            },
        }
        if "flow" in query:
            node["flow"] = query["flow"]
        nodes[tag] = node
    if not nodes:
        raise ValueError("no matching VLESS nodes in subscription")
    print(json.dumps({"outbounds": list(nodes.values())}))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, subprocess.CalledProcessError, OSError):
        sys.exit("configgen: cannot load subscription (download failed, invalid data, or unsupported nodes)")
