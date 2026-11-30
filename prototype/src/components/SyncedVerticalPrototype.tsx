import React, { useEffect, useState } from "react";
import {
  AlertTriangle,
  ChevronLeft,
  ChevronRight,
  Crosshair,
  Footprints,
  Play,
  RefreshCw,
  ScrollText,
  Shield,
  Sparkles,
  Swords,
  Target,
  Trophy,
  X,
  Zap,
} from "lucide-react";
import {
  TRIGGERS,
  TURN_DURATION,
  getDistrict,
  getPlannedTrionCost,
  getUnitDeckIds,
  type PlannedBlock,
  type UnitState,
} from "@/engine/gameEngine";
import type { MirroredPrototypeFrame } from "@/engine/matchMirror";
import { OperatorPlatform } from "@/components/OperatorPlatform";
import { TokyoBattleCanvas } from "@/game/TokyoBattleCanvas";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Progress } from "@/components/ui/progress";

interface SyncedVerticalPrototypeProps {
  frame: MirroredPrototypeFrame;
  showLabels: boolean;
  videoPlaying: boolean;
  onSeekVideo?: (t: number) => void;
}

const AKIHABARA = getDistrict("akihabara");

function RoleIcon({ band }: { band: UnitState["rangeBand"] }) {
  if (band === "close") return <Swords className="h-3.5 w-3.5" />;
  if (band === "mid") return <Target className="h-3.5 w-3.5" />;
  return <Crosshair className="h-3.5 w-3.5" />;
}

/**
 * Vertical 9:16 shadcn/ui Prototype UI synchronized live to match.mp4.
 * Mirrors every exact screen, unit switch, HP ring, action card tap,
 * Planned Sequence timeline block, 6.0s execution scrub, and Victory modal —
 * while remaining interactive whenever you want to scrub, drag blocks, or test the GTA V wheel!
 */
export function SyncedVerticalPrototype({
  frame,
  showLabels,
  videoPlaying,
}: SyncedVerticalPrototypeProps) {
  // Interactive local overrides (reset automatically whenever the video moves to a new state)
  const [manualScrub, setManualScrub] = useState<number | null>(null);
  const [manualUnitId, setManualUnitId] = useState<string | null>(null);
  const [manualCarousel, setManualCarousel] = useState<number | null>(null);
  const [extraBlocks, setExtraBlocks] = useState<Record<string, PlannedBlock[]>>({});
  const [blockShifts, setBlockShifts] = useState<Record<string, number>>({});
  const [wheelOpen, setWheelOpen] = useState(false);
  const [logOpen, setLogOpen] = useState(false);

  // Re-sync cleanly when video state advances
  useEffect(() => {
    setManualScrub(null);
    setManualUnitId(null);
    setManualCarousel(null);
    setExtraBlocks({});
    setBlockShifts({});
  }, [frame.state.id]);

  // Also re-sync manual scrub when video resumes playing
  useEffect(() => {
    if (videoPlaying) setManualScrub(null);
  }, [videoPlaying]);

  const playerUnits = frame.units
    .filter((u) => u.team === 0)
    .map((u) => {
      const merged = [...u.blocks, ...(extraBlocks[u.id] || [])].map((b) =>
        blockShifts[b.id] !== undefined ? { ...b, start: blockShifts[b.id] } : b
      );
      return { ...u, blocks: merged };
    });
  const allUnits = [...playerUnits, ...frame.units.filter((u) => u.team === 1)];

  const activeUnitId = manualUnitId || frame.activeUnitId;
  const activeUnit = playerUnits.find((u) => u.id === activeUnitId) || playerUnits[0];
  const activeIdx = Math.max(0, playerUnits.findIndex((u) => u.id === activeUnit.id));
  const scrubTime = manualScrub ?? frame.scrubTime;
  const carouselIdx = manualCarousel ?? frame.carouselIdx;

  // --- SCREEN 0: WELCOME ---
  if (frame.screen === "welcome") {
    return (
      <div className="flex flex-col h-full bg-[#090c12] text-foreground overflow-hidden">
        <div className="px-3.5 pt-4 pb-3 border-b border-border bg-card/80">
          {showLabels && <div className="ui-name-tag text-sky-400 mb-1">WELCOME · SYNCED TO 00:00</div>}
          <div className="flex items-center justify-between">
            <h2 className="text-sm font-black tracking-wider uppercase">TRION TACTICS</h2>
            <Badge variant="default" className="font-mono text-[9px]">VERTICAL UI</Badge>
          </div>
          <p className="text-[11px] text-muted-foreground mt-0.5">
            3v3 simultaneous 6-second tactics · Akihabara Electric Town
          </p>
        </div>

        <div className="flex-1 flex flex-col items-center justify-center p-4 text-center space-y-4">
          <div className="h-16 w-16 rounded-2xl border border-sky-400/50 bg-sky-500/15 flex items-center justify-center">
            <Shield className="h-8 w-8 text-sky-400" />
          </div>
          <div className="space-y-1 max-w-[260px]">
            <div className="text-sm font-bold">Border Away-Mission Sim</div>
            <p className="text-[11px] text-muted-foreground leading-relaxed">
              Mirrors the original recording live. Scrub past 00:04 to enter the new Range-Based Squad Carousel, or 00:28 for the Vertical Battle HUD.
            </p>
          </div>
          <div className="w-full max-w-[260px] space-y-2">
            <div className="rounded-lg border border-sky-400/50 bg-sky-500/15 py-2 text-xs font-bold text-sky-200">
              Continue as Guest → Choose Squad
            </div>
            <div className="rounded-lg border border-border bg-card py-1.5 text-[11px] text-muted-foreground">
              Sign In / Profile
            </div>
          </div>
        </div>
      </div>
    );
  }

  // --- SCREEN 1: CHOOSE YOUR SQUAD (Fortnite-Style Vertical Platform + Carousel) ---
  if (frame.screen === "squad") {
    const inspected = playerUnits[carouselIdx] || playerUnits[0];
    const equipTrion = [...inspected.mainSlots, ...inspected.subSlots].reduce(
      (s, id) => s + (TRIGGERS[id]?.equipCost || 0),
      0
    );

    return (
      <div className="flex flex-col h-full bg-[#090c12] text-foreground overflow-hidden">
        <div className="px-3 pt-2.5 pb-2 border-b border-border bg-card/70 shrink-0">
          {showLabels && <div className="ui-name-tag text-sky-400 mb-0.5">CHOOSE YOUR SQUAD · RANGE MODEL</div>}
          <div className="flex items-center justify-between gap-2">
            <div>
              <h2 className="text-xs font-extrabold tracking-wide uppercase">Choose Your Squad</h2>
              <p className="text-[10px] text-muted-foreground leading-tight">
                Range-based roles (Close · Mid · Long) — carousel synced to original Hangar.
              </p>
            </div>
            <Badge variant="outline" className="font-mono text-[9px]">
              {carouselIdx + 1} / 3
            </Badge>
          </div>
        </div>

        <div className="flex-1 overflow-y-auto px-3 py-2.5 space-y-2.5">
          {/* Carousel Platform */}
          <div className="relative">
            {showLabels && (
              <div className="ui-name-tag text-amber-300 mb-1">
                FORTNITE-STYLE VERTICAL PLATFORM · CAROUSEL
              </div>
            )}
            <OperatorPlatform unit={inspected} showLabels={showLabels} />

            <button
              onClick={() => setManualCarousel((carouselIdx + 2) % 3)}
              className="absolute left-2 top-[118px] z-20 h-7 w-7 rounded-full border border-border bg-background/85 flex items-center justify-center hover:bg-accent cursor-pointer"
              aria-label="Prev squad role"
            >
              <ChevronLeft className="h-4 w-4" />
            </button>
            <button
              onClick={() => setManualCarousel((carouselIdx + 1) % 3)}
              className="absolute right-2 top-[118px] z-20 h-7 w-7 rounded-full border border-border bg-background/85 flex items-center justify-center hover:bg-accent cursor-pointer"
              aria-label="Next squad role"
            >
              <ChevronRight className="h-4 w-4" />
            </button>
          </div>

          {/* Range Role Header & Dots */}
          <div className="space-y-1">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-1.5">
                <span className="text-xs font-bold">{inspected.roleTitle}</span>
                <Badge
                  variant={
                    inspected.rangeBand === "close" ? "emerald" : inspected.rangeBand === "mid" ? "default" : "amber"
                  }
                >
                  {inspected.rangeLabel}
                </Badge>
              </div>
              <div className="flex gap-1.5">
                {playerUnits.map((u, i) => (
                  <button
                    key={u.id}
                    onClick={() => setManualCarousel(i)}
                    className={`h-2 rounded-full transition-all cursor-pointer ${i === carouselIdx ? "w-6" : "w-2 opacity-40"}`}
                    style={{ backgroundColor: u.accent }}
                  />
                ))}
              </div>
            </div>
            <p className="text-[10px] text-muted-foreground leading-relaxed">{inspected.shortDescriptor}</p>
          </div>

          {/* Trigger Holder Summary */}
          <div className="space-y-1.5 rounded-lg border border-border bg-card/70 p-2">
            <div className="flex justify-between text-[9px] font-mono text-muted-foreground">
              <span>TRIGGER HOLDER (MAIN 4 / SUB 4)</span>
              <span className="text-sky-300 font-bold">{equipTrion} / 100 T</span>
            </div>
            <Progress value={Math.min(100, equipTrion)} indicatorClassName="bg-sky-400" />
            <div className="grid grid-cols-2 gap-1.5 pt-1">
              {[...inspected.mainSlots.slice(0, 4), ...inspected.subSlots.slice(0, 2)].map((id, i) => {
                const tr = id ? TRIGGERS[id] : null;
                return (
                  <div
                    key={`${id}_${i}`}
                    className="flex items-center justify-between rounded border border-border bg-background/80 px-1.5 py-1 text-[10px]"
                  >
                    <span className="font-semibold truncate">{tr ? tr.name : "— Empty —"}</span>
                    {tr && <span className="font-mono text-[9px] text-sky-300">{tr.equipCost}T</span>}
                  </div>
                );
              })}
            </div>
          </div>
        </div>

        <div className="p-2.5 border-t border-border bg-card/90 shrink-0">
          <div className="w-full rounded-md bg-sky-500 text-[#04131c] py-2 text-center text-xs font-extrabold tracking-wide">
            ▶ PLAY VS AI · AKIHABARA
          </div>
        </div>
      </div>
    );
  }

  // --- SCREEN 2: VERTICAL TACTICAL BATTLE HUD (SYNCED TO EXACT ACTIONS) ---
  const deckIds = getUnitDeckIds(activeUnit);
  const trionUsed = getPlannedTrionCost(activeUnit);
  const trionAvail = Math.max(0, activeUnit.trion - trionUsed);

  const handleTapExtraCard = (triggerId: string) => {
    const def = TRIGGERS[triggerId];
    if (!def) return;
    const laneBlocks = activeUnit.blocks.filter((b) => b.lane === def.lane).sort((a, b) => a.start - b.start);
    const lastEnd = laneBlocks.length ? laneBlocks[laneBlocks.length - 1].start + laneBlocks[laneBlocks.length - 1].duration : 0;
    const start = Math.round(lastEnd * 10) / 10;
    const rem = Math.round((TURN_DURATION - start) * 10) / 10;
    if (rem < 0.3) return;
    const dur = Math.min(def.duration, rem);
    const nb: PlannedBlock = {
      id: `extra_${Date.now().toString(36)}`,
      triggerId,
      lane: def.lane,
      start,
      duration: Number(dur.toFixed(1)),
      target: { x: activeUnit.pos.x + 4, y: activeUnit.pos.y - 3 },
    };
    setExtraBlocks((prev) => ({ ...prev, [activeUnit.id]: [...(prev[activeUnit.id] || []), nb] }));
    setManualScrub(Number(Math.min(TURN_DURATION, start + dur * 0.7).toFixed(1)));
  };

  const renderTimelineLane = (lane: "move" | "action", label: string) => {
    const blocks = activeUnit.blocks.filter((b) => b.lane === lane).sort((a, b) => a.start - b.start);
    const lastEnd = blocks.length ? blocks[blocks.length - 1].start + blocks[blocks.length - 1].duration : 0;
    const ghostDef = frame.ghostTriggerId ? TRIGGERS[frame.ghostTriggerId] : null;
    const showGhost = ghostDef && ghostDef.lane === lane && lastEnd < TURN_DURATION - 0.3;

    return (
      <div className="grid grid-cols-[48px_1fr] items-center gap-1">
        <span className="text-[8.5px] font-mono font-bold uppercase text-muted-foreground">{label}</span>
        <div className="relative h-7 rounded bg-background/95 border border-border overflow-hidden">
          {[1, 2, 3, 4, 5].map((s) => (
            <div key={s} className="absolute top-0 bottom-0 w-px bg-border/60" style={{ left: `${(s / 6) * 100}%` }} />
          ))}

          {blocks.map((b) => {
            const def = TRIGGERS[b.triggerId];
            if (!def) return null;
            return (
              <div
                key={b.id}
                onPointerDown={(e) => {
                  e.stopPropagation();
                  const track = e.currentTarget.parentElement!;
                  const tw = track.getBoundingClientRect().width;
                  const sx = e.clientX;
                  const orig = b.start;
                  const onMove = (ev: PointerEvent) => {
                    const dt = ((ev.clientX - sx) / tw) * TURN_DURATION;
                    const next = Math.max(0, Math.min(TURN_DURATION - b.duration, Math.round((orig + dt) * 10) / 10));
                    setBlockShifts((p) => ({ ...p, [b.id]: next }));
                  };
                  const onUp = () => {
                    window.removeEventListener("pointermove", onMove);
                    window.removeEventListener("pointerup", onUp);
                  };
                  window.addEventListener("pointermove", onMove);
                  window.addEventListener("pointerup", onUp);
                }}
                style={{
                  left: `${(b.start / TURN_DURATION) * 100}%`,
                  width: `${Math.max(8, (b.duration / TURN_DURATION) * 100)}%`,
                  backgroundColor: `${def.accent}33`,
                  borderColor: `${def.accent}dd`,
                }}
                title={`${def.name} (${b.start.toFixed(1)}s–${(b.start + b.duration).toFixed(1)}s) · Drag horizontally`}
                className="absolute top-0.5 bottom-0.5 rounded border px-1 flex items-center justify-between cursor-grab active:cursor-grabbing select-none overflow-hidden z-10"
              >
                <span className="text-[9.5px] font-bold truncate text-foreground">{def.name}</span>
              </div>
            );
          })}

          {/* Ghost Preview Block while targeting in original video */}
          {showGhost && ghostDef && (
            <div
              style={{
                left: `${(lastEnd / TURN_DURATION) * 100}%`,
                width: `${Math.max(9, (Math.min(ghostDef.duration, TURN_DURATION - lastEnd) / TURN_DURATION) * 100)}%`,
                borderColor: ghostDef.accent,
                backgroundColor: `${ghostDef.accent}1f`,
              }}
              className="absolute top-0.5 bottom-0.5 rounded border border-dashed px-1 flex items-center animate-pulse z-10"
            >
              <span className="text-[9px] font-mono font-bold truncate" style={{ color: ghostDef.accent }}>
                + {ghostDef.name}
              </span>
            </div>
          )}

          {/* Scrub Playhead */}
          <div
            className="absolute top-0 bottom-0 w-[2px] bg-sky-400 pointer-events-none z-20"
            style={{ left: `${(scrubTime / TURN_DURATION) * 100}%` }}
          />
        </div>
      </div>
    );
  };

  return (
    <div className="flex flex-col h-full bg-[#090c12] text-foreground overflow-hidden">
      {/* Compact Vertical Top Bar */}
      <div className="h-8 px-2.5 border-b border-border bg-card/90 flex items-center justify-between gap-1.5 shrink-0">
        <div className="flex items-center gap-1.5 min-w-0">
          <Badge variant="default" className="font-mono text-[9px] px-1.5 py-0">
            TURN {frame.turn}
          </Badge>
          <span className="text-[10px] text-muted-foreground truncate">Akihabara · Synced</span>
        </div>
        <div className="flex items-center gap-1 shrink-0">
          <Button
            size="sm"
            variant={logOpen ? "default" : "outline"}
            className="h-5 px-1.5 text-[9.5px]"
            onClick={() => setLogOpen((v) => !v)}
          >
            <ScrollText className="h-2.5 w-2.5" /> Log
          </Button>
          <span
            className={`inline-flex items-center gap-1 rounded px-1.5 py-0.5 text-[9.5px] font-mono font-bold ${
              frame.isExecuting
                ? "bg-amber-500/25 border border-amber-400 text-amber-200 animate-pulse"
                : "bg-sky-500/20 border border-sky-400/50 text-sky-200"
            }`}
          >
            <Play className="h-2.5 w-2.5 fill-current" />
            {frame.isExecuting ? "EXECUTING 6s" : "PLANNING"}
          </span>
        </div>
      </div>

      {/* Tactical Akihabara Viewport + Upper-Left Squad Rings + Lower-Left GTA V Switcher */}
      <div className="relative flex-1 min-h-[210px] bg-[#0a0e16] overflow-hidden">
        <TokyoBattleCanvas
          district={AKIHABARA}
          units={allUnits}
          wires={[]}
          activeUnitId={activeUnit.id}
          selectedBlockId={activeUnit.blocks[activeUnit.blocks.length - 1]?.id ?? null}
          scrubTime={scrubTime}
          isExecuting={frame.isExecuting}
          playbackFrame={null}
          playbackFx={[]}
          onMapTap={() => {}}
          onSelectUnit={(id) => setManualUnitId(id)}
        />

        {/* UPPER-LEFT: VERTICAL SQUAD STATUS ICONS + HEALTH RINGS */}
        <div className="absolute top-2 left-2 z-20 flex flex-col gap-1">
          {showLabels && (
            <span className="ui-name-tag rounded bg-sky-500/25 border border-sky-400/60 px-1.5 py-0.5 text-sky-200 w-fit">
              SQUAD STATUS (VERTICAL)
            </span>
          )}
          {playerUnits.map((u) => {
            const isAct = u.id === activeUnit.id;
            const hpPct = u.bailed ? 0 : Math.max(0, Math.min(100, (u.hp / u.maxHp) * 100));
            const r = 12;
            const circ = 2 * Math.PI * r;
            const dash = circ * (1 - hpPct / 100);
            return (
              <button
                key={u.id}
                onClick={() => setManualUnitId(u.id)}
                className={`flex items-center gap-1.5 rounded-lg border pl-1 pr-2 py-0.5 backdrop-blur-md cursor-pointer transition-all ${
                  u.bailed
                    ? "bg-background/55 border-red-900/60 opacity-55"
                    : isAct
                      ? "bg-card/95 border-white/85 shadow"
                      : "bg-background/80 border-border/80"
                }`}
              >
                <div className="relative h-7 w-7 flex items-center justify-center shrink-0">
                  <svg className="h-7 w-7 -rotate-90" viewBox="0 0 30 30">
                    <circle cx="15" cy="15" r={r} fill="#0d1320" stroke="#1f293d" strokeWidth="2.8" />
                    <circle
                      cx="15"
                      cy="15"
                      r={r}
                      fill="none"
                      stroke={hpPct > 40 ? u.accent : "#ef4444"}
                      strokeWidth="2.8"
                      strokeDasharray={circ}
                      strokeDashoffset={dash}
                      strokeLinecap="round"
                    />
                  </svg>
                  <span className="absolute inset-0 flex items-center justify-center" style={{ color: u.accent }}>
                    <RoleIcon band={u.rangeBand} />
                  </span>
                </div>
                <div className="text-left leading-tight">
                  <div className="text-[9.5px] font-mono font-extrabold">{u.code}</div>
                  <div className={`text-[9px] font-mono ${u.bailed ? "text-red-400 font-bold" : "text-muted-foreground"}`}>
                    {u.bailed ? "OUT" : `${u.hp} HP`}
                  </div>
                </div>
              </button>
            );
          })}
        </div>

        {/* UPPER-RIGHT: NAMED BATTLEFIELD TAG / COMBAT LOG */}
        {!logOpen && showLabels && (
          <div className="absolute top-2 right-2 z-10 pointer-events-none">
            <span className="ui-name-tag rounded bg-card/90 border border-border px-1.5 py-0.5 text-muted-foreground">
              AKIHABARA MAP · SYNCED
            </span>
          </div>
        )}
        {logOpen && (
          <div className="absolute top-2 right-2 z-30 w-[205px] max-h-[165px] rounded-lg border border-border bg-card/95 backdrop-blur-md shadow-xl flex flex-col overflow-hidden">
            <div className="px-2 py-1 border-b border-border flex items-center justify-between">
              <span className="ui-name-tag text-sky-300">TURN {frame.turn} LOG</span>
              <button onClick={() => setLogOpen(false)} className="cursor-pointer text-muted-foreground">
                <X className="h-3 w-3" />
              </button>
            </div>
            <div className="p-2 overflow-y-auto font-mono text-[9.5px] text-muted-foreground whitespace-pre-wrap">
              {frame.combatLog || "No combat events yet."}
            </div>
          </div>
        )}

        {/* LOWER-LEFT: GTA V SINGLE ACTIVE OPERATOR CARD + SWITCH WHEEL */}
        <div className="absolute bottom-2 left-2 z-20 flex flex-col items-start gap-1">
          {showLabels && (
            <span className="ui-name-tag rounded bg-amber-500/25 border border-amber-400/60 px-1.5 py-0.5 text-amber-200">
              ACTIVE OPERATOR · GTA V SWITCHER
            </span>
          )}

          {wheelOpen && (
            <div className="rounded-lg border border-sky-400/60 bg-card/95 backdrop-blur-md p-1.5 shadow-xl w-[204px] space-y-1">
              <div className="flex items-center justify-between">
                <span className="ui-name-tag text-sky-300">GTA V CHARACTER WHEEL</span>
                <button onClick={() => setWheelOpen(false)} className="cursor-pointer text-muted-foreground">
                  <X className="h-3 w-3" />
                </button>
              </div>
              <div className="grid grid-cols-3 gap-1">
                {playerUnits.map((u) => (
                  <button
                    key={u.id}
                    onClick={() => {
                      setManualUnitId(u.id);
                      setWheelOpen(false);
                    }}
                    style={{ borderColor: u.id === activeUnit.id ? u.accent : undefined }}
                    className="rounded border border-border bg-secondary/70 p-1 flex flex-col items-center gap-0.5 cursor-pointer"
                  >
                    <span style={{ color: u.accent }}><RoleIcon band={u.rangeBand} /></span>
                    <span className="text-[9px] font-mono font-bold">{u.code}</span>
                    <span className="text-[8px] font-mono text-muted-foreground uppercase">{u.bailed ? "OUT" : u.rangeBand}</span>
                  </button>
                ))}
              </div>
            </div>
          )}

          <div className="flex items-center gap-1 rounded-lg border border-border bg-card/92 backdrop-blur-md p-1 shadow-lg">
            <button
              onClick={() => setManualUnitId(playerUnits[(activeIdx + 2) % 3].id)}
              className="h-6 w-6 rounded hover:bg-accent flex items-center justify-center cursor-pointer"
            >
              <ChevronLeft className="h-3.5 w-3.5" />
            </button>
            <button
              onClick={() => setWheelOpen((v) => !v)}
              className="flex items-center gap-1.5 px-1 text-left cursor-pointer"
              title="Click to open GTA V Character Wheel"
            >
              <div
                className="h-7 w-7 rounded-md flex items-center justify-center border"
                style={{ backgroundColor: `${activeUnit.accent}22`, borderColor: activeUnit.accent, color: activeUnit.accent }}
              >
                <RoleIcon band={activeUnit.rangeBand} />
              </div>
              <div className="leading-tight min-w-[82px]">
                <div className="text-[10.5px] font-bold truncate">{activeUnit.roleTitle.replace("-Range ", " ")}</div>
                <div className="text-[8.5px] font-mono" style={{ color: activeUnit.accent }}>
                  {activeUnit.rangeLabel}
                </div>
              </div>
              <RefreshCw className="h-3 w-3 text-muted-foreground" />
            </button>
            <button
              onClick={() => setManualUnitId(playerUnits[(activeIdx + 1) % 3].id)}
              className="h-6 w-6 rounded hover:bg-accent flex items-center justify-center cursor-pointer"
            >
              <ChevronRight className="h-3.5 w-3.5" />
            </button>
          </div>
        </div>

        {/* VICTORY OVERLAY (at Turn 20 Victory timestamp!) */}
        {frame.isVictory && (
          <div className="absolute inset-0 z-30 bg-black/75 backdrop-blur-sm flex items-center justify-center p-4">
            <div className="rounded-xl border border-emerald-400/50 bg-card p-4 text-center space-y-2 max-w-[240px]">
              <Trophy className="h-8 w-8 text-emerald-400 mx-auto" />
              <div className="text-lg font-black text-emerald-400 tracking-wider">VICTORY</div>
              <div className="text-[11px] text-muted-foreground">Match ended after 20 turns · Sniper survived at 10 HP</div>
            </div>
          </div>
        )}
      </div>

      {/* Synced UX Comparison Strip (highlights fixes when original hit an error!) */}
      <div
        className={`px-2.5 py-1 border-t border-border text-[9.5px] flex items-center gap-1.5 shrink-0 ${
          frame.isErrorInOriginal
            ? "bg-amber-500/15 text-amber-200 border-amber-500/40"
            : "bg-secondary/50 text-muted-foreground"
        }`}
      >
        {frame.isErrorInOriginal && <AlertTriangle className="h-3 w-3 text-amber-400 shrink-0" />}
        <span className="truncate">{frame.uxComparisonNote}</span>
      </div>

      {/* PLANNED SEQUENCE OF ACTIONS (Scrubbable + Draggable 6.0s Timeline) */}
      <div className="px-2 py-1.5 bg-card border-t border-border space-y-1 shrink-0">
        <div className="flex items-center justify-between gap-1">
          <span
            className={`ui-name-tag truncate ${
              showLabels
                ? "rounded bg-amber-500/20 border border-amber-400/50 px-1 py-0.5 text-amber-200"
                : "text-muted-foreground"
            }`}
          >
            PLANNED SEQUENCE OF ACTIONS
          </span>
          <div className="flex items-center gap-1.5 font-mono text-[9.5px]">
            <span className="text-sky-300 font-bold">{scrubTime.toFixed(1)}s / 6.0s</span>
            <span className="text-sky-300 bg-sky-500/10 border border-sky-500/30 rounded px-1">
              <Zap className="inline h-2.5 w-2.5" />
              {trionUsed}T
            </span>
          </div>
        </div>

        {/* Interactive Scrub Ruler */}
        <div className="grid grid-cols-[48px_1fr] items-center gap-1">
          <span className="text-[8.5px] font-mono text-muted-foreground uppercase">SCRUB</span>
          <div
            onPointerDown={(e) => {
              const el = e.currentTarget;
              const setAt = (cx: number) => {
                const r = el.getBoundingClientRect();
                const f = Math.max(0, Math.min(1, (cx - r.left) / r.width));
                setManualScrub(Math.round(f * TURN_DURATION * 10) / 10);
              };
              setAt(e.clientX);
              const onM = (ev: PointerEvent) => setAt(ev.clientX);
              const onU = () => {
                window.removeEventListener("pointermove", onM);
                window.removeEventListener("pointerup", onU);
              };
              window.addEventListener("pointermove", onM);
              window.addEventListener("pointerup", onU);
            }}
            className="relative h-4 rounded bg-secondary/70 border border-border cursor-ew-resize select-none flex items-center"
          >
            {[0, 1, 2, 3, 4, 5, 6].map((s) => (
              <span
                key={s}
                className="absolute text-[8px] font-mono text-muted-foreground -translate-x-1/2 pointer-events-none"
                style={{ left: s === 0 ? "4%" : s === 6 ? "96%" : `${(s / 6) * 100}%` }}
              >
                {s}s
              </span>
            ))}
            <div
              className="absolute top-0 bottom-0 w-2.5 -ml-1.25 rounded-sm bg-sky-400 border border-white pointer-events-none"
              style={{ left: `${(scrubTime / TURN_DURATION) * 100}%` }}
            />
          </div>
        </div>

        {renderTimelineLane("move", "MOVE")}
        {renderTimelineLane("action", "TRIGGER")}
      </div>

      {/* ACTION DECK: COMPACT VERTICAL CARDS WITH MANA (TRION) COST */}
      <div className="px-2 pt-1.5 pb-2 bg-[#0c1018] border-t border-border space-y-1 shrink-0">
        <div className="flex items-center justify-between">
          <span
            className={`ui-name-tag ${
              showLabels
                ? "rounded bg-emerald-500/20 border border-emerald-400/50 px-1 py-0.5 text-emerald-200"
                : "text-muted-foreground"
            }`}
          >
            ACTION DECK · VERTICAL CARDS
          </span>
          <span className="text-[9px] font-mono text-muted-foreground">
            Tap → appends next · <b className="text-sky-300">{trionAvail}T</b>
          </span>
        </div>

        <div className="flex items-stretch gap-1 overflow-x-auto pb-0.5">
          {deckIds.map((id) => {
            const trg = TRIGGERS[id];
            if (!trg) return null;
            const isHighlighted = frame.highlightedTriggerId === id;
            return (
              <button
                key={id}
                onClick={() => handleTapExtraCard(id)}
                style={{
                  borderColor: isHighlighted ? "#ffffff" : `${trg.accent}77`,
                  boxShadow: isHighlighted ? `0 0 0 1px ${trg.accent}, 0 0 12px ${trg.accent}66` : undefined,
                }}
                className={`relative w-[58px] h-[82px] shrink-0 rounded-md border p-1 flex flex-col justify-between text-left cursor-pointer transition-all ${
                  isHighlighted ? "bg-accent -translate-y-0.5" : "bg-card hover:bg-accent/60"
                }`}
              >
                <div className="flex items-center justify-between w-full">
                  <span
                    className={`inline-flex items-center rounded px-1 py-0.2 text-[8.5px] font-mono font-extrabold ${
                      trg.trionCost === 0 ? "bg-secondary text-muted-foreground" : "bg-sky-500/20 text-sky-300"
                    }`}
                  >
                    ⚡{trg.trionCost}
                  </span>
                  <span className="h-1.5 w-1.5 rounded-full" style={{ backgroundColor: trg.accent }} />
                </div>

                <div className="flex flex-col items-center justify-center gap-0.5 my-auto">
                  <div
                    className="h-6 w-6 rounded flex items-center justify-center border"
                    style={{ backgroundColor: `${trg.accent}1f`, borderColor: `${trg.accent}55`, color: trg.accent }}
                  >
                    {trg.kind === "move" ? (
                      <Footprints className="h-3.5 w-3.5" />
                    ) : trg.kind === "melee" ? (
                      <Swords className="h-3.5 w-3.5" />
                    ) : trg.kind === "shield" ? (
                      <Shield className="h-3.5 w-3.5" />
                    ) : trg.kind === "ranged" ? (
                      <Crosshair className="h-3.5 w-3.5" />
                    ) : (
                      <Sparkles className="h-3.5 w-3.5" />
                    )}
                  </div>
                </div>

                <div className="w-full text-center leading-tight">
                  <div className="text-[9px] font-bold truncate">{trg.name}</div>
                  <div className="text-[8px] font-mono text-muted-foreground">
                    {trg.kind === "shield" ? "Hold" : `${trg.duration.toFixed(1)}s`}
                  </div>
                </div>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
