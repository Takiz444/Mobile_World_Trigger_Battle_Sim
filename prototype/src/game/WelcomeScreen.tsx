import React from "react";
import { Building2, Film, GraduationCap, MapPin, Play, Shield, Users } from "lucide-react";
import { TOKYO_DISTRICTS, type BotDifficulty } from "@/engine/gameEngine";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";

interface WelcomeScreenProps {
  districtId: string;
  difficulty: BotDifficulty;
  showLabels: boolean;
  onSelectDistrict: (id: string) => void;
  onSelectDifficulty: (d: BotDifficulty) => void;
  onGoSquad: () => void;
  onQuickDeploy: () => void;
  onTutorial: () => void;
  onOpenReplay: () => void;
  tutorialDone: boolean;
}

export function WelcomeScreen({
  districtId,
  difficulty,
  showLabels,
  onSelectDistrict,
  onSelectDifficulty,
  onGoSquad,
  onQuickDeploy,
  onTutorial,
  onOpenReplay,
  tutorialDone,
}: WelcomeScreenProps) {
  const activeDistrict = TOKYO_DISTRICTS.find((d) => d.id === districtId) || TOKYO_DISTRICTS[2];

  return (
    <div className="flex flex-col h-full bg-background text-foreground overflow-hidden">
      {/* Hero Banner */}
      <div className="px-4 pt-4 pb-3 border-b border-border bg-card/80 shrink-0">
        {showLabels && (
          <div className="ui-name-tag text-sky-400 mb-1">WELCOME · DISTRICT &amp; MATCH SETUP</div>
        )}
        <div className="flex items-center justify-between gap-2">
          <div>
            <h1 className="text-base font-black tracking-wider uppercase text-foreground">
              TRION TACTICS
            </h1>
            <p className="text-[11px] text-muted-foreground">
              3v3 simultaneous 6-second continuous-time tactics across 12 real Tokyo districts.
            </p>
          </div>
          <Badge variant="default" className="font-mono shrink-0">
            FULL SIM
          </Badge>
        </div>
      </div>

      {/* Scrollable District & Difficulty Selector */}
      <div className="flex-1 overflow-y-auto px-3.5 py-3 space-y-3">
        {/* Bot Difficulty */}
        <div className="space-y-1.5">
          <div className="flex items-center justify-between">
            <span className="ui-name-tag text-muted-foreground">BOT OPPONENT RANK</span>
            <span className="text-[10px] font-mono text-sky-300 uppercase">{difficulty}</span>
          </div>
          <div className="grid grid-cols-3 gap-1.5">
            {(
              [
                { id: "rookie", label: "B-Rank", sub: "Learning bot" },
                { id: "standard", label: "A-Rank", sub: "Flanks & shields" },
                { id: "arank", label: "S-Rank", sub: "Aggressive jumps" },
              ] as const
            ).map((opt) => (
              <button
                key={opt.id}
                onClick={() => onSelectDifficulty(opt.id)}
                className={`rounded-lg border p-2 text-left transition-colors cursor-pointer ${
                  difficulty === opt.id
                    ? "border-sky-400 bg-sky-500/15"
                    : "border-border bg-card hover:bg-secondary/70"
                }`}
              >
                <div className="text-xs font-bold">{opt.label}</div>
                <div className="text-[10px] text-muted-foreground">{opt.sub}</div>
              </button>
            ))}
          </div>
        </div>

        {/* 12 Real Tokyo Districts Picker */}
        <div className="space-y-1.5">
          <div className="flex items-center justify-between">
            <span
              className={`ui-name-tag ${
                showLabels
                  ? "rounded bg-emerald-500/20 border border-emerald-400/50 px-1.5 py-0.5 text-emerald-200"
                  : "text-muted-foreground"
              }`}
            >
              TOKYO BATTLEFIELD ({TOKYO_DISTRICTS.length} DISTRICTS)
            </span>
            <span className="text-[10px] font-mono text-muted-foreground">
              PLATEAU + OSM
            </span>
          </div>

          <div className="grid grid-cols-2 gap-1.5">
            {TOKYO_DISTRICTS.map((d) => {
              const sel = d.id === districtId;
              return (
                <button
                  key={d.id}
                  onClick={() => onSelectDistrict(d.id)}
                  className={`rounded-lg border p-2 text-left transition-colors cursor-pointer ${
                    sel
                      ? "border-sky-400 bg-sky-500/15"
                      : "border-border bg-card/70 hover:bg-secondary/60"
                  }`}
                >
                  <div className="flex items-center justify-between gap-1">
                    <span className="text-xs font-bold truncate">{d.name}</span>
                    {sel && <MapPin className="h-3 w-3 text-sky-400 shrink-0" />}
                  </div>
                  <div className="text-[10px] text-muted-foreground truncate">
                    {d.area || "Tokyo Ward"}
                  </div>
                  <div className="mt-1 flex items-center gap-1 text-[9px] font-mono text-muted-foreground">
                    <Building2 className="h-2.5 w-2.5 text-sky-400/80" />
                    <span>{d.buildings.length} bldgs</span>
                  </div>
                </button>
              );
            })}
          </div>
        </div>

        {/* Active District Preview Strip */}
        <div className="rounded-lg border border-border bg-secondary/40 p-2.5 flex items-center justify-between gap-2">
          <div className="min-w-0">
            <div className="text-[10px] font-mono uppercase text-sky-300">SELECTED ARENA</div>
            <div className="text-xs font-bold truncate">
              {activeDistrict.name}
              {activeDistrict.area ? ` — ${activeDistrict.area}` : ""}
            </div>
            <div className="text-[10px] text-muted-foreground">
              3D rooftop LOS · Fog of War · 20-turn limit
            </div>
          </div>
          <Shield className="h-6 w-6 text-sky-400/70 shrink-0" />
        </div>
      </div>

      {/* Sticky Footer CTAs */}
      <div className="p-3 border-t border-border bg-card/90 shrink-0 space-y-1.5">
        <Button size="lg" className="w-full font-bold" onClick={onGoSquad}>
          <Users className="h-4 w-4" />
          CHOOSE YOUR SQUAD
        </Button>
        <Button size="sm" variant="outline" className="w-full" onClick={onQuickDeploy}>
          <Play className="h-3.5 w-3.5" />
          Quick Deploy to {activeDistrict.name} (Default 3-Range Squad)
        </Button>
        <div className="flex gap-1.5">
          <Button
            size="sm"
            variant={tutorialDone ? "outline" : "default"}
            className="flex-1"
            onClick={onTutorial}
          >
            <GraduationCap className="h-3.5 w-3.5" />
            {tutorialDone ? "Tutorial ✓" : "Play Tutorial"}
          </Button>
          <Button size="sm" variant="ghost" className="flex-1" onClick={onOpenReplay}>
            <Film className="h-3.5 w-3.5" />
            Match Replay
          </Button>
        </div>
      </div>
    </div>
  );
}
