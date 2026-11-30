// Self-check: `bun src/engine/balance.check.ts`. Mirror match: the built-in AI plans for BOTH squads on every
// district x difficulty, through the real resolver. A playable prototype must let team 0 win some of these.
import { TOKYO_DISTRICTS, createDefaultSquad, generateBotPlans, simulateTurn, type BotDifficulty, type UnitState } from "@/engine/gameEngine";

const flip = (us: UnitState[]) => us.map((u) => ({ ...u, team: (1 - u.team) as 0 | 1 }));
const tally = { victory: 0, defeat: 0, draw: 0, ranOut: 0 };
const rows: string[] = [];

for (const d of TOKYO_DISTRICTS) {
  for (const diff of ["rookie", "standard", "arank"] as BotDifficulty[]) {
    let units = [...createDefaultSquad(0, d).map((u) => ({ ...u, blocks: [] })), ...createDefaultSquad(1, d)];
    let wires: Parameters<typeof simulateTurn>[1] = [];
    let result = "ranOut";
    let hits = 0;
    for (let turn = 1; turn <= 20; turn++) {
      const playerPlanned = flip(generateBotPlans(flip(units), d, turn + 1000, diff)); // AI plays team 0
      const both = generateBotPlans(playerPlanned, d, turn, diff);
      const pb = simulateTurn(both, wires, d, turn);
      hits += pb.statsDelta.playerHits;
      units = pb.endUnits;
      wires = pb.wires;
      const p = units.some((u) => u.team === 0 && !u.bailed), e = units.some((u) => u.team === 1 && !u.bailed);
      if (!p || !e) { result = !p && !e ? "draw" : p ? "victory" : "defeat"; break; }
    }
    tally[result as keyof typeof tally]++;
    rows.push(`${d.id}/${diff}: ${result} (player hits ${hits})`);
  }
}
console.log(rows.join("\n"));
console.log("TALLY", JSON.stringify(tally));
if (tally.victory === 0) { console.error("FAIL: team 0 never wins a mirror match"); process.exit(1); }
console.log("PASS: mirror matches are winnable");
