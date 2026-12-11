#!/usr/bin/env python3
"""抓取 MAL 上特别篇、OVA 的相关作品（parent_story、side_story、summary 等），作品映射判断特别篇属于哪部正篇时用。

用 MAL 官方接口（只用 Client ID，不登录账户；Client ID 读 Config/PaperVN.private.xcconfig 的 MAL_CLIENT_ID），
每秒约 1 次，可以断点续传。只抓特别篇、OVA、3 集以下的 ONA
（AniList 的格式；AniList 上没有的按 anime-offline-database 的类型）。结果追加到 <数据目录>/mal-relations.jsonl：{"mal": 123, "relations": [{"relation": "parent_story", "mal": [..]}, …]}

用法：
  python3 Tools/抓取MAL相关作品.py <数据目录> [--minutes 分钟]   最多抓这么久，剩下的下次接着抓
Client ID 也可以用环境变量 MAL_CLIENT_ID 给出（服务器上没有 xcconfig）。
"""

import json
import pathlib
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent


def client_id():
    import os
    if os.environ.get("MAL_CLIENT_ID"):
        return os.environ["MAL_CLIENT_ID"]
    for line in (ROOT / "Config" / "PaperVN.private.xcconfig").read_text(encoding="utf-8").splitlines():
        if line.strip().startswith("MAL_CLIENT_ID"):
            return line.split("=", 1)[1].strip()
    raise SystemExit("找不到 MAL_CLIENT_ID")


def candidates(directory):
    """AniList 上格式是 SPECIAL、OVA、3 集以下 ONA 的，加上 AniList 上没有、anime-offline-database 里是这几类的 MAL 作品。"""
    import re
    result, known = [], set()
    with open(directory / "anilist-anime.jsonl", encoding="utf-8") as file:
        for line in file:
            media = json.loads(line)
            fmt, mal = media.get("format"), media.get("idMal")
            if not mal:
                continue
            known.add(mal)
            if fmt in ("SPECIAL", "OVA") or (fmt == "ONA" and (media.get("episodes") or 99) <= 3):
                result.append(mal)
    for entry in json.load(open(directory / "aod.json", encoding="utf-8"))["data"]:
        mal = next((int(m.group(1)) for url in entry["sources"] if (m := re.match(r"https://myanimelist\.net/anime/(\d+)$", url))), None)
        fmt = entry.get("type")
        if mal and mal not in known and (fmt in ("SPECIAL", "OVA") or (fmt == "ONA" and (entry.get("episodes") or 99) <= 3)):
            result.append(mal)
    return sorted(set(result))


def main():
    if len(sys.argv) not in (2, 4) or (len(sys.argv) == 4 and sys.argv[2] != "--minutes"):
        print(__doc__)
        sys.exit(64)
    directory = pathlib.Path(sys.argv[1]).resolve()
    deadline = time.monotonic() + float(sys.argv[3]) * 60 if len(sys.argv) == 4 else None
    output = directory / "mal-relations.jsonl"
    done = set()
    if output.exists():
        for line in output.read_text(encoding="utf-8").splitlines():
            done.add(json.loads(line)["mal"])
    todo = [mal for mal in candidates(directory) if mal not in done]
    header = f"X-MAL-CLIENT-ID: {client_id()}"
    print(f"共 {len(todo) + len(done)} 部，已抓 {len(done)} 部，还剩 {len(todo)} 部", flush=True)
    with open(output, "a", encoding="utf-8") as out:
        for number, mal in enumerate(todo, 1):
            if deadline and time.monotonic() > deadline:
                print(f"到了时长上限，还剩 {len(todo) - number + 1} 部，下次接着抓", flush=True)
                break
            for attempt in range(5):
                started = time.monotonic()
                result = subprocess.run(["curl", "-s", "-m", "30", "-w", "\n%{http_code}", "-H", header,
                                         f"https://api.myanimelist.net/v2/anime/{mal}?fields=related_anime"], capture_output=True, text=True)
                body, _, status = result.stdout.rpartition("\n")
                time.sleep(max(0, 1.1 - (time.monotonic() - started)))
                if status == "200":
                    grouped = {}
                    for item in json.loads(body).get("related_anime", []):
                        grouped.setdefault(item["relation_type"], []).append(item["node"]["id"])
                    relations = [{"relation": relation, "mal": ids} for relation, ids in grouped.items()]
                    out.write(json.dumps({"mal": mal, "relations": relations}, ensure_ascii=False) + "\n")
                    out.flush()
                    break
                if status == "404":
                    out.write(json.dumps({"mal": mal, "relations": None}) + "\n")
                    break
                time.sleep(3 * (attempt + 1))
            if number % 200 == 0:
                print(f"{number}/{len(todo)}", flush=True)
    print("完成", flush=True)


if __name__ == "__main__":
    main()
