---
name: world-trigger-canon
description: World Trigger manga canon — story arcs, all chapter summaries, characters (with Plot/Abilities/Relationships subpages), triggers, squads, Border, the Neighborhood nations. Use when writing or checking lore, character names, squad rosters, trigger behavior, flavor text, tutorial/briefing copy, or story references for Trion Tactics, or when answering any World Trigger story question. Not the owner of Trion Tactics game stats (common/data/TriggerLibrary owns those).
---

# World Trigger canon

868 articles from the World Trigger Fandom wiki, one markdown file each, built with the PDF-to-skill pipeline below. Fetched 2026-11-29.

## Canon rules

1. **The manga is canon.** Text marked `Anime Only`, `(anime)` or an anime episode number describes the anime and is not manga canon.
2. **The anime-original Fugitive Arc is excluded**: Xeno, Lilith, Giev, Charon, Lamia, Ergates and its trigger, Goto City, Shizuka City and Tamaga Tower. Passing mentions inside other pages remain and are marked Anime Only.
3. **Coverage ends at chapter 225** (Katori Squad 2, 2022-09-02) for chapter pages. Later chapters have no chapter page here. For events after chapter 225, say the skill does not cover them; do not infer.
4. **Cite the chapter, not the wiki.** Most facts carry footnotes such as `World Trigger Manga — Chapter 6 (p. 10)`. Quote that reference. Infobox values without a footnote are the wiki editors' reading.
5. **This is a fan wiki snapshot.** If two pages disagree, prefer the one with a chapter citation, and report the conflict instead of picking silently.

## Find things

- Start at `references/index.md` (every article by part) or search directly: `Grep pattern="Kogetsu" path=".claude/skills/world-trigger-canon/references"`.
- Layout: `references/<Part>/<Title>.md`. Parts: `Story_Arcs`, `Chapters`, `Volumes`, `Characters`, `Triggers_and_Abilities`, `World_Organizations_Squads_Places_Neighborhood`.
- Characters: `Characters/Ai_Kitora.md` has the infobox (age, birthday, rank, squad, triggers, mentor). `Ai_Kitora_Plot.md`, `_Abilities.md` and `_Relationships.md` hold the detail.
- Chapters: each file has `Chapter:`, `Volume:`, `Arc:`, `Release Date:`, a short and long summary, and the characters and triggers that appear. Search `^Chapter: 54$` to find a chapter by number.
- Rank Wars matches: `World_.../Tamakoma_Second_vs._*.md` hold the round, date, chapters and play-by-play.
- Every file starts with `Source: <url> (revision N, CC BY-SA 3.0)`.

## Arc timeline (from the arc pages)

| Arc | Chapters | In-story dates | One line |
|---|---|---|---|
| Introduction | 1–16 | Dec 11–14 | Osamu meets Yūma; the clash with Miwa Squad reveals Yūma as a Neighbor. |
| Black Trigger Capture | 17–32 | Dec 14 – Jan 8 | Kido moves to take Yūma's Black Trigger; Jin and Arashiyama Squad fight Border's top teams. |
| Border Enlistment | 33–43 | Jan 8–20 | Yūma and Chika enlist in Border. |
| Large-Scale Invasion | 44–85 | Jan 20 – Feb 1 | Aftokrator invades Mikado City to capture Trigger users, especially C-ranks. |
| B-Rank Wars | 86–199 | Feb 1 – ~Mar 5 | Tamakoma Second climbs the B-rank for an away-mission spot. The Galopoula chapters (from ch. 126) fall in this arc. |
| Away Mission Test | 200–(225+) | ~Mar 5 onward | Tamakoma Second aims for the away team; the wiki says Galopoula and Tamakoma Branch form an alliance. |

Full arc text: `references/Story_Arcs/`.

## Use in this repository

- The 13 Trion Tactics triggers in `common/data/trigger_library.gd` (Kogetsu, Scorpion, Raygust, Asteroid, Viper, Hound, Egret, Ibis, Spider, Lead Bullet, Shield, Bagworm, Grasshopper) are canon names. Check canon behavior in `Triggers_and_Abilities/` before writing flavor text or tutorial copy.
- Game numbers (Trion cost, range, damage) belong to `common/data/` and the design doc, not to this skill.
- Squad and character copy in the Hangar or tutorial should match the canon names and spellings here (macrons: Yūma, Kōtarō, Sōya).

## Provenance and license

- Text: World Trigger Wiki (https://worldtrigger.fandom.com), **CC BY-SA 3.0** (https://www.fandom.com/licensing). Text reused from this skill in shipped game content needs attribution and share-alike. Quote briefly; paraphrase story facts.
- `sources/manifest.json` lists every page's title, page id, revision id, URL and categories, plus the skipped pages and the reason for each. `sources/book_order.json` gives the PDF order.
- World Trigger © Daisuke Ashihara / Shueisha. This skill stores wiki text only, no manga images.

## Refresh

Run from a scratch directory. The fetch is polite (one request per 0.5 s, about 10 min):

```bash
python3 -I scripts/fetch_wt_wiki.py corpus                     # MediaWiki API -> corpus/html + manifest.json
uv tool install 'skill-seekers==3.11.0'
"$(uv tool dir)/skill-seekers/bin/python" -I scripts/build_wt_pdf.py corpus wt_canon.pdf   # exits 1 if any article is lost in rendering
skill-seekers create wt_canon.pdf --name world-trigger-canon --output ss_pdf/world-trigger-canon --enhance-level 0
python3 -I scripts/split_skill_refs.py ss_pdf/world-trigger-canon/references/wt_canon.md corpus .claude/skills/world-trigger-canon scripts
```

`split_skill_refs.py` must print `missing=[] unresolved_urls=[]`. Known Skill Seekers 3.11.0 defects that this pipeline works around:
- The HTML converter drops plain prose, which is why the pipeline goes through a PDF.
- The PDF converter fences prose as "code examples"; it duplicates those lines, and the split removes the duplicates.
- PyMuPDF Story drops articles in one long story, so each article gets its own story.
