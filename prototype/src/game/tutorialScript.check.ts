// Self-check: `bun src/game/tutorialScript.check.ts`. Plays the intended tutorial taps through the real engine.
import { TRIGGERS, computeTeamVisibility, getDistrict, simulateTurn, type PlannedBlock, type UnitState } from "@/engine/gameEngine";
import { BOT_ID, TURN1_SPOT, TUTORIAL_DISTRICT_ID, createTutorialUnits, planTutorialBot, tutorialStep } from "@/game/tutorialScript";

const district = getDistrict(TUTORIAL_DISTRICT_ID);
const blk = (triggerId: string, lane: PlannedBlock["lane"], start: number, target: { x: number; y: number }, targetUnitId?: string): PlannedBlock =>
  ({ id: `${triggerId}_${start}`, triggerId, lane, start, duration: TRIGGERS[triggerId].duration, target, targetUnitId });

function run(units: UnitState[], turn: number, playerBlocks: PlannedBlock[]) {
  const planned = units.map((u) => (u.team === 0 ? { ...u, blocks: playerBlocks } : u));
  const bot = planned.find((u) => u.id === BOT_ID)!;
  const step = tutorialStep(turn, planned[0], bot).step;
  const pb = simulateTurn(planTutorialBot(planned, turn), [], district, turn);
  console.log(`T${turn} gate=${step}`, pb.events.map((e) => e.text));
  return { step, end: pb.endUnits, events: pb.events };
}

function assert(cond: unknown, msg: string) {
  if (!cond) { console.error("FAIL:", msg); process.exit(1); }
}

let units = createTutorialUnits(district);
const t1 = run(units, 1, [blk("move", "move", 0, TURN1_SPOT)]);
assert(t1.step === "T1_SUBMIT", "turn 1 plan should unlock submit");
units = t1.end;
assert(computeTeamVisibility(district, units, 0)[BOT_ID] === "sight", "after turn 1 the bot must be in sight, not a radar '?'");

const bot = units.find((u) => u.id === BOT_ID)!;
const t2 = run(units, 2, [blk("shield", "action", 0, units[0].pos), { ...blk("asteroid", "action", 1.6, bot.pos, BOT_ID) }]);
assert(t2.step === "T2_SUBMIT", "turn 2 plan should unlock submit");
const p2 = t2.end.find((u) => u.team === 0)!, b2 = t2.end.find((u) => u.id === BOT_ID)!;
assert(t2.events.some((e) => e.actorId === BOT_ID && e.damage), "bot asteroid must land (teaches the block)");
assert(p2.maxHp - p2.hp <= 16, `Full Guard should cut bot asteroid to <=16 dmg, took ${p2.maxHp - p2.hp}`);
assert(b2.hp > 0 && b2.hp <= b2.maxHp / 2, `player asteroid should leave bot at <=half HP, bot hp=${b2.hp}`);
units = t2.end;

// Retry path: Kogetsu dragged to swing before arrival -> warned, still submittable, bot survives, turn 4 re-teaches turn 3.
const early = { ...blk("move", "move", 1.5, { x: b2.pos.x + 1, y: b2.pos.y + 0.5 }) };
const whiff = run(units, 3, [early, blk("kogetsu", "action", 0, b2.pos, BOT_ID)]);
const whiffGate = tutorialStep(3, { ...units[0], blocks: [early, blk("kogetsu", "action", 0, b2.pos, BOT_ID)] }, b2);
assert(whiff.step === "T3_SUBMIT" && /will miss/.test(whiffGate.hint ?? ""), "early Kogetsu should warn but stay submittable");
assert(!whiff.end.find((u) => u.id === BOT_ID)!.bailed, "early Kogetsu must not bail the bot out");
const retryGate = tutorialStep(4, { ...whiff.end[0], blocks: [] }, whiff.end.find((u) => u.id === BOT_ID)!);
assert(retryGate.step === "T3_TAP_MOVE" && /still standing/.test(retryGate.hint ?? ""), "turn 4 should restart the turn-3 lesson with a retry hint");

const t3 = run(units, 3, [blk("move", "move", 0, { x: b2.pos.x + 1, y: b2.pos.y + 0.5 }), blk("kogetsu", "action", 0, b2.pos, BOT_ID)]);
assert(t3.step === "T3_SUBMIT", "turn 3 plan should unlock submit");
assert(t3.end.find((u) => u.id === BOT_ID)!.bailed, "kogetsu should bail the bot out on turn 3");
assert(!t3.end.find((u) => u.team === 0)!.bailed, "player must survive");
console.log("PASS tutorial script: 3 turns, block + counter + parallel melee bail-out");
