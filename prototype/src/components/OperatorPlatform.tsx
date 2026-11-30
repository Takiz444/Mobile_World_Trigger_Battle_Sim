import React, { useState } from "react";
import { RotateCw } from "lucide-react";
import type { UnitState } from "@/engine/gameEngine";

interface OperatorPlatformProps {
  unit: UnitState;
  showLabels?: boolean;
}

/**
 * Fortnite-style vertical character pedestal with World Trigger range-ring visualizer.
 * Drag horizontally on the pedestal to rotate the stance perspective.
 */
export function OperatorPlatform({ unit, showLabels }: OperatorPlatformProps) {
  const [yaw, setYaw] = useState(0);
  const [dragging, setDragging] = useState<{ sx: number; syaw: number } | null>(null);

  const ringCount = unit.rangeBand === "close" ? 1 : unit.rangeBand === "mid" ? 2 : 3;

  return (
    <div
      className="relative w-full h-[250px] rounded-xl border border-border bg-[#0c1018] overflow-hidden select-none cursor-grab active:cursor-grabbing"
      onPointerDown={(e) => {
        setDragging({ sx: e.clientX, syaw: yaw });
        (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
      }}
      onPointerMove={(e) => {
        if (!dragging) return;
        setYaw(dragging.syaw + (e.clientX - dragging.sx) * 0.6);
      }}
      onPointerUp={() => setDragging(null)}
    >
      {/* Subtle tactical grid backdrop */}
      <div
        className="absolute inset-0 opacity-25 pointer-events-none"
        style={{
          backgroundImage:
            "linear-gradient(to right, #243044 1px, transparent 1px), linear-gradient(to bottom, #243044 1px, transparent 1px)",
          backgroundSize: "24px 24px",
        }}
      />

      {showLabels && (
        <span className="ui-name-tag absolute top-2 left-2 z-20 rounded bg-sky-500/20 border border-sky-400/50 px-1.5 py-0.5 text-sky-200">
          OPERATOR PLATFORM · RANGE ENVELOPE
        </span>
      )}

      {/* Range Envelope Pill top-right */}
      <div className="absolute top-2.5 right-2.5 z-10 flex items-center gap-1.5 rounded-md border border-border bg-background/85 px-2 py-1 text-[10px] font-mono">
        <span className="h-2 w-2 rounded-full" style={{ backgroundColor: unit.accent }} />
        <span className="text-foreground font-bold">{unit.rangeLabel}</span>
      </div>

      {/* Interactive SVG 2.5D Pedestal + Operator Figure */}
      <svg viewBox="0 0 280 230" className="w-full h-full relative z-10">
        <defs>
          <radialGradient id={`padGlow_${unit.id}`} cx="50%" cy="50%" r="50%">
            <stop offset="0%" stopColor={unit.accent} stopOpacity="0.32" />
            <stop offset="65%" stopColor={unit.accent} stopOpacity="0.08" />
            <stop offset="100%" stopColor={unit.accent} stopOpacity="0" />
          </radialGradient>
        </defs>

        {/* Range distance rings projected on floor */}
        <g transform="translate(140, 178)">
          <ellipse cx="0" cy="0" rx="116" ry="38" fill={`url(#padGlow_${unit.id})`} />
          {[112, 82, 54].map((rx, idx) => {
            const ry = Math.round(rx * 0.32);
            const active = 3 - idx <= ringCount;
            return (
              <ellipse
                key={rx}
                cx="0"
                cy="0"
                rx={rx}
                ry={ry}
                fill="none"
                stroke={active ? unit.accent : "#2b374d"}
                strokeWidth={active ? 1.5 : 1}
                strokeDasharray={active ? "5 4" : "2 4"}
                opacity={active ? 0.85 : 0.4}
              />
            );
          })}

          {/* Pedestal disc (Fortnite-style platform) */}
          <ellipse cx="0" cy="6" rx="48" ry="15" fill="#111827" stroke="#2c3a52" strokeWidth="1.5" />
          <ellipse cx="0" cy="0" rx="48" ry="15" fill="#172031" stroke={unit.accent} strokeWidth="2" />
          <ellipse cx="0" cy="0" rx="34" ry="10" fill="none" stroke={unit.accent} strokeOpacity="0.45" strokeWidth="1" />

          {/* Range markers */}
          <text x="58" y="4" fill="#8492a8" fontSize="8" fontFamily="monospace">
            6m
          </text>
          <text x="86" y="4" fill="#8492a8" fontSize="8" fontFamily="monospace">
            16m
          </text>
          <text x="114" y="4" fill="#8492a8" fontSize="8" fontFamily="monospace">
            32m
          </text>
        </g>

        {/* Stylized Border Operator Silhouette with yaw parallax */}
        <g
          transform={`translate(${140 + Math.sin((yaw * Math.PI) / 180) * 6}, 172) scale(${
            1 - Math.abs(Math.sin((yaw * Math.PI) / 180)) * 0.08
          }, 1)`}
        >
          {/* Ground shadow */}
          <ellipse cx="0" cy="1" rx="22" ry="6" fill="#04070d" opacity="0.7" />

          {/* Legs / Boots */}
          <path d="M-12,-46 L-15,-4 L-6,-4 L-2,-34 L2,-34 L6,-4 L15,-4 L12,-46 Z" fill="#1c2536" stroke="#364663" strokeWidth="1.2" />
          {/* Tactical Coat / Border Uniform Torso */}
          <path d="M-18,-96 L18,-96 L22,-46 L-22,-46 Z" fill="#141c2b" stroke={unit.accent} strokeWidth="1.6" />
          {/* Border chest emblem & trim */}
          <path d="M-16,-90 L0,-72 L16,-90" fill="none" stroke={unit.accent} strokeWidth="2" />
          <rect x="-14" y="-56" width="28" height="6" rx="2" fill="#0d1320" stroke={unit.accent} strokeOpacity="0.6" />

          {/* Head + Tactical Visor */}
          <circle cx="0" cy="-112" r="13" fill="#1f293d" stroke="#485a7a" strokeWidth="1.4" />
          <path d="M-9,-114 L9,-114 L7,-109 L-7,-109 Z" fill={unit.accent} opacity="0.9" />

          {/* Role-Specific Trion Weapon Visual */}
          {unit.rangeBand === "close" && (
            <g>
              {/* Kogetsu glowing curved katana */}
              <path d="M18,-80 L28,-66 L64,-118 L58,-122 L24,-74 Z" fill={unit.accent} opacity="0.92" />
              <path d="M-18,-80 L-32,-56" stroke="#38bdf8" strokeWidth="3" strokeLinecap="round" />
              {/* Trion Hex Shield on off-hand */}
              <polygon points="-34,-68 -44,-56 -34,-44 -24,-56" fill="#38bdf8" fillOpacity="0.22" stroke="#38bdf8" strokeWidth="1.6" />
            </g>
          )}

          {unit.rangeBand === "mid" && (
            <g>
              {/* Floating Shooter Trion Asteroid Cubes */}
              <rect x="28" y="-114" width="12" height="12" rx="1.5" fill={unit.accent} fillOpacity="0.28" stroke={unit.accent} strokeWidth="1.5" />
              <rect x="44" y="-102" width="10" height="10" rx="1.5" fill={unit.accent} fillOpacity="0.45" stroke={unit.accent} strokeWidth="1.4" />
              <rect x="34" y="-92" width="9" height="9" rx="1.5" fill={unit.accent} fillOpacity="0.35" stroke={unit.accent} strokeWidth="1.3" />
              {/* Sub Spider wire emitter */}
              <path d="M-18,-78 L-42,-92 M-18,-74 L-44,-70" stroke="#22d3ee" strokeWidth="1.2" strokeDasharray="3 2" />
            </g>
          )}

          {unit.rangeBand === "long" && (
            <g>
              {/* Egret Long Sniper Rifle across shoulder */}
              <path d="M-24,-70 L58,-108" stroke="#cbd5e1" strokeWidth="4" strokeLinecap="round" />
              <path d="M12,-86 L66,-112" stroke={unit.accent} strokeWidth="2.4" strokeLinecap="round" />
              <rect x="4" y="-94" width="14" height="5" rx="1" transform="rotate(-24 4 -94)" fill="#0f172a" stroke={unit.accent} strokeWidth="1.2" />
              {/* Scope laser sightline */}
              <line x1="66" y1="-112" x2="112" y2="-134" stroke={unit.accent} strokeWidth="1.2" strokeDasharray="4 3" opacity="0.8" />
            </g>
          )}
        </g>
      </svg>

      {/* Bottom drag hint */}
      <div className="absolute bottom-2 left-2.5 right-2.5 flex items-center justify-between text-[10px] text-muted-foreground font-mono pointer-events-none">
        <span>{unit.code} · {unit.speed.toFixed(1)} m/s</span>
        <span className="inline-flex items-center gap-1">
          <RotateCw className="h-3 w-3" /> Drag to inspect
        </span>
      </div>
    </div>
  );
}
