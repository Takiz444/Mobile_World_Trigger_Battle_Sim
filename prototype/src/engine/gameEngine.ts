import districtsRaw from "@/data/tokyoDistricts.json";

export type RangeBand = "close" | "mid" | "long";
export type LaneKind = "move" | "action";
export type VisState = "sight" | "radar" | "hidden";
export type BotDifficulty = "rookie" | "standard" | "arank";

export interface DistrictData {
  id: string;
  name: string;
  area: string;
  metersPerUnit: number;
  bounds: { w: number; h: number };
  zone: [number, number][];
  // [cx, cy, w, d, angleRad, floors]
  buildings: [number, number, number, number, number, number][];
  // [width, [[x, y], ...]]
  roads: [number, [number, number][]][];
  // [cx, cy, l, w, angleRad]
  markings: [number, number, number, number, number][];
}

export const TOKYO_DISTRICTS: DistrictData[] = districtsRaw as unknown as DistrictData[];

export function getDistrict(id: string): DistrictData {
  return TOKYO_DISTRICTS.find((d) => d.id === id) || TOKYO_DISTRICTS[2] || TOKYO_DISTRICTS[0];
}

export interface TriggerDef {
  id: string;
  name: string;
  lane: LaneKind;
  trionCost: number;
  equipCost: number;
  duration: number;
  resizable?: boolean;
  rangeBand: RangeBand | "self";
  rangeMeters: number;
  power: number;
  kind: "move" | "jump" | "look" | "wait" | "melee" | "ranged" | "shield" | "stealth" | "utility";
  shortNote: string;
  accent: string;
  curved?: boolean;
  homing?: boolean;
  piercing?: boolean;
  flexible?: boolean;
  guard?: boolean;
  accuracyBonus?: number;
  effect?: "weight";
}

export const TURN_DURATION = 6.0;
export const STEP = 0.05;
const HEX = 1.7320508075688772;

export const TRIGGERS: Record<string, TriggerDef> = {
  move: {
    id: "move",
    name: "Move",
    lane: "move",
    trionCost: 0,
    equipCost: 0,
    duration: 1.8,
    resizable: true,
    rangeBand: "self",
    rangeMeters: 14,
    power: 0,
    kind: "move",
    shortNote: "Advance on streets or across connected roofs",
    accent: "#10b981",
  },
  grasshopper: {
    id: "grasshopper",
    name: "Grasshopper",
    lane: "move",
    trionCost: 12,
    equipCost: 15,
    duration: 0.6,
    rangeBand: "close",
    rangeMeters: 9.5,
    power: 0,
    kind: "jump",
    shortNote: "Spring-pad rooftop leap (up to 9.5 m)",
    accent: "#14b8a6",
  },
  wait: {
    id: "wait",
    name: "Wait",
    lane: "move",
    trionCost: 0,
    equipCost: 0,
    duration: 1.0,
    resizable: true,
    rangeBand: "self",
    rangeMeters: 0,
    power: 0,
    kind: "wait",
    shortNote: "Hold position to sync Full Guard or ambush",
    accent: "#64748b",
  },
  look: {
    id: "look",
    name: "Look",
    lane: "action",
    trionCost: 0,
    equipCost: 0,
    duration: 0.3,
    rangeBand: "self",
    rangeMeters: 24,
    power: 0,
    kind: "look",
    shortNote: "Re-aim vision cone & directional shield arc",
    accent: "#94a3b8",
  },
  kogetsu: {
    id: "kogetsu",
    name: "Kogetsu",
    lane: "action",
    trionCost: 20,
    equipCost: 20,
    duration: 1.8,
    rangeBand: "close",
    rangeMeters: 4.5,
    power: 6,
    kind: "melee",
    shortNote: "Heavy blade cleave · high base damage",
    accent: "#ef4444",
  },
  scorpion: {
    id: "scorpion",
    name: "Scorpion",
    lane: "action",
    trionCost: 15,
    equipCost: 15,
    duration: 1.6,
    rangeBand: "close",
    rangeMeters: 4.2,
    power: 4,
    kind: "melee",
    flexible: true,
    shortNote: "Flexible morph blade · bypasses partial Shield",
    accent: "#f97316",
  },
  raygust: {
    id: "raygust",
    name: "Raygust",
    lane: "action",
    trionCost: 15,
    equipCost: 15,
    duration: 1.2,
    rangeBand: "close",
    rangeMeters: 4.0,
    power: 3,
    kind: "melee",
    guard: true,
    shortNote: "Armored blade · guards while attacking",
    accent: "#06b6d4",
  },
  asteroid: {
    id: "asteroid",
    name: "Asteroid",
    lane: "action",
    trionCost: 18,
    equipCost: 20,
    duration: 1.8,
    rangeBand: "mid",
    rangeMeters: Math.round(5 * HEX * 2.1),
    power: 5,
    kind: "ranged",
    shortNote: "Direct Trion cube volley (Mid)",
    accent: "#38bdf8",
  },
  viper: {
    id: "viper",
    name: "Viper",
    lane: "action",
    trionCost: 20,
    equipCost: 20,
    duration: 1.8,
    rangeBand: "mid",
    rangeMeters: Math.round(5 * HEX * 2.1),
    power: 4,
    kind: "ranged",
    curved: true,
    shortNote: "Curved trajectory · bends around buildings!",
    accent: "#0284c7",
  },
  hound: {
    id: "hound",
    name: "Hound",
    lane: "action",
    trionCost: 20,
    equipCost: 20,
    duration: 1.8,
    rangeBand: "mid",
    rangeMeters: Math.round(6 * HEX * 2.1),
    power: 4,
    kind: "ranged",
    homing: true,
    accuracyBonus: 0.15,
    shortNote: "Homing pursuit cubes · tracks moving targets",
    accent: "#0ea5e9",
  },
  lead_bullet: {
    id: "lead_bullet",
    name: "Lead Bullet",
    lane: "action",
    trionCost: 12,
    equipCost: 10,
    duration: 1.2,
    rangeBand: "mid",
    rangeMeters: Math.round(5 * HEX * 2.0),
    power: 0,
    kind: "ranged",
    piercing: true,
    effect: "weight",
    shortNote: "Pierces Shield · pins target movement for 3.0s",
    accent: "#64748b",
  },
  spider: {
    id: "spider",
    name: "Spider",
    lane: "action",
    trionCost: 14,
    equipCost: 15,
    duration: 1.2,
    rangeBand: "mid",
    rangeMeters: 12,
    power: 0,
    kind: "utility",
    shortNote: "Strings wire trap (+20% DEF & +10% evade for team)",
    accent: "#22d3ee",
  },
  egret: {
    id: "egret",
    name: "Egret",
    lane: "action",
    trionCost: 20,
    equipCost: 20,
    duration: 1.8,
    rangeBand: "long",
    rangeMeters: Math.round(10 * HEX * 2.2),
    power: 5,
    kind: "ranged",
    accuracyBonus: 0.05,
    shortNote: "High-accuracy Sniper rifle (Long range)",
    accent: "#f59e0b",
  },
  ibis: {
    id: "ibis",
    name: "Ibis",
    lane: "action",
    trionCost: 28,
    equipCost: 25,
    duration: 2.4,
    rangeBand: "long",
    rangeMeters: Math.round(9 * HEX * 2.2),
    power: 8,
    kind: "ranged",
    piercing: true,
    shortNote: "Heavy Sniper cannon · pierces Shields",
    accent: "#eab308",
  },
  shield: {
    id: "shield",
    name: "Shield",
    lane: "action",
    trionCost: 10,
    equipCost: 10,
    duration: 1.6,
    resizable: true,
    rangeBand: "self",
    rangeMeters: 0,
    power: 0,
    kind: "shield",
    shortNote: "Frontal guard (standing still = 1.5× Full Guard)",
    accent: "#38bdf8",
  },
  bagworm: {
    id: "bagworm",
    name: "Bagworm",
    lane: "action",
    trionCost: 10,
    equipCost: 10,
    duration: 0.6,
    rangeBand: "self",
    rangeMeters: 0,
    power: 0,
    kind: "stealth",
    shortNote: "Hides from enemy radar until close or attacking",
    accent: "#a855f7",
  },
};

export const EQUIPABLE_TRIGGER_IDS = [
  "kogetsu",
  "scorpion",
  "raygust",
  "asteroid",
  "viper",
  "hound",
  "lead_bullet",
  "egret",
  "ibis",
  "shield",
  "bagworm",
  "grasshopper",
  "spider",
];

export interface PlannedBlock {
  id: string;
  triggerId: string;
  lane: LaneKind;
  start: number;
  duration: number;
  target: { x: number; y: number };
  targetUnitId?: string;
}

export interface UnitState {
  id: string;
  team: 0 | 1;
  code: string;
  roleTitle: string;
  rangeBand: RangeBand;
  rangeLabel: string;
  rangeMeters: [number, number];
  shortDescriptor: string;
  accent: string;
  hp: number;
  maxHp: number;
  trion: number;
  maxTrion: number;
  speed: number;
  attackRating: number;
  defenseRating: number;
  mobilityRating: number;
  talents: { stamina: number; hp: number; atk: number };
  mainSlots: string[];
  subSlots: string[];
  pos: { x: number; y: number };
  level: number; // 0 = street, >0 = rooftop floor height
  facingDeg: number;
  bailed: boolean;
  stealthActive: boolean;
  shieldActive: boolean;
  fullGuard: boolean;
  weightTime: number;
  blocks: PlannedBlock[];
}

export interface SpiderWire {
  id: string;
  team: 0 | 1;
  x: number;
  y: number;
  level: number;
}

export interface CombatEvent {
  t: number;
  phase: "state" | "move" | "attack" | "resolution";
  text: string;
  actorId?: string;
  targetId?: string;
  damage?: number;
  bailout?: boolean;
}

export interface FxEvent {
  tStart: number;
  tEnd: number;
  kind: "beam" | "curved" | "homing" | "melee" | "impact" | "bailout" | "wire" | "jump";
  from: { x: number; y: number };
  to: { x: number; y: number };
  color: string;
  label?: string;
}

export interface PlaybackUnitSnapshot {
  id: string;
  team: 0 | 1;
  x: number;
  y: number;
  level: number;
  elevation: number;
  facingDeg: number;
  hp: number;
  bailed: boolean;
  shieldActive: boolean;
  fullGuard: boolean;
  stealthActive: boolean;
  weightTime: number;
}

export interface TurnPlayback {
  frames: { t: number; units: PlaybackUnitSnapshot[]; vis: Record<string, VisState> }[];
  events: CombatEvent[];
  fx: FxEvent[];
  endUnits: UnitState[];
  wires: SpiderWire[];
  statsDelta: { playerHits: number; playerDmg: number; enemyBailouts: number; playerBailouts: number };
}

export interface MatchStats {
  playerHits: number;
  playerDmg: number;
  enemyBailouts: number;
  playerBailouts: number;
}

export interface GameSnapshot {
  screen: "welcome" | "squad" | "battle";
  districtId: string;
  difficulty: BotDifficulty;
  turn: number;
  maxTurns: number;
  units: UnitState[];
  wires: SpiderWire[];
  activeUnitId: string;
  selectedBlockId: string | null;
  scrubTime: number;
  combatLog: string[];
  outcome: "ongoing" | "victory" | "defeat" | "draw";
  stats: MatchStats;
  squadCarouselIdx: number;
}

// --- Deterministic PRNG (Mulberry32) ---
function createRng(seed: number) {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// --- Geometry & 3D Ray-vs-Oriented-Box Line of Sight ---
export function floorsAt(district: DistrictData, x: number, y: number): number {
  let maxFl = 0;
  for (const b of district.buildings) {
    const [cx, cy, w, d, ang, fl] = b;
    const dx = x - cx;
    const dy = y - cy;
    const ca = Math.cos(-ang);
    const sa = Math.sin(-ang);
    const lx = dx * ca - dy * sa;
    const ly = dx * sa + dy * ca;
    if (Math.abs(lx) <= w * 0.5 && Math.abs(ly) <= d * 0.5) {
      if (fl > maxFl) maxFl = fl;
    }
  }
  return maxFl;
}

function segmentOverlapBox(
  b: [number, number, number, number, number, number],
  ax: number,
  ay: number,
  az: number,
  bx: number,
  by: number,
  bz: number
): boolean {
  const [cx, cy, w, d, ang, fl] = b;
  const ca = Math.cos(-ang);
  const sa = Math.sin(-ang);
  const dax = ax - cx, day = ay - cy;
  const dbx = bx - cx, dby = by - cy;
  const x0 = dax * ca - day * sa;
  const y0 = dax * sa + day * ca;
  const x1 = dbx * ca - dby * sa;
  const y1 = dbx * sa + dby * ca;

  const hw = w * 0.5;
  const hd = d * 0.5;
  let t0 = 0;
  let t1 = 1;

  const clip = (p0: number, p1: number, lo: number, hi: number): boolean => {
    const dp = p1 - p0;
    if (Math.abs(dp) < 1e-8) return p0 >= lo && p0 <= hi;
    let a = (lo - p0) / dp;
    let c = (hi - p0) / dp;
    if (a > c) {
      const tmp = a;
      a = c;
      c = tmp;
    }
    if (a > t0) t0 = a;
    if (c < t1) t1 = c;
    return t0 <= t1;
  };

  if (!clip(x0, x1, -hw, hw)) return false;
  if (!clip(y0, y1, -hd, hd)) return false;
  if (!clip(az, bz, 0, fl)) return false;
  // Ignore endpoint graze / standing on the roof of the same building
  return t1 - t0 > 0.03 && t0 > 0.02 && t1 < 0.98;
}

export function hasLos(
  district: DistrictData,
  ax: number,
  ay: number,
  aLevel: number,
  bx: number,
  by: number,
  bLevel: number
): boolean {
  const az = aLevel + 0.8;
  const bz = bLevel + 0.5;
  const minX = Math.min(ax, bx) - 10;
  const maxX = Math.max(ax, bx) + 10;
  const minY = Math.min(ay, by) - 10;
  const maxY = Math.max(ay, by) + 10;
  for (const b of district.buildings) {
    if (b[0] < minX || b[0] > maxX || b[1] < minY || b[1] > maxY) continue;
    if (segmentOverlapBox(b, ax, ay, az, bx, by, bz)) return false;
  }
  return true;
}

function angleDiffDeg(a: number, b: number): number {
  let d = ((b - a + 540) % 360) - 180;
  return Math.abs(d);
}

export function sightProfileMeters(u: UnitState): { detectM: number; sightM: number; halfDeg: number } {
  const hasScope = [...u.mainSlots, ...u.subSlots].some((id) => id === "egret" || id === "ibis");
  const baseSight = (hasScope ? 12 : 9) * HEX * 1.45;
  return {
    detectM: 2.4 * HEX * 1.4,
    sightM: baseSight + Math.min(u.level, 4) * 2.2,
    halfDeg: 45,
  };
}

export function computeTeamVisibility(
  district: DistrictData,
  units: UnitState[],
  viewerTeam: 0 | 1
): Record<string, VisState> {
  const out: Record<string, VisState> = {};
  const friends = units.filter((u) => u.team === viewerTeam && !u.bailed);
  const enemies = units.filter((u) => u.team !== viewerTeam);
  const mPerU = district.metersPerUnit;

  for (const en of enemies) {
    if (en.bailed) {
      out[en.id] = "sight";
      continue;
    }
    let seen = false;
    let near = false;
    for (const fr of friends) {
      const distM = Math.hypot(en.pos.x - fr.pos.x, en.pos.y - fr.pos.y) * mPerU;
      if (distM <= 3.0 * HEX * 1.4) near = true;
      if (!seen) {
        const prof = sightProfileMeters(fr);
        const angTo = (Math.atan2(en.pos.y - fr.pos.y, en.pos.x - fr.pos.x) * 180) / Math.PI;
        const inVol =
          distM <= prof.detectM ||
          (distM <= prof.sightM && angleDiffDeg(fr.facingDeg, angTo) <= prof.halfDeg);
        if (inVol && hasLos(district, fr.pos.x, fr.pos.y, fr.level, en.pos.x, en.pos.y, en.level)) {
          seen = true;
        }
      }
    }
    if (en.stealthActive) {
      out[en.id] = near && seen ? "sight" : near ? "radar" : "hidden";
    } else {
      out[en.id] = seen ? "sight" : "radar";
    }
  }
  return out;
}

// --- Unit Construction (Range-Based World Trigger Roster) ---
export function getEquipTrionUsed(u: UnitState): number {
  return [...u.mainSlots, ...u.subSlots].reduce((s, id) => s + (TRIGGERS[id]?.equipCost || 0), 0);
}

export function getPlannedTrionCost(u: UnitState): number {
  return u.blocks.reduce((s, b) => s + (TRIGGERS[b.triggerId]?.trionCost || 0), 0);
}

export function getUnitDeckIds(u: UnitState): string[] {
  const s = new Set<string>(["move", "look", "wait"]);
  for (const id of [...u.mainSlots, ...u.subSlots]) {
    if (id && TRIGGERS[id]) s.add(id);
  }
  return Array.from(s);
}

export function applyTalents(u: UnitState): UnitState {
  const maxHp = 100 + u.talents.hp * 10;
  return {
    ...u,
    maxHp,
    hp: Math.min(maxHp, u.hp || maxHp),
    speed: Number((2.4 + u.talents.stamina * 0.25).toFixed(2)),
    attackRating: 10 + u.talents.atk * 3,
    defenseRating: 7 + u.talents.hp,
    mobilityRating: 5 + u.talents.stamina * 2,
  };
}

export function createDefaultSquad(team: 0 | 1, district: DistrictData): UnitState[] {
  const isP = team === 0;
  const sign = isP ? 1 : -1;
  const spawns = [
    { x: -11 * sign, y: 8 * sign },
    { x: 1 * sign, y: 12 * sign },
    { x: -15 * sign, y: -2 * sign },
  ];
  const facing = isP ? -35 : 145;

  const base: UnitState[] = [
    applyTalents({
      id: isP ? "p_atk" : "e_atk",
      team,
      code: isP ? "ATK" : "B-01",
      roleTitle: isP ? "Close-Range Attacker" : "Bot Close Attacker",
      rangeBand: "close",
      rangeLabel: "CLOSE · 0–6 m",
      rangeMeters: [0, 6],
      shortDescriptor:
        "Frontline blade duelist. Flanks alleys & rooftops with Bagworm + Grasshopper and finishes inside 6 m with Kogetsu & Scorpion.",
      accent: "#10b981",
      hp: 110,
      maxHp: 110,
      trion: 100,
      maxTrion: 100,
      speed: 2.65,
      attackRating: 13,
      defenseRating: 8,
      mobilityRating: 7,
      talents: { stamina: 1, hp: 1, atk: 1 },
      mainSlots: ["kogetsu", "scorpion", "shield", "bagworm"],
      subSlots: ["shield", "grasshopper", "", ""],
      pos: spawns[0],
      level: floorsAt(district, spawns[0].x, spawns[0].y),
      facingDeg: facing,
      bailed: false,
      stealthActive: false,
      shieldActive: false,
      fullGuard: false,
      weightTime: 0,
      blocks: [],
    }),
    applyTalents({
      id: isP ? "p_sht" : "e_sht",
      team,
      code: isP ? "SHT" : "B-02",
      roleTitle: isP ? "Mid-Range Shooter" : "Bot Mid Shooter",
      rangeBand: "mid",
      rangeLabel: "MID · 6–16 m",
      rangeMeters: [6, 16],
      shortDescriptor:
        "Mid-lane fire control & area denial. Curves Viper/Hound volleys around buildings and pins targets with Lead Bullet & Spider wires.",
      accent: "#38bdf8",
      hp: 110,
      maxHp: 110,
      trion: 100,
      maxTrion: 100,
      speed: 2.65,
      attackRating: 13,
      defenseRating: 8,
      mobilityRating: 7,
      talents: { stamina: 1, hp: 1, atk: 1 },
      mainSlots: ["asteroid", "hound", "viper", "spider"],
      subSlots: ["shield", "lead_bullet", "", ""],
      pos: spawns[1],
      level: floorsAt(district, spawns[1].x, spawns[1].y),
      facingDeg: facing - 20,
      bailed: false,
      stealthActive: false,
      shieldActive: false,
      fullGuard: false,
      weightTime: 0,
      blocks: [],
    }),
    applyTalents({
      id: isP ? "p_snp" : "e_snp",
      team,
      code: isP ? "SNP" : "B-03",
      roleTitle: isP ? "Long-Range Sniper" : "Bot Long Sniper",
      rangeBand: "long",
      rangeLabel: "LONG · 16–32 m",
      rangeMeters: [16, 32],
      shortDescriptor:
        "Rooftop overwatch specialist. Uses elevation for extended sightlines and pierces defenses from 16–32 m with Egret & Ibis.",
      accent: "#f59e0b",
      hp: 110,
      maxHp: 110,
      trion: 100,
      maxTrion: 100,
      speed: 2.4,
      attackRating: 16,
      defenseRating: 8,
      mobilityRating: 5,
      talents: { stamina: 0, hp: 1, atk: 2 },
      mainSlots: ["egret", "ibis", "shield", "bagworm"],
      subSlots: ["shield", "grasshopper", "", ""],
      pos: spawns[2],
      level: floorsAt(district, spawns[2].x, spawns[2].y),
      facingDeg: facing + 15,
      bailed: false,
      stealthActive: false,
      shieldActive: false,
      fullGuard: false,
      weightTime: 0,
      blocks: [],
    }),
  ];

  // Turn-1 starter plan closes the gap (squads spawn 35-60 m apart, beyond every attack's reach),
  // so the first Execute shows movement and stealth instead of a log full of "out of range".
  if (isP) {
    base[0].blocks = [
      { id: "init_a1", triggerId: "move", lane: "move", start: 0, duration: 1.8, target: { x: -4, y: 2 } },
      { id: "init_a2", triggerId: "grasshopper", lane: "move", start: 1.8, duration: 0.6, target: { x: 1, y: -3 } },
      { id: "init_a3", triggerId: "bagworm", lane: "action", start: 0.0, duration: 0.6, target: { x: -4, y: 2 } },
    ];
    base[1].blocks = [
      { id: "init_s1", triggerId: "move", lane: "move", start: 0, duration: 1.6, target: { x: 4, y: 6 } },
      { id: "init_s3", triggerId: "shield", lane: "action", start: 1.6, duration: 1.6, target: { x: 1, y: -11 } },
    ];
    base[2].blocks = [
      { id: "init_n1", triggerId: "bagworm", lane: "action", start: 0, duration: 0.6, target: spawns[2] },
    ];
  }
  return base;
}

// --- Live Scrub Preview Evaluator (Planning Phase) ---
export interface PreviewState {
  x: number;
  y: number;
  level: number;
  elevation: number;
  facingDeg: number;
  shieldActive: boolean;
  stealthActive: boolean;
  activeBlock: PlannedBlock | null;
  actionProgress: number;
  path: { x: number; y: number; jump?: boolean; blockId?: string }[];
}

export function evaluateUnitPreview(unit: UnitState, t: number, district: DistrictData): PreviewState {
  const moves = unit.blocks.filter((b) => b.lane === "move").sort((a, b) => a.start - b.start);
  const acts = unit.blocks.filter((b) => b.lane === "action").sort((a, b) => a.start - b.start);

  let x = unit.pos.x;
  let y = unit.pos.y;
  let elevation = 0;
  let facingDeg = unit.facingDeg;
  const path: PreviewState["path"] = [{ x, y }];

  let px = x;
  let py = y;
  for (const b of moves) {
    if (b.triggerId === "wait") continue;
    const isJump = b.triggerId === "grasshopper";
    path.push({ x: b.target.x, y: b.target.y, jump: isJump, blockId: b.id });
    if (t >= b.start + b.duration) {
      x = b.target.x;
      y = b.target.y;
      if (Math.hypot(x - px, y - py) > 0.2) facingDeg = (Math.atan2(y - py, x - px) * 180) / Math.PI;
    } else if (t > b.start) {
      const f = (t - b.start) / Math.max(0.05, b.duration);
      x = px + (b.target.x - px) * f;
      y = py + (b.target.y - py) * f;
      if (isJump) elevation = Math.sin(f * Math.PI);
      if (Math.hypot(b.target.x - px, b.target.y - py) > 0.2) {
        facingDeg = (Math.atan2(b.target.y - py, b.target.x - px) * 180) / Math.PI;
      }
    }
    px = b.target.x;
    py = b.target.y;
  }

  let shieldActive = false;
  let stealthActive = false;
  let activeBlock: PlannedBlock | null = null;
  let actionProgress = 0;

  for (const b of acts) {
    const def = TRIGGERS[b.triggerId];
    if (!def) continue;
    if (t >= b.start && t <= b.start + b.duration) {
      activeBlock = b;
      actionProgress = (t - b.start) / Math.max(0.05, b.duration);
      if (def.kind === "shield" || def.guard) shieldActive = true;
      if (def.kind === "stealth") stealthActive = true;
      if (Math.hypot(b.target.x - x, b.target.y - y) > 0.3) {
        facingDeg = (Math.atan2(b.target.y - y, b.target.x - x) * 180) / Math.PI;
      }
    } else if (t > b.start + b.duration) {
      if (def.kind === "stealth") stealthActive = true;
      if (def.kind === "look" && Math.hypot(b.target.x - x, b.target.y - y) > 0.3) {
        facingDeg = (Math.atan2(b.target.y - y, b.target.x - x) * 180) / Math.PI;
      }
    }
  }

  return {
    x,
    y,
    level: floorsAt(district, x, y),
    elevation,
    facingDeg,
    shieldActive,
    stealthActive,
    activeBlock,
    actionProgress,
    path,
  };
}

// --- Tactical AI Bot Plan Generator ---
export function generateBotPlans(
  units: UnitState[],
  district: DistrictData,
  turn: number,
  difficulty: BotDifficulty
): UnitState[] {
  const rng = createRng(turn * 7919 + district.id.length * 131);
  const players = units.filter((u) => u.team === 0 && !u.bailed);
  const bots = units.filter((u) => u.team === 1);

  const botPlans = bots.map((bot) => {
    if (bot.bailed || players.length === 0) return { ...bot, blocks: [] };
    const sorted = [...players].sort(
      (a, b) => Math.hypot(a.pos.x - bot.pos.x, a.pos.y - bot.pos.y) - Math.hypot(b.pos.x - bot.pos.x, b.pos.y - bot.pos.y)
    );
    const tgt = sorted[0];
    const dx = tgt.pos.x - bot.pos.x;
    const dy = tgt.pos.y - bot.pos.y;
    const distU = Math.max(0.1, Math.hypot(dx, dy));
    const distM = distU * district.metersPerUnit;
    const ang = Math.atan2(dy, dx);
    const blocks: PlannedBlock[] = [];

    const wantDistM = bot.rangeBand === "close" ? 4.5 : bot.rangeBand === "mid" ? 13 : 24;
    const moveDir = distM > wantDistM + 2 ? 1 : distM < wantDistM - 4 ? -0.7 : 0.25;
    const strafe = (rng() - 0.5) * 1.1;
    const stepU = Math.min(5.5, Math.max(2.2, Math.abs(distM - wantDistM) / district.metersPerUnit));
    const mx = Number(Math.max(-22, Math.min(22, bot.pos.x + Math.cos(ang + strafe) * stepU * moveDir)).toFixed(2));
    const my = Number(Math.max(-18, Math.min(18, bot.pos.y + Math.sin(ang + strafe) * stepU * moveDir)).toFixed(2));

    blocks.push({
      id: `bot_m_${bot.id}_${turn}`,
      triggerId: "move",
      lane: "move",
      start: 0,
      duration: 2.0,
      target: { x: mx, y: my },
    });

    if (bot.rangeBand === "close" && distM > 8 && difficulty !== "rookie") {
      const jx = Number((mx + Math.cos(ang) * 3.5).toFixed(2));
      const jy = Number((my + Math.sin(ang) * 3.5).toFixed(2));
      blocks.push({
        id: `bot_j_${bot.id}_${turn}`,
        triggerId: "grasshopper",
        lane: "move",
        start: 2.0,
        duration: 0.6,
        target: { x: jx, y: jy },
      });
    }

    // Choose attack trigger
    const atkTrigger =
      bot.rangeBand === "close"
        ? rng() > 0.45
          ? "kogetsu"
          : "scorpion"
        : bot.rangeBand === "mid"
          ? rng() > 0.5
            ? "viper"
            : rng() > 0.4
              ? "hound"
              : "asteroid"
          : rng() > 0.35
            ? "egret"
            : "ibis";

    const atkStart = bot.rangeBand === "close" ? 2.6 : 1.4;
    const atkDef = TRIGGERS[atkTrigger];
    blocks.push({
      id: `bot_a_${bot.id}_${turn}`,
      triggerId: atkTrigger,
      lane: "action",
      start: atkStart,
      duration: atkDef.duration,
      target: { x: tgt.pos.x, y: tgt.pos.y },
      targetUnitId: tgt.id,
    });

    if (difficulty !== "rookie" && atkStart + atkDef.duration + 1.4 <= TURN_DURATION) {
      blocks.push({
        id: `bot_sh_${bot.id}_${turn}`,
        triggerId: "shield",
        lane: "action",
        start: Number((atkStart + atkDef.duration + 0.1).toFixed(1)),
        duration: 1.5,
        target: { x: tgt.pos.x, y: tgt.pos.y },
      });
    }
    return { ...bot, blocks };
  });

  return [...units.filter((u) => u.team === 0), ...botPlans];
}

// --- Full Deterministic 0.05s TurnEngine Resolver ---
export function simulateTurn(
  inputUnits: UnitState[],
  inputWires: SpiderWire[],
  district: DistrictData,
  turn: number
): TurnPlayback {
  const rng = createRng(turn * 104729 + 42);
  const units: UnitState[] = inputUnits.map((u) => ({
    ...u,
    pos: { ...u.pos },
    stealthActive: false,
    shieldActive: false,
    fullGuard: false,
    blocks: u.blocks.map((b) => ({ ...b, target: { ...b.target } })),
  }));
  const wires: SpiderWire[] = inputWires.map((w) => ({ ...w }));
  const events: CombatEvent[] = [];
  const fx: FxEvent[] = [];
  const frames: TurnPlayback["frames"] = [];
  const doneActions = new Set<string>();
  const statsDelta = { playerHits: 0, playerDmg: 0, enemyBailouts: 0, playerBailouts: 0 };

  const mPerU = district.metersPerUnit;
  const moveStartPos = new Map<string, { x: number; y: number }>();

  const onTeamWire = (u: UnitState) =>
    wires.some((w) => w.team === u.team && Math.hypot(w.x - u.pos.x, w.y - u.pos.y) * mPerU <= 3.5);

  const steps = Math.round(TURN_DURATION / STEP);
  for (let si = 0; si <= steps; si++) {
    const t = Number((si * STEP).toFixed(2));
    const tPrev = Number(Math.max(0, t - STEP).toFixed(2));

    // 1. State Phase (Look / Bagworm / Spider finishing in (tPrev, t])
    for (const u of units) {
      if (u.bailed) continue;
      for (const b of u.blocks) {
        if (b.lane !== "action" || doneActions.has(b.id)) continue;
        const end = b.start + b.duration;
        if (end > tPrev + 1e-6 && end <= t + 1e-6) {
          const def = TRIGGERS[b.triggerId];
          if (!def) continue;
          if (def.kind === "look") {
            doneActions.add(b.id);
            u.facingDeg = (Math.atan2(b.target.y - u.pos.y, b.target.x - u.pos.x) * 180) / Math.PI;
            events.push({ t, phase: "state", text: `[${t.toFixed(1)}s] ${u.code} locks watch arc`, actorId: u.id });
          } else if (def.kind === "stealth") {
            doneActions.add(b.id);
            u.stealthActive = true;
            events.push({ t, phase: "state", text: `[${t.toFixed(1)}s] ${u.code} activates Bagworm (off radar)`, actorId: u.id });
          } else if (def.kind === "utility" && def.id === "spider") {
            doneActions.add(b.id);
            wires.push({ id: `w_${turn}_${u.id}_${t}`, team: u.team, x: b.target.x, y: b.target.y, level: u.level });
            fx.push({ tStart: t, tEnd: t + 0.6, kind: "wire", from: { ...u.pos }, to: { ...b.target }, color: def.accent });
            events.push({ t, phase: "state", text: `[${t.toFixed(1)}s] ${u.code} strings Spider wire zone`, actorId: u.id });
          }
        }
      }
    }

    // 2. Movement Phase (simultaneous advance, Lead Bullet weight lock freezes movement)
    const movingSet = new Set<string>();
    const elevMap = new Map<string, number>();
    for (const u of units) {
      if (u.bailed) continue;
      if (u.weightTime > 0) {
        u.weightTime = Math.max(0, u.weightTime - STEP);
        continue;
      }
      const activeMove = u.blocks.find(
        (b) => b.lane === "move" && b.triggerId !== "wait" && t > b.start && t <= b.start + b.duration + 1e-6
      );
      if (activeMove) {
        if (!moveStartPos.has(activeMove.id)) {
          moveStartPos.set(activeMove.id, { ...u.pos });
          if (activeMove.triggerId === "grasshopper") {
            fx.push({ tStart: activeMove.start, tEnd: activeMove.start + activeMove.duration, kind: "jump", from: { ...u.pos }, to: { ...activeMove.target }, color: "#14b8a6" });
            events.push({ t, phase: "move", text: `[${t.toFixed(1)}s] ${u.code} leaps with Grasshopper`, actorId: u.id });
          }
        }
        const orig = moveStartPos.get(activeMove.id)!;
        const frac = Math.min(1, (t - activeMove.start) / Math.max(0.05, activeMove.duration));
        const nx = orig.x + (activeMove.target.x - orig.x) * frac;
        const ny = orig.y + (activeMove.target.y - orig.y) * frac;
        if (Math.hypot(nx - u.pos.x, ny - u.pos.y) > 0.005) {
          u.facingDeg = (Math.atan2(ny - u.pos.y, nx - u.pos.x) * 180) / Math.PI;
          movingSet.add(u.id);
        }
        u.pos.x = nx;
        u.pos.y = ny;
        u.level = floorsAt(district, nx, ny);
        if (activeMove.triggerId === "grasshopper") {
          elevMap.set(u.id, Math.sin(frac * Math.PI));
        }
      }
    }

    // 3. Defense Phase (Shield / Raygust Guard / Full Guard when stationary)
    for (const u of units) {
      if (u.bailed) {
        u.shieldActive = false;
        u.fullGuard = false;
        continue;
      }
      let hasShield = false;
      let hasGuardBlade = false;
      for (const b of u.blocks) {
        if (b.lane !== "action") continue;
        if (t > b.start && t <= b.start + b.duration + 1e-6) {
          const def = TRIGGERS[b.triggerId];
          if (def?.kind === "shield") hasShield = true;
          if (def?.guard) hasGuardBlade = true;
        }
      }
      u.shieldActive = hasShield || hasGuardBlade;
      u.fullGuard = hasShield && !movingSet.has(u.id);
    }

    // 4. Attack & Resolution Phase (Simultaneous!)
    const vis0 = computeTeamVisibility(district, units, 0);
    const vis1 = computeTeamVisibility(district, units, 1);
    const pendingHits: { target: UnitState; dmg: number; effect?: "weight"; attacker: UnitState; card: TriggerDef }[] = [];

    for (const u of units) {
      if (u.bailed) continue;
      for (const b of u.blocks) {
        if (b.lane !== "action" || doneActions.has(b.id)) continue;
        const def = TRIGGERS[b.triggerId];
        if (!def || (def.kind !== "melee" && def.kind !== "ranged")) continue;
        const end = b.start + b.duration;
        if (end > tPrev + 1e-6 && end <= t + 1e-6) {
          doneActions.add(b.id);
          if (u.stealthActive) {
            u.stealthActive = false;
            events.push({ t, phase: "attack", text: `[${t.toFixed(1)}s] ${u.code} breaks Bagworm to strike`, actorId: u.id });
          }

          const enemies = units.filter((e) => e.team !== u.team && !e.bailed);
          const chosen =
            enemies.find((e) => e.id === b.targetUnitId) ||
            enemies.sort(
              (a, c) =>
                Math.hypot(a.pos.x - b.target.x, a.pos.y - b.target.y) -
                Math.hypot(c.pos.x - b.target.x, c.pos.y - b.target.y)
            )[0];

          if (!chosen) continue;

          const distM = Math.hypot(chosen.pos.x - u.pos.x, chosen.pos.y - u.pos.y) * mPerU;
          const teamVis = u.team === 0 ? vis0 : vis1;
          const clearLos = def.curved || hasLos(district, u.pos.x, u.pos.y, u.level, chosen.pos.x, chosen.pos.y, chosen.level);

          if (distM > def.rangeMeters * 1.15) {
            events.push({ t, phase: "attack", text: `[${t.toFixed(1)}s] ${u.code}'s ${def.name} out of range (${distM.toFixed(0)}m)`, actorId: u.id });
            continue;
          }
          if (def.kind === "ranged" && teamVis[chosen.id] === "hidden") {
            events.push({ t, phase: "attack", text: `[${t.toFixed(1)}s] ${u.code} has no lock on ${chosen.code} (Bagworm)`, actorId: u.id });
            continue;
          }
          if (def.kind === "ranged" && !clearLos) {
            events.push({ t, phase: "attack", text: `[${t.toFixed(1)}s] ${u.code}'s ${def.name} blocked by building`, actorId: u.id });
            continue;
          }

          u.facingDeg = (Math.atan2(chosen.pos.y - u.pos.y, chosen.pos.x - u.pos.x) * 180) / Math.PI;
          fx.push({
            tStart: Math.max(0, t - 0.15),
            tEnd: Math.min(TURN_DURATION, t + 0.45),
            kind: def.kind === "melee" ? "melee" : def.curved ? "curved" : def.homing ? "homing" : "beam",
            from: { ...u.pos },
            to: { ...chosen.pos },
            color: def.accent,
            label: def.name,
          });

          // Exact TurnEngine hit chance
          let hitP = (def.kind === "melee" ? 0.95 : 0.9) + (def.accuracyBonus || 0);
          if (def.kind === "ranged" && movingSet.has(u.id)) hitP -= 0.15;
          if (chosen.weightTime <= 0) {
            let evade = chosen.mobilityRating * 0.02;
            if (onTeamWire(chosen)) evade += 0.1;
            if (def.kind === "ranged" && movingSet.has(chosen.id) && !def.homing) evade += 0.1;
            hitP -= evade;
          }
          hitP = Math.max(0.15, Math.min(0.98, hitP));

          if (rng() > hitP) {
            events.push({ t, phase: "attack", text: `[${t.toFixed(1)}s] ${u.code} misses ${chosen.code} (${def.name})`, actorId: u.id, targetId: chosen.id });
            continue;
          }

          if (def.effect === "weight") {
            pendingHits.push({ target: chosen, dmg: 0, effect: "weight", attacker: u, card: def });
            continue;
          }

          // Exact TurnEngine shield mitigation
          let defense = chosen.defenseRating * (onTeamWire(chosen) ? 1.2 : 1.0);
          let mit = 0;
          const incAng = (Math.atan2(u.pos.y - chosen.pos.y, u.pos.x - chosen.pos.x) * 180) / Math.PI;
          const inArc = angleDiffDeg(chosen.facingDeg, incAng) <= 90;
          if (chosen.fullGuard) {
            mit = def.piercing ? defense * 1.5 * 0.5 : defense * 1.5;
          } else if (chosen.shieldActive && inArc && !def.piercing && !def.flexible) {
            mit = defense;
          }
          const raw = u.attackRating + def.power * 3.5;
          const dmg = Math.max(4, Math.round(raw - mit));
          pendingHits.push({ target: chosen, dmg, attacker: u, card: def });
        }
      }
    }

    // Apply simultaneous hits
    for (const h of pendingHits) {
      if (h.target.bailed) continue;
      if (h.effect === "weight") {
        h.target.weightTime = 3.0;
        events.push({
          t,
          phase: "resolution",
          text: `[${t.toFixed(1)}s] ${h.attacker.code} tags ${h.target.code} with Lead Bullet (pinned 3s!)`,
          actorId: h.attacker.id,
          targetId: h.target.id,
        });
        continue;
      }
      h.target.hp = Math.max(0, h.target.hp - h.dmg);
      if (h.attacker.team === 0) {
        statsDelta.playerHits += 1;
        statsDelta.playerDmg += h.dmg;
      }
      fx.push({
        tStart: t,
        tEnd: Math.min(TURN_DURATION, t + 0.5),
        kind: h.target.hp <= 0 ? "bailout" : "impact",
        from: { ...h.target.pos },
        to: { ...h.target.pos },
        color: h.target.hp <= 0 ? "#ef4444" : h.card.accent,
        label: h.target.hp <= 0 ? "BAIL OUT!" : `-${h.dmg}`,
      });
      if (h.target.hp <= 0) {
        h.target.bailed = true;
        if (h.target.team === 1) statsDelta.enemyBailouts += 1;
        else statsDelta.playerBailouts += 1;
        events.push({
          t,
          phase: "resolution",
          text: `[${t.toFixed(1)}s] ${h.target.code} BAILS OUT after ${h.dmg} dmg from ${h.attacker.code}'s ${h.card.name}!`,
          actorId: h.attacker.id,
          targetId: h.target.id,
          damage: h.dmg,
          bailout: true,
        });
      } else {
        events.push({
          t,
          phase: "resolution",
          text: `[${t.toFixed(1)}s] ${h.attacker.code} hits ${h.target.code} (${h.card.name}) for ${h.dmg} dmg (${h.target.hp} HP)`,
          actorId: h.attacker.id,
          targetId: h.target.id,
          damage: h.dmg,
        });
      }
    }

    // Record playback frame every 0.1s (61 smooth keyframes)
    if (si % 2 === 0) {
      frames.push({
        t,
        vis: vis0,
        units: units.map((u) => ({
          id: u.id,
          team: u.team,
          x: Number(u.pos.x.toFixed(2)),
          y: Number(u.pos.y.toFixed(2)),
          level: u.level,
          elevation: elevMap.get(u.id) || 0,
          facingDeg: u.facingDeg,
          hp: u.hp,
          bailed: u.bailed,
          shieldActive: u.shieldActive,
          fullGuard: u.fullGuard,
          stealthActive: u.stealthActive,
          weightTime: u.weightTime,
        })),
      });
    }

    const pAlive = units.some((u) => u.team === 0 && !u.bailed);
    const eAlive = units.some((u) => u.team === 1 && !u.bailed);
    if (!pAlive || !eAlive) break;
  }

  // Replenish Trion slightly & clear planned blocks for next turn
  const endUnits = units.map((u) => {
    const spent = getPlannedTrionCost(u);
    return {
      ...u,
      trion: u.bailed ? 0 : Math.min(u.maxTrion, Math.max(25, u.trion - Math.round(spent * 0.35) + 30)),
      stealthActive: false,
      shieldActive: false,
      fullGuard: false,
      weightTime: 0,
      blocks: [],
    };
  });

  return { frames, events, fx, endUnits, wires, statsDelta };
}
