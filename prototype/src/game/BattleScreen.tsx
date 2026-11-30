import React, { useEffect, useState } from "react";
import {
  ChevronLeft,
  ChevronRight,
  Crosshair,
  Flag,
  Play,
  RefreshCw,
  RotateCcw,
  ScrollText,
  Shield,
  Swords,
  Target,
  Trophy,
  Users,
  X,
} from "lucide-react";
import {
  TRIGGERS,
  TURN_DURATION,
  evaluateUnitPreview,
  generateBotPlans,
  getDistrict,
  simulateTurn,
  type BotDifficulty,
  type FxEvent,
  type MatchStats,
  type PlannedBlock,
  type PlaybackUnitSnapshot,
  type SpiderWire,
  type UnitState,
  type VisState,
} from "@/engine/gameEngine";
import { TokyoBattleCanvas } from "@/game/TokyoBattleCanvas";
import { PlannedTimeline } from "@/components/PlannedTimeline";
import { ActionDeck } from "@/components/ActionDeck";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";

interface BattleScreenProps {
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
  showLabels: boolean;
  onChangeState: (
    patch: Partial<{
      turn: number;
      units: UnitState[];
      wires: SpiderWire[];
      activeUnitId: string;
      selectedBlockId: string | null;
      scrubTime: number;
      combatLog: string[];
      outcome: "ongoing" | "victory" | "defeat" | "draw";
      stats: MatchStats;
    }>,
    recordEvent?: { phase: string; unit: string; title: string; banner: string }
  ) => void;
  onBackToSquad: () => void;
  onRematch: () => void;
  // Optional hooks for scripted modes (tutorial); defaults keep the normal AI match.
  planBots?: (units: UnitState[], turn: number) => UnitState[];
  canExecute?: boolean;
  guide?: { x: number; y: number; r: number } | null;
  renderOverlay?: (isExecuting: boolean, liveUnits: PlaybackUnitSnapshot[] | null) => React.ReactNode;
  deckIds?: string[];
  view?: { cx: number; cy: number; w: number; h: number };
}

function RoleMiniIcon({ band }: { band: UnitState["rangeBand"] }) {
  if (band === "close") return <Swords className="h-3.5 w-3.5" />;
  if (band === "mid") return <Target className="h-3.5 w-3.5" />;
  return <Crosshair className="h-3.5 w-3.5" />;
}

export function BattleScreen({
  districtId,
  difficulty,
  turn,
  maxTurns,
  units,
  wires,
  activeUnitId,
  selectedBlockId,
  scrubTime,
  combatLog,
  outcome,
  stats,
  showLabels,
  onChangeState,
  onBackToSquad,
  onRematch,
  planBots,
  canExecute = true,
  guide,
  renderOverlay,
  deckIds,
  view,
}: BattleScreenProps) {
  const district = getDistrict(districtId);
  const playerSquad = units.filter((u) => u.team === 0);
  const enemySquad = units.filter((u) => u.team === 1);
  const activeIdx = Math.max(0, playerSquad.findIndex((u) => u.id === activeUnitId));
  const activeUnit = playerSquad[activeIdx] || playerSquad[0];

  const [isPreviewPlaying, setIsPreviewPlaying] = useState(false);
  const [isExecuting, setIsExecuting] = useState(false);
  const [playbackFrame, setPlaybackFrame] = useState<{
    t: number;
    units: PlaybackUnitSnapshot[];
    vis: Record<string, VisState>;
  } | null>(null);
  const [playbackFx, setPlaybackFx] = useState<FxEvent[]>([]);
  const [wheelOpen, setWheelOpen] = useState(false);
  const [logOpen, setLogOpen] = useState(false);
  const [statusMsg, setStatusMsg] = useState(
    "Tap a card to add it, drag blocks on the timeline, or scrub 0–6s to preview."
  );

  // Preview playback animation loop
  useEffect(() => {
    if (!isPreviewPlaying || isExecuting) return;
    let raf = 0;
    let last = performance.now();
    const tick = (now: number) => {
      const dt = (now - last) / 1000;
      last = now;
      const next = scrubTime + dt > TURN_DURATION ? 0 : Number((scrubTime + dt).toFixed(2));
      onChangeState({ scrubTime: next });
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [isPreviewPlaying, isExecuting, scrubTime, onChangeState]);

  const selectOperator = (unitId: string, via = "GTA Switcher") => {
    const u = playerSquad.find((x) => x.id === unitId);
    if (!u) return;
    setWheelOpen(false);
    onChangeState(
      { activeUnitId: u.id, selectedBlockId: u.blocks[u.blocks.length - 1]?.id ?? null },
      {
        phase: "switch",
        unit: u.code,
        title: `Switch → ${u.roleTitle}`,
        banner: `Selected ${u.roleTitle} (${u.rangeLabel}) via ${via}`,
      }
    );
  };

  const cycleOperator = (delta: number) => {
    const next = playerSquad[(activeIdx + delta + playerSquad.length) % playerSquad.length];
    if (next) selectOperator(next.id, "Carousel");
  };

  const handleTapAction = (triggerId: string) => {
    const def = TRIGGERS[triggerId];
    if (!def || isExecuting || activeUnit.bailed || outcome !== "ongoing") return;

    const laneBlocks = activeUnit.blocks
      .filter((b) => b.lane === def.lane)
      .sort((a, b) => a.start - b.start);
    const lastEnd = laneBlocks.length
      ? laneBlocks[laneBlocks.length - 1].start + laneBlocks[laneBlocks.length - 1].duration
      : 0;
    const start = Math.round(lastEnd * 10) / 10;
    const remaining = Math.round((TURN_DURATION - start) * 10) / 10;

    if (remaining < 0.3) {
      setStatusMsg(`${def.lane === "move" ? "Move" : "Trigger"} lane full (6.0s). Drag or remove a card.`);
      return;
    }

    const dur = Math.min(def.duration, remaining);
    const ev = evaluateUnitPreview(activeUnit, start, district);
    const liveEnemies = enemySquad.filter((e) => !e.bailed);
    const nearest = [...liveEnemies].sort(
      (a, b) => Math.hypot(a.pos.x - ev.x, a.pos.y - ev.y) - Math.hypot(b.pos.x - ev.x, b.pos.y - ev.y)
    )[0];

    let target = { x: ev.x, y: ev.y };
    let targetUnitId: string | undefined;

    if (def.lane === "move" && def.kind !== "wait") {
      const ang = nearest
        ? Math.atan2(nearest.pos.y - ev.y, nearest.pos.x - ev.x)
        : (ev.facingDeg * Math.PI) / 180;
      const distU = def.kind === "jump" ? 3.8 : 4.2;
      target = {
        x: Number(Math.max(-22, Math.min(22, ev.x + Math.cos(ang) * distU)).toFixed(2)),
        y: Number(Math.max(-18, Math.min(18, ev.y + Math.sin(ang) * distU)).toFixed(2)),
      };
    } else if (def.kind === "ranged" || def.kind === "melee" || def.kind === "look" || def.kind === "utility") {
      if (nearest) {
        target = { x: nearest.pos.x, y: nearest.pos.y };
        targetUnitId = nearest.id;
      } else {
        target = { x: ev.x + 5, y: ev.y - 3 };
      }
    }

    const block: PlannedBlock = {
      id: `blk_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 5)}`,
      triggerId,
      lane: def.lane,
      start,
      duration: Number(dur.toFixed(1)),
      target,
      targetUnitId,
    };

    const nextUnits = units.map((u) =>
      u.id === activeUnit.id ? { ...u, blocks: [...u.blocks, block] } : u
    );
    const msg = `Appended ${def.name} (${start.toFixed(1)}s–${(start + dur).toFixed(1)}s, ${def.trionCost}T)`;
    const reachM = def.rangeMeters * 1.15; // same reach test as simulateTurn
    const distM = nearest ? Math.hypot(nearest.pos.x - ev.x, nearest.pos.y - ev.y) * district.metersPerUnit : 0;
    setStatusMsg(
      (def.kind === "melee" || def.kind === "ranged") && nearest && distM > reachM
        ? `${def.name} reaches ${Math.round(reachM)}m but ${nearest.code} is ${Math.round(distM)}m away — Move closer first.`
        : `${msg}. Tap map to refine target or drag on timeline.`
    );
    onChangeState(
      {
        units: nextUnits,
        selectedBlockId: block.id,
        scrubTime: Number(Math.min(TURN_DURATION, start + dur * 0.7).toFixed(1)),
      },
      {
        phase: "action_set",
        unit: activeUnit.code,
        title: `${activeUnit.code}: ${def.name} appended`,
        banner: msg,
      }
    );
  };

  const handleMapTap = (x: number, y: number, enemyId?: string) => {
    if (!selectedBlockId || outcome !== "ongoing") return;
    const nextUnits = units.map((u) =>
      u.id === activeUnit.id
        ? {
            ...u,
            blocks: u.blocks.map((b) =>
              b.id === selectedBlockId ? { ...b, target: { x, y }, targetUnitId: enemyId ?? b.targetUnitId } : b
            ),
          }
        : u
    );
    const en = enemySquad.find((e) => e.id === enemyId);
    setStatusMsg(en ? `Target locked on ${en.code}.` : `Waypoint set to (${x.toFixed(1)}, ${y.toFixed(1)}).`);
    onChangeState({ units: nextUnits });
  };

  const handleMoveBlock = (blockId: string, newStart: number) => {
    onChangeState({
      units: units.map((u) =>
        u.id === activeUnit.id
          ? { ...u, blocks: u.blocks.map((b) => (b.id === blockId ? { ...b, start: newStart } : b)) }
          : u
      ),
    });
  };

  const handleResizeBlock = (blockId: string, newDuration: number) => {
    onChangeState({
      units: units.map((u) =>
        u.id === activeUnit.id
          ? { ...u, blocks: u.blocks.map((b) => (b.id === blockId ? { ...b, duration: newDuration } : b)) }
          : u
      ),
    });
  };

  const handleRemoveBlock = (blockId: string) => {
    onChangeState({
      units: units.map((u) =>
        u.id === activeUnit.id ? { ...u, blocks: u.blocks.filter((b) => b.id !== blockId) } : u
      ),
      selectedBlockId: selectedBlockId === blockId ? null : selectedBlockId,
    });
  };

  const handleExecuteTurn = () => {
    if (isExecuting || outcome !== "ongoing" || !canExecute) return;
    setIsPreviewPlaying(false);
    setIsExecuting(true);
    setStatusMsg(`Turn ${turn} locked in — resolving simultaneous 6.0s plans against AI squad…`);

    const combined = planBots ? planBots(units, turn) : generateBotPlans(units, district, turn, difficulty);
    const pb = simulateTurn(combined, wires, district, turn);
    setPlaybackFx(pb.fx);

    const startMs = performance.now();
    const animMs = 2800;

    const tick = (now: number) => {
      const frac = Math.min(1, (now - startMs) / animMs);
      const fi = Math.min(pb.frames.length - 1, Math.floor(frac * pb.frames.length));
      const fr = pb.frames[fi];
      if (fr) {
        setPlaybackFrame(fr);
        onChangeState({ scrubTime: fr.t });
      }
      if (frac < 1) {
        requestAnimationFrame(tick);
        return;
      }

      // Finalize turn
      const pAlive = pb.endUnits.filter((u) => u.team === 0 && !u.bailed);
      const eAlive = pb.endUnits.filter((u) => u.team === 1 && !u.bailed);
      let nextOutcome: "ongoing" | "victory" | "defeat" | "draw" = "ongoing";
      if (eAlive.length === 0 && pAlive.length === 0) nextOutcome = "draw";
      else if (eAlive.length === 0) nextOutcome = "victory";
      else if (pAlive.length === 0) nextOutcome = "defeat";
      else if (turn >= maxTurns) {
        const pHp = pAlive.reduce((s, u) => s + u.hp, 0);
        const eHp = eAlive.reduce((s, u) => s + u.hp, 0);
        nextOutcome = pHp > eHp ? "victory" : pHp < eHp ? "defeat" : "draw";
      }

      const nextStats: MatchStats = {
        playerHits: stats.playerHits + pb.statsDelta.playerHits,
        playerDmg: stats.playerDmg + pb.statsDelta.playerDmg,
        enemyBailouts: stats.enemyBailouts + pb.statsDelta.enemyBailouts,
        playerBailouts: stats.playerBailouts + pb.statsDelta.playerBailouts,
      };
      const turnLines = [
        `=== Turn ${turn} Resolved ===`,
        ...(pb.events.length ? pb.events.map((e) => e.text) : ["No direct engagements this turn."]),
      ];
      const nextLog = [...turnLines, ...combatLog].slice(0, 60);
      const nextActive =
        pb.endUnits.find((u) => u.id === activeUnitId && !u.bailed)?.id ||
        pAlive[0]?.id ||
        activeUnitId;

      setPlaybackFrame(null);
      setPlaybackFx([]);
      setIsExecuting(false);
      setStatusMsg(
        nextOutcome === "ongoing"
          ? `Turn ${turn + 1} — ${pb.events.length} combat event(s). Plan next 6.0s sequence.`
          : `Match ended — ${nextOutcome.toUpperCase()} on Turn ${turn}!`
      );

      onChangeState(
        {
          turn: nextOutcome === "ongoing" ? turn + 1 : turn,
          units: pb.endUnits,
          wires: pb.wires,
          activeUnitId: nextActive,
          selectedBlockId: null,
          scrubTime: 0,
          combatLog: nextLog,
          outcome: nextOutcome,
          stats: nextStats,
        },
        {
          phase: nextOutcome === "ongoing" ? "execute" : "victory",
          unit: "Squad",
          title:
            nextOutcome === "ongoing"
              ? `Executed Turn ${turn} (${pb.events.length} events)`
              : `${nextOutcome.toUpperCase()} (Turn ${turn})`,
          banner: pb.events[pb.events.length - 1]?.text || `Turn ${turn} completed`,
        }
      );
    };

    requestAnimationFrame(tick);
  };

  const handleSurrender = () => {
    if (outcome !== "ongoing" || isExecuting) return;
    onChangeState(
      { outcome: "defeat", combatLog: [`Turn ${turn}: Squad surrendered.`, ...combatLog] },
      { phase: "victory", unit: "Squad", title: `Surrendered (Turn ${turn})`, banner: "Match forfeited." }
    );
  };

  return (
    <div className="flex flex-col h-full bg-background text-foreground overflow-hidden">
      {/* Compact Top Header */}
      <div className="h-9 px-2.5 border-b border-border bg-card/90 flex items-center justify-between gap-2 shrink-0">
        <div className="flex items-center gap-1.5 min-w-0">
          <Button size="sm" variant="ghost" className="h-6 px-1.5 text-[10px]" onClick={onBackToSquad}>
            <Users className="h-3 w-3" /> Squad
          </Button>
          <span className="text-xs font-bold font-mono text-foreground">
            T{turn}/{maxTurns}
          </span>
          <span className="text-[10px] text-muted-foreground truncate">{district.name}</span>
        </div>

        <div className="flex items-center gap-1 shrink-0">
          <Button
            size="sm"
            variant="ghost"
            className="h-6 px-1.5 text-[10px] text-red-300 hover:text-red-200"
            onClick={handleSurrender}
            disabled={outcome !== "ongoing" || isExecuting}
            title="Surrender match"
          >
            <Flag className="h-3 w-3" />
          </Button>
          <Button
            size="sm"
            variant={logOpen ? "default" : "outline"}
            className="h-6 px-2 text-[10px]"
            onClick={() => setLogOpen((v) => !v)}
          >
            <ScrollText className="h-3 w-3" /> Log
          </Button>
          <Button
            size="sm"
            className="h-6 px-2.5 text-[10px] font-bold"
            disabled={isExecuting || outcome !== "ongoing" || !canExecute}
            onClick={handleExecuteTurn}
          >
            <Play className="h-3 w-3 fill-current" />
            {isExecuting ? "Resolving…" : "Execute 6s"}
          </Button>
        </div>
      </div>

      {/* Battlefield Stage */}
      <div className="relative flex-1 min-h-[240px] bg-[#0a0e16] overflow-hidden">
        <TokyoBattleCanvas
          district={district}
          units={units}
          wires={wires}
          activeUnitId={activeUnit.id}
          selectedBlockId={selectedBlockId}
          scrubTime={scrubTime}
          isExecuting={isExecuting}
          playbackFrame={playbackFrame}
          playbackFx={playbackFx}
          onMapTap={handleMapTap}
          onSelectUnit={(id) => selectOperator(id, "Map Tap")}
          guide={guide}
          view={view}
        />

        {renderOverlay?.(isExecuting, playbackFrame?.units ?? null)}

        {/* UPPER-LEFT: SQUAD STATUS (Vertical Icons + Health Rings) */}
        <div className="absolute top-2.5 left-2.5 z-20 flex flex-col gap-1.5">
          {showLabels && (
            <span className="ui-name-tag rounded bg-sky-500/25 border border-sky-400/60 px-1.5 py-0.5 text-sky-200 w-fit">
              SQUAD STATUS (VERTICAL)
            </span>
          )}
          {playerSquad.map((u) => {
            const snap = playbackFrame?.units.find((x) => x.id === u.id);
            const hp = snap ? snap.hp : u.hp;
            const bailed = snap ? snap.bailed : u.bailed;
            const lvl = snap ? snap.level : u.level;
            const isAct = u.id === activeUnit.id;
            const hpPct = bailed ? 0 : Math.max(0, Math.min(100, (hp / u.maxHp) * 100));
            const r = 14;
            const circ = 2 * Math.PI * r;
            const dash = circ * (1 - hpPct / 100);
            return (
              <button
                key={u.id}
                onClick={() => selectOperator(u.id, "Squad Icon")}
                className={`flex items-center gap-1.5 rounded-lg border pl-1 pr-2 py-1 backdrop-blur-md transition-all cursor-pointer ${
                  bailed
                    ? "bg-background/60 border-red-900/60 opacity-55"
                    : isAct
                      ? "bg-card/95 border-white/85 shadow-md"
                      : "bg-background/80 border-border/80 hover:border-border"
                }`}
              >
                <div className="relative h-8 w-8 shrink-0 flex items-center justify-center">
                  <svg className="h-8 w-8 -rotate-90" viewBox="0 0 34 34">
                    <circle cx="17" cy="17" r={r} fill="#0d1320" stroke="#1f293d" strokeWidth="3" />
                    <circle
                      cx="17"
                      cy="17"
                      r={r}
                      fill="none"
                      stroke={hpPct > 40 ? u.accent : "#ef4444"}
                      strokeWidth="3"
                      strokeDasharray={circ}
                      strokeDashoffset={dash}
                      strokeLinecap="round"
                    />
                  </svg>
                  <span className="absolute inset-0 flex items-center justify-center" style={{ color: u.accent }}>
                    <RoleMiniIcon band={u.rangeBand} />
                  </span>
                </div>
                <div className="text-left leading-tight">
                  <div className="flex items-center gap-1">
                    <span className="text-[10px] font-mono font-extrabold">{u.code}</span>
                    {lvl > 0 && !bailed && (
                      <span className="text-[8px] font-mono text-sky-300">R{lvl}</span>
                    )}
                    {u.blocks.length > 0 && !bailed && (
                      <span className="h-1.5 w-1.5 rounded-full" style={{ backgroundColor: u.accent }} />
                    )}
                  </div>
                  <div className={`text-[10px] font-mono ${bailed ? "text-red-400 font-bold" : "text-muted-foreground"}`}>
                    {bailed ? "BAIL OUT" : `${hp} HP`}
                  </div>
                </div>
              </button>
            );
          })}
        </div>

        {/* UPPER-RIGHT: NAMED ARENA LABEL OR COMBAT LOG */}
        {!logOpen && showLabels && (
          <div className="absolute top-2.5 right-2.5 z-10 pointer-events-none">
            <span className="ui-name-tag rounded bg-card/90 border border-border px-1.5 py-0.5 text-muted-foreground">
              BATTLEFIELD · {district.name.toUpperCase()}
            </span>
          </div>
        )}

        {logOpen && (
          <div className="absolute top-2.5 right-2.5 z-30 w-[240px] max-h-[210px] rounded-lg border border-border bg-card/95 backdrop-blur-md shadow-xl flex flex-col overflow-hidden">
            <div className="px-2.5 py-1.5 border-b border-border flex items-center justify-between">
              <span className="ui-name-tag text-sky-300">COMBAT LOG · TURN {turn}</span>
              <button onClick={() => setLogOpen(false)} className="text-muted-foreground hover:text-foreground cursor-pointer">
                <X className="h-3.5 w-3.5" />
              </button>
            </div>
            <div className="p-2 overflow-y-auto space-y-1 font-mono text-[10px] text-muted-foreground">
              {combatLog.map((line, i) => (
                <div key={i} className={line.startsWith("===") ? "text-sky-300 font-bold pt-1" : ""}>
                  {line}
                </div>
              ))}
            </div>
          </div>
        )}

        {/* LOWER-LEFT: GTA V SINGLE ACTIVE OPERATOR SWITCHER + WHEEL */}
        <div className="absolute bottom-2.5 left-2.5 z-20 flex flex-col items-start gap-1.5">
          {showLabels && (
            <span className="ui-name-tag rounded bg-amber-500/25 border border-amber-400/60 px-1.5 py-0.5 text-amber-200">
              ACTIVE OPERATOR · GTA V SWITCHER
            </span>
          )}

          {wheelOpen && (
            <div className="rounded-xl border border-sky-400/60 bg-card/95 backdrop-blur-md p-2 shadow-2xl w-[224px] space-y-1.5">
              <div className="flex items-center justify-between">
                <span className="ui-name-tag text-sky-300">SWITCH OPERATOR (GTA WHEEL)</span>
                <button onClick={() => setWheelOpen(false)} className="text-muted-foreground hover:text-foreground cursor-pointer">
                  <X className="h-3 w-3" />
                </button>
              </div>
              <div className="grid grid-cols-3 gap-1.5">
                {playerSquad.map((u) => {
                  const sel = u.id === activeUnit.id;
                  return (
                    <button
                      key={u.id}
                      onClick={() => selectOperator(u.id, "GTA Wheel")}
                      style={{
                        borderColor: sel ? u.accent : undefined,
                        backgroundColor: sel ? `${u.accent}22` : undefined,
                      }}
                      className="rounded-lg border border-border bg-secondary/60 hover:bg-secondary p-1.5 flex flex-col items-center gap-1 cursor-pointer"
                    >
                      <span style={{ color: u.accent }}>
                        <RoleMiniIcon band={u.rangeBand} />
                      </span>
                      <span className="text-[10px] font-mono font-bold">{u.code}</span>
                      <span className="text-[9px] font-mono text-muted-foreground uppercase">
                        {u.bailed ? "OUT" : u.rangeBand}
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>
          )}

          <div className="flex items-center gap-1 rounded-xl border border-border bg-card/92 backdrop-blur-md p-1.5 shadow-lg">
            <Button size="icon" variant="ghost" className="h-7 w-7 shrink-0" onClick={() => cycleOperator(-1)}>
              <ChevronLeft className="h-4 w-4" />
            </Button>

            <button
              onClick={() => setWheelOpen((v) => !v)}
              className="flex items-center gap-2 px-1 py-0.5 text-left cursor-pointer rounded hover:bg-accent/50"
              title="Switch operator"
            >
              <div
                className="h-8 w-8 rounded-lg flex items-center justify-center border shrink-0"
                style={{
                  backgroundColor: `${activeUnit.accent}20`,
                  borderColor: activeUnit.accent,
                  color: activeUnit.accent,
                }}
              >
                <RoleMiniIcon band={activeUnit.rangeBand} />
              </div>
              <div className="leading-tight min-w-[96px]">
                <div className="text-[11px] font-bold truncate">
                  {activeUnit.roleTitle.replace("-Range ", " ")}
                </div>
                <Badge
                  variant={
                    activeUnit.rangeBand === "close"
                      ? "emerald"
                      : activeUnit.rangeBand === "mid"
                        ? "default"
                        : "amber"
                  }
                  className="text-[8px] px-1 py-0 mt-0.5"
                >
                  {activeUnit.rangeLabel}
                </Badge>
              </div>
              <RefreshCw className="h-3 w-3 text-muted-foreground shrink-0" />
            </button>

            <Button size="icon" variant="ghost" className="h-7 w-7 shrink-0" onClick={() => cycleOperator(1)}>
              <ChevronRight className="h-4 w-4" />
            </Button>
          </div>
        </div>

        {/* LOWER-RIGHT: QUEUED INDICATOR */}
        <div className="absolute bottom-2.5 right-2.5 z-10 pointer-events-none">
          <div className="rounded-md border border-border/80 bg-background/80 backdrop-blur-sm px-2 py-1 text-[10px] font-mono text-muted-foreground">
            <Shield className="inline h-3 w-3 mr-1 text-sky-400" />
            {activeUnit.blocks.length} queued
          </div>
        </div>

        {/* VICTORY / DEFEAT / DRAW OVERLAY */}
        {outcome !== "ongoing" && !renderOverlay && (
          <div className="absolute inset-0 z-40 bg-black/75 backdrop-blur-sm flex items-center justify-center p-4">
            <div className="w-full max-w-[300px] rounded-xl border border-border bg-card p-4 text-center space-y-3 shadow-2xl">
              <div className="flex justify-center">
                <Trophy
                  className={`h-9 w-9 ${
                    outcome === "victory" ? "text-emerald-400" : outcome === "defeat" ? "text-red-400" : "text-amber-400"
                  }`}
                />
              </div>
              <div>
                <h2
                  className={`text-xl font-black tracking-wider uppercase ${
                    outcome === "victory" ? "text-emerald-400" : outcome === "defeat" ? "text-red-400" : "text-amber-300"
                  }`}
                >
                  {outcome}
                </h2>
                <p className="text-xs text-muted-foreground mt-0.5">
                  {district.name} · Ended on Turn {turn}
                </p>
                {playerSquad.some((u) => !u.bailed) && enemySquad.some((u) => !u.bailed) && (
                  <p className="text-[11px] text-amber-300">Turn limit reached · decided on remaining HP</p>
                )}
              </div>

              <div className="grid grid-cols-3 gap-1.5 text-center">
                <div className="rounded border border-border bg-background p-1.5">
                  <div className="text-[9px] font-mono text-muted-foreground">HITS</div>
                  <div className="text-xs font-bold font-mono">{stats.playerHits}</div>
                </div>
                <div className="rounded border border-border bg-background p-1.5">
                  <div className="text-[9px] font-mono text-muted-foreground">DAMAGE</div>
                  <div className="text-xs font-bold font-mono">{stats.playerDmg}</div>
                </div>
                <div className="rounded border border-border bg-background p-1.5">
                  <div className="text-[9px] font-mono text-muted-foreground">KO&apos;S</div>
                  <div className="text-xs font-bold font-mono">{stats.enemyBailouts}/3</div>
                </div>
              </div>

              <div className="flex gap-2">
                <Button className="flex-1" onClick={onRematch}>
                  <RotateCcw className="h-3.5 w-3.5" /> Rematch
                </Button>
                <Button variant="outline" className="flex-1" onClick={onBackToSquad}>
                  Squad
                </Button>
              </div>
            </div>
          </div>
        )}
      </div>

      {/* Slim Status Banner */}
      <div className="px-2.5 py-1 bg-secondary/50 border-t border-border text-[10px] text-muted-foreground truncate shrink-0">
        {statusMsg}
      </div>

      {/* Draggable & Scrubbable 6.0s Planned Sequence of Actions */}
      <PlannedTimeline
        unit={activeUnit}
        selectedBlockId={selectedBlockId}
        scrubTime={scrubTime}
        isPreviewPlaying={isPreviewPlaying}
        showLabels={showLabels}
        onScrubChange={(t) => {
          setIsPreviewPlaying(false);
          onChangeState({ scrubTime: t });
        }}
        onTogglePreview={() => setIsPreviewPlaying((v) => !v)}
        onSelectBlock={(id) => onChangeState({ selectedBlockId: id })}
        onMoveBlock={handleMoveBlock}
        onResizeBlock={handleResizeBlock}
        onRemoveBlock={handleRemoveBlock}
      />

      {/* Compact Vertical Action Cards with Trion Cost */}
      <ActionDeck
        unit={activeUnit}
        disabled={isExecuting || activeUnit.bailed || outcome !== "ongoing"}
        showLabels={showLabels}
        onTapAction={handleTapAction}
        deckIds={deckIds}
      />
    </div>
  );
}
