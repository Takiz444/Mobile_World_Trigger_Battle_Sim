import { useCallback, useEffect, useState } from "react";
import {
  createDefaultSquad,
  getDistrict,
  type BotDifficulty,
  type MatchStats,
  type SpiderWire,
  type UnitState,
} from "@/engine/gameEngine";
import { WelcomeScreen } from "@/game/WelcomeScreen";
import { SquadSelectScreen } from "@/game/SquadSelectScreen";
import { BattleScreen } from "@/game/BattleScreen";
import { TutorialGame } from "@/game/TutorialGame";

export type Screen = "welcome" | "tutorial" | "squad" | "battle";
type Outcome = "ongoing" | "victory" | "defeat" | "draw";

const MAX_TURNS = 20; // matches the recorded 20-turn match the annotator mirrors
const NO_STATS: MatchStats = { playerHits: 0, playerDmg: 0, enemyBailouts: 0, playerBailouts: 0 };

interface Battle {
  turn: number;
  units: UnitState[];
  wires: SpiderWire[];
  activeUnitId: string;
  selectedBlockId: string | null;
  scrubTime: number;
  combatLog: string[];
  outcome: Outcome;
  stats: MatchStats;
}

// Squads are re-homed to the chosen district's spawns; a squad edited elsewhere keeps its loadout.
function newBattle(squad: UnitState[], districtId: string): Battle {
  const district = getDistrict(districtId);
  const spawns = createDefaultSquad(0, district);
  const player = squad.map((u, i) => ({ ...u, pos: { ...spawns[i].pos }, level: spawns[i].level, facingDeg: spawns[i].facingDeg }));
  return {
    turn: 1,
    units: [...player, ...createDefaultSquad(1, district)],
    wires: [],
    activeUnitId: player[0].id,
    selectedBlockId: null,
    scrubTime: 0,
    combatLog: [`Deployed to ${district.name}. Plan your first 6 seconds.`],
    outcome: "ongoing",
    stats: NO_STATS,
  };
}

// Per-viewer save so a refresh resumes the same screen, squad and match. Storage can be blocked: never required.
const SAVE_KEY = "trion_tactics_proto_shell_v1";
interface Saved {
  screen: Screen;
  districtId: string;
  difficulty: BotDifficulty;
  squad: UnitState[];
  battle: Battle;
  tutorialDone: boolean;
}
function loadSave(): Partial<Saved> {
  try {
    return JSON.parse(localStorage.getItem(SAVE_KEY) || "{}") as Partial<Saved>;
  } catch {
    return {};
  }
}

export function GameShell({ initial, onOpenReplay }: { initial: Screen; onOpenReplay: () => void }) {
  const [saved] = useState(loadSave);
  const [screen, setScreen] = useState<Screen>(initial === "tutorial" ? "tutorial" : saved.screen ?? initial);
  const [districtId, setDistrictId] = useState(saved.districtId ?? "akihabara");
  const [difficulty, setDifficulty] = useState<BotDifficulty>(saved.difficulty ?? "standard");
  const [squad, setSquad] = useState<UnitState[]>(() => saved.squad ?? createDefaultSquad(0, getDistrict("akihabara")));
  const [carouselIdx, setCarouselIdx] = useState(0);
  const [battle, setBattle] = useState<Battle>(() => saved.battle ?? newBattle(squad, districtId));
  const [matchNo, setMatchNo] = useState(0); // remounts BattleScreen so its status line/playback reset per match
  const [tutorialDone, setTutorialDone] = useState(saved.tutorialDone ?? false);

  // Saves on turn boundaries and plan edits, not on every playback frame (scrubTime is not saved).
  useEffect(() => {
    const data: Saved = { screen, districtId, difficulty, squad, battle: { ...battle, scrubTime: 0 }, tutorialDone };
    try {
      localStorage.setItem(SAVE_KEY, JSON.stringify(data));
    } catch {
      /* private mode / blocked storage: play on without saving */
    }
  }, [screen, districtId, difficulty, squad, battle.turn, battle.units, battle.outcome, tutorialDone]);

  useEffect(() => {
    if (screen !== "tutorial" && location.hash === "#tutorial") history.replaceState(null, "", "#play");
  }, [screen]);

  const deploy = (s = squad) => {
    setBattle(newBattle(s, districtId));
    setMatchNo((n) => n + 1);
    setScreen("battle");
  };
  const onChangeState = useCallback((patch: Partial<Battle>) => setBattle((b) => ({ ...b, ...patch })), []);

  if (screen === "tutorial")
    return <TutorialGame onExit={() => setScreen("welcome")} onComplete={() => setTutorialDone(true)} />;

  if (screen === "squad")
    return (
      <SquadSelectScreen
        squad={squad}
        districtId={districtId}
        carouselIdx={carouselIdx}
        showLabels={false}
        onCarouselChange={setCarouselIdx}
        onUpdateSquad={(next) => setSquad(next)}
        onBackWelcome={() => setScreen("welcome")}
        onDeploy={() => deploy()}
      />
    );

  if (screen === "battle")
    return (
      <BattleScreen
        key={matchNo}
        districtId={districtId}
        difficulty={difficulty}
        maxTurns={MAX_TURNS}
        showLabels={false}
        {...battle}
        onChangeState={onChangeState}
        onBackToSquad={() => setScreen("squad")}
        onRematch={() => deploy()}
      />
    );

  return (
    <WelcomeScreen
      districtId={districtId}
      difficulty={difficulty}
      showLabels={false}
      onSelectDistrict={(id) => {
        setDistrictId(id);
        setSquad((s) => s.map((u) => ({ ...u, blocks: [] })));
      }}
      onSelectDifficulty={setDifficulty}
      onGoSquad={() => setScreen("squad")}
      onQuickDeploy={() => {
        const fresh = createDefaultSquad(0, getDistrict(districtId));
        setSquad(fresh);
        deploy(fresh);
      }}
      onTutorial={() => setScreen("tutorial")}
      tutorialDone={tutorialDone}
      onOpenReplay={onOpenReplay}
    />
  );
}
