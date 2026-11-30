import React, { useRef } from "react";
import { GripVertical, Pause, Play, X, Zap } from "lucide-react";
import {
  TRIGGERS,
  TURN_DURATION,
  getPlannedTrionCost,
  type LaneKind,
  type PlannedBlock,
  type UnitState,
} from "@/engine/gameEngine";
import { Button } from "@/components/ui/button";

interface PlannedTimelineProps {
  unit: UnitState;
  selectedBlockId: string | null;
  scrubTime: number;
  isPreviewPlaying: boolean;
  showLabels: boolean;
  onScrubChange: (t: number) => void;
  onTogglePreview: () => void;
  onSelectBlock: (blockId: string) => void;
  onMoveBlock: (blockId: string, newStart: number) => void;
  onResizeBlock: (blockId: string, newDuration: number) => void;
  onRemoveBlock: (blockId: string) => void;
}

const snap = (v: number) => Math.round(v * 10) / 10;

export function PlannedTimeline({
  unit,
  selectedBlockId,
  scrubTime,
  isPreviewPlaying,
  showLabels,
  onScrubChange,
  onTogglePreview,
  onSelectBlock,
  onMoveBlock,
  onResizeBlock,
  onRemoveBlock,
}: PlannedTimelineProps) {
  const trackRef = useRef<HTMLDivElement | null>(null);
  const trionSpend = getPlannedTrionCost(unit);

  const clientXToTime = (clientX: number) => {
    const el = trackRef.current;
    if (!el) return 0;
    const r = el.getBoundingClientRect();
    const frac = Math.max(0, Math.min(1, (clientX - r.left) / r.width));
    return snap(frac * TURN_DURATION);
  };

  const startScrub = (e: React.PointerEvent<HTMLDivElement>) => {
    const target = e.currentTarget;
    target.setPointerCapture(e.pointerId);
    onScrubChange(clientXToTime(e.clientX));
    const onMove = (ev: PointerEvent) => onScrubChange(clientXToTime(ev.clientX));
    const onUp = () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", onUp);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
  };

  const startDragBlock = (e: React.PointerEvent<HTMLDivElement>, block: PlannedBlock) => {
    e.stopPropagation();
    onSelectBlock(block.id);
    const track = trackRef.current;
    if (!track) return;
    const trackW = track.getBoundingClientRect().width;
    const startX = e.clientX;
    const origStart = block.start;

    const onMove = (ev: PointerEvent) => {
      const dt = ((ev.clientX - startX) / trackW) * TURN_DURATION;
      const clamped = Math.max(0, Math.min(TURN_DURATION - block.duration, snap(origStart + dt)));
      onMoveBlock(block.id, clamped);
    };
    const onUp = () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", onUp);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
  };

  const startResizeBlock = (e: React.PointerEvent<HTMLDivElement>, block: PlannedBlock) => {
    e.stopPropagation();
    const track = trackRef.current;
    if (!track) return;
    const trackW = track.getBoundingClientRect().width;
    const startX = e.clientX;
    const origDur = block.duration;

    const onMove = (ev: PointerEvent) => {
      const dt = ((ev.clientX - startX) / trackW) * TURN_DURATION;
      const maxDur = TURN_DURATION - block.start;
      const nextDur = Math.max(0.4, Math.min(maxDur, snap(origDur + dt)));
      onResizeBlock(block.id, nextDur);
    };
    const onUp = () => {
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", onUp);
    };
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
  };

  const renderLane = (lane: LaneKind, label: string) => {
    const blocks = unit.blocks
      .filter((b) => b.lane === lane)
      .sort((a, b) => a.start - b.start);

    return (
      <div className="grid grid-cols-[54px_1fr] items-center gap-1.5">
        <div className="text-[9px] font-mono font-bold uppercase text-muted-foreground tracking-wider leading-tight">
          {label}
        </div>
        <div className="relative h-8 rounded-md bg-background/90 border border-border overflow-hidden">
          {/* 1-second grid lines */}
          {[1, 2, 3, 4, 5].map((sec) => (
            <div
              key={sec}
              className="absolute top-0 bottom-0 w-px bg-border/60 pointer-events-none"
              style={{ left: `${(sec / TURN_DURATION) * 100}%` }}
            />
          ))}

          {/* Draggable Planned Action Cards */}
          {blocks.map((b) => {
            const def = TRIGGERS[b.triggerId];
            if (!def) return null;
            const leftPct = (b.start / TURN_DURATION) * 100;
            const widthPct = (b.duration / TURN_DURATION) * 100;
            const isSel = b.id === selectedBlockId;

            return (
              <div
                key={b.id}
                onPointerDown={(e) => startDragBlock(e, b)}
                style={{
                  left: `${leftPct}%`,
                  width: `${Math.max(7, widthPct)}%`,
                  backgroundColor: `${def.accent}2e`,
                  borderColor: isSel ? "#ffffff" : `${def.accent}cc`,
                }}
                title={`${def.name} (${b.start.toFixed(1)}s–${(b.start + b.duration).toFixed(1)}s) · Drag to reposition`}
                className={`absolute top-0.5 bottom-0.5 rounded border px-1 flex items-center justify-between gap-0.5 cursor-grab active:cursor-grabbing select-none overflow-hidden transition-shadow ${
                  isSel ? "z-20 shadow-[0_0_0_1px_#fff]" : "z-10"
                }`}
              >
                <div className="flex items-center gap-0.5 min-w-0">
                  {widthPct >= 16 && <GripVertical className="h-2.5 w-2.5 shrink-0 opacity-65" />}
                  <span className="text-[10px] font-bold truncate text-foreground">
                    {widthPct >= 16 ? def.name : def.name.slice(0, 3)}
                  </span>
                </div>
                {(widthPct >= 16 || isSel) && <button
                  onPointerDown={(e) => e.stopPropagation()}
                  onClick={(e) => {
                    e.stopPropagation();
                    onRemoveBlock(b.id);
                  }}
                  className="h-4 w-4 rounded hover:bg-black/40 flex items-center justify-center shrink-0 cursor-pointer"
                  aria-label={`Remove ${def.name}`}
                >
                  <X className="h-2.5 w-2.5" />
                </button>}
                {def.resizable && (
                  <div
                    onPointerDown={(e) => startResizeBlock(e, b)}
                    title="Drag right edge to adjust duration"
                    className="absolute right-0 top-0 bottom-0 w-1.5 cursor-ew-resize bg-white/20 hover:bg-white/60"
                  />
                )}
              </div>
            );
          })}

          {/* Vertical Scrub Playhead */}
          <div
            className="absolute top-0 bottom-0 w-[2px] bg-sky-400 pointer-events-none z-30"
            style={{ left: `${(scrubTime / TURN_DURATION) * 100}%` }}
          />
        </div>
      </div>
    );
  };

  return (
    <div className="px-2.5 py-2 bg-card border-t border-border space-y-1.5 shrink-0">
      {/* Header row with named UI element + scrub controls */}
      <div className="flex items-center justify-between gap-2">
        <div className="flex items-center gap-1.5 min-w-0">
          <span
            className={`ui-name-tag truncate ${
              showLabels
                ? "rounded bg-amber-500/20 border border-amber-400/50 px-1.5 py-0.5 text-amber-200"
                : "text-muted-foreground"
            }`}
          >
            {showLabels ? "PLANNED SEQUENCE OF ACTIONS" : "YOUR 6-SECOND PLAN"}
          </span>
          <span className="text-[10px] font-mono text-sky-300 font-bold">
            {scrubTime.toFixed(1)}s / 6.0s
          </span>
        </div>

        <div className="flex items-center gap-1.5 shrink-0">
          <span className="inline-flex items-center gap-0.5 text-[10px] font-mono text-sky-300 bg-sky-500/10 border border-sky-500/30 rounded px-1.5 py-0.5">
            <Zap className="h-2.5 w-2.5" />
            {trionSpend}T
          </span>
          <Button
            size="sm"
            variant="secondary"
            className="h-6 px-2 text-[10px]"
            onClick={onTogglePreview}
            title="Scrub-preview the 6-second turn"
          >
            {isPreviewPlaying ? <Pause className="h-3 w-3" /> : <Play className="h-3 w-3" />}
            Preview
          </Button>
        </div>
      </div>

      {/* Scrubbable Time Ruler */}
      <div className="grid grid-cols-[54px_1fr] items-center gap-1.5">
        <span className="text-[9px] font-mono text-muted-foreground uppercase">SCRUB</span>
        <div
          ref={trackRef}
          onPointerDown={startScrub}
          className="relative h-5 rounded bg-secondary/70 border border-border cursor-ew-resize select-none flex items-center"
        >
          {[0, 1, 2, 3, 4, 5, 6].map((sec) => (
            <span
              key={sec}
              className="absolute text-[9px] font-mono text-muted-foreground -translate-x-1/2 pointer-events-none"
              style={{
                left: sec === 0 ? "3%" : sec === 6 ? "97%" : `${(sec / TURN_DURATION) * 100}%`,
              }}
            >
              {sec}s
            </span>
          ))}
          {/* Scrub Thumb */}
          <div
            className="absolute top-0 bottom-0 w-3 -ml-1.5 rounded-sm bg-sky-400 border border-white shadow pointer-events-none"
            style={{ left: `${(scrubTime / TURN_DURATION) * 100}%` }}
          />
        </div>
      </div>

      {/* Two Named Draggable Lanes */}
      <div className="space-y-1">
        {renderLane("move", "MOVE LANE")}
        {renderLane("action", "TRIGGER")}
      </div>
    </div>
  );
}
