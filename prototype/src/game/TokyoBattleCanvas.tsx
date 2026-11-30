import React, { useEffect, useRef } from "react";
import {
  TRIGGERS,
  computeTeamVisibility,
  evaluateUnitPreview,
  sightProfileMeters,
  type DistrictData,
  type FxEvent,
  type PlaybackUnitSnapshot,
  type SpiderWire,
  type UnitState,
  type VisState,
} from "@/engine/gameEngine";

interface TokyoBattleCanvasProps {
  district: DistrictData;
  units: UnitState[];
  wires: SpiderWire[];
  activeUnitId: string;
  selectedBlockId: string | null;
  scrubTime: number;
  isExecuting: boolean;
  playbackFrame: { t: number; units: PlaybackUnitSnapshot[]; vis: Record<string, VisState> } | null;
  playbackFx: FxEvent[];
  onMapTap: (x: number, y: number, enemyId?: string) => void;
  onSelectUnit: (unitId: string) => void;
  guide?: { x: number; y: number; r: number } | null;
  view?: { cx: number; cy: number; w: number; h: number }; // world rect to fit; default = whole board
}

const FULL_VIEW = { cx: 0, cy: 0, w: 54, h: 44 };

export function TokyoBattleCanvas({
  district,
  units,
  wires,
  activeUnitId,
  selectedBlockId,
  scrubTime,
  isExecuting,
  playbackFrame,
  playbackFx,
  onMapTap,
  onSelectUnit,
  guide,
  view = FULL_VIEW,
}: TokyoBattleCanvasProps) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const dragRef = useRef<{ blockId: string } | null>(null);

  const toWorld = (clientX: number, clientY: number) => {
    const c = canvasRef.current;
    if (!c) return { x: 0, y: 0 };
    const r = c.getBoundingClientRect();
    const scale = Math.min(r.width / view.w, r.height / view.h);
    return {
      x: Number((view.cx + (clientX - r.left - r.width / 2) / scale).toFixed(2)),
      y: Number((view.cy + (clientY - r.top - r.height / 2) / scale).toFixed(2)),
    };
  };

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const parent = canvas.parentElement;
    if (!parent) return;

    const render = () => {
      const dpr = window.devicePixelRatio || 1;
      const cw = parent.clientWidth;
      const ch = parent.clientHeight;
      if (cw <= 0 || ch <= 0) return;
      if (canvas.width !== Math.round(cw * dpr) || canvas.height !== Math.round(ch * dpr)) {
        canvas.width = Math.round(cw * dpr);
        canvas.height = Math.round(ch * dpr);
      }
      const ctx = canvas.getContext("2d");
      if (!ctx) return;

      ctx.save();
      ctx.scale(dpr, dpr);

      // Tokyo twilight ground
      ctx.fillStyle = "#0a0e16";
      ctx.fillRect(0, 0, cw, ch);

      const scale = Math.min(cw / view.w, ch / view.h);
      const sx = (x: number) => cw / 2 + (x - view.cx) * scale;
      const sy = (y: number) => ch / 2 + (y - view.cy) * scale;

      // 1. OSM Roads
      ctx.lineCap = "round";
      ctx.lineJoin = "round";
      for (const [rw, pts] of district.roads) {
        if (pts.length < 2) continue;
        ctx.beginPath();
        ctx.moveTo(sx(pts[0][0]), sy(pts[0][1]));
        for (let i = 1; i < pts.length; i++) ctx.lineTo(sx(pts[i][0]), sy(pts[i][1]));
        ctx.strokeStyle = "#161f2f";
        ctx.lineWidth = Math.max(2, rw * scale * 0.9);
        ctx.stroke();
      }

      // 2. Road Markings
      ctx.fillStyle = "rgba(226, 232, 240, 0.2)";
      for (const [mx, my, ml, mw, ang] of district.markings) {
        ctx.save();
        ctx.translate(sx(mx), sy(my));
        ctx.rotate(ang);
        ctx.fillRect((-ml * scale) / 2, (-mw * scale) / 2, Math.max(1.5, ml * scale), Math.max(1, mw * scale));
        ctx.restore();
      }

      // 3. Real PLATEAU Buildings (with 2.5D roof extrude by floors)
      for (const [bx, by, bw, bd, ang, floors] of district.buildings) {
        const w = bw * scale;
        const h = bd * scale;
        const ext = Math.min(7.5, floors * 1.1);

        ctx.save();
        ctx.translate(sx(bx) + ext * 0.65, sy(by) + ext * 0.8);
        ctx.rotate(ang);
        ctx.fillStyle = "rgba(2, 5, 12, 0.58)";
        ctx.fillRect(-w / 2, -h / 2, w, h);
        ctx.restore();

        ctx.save();
        ctx.translate(sx(bx) - ext * 0.25, sy(by) - ext * 0.35);
        ctx.rotate(ang);
        const shade = 25 + Math.min(30, floors * 4.5);
        ctx.fillStyle = `rgb(${shade}, ${shade + 8}, ${shade + 21})`;
        ctx.fillRect(-w / 2, -h / 2, w, h);
        ctx.strokeStyle = floors >= 4 ? "rgba(186, 230, 253, 0.22)" : "rgba(148, 163, 184, 0.14)";
        ctx.lineWidth = 0.8;
        ctx.strokeRect(-w / 2, -h / 2, w, h);
        ctx.restore();
      }

      // 4. Red Battle Zone Perimeter
      if (district.zone.length > 2) {
        ctx.beginPath();
        district.zone.forEach(([zx, zy], i) => (i === 0 ? ctx.moveTo(sx(zx), sy(zy)) : ctx.lineTo(sx(zx), sy(zy))));
        ctx.closePath();
        ctx.strokeStyle = "rgba(239, 68, 68, 0.65)";
        ctx.lineWidth = 1.6;
        ctx.setLineDash([6, 4]);
        ctx.stroke();
        ctx.setLineDash([]);
      }

      // 5. Placed Spider Wire Zones
      for (const w of wires) {
        ctx.save();
        ctx.beginPath();
        ctx.arc(sx(w.x), sy(w.y), (3.5 / district.metersPerUnit) * scale, 0, Math.PI * 2);
        ctx.fillStyle = w.team === 0 ? "rgba(34, 211, 238, 0.1)" : "rgba(239, 68, 68, 0.1)";
        ctx.fill();
        ctx.strokeStyle = w.team === 0 ? "rgba(34, 211, 238, 0.65)" : "rgba(239, 68, 68, 0.65)";
        ctx.lineWidth = 1;
        ctx.setLineDash([3, 3]);
        ctx.stroke();
        ctx.restore();
      }

      // Compute current positions & visibility (from live playbackFrame OR planning scrub preview)
      const visMap: Record<string, VisState> = playbackFrame
        ? playbackFrame.vis
        : computeTeamVisibility(district, units, 0);

      const playerUnits = units.filter((u) => u.team === 0);
      const enemyUnits = units.filter((u) => u.team === 1);
      const activeUnit = playerUnits.find((u) => u.id === activeUnitId) || playerUnits[0];

      // 6. Active Operator Range Envelope Ring (World Trigger mental model)
      if (activeUnit && !activeUnit.bailed) {
        const snapU = playbackFrame?.units.find((x) => x.id === activeUnit.id);
        const prevU = evaluateUnitPreview(activeUnit, scrubTime, district);
        const ax = snapU ? snapU.x : prevU.x;
        const ay = snapU ? snapU.y : prevU.y;
        const selBlock = activeUnit.blocks.find((b) => b.id === selectedBlockId);
        const rangeM =
          selBlock && TRIGGERS[selBlock.triggerId]?.rangeMeters
            ? TRIGGERS[selBlock.triggerId].rangeMeters
            : activeUnit.rangeMeters[1];
        const rPx = (rangeM / district.metersPerUnit) * scale;
        ctx.save();
        ctx.beginPath();
        ctx.arc(sx(ax), sy(ay), rPx, 0, Math.PI * 2);
        ctx.fillStyle = `${activeUnit.accent}10`;
        ctx.fill();
        ctx.strokeStyle = `${activeUnit.accent}88`;
        ctx.lineWidth = 1.3;
        ctx.setLineDash([5, 4]);
        ctx.stroke();
        ctx.restore();
      }

      // 7. Enemy Units (with real Fog-of-War: SIGHT vs RADAR ping vs HIDDEN Bagworm!)
      for (const e of enemyUnits) {
        const snap = playbackFrame?.units.find((x) => x.id === e.id);
        const ex = snap ? snap.x : e.pos.x;
        const ey = snap ? snap.y : e.pos.y;
        const bailed = snap ? snap.bailed : e.bailed;
        const hp = snap ? snap.hp : e.hp;
        const level = snap ? snap.level : e.level;
        const vis = visMap[e.id] || "radar";

        if (bailed) {
          // Bailed-out marker
          ctx.save();
          ctx.globalAlpha = 0.4;
          ctx.beginPath();
          ctx.arc(sx(ex), sy(ey), 8, 0, Math.PI * 2);
          ctx.strokeStyle = "#ef4444";
          ctx.lineWidth = 1.5;
          ctx.stroke();
          ctx.fillStyle = "#fca5a5";
          ctx.font = "700 7px ui-monospace, monospace";
          ctx.textAlign = "center";
          ctx.textBaseline = "middle";
          ctx.fillText("OUT", sx(ex), sy(ey));
          ctx.restore();
          continue;
        }

        if (vis === "hidden") continue;

        if (vis === "radar") {
          // Radar ghost ping (deterministic subtle offset)
          const jx = ex + Math.sin(e.id.length * 7) * 0.9;
          const jy = ey + Math.cos(e.id.length * 11) * 0.9;
          ctx.save();
          ctx.beginPath();
          ctx.arc(sx(jx), sy(jy), 11, 0, Math.PI * 2);
          ctx.fillStyle = "rgba(239, 68, 68, 0.14)";
          ctx.fill();
          ctx.strokeStyle = "rgba(248, 113, 113, 0.7)";
          ctx.lineWidth = 1.3;
          ctx.setLineDash([3, 3]);
          ctx.stroke();
          ctx.fillStyle = "#fca5a5";
          ctx.font = "700 8px ui-monospace, monospace";
          ctx.textAlign = "center";
          ctx.textBaseline = "middle";
          ctx.fillText("?", sx(jx), sy(jy));
          ctx.restore();
          continue;
        }

        // SIGHT: full enemy unit marker + HP + shield + elevation
        const lift = (snap?.elevation || 0) * 10;
        const ux = sx(ex);
        const uy = sy(ey) - lift;

        if (snap?.shieldActive) {
          const ang = (snap.facingDeg * Math.PI) / 180;
          ctx.beginPath();
          ctx.arc(ux, uy, 14, ang - 0.9, ang + 0.9);
          ctx.strokeStyle = snap.fullGuard ? "#fbbf24" : "#f87171";
          ctx.lineWidth = snap.fullGuard ? 3.5 : 2.2;
          ctx.stroke();
        }

        ctx.beginPath();
        ctx.arc(ux, uy, 10, 0, Math.PI * 2);
        ctx.fillStyle = "#991b1b";
        ctx.fill();
        ctx.strokeStyle = "#f87171";
        ctx.lineWidth = 1.8;
        ctx.stroke();

        ctx.fillStyle = "#fef2f2";
        ctx.font = "700 8px ui-monospace, monospace";
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillText(e.code, ux, uy);

        // HP bar + Floor level tag
        const bw = 22;
        ctx.fillStyle = "#090c12";
        ctx.fillRect(ux - bw / 2, uy + 12, bw, 3.5);
        ctx.fillStyle = "#ef4444";
        ctx.fillRect(ux - bw / 2, uy + 12, bw * (hp / e.maxHp), 3.5);
        if (level > 0) {
          ctx.fillStyle = "#fecaca";
          ctx.font = "700 7px ui-monospace, monospace";
          ctx.fillText(`R${level}`, ux, uy - 14);
        }
      }

      // 8. Friendly Squad Units, Vision Cones, Paths & Waypoints
      for (const u of playerUnits) {
        const snap = playbackFrame?.units.find((x) => x.id === u.id);
        const prev = evaluateUnitPreview(u, scrubTime, district);
        const uxW = snap ? snap.x : prev.x;
        const uyW = snap ? snap.y : prev.y;
        const facing = snap ? snap.facingDeg : prev.facingDeg;
        const bailed = snap ? snap.bailed : u.bailed;
        const level = snap ? snap.level : prev.level;
        const lift = (snap ? snap.elevation : prev.elevation) * 11;
        const shield = snap ? snap.shieldActive : prev.shieldActive;
        const fullGuard = snap ? snap.fullGuard : false;
        const stealth = snap ? snap.stealthActive : prev.stealthActive;
        const isAct = u.id === activeUnitId;

        if (bailed) {
          ctx.save();
          ctx.globalAlpha = 0.4;
          ctx.beginPath();
          ctx.arc(sx(uxW), sy(uyW), 9, 0, Math.PI * 2);
          ctx.strokeStyle = "#94a3b8";
          ctx.lineWidth = 1.5;
          ctx.stroke();
          ctx.fillStyle = "#94a3b8";
          ctx.font = "700 7px ui-monospace, monospace";
          ctx.textAlign = "center";
          ctx.textBaseline = "middle";
          ctx.fillText("OUT", sx(uxW), sy(uyW));
          ctx.restore();
          continue;
        }

        // Vision Cone (real Visibility.profile sight_range!)
        const prof = sightProfileMeters({ ...u, level });
        const conePx = (prof.sightM / district.metersPerUnit) * scale * 0.65;
        const angRad = (facing * Math.PI) / 180;
        const halfRad = (prof.halfDeg * Math.PI) / 180;
        ctx.beginPath();
        ctx.moveTo(sx(uxW), sy(uyW));
        ctx.arc(sx(uxW), sy(uyW), conePx, angRad - halfRad, angRad + halfRad);
        ctx.closePath();
        ctx.fillStyle = isAct ? `${u.accent}22` : "rgba(148, 163, 184, 0.08)";
        ctx.fill();

        // Planned Movement Paths (during planning phase)
        if (!playbackFrame && prev.path.length > 1) {
          for (let i = 1; i < prev.path.length; i++) {
            const p0 = prev.path[i - 1];
            const p1 = prev.path[i];
            ctx.beginPath();
            ctx.moveTo(sx(p0.x), sy(p0.y));
            if (p1.jump) {
              ctx.quadraticCurveTo(
                (sx(p0.x) + sx(p1.x)) / 2,
                (sy(p0.y) + sy(p1.y)) / 2 - 14,
                sx(p1.x),
                sy(p1.y)
              );
              ctx.strokeStyle = "#14b8a6";
            } else {
              ctx.lineTo(sx(p1.x), sy(p1.y));
              ctx.strokeStyle = isAct ? u.accent : `${u.accent}66`;
            }
            ctx.lineWidth = isAct ? 2.2 : 1.2;
            ctx.setLineDash([5, 3]);
            ctx.stroke();
            ctx.setLineDash([]);

            if (isAct) {
              const sel = p1.blockId === selectedBlockId;
              ctx.beginPath();
              ctx.arc(sx(p1.x), sy(p1.y), sel ? 6 : 4, 0, Math.PI * 2);
              ctx.fillStyle = sel ? "#ffffff" : u.accent;
              ctx.fill();
              ctx.strokeStyle = "#090c12";
              ctx.lineWidth = 1.4;
              ctx.stroke();
            }
          }
        }

        // Preview Action Beam/Slash (when scrubbing during planning)
        if (!playbackFrame && prev.activeBlock) {
          const def = TRIGGERS[prev.activeBlock.triggerId];
          if (def?.kind === "ranged") {
            ctx.beginPath();
            ctx.moveTo(sx(uxW), sy(uyW));
            if (def.curved) {
              const mx = (sx(uxW) + sx(prev.activeBlock.target.x)) / 2 + 18;
              const my = (sy(uyW) + sy(prev.activeBlock.target.y)) / 2 - 18;
              ctx.quadraticCurveTo(mx, my, sx(prev.activeBlock.target.x), sy(prev.activeBlock.target.y));
            } else {
              ctx.lineTo(sx(prev.activeBlock.target.x), sy(prev.activeBlock.target.y));
            }
            ctx.strokeStyle = def.accent;
            ctx.lineWidth = def.id === "ibis" ? 3 : 1.8;
            ctx.stroke();
          } else if (def?.kind === "melee") {
            ctx.beginPath();
            ctx.arc(sx(uxW), sy(uyW), 18, angRad - 0.85, angRad + 0.85);
            ctx.strokeStyle = def.accent;
            ctx.lineWidth = 3.2;
            ctx.stroke();
          }
        }

        // Shield Arc
        if (shield) {
          ctx.beginPath();
          ctx.arc(sx(uxW), sy(uyW) - lift, 16, angRad - 1.0, angRad + 1.0);
          ctx.strokeStyle = fullGuard ? "#fbbf24" : "#38bdf8";
          ctx.lineWidth = fullGuard ? 4 : 2.6;
          ctx.stroke();
        }

        // Unit Puck
        const px = sx(uxW);
        const py = sy(uyW) - lift;
        if (lift > 0.5) {
          ctx.beginPath();
          ctx.ellipse(sx(uxW), sy(uyW) + 2, 9, 4, 0, 0, Math.PI * 2);
          ctx.fillStyle = "rgba(0,0,0,0.55)";
          ctx.fill();
        }

        ctx.save();
        if (stealth) ctx.globalAlpha = 0.5;
        ctx.beginPath();
        ctx.arc(px, py, isAct ? 12 : 10, 0, Math.PI * 2);
        ctx.fillStyle = isAct ? u.accent : "#172031";
        ctx.fill();
        ctx.lineWidth = isAct ? 2.4 : 1.6;
        ctx.strokeStyle = isAct ? "#ffffff" : u.accent;
        ctx.stroke();

        ctx.fillStyle = isAct ? "#041017" : "#eef2f7";
        ctx.font = "800 8.5px ui-monospace, monospace";
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillText(u.code, px, py);
        if (level > 0) {
          ctx.fillStyle = "#bae6fd";
          ctx.font = "700 7.5px ui-monospace, monospace";
          ctx.fillText(`R${level}`, px, py - 16);
        }
        ctx.restore();
      }

      // 9. Active Execution FX (Beams, Curved Viper, Homing Hound, Slashes, Damage Popups, Bail-Outs)
      if (playbackFrame && playbackFx.length) {
        const t = playbackFrame.t;
        for (const f of playbackFx) {
          if (t < f.tStart || t > f.tEnd) continue;
          const prog = (t - f.tStart) / Math.max(0.05, f.tEnd - f.tStart);
          ctx.save();
          if (f.kind === "beam" || f.kind === "curved" || f.kind === "homing") {
            ctx.beginPath();
            ctx.moveTo(sx(f.from.x), sy(f.from.y));
            if (f.kind === "curved" || f.kind === "homing") {
              const offset = f.kind === "curved" ? 26 : -20;
              ctx.quadraticCurveTo(
                (sx(f.from.x) + sx(f.to.x)) / 2 + offset,
                (sy(f.from.y) + sy(f.to.y)) / 2 - offset,
                sx(f.to.x),
                sy(f.to.y)
              );
            } else {
              ctx.lineTo(sx(f.to.x), sy(f.to.y));
            }
            ctx.strokeStyle = f.color;
            ctx.globalAlpha = 1 - prog * 0.6;
            ctx.lineWidth = 2.6;
            ctx.stroke();
          } else if (f.kind === "melee") {
            const ang = Math.atan2(f.to.y - f.from.y, f.to.x - f.from.x);
            ctx.beginPath();
            ctx.arc(sx(f.from.x), sy(f.from.y), 19, ang - 0.9, ang + 0.9);
            ctx.strokeStyle = f.color;
            ctx.lineWidth = 4;
            ctx.globalAlpha = 1 - prog * 0.7;
            ctx.stroke();
          } else if (f.kind === "impact" || f.kind === "bailout") {
            const r = (f.kind === "bailout" ? 24 : 14) * prog + 5;
            ctx.beginPath();
            ctx.arc(sx(f.to.x), sy(f.to.y), r, 0, Math.PI * 2);
            ctx.strokeStyle = f.color;
            ctx.lineWidth = f.kind === "bailout" ? 3 : 2;
            ctx.globalAlpha = 1 - prog;
            ctx.stroke();
            if (f.label) {
              ctx.globalAlpha = 1;
              ctx.fillStyle = f.kind === "bailout" ? "#fecaca" : "#ffffff";
              ctx.font = "800 10px ui-monospace, monospace";
              ctx.textAlign = "center";
              ctx.fillText(f.label, sx(f.to.x), sy(f.to.y) - 14 - prog * 14);
            }
          }
          ctx.restore();
        }
      }

      // 10. Selected Block Target Reticle
      if (activeUnit && selectedBlockId && !isExecuting) {
        const sb = activeUnit.blocks.find((b) => b.id === selectedBlockId);
        if (sb) {
          const tx = sx(sb.target.x);
          const ty = sy(sb.target.y);
          ctx.strokeStyle = "#ffffff";
          ctx.lineWidth = 1.5;
          ctx.beginPath();
          ctx.arc(tx, ty, 9, 0, Math.PI * 2);
          ctx.stroke();
          ctx.beginPath();
          ctx.moveTo(tx - 13, ty); ctx.lineTo(tx - 6, ty);
          ctx.moveTo(tx + 6, ty); ctx.lineTo(tx + 13, ty);
          ctx.moveTo(tx, ty - 13); ctx.lineTo(tx, ty - 6);
          ctx.moveTo(tx, ty + 6); ctx.lineTo(tx, ty + 13);
          ctx.stroke();
        }
      }

      // 11. Tutorial guide ring
      if (guide && !isExecuting) {
        ctx.fillStyle = "rgba(250, 204, 21, 0.16)";
        ctx.strokeStyle = "#facc15";
        ctx.lineWidth = 2;
        ctx.setLineDash([6, 4]);
        ctx.beginPath();
        ctx.arc(sx(guide.x), sy(guide.y), guide.r * scale, 0, Math.PI * 2);
        ctx.fill();
        ctx.stroke();
        ctx.setLineDash([]);
      }

      ctx.restore();
    };

    render();
    const ro = new ResizeObserver(render);
    ro.observe(parent);
    return () => ro.disconnect();
  }, [district, units, wires, activeUnitId, selectedBlockId, scrubTime, isExecuting, playbackFrame, playbackFx, guide, view]);

  const handlePointerDown = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (isExecuting) return;
    const world = toWorld(e.clientX, e.clientY);
    const playerUnits = units.filter((u) => u.team === 0 && !u.bailed);
    const enemyUnits = units.filter((u) => u.team === 1 && !u.bailed);
    const activeUnit = playerUnits.find((u) => u.id === activeUnitId);

    if (activeUnit) {
      for (const b of activeUnit.blocks) {
        if (Math.hypot(b.target.x - world.x, b.target.y - world.y) < 2.4) {
          dragRef.current = { blockId: b.id };
          e.currentTarget.setPointerCapture(e.pointerId);
          onMapTap(world.x, world.y);
          return;
        }
      }
    }

    const tapEnemy = () => {
      const en = enemyUnits.find((x) => Math.hypot(x.pos.x - world.x, x.pos.y - world.y) < 2.8);
      if (en) onMapTap(en.pos.x, en.pos.y, en.id);
      return !!en;
    };
    // With a card selected, a tap on an enemy aims it even when one of your operators stands next to it.
    if (selectedBlockId && tapEnemy()) return;

    for (const u of playerUnits) {
      const prev = evaluateUnitPreview(u, scrubTime, district);
      if (Math.hypot(prev.x - world.x, prev.y - world.y) < 2.5) {
        onSelectUnit(u.id);
        return;
      }
    }

    if (tapEnemy()) return;
    onMapTap(world.x, world.y);
  };

  const handlePointerMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!dragRef.current) return;
    const world = toWorld(e.clientX, e.clientY);
    onMapTap(world.x, world.y);
  };

  return (
    <canvas
      ref={canvasRef}
      data-view={JSON.stringify(view)}
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={() => {
        dragRef.current = null;
      }}
      className="w-full h-full block touch-none cursor-crosshair"
    />
  );
}
