import React, { useEffect, useRef, useState } from "react";
import {
  ChevronRight,
  Clock,
  Crosshair,
  Eye,
  EyeOff,
  Footprints,
  GitBranch,
  MoveUpRight,
  Shield,
  Sparkles,
  Swords,
  Target,
  Zap,
} from "lucide-react";
import {
  TRIGGERS,
  getPlannedTrionCost,
  getUnitDeckIds,
  type TriggerDef,
  type UnitState,
} from "@/engine/gameEngine";
import {
  Tooltip,
  TooltipContent,
  TooltipProvider,
  TooltipTrigger,
} from "@/components/ui/tooltip";

interface ActionDeckProps {
  unit: UnitState;
  disabled?: boolean;
  showLabels: boolean;
  onTapAction: (triggerId: string) => void;
  deckIds?: string[];
}

function TriggerIcon({ trigger }: { trigger: TriggerDef }) {
  const cls = "h-4 w-4";
  switch (trigger.kind) {
    case "move":
      return <Footprints className={cls} />;
    case "jump":
      return <MoveUpRight className={cls} />;
    case "wait":
      return <Clock className={cls} />;
    case "look":
      return <Eye className={cls} />;
    case "melee":
      return <Swords className={cls} />;
    case "shield":
      return <Shield className={cls} />;
    case "stealth":
      return <EyeOff className={cls} />;
    case "utility":
      return <GitBranch className={cls} />;
    case "ranged":
      return trigger.rangeBand === "long" ? (
        <Crosshair className={cls} />
      ) : trigger.id === "hound" ? (
        <Sparkles className={cls} />
      ) : (
        <Target className={cls} />
      );
  }
}

export function ActionDeck({ unit, disabled, showLabels, onTapAction, deckIds: deckOverride }: ActionDeckProps) {
  const deckIds = deckOverride ?? getUnitDeckIds(unit);
  const trionUsed = getPlannedTrionCost(unit);
  const trionLeft = Math.max(0, unit.trion - trionUsed);
  const rowRef = useRef<HTMLDivElement | null>(null);
  const [moreRight, setMoreRight] = useState(false); // cards hidden past the right edge
  const checkOverflow = () => {
    const r = rowRef.current;
    if (r) setMoreRight(r.scrollLeft + r.clientWidth < r.scrollWidth - 4);
  };
  useEffect(() => {
    checkOverflow();
    addEventListener("resize", checkOverflow);
    return () => removeEventListener("resize", checkOverflow);
  }, [deckIds.join(",")]);

  return (
    <div className="px-2.5 pt-2 pb-2.5 bg-[#0c1018] border-t border-border shrink-0 space-y-1.5">
      <div className="flex items-center justify-between gap-2">
        <span
          className={`ui-name-tag ${
            showLabels
              ? "rounded bg-emerald-500/20 border border-emerald-400/50 px-1.5 py-0.5 text-emerald-200"
              : "text-muted-foreground"
          }`}
        >
          {showLabels ? "ACTION DECK · COMPACT VERTICAL CARDS" : "ACTION HAND"}
        </span>
        <span className="text-[10px] font-mono text-muted-foreground">
          Tap to add · <b className="text-sky-300">{trionLeft}T</b> Trion left
        </span>
      </div>

      {/* Horizontal row of compact VERTICAL cards with Mana (Trion) cost */}
      <TooltipProvider delayDuration={200}>
        <div className="relative">
        {moreRight && (
          <button
            aria-label={`More cards (${deckIds.length} in hand)`}
            onClick={() => rowRef.current?.scrollBy({ left: 150, behavior: "smooth" })}
            className="absolute right-0 top-0 bottom-1 z-10 w-9 flex items-center justify-end pr-0.5 bg-gradient-to-l from-[#0c1018] via-[#0c1018]/85 to-transparent text-sky-300 cursor-pointer"
          >
            <ChevronRight className="h-5 w-5" />
          </button>
        )}
        <div ref={rowRef} onScroll={checkOverflow} className="flex items-stretch gap-1.5 overflow-x-auto pb-1">
          {deckIds.map((id) => {
            const trg = TRIGGERS[id];
            if (!trg) return null;
            const unaffordable = trg.trionCost > trionLeft;

            return (
              <Tooltip key={id}>
                <TooltipTrigger asChild>
                  <button
                    disabled={disabled || unaffordable}
                    onClick={() => onTapAction(id)}
                    style={{ borderColor: `${trg.accent}77` }}
                    className="group relative w-[66px] h-[94px] shrink-0 rounded-lg border bg-card hover:bg-accent/70 active:scale-[0.97] transition-all flex flex-col justify-between p-1.5 text-left cursor-pointer disabled:opacity-35 disabled:cursor-not-allowed"
                  >
                    {/* Top strip: Mana (Trion) Cost pill + Lane indicator */}
                    <div className="flex items-center justify-between w-full">
                      <span
                        className={`inline-flex items-center gap-0.5 rounded px-1 py-0.5 text-[9px] font-mono font-extrabold leading-none ${
                          trg.trionCost === 0
                            ? "bg-secondary text-muted-foreground"
                            : "bg-sky-500/20 text-sky-300 border border-sky-400/40"
                        }`}
                      >
                        <Zap className="h-2 w-2" />
                        {trg.trionCost}
                      </span>
                      <span
                        className="h-1.5 w-1.5 rounded-full"
                        style={{ backgroundColor: trg.accent }}
                        title={trg.lane === "move" ? "Movement Lane" : "Trigger Lane"}
                      />
                    </div>

                    {/* Center: Icon + Range Band */}
                    <div className="flex flex-col items-center justify-center gap-1 my-auto">
                      <div
                        className="h-7 w-7 rounded-md flex items-center justify-center border"
                        style={{
                          backgroundColor: `${trg.accent}1c`,
                          borderColor: `${trg.accent}55`,
                          color: trg.accent,
                        }}
                      >
                        <TriggerIcon trigger={trg} />
                      </div>
                      <span className="text-[8px] font-mono uppercase tracking-wider text-muted-foreground">
                        {trg.rangeBand === "self" ? trg.lane : trg.rangeBand}
                      </span>
                    </div>

                    {/* Bottom: Name + Cast Time */}
                    <div className="w-full text-center leading-tight">
                      <div className="text-[10px] font-bold truncate text-foreground">
                        {trg.name}
                      </div>
                      <div className="text-[9px] font-mono text-muted-foreground">
                        {trg.kind === "shield" ? "Hold" : `${trg.duration.toFixed(1)}s`}
                      </div>
                    </div>
                  </button>
                </TooltipTrigger>
                <TooltipContent side="top" className="max-w-[200px]">
                  <div className="font-bold text-foreground">
                    {trg.name} · {trg.trionCost} Trion
                  </div>
                  <div className="text-muted-foreground">{trg.shortNote}</div>
                  {trg.rangeMeters > 0 && (
                    <div className="font-mono text-[10px] text-sky-300 mt-0.5">
                      Range: {trg.rangeMeters} m · {trg.duration.toFixed(1)}s
                    </div>
                  )}
                </TooltipContent>
              </Tooltip>
            );
          })}
        </div>
        </div>
      </TooltipProvider>
    </div>
  );
}
