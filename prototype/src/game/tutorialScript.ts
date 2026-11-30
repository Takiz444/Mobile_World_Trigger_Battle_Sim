// 3-turn onboarding, mirrored from levels/tutorial/tutorial_director.gd (Godot owns the canonical step script).
import {
  TRIGGERS,
  createDefaultSquad,
  getDistrict,
  type DistrictData,
  type PlannedBlock,
  type UnitState,
} from "@/engine/gameEngine";

export const TUTORIAL_DISTRICT_ID = "shibuya";
export const BOT_ID = "e_bot";
export const TOTAL_STEPS = 12;

// One straight Shibuya street, start -> spot -> bot: clear LOS, the turn-1 move ends facing the bot (inside the 45° sight cone),
// and the default Move auto-target (4.2u) stops 3.8u short of the spot, so the player must tap the ring.
const PLAYER_START = { x: 5.7, y: 5.7 };
const BOT_POS = { x: -4.6, y: -4.6 };
export const TURN1_SPOT = { x: 0, y: 0 };
// Tutorial camera: ~16 px per world unit at 390px wide (full board: 7.2), centred between player and bot and
// nudged down 4 units so the action sits below the prompt panel at the top of the battlefield.
export function tutorialView(player: { pos: { x: number; y: number } }, bot: { pos: { x: number; y: number } }) {
  return { cx: (player.pos.x + bot.pos.x) / 2, cy: (player.pos.y + bot.pos.y) / 2 - 4, w: 24, h: 20 };
}
export const SPOT_RADIUS = 2.2; // world units a Move target may sit from TURN1_SPOT
export const MELEE_REACH_U = (TRIGGERS.kogetsu.rangeMeters * 1.15) / getDistrict(TUTORIAL_DISTRICT_ID).metersPerUnit;

export function createTutorialUnits(district: DistrictData): UnitState[] {
  const [atk] = createDefaultSquad(0, district);
  const [, sht] = createDefaultSquad(1, district);
  const player: UnitState = {
    ...atk,
    roleTitle: "Trainee Attacker",
    mainSlots: ["kogetsu", "asteroid", "shield", ""],
    subSlots: ["", "", "", ""],
    pos: { ...PLAYER_START },
    facingDeg: Math.atan2(BOT_POS.y - PLAYER_START.y, BOT_POS.x - PLAYER_START.x) * (180 / Math.PI),
    blocks: [],
  };
  const bot: UnitState = {
    ...sht,
    id: BOT_ID,
    code: "BOT",
    roleTitle: "Training Bot",
    hp: 60,
    maxHp: 60,
    attackRating: 8,
    mobilityRating: 0, // no evasion: tutorial hits should be teachable, not lucky
    pos: { ...BOT_POS },
    facingDeg: Math.atan2(PLAYER_START.y - BOT_POS.y, PLAYER_START.x - BOT_POS.x) * (180 / Math.PI),
    blocks: [],
  };
  return [player, bot];
}

// Training Bot stands still and fires one Asteroid in turn 2, timed to land inside the player's Shield.
export function planTutorialBot(units: UnitState[], turn: number): UnitState[] {
  return units.map((u) => {
    if (u.id !== BOT_ID) return u;
    const p = units.find((x) => x.team === 0);
    const blocks: PlannedBlock[] =
      turn === 2 && p && !u.bailed
        ? [{ id: `bot_ast_${turn}`, triggerId: "asteroid", lane: "action", start: 0, duration: 1.2, target: { ...p.pos }, targetUnitId: p.id }]
        : [];
    return { ...u, blocks };
  });
}

export type StepId =
  | "T1_TAP_MOVE" | "T1_PICK_STREET" | "T1_SUBMIT"
  | "T2_TAP_SHIELD" | "T2_TAP_ASTEROID" | "T2_AIM_BOT" | "T2_SUBMIT"
  | "T3_TAP_MOVE" | "T3_PICK_CLOSE" | "T3_TAP_KOGETSU" | "T3_AIM_MELEE" | "T3_SUBMIT";

export const STEP_TEXT: Record<StepId, { n: number; title: string; body: string }> = {
  T1_TAP_MOVE: { n: 1, title: "Queue a Move", body: "Tap 'Move' in your action hand below. It adds a Move block to the Movement lane." },
  T1_PICK_STREET: { n: 2, title: "Pick Your Destination", body: "Tap the glowing ring on the street ahead. Move time is laid out on the 6-second ruler." },
  T1_SUBMIT: { n: 3, title: "Run Turn 1", body: "Your Movement lane is set. Tap 'Execute 6s' to lock in and watch both sides resolve at once." },
  T2_TAP_SHIELD: { n: 4, title: "Simultaneous Defense: Shield", body: "Training Bot is about to fire Asteroid! Tap 'Shield'. Standing still makes it a Full Guard (1.5× block)." },
  T2_TAP_ASTEROID: { n: 5, title: "Chain a Counter-Attack", body: "Cards in the same lane run back-to-back. Tap 'Asteroid' to fire right after your Shield drops." },
  T2_AIM_BOT: { n: 6, title: "Aim at Training Bot", body: "Tap Training Bot on the battlefield to aim your Asteroid." },
  T2_SUBMIT: { n: 7, title: "Block & Fire Back!", body: "Shield blocks first, then Asteroid counter-fires. Tap 'Execute 6s' to watch it play out." },
  T3_TAP_MOVE: { n: 8, title: "Parallel Lanes: Close the Gap", body: "Movement and Actions run AT THE SAME TIME. First tap 'Move' to close into melee range." },
  T3_PICK_CLOSE: { n: 9, title: "Move Into Melee Reach", body: "Tap inside the ring around Training Bot so you arrive within Kogetsu reach." },
  T3_TAP_KOGETSU: { n: 10, title: "Wind Up Kogetsu While Moving", body: "Tap 'Kogetsu'. It sits in the Actions lane, so the blade winds up WHILE you sprint in." },
  T3_AIM_MELEE: { n: 11, title: "Lock On With Kogetsu", body: "Tap Training Bot to aim your Kogetsu finisher." },
  T3_SUBMIT: { n: 12, title: "Finish the Training Bot!", body: "Move and Kogetsu run in parallel on your timeline. Tap 'Execute 6s' for the bail-out!" },
};

const find = (u: UnitState, id: string) => u.blocks.find((b) => b.triggerId === id);
const near = (a: { x: number; y: number }, b: { x: number; y: number }, r: number) => Math.hypot(a.x - b.x, a.y - b.y) <= r;

// Step is derived from the plan each render, so undoing a card walks the prompt back like the Godot director does.
export function tutorialStep(turn: number, player: UnitState, bot: UnitState): { step: StepId; hint?: string } {
  if (turn === 1) {
    const m = find(player, "move");
    if (!m) return { step: "T1_TAP_MOVE" };
    if (!near(m.target, TURN1_SPOT, SPOT_RADIUS)) return { step: "T1_PICK_STREET" };
    return { step: "T1_SUBMIT" };
  }
  if (turn === 2) {
    const sh = find(player, "shield");
    const ast = find(player, "asteroid");
    if (!sh) return { step: "T2_TAP_SHIELD" };
    if (!ast) return { step: "T2_TAP_ASTEROID" };
    if (ast.start < sh.start + sh.duration - 1e-6) return { step: "T2_TAP_ASTEROID", hint: "Asteroid must come after Shield in the Actions lane." };
    if (player.blocks.some((b) => b.lane === "move" && b.triggerId !== "wait")) return { step: "T2_TAP_SHIELD", hint: "Stand still this turn: remove the Move card so Shield becomes a Full Guard." };
    if (ast.targetUnitId !== bot.id) return { step: "T2_AIM_BOT" };
    return { step: "T2_SUBMIT" };
  }
  const retry = turn > 3 ? "Training Bot is still standing. Close the gap and finish it with Kogetsu!" : undefined;
  const m = find(player, "move");
  const k = find(player, "kogetsu");
  if (!m) return { step: "T3_TAP_MOVE", hint: retry };
  if (!near(m.target, bot.pos, MELEE_REACH_U * 0.85)) return { step: "T3_PICK_CLOSE", hint: retry };
  if (!k) return { step: "T3_TAP_KOGETSU", hint: retry };
  if (k.targetUnitId !== bot.id) return { step: "T3_AIM_MELEE", hint: retry };
  const arrive = m.start + m.duration, strike = k.start + k.duration;
  if (strike < arrive - 1e-6) // allowed on purpose: a whiff teaches timing, and the retry turn recovers
    return { step: "T3_SUBMIT", hint: `Kogetsu lands at ${strike.toFixed(1)}s but you arrive at ${arrive.toFixed(1)}s — it will miss. Drag Kogetsu later.` };
  return { step: "T3_SUBMIT", hint: retry };
}

export function guideRing(step: StepId, bot: UnitState): { x: number; y: number; r: number } | null {
  if (step === "T1_PICK_STREET") return { ...TURN1_SPOT, r: SPOT_RADIUS };
  if (step === "T3_PICK_CLOSE") return { ...bot.pos, r: MELEE_REACH_U * 0.85 };
  if (step === "T2_AIM_BOT" || step === "T3_AIM_MELEE") return { ...bot.pos, r: 1.6 };
  return null;
}
