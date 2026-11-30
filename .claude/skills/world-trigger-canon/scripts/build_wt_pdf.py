"""Render the fetched World Trigger wiki corpus into one ordered PDF for `skill-seekers create <pdf>`.

Usage: <skill-seekers venv python> -I build_wt_pdf.py CORPUS_DIR OUT.pdf
Needs bs4 + pymupdf (both ship with skill-seekers). Writes OUT.pdf and CORPUS_DIR/book_order.json.
Exits 1 if any article's source line is missing from the rendered PDF (PyMuPDF Story can drop content silently).
"""
import json, re, sys
from pathlib import Path
from bs4 import BeautifulSoup
import fitz

GROUPS = [
    ("Story Arcs", lambda p: "Story Arcs" in p["categories"]),
    ("Chapters", lambda p: "Chapters" in p["seed_categories"]),
    ("Volumes", lambda p: "Volumes" in p["seed_categories"]),
    ("Characters", lambda p: "Characters" in p["seed_categories"] or "/" in p["title"]),
    ("Triggers and Abilities", lambda p: "Triggers" in p["seed_categories"] or "Abilities" in p["seed_categories"]),
    ("World: Organizations, Squads, Places, Neighborhood", lambda p: True),
]
CSS = "body{font-family:sans-serif;font-size:9pt} h1{font-size:18pt} h2{font-size:14pt} h3{font-size:11pt} h4{font-size:10pt}"
esc = lambda s: s.replace("&", "&amp;").replace("<", "&lt;")


def clean(path):
    soup = BeautifulSoup(Path(path).read_text(encoding="utf-8"), "html.parser")
    body = soup.find("div", class_="mw-parser-output") or soup.body
    facts = []
    for box in body.find_all("aside"):
        for item in box.select(".pi-data"):
            lab, val = item.select_one(".pi-data-label"), item.select_one(".pi-data-value")
            if lab and val:
                v = " ".join(val.get_text(" ", strip=True).split())
                if v:
                    facts.append((lab.get_text(" ", strip=True), v))
        for tbl in box.select("table.pi-horizontal-group"):
            heads = [th.get_text(" ", strip=True) for th in tbl.select("th")]
            vals = [td.get_text(" ", strip=True) for td in tbl.select("td")]
            facts += [(h, v) for h, v in zip(heads, vals) if v]
        box.decompose()
    for sel in ["table.navbox", ".wikia-gallery", "#toc", ".mw-editsection", "figure", "img", "audio", "video"]:
        for t in body.select(sel):
            t.decompose()
    for h in body.find_all(["h2", "h3"]):  # drop galleries / navigation sections wholesale
        if h.get_text(strip=True) in {"Gallery", "Image Gallery", "Navigation", "External Links", "Site Navigation"}:
            stop = ("h2",) if h.name == "h2" else ("h2", "h3")
            for sib in list(h.find_next_siblings()):
                if sib.name in stop:
                    break
                sib.decompose()
            h.decompose()
    for a in body.find_all("a"):
        a.unwrap()
    # Tables render as one line per row: Story cannot split a tall table across pages.
    for tbl in body.find_all("table")[::-1]:
        rows = [" | ".join(" ".join(c.get_text(" ", strip=True).split()) for c in tr.find_all(["th", "td"])) for tr in tbl.find_all("tr")]
        div = soup.new_tag("div")
        for r in filter(None, rows):
            p = soup.new_tag("p"); p.string = r; div.append(p)
        tbl.replace_with(div)
    for t in body.find_all(True):
        t.attrs = {}
    return facts, str(body)


def chapter_no(facts):
    try:
        return int(re.findall(r"\d+", dict(facts).get("Chapter", ""))[0])
    except IndexError:
        return 10**6


def article_html(p, facts, body):
    fact_html = "".join(f"<p><b>{esc(k)}:</b> {esc(v)}</p>" for k, v in facts)
    return f"<h1>{esc(p['title'])}</h1><p><i>Source: {p['url']} (rev {p['revid']}, CC BY-SA 3.0)</i></p>{fact_html}{body}"


def render(writer, html):
    rect = fitz.paper_rect("a4")
    story, more = fitz.Story(html=html, user_css=CSS), 1
    while more:
        dev = writer.begin_page(rect)
        more, _ = story.place(rect + (36, 36, -36, -36))
        story.draw(dev)
        writer.end_page()


def main(corpus, out_pdf):
    m = json.loads((corpus / "manifest.json").read_text())
    anime_only = {s["title"] for s in m["skipped"] if s["why"].startswith("anime-original")}
    pages = [p for p in m["pages"] if p["title"].split("/")[0] not in anime_only]
    placed, buckets = set(), []
    for name, pred in GROUPS:
        items = []
        for p in pages:
            if p["title"] in placed or not pred(p):
                continue
            placed.add(p["title"])
            items.append((p, *clean(corpus / p["file"])))
        items.sort(key=(lambda it: (chapter_no(it[1]), it[0]["title"])) if name == "Chapters" else (lambda it: it[0]["title"]))
        buckets.append((name, items))

    writer, order = fitz.DocumentWriter(out_pdf), []
    for name, items in buckets:
        render(writer, f"<h1>Part: {esc(name)}</h1>")
        for it in items:  # one Story per article: a single long Story dropped whole articles at some page breaks
            render(writer, article_html(*it))
        order += [{"part": name, "title": it[0]["title"], "revid": it[0]["revid"]} for it in items]
        print(f"{name}: {len(items)} pages", flush=True)
    writer.close()
    (corpus / "book_order.json").write_text(json.dumps(order, indent=1, ensure_ascii=False))

    doc = fitz.open(out_pdf)
    text = "".join(" ".join(pg.get_text().split()) for pg in doc)
    lost = [p["title"] for p in pages if f"(rev {p['revid']}," not in text]  # "CC BY-SA" can hyphen-wrap
    print(f"DONE {out_pdf} pages={doc.page_count} articles={len(order)} dropped_anime_subpages={len(m['pages']) - len(pages)} lost_in_render={lost}")
    return 1 if lost else 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]), sys.argv[2]))
