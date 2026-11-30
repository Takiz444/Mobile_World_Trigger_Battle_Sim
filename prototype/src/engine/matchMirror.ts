import rawMatch from "@/data/matchStates.json";
import {
  TRIGGERS,
  TURN_DURATION,
  createDefaultSquad,
  getDistrict,
  type PlannedBlock,
  type UnitState,
} from "@/engine/gameEngine";

export interface MatchStateRecord {
  id: string;
  t: number;
  end_t: number;
  duration: number;
  turn: number;
  phase: "welcome" | "hangar" | "plan" | "target" | "action_set" | "error" | "execute" | "victory" | "custom";
  unit: string;
  title: string;
  banner: string;
}

export interface MatchTurnRecord {
  turn: number;
  label: string;
  start_t: number;
  end_t: number;
  count: number;
  hp: Record<string, string>;
  combat_log: string;
}

export interface MatchDataset {
  video: string;
  width: number;
  height: number;
  fps: number;
  duration: number;
  map: string;
  mode: string;
  turns: MatchTurnRecord[];
  states: MatchStateRecord[];
}

export const MATCH_DATA: MatchDataset = rawMatch as unknown as MatchDataset;

// Extracted Hangar unit inspection timings from match.mp4 (seconds -> unit name)
const HANGAR_SWITCHES: { t: number; unit: "Assassin" | "Sniper" | "Scout" }[] = [
  { t: 3, unit: "Sniper" },
  { t: 6, unit: "Assassin" },
  { t: 8, unit: "Sniper" },
  { t: 10, unit: "Scout" },
  { t: 13, unit: "Sniper" },
  { t: 15, unit: "Assassin" },
];

export function videoUnitToProtoId(name: string): "p_atk" | "p_sht" | "p_snp" {
  const n = (name || "").toLowerCase();
  if (n.includes("sniper")) return "p_snp";
  if (n.includes("scout")) return "p_sht";
  return "p_atk";
}

export function videoUnitToCarouselIdx(name: string): number {
  const id = videoUnitToProtoId(name);
  if (id === "p_atk") return 0; // Close-Range Attacker
  if (id === "p_sht") return 1; // Mid-Range Shooter
  return 2; // Long-Range Sniper
}

function parseTriggerIdFromText(title: string, banner: string): string | null {
  const hay = `${title} ${banner}`.toLowerCase();
  const map: [string, string][] = [
    ["grasshopper", "grasshopper"],
    ["jump", "grasshopper"],
    ["kogetsu", "kogetsu"],
    ["scorpion", "scorpion"],
    ["raygust", "raygust"],
    ["asteroid", "asteroid"],
    ["hound", "hound"],
    ["viper", "viper"],
    ["lead bullet", "lead_bullet"],
    ["spider", "spider"],
    ["egret", "egret"],
    ["ibis", "ibis"],
    ["shield", "shield"],
    ["bagworm", "bagworm"],
    ["look", "look"],
    ["keep watching", "look"],
    ["wait", "wait"],
    ["move", "move"],
    ["street or a roof", "move"],
  ];
  for (const [needle, id] of map) {
    if (hay.includes(needle)) return id;
  }
  return null;
}

function parseHp(raw: string | undefined, fallback: number): { hp: number; bailed: boolean } {
  if (!raw) return { hp: fallback, bailed: false };
  if (raw.toUpperCase() === "OUT") return { hp: 0, bailed: true };
  const m = raw.match(/(\d+)/);
  if (!m) return { hp: fallback, bailed: false };
  const hp = Math.max(0, Math.min(100, parseInt(m[1], 10)));
  return { hp, bailed: hp <= 0 };
}

export interface MirroredPrototypeFrame {
  screen: "welcome" | "squad" | "battle";
  state: MatchStateRecord;
  turn: number;
  carouselIdx: number;
  activeUnitId: "p_atk" | "p_sht" | "p_snp";
  highlightedTriggerId: string | null;
  ghostTriggerId: string | null;
  isExecuting: boolean;
  isVictory: boolean;
  isErrorInOriginal: boolean;
  uxComparisonNote: string;
  scrubTime: number; // 0..6.0
  units: UnitState[];
  combatLog: string;
}

const AKIHABARA = getDistrict("akihabara");

/**
 * Deterministically maps any timestamp in match.mp4 to the EXACT mirrored state
 * of the new Vertical Prototype UI (screen, unit, HP, cumulative timeline blocks,
 * active card highlight, 6.0s execution sweep, and UX improvement note).
 */
export function buildMirroredFrame(
  videoTime: number,
  states: MatchStateRecord[],
  turns: MatchTurnRecord[]
): MirroredPrototypeFrame {
  const t = Math.max(0, videoTime);

  // Locate active separated state
  let curState = states[0];
  for (let i = states.length - 1; i >= 0; i--) {
    if (t >= states[i].t - 0.05) {
      curState = states[i];
      break;
    }
  }

  // Screen mapping
  const screen: "welcome" | "squad" | "battle" =
    curState.phase === "welcome" || t < 3.5
      ? "welcome"
      : curState.phase === "hangar" || curState.turn === 0
        ? "squad"
        : "battle";

  // Hangar carousel sync
  let hangarUnit: "Assassin" | "Sniper" | "Scout" = "Assassin";
  for (const sw of HANGAR_SWITCHES) {
    if (t >= sw.t) hangarUnit = sw.unit;
  }
  const carouselIdx = videoUnitToCarouselIdx(hangarUnit);

  // Build base Akihabara squad with exact HP from current/previous turn
  const basePlayer = createDefaultSquad(0, AKIHABARA).map((u) => ({ ...u, maxHp: 100, hp: 100, blocks: [] as PlannedBlock[] }));
  const baseEnemy = createDefaultSquad(1, AKIHABARA).map((u) => ({ ...u, maxHp: 100, hp: 100, blocks: [] as PlannedBlock[] }));

  const turnNum = Math.max(1, curState.turn || 1);
  // Find latest HP snapshot up to current turn (previous turn during planning, current turn during exec/victory)
  const hpTurnTarget =
    curState.phase === "execute" || curState.phase === "victory" ? turnNum : Math.max(1, turnNum - 1);
  const hpTurn =
    turns.find((tr) => tr.turn === hpTurnTarget) ||
    turns.find((tr) => tr.turn === turnNum);

  if (hpTurn && hpTurn.hp) {
    const a = parseHp(hpTurn.hp["Assassin"], 100);
    const s = parseHp(hpTurn.hp["Scout"], 100);
    const n = parseHp(hpTurn.hp["Sniper"], 100);
    basePlayer[0].hp = a.hp; basePlayer[0].bailed = a.bailed;
    basePlayer[1].hp = s.hp; basePlayer[1].bailed = s.bailed;
    basePlayer[2].hp = n.hp; basePlayer[2].bailed = n.bailed;
  }

  // Slowly advance enemy HP / bailouts across the 20-turn match narrative (ending in Victory on T20)
  if (turnNum >= 6) { baseEnemy[0].hp = Math.max(0, 100 - (turnNum - 5) * 28); baseEnemy[0].bailed = baseEnemy[0].hp <= 0; }
  if (turnNum >= 11) { baseEnemy[1].hp = Math.max(0, 100 - (turnNum - 10) * 24); baseEnemy[1].bailed = baseEnemy[1].hp <= 0; }
  if (turnNum >= 14) { baseEnemy[2].hp = Math.max(0, 100 - (turnNum - 13) * 16); baseEnemy[2].bailed = curState.phase === "victory" || baseEnemy[2].hp <= 0; }

  // Advance squad positions gently per turn so Akihabara tactical map evolves across Turns 1..20
  const progress = Math.min(1, (turnNum - 1) / 19);
  basePlayer[0].pos = { x: -11 + progress * 14, y: 8 - progress * 12 };
  basePlayer[1].pos = { x: 1 + progress * 8, y: 12 - progress * 14 };
  basePlayer[2].pos = { x: -15 + progress * 12, y: -2 - progress * 5 };
  baseEnemy[0].pos = { x: 11 - progress * 8, y: -8 + progress * 5 };
  baseEnemy[1].pos = { x: -1 + progress * 6, y: -12 + progress * 6 };
  baseEnemy[2].pos = { x: 15 - progress * 6, y: 2 - progress * 8 };

  // Accumulate EVERY action set in the current turn up to videoTime into each unit's Planned Sequence!
  const turnStates = states.filter((s) => s.turn === turnNum && s.t <= t + 0.05);
  let lastBattleUnit: "p_atk" | "p_sht" | "p_snp" = "p_atk";

  const laneEnds: Record<string, { move: number; action: number }> = {
    p_atk: { move: 0, action: 0 },
    p_sht: { move: 0, action: 0 },
    p_snp: { move: 0, action: 0 },
  };

  for (const st of turnStates) {
    if (st.unit && st.unit !== "Squad") {
      lastBattleUnit = videoUnitToProtoId(st.unit);
    }
    if (st.phase === "action_set") {
      const uid = st.unit && st.unit !== "Squad" ? videoUnitToProtoId(st.unit) : lastBattleUnit;
      const trigId = parseTriggerIdFromText(st.title, st.banner);
      const def = trigId ? TRIGGERS[trigId] : null;
      const unitObj = basePlayer.find((u) => u.id === uid);
      if (def && unitObj && !unitObj.bailed) {
        const curEnd = laneEnds[uid][def.lane];
        const rem = Math.round((TURN_DURATION - curEnd) * 10) / 10;
        if (rem >= 0.3) {
          const dur = Math.min(def.duration, rem);
          const idx = unitObj.blocks.length;
          const liveEn = baseEnemy.find((e) => !e.bailed) || baseEnemy[2];
          const target =
            def.lane === "move"
              ? {
                  x: Number((unitObj.pos.x + 3.2 * (idx + 1)).toFixed(1)),
                  y: Number((unitObj.pos.y - 2.4 * (idx + 1)).toFixed(1)),
                }
              : { x: liveEn.pos.x, y: liveEn.pos.y };
          unitObj.blocks.push({
            id: `m_${st.id}`,
            triggerId: def.id,
            lane: def.lane,
            start: curEnd,
            duration: Number(dur.toFixed(1)),
            target,
            targetUnitId: liveEn.id,
          });
          laneEnds[uid][def.lane] = Number((curEnd + dur).toFixed(1));
        }
      }
    }
  }

  // Pick active operator (fallback to alive operator if current bailed)
  let activeUnitId = lastBattleUnit;
  const activeCandidate = basePlayer.find((u) => u.id === activeUnitId);
  if (activeCandidate?.bailed) {
    const firstAlive = basePlayer.find((u) => !u.bailed);
    if (firstAlive) activeUnitId = firstAlive.id as "p_atk" | "p_sht" | "p_snp";
  }

  // Determine highlighted vertical card & ghost preview
  const curTrig = parseTriggerIdFromText(curState.title, curState.banner);
  const highlightedTriggerId =
    curState.phase === "target" || curState.phase === "action_set" ? curTrig : null;
  const ghostTriggerId = curState.phase === "target" ? curTrig : null;

  // Compute scrubTime (0..6.0)
  const isExecuting = curState.phase === "execute";
  const isVictory = curState.phase === "victory";
  let scrubTime = 0;
  if (isExecuting) {
    const dur = Math.max(0.5, curState.end_t - curState.t);
    scrubTime = Number((Math.min(1, Math.max(0, (t - curState.t) / dur)) * TURN_DURATION).toFixed(2));
  } else if (isVictory) {
    scrubTime = TURN_DURATION;
  } else {
    const actU = basePlayer.find((u) => u.id === activeUnitId);
    const maxEnd = actU?.blocks.reduce((m, b) => Math.max(m, b.start + b.duration), 0) || 0;
    scrubTime = Number(Math.min(TURN_DURATION, maxEnd).toFixed(1));
  }

  // UX Comparison Note explaining how the vertical prototype improves this exact moment
  let uxComparisonNote = "";
  const isErrorInOriginal = curState.phase === "error";
  if (screen === "welcome") {
    uxComparisonNote = "New UI: Streamlined Guest/Callsign launch into Range-Based Squad Select.";
  } else if (screen === "squad") {
    uxComparisonNote = `Synced Hangar → Carousel on ${
      carouselIdx === 0 ? "Close-Range Attacker" : carouselIdx === 1 ? "Mid-Range Shooter" : "Long-Range Sniper"
    } (Fortnite vertical platform, range envelope, no flat tabs).`;
  } else if (isErrorInOriginal) {
    uxComparisonNote = `Original hit error ("${curState.title}") → New UI auto-appends next with a valid clamped target (zero dead-end errors).`;
  } else if (isExecuting) {
    uxComparisonNote = `Executing Turn ${turnNum} — 6.0s scrub head sweeps live with Akihabara map & HP rings.`;
  } else if (curState.phase === "target") {
    uxComparisonNote = `Targeting ${curTrig ? TRIGGERS[curTrig]?.name : "action"} — compact vertical card highlighted, tap appends next in lane.`;
  } else if (curState.phase === "action_set") {
    uxComparisonNote = `Appended ${curTrig ? TRIGGERS[curTrig]?.name : "action"} to Planned Sequence (draggable & scrubbable).`;
  } else if (isVictory) {
    uxComparisonNote = "Turn 20 Victory — full match summary & Rematch modal.";
  } else {
    uxComparisonNote = `Turn ${turnNum} · GTA V single operator card active (${
      activeUnitId === "p_atk" ? "Close Attacker" : activeUnitId === "p_sht" ? "Mid Shooter" : "Long Sniper"
    }).`;
  }

  const curTurnObj = turns.find((tr) => tr.turn === turnNum);

  return {
    screen,
    state: curState,
    turn: turnNum,
    carouselIdx,
    activeUnitId,
    highlightedTriggerId,
    ghostTriggerId,
    isExecuting,
    isVictory,
    isErrorInOriginal,
    uxComparisonNote,
    scrubTime,
    units: [...basePlayer, ...baseEnemy],
    combatLog: curTurnObj?.combat_log || "",
  };
}
