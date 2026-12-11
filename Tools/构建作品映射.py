#!/usr/bin/env python3
"""生成预装在 App 内的作品 ID 映射 PaperVN/Resources/PaperVNWorkMap.json。

PaperVN Sync 同步时不再按标题现场匹配，各平台的条目都先查这份映射。规则：

动画以 Annict 的作品划分为准
  - 一部 Annict 作品就是一部作品（arm 提供 Annict、MAL、AniList 的一对一对应）。
  - 没有 Annict 作品的按 MAL 划分。MAL 的 Special 如果在 AniList 上只有一个“PARENT”（正篇），
    而正篇有 Annict 作品，说明 Annict 把它并在正篇的话里：它仍是单独的作品（用户会在 MAL 上单独记录），
    只是不写入 Annict（annictFolded）。
  - Bangumi 条目先用 bangumi-data 的 MAL 对应；没有的按原名、年份与类型离线对应（唯一才采用）；
    仍然没有、而它是某部已对应作品的“番外篇”“总集篇”的，作为那部作品的附属条目。
  - 多个 Bangumi 条目对应同一部作品时，与 MAL 同一年开播、编号最小的是主条目，其余为附属。
漫画与轻小说以 MAL 为准
  - AniList 的 idMal 对应 MAL。
  - Bangumi 的系列条目按原名、年份与类型（漫画 / 小说）离线对应；单行本是系列的附属条目。
TMDB（只有动画）
  - bangumi-data 给出的 TMDB 条目（类型必须相符：TV 对剧集、剧场版对电影），再用 Wikidata 补充一对一的对应；
    TMDB 把一部剧的各季算作一个条目，第二季以后在 App 里不写入 TMDB。
视觉小说以 VNDB 为准
  - vndb_id_connector.json 已经列出每部 VNDB 作品对应的 Bangumi 条目；这里只选出主条目
    （被其他条目标为“主版本”的，否则最早发售的），推送到 Bangumi 时只写主条目。

用法：
  python3 Tools/构建作品映射.py download <数据目录>   下载 arm、bangumi-data、anime-offline-database、
                                                     Bangumi Archive 和 AniList 的数据（AniList 约 1 小时，可断点续传）
  python3 Tools/构建作品映射.py build <数据目录> <修改记录>
                                                     生成映射文件（最后会补上中文名）。修改记录是服务器上的
                                                     work-map-meta.json，人工校正从里面读；生成结果用
                                                     PaperVN服务/deploy/vps/deploy-workmap.sh 合并进服务器上的映射（不要直接发布）
  python3 Tools/构建作品映射.py chinese <数据目录>    只给现有的映射文件补上 Bangumi 主条目的简体中文名
  python3 Tools/构建作品映射.py refresh <数据目录>    每日重建前更新数据（见 refresh 的说明；日本服务器的每日任务用）
"""

import base64
import collections
import datetime
import hashlib
import json
import pathlib
import re
import sys
import time
import unicodedata
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "PaperVN" / "Resources" / "PaperVNWorkMap.json"
VN_CONNECTOR = ROOT / "PaperVN" / "Resources" / "vndb_id_connector.json"
# 人工核对过的校正（审计时逐条确认），优先于所有自动规则。服务器上的作品映射是唯一来源（PaperVN服务/deploy/vps/work-map.mjs），
# 校正记在服务器的修改记录（work-map-meta.json，by 为 "correction" 的几条）里；deploy-workmap.sh 先把它拉下来，build 时传入。
# 仓库里不再放校正文件。
CORRECTIONS = {"anime": {}, "manga": {}, "annict": {}, "split": {}}


def load_corrections(path):
    """服务器的修改记录 → 生成规则用的校正：Bangumi 条目 → MAL ID、Annict 作品 → MAL ID（None 表示不对应），以及 MAL 拆分。"""
    meta = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
    result = {"anime": {}, "manga": {}, "annict": {}, "split": {}}
    for edit in meta.get("edits", []):
        if edit.get("by") != "correction":
            continue
        kind, group = edit.get("kind"), "anime" if edit.get("type") == "anime" else "manga"
        if kind == "assign" and edit.get("platform") == "bangumi":
            result[group][str(edit["id"])] = int(edit["to"]["myAnimeList"])
        elif kind == "unlink" and edit.get("platform") == "bangumi":
            result[group][str(edit["id"])] = None
        elif kind == "group" and "annict" in edit.get("ids", {}):
            result["annict"][str(edit["ids"]["annict"])] = int(edit["ids"]["myAnimeList"])
        elif kind == "separate" and edit.get("platform") == "annict":
            result["annict"][str(edit["id"])] = None
        elif kind == "split":
            parts = []
            for part in edit["parts"]:
                ids = part.get("ids", {})
                item = {"episodes": part["episodes"], "title": part["title"]}
                for name, key in (("aniList", "anilist"), ("annict", "annict"), ("bangumi", "bangumi")):
                    if ids.get(name):
                        item[key] = int(ids[name])
                if ids.get("tmdb"):
                    item["tmdb"] = ids["tmdb"]
                if part.get("mal"):
                    item["mal"] = True
                parts.append(item)
            result["split"][str(edit["platformID"])] = parts
    return result

# Bangumi 关联类型（bangumi/common subject_relations.yml）
BGM_ANIME_SUMMARY, BGM_ANIME_SIDE_STORY, BGM_ANIME_MAIN_STORY = 4, 6, 12
BGM_BOOK_SERIES, BGM_BOOK_VOLUME = 1002, 1003
BGM_GAME_MAIN_VERSION = 4017
# Bangumi 动画平台：1 TV、2 OVA、3 剧场版、5 WEB；书籍平台：1001 漫画、1002 小说
# 各平台对短篇、网络动画、特别篇的分类并不一致（Bangumi 的 WEB 在 AniList 上常是 SPECIAL），所以放宽到相近的几类；
# 标题和年份仍然必须对上，并且只有一个候选。
BGM_ANIME_FORMATS = {
    # Bangumi 的电视特别节目也记为 TV，但允许 TV 对 SPECIAL 时，审计发现 TV 动画会被配到同名的特别篇，所以不允许
    1: {"TV", "TV_SHORT", "ONA"},
    2: {"OVA", "SPECIAL", "ONA"},
    3: {"MOVIE", "SPECIAL"},
    5: {"ONA", "SPECIAL", "TV_SHORT", "OVA"},
}
BGM_BOOK_FORMATS = {1001: {"MANGA", "ONE_SHOT"}, 1002: {"NOVEL"}}
# 各 Bangumi 动画平台最典型的格式，用来判断 bangumi-data 的对应是否明显配错了类型
BGM_PRIMARY_FORMATS = {1: {"TV", "TV_SHORT"}, 2: {"OVA"}, 3: {"MOVIE"}, 5: {"ONA"}}


# MARK: 下载

def fetch(url, path, timeout=600):
    for attempt in range(5):
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "PaperVN-Tools"})
            with urllib.request.urlopen(request, timeout=timeout) as response, open(path, "wb") as file:
                while chunk := response.read(1 << 20):
                    file.write(chunk)
            return
        except Exception as error:  # 网络不稳定时重试
            print(f"  {url}: {error}，重试", flush=True)
            time.sleep(5 * (attempt + 1))
    raise SystemExit(f"无法下载 {url}")


ANILIST_QUERY = """query ($ids: [Int], $page: Int) { Page(page: $page, perPage: 50) { pageInfo { hasNextPage }
 media(id_in: $ids, sort: ID) { id idMal type format episodes countryOfOrigin startDate { year month day }
  title { native romaji english } synonyms relations { edges { relationType node { id idMal type format } } } } } }"""


def anilist_post(variables):
    """用 curl 请求：经本机代理时 Python 的 TLS 连接经常被中断，curl 稳定得多。"""
    import subprocess
    while True:
        body = json.dumps({"query": ANILIST_QUERY, "variables": variables})
        result = subprocess.run(
            ["curl", "-s", "-m", "90", "-D", "-", "https://graphql.anilist.co",
             "-H", "Content-Type: application/json", "-H", "Accept: application/json",
             "-H", "User-Agent: PaperVN-Tools", "--data-binary", "@-"],
            input=body.encode(), capture_output=True,
        )
        head, _, payload = result.stdout.decode("utf-8", "replace").partition("\r\n\r\n")
        status = head.split(" ")[1] if head.startswith("HTTP") else "000"
        if status == "200":
            try:
                return json.loads(payload)
            except ValueError:
                pass
        wait = 30
        for line in head.split("\r\n"):
            if line.lower().startswith("retry-after:"):
                wait = int(line.split(":")[1].strip() or 30)
        time.sleep(wait + 1)


def fetch_anilist(directory):
    """读取 AniList 的全部动画和漫画。AniList 的页数分页最多只能读到 5000 条，所以按 ID 区间（id_in）逐段读取；
    动画和漫画共用一套 ID，一次读完再分到两个文件。中断后从上次的区间继续。"""
    max_id = subprocess_max_id() or 300000
    state = directory / "anilist-window.state"
    start = int(state.read_text()) if state.exists() else 1
    files = {kind: (directory / f"anilist-{kind.lower()}.jsonl").open("a") for kind in ("ANIME", "MANGA")}
    while start <= max_id:
        ids = list(range(start, min(start + 2000, max_id + 1)))
        page = 1
        while True:
            result = anilist_post({"ids": ids, "page": page})["data"]["Page"]
            for media in result["media"]:
                files[media["type"]].write(json.dumps(media, ensure_ascii=False) + "\n")
            for file in files.values():
                file.flush()
            time.sleep(1.2)
            if not result["pageInfo"]["hasNextPage"]:
                break
            page += 1
        start += 2000
        state.write_text(str(start))
        print(f"  AniList 已读到 ID {start - 1}", flush=True)


def subprocess_max_id():
    """AniList 目前最大的作品 ID。"""
    import subprocess
    query = json.dumps({"query": "{ Page(perPage: 1) { media(sort: ID_DESC) { id } } }"})
    result = subprocess.run(["curl", "-s", "-m", "60", "https://graphql.anilist.co", "-H", "Content-Type: application/json",
                             "--data-binary", "@-"], input=query.encode(), capture_output=True)
    try:
        return json.loads(result.stdout)["data"]["Page"]["media"][0]["id"]
    except (ValueError, KeyError, IndexError):
        return None


def download(directory):
    directory.mkdir(parents=True, exist_ok=True)
    print("arm（Annict、MAL、AniList 对应）")
    fetch("https://raw.githubusercontent.com/kawaiioverflow/arm/master/arm.json", directory / "arm.json")
    print("bangumi-data")
    with urllib.request.urlopen("https://registry.npmjs.org/bangumi-data/latest", timeout=60) as response:
        version = json.load(response)["version"]
    fetch(f"https://cdn.jsdelivr.net/npm/bangumi-data@{version}/dist/data.json", directory / "bangumi-data.json")
    print("anime-offline-database")
    fetch("https://github.com/manami-project/anime-offline-database/releases/latest/download/anime-offline-database-minified.json",
          directory / "aod.json", timeout=1800)
    print("Bangumi Archive")
    with urllib.request.urlopen("https://raw.githubusercontent.com/bangumi/Archive/master/aux/latest.json", timeout=60) as response:
        latest = json.load(response)
    fetch(latest["browser_download_url"], directory / "bangumi-dump.zip", timeout=3600)
    with zipfile.ZipFile(directory / "bangumi-dump.zip") as archive:
        for name in ("subject.jsonlines", "subject-relations.jsonlines"):
            archive.extract(name, directory / "bgm")
    print("Wikidata（MAL 与 TMDB 的对应）")
    import subprocess
    for name, prop in (("wikidata-tmdb-tv.json", "P4983"), ("wikidata-tmdb-movie.json", "P4947")):
        query = f"SELECT ?mal ?x WHERE {{ ?item wdt:P4086 ?mal . ?item wdt:{prop} ?x . }}"
        subprocess.run(["curl", "-s", "-m", "300", "-G", "-A", "PaperVN-Tools", "--data-urlencode", "format=json",
                        "--data-urlencode", f"query={query}", "https://query.wikidata.org/sparql",
                        "-o", str(directory / name)], check=True)
    print("AniList（约 1 小时）")
    fetch_anilist(directory)


def refresh(directory):
    """每日重建前更新数据（日本服务器的 papervn-workmap-daily 用）。下载完整、能读取后才替换原来的文件，
    中途失败时原来的数据不变：
    - arm、bangumi-data、anime-offline-database 每天下载；
    - Bangumi Archive 每周导出一次，只在有新的导出时下载，解出条目和关联后删掉压缩包；
    - Wikidata 的 MAL↔TMDB 对应每周更新一次；
    - AniList 全部重新读取（约 1 小时，续作关系、格式也会更新），作品数比原来少很多时不替换。"""
    import os
    import subprocess
    directory.mkdir(parents=True, exist_ok=True)

    def replace(name, url, timeout=600):
        temp = directory / f"{name}.download"
        fetch(url, temp, timeout=timeout)
        json.loads(temp.read_text(encoding="utf-8"))  # 确认是完整的 JSON
        os.replace(temp, directory / name)

    print("arm", flush=True)
    replace("arm.json", "https://raw.githubusercontent.com/kawaiioverflow/arm/master/arm.json")
    print("bangumi-data", flush=True)
    with urllib.request.urlopen("https://registry.npmjs.org/bangumi-data/latest", timeout=60) as response:
        version = json.load(response)["version"]
    replace("bangumi-data.json", f"https://cdn.jsdelivr.net/npm/bangumi-data@{version}/dist/data.json")
    print("anime-offline-database", flush=True)
    replace("aod.json", "https://github.com/manami-project/anime-offline-database/releases/latest/download/anime-offline-database-minified.json",
            timeout=1800)

    with urllib.request.urlopen("https://raw.githubusercontent.com/bangumi/Archive/master/aux/latest.json", timeout=60) as response:
        latest = json.load(response)
    stamp = directory / "bangumi-dump.version"
    if not stamp.exists() or stamp.read_text().strip() != latest["browser_download_url"]:
        print("Bangumi Archive（有新的导出）", flush=True)
        archive_path = directory / "bangumi-dump.zip"
        fetch(latest["browser_download_url"], archive_path, timeout=3600)
        (directory / "bgm").mkdir(exist_ok=True)
        with zipfile.ZipFile(archive_path) as archive:
            for name in ("subject.jsonlines", "subject-relations.jsonlines"):
                with archive.open(name) as source, open(directory / "bgm" / f"{name}.download", "wb") as target:
                    while chunk := source.read(1 << 20):
                        target.write(chunk)
        for name in ("subject.jsonlines", "subject-relations.jsonlines"):
            os.replace(directory / "bgm" / f"{name}.download", directory / "bgm" / name)
        archive_path.unlink()
        stamp.write_text(latest["browser_download_url"])

    week = 6 * 24 * 3600
    for name, prop in (("wikidata-tmdb-tv.json", "P4983"), ("wikidata-tmdb-movie.json", "P4947")):
        path = directory / name
        if path.exists() and time.time() - path.stat().st_mtime < week:
            continue
        print(f"Wikidata {name}", flush=True)
        query = f"SELECT ?mal ?x WHERE {{ ?item wdt:P4086 ?mal . ?item wdt:{prop} ?x . }}"
        temp = directory / f"{name}.download"
        subprocess.run(["curl", "-s", "-m", "300", "-G", "-A", "PaperVN-Tools", "--data-urlencode", "format=json",
                        "--data-urlencode", f"query={query}", "https://query.wikidata.org/sparql", "-o", str(temp)], check=True)
        json.loads(temp.read_text(encoding="utf-8"))
        os.replace(temp, path)

    print("AniList（约 1 小时）", flush=True)
    staging = directory / "anilist-staging"
    staging.mkdir(exist_ok=True)
    fetch_anilist(staging)
    def count(path):
        # 按不重复的作品数比较：续传时可能写下重复的行
        return len({json.loads(line)["id"] for line in open(path, encoding="utf-8")}) if path.exists() else 0

    for name in ("anilist-anime.jsonl", "anilist-manga.jsonl"):
        new, old = count(staging / name), count(directory / name)
        if new < old * 0.98:
            raise SystemExit(f"AniList {name} 只读到 {new} 条，原来有 {old} 条，不替换")
    for name in ("anilist-anime.jsonl", "anilist-manga.jsonl"):
        os.replace(staging / name, directory / name)
    (staging / "anilist-window.state").unlink(missing_ok=True)


# MARK: 读取

TITLE_PREFIXES = ("映画", "劇場版", "剧场版", "电影", "電影", "tvアニメ", "the movie")
CHINESE_NUMERALS = {"一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10}
PART_PATTERNS = (
    re.compile(r"part\s*\.?\s*([0-9]+)"),
    re.compile(r"第?\s*([0-9]+)\s*クール"),
    re.compile(r"([0-9]+)\s*(?:st|nd|rd|th)?\s*cour"),
)
SEASON_PATTERNS = (
    re.compile(r"第\s*([0-9]+|[一二三四五六七八九十])\s*(期|季|シーズン|部)"),
    re.compile(r"([0-9]+)\s*(st|nd|rd|th)?\s*season"),
    re.compile(r"season\s*([0-9]+)"),
    re.compile(r"([0-9]+)\s*期"),
    # “…同好会 2”这样标题末尾单独的数字也是季数
    re.compile(r"\s([0-9]{1,2})$"),
)


def title_key(title):
    """与 App 里 `同步合并.标题匹配键` 相同：统一全半角和大小写，去掉“映画”“劇場版”等前缀，
    把“第2期”“2期”“2nd Season”“Season 2”“第二季”统一成同一种写法，再去掉空白和符号。"""
    if not title:
        return ""
    text = unicodedata.normalize("NFKC", title).lower()
    for prefix in TITLE_PREFIXES:
        if text.startswith(prefix):
            text = text[len(prefix):]
            break

    def season(match):
        value = match.group(1)
        number = int(value) if value.isdigit() else CHINESE_NUMERALS.get(value)
        return f" s{number} " if number else match.group(0)

    text = text.strip()
    # 分割放送的写法：“Part 2”“Part.2”“第2クール”“2nd Cour”统一成同一个记号，免得末尾的数字被当成季数
    for pattern in PART_PATTERNS:
        text = pattern.sub(lambda match: f" pt{int(match.group(1))} ", text)
    for pattern in SEASON_PATTERNS:
        text = pattern.sub(season, text)
    # “+”“@”“!”“?”常常就是区分作品的部分（GJ部 与 GJ部@、ロボットガールズZ 与 ロボットガールズZ+、
    # デュエル・マスターズ 与 デュエル・マスターズ!），保留；其余符号和空白去掉
    return "".join(ch for ch in text if ch.isalnum() or ch in "+@!?")


def year_of(value):
    if isinstance(value, dict):
        return value.get("year")
    if isinstance(value, str) and re.match(r"^\d{4}", value):
        return int(value[:4])
    return None


def read_jsonl(path):
    with open(path, encoding="utf-8") as file:
        for line in file:
            if line.strip():
                yield json.loads(line)


def annict_node(annict_id):
    return base64.b64encode(f"Work-{annict_id}".encode()).decode()


class Works:
    """一类作品（动画或漫画）的映射：作品列表、各平台主条目和附属条目。"""

    def __init__(self, kind):
        self.kind = kind
        self.rows = []          # [key, mal, anilist, annict, bangumi, tmdb]
        self.index = {}         # key → 下标
        self.owner = {}         # (平台, ID) → 下标
        self.attached = []      # (平台, ID, 下标)
        self.annict_folded = set()  # Annict 并在正篇里的作品下标
        self.tmdb_no_write = set()  # 和别的作品共用一个 TMDB 条目、不写入 TMDB 的作品下标
        self.series = {}  # 下标 → 所属系列（取系列里下标最小的作品）
        self.split = {}  # MAL ID → [(下标, 集数, 原名, 罗马字, 英文, 原名语言), …]：MAL 把几部作品记成一个条目，按集数依次分给这几部作品
        self.specials = {}  # 特别篇的下标 → 正篇的下标（见 infer_specials）
        self.folded_parent = {}  # Annict 并在正篇里的特别篇 → 正篇（infer_specials 的来源之一）
        self.specials_review = []  # 特别篇判定的明细，后台“特别篇”审核用（不进映射）

    def add(self, key, mal=None, anilist=None, annict=None):
        if key in self.index:
            return self.index[key]
        index = len(self.rows)
        self.rows.append([key, mal, anilist, annict, None, None])
        self.index[key] = index
        for platform, value in (("myAnimeList", mal), ("aniList", anilist), ("annict", annict)):
            if value is not None:
                self.owner[(platform, str(value))] = index
        return index

    def find(self, platform, value):
        return self.owner.get((platform, str(value)))

    def set_bangumi(self, index, bangumi):
        """作品还没有 Bangumi 主条目时设为主条目，否则作为附属条目。"""
        if ("bangumi", str(bangumi)) in self.owner:
            return
        if self.rows[index][4] is None:
            self.rows[index][4] = bangumi
        else:
            self.attached.append(("bangumi", bangumi, index))
        self.owner[("bangumi", str(bangumi))] = index

    def attach(self, platform, value, index):
        if (platform, str(value)) in self.owner:
            return False
        self.attached.append((platform, value, index))
        self.owner[(platform, str(value))] = index
        return True

    def json(self, keep=lambda row: True):
        """keep 为假的作品不写入（附属条目指向的作品始终保留）。下标随之重新编号。"""
        # 系列里的作品也要保留（漫画只写入有 Bangumi 条目的作品，但没有 Bangumi 条目的续作也要叠在一起）
        needed = ({index for _, _, index in self.attached} | {index for parts in self.split.values() for index, *_ in parts}
                  | set(self.series) | set(self.specials) | set(self.specials.values()))
        kept = [index for index, row in enumerate(self.rows) if index in needed or keep(row)]
        renumber = {old: new for new, old in enumerate(kept)}
        # 附属条目按平台写成扁平的数字数组 [ID, 作品下标, ID, 作品下标, …]，Bangumi 单行本有十几万条，这样体积小得多
        attached = collections.defaultdict(list)
        for platform, value, index in self.attached:
            attached[platform] += [int(value), renumber[index]]
        # 编号能从 MAL ID 或 AniList ID 推出来时写 null（“mal-anime:5114”“aniList-manga:30013”），App 读取时再补上
        rows = []
        for index in kept:
            key, mal, ani, annict, bangumi, tmdb = self.rows[index]
            derived = f"mal-{self.kind}:{mal}" if mal else (f"aniList-{self.kind}:{ani}" if ani else None)
            row = [None if key == derived else key, mal, ani, annict, bangumi]
            if tmdb:
                row.append(tmdb)
            rows.append(row)
        document = {"works": rows, "attached": dict(attached)}
        if self.annict_folded:
            document["annictFolded"] = sorted(renumber[index] for index in self.annict_folded if index in renumber)
        if self.tmdb_no_write:
            document["tmdbNoWrite"] = sorted(renumber[index] for index in self.tmdb_no_write if index in renumber)
        if self.split:
            # MAL ID → [[作品下标, 集数, 原名, 罗马字, 英文, 原名语言], …]，按集数顺序。
            # 标题属于各部作品自己（MAL 条目的标题是几部合在一起的），资料库和详情页都用它
            document["split"] = {"myAnimeList": {str(mal): [[renumber[index], *rest] for index, *rest in parts]
                                                 for mal, parts in sorted(self.split.items())}}
        if self.specials:
            # [特别篇下标, 正篇下标, …]：资料库“与正篇合并显示”时把特别篇放在正篇里
            document["specials"] = [value for index, parent in sorted(self.specials.items())
                                    if index in renumber and parent in renumber
                                    for value in (renumber[index], renumber[parent])]
        if self.series:
            # [作品下标, 系列下标, …]：系列下标是同一系列里下标最小的作品
            document["series"] = [value for index, root in sorted(self.series.items())
                                  if index in renumber and root in renumber
                                  for value in (renumber[index], renumber[root])]
        return document


def read_bangumi(directory, types):
    subjects = {}
    for subject in read_jsonl(directory / "bgm" / "subject.jsonlines"):
        if subject["type"] in types:
            subjects[subject["id"]] = subject
    relations = collections.defaultdict(list)
    for relation in read_jsonl(directory / "bgm" / "subject-relations.jsonlines"):
        if relation["subject_id"] in subjects:
            relations[relation["subject_id"]].append((relation["relation_type"], relation["related_subject_id"]))
    return subjects, relations


def title_index(entries):
    """标题 → 候选（下标, 年份, 格式）。entries: (下标, [标题], 年份, 格式)。"""
    index = collections.defaultdict(set)
    for work, titles, year, kind in entries:
        for title in titles:
            key = title_key(title)
            if len(key) >= 2:
                index[key].add((work, year, kind))
    return index


def title_similarity(name, keys):
    """Bangumi 原名与一部作品各标题的最大相似度（0–1）。"""
    import difflib
    key = title_key(name)
    if not key or not keys:
        return 0.0
    return max(difflib.SequenceMatcher(None, key, other).ratio() for other in keys)


def exact_year_match(index, name, year, formats):
    """只接受同一年的唯一候选（覆盖人工数据时用，比 match_title 严格）。"""
    found = {work for work, other_year, kind in index.get(title_key(name), ())
             if year and other_year == year and (not formats or not kind or kind in formats)}
    return found.pop() if len(found) == 1 else None


def match_title(index, titles, year, formats, later=1):
    """原名、年份、类型都对得上且只有一个候选时才采用。
    同一年的候选优先：只有一个同年的就用它；没有同年的，才接受年份相近的唯一候选。
    动画各平台的开播日期常差几天跨年，允许相差一年；书籍 Bangumi 记的是第一卷的发售日，
    比 AniList 的连载开始晚一到三年，later=3。"""
    exact, near = set(), set()
    keys = []
    for title in titles:
        key = title_key(title)
        keys.append(key)
        # “第1期”在另一个平台上常常没有写季数
        if key.endswith("s1"):
            keys.append(key[:-2])
    for key in keys:
        for work, other_year, kind in index.get(key, ()):
            if formats and kind and kind not in formats:
                continue
            if year and other_year:
                if year == other_year:
                    exact.add(work)
                elif -1 <= year - other_year <= later:
                    near.add(work)
            else:
                near.add(work)
    if exact:
        return exact.pop() if len(exact) == 1 else None
    return near.pop() if len(near) == 1 else None


def resolve_duplicate_mal(anilist, mal_titles, stats, name):
    """AniList 上偶尔有几个不同的作品记着同一个 MAL ID（例如同名的两部漫画）。
    有 MAL 自己的标题与年份（mal_titles: MAL ID → (年份, [标题])）时，只保留标题和年份都对得上的那一个；
    对不上或没有 MAL 数据时，这几个条目都不算对应到 MAL，免得把一部作品的 MAL ID 安到另一部上。"""
    groups = collections.defaultdict(list)
    for media in anilist.values():
        if media.get("idMal"):
            groups[media["idMal"]].append(media)
    cleared = 0
    for mal, medias in groups.items():
        if len(medias) < 2:
            continue
        keep = None
        if mal in mal_titles:
            year, titles = mal_titles[mal]
            keys = {title_key(t) for t in titles}
            fits = [m for m in medias
                    if {title_key(t) for t in (m["title"].get("native"), m["title"].get("romaji"), m["title"].get("english")) if t} & keys
                    and (not year or year_of(m.get("startDate")) in (None, year))]
            keep = fits[0] if len(fits) == 1 else None
        for media in medias:
            if media is not keep:
                media["idMal"] = None
                cleared += 1
    stats[f"{name}：AniList 上重复的 MAL ID 已去掉"] = cleared


# MARK: 动画

# 只按续作、前作连起来（第 1、2、3 季，续篇剧场版）。外传、衍生、另一版本不算：
# 例如 Love Live! 的各企划（μ's、Sunshine!!、虹咲、Superstar!!）是不同的作品，不能叠在一起
SERIES_RELATIONS = {"SEQUEL", "PREQUEL"}
# AniList 也会把不同企划标成续作（Love Live! 剧场版 → Sunshine!!，高达 → 高达 0083）。两部都有 Bangumi 条目时，
# 还要 Bangumi 也记着前传、续集、总集篇、全集或番外篇才算同一系列（Bangumi 动画条目关系的编号）
BANGUMI_SERIES_RELATIONS = {2, 3, 4, 5, 6}


def fill_missing_mal(anilist, found, stats, name):
    """AniList 没记 MAL ID 的作品补上 MAL ID（found：AniList ID → MAL ID）。这个 MAL ID 已经属于另一个 AniList 条目时不补。"""
    used = {media["idMal"] for media in anilist.values() if media.get("idMal")}
    filled = 0
    for ani, mal in found.items():
        media = anilist.get(int(ani))
        if mal and media and not media.get("idMal") and mal not in used:
            media["idMal"] = mal
            used.add(mal)
            filled += 1
    stats[f"{name}：AniList 没记的 MAL ID 已补上"] = filled


def build_anime(directory, stats):
    works = Works("anime")
    arm = json.load(open(directory / "arm.json"))
    anilist = {media["id"]: media for media in read_jsonl(directory / "anilist-anime.jsonl")}  # 续传时可能有重复的行
    mal_titles = {}
    for entry in json.load(open(directory / "aod.json"))["data"]:
        for url in entry["sources"]:
            if (match := re.match(r"https://myanimelist\.net/anime/(\d+)$", url)):
                mal_titles[int(match.group(1))] = ((entry.get("animeSeason") or {}).get("year"), [entry["title"]] + (entry.get("synonyms") or []))
    resolve_duplicate_mal(anilist, mal_titles, stats, "动画")
    # anime-offline-database 同一条目里同时有 AniList 和 MAL 的链接
    from_aod = {}
    for entry in json.load(open(directory / "aod.json"))["data"]:
        ids = {site: int(m.group(1)) for url in entry["sources"]
               for site, pattern in (("ani", r"https://anilist\.co/anime/(\d+)$"), ("mal", r"https://myanimelist\.net/anime/(\d+)$"))
               if (m := re.match(pattern, url))}
        if "ani" in ids and "mal" in ids:
            from_aod[ids["ani"]] = ids["mal"]
    fill_missing_mal(anilist, from_aod, stats, "动画")
    anilist_by_mal = {media["idMal"]: media for media in anilist.values() if media.get("idMal")}

    # 1. Annict 作品（arm 中 Annict 与 MAL 一一对应）。Annict 自己记错 MAL ID 的，按人工校正改正（null 表示 MAL 上没有对应的作品）
    annict_corrections = CORRECTIONS["annict"]
    corrected = 0
    for row in arm:
        annict, mal = row.get("annict_id"), row.get("mal_id")
        if not annict:
            continue
        fixed = str(annict) in annict_corrections
        if fixed:
            mal = annict_corrections[str(annict)]
            corrected += 1
        media = anilist_by_mal.get(mal) if mal else None
        # AniList 的 ID 以 AniList 自己记的 idMal 为准（arm 偶尔记的是 AniList 上重复的条目）
        # 校正过 MAL ID 的行，arm 记的 AniList ID 属于原来那部作品，不能用
        ani = (media["id"] if media else None) or (None if fixed else row.get("anilist_id"))
        key = f"mal-anime:{mal}" if mal else f"annict-anime:{annict_node(annict)}"
        if key in works.index:
            # 同一部 MAL 作品已经有 Annict 作品（例如校正后指向的作品），这个 Annict 作品作为附属条目
            index = works.index[key]
            if works.rows[index][3] is None:
                works.rows[index][3] = annict
                works.owner[("annict", str(annict))] = index
            else:
                works.attach("annict", annict, index)
            continue
        works.add(key, mal=mal, anilist=ani, annict=annict)
    stats["动画：Annict作品"] = len(works.rows)
    stats["动画：Annict的MAL ID已校正"] = corrected

    # 1b. MAL 把几部作品记成一个条目（分成几集）的：按 Annict（Annict 上没有的按 AniList）拆开，每一部是一部作品，
    # MAL 条目按集数依次分给它们。arm 没有收录的作品在这里补上，AniList、Bangumi、TMDB 条目也直接指定，免得之后被当成另一部作品或对到别处。
    # 标着 "mal": true 的那一部拥有 MAL 条目本身（编号为 mal-anime:…），映射里还没有它时用这个编号建立
    for mal, parts in CORRECTIONS["split"].items():
        split = []
        for part in parts:
            annict, ani = part.get("annict"), part.get("anilist")
            bangumi, tmdb = part.get("bangumi"), part.get("tmdb")
            index = works.find("annict", annict) if annict else None
            if index is None and ani:
                index = works.find("aniList", ani)
            if index is None:
                if part.get("mal"):
                    index = works.add(f"mal-anime:{mal}", mal=int(mal), anilist=ani, annict=annict)
                else:
                    key = f"aniList-anime:{ani}" if ani else f"annict-anime:{annict_node(annict)}"
                    index = works.add(key, anilist=ani, annict=annict)
            row = works.rows[index]
            if ani and row[2] is None:
                row[2] = ani
                works.owner[("aniList", str(ani))] = index
            if annict and row[3] is None:
                row[3] = annict
                works.owner[("annict", str(annict))] = index
            if bangumi:
                works.set_bangumi(index, bangumi)
            if tmdb and row[5] is None:
                row[5] = tmdb
                works.owner[("tmdb", tmdb)] = index
            # 标题用 AniList 上这部作品的（和详情页一致）；AniList 上没有时用校正文件里的原名
            media = anilist.get(row[2]) or {}
            titles = media.get("title") or {}
            native = titles.get("native") or part["title"]
            language = COUNTRY_LANGUAGE.get(media.get("countryOfOrigin"), "ja")
            split.append((index, part["episodes"], native, titles.get("romaji"), titles.get("english"), language))
        works.split[int(mal)] = split
    stats["动画：MAL条目拆成几部作品"] = len(works.split)

    # 2. 没有 Annict 作品的 MAL / AniList 作品：Special 并入正篇，其余单独成为作品
    folded = 0
    pending_specials = []
    for media in anilist.values():
        mal = media.get("idMal")
        if (mal and works.find("myAnimeList", mal) is not None) or works.find("aniList", media["id"]) is not None:
            continue
        if media.get("format") == "SPECIAL":
            parents = [edge["node"] for edge in (media.get("relations") or {}).get("edges", [])
                       if edge["relationType"] == "PARENT" and edge["node"]["type"] == "ANIME"]
            if len(parents) == 1:
                pending_specials.append((media, parents[0]))
                continue
        key = f"mal-anime:{mal}" if mal else f"aniList-anime:{media['id']}"
        works.add(key, mal=mal, anilist=media["id"])
    # Annict 把这些 Special 并在正篇的话里（Annict 上没有单独的作品）。2026-11-17 起它们单独成为作品，
    # MAL、AniList 上的记录照常同步，只是不写入 Annict（annictFolded）；同时记为正篇的特别篇（specials），
    # 资料库“与正篇合并显示”时放在正篇里。以前是正篇的附属条目（只显示、不同步）
    for media, parent in pending_specials:
        index = works.find("aniList", parent["id"])
        mal = media.get("idMal")
        child = works.add(f"mal-anime:{mal}" if mal else f"aniList-anime:{media['id']}", mal=mal, anilist=media["id"])
        if index is not None and works.rows[index][3] is not None and child != index:
            works.annict_folded.add(child)
            works.folded_parent[child] = index
            folded += 1
    stats["动画：Annict并在正篇里的特别篇（单独成为作品，不写入Annict）"] = folded

    # 2b. AniList 上没有的 MAL 动画（例如一些总集篇、网络短片）：从 anime-offline-database 补上，标题用于离线对应
    aod_format = {"TV": "TV", "MOVIE": "MOVIE", "OVA": "OVA", "ONA": "ONA", "SPECIAL": "SPECIAL"}
    mal_info = {}
    for entry in json.load(open(directory / "aod.json"))["data"]:
        mal = next((int(m.group(1)) for url in entry["sources"]
                    if (m := re.match(r"https://myanimelist\.net/anime/(\d+)$", url))), None)
        if not mal:
            continue
        mal_info[mal] = (aod_format.get(entry.get("type")), (entry.get("animeSeason") or {}).get("year"),
                         [entry["title"]] + (entry.get("synonyms") or []))
        if works.find("myAnimeList", mal) is None:
            works.add(f"mal-anime:{mal}", mal=mal)
    stats["动画：只在MAL上的作品"] = sum(1 for row in works.rows if row[1] and row[2] is None and row[3] is None)

    # 各作品的标题（AniList 的各语言标题与别名；AniList 上没有的用 anime-offline-database 的），用于离线对应
    entries = []
    for index, row in enumerate(works.rows):
        # Annict 并在正篇话里的特别篇不参加按标题对应：它和正篇同名，参加了正篇就对不上了（以前它们是正篇的附属条目）
        if index in works.folded_parent:
            continue
        media = anilist.get(row[2]) if row[2] else None
        if media:
            titles = [media["title"].get("native"), media["title"].get("romaji"), media["title"].get("english")] + (media.get("synonyms") or [])
            entries.append((index, [t for t in titles if t], year_of(media.get("startDate")), media.get("format")))
        elif row[1] in mal_info:
            mal_format, mal_year, titles = mal_info[row[1]]
            entries.append((index, titles, mal_year, mal_format))
    index_by_title = title_index(entries)
    titles_of = collections.defaultdict(set)
    work_year, work_format = {}, {}
    for work, titles, year, kind in entries:
        titles_of[work].update(title_key(title) for title in titles)
        work_year[work], work_format[work] = year, kind
    overrides = []

    # 3. Bangumi：bangumi-data 的 MAL 对应
    subjects, relations = read_bangumi(directory, {2})
    corrections = CORRECTIONS["anime"]
    data = json.load(open(directory / "bangumi-data.json"))
    by_work = collections.defaultdict(list)
    moved_bangumi = {}  # 改用按原名对应的 Bangumi 条目 → 改到的作品（这条 bangumi-data 的 TMDB 也跟着改）
    rejected = 0
    for item in data["items"]:
        sites = {site["site"]: site.get("id") for site in item.get("sites", [])}
        try:
            bangumi, mal = int(sites.get("bangumi") or 0), int(sites.get("mal") or 0)
        except ValueError:
            continue
        if str(bangumi) in corrections:
            continue  # 人工校正的条目稍后单独处理
        if not (bangumi and mal) or (index := works.find("myAnimeList", mal)) is None:
            continue
        # bangumi-data 常把 TV 版的 Bangumi 条目记到 MAL 的特别篇上（W〜ウィッシュ〜、地球へ…）。Annict 并在正篇话里的特别篇
        # 以前是正篇的附属条目，这些条目自然归正篇；它们单独成为作品后仍然这样：TV 版的条目归正篇，OVA 等才归特别篇
        if index in works.folded_parent and (subjects.get(bangumi) or {}).get("platform") == 1:
            index = works.folded_parent[index]
        # bangumi-data 是人工整理的，各平台对特别篇、剧场版、OVA 的分类又不一致，所以不按类型筛选；
        # 只有 Bangumi 的原名明确是另一部作品（唯一对上别的作品、却和这部的任何标题都不一样）时才改用按原名对应
        # （例如“虹ヶ咲 2期”被配到了 MAL 的“1期总集篇”）
        subject = subjects.get(bangumi) or {}
        by_title = match_title(index_by_title, [subject.get("name")], year_of(subject.get("date")),
                               BGM_ANIME_FORMATS.get(subject.get("platform")))
        # 用 bangumi-data 的人工对应作答案检验过：按原名对应约 99.7% 准确，但它和 bangumi-data 不一致时只有一半是 bangumi-data 错了。
        # 所以只在三个条件同时成立时改用：改用的作品有 MAL ID（AniList 把剧场版前后篇分开而 MAL 合在一起时不换）、
        # 开播年份与 Bangumi 完全相同、它的格式符合 Bangumi 的分类而 bangumi-data 配的那部不符合
        # 或者：bangumi-data 配的那部标题和原名差得很远（相似度不到 0.5），而同一年有标题完全相同的唯一作品
        primary = BGM_PRIMARY_FORMATS.get(subject.get("platform"), set())
        format_wrong = work_format.get(by_title) in primary and work_format.get(index) not in primary
        title_wrong = title_similarity(subject.get("name"), titles_of[index]) < 0.5
        if (by_title is not None and by_title != index and works.rows[by_title][1]
                and title_key(subject.get("name")) not in titles_of[index]
                and work_year.get(by_title) == year_of(subject.get("date"))
                and (format_wrong or title_wrong)):
            overrides.append((subject.get("name"), works.rows[index][1], works.rows[by_title][1]))
            index = by_title
            moved_bangumi[bangumi] = index
            rejected += 1
        by_work[index].append(bangumi)
    # TMDB：bangumi-data 也给出了 TMDB 的条目（“tv/123”“tv/123/season/2”“movie/123”）。
    # bangumi-data 的 MAL ID 偶尔记错，会把剧场版的 TMDB 带到 TV 版上：TV、TV_SHORT、ONA 只接受 TMDB 的剧集，
    # MOVIE 只接受 TMDB 的电影，OVA 与特别篇两种都可能
    def tmdb_kind_ok(row, tmdb):
        media = anilist.get(row[2]) if row[2] else None
        mal_format = media.get("format") if media else mal_info.get(row[1], (None,))[0]
        kind = tmdb.split("/")[0]
        if mal_format in ("TV", "TV_SHORT", "ONA"):
            return kind == "tv"
        if mal_format == "MOVIE":
            return kind == "movie"
        return True

    tmdb_count = tmdb_rejected = 0
    for item in data["items"]:
        sites = {site["site"]: site.get("id") for site in item.get("sites", [])}
        tmdb, mal = sites.get("tmdb"), sites.get("mal")
        if not tmdb or not mal or not re.match(r"^(tv/\d+(/season/\d+)?|movie/\d+)$", tmdb):
            continue
        try:
            index = works.find("myAnimeList", int(mal))
            # 上面因为 MAL ID 记错而改了对应的 Bangumi 条目，TMDB 也是这一部的（例如“虹ヶ咲 2期”的 TMDB 第 2 季
            # 不能留在 MAL 的“1期总集篇”上）
            index = moved_bangumi.get(int(sites.get("bangumi") or 0), index)
        except ValueError:
            continue
        # 同上：Annict 并在正篇话里的特别篇，TMDB 的剧集条目（不是第 0 季）属于正篇
        if index in works.folded_parent and tmdb.startswith("tv/") and not tmdb.endswith("/season/0"):
            index = works.folded_parent[index]
        if index is not None and works.rows[index][5] is None:
            if not tmdb_kind_ok(works.rows[index], tmdb):
                tmdb_rejected += 1
                continue
            works.rows[index][5] = tmdb
            tmdb_count += 1
    # Wikidata（CC0）上的 MAL 与 TMDB 对应：只用一个 TMDB 条目只对应一部 MAL 作品的（整个系列一个条目时不知道是哪一季）
    wikidata_count = 0
    wikidata_pairs = collections.defaultdict(set)
    for name, kind in (("wikidata-tmdb-tv.json", "tv"), ("wikidata-tmdb-movie.json", "movie")):
        path = directory / name
        if not path.exists():
            continue
        for binding in json.load(open(path))["results"]["bindings"]:
            try:
                wikidata_pairs[f"{kind}/{int(binding['x']['value'])}"].add(int(binding["mal"]["value"]))
            except (KeyError, ValueError):
                continue
    for tmdb, mals in wikidata_pairs.items():
        if len(mals) != 1:
            continue
        index = works.find("myAnimeList", next(iter(mals)))
        if index is not None and works.rows[index][5] is None and tmdb_kind_ok(works.rows[index], tmdb):
            works.rows[index][5] = tmdb
            wikidata_count += 1
    # bangumi-data 常把整个系列的 TMDB 条目配到几部 MAL 作品上（ななみちゃん 六个系列、涼宮ハルヒ 2006 与 2009、
    # 正篇和它的特别篇）。几部作品都写同一个 TMDB 条目会互相覆盖：只留一部写入（TV 优先、其次最早的），
    # 其余记为“在 TMDB 上没有单独的条目”，和第二季以后一样不写入、也不算找不到
    format_rank = {"TV": 0, "MOVIE": 0, "TV_SHORT": 1, "ONA": 2, "OVA": 3, "SPECIAL": 4}
    shared = collections.defaultdict(list)
    for index, row in enumerate(works.rows):
        if row[5]:
            parts = row[5].split("/")
            if len(parts) == 2 or parts[3] == "1":
                shared["/".join(parts[:2])].append(index)
    for tmdb, indexes in shared.items():
        if len(indexes) < 2:
            continue
        def rank(index):
            row = works.rows[index]
            media = anilist.get(row[2]) if row[2] else None
            fmt = media.get("format") if media else mal_info.get(row[1], (None,))[0]
            year = year_of(media.get("startDate")) if media else mal_info.get(row[1], (None, None))[1]
            return (format_rank.get(fmt, 5), year or 9999, row[1] or 10 ** 9)
        for index in sorted(indexes, key=rank)[1:]:
            works.tmdb_no_write.add(index)
    stats["动画：TMDB对应（bangumi-data）"] = tmdb_count
    stats["动画：共用TMDB条目、不写入TMDB的作品"] = len(works.tmdb_no_write)
    stats["动画：TMDB类型不符未采用"] = tmdb_rejected
    stats["动画：TMDB对应（Wikidata补充）"] = wikidata_count
    reassigned = 0
    for index, bangumis in by_work.items():
        mal_year = year_of((anilist_by_mal.get(works.rows[index][1]) or {}).get("startDate"))
        bangumis.sort(key=lambda b: (year_of((subjects.get(b) or {}).get("date")) != mal_year, b))
        for position, bangumi in enumerate(bangumis):
            # bangumi-data 把几个 Bangumi 条目配到同一部 MAL 作品时，第一个以外的先找同一年、标题完全相同的另一部 MAL 作品
            # （例如“進撃の巨人 The Final Season Part.2”在 MAL 上有单独的条目），找不到才作为附属条目
            if position > 0:
                subject = subjects.get(bangumi) or {}
                other = exact_year_match(index_by_title, subject.get("name"), year_of(subject.get("date")),
                                         BGM_ANIME_FORMATS.get(subject.get("platform")))
                if other is not None and other != index and works.rows[other][1] and works.rows[other][4] is None:
                    works.set_bangumi(other, bangumi)
                    reassigned += 1
                    continue
            works.set_bangumi(index, bangumi)
    stats["动画：bangumi-data多对一改到单独的MAL条目"] = reassigned
    # 人工校正
    for bangumi, mal in corrections.items():
        if mal is None:
            works.owner[("bangumi", str(bangumi))] = None  # 占位：不对应任何作品，也不再按原名对应
            continue
        index = works.find("myAnimeList", mal)
        if index is not None:
            works.set_bangumi(index, int(bangumi))
    stats["动画：人工校正"] = len(corrections)
    stats["动画：bangumi-data对应"] = sum(len(v) for v in by_work.values())
    stats["动画：bangumi-data改用原名对应"] = rejected
    for name, before, after in overrides:
        print(f"  改用：{name}（bangumi-data MAL {before} → MAL {after}）")

    # 4. 其余 Bangumi 条目按原名、年份、类型离线对应
    index_by_title = title_index(entries)
    matched = 0
    for bangumi, subject in subjects.items():
        if ("bangumi", str(bangumi)) in works.owner:
            continue
        index = match_title(index_by_title, [subject["name"]], year_of(subject.get("date")), BGM_ANIME_FORMATS.get(subject.get("platform")))
        if index is not None:
            works.set_bangumi(index, bangumi)
            matched += 1
    stats["动画：Bangumi按原名对应"] = matched

    # 不再把对不上的 Bangumi OVA 并入正篇：用 Wikidata 检验，这样并入的有一半其实在 MAL 上有单独的条目（例如 OAD），
    # 并入会把它的记录算到正篇上。对不上的留给手动匹配和后台校准
    stats["动画：Bangumi动画条目总数"] = len(subjects)
    stats["动画：Bangumi已对应"] = sum(1 for b in subjects if ("bangumi", str(b)) in works.owner)
    # 系列：AniList 的续作、前作关系连起来的动画（各季、续篇剧场版），搜索页把它们叠在一起
    parent = {}
    anilist_next = collections.defaultdict(set)  # AniList 续作、前作关系相连的作品（不经过 Bangumi 检查）

    def find(x):
        while parent.get(x, x) != x:
            parent[x] = parent.get(parent[x], parent[x])
            x = parent[x]
        return x

    for media in anilist.values():
        a = works.find("aniList", media["id"])
        if a is None or media.get("format") == "MUSIC":
            continue
        for edge in (media.get("relations") or {}).get("edges", []):
            node = edge["node"]
            # 只按续作、前作合并（见 SERIES_RELATIONS）
            if edge["relationType"] not in SERIES_RELATIONS or node.get("type") != "ANIME" or node.get("format") == "MUSIC":
                continue
            b = works.find("aniList", node["id"])
            if b is None and node.get("idMal"):
                b = works.find("myAnimeList", node["idMal"])
            if b is None or b == a:
                continue
            anilist_next[a].add(b)
            anilist_next[b].add(a)
            ba, bb = works.rows[a][4], works.rows[b][4]
            if ba in subjects and bb in subjects and not any(
                kind in BANGUMI_SERIES_RELATIONS and other == y
                for x, y in ((ba, bb), (bb, ba)) for kind, other in relations.get(x, [])
            ):
                continue
            ra, rb = find(a), find(b)
            if ra != rb:
                parent[max(ra, rb)] = min(ra, rb)
    # AniList 在两季之间插了一部 OVA（向山进发：第二季 → おもいでプレゼント → 第三季），Bangumi 却把 OVA 记成第二季的番外篇、
    # 第二季直接续到第三季：上面 OVA → 第三季这条边会被 Bangumi 否掉，两季就断开了。所以 Bangumi 记着前传、续集的两部作品，
    # 在 AniList 上隔着最多一部作品相连时也算同一系列
    bridged = 0
    for a, row in enumerate(works.rows):
        ba = row[4]
        if ba not in subjects or a not in anilist_next:
            continue
        near = set(anilist_next[a])
        for x in anilist_next[a]:
            near |= anilist_next[x]
        for kind, other in relations.get(ba, []):
            if kind not in (2, 3):
                continue
            b = works.owner.get(("bangumi", str(other)))
            if b is None or b == a or b not in near:
                continue
            ra, rb = find(a), find(b)
            if ra != rb:
                parent[max(ra, rb)] = min(ra, rb)
                bridged += 1
    stats["动画：系列（Bangumi前传续集补连）"] = bridged
    members = collections.defaultdict(list)
    for index in set(parent) | set(parent.values()):
        members[find(index)].append(index)
    for root, group in members.items():
        if len(group) >= 2:
            for index in group:
                works.series[index] = min(group)
    stats["动画：系列"] = sum(1 for group in members.values() if len(group) >= 2)

    infer_specials(works, anilist, subjects, relations, read_mal_relations(directory), read_aod_media(directory, anilist), stats)
    return works


# MARK: 特别篇属于哪部正篇

SPECIAL_FORMATS = {"SPECIAL", "OVA"}
PARENT_FORMATS = {"TV", "TV_SHORT", "ONA", "MOVIE"}
MAIN_SEASON_FORMATS = {"TV", "TV_SHORT", "ONA"}
MAL_PARENT_RELATIONS = {"parent_story", "full_story"}


def read_mal_relations(directory):
    """Tools/抓取MAL相关作品.py 抓下来的 MAL 相关作品：MAL ID → [(关系, [MAL ID…])]。没有抓过时为空。"""
    path = directory / "mal-relations.jsonl"
    result = {}
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            item = json.loads(line)
            if item.get("relations"):
                result[item["mal"]] = [(entry["relation"], entry["mal"]) for entry in item["relations"]]
    return result


AOD_SEASON_MONTH = {"WINTER": 1, "SPRING": 4, "SUMMER": 7, "FALL": 10}


def read_aod_media(directory, anilist):
    """AniList 上没有的 MAL 作品（映射里只有 MAL 条目的）：用 anime-offline-database 的类型、集数、季度和标题，
    写成和 AniList 一样的结构，特别篇判定时当作 AniList 的数据用（没有 AniList 的关系）。"""
    known = {media.get("idMal") for media in anilist.values() if media.get("idMal")}
    result = {}
    for entry in json.load(open(directory / "aod.json"))["data"]:
        mal = next((int(m.group(1)) for url in entry["sources"]
                    if (m := re.match(r"https://myanimelist\.net/anime/(\d+)$", url))), None)
        if not mal or mal in known:
            continue
        season = entry.get("animeSeason") or {}
        start = {"year": season.get("year"), "month": AOD_SEASON_MONTH.get(season.get("season"))} if season.get("year") else {}
        result[mal] = {"id": None, "idMal": mal, "format": entry.get("type"), "episodes": entry.get("episodes") or None,
                       "startDate": start, "title": {"native": entry["title"], "romaji": entry["title"]},
                       "relations": {"edges": []}, "fromAOD": True}
    return result


def date_of(value):
    """AniList 的 startDate → (年, 月, 日)，不知道的月、日按最晚算（宁可算晚）。"""
    if not value or not value.get("year"):
        return None
    return datetime.date(value["year"], value.get("month") or 12, min(value.get("day") or 28, 28))


def infer_specials(works, anilist, subjects, relations, mal_relations, aod_media, stats):
    """特别篇（AniList 格式 SPECIAL、OVA，或 3 集以下的 ONA）属于哪部正篇。资料库可以选择像 Bangumi、TMDB 一样
    把特别篇放在正篇里显示，放错了反而打乱资料库，所以宁可不放：

    先排除本身就是一部独立作品的：4 集以上的 OVA、ONA（自成一季的 OVA 系列），和其他 OVA 有续作、前作关系的，
    TMDB 上单独成为电影或剧集的（TMDB 都不并，例如ルパン三世每年的 TV 特别篇）。

    然后看四个独立来源各自说它属于哪部作品：AniList（PARENT，以及正篇那边的 SIDE_STORY、SUMMARY）、Bangumi
    （主线故事，以及正篇那边的番外篇、总集篇）、MAL（parent_story、full_story）、TMDB（放在某部剧的第 0 季里）。
    Annict 并在正篇话里的特别篇直接采用 Annict 的划分。AniList 上没有的（只有 MAL 条目的）用 anime-offline-database 的
    类型、集数和季度，来源是 Bangumi、MAL、TMDB；自成系列的 OVA 按 MAL 的前作、续作判断。
    - 标题也算一个来源，但只能给上面的来源已经指出的作品加分：特别篇的某个标题以正篇的某个标题开头（规范化后，
      正篇标题至少 3 个字符），例如“Bocchi the Rock!: Gotou Futari no Onee-chan…”和“Bocchi the Rock!”。
      只在 MAL 上的特别篇常常只有 MAL 一个来源，加上标题才够两个；
    - 至少两个来源说的是同一个系列（AniList 续作关系连起来的各季），而且没有别的系列也有两个来源，才采用；
    - 同一部作品有两个来源时就是它；来源说的是同一系列的不同季时，按播出日期选：开播前半年内的算即将开播的那一季，
      其余算已经开播的最近一季；
    - 特别篇比正篇晚 6 年以上、而正篇早已播完（集数已知）、系列里也没有更晚的季时，多半是系列的新作而不是特别篇，不采用。
    """
    ani_row = {row[2]: index for index, row in enumerate(works.rows) if row[2]}
    mal_row = {row[1]: index for index, row in enumerate(works.rows) if row[1]}
    bgm_row = {}
    for index, row in enumerate(works.rows):
        if row[4]:
            bgm_row[row[4]] = index
    for platform, value, index in works.attached:
        if platform == "bangumi":
            bgm_row.setdefault(int(value), index)
    tmdb_show = collections.defaultdict(list)  # “tv/123” → 这部剧各季（第 1 季以后）的作品
    for index, row in enumerate(works.rows):
        if row[5] and str(row[5]).startswith("tv/"):
            parts = str(row[5]).split("/")
            if len(parts) == 2 or (len(parts) == 4 and parts[3] != "0"):
                tmdb_show["/".join(parts[:2])].append(index)

    def media_of(index):
        row = works.rows[index]
        if row[2]:
            return anilist.get(row[2])
        return aod_media.get(row[1]) if row[1] else None

    def fmt(index):
        media = media_of(index)
        return media.get("format") if media else None

    def start(index):
        media = media_of(index)
        return date_of(media.get("startDate")) if media else None

    def cluster(index):
        return works.series.get(index, index)

    def title_keys(index):
        titles = (media_of(index) or {}).get("title") or {}
        keys = set()
        for value in (titles.get("native"), titles.get("romaji"), titles.get("english")):
            key = re.sub(r"[\W_]+", "", unicodedata.normalize("NFKC", value or "").lower())
            if len(key) >= 3:
                keys.add(key)
        return keys

    def title_continues(child, parent):
        children = title_keys(child)
        return any(key.startswith(prefix) and key != prefix for key in children for prefix in title_keys(parent))

    cluster_members = collections.defaultdict(list)
    for index, root in works.series.items():
        cluster_members[root].append(index)

    # 正篇那边记着的关系（AniList 的 SIDE_STORY、SUMMARY，Bangumi 的番外篇、总集篇）反过来查
    ani_reverse = collections.defaultdict(set)
    for media in anilist.values():
        parent = ani_row.get(media["id"])
        if parent is None or media.get("format") not in PARENT_FORMATS:
            continue
        for edge in (media.get("relations") or {}).get("edges", []):
            if edge["relationType"] in ("SIDE_STORY", "SUMMARY") and edge["node"]["type"] == "ANIME":
                child = ani_row.get(edge["node"]["id"])
                if child is not None:
                    ani_reverse[child].add(parent)
    bgm_reverse = collections.defaultdict(set)
    for subject, items in relations.items():
        parent = bgm_row.get(subject)
        if parent is None:
            continue
        for kind, other in items:
            if kind in (BGM_ANIME_SUMMARY, BGM_ANIME_SIDE_STORY) and other in bgm_row:
                bgm_reverse[bgm_row[other]].add(parent)

    def ids_of(index):
        row = works.rows[index]
        ids = {name: str(row[column]) for name, column in (("myAnimeList", 1), ("aniList", 2), ("annict", 3), ("bangumi", 4)) if row[column]}
        if len(row) > 5 and row[5]:
            ids["tmdb"] = str(row[5])
        return ids

    def describe(index):
        media = media_of(index) or {}
        titles = media.get("title") or {}
        when = media.get("startDate") or {}
        return {"key": works.rows[index][0] or (f"mal-anime:{works.rows[index][1]}" if works.rows[index][1] else f"aniList-anime:{works.rows[index][2]}"),
                "ids": ids_of(index), "title": titles.get("native") or titles.get("romaji"), "romaji": titles.get("romaji"),
                "format": media.get("format"), "episodes": media.get("episodes"),
                "date": "-".join(str(when[part]).zfill(2) for part in ("year", "month", "day") if when.get(part)) or None}

    def review(child, decision, reason, votes=None, tmdb_votes=()):
        candidates = []
        for index in sorted(set(votes or {}) | set(tmdb_votes), key=lambda index: start(index) or datetime.date.min):
            sources = sorted((votes or {}).get(index, set()) | ({"TMDB"} if index in tmdb_votes else set()))
            candidates.append({**describe(index), "sources": sources})
        works.specials_review.append({**describe(child), "auto": describe(decision)["key"] if decision is not None else None,
                                      "reason": reason, "candidates": candidates})

    counts = collections.Counter()
    for child, row in enumerate(works.rows):
        media = media_of(child)
        if child in works.folded_parent:
            works.specials[child] = works.folded_parent[child]
            counts["Annict并在正篇里"] += 1
            review(child, works.folded_parent[child], "Annict并在正篇里", {works.folded_parent[child]: {"Annict"}})
            continue
        if not media:
            continue
        form, episodes = media.get("format"), media.get("episodes")
        if not (form in SPECIAL_FORMATS or (form == "ONA" and (episodes or 99) <= 3)):
            continue
        counts["候选"] += 1
        edges = (media.get("relations") or {}).get("edges", [])
        if form in ("OVA", "ONA") and (episodes or 0) >= 4:
            counts["排除：4集以上的OVA系列"] += 1
            continue
        if any(edge["relationType"] in SERIES_RELATIONS and edge["node"].get("format") in ("OVA", "ONA") for edge in edges):
            counts["排除：自成系列的OVA"] += 1
            continue
        if media.get("fromAOD") and any(relation in ("prequel", "sequel") and fmt(mal_row[mal]) in ("OVA", "ONA")
                                        for relation, ids in mal_relations.get(row[1], ()) for mal in ids if mal in mal_row):
            counts["排除：自成系列的OVA"] += 1
            continue
        tmdb = str(row[5] or "")
        if tmdb.startswith("movie/") or (tmdb.startswith("tv/") and "/season/" not in tmdb):
            counts["排除：TMDB上单独成为作品"] += 1
            continue

        votes = collections.defaultdict(set)  # 作品下标 → 来源
        for edge in edges:
            if edge["relationType"] == "PARENT" and edge["node"]["type"] == "ANIME" and edge["node"]["id"] in ani_row:
                votes[ani_row[edge["node"]["id"]]].add("AniList")
        for parent in ani_reverse.get(child, ()):
            votes[parent].add("AniList")
        if row[4] in relations:
            for kind, other in relations[row[4]]:
                if kind == BGM_ANIME_MAIN_STORY and other in bgm_row:
                    votes[bgm_row[other]].add("Bangumi")
        for parent in bgm_reverse.get(child, ()):
            votes[parent].add("Bangumi")
        for relation, ids in mal_relations.get(row[1], ()):
            if relation in MAL_PARENT_RELATIONS:
                for mal in ids:
                    if mal in mal_row:
                        votes[mal_row[mal]].add("MAL")
        # 标题：只给已经被指出的作品加分，不单独决定
        for index in list(votes):
            if title_continues(child, index):
                votes[index].add("标题")
        tmdb_votes = set()
        if "/season/0" in tmdb:
            tmdb_votes = set(tmdb_show.get("/".join(tmdb.split("/")[:2]), ()))
        votes = {index: sources for index, sources in votes.items() if index != child and fmt(index) in PARENT_FORMATS}
        tmdb_votes = {index for index in tmdb_votes if index != child and fmt(index) in PARENT_FORMATS}
        # 系列 → 来源
        by_cluster = collections.defaultdict(set)
        for index, sources in votes.items():
            by_cluster[cluster(index)] |= sources
        for index in tmdb_votes:
            by_cluster[cluster(index)].add("TMDB")
        solid = [root for root, sources in by_cluster.items() if len(sources) >= 2]
        if not by_cluster:
            counts["没有来源"] += 1
            continue
        if len(solid) != 1:
            reason = "来源不一致或只有一个来源" if not solid else "两个系列都有两个来源"
            counts[reason] += 1
            review(child, None, reason, votes, tmdb_votes)
            continue
        root = solid[0]
        members = set(cluster_members.get(root, [])) | {root}
        strong = [index for index, sources in votes.items() if cluster(index) == root and len(sources | ({"TMDB"} if index in tmdb_votes else set())) >= 2]
        if len(strong) == 1:
            parent = strong[0]
            counts["采用：同一部作品有两个来源"] += 1
            decided = "同一部作品有两个来源"
        else:
            # 同一系列的不同季：按播出日期选
            when = date_of(media.get("startDate"))
            seasons = sorted((start(index), index) for index in members if fmt(index) in MAIN_SEASON_FORMATS and start(index))
            if not when or not seasons:
                counts["来源不一致或只有一个来源"] += 1
                review(child, None, "来源不一致或只有一个来源", votes, tmdb_votes)
                continue
            parent = seasons[0][1]
            for began, index in seasons:
                if began <= when + datetime.timedelta(days=183):
                    parent = index
            counts["采用：同一系列按播出日期选季"] += 1
            decided = "同一系列按播出日期选季"
        when, began = date_of(media.get("startDate")), start(parent)
        later = any(start(index) and began and start(index) > began for index in members if fmt(index) in MAIN_SEASON_FORMATS)
        parent_episodes = (media_of(parent) or {}).get("episodes")
        if when and began and parent_episodes and not later and when > began + datetime.timedelta(days=365 * 6 + parent_episodes * 7):
            counts["排除：比正篇晚很多年"] += 1
            review(child, None, "比正篇晚很多年", votes, tmdb_votes)
            continue
        works.specials[child] = parent
        review(child, parent, decided, votes, tmdb_votes)
    for name, value in sorted(counts.items()):
        stats[f"动画：特别篇 {name}"] = value
    stats["动画：特别篇 放在正篇里"] = len(works.specials)


# MARK: 漫画与轻小说

def build_manga(directory, stats):
    works = Works("manga")
    by_id = {media["id"]: media for media in read_jsonl(directory / "anilist-manga.jsonl")}
    resolve_duplicate_mal(by_id, {}, stats, "漫画")  # 没有 MAL 漫画的标题数据：重复的都不算对应到 MAL
    # AniList 没记 MAL ID 的漫画、轻小说：在 MAL 上按原名、年份、类型严格对上的结果（`anilist-mal-fill.json`，可选）
    if (directory / "anilist-mal-fill.json").exists():
        fill_missing_mal(by_id, json.load(open(directory / "anilist-mal-fill.json")), stats, "漫画")
    anilist = list(by_id.values())
    for media in anilist:
        mal = media.get("idMal")
        works.add(f"mal-manga:{mal}" if mal else f"aniList-manga:{media['id']}", mal=mal, anilist=media["id"])
    stats["漫画：作品"] = len(works.rows)

    subjects, relations = read_bangumi(directory, {1})
    series_of = collections.defaultdict(set)
    for subject_id, items in relations.items():
        for relation_type, related in items:
            if relation_type == BGM_BOOK_VOLUME:
                series_of[related].add(subject_id)
    # 一本单行本属于好几个系列（合订本、新装版等）时不知道该并入哪个，不并入
    volume_of = {volume: next(iter(series)) for volume, series in series_of.items() if len(series) == 1}
    stats["漫画：属于多个系列、未并入的单行本"] = sum(len(series) > 1 for series in series_of.values())

    entries = []
    for media in anilist:
        index = works.index[f"mal-manga:{media['idMal']}" if media.get("idMal") else f"aniList-manga:{media['id']}"]
        titles = [media["title"].get("native"), media["title"].get("romaji"), media["title"].get("english")] + (media.get("synonyms") or [])
        entries.append((index, [t for t in titles if t], year_of(media.get("startDate")), media.get("format")))
    index_by_title = title_index(entries)

    matched = 0
    for bangumi, subject in subjects.items():
        if bangumi in volume_of or subject.get("platform") not in BGM_BOOK_FORMATS:
            continue
        index = match_title(index_by_title, [subject["name"]], year_of(subject.get("date")), BGM_BOOK_FORMATS[subject["platform"]], later=3)
        if index is not None:
            works.set_bangumi(index, bangumi)
            matched += 1
    stats["漫画：Bangumi系列按原名对应"] = matched

    # 单行本：Bangumi 把有些续篇算作系列的一卷（攻殻機動隊2、失踪日記2），MAL 上却是单独的作品。
    # 先找标题完全相同、年份相符、还没有 Bangumi 主条目的另一部作品；找不到才并入系列
    volumes = separate = 0
    for volume, series in volume_of.items():
        index = works.owner.get(("bangumi", str(series)))
        if index is None or ("bangumi", str(volume)) in works.owner:
            continue
        subject = subjects.get(volume) or {}
        other = match_title(index_by_title, [subject.get("name")], year_of(subject.get("date")),
                            BGM_BOOK_FORMATS.get(subject.get("platform")), later=3)
        if (other is not None and other != index and works.rows[other][1] and works.rows[other][4] is None
                and title_key(subject.get("name")) != title_key((subjects.get(series) or {}).get("name"))):
            works.set_bangumi(other, volume)
            separate += 1
        elif works.attach("bangumi", volume, index):
            volumes += 1
    stats["漫画：并入系列的Bangumi单行本"] = volumes
    stats["漫画：在MAL上是单独作品的Bangumi单行本"] = separate

    # 系列：和动画一样只按 AniList 的续作、前作连起来（第二部、新约、第 2 部），搜索页把它们叠在一起。
    # 漫画只连漫画、轻小说只连轻小说（改编不是续作，App 里也是两种类型）
    def family(format):
        return "novel" if format == "NOVEL" else "manga"

    parent = {}

    def find(x):
        while parent.get(x, x) != x:
            parent[x] = parent.get(parent[x], parent[x])
            x = parent[x]
        return x

    for media in anilist:
        a = works.find("aniList", media["id"])
        if a is None:
            continue
        for edge in (media.get("relations") or {}).get("edges", []):
            node = edge["node"]
            if (edge["relationType"] not in SERIES_RELATIONS or node.get("type") != "MANGA"
                    or family(node.get("format")) != family(media.get("format"))):
                continue
            b = works.find("aniList", node["id"])
            if b is None and node.get("idMal"):
                b = works.find("myAnimeList", node["idMal"])
            if b is None or b == a:
                continue
            ra, rb = find(a), find(b)
            if ra != rb:
                parent[max(ra, rb)] = min(ra, rb)
    members = collections.defaultdict(list)
    for index in set(parent) | set(parent.values()):
        members[find(index)].append(index)
    for group in members.values():
        if len(group) >= 2:
            for index in group:
                works.series[index] = min(group)
    stats["漫画：系列"] = sum(1 for group in members.values() if len(group) >= 2)

    # Bangumi 的系列条目对不上任何作品时（“ブギーポップ シリーズ”：AniList 没有整个系列的条目，而是每卷一部作品），
    # 它的单行本在上面都被跳过。按书名把各卷对应到 AniList 上同名的那一卷，只认同一个系列（或同一部作品）里的作品，
    # 免得同名的别的书混进来；系列条目本身作为第一卷所在作品的附属条目
    def root(index):
        return works.series.get(index, index)

    volumes_of = collections.defaultdict(list)
    for volume, series in volume_of.items():
        volumes_of[series].append(volume)
    by_series = by_volume = 0
    for series, volumes in volumes_of.items():
        if ("bangumi", str(series)) in works.owner:
            continue
        found = []
        for volume in volumes:
            if ("bangumi", str(volume)) in works.owner:
                continue
            subject = subjects.get(volume) or {}
            index = match_title(index_by_title, [subject.get("name")], year_of(subject.get("date")),
                                BGM_BOOK_FORMATS.get(subject.get("platform")), later=3)
            if index is not None and works.rows[index][4] is None:
                found.append((subject.get("date") or "9999", volume, index))
        roots = {root(index) for _, _, index in found}
        if len(roots) != 1:
            continue
        found.sort()
        for _, volume, index in found:
            if works.rows[index][4] is None:
                works.set_bangumi(index, volume)
                by_volume += 1
        works.attach("bangumi", series, found[0][2])
        by_series += 1
    stats["漫画：系列条目对不上、按单行本对应的Bangumi系列"] = by_series
    stats["漫画：按书名对应的Bangumi单行本"] = by_volume
    return works


# MARK: 视觉小说

def build_visual_novels(directory, stats):
    """视觉小说以 VNDB 为准。返回 (主条目, 共用条目的归属, 补充的对应)：
    - 主条目：一部 VNDB 作品在 Bangumi 上有多个条目（不同发行版本）时，推送用哪一个；
    - 共用条目的归属：VNDB 把原版和重制版等分成两部、Bangumi 只有一个条目时，只有一部作品写入这个条目
      （VNDB 编号小的，通常是原版），否则两部作品会互相覆盖；
    - 补充的对应：对应文件里没有 Bangumi 条目、Wikidata 记着唯一一个条目且没有被别的作品用到的。"""
    connector = json.load(open(VN_CONNECTOR))
    groups = collections.defaultdict(list)
    for entry in connector["entries"]:
        if entry.get("vndb") and str(entry.get("bangumi", "")).isdigit():
            bangumi = int(entry["bangumi"])
            if bangumi not in groups[entry["vndb"].lower()]:
                groups[entry["vndb"].lower()].append(bangumi)
    subjects, relations = read_bangumi(directory, {4})

    owners = collections.defaultdict(set)
    for vndb, bangumis in groups.items():
        for bangumi in bangumis:
            owners[bangumi].add(vndb)
    shared = {bangumi: min(vndbs, key=lambda v: int(v[1:]) if v[1:].isdigit() else 10 ** 9)
              for bangumi, vndbs in owners.items() if len(vndbs) > 1}

    extra = {}
    path = directory / "wikidata-vndb-bangumi.json"
    if path.exists():
        candidates = collections.defaultdict(set)
        for binding in json.load(open(path))["results"]["bindings"]:
            try:
                candidates[binding["a"]["value"].lower()].add(int(binding["b"]["value"]))
            except (KeyError, ValueError):
                continue
        used = collections.Counter(b for values in candidates.values() for b in values)
        for vndb, bangumis in candidates.items():
            if vndb in groups or len(bangumis) != 1:
                continue
            bangumi = next(iter(bangumis))
            if bangumi in owners or used[bangumi] > 1 or bangumi not in subjects:
                continue
            extra[vndb] = bangumi

    main = {}
    for vndb, bangumis in groups.items():
        # 别的作品拥有的共用条目不能当主条目
        own = [b for b in bangumis if shared.get(b, vndb) == vndb]
        if len(bangumis) < 2 and own == bangumis:
            continue
        if not own:
            main[vndb] = 0  # 0：这部作品在 Bangumi 上没有自己的条目，不推送
            continue
        members = set(own)
        # 被组内其他条目标为“主版本”的
        marked = {related for b in own for t, related in relations.get(b, ()) if t == BGM_GAME_MAIN_VERSION and related in members}
        candidates = sorted(marked or members, key=lambda b: ((subjects.get(b) or {}).get("date") or "9999", b))
        main[vndb] = candidates[0]
    stats["视觉小说：有多个Bangumi条目的作品"] = sum(1 for v in main.values() if v)
    stats["视觉小说：被多部作品共用的Bangumi条目"] = len(shared)
    stats["视觉小说：从Wikidata补充的对应"] = len(extra)
    return main, shared, extra


COUNTRY_LANGUAGE = {"KR": "ko", "CN": "zh-Hans", "TW": "zh-Hant", "HK": "zh-Hant"}


def original_languages(path):
    """语言 → MAL ID 列表，只列出原名不是日文的作品。"""
    languages = collections.defaultdict(set)
    for media in read_jsonl(path):
        language = COUNTRY_LANGUAGE.get(media.get("countryOfOrigin"))
        if language and media.get("idMal"):
            languages[language].add(media["idMal"])
    return {language: sorted(ids) for language, ids in sorted(languages.items())}


def chinese_titles(directory, document):
    """各作品 Bangumi 主条目的简体中文名：{"anime": {Bangumi ID: 中文名}, "manga": {…}}。
    资料库显示中文副标题时直接查这里，不必逐部向 Bangumi 请求。没有中文名或中文名和原名相同的不写入。"""
    wanted = {group: {row[4] for row in document[group]["works"] if row[4] is not None} for group in ("anime", "manga")}
    titles = {"anime": {}, "manga": {}}
    for subject in read_jsonl(directory / "bgm" / "subject.jsonlines"):
        name_cn = (subject.get("name_cn") or "").strip()
        if not name_cn or name_cn == (subject.get("name") or "").strip():
            continue
        for group, ids in wanted.items():
            if subject["id"] in ids:
                titles[group][str(subject["id"])] = name_cn
    return {group: dict(sorted(values.items(), key=lambda item: int(item[0]))) for group, values in titles.items()}


def stamp_version(document):
    """版本是“构建日期-内容摘要”：同一天重新生成、内容不变时版本也不变。App 按日期比较新旧，
    按整个版本判断是不是同一份。version 放在最前面，App 只读文件开头就能知道内置映射的版本。"""
    rest = {key: value for key, value in document.items() if key != "version"}
    digest = hashlib.sha256(json.dumps(rest, ensure_ascii=False, separators=(",", ":")).encode()).hexdigest()[:12]
    return {"version": f"{datetime.date.today():%Y%m%d}-{digest}", **rest}


def add_chinese_titles(directory):
    """只给现有的映射文件补上（或更新）中文名，作品对应关系不变。"""
    document = json.loads(OUTPUT.read_text(encoding="utf-8"))
    document["chineseTitles"] = chinese_titles(directory, document)
    document = stamp_version(document)
    OUTPUT.write_text(json.dumps(document, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    counts = "，".join(f"{group} {len(values)}" for group, values in document["chineseTitles"].items())
    print(f"中文名：{counts}；写入 {OUTPUT.relative_to(ROOT)}（{OUTPUT.stat().st_size // 1024} KB）")


def build(directory):
    stats = {}
    anime = build_anime(directory, stats)
    manga = build_manga(directory, stats)
    visual_novels, visual_novel_shared, visual_novel_extra = build_visual_novels(directory, stats)
    document = {
        "version": datetime.date.today().isoformat(),
        "anime": anime.json(),
        # 漫画只写入有 Bangumi 条目的作品：MAL 与 AniList 之间 App 会按 MAL ID 向 AniList 精确查询，不必预装 14 万条
        "manga": manga.json(keep=lambda row: row[4] is not None),
        # 原名不是日文的作品（AniList 的出品国家）：MAL 的 ja 字段放的是原名，中国、韩国作品其实是中文、韩文，App 按这里改正语言
        "originalLanguage": {"anime": original_languages(directory / "anilist-anime.jsonl"),
                             "manga": original_languages(directory / "anilist-manga.jsonl")},
        "visualNovels": visual_novels,
        "visualNovelSharedBangumi": {str(k): v for k, v in visual_novel_shared.items()},
        "visualNovelExtraBangumi": visual_novel_extra,
    }
    OUTPUT.write_text(json.dumps(document, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    # 特别篇判定的明细（自动采用的和没采用的），deploy-workmap.sh 一起上传给后台审核；不进映射，也不进仓库
    (directory / "work-map-specials.json").write_text(
        json.dumps({"version": document["version"], "items": anime.specials_review}, ensure_ascii=False), encoding="utf-8")
    for name, value in stats.items():
        print(f"{name}：{value}")
    print(f"写入 {OUTPUT.relative_to(ROOT)}（{OUTPUT.stat().st_size // 1024} KB）")
    add_chinese_titles(directory)


if __name__ == "__main__":
    commands = {"download": download, "refresh": refresh, "build": build, "chinese": add_chinese_titles}
    if len(sys.argv) < 3 or sys.argv[1] not in commands or (sys.argv[1] == "build") != (len(sys.argv) == 4):
        print(__doc__)
        sys.exit(64)
    if sys.argv[1] == "build":
        # 校正只来自服务器的修改记录，没有就不生成（免得生成出没有校正的映射）
        CORRECTIONS.update(load_corrections(sys.argv[3]))
    commands[sys.argv[1]](pathlib.Path(sys.argv[2]).resolve())
