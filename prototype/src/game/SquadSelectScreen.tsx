import React, { useEffect, useState } from "react";
import { ArrowLeft, Crosshair, Flame, Minus, Play, Plus, Shield, Swords, Zap } from "lucide-react";
import {
  EQUIPABLE_TRIGGER_IDS,
  TRIGGERS,
  applyTalents,
  getDistrict,
  getEquipTrionUsed,
  type UnitState,
} from "@/engine/gameEngine";
import { OperatorPlatform } from "@/components/OperatorPlatform";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent } from "@/components/ui/card";
import { Progress } from "@/components/ui/progress";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import {
  Carousel,
  CarouselContent,
  CarouselItem,
  CarouselNext,
  CarouselPrevious,
  type CarouselApi,
} from "@/components/ui/carousel";

interface SquadSelectScreenProps {
  squad: UnitState[];
  districtId: string;
  carouselIdx: number;
  showLabels: boolean;
  onCarouselChange: (idx: number) => void;
  onUpdateSquad: (next: UnitState[], note: string) => void;
  onBackWelcome: () => void;
  onDeploy: () => void;
}

export function SquadSelectScreen({
  squad,
  districtId,
  carouselIdx,
  showLabels,
  onCarouselChange,
  onUpdateSquad,
  onBackWelcome,
  onDeploy,
}: SquadSelectScreenProps) {
  const [api, setApi] = useState<CarouselApi>();
  const [selectedSlot, setSelectedSlot] = useState<{ side: "main" | "sub"; index: number } | null>(null);
  const district = getDistrict(districtId);

  useEffect(() => {
    if (!api) return;
    if (api.selectedScrollSnap() !== carouselIdx) {
      api.scrollTo(carouselIdx);
    }
    const onSelect = () => {
      const idx = api.selectedScrollSnap();
      setSelectedSlot(null);
      if (idx !== carouselIdx) onCarouselChange(idx);
    };
    api.on("select", onSelect);
    return () => {
      api.off("select", onSelect);
    };
  }, [api, carouselIdx, onCarouselChange]);

  const activeUnit = squad[carouselIdx] || squad[0];
  const trionUsed = getEquipTrionUsed(activeUnit);
  const totalTalentPoints = squad.reduce((s, u) => s + u.talents.stamina + u.talents.hp + u.talents.atk, 0);

  const equipTrigger = (triggerId: string) => {
    if (!selectedSlot) return;
    const next = squad.map((u, idx) => {
      if (idx !== carouselIdx) return u;
      const copy = { ...u, mainSlots: [...u.mainSlots], subSlots: [...u.subSlots] };
      if (selectedSlot.side === "main") copy.mainSlots[selectedSlot.index] = triggerId;
      else copy.subSlots[selectedSlot.index] = triggerId;
      if (getEquipTrionUsed(copy) > 100) return u;
      return copy;
    });
    const label = triggerId ? TRIGGERS[triggerId]?.name : "Empty";
    onUpdateSquad(next, `${activeUnit.code}: ${selectedSlot.side} #${selectedSlot.index + 1} → ${label}`);
    setSelectedSlot(null);
  };

  const adjustTalent = (key: "stamina" | "hp" | "atk", delta: number) => {
    const curVal = activeUnit.talents[key];
    if (delta > 0 && (curVal >= 4 || totalTalentPoints >= 9)) return;
    if (delta < 0 && curVal <= 0) return;

    const next = squad.map((u, idx) => {
      if (idx !== carouselIdx) return u;
      return applyTalents({ ...u, talents: { ...u.talents, [key]: curVal + delta } });
    });
    onUpdateSquad(next, `${activeUnit.code}: ${key.toUpperCase()} ${delta > 0 ? "+1" : "-1"}`);
  };

  return (
    <div className="flex flex-col h-full bg-background text-foreground overflow-hidden">
      <div className="px-3.5 pt-2.5 pb-2 border-b border-border bg-card/60 shrink-0">
        <div className="flex items-center justify-between gap-2">
          <div className="min-w-0">
            {showLabels && <div className="ui-name-tag text-sky-400 mb-0.5">HEADER · RANGE ROLE MODEL</div>}
            <div className="flex items-center gap-1.5">
              <Button size="icon" variant="ghost" className="h-6 w-6" onClick={onBackWelcome} title="Back to Districts">
                <ArrowLeft className="h-3.5 w-3.5" />
              </Button>
              <h1 className="text-sm font-extrabold tracking-wide uppercase truncate">Choose Your Squad</h1>
            </div>
            <p className="text-[11px] text-muted-foreground leading-snug pl-7">
              Range-based Border unit — Close, Mid &amp; Long triggers for {district.name}.
            </p>
          </div>
          <Badge variant="outline" className="font-mono text-[10px] shrink-0">
            {carouselIdx + 1} / {squad.length}
          </Badge>
        </div>
      </div>

      <div className="flex-1 overflow-y-auto px-3.5 py-2.5 space-y-2.5">
        <div className="relative">
          {showLabels && (
            <div className="ui-name-tag text-amber-300 mb-1">
              OPERATOR CAROUSEL (VERTICAL PLATFORM · NO RECTANGLE TABS)
            </div>
          )}
          <Carousel setApi={setApi} className="w-full">
            <CarouselContent>
              {squad.map((unit) => (
                <CarouselItem key={unit.id}>
                  <div className="space-y-2">
                    <OperatorPlatform unit={unit} showLabels={showLabels} />
                    <div className="px-0.5">
                      <div className="flex items-center gap-1.5">
                        <span className="text-sm font-bold">{unit.roleTitle}</span>
                        <Badge
                          variant={
                            unit.rangeBand === "close" ? "emerald" : unit.rangeBand === "mid" ? "default" : "amber"
                          }
                        >
                          {unit.rangeBand} range
                        </Badge>
                      </div>
                      <p className="text-[11px] text-muted-foreground leading-relaxed mt-0.5">
                        {unit.shortDescriptor}
                      </p>
                    </div>
                  </div>
                </CarouselItem>
              ))}
            </CarouselContent>
            <CarouselPrevious className="absolute left-2 top-[112px] z-20" />
            <CarouselNext className="absolute right-2 top-[112px] z-20" />
          </Carousel>

          <div className="flex items-center justify-center gap-2 mt-2">
            {squad.map((u, i) => (
              <button
                key={u.id}
                onClick={() => api?.scrollTo(i)}
                className={`h-2 rounded-full transition-all cursor-pointer ${
                  i === carouselIdx ? "w-7" : "w-2 opacity-45 hover:opacity-80"
                }`}
                style={{ backgroundColor: u.accent }}
                aria-label={`Inspect ${u.roleTitle}`}
              />
            ))}
          </div>
        </div>

        <div className="grid grid-cols-3 gap-1.5">
          <Card className="bg-card/80">
            <CardContent className="p-2 flex items-center gap-1.5">
              <Crosshair className="h-3.5 w-3.5 text-sky-400 shrink-0" />
              <div>
                <div className="text-[9px] uppercase text-muted-foreground font-mono">Optimal</div>
                <div className="text-xs font-bold font-mono">
                  {activeUnit.rangeMeters[0]}–{activeUnit.rangeMeters[1]}m
                </div>
              </div>
            </CardContent>
          </Card>
          <Card className="bg-card/80">
            <CardContent className="p-2 flex items-center gap-1.5">
              <Shield className="h-3.5 w-3.5 text-emerald-400 shrink-0" />
              <div>
                <div className="text-[9px] uppercase text-muted-foreground font-mono">Body HP</div>
                <div className="text-xs font-bold font-mono">{activeUnit.maxHp} HP</div>
              </div>
            </CardContent>
          </Card>
          <Card className="bg-card/80">
            <CardContent className="p-2 flex items-center gap-1.5">
              <Zap className="h-3.5 w-3.5 text-amber-400 shrink-0" />
              <div>
                <div className="text-[9px] uppercase text-muted-foreground font-mono">Holder</div>
                <div className="text-xs font-bold font-mono">{trionUsed}/100 T</div>
              </div>
            </CardContent>
          </Card>
        </div>

        <Tabs defaultValue="loadout" className="w-full">
          <TabsList className="w-full grid grid-cols-2">
            <TabsTrigger value="loadout">Trigger Holder (8)</TabsTrigger>
            <TabsTrigger value="talents">Squad Talents ({9 - totalTalentPoints} left)</TabsTrigger>
          </TabsList>

          <TabsContent value="loadout" className="space-y-2">
            {showLabels && <div className="ui-name-tag text-emerald-300">TRIGGER HOLDER · MAIN 4 / SUB 4</div>}
            <div className="space-y-1">
              <div className="flex justify-between text-[10px] font-mono text-muted-foreground">
                <span>TRION LOADOUT CAPACITY</span>
                <span className={trionUsed > 90 ? "text-amber-300" : "text-sky-300"}>{trionUsed} / 100 T</span>
              </div>
              <Progress value={trionUsed} indicatorClassName="bg-sky-400" />
            </div>

            <div className="grid grid-cols-2 gap-2">
              {(["main", "sub"] as const).map((side) => {
                const slots = side === "main" ? activeUnit.mainSlots : activeUnit.subSlots;
                return (
                  <div key={side} className="space-y-1">
                    <div className="text-[10px] font-mono uppercase text-muted-foreground px-0.5">
                      {side === "main" ? "Main Holder" : "Sub Holder"}
                    </div>
                    {slots.map((tid, idx) => {
                      const trg = tid ? TRIGGERS[tid] : null;
                      const isSel = selectedSlot?.side === side && selectedSlot?.index === idx;
                      return (
                        <button
                          key={`${side}_${idx}`}
                          onClick={() => setSelectedSlot(isSel ? null : { side, index: idx })}
                          className={`w-full flex items-center justify-between rounded-md border px-2 py-1 text-left transition-colors cursor-pointer ${
                            isSel ? "border-sky-400 bg-sky-500/15" : "border-border bg-secondary/40 hover:bg-secondary"
                          }`}
                        >
                          <span className="text-[11px] font-semibold truncate">{trg ? trg.name : "— Empty —"}</span>
                          {trg && <span className="text-[10px] font-mono text-sky-300">{trg.equipCost}T</span>}
                        </button>
                      );
                    })}
                  </div>
                );
              })}
            </div>

            {selectedSlot && (
              <Card className="border-sky-500/40 bg-secondary/50">
                <CardContent className="p-2 space-y-1.5">
                  <div className="flex items-center justify-between text-[10px] font-mono text-sky-300">
                    <span>
                      PICK TRIGGER FOR {selectedSlot.side.toUpperCase()} #{selectedSlot.index + 1}
                    </span>
                    <button onClick={() => equipTrigger("")} className="text-red-300 hover:underline cursor-pointer">
                      Clear
                    </button>
                  </div>
                  <div className="flex flex-wrap gap-1">
                    {EQUIPABLE_TRIGGER_IDS.map((id) => {
                      const t = TRIGGERS[id];
                      return (
                        <button
                          key={id}
                          onClick={() => equipTrigger(id)}
                          className="rounded border border-border bg-background px-2 py-1 text-[10px] hover:border-sky-400 cursor-pointer flex items-center gap-1"
                        >
                          <span className="font-semibold">{t.name}</span>
                          <span className="font-mono text-muted-foreground">{t.equipCost}T</span>
                        </button>
                      );
                    })}
                  </div>
                </CardContent>
              </Card>
            )}
          </TabsContent>

          <TabsContent value="talents" className="space-y-1.5">
            {(
              [
                { key: "stamina", label: "Mobility / Stamina", stat: `${activeUnit.speed} m/s`, icon: Flame },
                { key: "hp", label: "Trion Body HP", stat: `${activeUnit.maxHp} HP`, icon: Shield },
                { key: "atk", label: "Trigger Output ATK", stat: `${activeUnit.attackRating} ATK`, icon: Swords },
              ] as const
            ).map(({ key, label, stat, icon: Icon }) => (
              <div key={key} className="flex items-center justify-between rounded-md border border-border bg-card px-2.5 py-1.5">
                <div className="flex items-center gap-2">
                  <Icon className="h-3.5 w-3.5 text-sky-400" />
                  <div>
                    <div className="text-xs font-semibold">{label}</div>
                    <div className="text-[10px] font-mono text-muted-foreground">{stat}</div>
                  </div>
                </div>
                <div className="flex items-center gap-1.5">
                  <Button size="icon" variant="outline" className="h-6 w-6" onClick={() => adjustTalent(key, -1)}>
                    <Minus className="h-3 w-3" />
                  </Button>
                  <div className="flex gap-1 px-1">
                    {[0, 1, 2, 3].map((pip) => (
                      <span
                        key={pip}
                        className={`h-2 w-2 rounded-full ${
                          pip < activeUnit.talents[key] ? "bg-sky-400" : "bg-secondary border border-border"
                        }`}
                      />
                    ))}
                  </div>
                  <Button size="icon" variant="outline" className="h-6 w-6" onClick={() => adjustTalent(key, 1)}>
                    <Plus className="h-3 w-3" />
                  </Button>
                </div>
              </div>
            ))}
          </TabsContent>
        </Tabs>
      </div>

      <div className="p-3 border-t border-border bg-card/90 shrink-0">
        <Button size="lg" className="w-full font-bold tracking-wide" onClick={onDeploy}>
          <Play className="h-4 w-4 fill-current" />
          DEPLOY TO {district.name.toUpperCase()}
        </Button>
      </div>
    </div>
  );
}
