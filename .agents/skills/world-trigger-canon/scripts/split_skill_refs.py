"""Turn Skill Seekers' single-file PDF output into per-article canon references.

Usage: python3 -I split_skill_refs.py SS_REFS_MD CORPUS_DIR SKILL_DIR SCRIPTS_DIR
- drops Skill Seekers' duplicated "### Code Examples" blocks (prose misdetected as code; the lines also stay in the prose)
- drops PDF page markers, NFKC-normalizes ligatures
- splits at each "Source: <wiki url> (rev N" line; the line before it is the article title
- writes SKILL_DIR/references/<part>/<title>.md, references/index.md, sources/manifest.json, scripts/*
"""
import json, re, shutil, sys, unicodedata
from pathlib import Path

ss_md, corpus, skill, scripts = map(Path, sys.argv[1:5])
order = json.loads((corpus / "book_order.json").read_text())
part_of = {o["title"]: o["part"] for o in order}
slug = lambda s: re.sub(r"[^A-Za-z0-9._-]+", "_", unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode()).strip("_")[:100]

lines, skip = [], False
for ln in unicodedata.normalize("NFKC", ss_md.read_text(encoding="utf-8")).splitlines():
    if ln.startswith("### Code Examples"):
        skip = True; continue
    if skip and (ln.startswith("**📄 Source: PDF Page") or ln.strip() == "---"):
        skip = False
    if skip or ln.startswith("**📄 Source: PDF Page") or ln.strip() == "---" or ln.startswith("# wt_canon") or ln.startswith("Part: "):
        continue
    if lines and lines[-1].endswith("fandom.com/wiki/") and lines[-1].startswith("Source: "):
        lines[-1] += ln.strip(); continue  # long URL wrapped right after /wiki/
    lines.append(ln)

# Title comes from the manifest via the URL (titles and URLs can wrap across PDF lines, so never trust "the line before").
by_url = {p["url"]: p for p in json.loads((corpus / "manifest.json").read_text())["pages"]}
SRC = re.compile(r"^Source: (https://worldtrigger\.fandom\.com/wiki/\S+)")
norm = lambda s: " ".join(s.split())


def resolve(url):
    if url in by_url:
        return by_url[url]
    cands = [u for u in by_url if u.startswith(url)]  # URL cut by a line wrap
    return by_url[cands[0]] if len(cands) == 1 else None


articles, cur, unresolved = [], None, []
for ln in lines:
    m = SRC.match(ln)
    page = resolve(m.group(1).rstrip(")")) if m else None
    if m and page is None:
        unresolved.append(m.group(1))
    if page:
        if cur:  # strip this article's title (1-3 wrapped lines) off the end of the previous body
            body = cur["body"]
            while body and not body[-1].strip():
                body.pop()
            for k in (1, 2, 3):
                if len(body) >= k and norm(" ".join(body[-k:])) == norm(page["title"]):
                    del body[-k:]; break
        cur = {"title": page["title"], "url": page["url"], "revid": page["revid"], "body": []}
        articles.append(cur)
    elif cur and not (m is None and ln.startswith("(rev ")):
        cur["body"].append(ln)

refs = skill / "references"
if refs.exists():
    shutil.rmtree(refs)
index, unmatched = {}, []
for a in articles:
    part = part_of.get(a["title"])
    if part is None:
        unmatched.append(a["title"]); part = "Unsorted"
    rel = Path(slug(part)) / f"{slug(a['title'])}.md"
    (refs / rel).parent.mkdir(parents=True, exist_ok=True)
    body = "\n".join(a["body"]).strip()
    (refs / rel).write_text(f"# {a['title']}\n\nSource: {a['url']} (revision {a['revid']}, CC BY-SA 3.0)\n\n{body}\n", encoding="utf-8")
    index.setdefault(part, []).append((a["title"], rel.as_posix()))

parts = [p for p in dict.fromkeys(o["part"] for o in order)] + (["Unsorted"] if unmatched else [])
out = ["# World Trigger canon — reference index", "", "One file per wiki article. Chapters are in manga order; everything else is alphabetical.", ""]
for p in parts:
    out += [f"## {p} ({len(index.get(p, []))})", ""] + [f"- [{t}]({r})" for t, r in index.get(p, [])] + [""]
(refs / "index.md").write_text("\n".join(out), encoding="utf-8")

(skill / "sources").mkdir(parents=True, exist_ok=True)
shutil.copyfile(corpus / "manifest.json", skill / "sources" / "manifest.json")
shutil.copyfile(corpus / "book_order.json", skill / "sources" / "book_order.json")
(skill / "scripts").mkdir(parents=True, exist_ok=True)
for name in ("fetch_wt_wiki.py", "build_wt_pdf.py", "split_skill_refs.py"):
    shutil.copyfile(scripts / name, skill / "scripts" / name)

expected = {o["title"] for o in order}
missing = sorted(expected - {a["title"] for a in articles})
print(f"articles={len(articles)} expected={len(expected)} missing={missing} unmatched={unmatched} unresolved_urls={unresolved}")
