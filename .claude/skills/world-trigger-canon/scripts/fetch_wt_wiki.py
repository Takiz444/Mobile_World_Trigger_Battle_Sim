"""Fetch manga-canon pages from the World Trigger Fandom wiki as clean HTML.

Usage: python3 -I fetch_wt_wiki.py OUT_DIR
Writes OUT_DIR/html/<slug>.html and OUT_DIR/manifest.json (title, pageid, revid, url, categories).
Content is CC BY-SA 3.0 (https://www.fandom.com/licensing); attribution travels in the manifest.
"""
import json, re, sys, time, html, urllib.parse, urllib.request
from pathlib import Path

API = "https://worldtrigger.fandom.com/api.php"
WIKI = "https://worldtrigger.fandom.com/wiki/"
UA = {"User-Agent": "TrionTacticsCanonSkill/0.1 (personal fan research; 1 req/0.5s)"}
CATEGORIES = [
    "Chapters", "Volumes", "Plot", "Characters", "Subpages", "Relationships", "Triggers",
    "Abilities", "Locations", "Squads", "Neighborhood", "Organization", "Events", "Universe",
    "Introduction Arc", "Black Trigger Capture Arc", "Large-Scale Invasion Arc",
    "Border Enlistment Arc", "B-Rank Wars Arc", "Galopoula Blitz", "Fugitive Arc",
    "Away Mission Test Arc", "Expedition Selection Exam Arc",
]
EXCLUDE_CATS = {"Videos", "Openings", "Endings", "Real-life", "Blog posts", "Redirect Page", "Disambiguations"}
ANIME_ORIGINAL = {"Fugitive Arc", "Ergates"}  # anime-only arc (Xeno/Lilith/Giev/Charon); not manga canon


def excluded(cats, seeds):
    """Why a page is not manga canon, or None. Episode pages carry Anime without Manga."""
    if EXCLUDE_CATS & set(cats):
        return "meta category"
    if ANIME_ORIGINAL & (set(cats) | set(seeds)):
        return "anime-original (Fugitive Arc)"
    if "Anime" in cats and "Manga" not in cats and "Characters" not in seeds:
        return "anime episode/meta"
    return None
DROP = re.compile(r'<(script|style|figure|noscript)\b.*?</\1>|<img\b[^>]*>|<div class="[^"]*(navbox|wikia-gallery|toc|mw-references-wrap-NO)[^"]*".*?</div>', re.S)


def api(**p):
    p["format"] = "json"
    for attempt in range(4):
        try:
            req = urllib.request.Request(API + "?" + urllib.parse.urlencode(p), headers=UA)
            return json.load(urllib.request.urlopen(req, timeout=30))
        except Exception as e:  # transient network/HTTP errors: back off and retry
            if attempt == 3:
                raise
            time.sleep(2 ** attempt * 2)


def members(cat):
    out, cont = [], {}
    while True:
        d = api(action="query", list="categorymembers", cmtitle="Category:" + cat,
                cmnamespace=0, cmlimit=500, **cont)
        out += [m["title"] for m in d["query"]["categorymembers"]]
        if "continue" not in d:
            return out
        cont = d["continue"]


def slug(t):
    return re.sub(r"[^A-Za-z0-9._-]+", "_", t).strip("_")[:120]


def main(out, refilter=False):
    out = Path(out); (out / "html").mkdir(parents=True, exist_ok=True)
    manifest, skipped, titles = [], [], {}
    if refilter:  # re-decide only prior skips; drop kept pages the new rule now excludes
        old = json.loads((out / "manifest.json").read_text())
        for p in old["pages"]:
            why = excluded(p["categories"], p["seed_categories"])
            if why:
                (out / p["file"]).unlink(missing_ok=True); skipped.append({"title": p["title"], "why": why})
            else:
                manifest.append(p)
        seeds = {}
        for c in CATEGORIES:
            for t in members(c):
                seeds.setdefault(t, []).append(c)
            time.sleep(0.5)
        titles = {s["title"]: seeds.get(s["title"], []) for s in old["skipped"]}
    else:
        for c in CATEGORIES:
            for t in members(c):
                titles.setdefault(t, []).append(c)
            time.sleep(0.5)
    print(f"candidates={len(titles)}", flush=True)
    for i, t in enumerate(sorted(titles)):
        d = api(action="parse", page=t, prop="text|categories|revid|displaytitle",
                disableeditsection=1, disabletoc=1, redirects=1)
        time.sleep(0.5)
        if "parse" not in d:
            skipped.append({"title": t, "why": d.get("error", {}).get("code", "noparse")}); continue
        p = d["parse"]
        cats = [c["*"].replace("_", " ") for c in p.get("categories", [])]
        why = excluded(cats, titles[t])
        if why:
            skipped.append({"title": t, "why": why}); continue
        body = DROP.sub("", p["text"]["*"])
        name = slug(p["title"])
        src = WIKI + urllib.parse.quote(p["title"].replace(" ", "_"))
        (out / "html" / f"{name}.html").write_text(
            f"<!doctype html><html><head><meta charset='utf-8'><title>{html.escape(p['title'])}</title></head>"
            f"<body><h1>{html.escape(p['title'])}</h1><p>Source: <a href='{src}'>{src}</a> (revision {p['revid']}, CC BY-SA 3.0)</p>"
            f"{body}</body></html>", encoding="utf-8")
        manifest.append({"title": p["title"], "pageid": p["pageid"], "revid": p["revid"], "url": src,
                         "file": f"html/{name}.html", "seed_categories": titles[t], "categories": cats})
        if i % 50 == 0:
            print(f"{i}/{len(titles)} {t}", flush=True)
    (out / "manifest.json").write_text(json.dumps(
        {"source": "https://worldtrigger.fandom.com", "license": "CC BY-SA 3.0 https://www.fandom.com/licensing",
         "fetched": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "pages": manifest, "skipped": skipped},
        indent=1), encoding="utf-8")
    print(f"DONE pages={len(manifest)} skipped={len(skipped)}", flush=True)


if __name__ == "__main__":
    main(sys.argv[1], refilter="--refilter" in sys.argv)
