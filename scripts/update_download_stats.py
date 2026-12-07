#!/usr/bin/env python3
"""Fetch GitHub Releases download counts for SparkDot and update daily history JSON."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

REPO = "leeue14/SparkDot"
API_URL = f"https://api.github.com/repos/{REPO}/releases?per_page=100"
PACKAGE_SUFFIXES = (".dmg", ".zip")
CST = dt.timezone(dt.timedelta(hours=8))
MAX_DAILY_ENTRIES = 365


def fetch_releases(token: str | None) -> list[dict[str, Any]]:
    headers = {
        "Accept": "application/vnd.github+json",
        "User-Agent": "SparkDot-DownloadStats/1.0",
    }
    if token:
        headers["Authorization"] = f"Bearer {token}"

    req = urllib.request.Request(API_URL, headers=headers)
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def load_existing(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}


def build_stats(releases_raw: list[dict[str, Any]], existing: dict[str, Any]) -> dict[str, Any]:
    now = dt.datetime.now(CST)
    today = now.strftime("%Y-%m-%d")

    release_items: list[dict[str, Any]] = []
    total_dmg = 0
    total_zip = 0

    for rel in releases_raw:
        if rel.get("draft"):
            continue
        tag = str(rel.get("tag_name") or "").strip()
        if not tag:
            continue
        dmg = 0
        zip_cnt = 0
        for asset in rel.get("assets", []):
            name = str(asset.get("name") or "").lower()
            cnt = int(asset.get("download_count") or 0)
            if name.endswith(".dmg"):
                dmg += cnt
            elif name.endswith(".zip"):
                zip_cnt += cnt
        sub = dmg + zip_cnt
        total_dmg += dmg
        total_zip += zip_cnt
        release_items.append(
            {
                "tag": tag,
                "published_at": str(rel.get("published_at") or ""),
                "total": sub,
                "dmg": dmg,
                "zip": zip_cnt,
            }
        )

    grand_total = total_dmg + total_zip
    latest = release_items[0] if release_items else {"tag": "", "total": 0}

    # Merge daily history (keep previous days, update/append today)
    old_daily = existing.get("daily")
    daily_list: list[dict[str, Any]] = []
    if isinstance(old_daily, list):
        for entry in old_daily:
            if isinstance(entry, dict) and isinstance(entry.get("date"), str):
                if entry["date"] != today:
                    daily_list.append(entry)

    daily_list.sort(key=lambda item: item["date"])
    prev_total = int(daily_list[-1]["total"]) if daily_list else 0
    delta = max(0, grand_total - prev_total) if daily_list else grand_total

    daily_list.append(
        {
            "date": today,
            "total": grand_total,
            "delta": delta,
            "dmg": total_dmg,
            "zip": total_zip,
        }
    )
    if len(daily_list) > MAX_DAILY_ENTRIES:
        daily_list = daily_list[-MAX_DAILY_ENTRIES:]

    return {
        "repo": REPO,
        "updated_at": now.isoformat(timespec="seconds"),
        "total": grand_total,
        "dmg_total": total_dmg,
        "zip_total": total_zip,
        "latest_version": latest["tag"],
        "latest_downloads": latest["total"],
        "releases": release_items,
        "daily": daily_list,
    }


def metrics_changed(old: dict[str, Any], new: dict[str, Any]) -> bool:
    if not old:
        return True
    keys = ("total", "dmg_total", "zip_total", "latest_version", "latest_downloads", "releases")
    if any(old.get(k) != new.get(k) for k in keys):
        return True
    old_daily = old.get("daily") or []
    new_daily = new.get("daily") or []
    if len(old_daily) != len(new_daily):
        return True
    if old_daily and new_daily and old_daily[-1] != new_daily[-1]:
        return True
    return False


def main() -> int:
    parser = argparse.ArgumentParser(description="Update SparkDot release download statistics JSON.")
    parser.add_argument(
        "--output",
        default="website/stats/downloads.json",
        help="Output JSON file path (default: website/stats/downloads.json)",
    )
    parser.add_argument(
        "--only-if-changed",
        action="store_true",
        help="Skip rewriting file if download metrics and daily snapshot have not changed.",
    )
    args = parser.parse_args()

    out_path = Path(args.output)
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")

    try:
        releases_raw = fetch_releases(token)
    except urllib.error.URLError as exc:
        print(f"Failed to fetch GitHub releases: {exc}", file=sys.stderr)
        return 1

    existing = load_existing(out_path)
    stats = build_stats(releases_raw, existing)

    if args.only_if_changed and not metrics_changed(existing, stats):
        print(f"No download count changes (total={stats['total']}).")
        return 0

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(stats, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"Updated {out_path}: total={stats['total']} "
        f"(dmg={stats['dmg_total']}, zip={stats['zip_total']}, "
        f"latest={stats['latest_version']}:{stats['latest_downloads']})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
