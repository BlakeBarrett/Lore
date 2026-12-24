#!/usr/bin/env python3
"""Import a music library into Lore via the MCP API.

Walks a library root, MD5-hashes every audio file (locally — the file
bytes are NEVER uploaded, owner invariant), and for each hash that Lore
has never seen, registers the artifact and posts one remark describing
it — artist / album / song / year parsed from the folder structure and
filename, plus the filename itself.

Auth: an issued agent token (`lore_agent_…`) sent as
`Authorization: Bearer <token>`. The token is read from --token-file
and never printed. Writes are paced to the per-agent throttle
(1/s sustained) and 429s back off exponentially.

Usage:
  python3 tool/import_music_library.py --dry-run --root /path/to/Music
  python3 tool/import_music_library.py --root /path/to/Music \
      --resume-file ~/.lore-import.csv

Idempotent: files whose hash is already registered are skipped, and the
resume file makes an interrupted run resumable.
"""

import argparse
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

AUDIO_EXTS = {".mp3", ".flac", ".m4a", ".ogg", ".opus", ".wav"}
SKIP_NAMES = {".ds_store", "thumbs.db", "desktop.ini"}
SKIP_DIRS = {"$recycle.bin", ".trash", ".trash-1000"}
# iTunes-style prefixes to strip before parsing artist/album out of the
# remaining folder structure.
PREFIXES = [
    ("music", "itunes", "itunes media", "music"),
    ("music", "itunes", "itunes media"),
    ("itunes", "itunes media", "music"),
]
TRACK_NUM_RE = re.compile(r"^\d{1,3}[\s._-]+\s*")
YEAR_RE = re.compile(r"\b(19\d{2}|20\d{2})\b")


def md5_of(path: str) -> str:
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_metadata(rel_parts):
    """(artist, album, song, year, filename) from library-relative parts."""
    dirs, fname = rel_parts[:-1], rel_parts[-1]
    low = [d.lower() for d in dirs]
    for pre in PREFIXES:
        if len(low) >= len(pre) and low[: len(pre)] == list(pre):
            dirs, low = dirs[len(pre):], low[len(pre):]
            break
    artist = dirs[0] if dirs else None
    album = dirs[1] if len(dirs) >= 2 else None
    if album and artist and album.lower() == artist.lower():
        album = None  # Tenacious D / Tenacious D — not two names
    song = TRACK_NUM_RE.sub("", os.path.splitext(fname)[0]).strip(" ._")
    # "01 !!! - Myth Takes" in an !!! folder: drop the redundant
    # "Artist - " prefix the filename repeats.
    if artist:
        for sep in (" - ", " — ", "_"):
            prefix = f"{artist}{sep}"
            if song.lower().startswith(prefix.lower()):
                song = song[len(prefix):].strip(" ._")
                break
    hay = " ".join(dirs) + " " + fname
    year_match = YEAR_RE.search(hay)
    year = year_match.group(1) if year_match else None
    return artist, album, song, year, fname


def display_name(artist, album, song, year, fname):
    bits = []
    if artist:
        bits.append(artist)
    if album:
        bits.append(f"{album} ({year})" if year else album)
    if song:
        bits.append(song)
    if not bits:
        return os.path.splitext(fname)[0]
    return " — ".join(bits)


class LoreMcp:
    def __init__(self, endpoint: str, token: str):
        self.endpoint = endpoint
        self.headers = {
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        }
        self._id = 0

    def call(self, tool: str, arguments: dict, max_wait: float = 120.0):
        """tools/call; returns the decoded result map. Retries 429/5xx."""
        self._id += 1
        body = json.dumps(
            {
                "jsonrpc": "2.0",
                "id": self._id,
                "method": "tools/call",
                "params": {"name": tool, "arguments": arguments},
            }
        ).encode()
        waited = 0.0
        while True:
            req = urllib.request.Request(self.endpoint, body, self.headers)
            try:
                with urllib.request.urlopen(req) as resp:
                    envelope = json.loads(resp.read())
                result = envelope.get("result") or {}
                content = (result.get("content") or [{}])[0]
                text = content.get("text", "")
                try:
                    payload = json.loads(text)
                except (ValueError, TypeError):
                    payload = {"raw": text}
                payload["isError"] = bool(result.get("isError"))
                return payload
            except urllib.error.HTTPError as e:
                if e.code in (429, 500, 502, 503, 504) and waited < max_wait:
                    delay = min(2.0 ** waited, 30.0)
                    print(f"  [{e.code}] backing off {delay:.0f}s", flush=True)
                    time.sleep(delay)
                    waited += delay
                    continue
                raise


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--root", required=True, help="music library root")
    ap.add_argument(
        "--endpoint", default="https://loreapp.xyz/mcp", help="MCP endpoint"
    )
    ap.add_argument("--token-file", default=os.path.expanduser("~/.loreapp"))
    ap.add_argument(
        "--dry-run",
        action="store_true",
        help="hash + parse + report, no network writes",
    )
    ap.add_argument(
        "--limit", type=int, default=0, help="stop after N processed files"
    )
    ap.add_argument(
        "--resume-file",
        default=os.path.expanduser("~/.lore-music-import.csv"),
        help="checkpoint CSV (md5,status,name); append + resume",
    )
    ap.add_argument(
        "--post-interval",
        type=float,
        default=1.05,
        help="seconds between WRITES (throttle is 1/s sustained)",
    )
    args = ap.parse_args()

    with open(args.token_file) as f:
        token = f.read().strip()
    mcp = LoreMcp(args.endpoint, token)

    done = set()
    if os.path.exists(args.resume_file):
        with open(args.resume_file) as f:
            for line in f:
                parts = line.strip().split(",", 2)
                if parts and parts[0]:
                    done.add(parts[0])

    checkpoint = open(args.resume_file, "a", buffering=1)
    counts = {"posted": 0, "existed": 0, "errors": 0, "seen": 0}
    samples = []
    last_write = 0.0

    for dirpath, dirnames, filenames in os.walk(args.root):
        dirnames[:] = sorted(
            d for d in dirnames if d.lower() not in SKIP_DIRS
        )
        for fname in sorted(filenames):
            if args.limit and counts["seen"] >= args.limit:
                break
            if fname.lower() in SKIP_NAMES or fname.startswith("._"):
                continue
            if os.path.splitext(fname)[1].lower() not in AUDIO_EXTS:
                continue
            full = os.path.join(dirpath, fname)
            rel = os.path.relpath(full, args.root)
            digest = md5_of(full)
            counts["seen"] += 1
            if digest in done:
                continue
            artist, album, song, year, fn = parse_metadata(
                rel.split(os.sep)
            )
            name = display_name(artist, album, song, year, fn)

            if args.dry_run:
                counts["posted"] += 1  # counted as "would post"
                if len(samples) < 12:
                    samples.append((digest, name, fn))
                done.add(digest)
                continue

            # Read check: is the hash already registered?
            check = mcp.call("lore_get_artifact", {"hash": digest})
            if not check.get("isError"):
                counts["existed"] += 1
                done.add(digest)
                checkpoint.write(f"{digest},existed,\n")
                print(f"[{counts['seen']}] EXISTS  {digest} {name}", flush=True)
                continue

            text = f"{name} -- {fn}"
            wait = args.post_interval - (time.monotonic() - last_write)
            if wait > 0:
                time.sleep(wait)
            try:
                post = mcp.call(
                    "lore_post_remark", {"hash": digest, "text": text, "name": name}
                )
                last_write = time.monotonic()
                if post.get("isError"):
                    counts["errors"] += 1
                    print(f"[{counts['seen']}] ERROR   {digest}: {post.get('raw')}", flush=True)
                else:
                    counts["posted"] += 1
                    done.add(digest)
                    safe = name.replace(",", ";")
                    checkpoint.write(f"{digest},posted,{safe}\n")
                    print(f"[{counts['seen']}] POSTED  {digest} {name}", flush=True)
            except Exception as e:  # noqa: BLE001 — keep the run alive
                counts["errors"] += 1
                print(f"[{counts['seen']}] FAILED  {digest}: {e}", flush=True)

    checkpoint.close()
    label = "would post" if args.dry_run else "posted"
    print(
        f"\n{counts['seen']} files scanned — {counts[label] if not args.dry_run else counts['posted']} "
        f"{label}, {counts['existed']} already registered, {counts['errors']} errors."
    )
    if samples:
        print("\nsample entries:")
        for digest, name, fn in samples:
            print(f"  {digest}  {name}  --  {fn}")
    if counts["errors"]:
        sys.exit(1)


if __name__ == "__main__":
    main()