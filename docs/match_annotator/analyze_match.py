#!/usr/bin/env python3
"""Dense 1-fps extractor for Trion Tactics match.mp4 -> match_states.json & .js."""

from __future__ import annotations

import concurrent.futures
import json
import re
import shutil
import subprocess
from pathlib import Path

VIDEO = Path("docs/match_annotator/match.mp4")
OUT_JSON = Path("docs/match_annotator/match_states.json")
OUT_JS = Path("docs/match_annotator/match_states.js")
TMP_DIR = Path("docs/match_annotator/_tmp")

W, H = 852, 480
DURATION = 597.47

# Calibrated 852x480 UI regions (x, y, w, h)
R_BANNER = (45, 315, 645, 22)
R_TURN = (590, 70, 220, 22)
R_VICTORY = (365, 200, 122, 34)
R_LOG = (590, 92, 212, 208)

TAB_CROPS = [
    ("Assassin", (277, 43, 92, 18), (273, 39, 100, 3)),
    ("Sniper", (381, 43, 92, 18), (377, 39, 100, 3)),
    ("Scout", (485, 43, 92, 18), (481, 39, 100, 3)),
]


def detect_active_unit(frame: bytes) -> str:
    stride = W * 3
    best_name = ""
    best_score = 0
    for name, _, (bx, by, bw, bh) in TAB_CROPS:
        cyan_px = 0
        for y in range(by, by + bh):
            row = y * stride
            for x in range(bx, bx + bw, 2):
                p = row + x * 3
                r, g, b = frame[p], frame[p + 1], frame[p + 2]
                if b > 140 and g > 110 and b - r > 45:
                    cyan_px += 1
        if cyan_px > best_score:
            best_score = cyan_px
            best_name = name
    return best_name if best_score >= 8 else ""


def banner_tint(frame: bytes) -> str:
    x0, y0, cw, ch = R_BANNER
    stride = W * 3
    red_px = 0
    green_px = 0
    for y in range(y0, y0 + ch, 2):
        row = y * stride
        for x in range(x0, x0 + cw, 2):
            p = row + x * 3
            r, g, b = frame[p], frame[p + 1], frame[p + 2]
            if r > 150 and r - g > 45 and r - b > 45:
                red_px += 1
            elif g > 140 and g - r > 35 and g - b > 35:
                green_px += 1
    if red_px >= 12:
        return "red"
    if green_px >= 12:
        return "green"
    return "neutral"


def is_victory_frame(frame: bytes) -> bool:
    x0, y0, cw, ch = R_VICTORY
    stride = W * 3
    green_px = 0
    for y in range(y0, y0 + ch, 2):
        row = y * stride
        for x in range(x0, x0 + cw, 2):
            p = row + x * 3
            r, g, b = frame[p], frame[p + 1], frame[p + 2]
            if g > 175 and g - r > 55 and g - b > 45:
                green_px += 1
    return green_px >= 35


def is_battle_frame(frame: bytes) -> bool:
    stride = W * 3
    dark_px = 0
    for y in (325, 360, 400):
        row = y * stride
        for x in range(60, 780, 40):
            p = row + x * 3
            if frame[p] < 55 and frame[p + 1] < 65 and frame[p + 2] < 85:
                dark_px += 1
    btn_px = 0
    for y in range(315, 333, 3):
        row = y * stride
        for x in range(708, 796, 4):
            p = row + x * 3
            if 20 <= frame[p] <= 80 and 25 <= frame[p + 1] <= 95 and 35 <= frame[p + 2] <= 125:
                btn_px += 1
    return dark_px >= 35 and btn_px >= 45


def tesseract_file(path: Path, psm: int = 7) -> str:
    txt = subprocess.check_output(
        ["tesseract", str(path), "stdout", "--psm", str(psm)],
        stderr=subprocess.DEVNULL,
    ).decode("utf-8", errors="replace")
    if psm == 7:
        return " ".join(txt.split())
    return "\n".join(line.strip() for line in txt.splitlines() if line.strip())


def ocr_single_ts(ts: float, rect: tuple[int, int, int, int], tag: str, psm: int = 7) -> str:
    x, y, w, h = rect
    out = TMP_DIR / f"s_{tag}_{int(ts*100)}.png"
    subprocess.run(
        [
            "ffmpeg",
            "-v",
            "error",
            "-y",
            "-ss",
            f"{ts:.2f}",
            "-i",
            str(VIDEO),
            "-vframes",
            "1",
            "-vf",
            f"crop={w}:{h}:{x}:{y},scale=iw*3:ih*3:flags=lanczos,format=gray,negate",
            str(out),
        ],
        check=True,
    )
    return tesseract_file(out, psm=psm)


def parse_turn(text: str) -> int | None:
    m = re.search(r"Turn\s+(\d+)", text, re.IGNORECASE)
    if m:
        n = int(m.group(1))
        if 1 <= n <= 30:
            return n
    return None


def clean_hp(text: str) -> str:
    if re.search(r"\bOUT\b", text, re.IGNORECASE):
        return "OUT"
    m = re.search(r"(\d{1,3})\s*H?P?", text)
    if m:
        v = int(m.group(1))
        if 0 <= v <= 200:
            return f"{v} HP"
    return ""


def classify_banner(banner: str, tint: str, unit: str) -> tuple[str, str]:
    b = banner.strip()
    bl = b.lower()
    if "plan locked in" in bl or "watch the turn play" in bl:
        return "execute", "Execute Turn"

    if tint == "red" or any(
        k in bl
        for k in (
            "can't get there",
            "too far",
            "no time left",
            "has no target",
            "needs attention",
            "press submit again",
        )
    ):
        if "too far" in bl:
            return "error", f"{unit or 'Unit'}: Too far for turn"
        if "can't get there" in bl:
            return "error", f"{unit or 'Unit'}: Unreachable path"
        if "no time left" in bl:
            return "error", f"{unit or 'Unit'}: No time left in lane"
        if "has no target" in bl or "needs attention" in bl:
            return "error", f"{unit or 'Unit'}: Action missing target"
        return "error", f"{unit or 'Unit'}: Plan warning"

    if bl.startswith("tap ") or "target with" in bl or "keep watching" in bl or "to jump there" in bl:
        if "street or a roof within" in bl or "jump" in bl:
            return "target", f"{unit or 'Unit'}: Target Grasshopper jump"
        if "street or a roof" in bl:
            return "target", f"{unit or 'Unit'}: Target Move destination"
        if "keep watching" in bl:
            return "target", f"{unit or 'Unit'}: Target Look direction"
        m_trg = re.search(r"target with\s+([A-Za-z ]+)", b, re.IGNORECASE)
        if m_trg:
            return "target", f"{unit or 'Unit'}: Target {m_trg.group(1).strip().rstrip('.')}"
        return "target", f"{unit or 'Unit'}: Selecting target"

    m_set = re.match(r"([A-Za-z ]+?)\s+set\.", b)
    if m_set or tint == "green":
        act = m_set.group(1).strip() if m_set else "Action"
        return "action_set", f"{unit or 'Unit'}: {act} set"

    if "tap an action below" in bl:
        m_u = re.match(r"([A-Za-z]+):", b)
        u = m_u.group(1) if m_u else (unit or "Unit")
        return "plan", f"Plan {u}"

    return "plan", (b[:44] if b else f"Plan {unit or 'Squad'}")


def main() -> None:
    if TMP_DIR.exists():
        shutil.rmtree(TMP_DIR)
    (TMP_DIR / "ban").mkdir(parents=True)
    (TMP_DIR / "trn").mkdir(parents=True)

    # 1. Single-pass ffmpeg to extract 1-fps banner + turn PNGs AND scan RGB flags
    print("Extracting 1-fps UI strips...", flush=True)
    bx, by, bw, bh = R_BANNER
    tx, ty, tw, th = R_TURN
    subprocess.run(
        [
            "ffmpeg",
            "-v",
            "error",
            "-y",
            "-i",
            str(VIDEO),
            "-filter_complex",
            (
                f"[0:v]fps=1,split=2[v1][v2];"
                f"[v1]crop={bw}:{bh}:{bx}:{by},scale=iw*3:ih*3:flags=lanczos,format=gray,negate[ob];"
                f"[v2]crop={tw}:{th}:{tx}:{ty},scale=iw*3:ih*3:flags=lanczos,format=gray,negate[ot]"
            ),
            "-map",
            "[ob]",
            str(TMP_DIR / "ban" / "f_%04d.png"),
            "-map",
            "[ot]",
            str(TMP_DIR / "trn" / "f_%04d.png"),
        ],
        check=True,
    )

    # 2. Fast raw RGB pass at 1 fps for unit tab highlight, banner tint, battle/victory detection
    proc = subprocess.Popen(
        [
            "ffmpeg",
            "-v",
            "error",
            "-i",
            str(VIDEO),
            "-vf",
            "fps=1",
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgb24",
            "-",
        ],
        stdout=subprocess.PIPE,
    )
    assert proc.stdout is not None
    frame_size = W * H * 3
    frames: list[dict] = []
    sec = 0
    while True:
        buf = proc.stdout.read(frame_size)
        if len(buf) < frame_size:
            break
        vic = is_victory_frame(buf)
        bat = True if vic else is_battle_frame(buf)
        frames.append(
            {
                "t": float(sec),
                "idx": sec + 1,  # ffmpeg %04d starts at 1
                "in_battle": bat,
                "victory": vic,
                "unit": detect_active_unit(buf) if bat else "",
                "tint": banner_tint(buf) if bat else "neutral",
            }
        )
        sec += 1
    proc.wait()
    duration = round(max(DURATION, float(sec)), 2)

    # 3. Parallel Tesseract OCR on ALL battle frames (dense 1-fps!)
    battle_frames = [f for f in frames if f["in_battle"]]
    print(f"Running dense OCR on {len(battle_frames)} battle seconds...", flush=True)

    def ocr_frame(f: dict) -> None:
        i = f["idx"]
        b_path = TMP_DIR / "ban" / f"f_{i:04d}.png"
        t_path = TMP_DIR / "trn" / f"f_{i:04d}.png"
        f["banner"] = tesseract_file(b_path, psm=7) if b_path.exists() else ""
        t_txt = tesseract_file(t_path, psm=7) if t_path.exists() else ""
        f["turn_num"] = parse_turn(t_txt)

    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        list(ex.map(ocr_frame, battle_frames))

    # 4. Build clean state list
    events: list[dict] = [
        {
            "t": 0.0,
            "turn": 0,
            "phase": "welcome",
            "unit": "Squad",
            "title": "Welcome / Sign In",
            "banner": "Trion Tactics login screen (Continue as Guest)",
        },
        {
            "t": 4.0,
            "turn": 0,
            "phase": "hangar",
            "unit": "Squad",
            "title": "Hangar / Squad Setup",
            "banner": "Reviewing Assassin / Sniper / Scout loadouts & clicking Play vs AI",
        },
    ]

    cur_turn = 1
    victory_emitted = False
    for f in battle_frames:
        tn = f.get("turn_num")
        if tn is not None and cur_turn <= tn <= cur_turn + 2:
            cur_turn = tn

        if f["victory"]:
            if not victory_emitted:
                events.append(
                    {
                        "t": f["t"],
                        "turn": cur_turn,
                        "phase": "victory",
                        "unit": "Squad",
                        "title": f"VICTORY (Turn {cur_turn})",
                        "banner": f"Match ended after {cur_turn} turns — Victory!",
                    }
                )
                victory_emitted = True
            continue

        banner = f.get("banner", "").strip()
        if not banner and f["t"] < 30.0:
            continue
        phase, title = classify_banner(banner, f["tint"], f["unit"])
        unit = "Squad" if phase == "execute" else (f["unit"] or "Squad")
        if phase == "execute":
            title = f"Execute Turn {cur_turn}"

        if events:
            prev = events[-1]
            if prev["turn"] == cur_turn and prev["phase"] == phase and prev["title"] == title:
                continue
            # Also don't split on identical banner across a brief 1s unit-tab flicker
            if (
                prev["turn"] == cur_turn
                and prev["phase"] == phase
                and prev["banner"] == banner
                and banner != ""
            ):
                continue

        events.append(
            {
                "t": f["t"],
                "turn": cur_turn,
                "phase": phase,
                "unit": unit,
                "title": title,
                "banner": banner,
            }
        )

    # Fill IDs, end_t, duration
    for i, ev in enumerate(events):
        ev["id"] = f"st_{i+1:03d}"
        ev["end_t"] = events[i + 1]["t"] if i + 1 < len(events) else duration
        ev["duration"] = round(max(0.5, ev["end_t"] - ev["t"]), 2)

    # 5. OCR Squad HP + Combat Log once per Turn (sampled at end of each turn)
    turn_sample_ts: dict[int, float] = {}
    for ev in events:
        tn = ev["turn"]
        if tn >= 1:
            if ev["phase"] == "execute":
                turn_sample_ts[tn] = min(duration - 0.5, max(ev["t"] + 1.0, ev["end_t"] - 0.5))
            elif tn not in turn_sample_ts:
                turn_sample_ts[tn] = ev["t"]

    def ocr_turn(item: tuple[int, float]) -> tuple[int, dict]:
        tn, ts = item
        hp = {}
        for uname, rect, _ in TAB_CROPS:
            hp[uname] = clean_hp(ocr_single_ts(ts, rect, f"hp_{tn}_{uname}", psm=7))
        log = ocr_single_ts(ts, R_LOG, f"log_{tn}", psm=6)
        return tn, {"turn": tn, "sample_t": round(ts, 2), "hp": hp, "combat_log": log}

    turn_meta: dict[int, dict] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        for tn, meta in ex.map(ocr_turn, sorted(turn_sample_ts.items())):
            turn_meta[tn] = meta

    turns = [
        {
            "turn": 0,
            "label": "Pre-Match",
            "start_t": 0.0,
            "end_t": events[2]["t"] if len(events) > 2 else 28.0,
            "count": 2,
            "hp": {},
            "combat_log": "Welcome & Hangar squad setup (Akihabara — Electric Town, Tokyo)",
        }
    ]
    for tn in sorted({e["turn"] for e in events if e["turn"] >= 1}):
        tevs = [e for e in events if e["turn"] == tn]
        meta = turn_meta.get(tn, {})
        turns.append(
            {
                "turn": tn,
                "label": f"Turn {tn}",
                "start_t": tevs[0]["t"],
                "end_t": tevs[-1]["end_t"],
                "count": len(tevs),
                "hp": meta.get("hp", {}),
                "combat_log": meta.get("combat_log", ""),
            }
        )

    payload = {
        "video": "match.mp4",
        "width": W,
        "height": H,
        "fps": 30,
        "duration": duration,
        "map": "Akihabara — Electric Town, Tokyo",
        "mode": "Practice vs AI (20 Turns — Victory)",
        "turns": turns,
        "states": events,
    }
    payload_str = json.dumps(payload, indent=2)
    OUT_JSON.write_text(payload_str, encoding="utf-8")
    OUT_JS.write_text(f"window.MATCH_STATES = {payload_str};\n", encoding="utf-8")
    shutil.rmtree(TMP_DIR, ignore_errors=True)

    print(f"Wrote {OUT_JSON} & {OUT_JS}: {len(turns)} turn groups, {len(events)} separated states.")
    by_phase: dict[str, int] = {}
    for e in events:
        by_phase[e["phase"]] = by_phase.get(e["phase"], 0) + 1
    print("Phase breakdown:", by_phase)
    print("Turns:", [t["turn"] for t in turns])
    execs = [(e["turn"], e["t"], e["end_t"]) for e in events if e["phase"] == "execute"]
    print(f"Execute states ({len(execs)}):", execs)


if __name__ == "__main__":
    main()
