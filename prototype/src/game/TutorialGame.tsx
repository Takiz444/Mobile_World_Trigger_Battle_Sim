import { useCallback, useEffect, useMemo, useState } from "react";
import { getDistrict, type MatchStats, type PlaybackUnitSnapshot, type SpiderWire, type UnitState } from "@/engine/gameEngine";
import { BattleScreen } from "@/game/BattleScreen";
import { Button } from "@/components/ui/button";
import {
  BOT_ID,
  STEP_TEXT,
  TOTAL_STEPS,
  TUTORIAL_DISTRICT_ID,
  createTutorialUnits,
  tutorialView,
  guideRing,
  planTutorialBot,
  tutorialStep,
} from "@/game/tutorialScript";

type Outcome = "ongoing" | "victory" | "defeat" | "draw";
interface TutorialState {
  started: boolean;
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

const district = getDistrict(TUTORIAL_DISTRICT_ID);
const TUTORIAL_DECK = ["move", "shield", "asteroid", "kogetsu"]; // fits a 390px phone without sideways scrolling
const fresh = (): TutorialState => {
  const units = createTutorialUnits(district);
  return {
    started: false,
    turn: 1,
    units,
    wires: [],
    activeUnitId: units[0].id,
    selectedBlockId: null,
    scrubTime: 0,
    combatLog: ["Tutorial: Shibuya training lane vs Training Bot."],
    outcome: "ongoing",
    stats: { playerHits: 0, playerDmg: 0, enemyBailouts: 0, playerBailouts: 0 },
  };
};

const RESOLVING: Record<number, [string, string]> = {
  1: ["Advancing Down the Street…", "Watch your operator follow the planned Movement lane route."],
  2: ["Shield Up, Counter-Fire!", "Full Guard absorbs Training Bot's Asteroid, then your Asteroid fires back."],
  3: ["Parallel Move + Kogetsu!", "Sprinting into melee reach while Kogetsu winds up for the bail-out."],
};

export function TutorialGame({ onExit, onComplete }: { onExit: () => void; onComplete?: () => void }) {
  const [s, setS] = useState<TutorialState>(fresh);
  const [run, setRun] = useState(0); // remounts BattleScreen on replay so its status line resets
  const replay = () => {
    setS({ ...fresh(), started: true });
    setRun((n) => n + 1);
  };
  const onChangeState = useCallback((patch: Partial<TutorialState>) => setS((prev) => ({ ...prev, ...patch })), []);

  const player = s.units.find((u) => u.team === 0)!;
  const bot = s.units.find((u) => u.id === BOT_ID)!;
  const { step, hint } = tutorialStep(s.turn, player, bot);
  const done = s.outcome !== "ongoing";
  // Re-frames at turn boundaries only (unit positions change when a turn resolves).
  const view = useMemo(() => tutorialView(player, bot), [player.pos.x, player.pos.y, bot.pos.x, bot.pos.y]);
  useEffect(() => {
    if (s.outcome === "victory") onComplete?.();
  }, [s.outcome, onComplete]);
  const text = STEP_TEXT[step];

  const panel = (isExecuting: boolean, liveUnits: PlaybackUnitSnapshot[] | null) => {
    const live = (u: UnitState) => liveUnits?.find((x) => x.id === u.id) ?? u; // HP mid-playback, else end-of-turn
    const lb = live(bot);
    const turnTag = s.turn > 3 ? `RETRY TURN ${s.turn}` : `TURN ${s.turn}`;
    const [title, body] = !s.started
      ? ["Welcome to Trion Tactics!", "Both squads plan a 6-second turn at the same time using two parallel lanes: Movement (where you go) and Actions (what you do meanwhile). Finish 3 quick turns to learn the flow."]
      : done
        ? s.outcome === "victory"
          ? ["Combat Readiness Confirmed!", "You used the 6-second timeline, Full Guard Shield, action chaining, and a parallel Move + Kogetsu strike."]
          : ["Training Interrupted", "Your operator bailed out. Replay the tutorial to try again."]
        : isExecuting
          ? RESOLVING[Math.min(s.turn, 3)]
          : [text.title, text.body];
    const badge = !s.started
      ? "BRIEFING"
      : done
        ? s.outcome === "victory"
          ? "TUTORIAL COMPLETE"
          : "TRAINING OVER"
        : isExecuting
          ? `${turnTag} · RESOLVING`
          : `${turnTag} · STEP ${text.n}/${TOTAL_STEPS}`;
    return (
      <div
        data-testid="tutorial-panel"
        className={`absolute z-30 left-2 right-2 rounded-lg border-2 border-sky-400/90 bg-[#0f1a2e]/95 p-2.5 shadow-xl ${
          !s.started || done ? "top-1/2 -translate-y-1/2" : "top-2"
        }`}
      >
        <div className="flex items-center gap-2">
          <span className="text-[10px] font-mono font-bold text-amber-300">{badge}</span>
          <span className="ml-auto text-[10px] font-mono text-muted-foreground">
            BOT {lb.bailed ? "OUT" : `${lb.hp}/${bot.maxHp}`} · YOU {live(player).hp}
          </span>
          {!done && (
            <button className="text-[10px] text-slate-300 underline cursor-pointer" onClick={onExit}>
              Exit
            </button>
          )}
        </div>
        <div className="text-sm font-bold text-cyan-300 mt-0.5">{title}</div>
        <p className="text-xs text-slate-100 leading-snug">{body}</p>
        {hint && s.started && !done && !isExecuting && <p className="text-[11px] text-amber-300 mt-1">{hint}</p>}
        {(!s.started || done) && (
          <div className="flex gap-2 mt-2">
            {done && (
              <Button variant="outline" className="flex-1" onClick={replay}>
                Replay
              </Button>
            )}
            <Button className="flex-1" onClick={() => (done ? onExit() : onChangeState({ started: true }))}>
              {done ? "Continue to Menu" : "Start Tutorial ›"}
            </Button>
          </div>
        )}
      </div>
    );
  };

  return (
    <BattleScreen
      key={run}
      districtId={TUTORIAL_DISTRICT_ID}
      difficulty="rookie"
      turn={s.turn}
      maxTurns={6} // shortcut: HP tiebreak ends a stuck tutorial at turn 6; Godot loops turn 3 forever
      units={s.units}
      wires={s.wires}
      activeUnitId={s.activeUnitId}
      selectedBlockId={s.selectedBlockId}
      scrubTime={s.scrubTime}
      combatLog={s.combatLog}
      outcome={s.outcome}
      stats={s.stats}
      showLabels={false}
      onChangeState={onChangeState}
      onBackToSquad={onExit}
      onRematch={replay}
      planBots={planTutorialBot}
      canExecute={s.started && step.endsWith("_SUBMIT")}
      guide={s.started && !done ? guideRing(step, bot) : null}
      renderOverlay={panel}
      deckIds={TUTORIAL_DECK}
      view={view}
    />
  );
}
