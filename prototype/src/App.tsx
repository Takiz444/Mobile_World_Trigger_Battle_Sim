import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  ChevronLeft,
  ChevronRight,
  Download,
  Eraser,
  Highlighter,
  MapPin,
  MousePointer2,
  MoveUpRight,
  Pause,
  Pencil,
  Play,
  Plus,
  Redo2,
  Repeat,
  Square,
  Tag,
  Trash2,
  Type,
  Undo2,
  Upload,
  Volume2,
  VolumeX,
} from "lucide-react";
import {
  MATCH_DATA,
  buildMirroredFrame,
  type MatchStateRecord,
} from "@/engine/matchMirror";
import { SyncedVerticalPrototype } from "@/components/SyncedVerticalPrototype";
import { Button } from "@/components/ui/button";
import { Switch } from "@/components/ui/switch";

type ToolKind = "interact" | "select" | "rect" | "arrow" | "pen" | "highlight" | "text" | "pin" | "erase";

interface AnnotShape {
  id: string;
  stateId: string;
  turn: number;
  t: number;
  type: "rect" | "arrow" | "pen" | "highlight" | "text" | "pin";
  color: string;
  width: number;
  x?: number;
  y?: number;
  x1?: number;
  y1?: number;
  x2?: number;
  y2?: number;
  points?: [number, number][];
  text?: string;
  pinNum?: number;
  hidden?: boolean;
}

interface AnnotComment {
  id: string;
  stateId: string;
  turn: number;
  t: number;
  tag: string;
  text: string;
  pinShapeId?: string;
  createdAt: string;
}

const STORAGE_KEY = "trion_tactics_sidebyside_annotator_v1";
const SWATCHES = ["#ef4444", "#f59e0b", "#10b981", "#38bdf8", "#ec4899", "#f8fafc"];
const COMMENT_TAGS = ["UX Nit", "Bug", "AI Bot", "Balance", "Visual", "Note"];
const PHASE_COLORS: Record<string, string> = {
  welcome: "#94a3b8",
  hangar: "#a78bfa",
  plan: "#38bdf8",
  target: "#f59e0b",
  action_set: "#10b981",
  error: "#ef4444",
  execute: "#eab308",
  victory: "#22c55e",
  custom: "#ec4899",
};
const PHASE_LABELS: Record<string, string> = {
  welcome: "WELCOME",
  hangar: "HANGAR",
  plan: "PLAN",
  target: "TARGET",
  action_set: "ACTION",
  error: "ERROR",
  execute: "EXEC",
  victory: "VICTORY",
  custom: "CUSTOM",
};

const uid = (p: string) => `${p}_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 6)}`;

function fmtTime(sec: number) {
  if (!Number.isFinite(sec) || sec < 0) sec = 0;
  const m = Math.floor(sec / 60);
  const s = sec - m * 60;
  return `${String(m).padStart(2, "0")}:${s < 10 ? "0" : ""}${s.toFixed(1)}`;
}

function hexToRgba(hex: string, a: number) {
  const h = hex.replace("#", "");
  const n = parseInt(h.length === 3 ? h.split("").map((c) => c + c).join("") : h, 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${a})`;
}

function drawPill(c: CanvasRenderingContext2D, x: number, y: number, text: string, color: string, fs = 12) {
  c.font = `600 ${fs}px -apple-system, BlinkMacSystemFont, sans-serif`;
  const w = c.measureText(text).width + 12;
  const h = fs + 8;
  c.fillStyle = "rgba(9, 12, 18, 0.92)";
  c.fillRect(x, y, w, h);
  c.strokeStyle = color;
  c.lineWidth = 1.5;
  c.strokeRect(x, y, w, h);
  c.fillStyle = "#f8fafc";
  c.textAlign = "left";
  c.textBaseline = "top";
  c.fillText(text, x + 6, y + 4);
}

function shapeBounds(sh: AnnotShape) {
  if (sh.type === "rect" || sh.type === "arrow") {
    return {
      x1: Math.min(sh.x1 ?? 0, sh.x2 ?? 0),
      y1: Math.min(sh.y1 ?? 0, sh.y2 ?? 0),
      x2: Math.max(sh.x1 ?? 0, sh.x2 ?? 0),
      y2: Math.max(sh.y1 ?? 0, sh.y2 ?? 0),
    };
  }
  if (sh.type === "pen" || sh.type === "highlight") {
    let x1 = 1, y1 = 1, x2 = 0, y2 = 0;
    for (const [x, y] of sh.points || []) {
      if (x < x1) x1 = x;
      if (y < y1) y1 = y;
      if (x > x2) x2 = x;
      if (y > y2) y2 = y;
    }
    return { x1, y1, x2, y2 };
  }
  const x = sh.x ?? 0, y = sh.y ?? 0;
  return { x1: x - 0.025, y1: y - 0.025, x2: x + 0.12, y2: y + 0.045 };
}

function drawAnnotShape(c: CanvasRenderingContext2D, sh: AnnotShape, W: number, H: number, sel: boolean) {
  c.save();
  const lw = Math.max(1.5, sh.width);
  if (sh.type === "rect") {
    const x = Math.min(sh.x1!, sh.x2!) * W;
    const y = Math.min(sh.y1!, sh.y2!) * H;
    const rw = Math.abs(sh.x2! - sh.x1!) * W;
    const rh = Math.abs(sh.y2! - sh.y1!) * H;
    c.fillStyle = hexToRgba(sh.color, 0.14);
    c.fillRect(x, y, rw, rh);
    c.strokeStyle = sh.color;
    c.lineWidth = lw;
    c.strokeRect(x, y, rw, rh);
    if (sh.text) drawPill(c, x, Math.max(4, y - 22), sh.text, sh.color, 11);
  } else if (sh.type === "arrow") {
    const x1 = sh.x1! * W, y1 = sh.y1! * H, x2 = sh.x2! * W, y2 = sh.y2! * H;
    const ang = Math.atan2(y2 - y1, x2 - x1);
    const head = Math.max(12, lw * 4);
    c.strokeStyle = sh.color;
    c.fillStyle = sh.color;
    c.lineWidth = lw;
    c.lineCap = "round";
    c.beginPath();
    c.moveTo(x1, y1);
    c.lineTo(x2 - head * 0.6 * Math.cos(ang), y2 - head * 0.6 * Math.sin(ang));
    c.stroke();
    c.beginPath();
    c.moveTo(x2, y2);
    c.lineTo(x2 - head * Math.cos(ang - Math.PI / 6), y2 - head * Math.sin(ang - Math.PI / 6));
    c.lineTo(x2 - head * Math.cos(ang + Math.PI / 6), y2 - head * Math.sin(ang + Math.PI / 6));
    c.closePath();
    c.fill();
  } else if (sh.type === "pen" || sh.type === "highlight") {
    const pts = sh.points || [];
    if (pts.length >= 2) {
      c.strokeStyle = sh.type === "highlight" ? hexToRgba(sh.color, 0.38) : sh.color;
      c.lineWidth = sh.type === "highlight" ? Math.max(16, lw * 4.5) : lw;
      c.lineCap = "round";
      c.lineJoin = "round";
      c.beginPath();
      c.moveTo(pts[0][0] * W, pts[0][1] * H);
      for (let i = 1; i < pts.length; i++) c.lineTo(pts[i][0] * W, pts[i][1] * H);
      c.stroke();
    }
  } else if (sh.type === "text") {
    drawPill(c, (sh.x ?? 0) * W, (sh.y ?? 0) * H, sh.text || "Note", sh.color, 12);
  } else if (sh.type === "pin") {
    const x = (sh.x ?? 0) * W, y = (sh.y ?? 0) * H;
    c.fillStyle = sh.color;
    c.beginPath();
    c.arc(x, y, 11, 0, Math.PI * 2);
    c.fill();
    c.strokeStyle = "#090c12";
    c.lineWidth = 2;
    c.stroke();
    c.fillStyle = "#090c12";
    c.font = "800 11px ui-monospace, monospace";
    c.textAlign = "center";
    c.textBaseline = "middle";
    c.fillText(String(sh.pinNum || "•"), x, y + 0.5);
    if (sh.text) drawPill(c, x + 15, y - 10, sh.text, sh.color, 11);
  }
  if (sel) {
    const b = shapeBounds(sh);
    c.strokeStyle = "#ffffff";
    c.lineWidth = 1.5;
    c.setLineDash([4, 3]);
    c.strokeRect(b.x1 * W - 3, b.y1 * H - 3, (b.x2 - b.x1) * W + 6, (b.y2 - b.y1) * H + 6);
  }
  c.restore();
}

export default function App() {
  const initialSaved = useMemo(() => {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const p = JSON.parse(raw);
        return {
          states: (Array.isArray(p.states) && p.states.length ? p.states : MATCH_DATA.states) as MatchStateRecord[],
          shapes: (Array.isArray(p.shapes) ? p.shapes : []) as AnnotShape[],
          comments: (Array.isArray(p.comments) ? p.comments : []) as AnnotComment[],
        };
      }
    } catch (_) {}
    return {
      states: MATCH_DATA.states,
      shapes: [] as AnnotShape[],
      comments: [] as AnnotComment[],
    };
  }, []);

  const [states, setStates] = useState<MatchStateRecord[]>(initialSaved.states);
  const [shapes, setShapes] = useState<AnnotShape[]>(initialSaved.shapes);
  const [comments, setComments] = useState<AnnotComment[]>(initialSaved.comments);

  // Playback state
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const [videoTime, setVideoTime] = useState<number>(0);
  const [videoDuration, setVideoDuration] = useState<number>(MATCH_DATA.duration);
  const [isPlaying, setIsPlaying] = useState<boolean>(false);
  const [loopState, setLoopState] = useState<boolean>(false);
  const [muted, setMuted] = useState<boolean>(false);
  const [speed, setSpeed] = useState<number>(1);

  // Annotator UI state
  const [tool, setTool] = useState<ToolKind>("interact");
  const [color, setColor] = useState<string>("#ef4444");
  const [strokeWidth, setStrokeWidth] = useState<number>(3);
  const [selectedShapeId, setSelectedShapeId] = useState<string | null>(null);
  const [filterPhase, setFilterPhase] = useState<string>("all");
  const [filterTurn, setFilterTurn] = useState<string>("all");
  const [search, setSearch] = useState<string>("");
  const [collapsedTurns, setCollapsedTurns] = useState<Record<number, boolean>>({});
  const [rightTab, setRightTab] = useState<"comments" | "layers" | "inspector">("comments");
  const [commentTag, setCommentTag] = useState<string>("UX Nit");
  const [commentInput, setCommentInput] = useState<string>("");
  const [showAllComments, setShowAllComments] = useState<boolean>(false);
  const [showLabels, setShowLabels] = useState<boolean>(true);
  const [toast, setToast] = useState<string>("");

  // Derived synced mirror frame for the side-by-side Vertical Prototype!
  const mirrored = useMemo(
    () => buildMirroredFrame(videoTime, states, MATCH_DATA.turns),
    [videoTime, states]
  );
  const activeState = mirrored.state;
  const activeStateId = activeState.id;

  // Undo / Redo
  const undoRef = useRef<string[]>([]);
  const redoRef = useRef<string[]>([]);
  const stageRef = useRef<HTMLDivElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const drawingRef = useRef<AnnotShape | null>(null);
  const dragShapeRef = useRef<{ id: string; lx: number; ly: number } | null>(null);
  const importRef = useRef<HTMLInputElement | null>(null);
  const [inlinePrompt, setInlinePrompt] = useState<{ x: number; y: number; kind: "text" | "pin"; val: string } | null>(null);

  const notify = (msg: string) => {
    setToast(msg);
    setTimeout(() => setToast((cur) => (cur === msg ? "" : cur)), 1900);
  };

  useEffect(() => {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify({ version: 1, states, shapes, comments }));
    } catch (_) {}
  }, [states, shapes, comments]);

  const pushUndo = useCallback(() => {
    undoRef.current.push(JSON.stringify({ states, shapes, comments }));
    if (undoRef.current.length > 60) undoRef.current.shift();
    redoRef.current = [];
  }, [states, shapes, comments]);

  const handleUndo = () => {
    const raw = undoRef.current.pop();
    if (!raw) return;
    redoRef.current.push(JSON.stringify({ states, shapes, comments }));
    const prev = JSON.parse(raw);
    setStates(prev.states);
    setShapes(prev.shapes);
    setComments(prev.comments);
    notify("Undid");
  };

  const handleRedo = () => {
    const raw = redoRef.current.pop();
    if (!raw) return;
    undoRef.current.push(JSON.stringify({ states, shapes, comments }));
    const next = JSON.parse(raw);
    setStates(next.states);
    setShapes(next.shapes);
    setComments(next.comments);
    notify("Redid");
  };

  // Smooth RAF sync while playing so the vertical prototype scrubs at 60 FPS!
  useEffect(() => {
    if (!isPlaying) return;
    let raf = 0;
    const sync = () => {
      const v = videoRef.current;
      if (v) {
        if (loopState && v.currentTime >= activeState.end_t - 0.05) {
          v.currentTime = activeState.t;
        }
        setVideoTime(v.currentTime);
      }
      raf = requestAnimationFrame(sync);
    };
    raf = requestAnimationFrame(sync);
    return () => cancelAnimationFrame(raf);
  }, [isPlaying, loopState, activeState.t, activeState.end_t]);

  const seekTo = useCallback((t: number) => {
    const clamped = Math.max(0, Math.min(videoDuration, t));
    if (videoRef.current) videoRef.current.currentTime = clamped;
    setVideoTime(clamped);
  }, [videoDuration]);

  const togglePlay = useCallback(() => {
    const v = videoRef.current;
    if (!v) return;
    if (v.paused) v.play();
    else v.pause();
  }, []);

  const stepState = (delta: number) => {
    const idx = states.findIndex((s) => s.id === activeStateId);
    const next = states[Math.max(0, Math.min(states.length - 1, idx + delta))];
    if (next) seekTo(next.t);
  };

  // --- Annotation Canvas Overlay across BOTH sides ---
  const visibleShapes = useMemo(
    () => shapes.filter((s) => s.stateId === activeStateId && !s.hidden),
    [shapes, activeStateId]
  );

  const renderOverlay = useCallback(() => {
    const canvas = canvasRef.current;
    const stage = stageRef.current;
    if (!canvas || !stage) return;
    const dpr = window.devicePixelRatio || 1;
    const W = stage.clientWidth;
    const H = stage.clientHeight;
    if (W <= 0 || H <= 0) return;
    if (canvas.width !== Math.round(W * dpr) || canvas.height !== Math.round(H * dpr)) {
      canvas.width = Math.round(W * dpr);
      canvas.height = Math.round(H * dpr);
    }
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    ctx.save();
    ctx.scale(dpr, dpr);
    ctx.clearRect(0, 0, W, H);
    for (const sh of visibleShapes) drawAnnotShape(ctx, sh, W, H, sh.id === selectedShapeId);
    if (drawingRef.current) drawAnnotShape(ctx, drawingRef.current, W, H, false);
    ctx.restore();
  }, [visibleShapes, selectedShapeId]);

  useEffect(() => {
    renderOverlay();
    const el = stageRef.current;
    if (!el) return;
    const ro = new ResizeObserver(renderOverlay);
    ro.observe(el);
    return () => ro.disconnect();
  }, [renderOverlay]);

  const normPos = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    return {
      x: Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)),
      y: Math.max(0, Math.min(1, (e.clientY - r.top) / r.height)),
    };
  };

  const hitTest = (nx: number, ny: number) => {
    for (let i = visibleShapes.length - 1; i >= 0; i--) {
      const sh = visibleShapes[i];
      const b = shapeBounds(sh);
      if (nx >= b.x1 - 0.012 && nx <= b.x2 + 0.012 && ny >= b.y1 - 0.012 && ny <= b.y2 + 0.012) return sh;
    }
    return null;
  };

  const onCanvasDown = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (tool === "interact" || e.button !== 0) return;
    const pt = normPos(e);
    if (tool === "select") {
      const hit = hitTest(pt.x, pt.y);
      setSelectedShapeId(hit ? hit.id : null);
      if (hit) {
        pushUndo();
        dragShapeRef.current = { id: hit.id, lx: pt.x, ly: pt.y };
        e.currentTarget.setPointerCapture(e.pointerId);
      }
      return;
    }
    if (tool === "erase") {
      const hit = hitTest(pt.x, pt.y);
      if (hit) {
        pushUndo();
        setShapes((prev) => prev.filter((s) => s.id !== hit.id));
        if (selectedShapeId === hit.id) setSelectedShapeId(null);
      }
      return;
    }
    if (videoRef.current && !videoRef.current.paused) videoRef.current.pause();
    if (tool === "text" || tool === "pin") {
      setInlinePrompt({ x: pt.x, y: pt.y, kind: tool, val: "" });
      return;
    }
    e.currentTarget.setPointerCapture(e.pointerId);
    const base: AnnotShape = {
      id: uid("sh"),
      stateId: activeStateId,
      turn: activeState.turn,
      t: Number(videoTime.toFixed(2)),
      type: tool,
      color,
      width: strokeWidth,
    };
    drawingRef.current =
      tool === "pen" || tool === "highlight"
        ? { ...base, points: [[pt.x, pt.y]] }
        : { ...base, x1: pt.x, y1: pt.y, x2: pt.x, y2: pt.y };
    renderOverlay();
  };

  const onCanvasMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (dragShapeRef.current) {
      const pt = normPos(e);
      const dx = pt.x - dragShapeRef.current.lx;
      const dy = pt.y - dragShapeRef.current.ly;
      dragShapeRef.current.lx = pt.x;
      dragShapeRef.current.ly = pt.y;
      const id = dragShapeRef.current.id;
      setShapes((prev) =>
        prev.map((sh) => {
          if (sh.id !== id) return sh;
          if (sh.type === "rect" || sh.type === "arrow") {
            return { ...sh, x1: sh.x1! + dx, y1: sh.y1! + dy, x2: sh.x2! + dx, y2: sh.y2! + dy };
          }
          if (sh.type === "pen" || sh.type === "highlight") {
            return { ...sh, points: (sh.points || []).map(([x, y]) => [x + dx, y + dy]) };
          }
          return { ...sh, x: (sh.x ?? 0) + dx, y: (sh.y ?? 0) + dy };
        })
      );
      return;
    }
    if (drawingRef.current) {
      const pt = normPos(e);
      if (drawingRef.current.type === "pen" || drawingRef.current.type === "highlight") {
        drawingRef.current.points!.push([pt.x, pt.y]);
      } else {
        drawingRef.current.x2 = pt.x;
        drawingRef.current.y2 = pt.y;
      }
      renderOverlay();
    }
  };

  const onCanvasUp = () => {
    if (dragShapeRef.current) { dragShapeRef.current = null; return; }
    if (drawingRef.current) {
      const sh = drawingRef.current;
      drawingRef.current = null;
      const ok =
        sh.type === "pen" || sh.type === "highlight"
          ? (sh.points?.length || 0) >= 2
          : Math.hypot((sh.x2 ?? 0) - (sh.x1 ?? 0), (sh.y2 ?? 0) - (sh.y1 ?? 0)) > 0.008;
      if (ok) {
        pushUndo();
        setShapes((prev) => [...prev, sh]);
        setSelectedShapeId(sh.id);
      } else {
        renderOverlay();
      }
    }
  };

  const commitInlinePrompt = () => {
    if (!inlinePrompt) return;
    const txt = inlinePrompt.val.trim();
    const { x, y, kind } = inlinePrompt;
    setInlinePrompt(null);
    if (kind === "text" && !txt) return;
    pushUndo();
    if (kind === "text") {
      const sh: AnnotShape = {
        id: uid("sh"), stateId: activeStateId, turn: activeState.turn, t: Number(videoTime.toFixed(2)),
        type: "text", color, width: strokeWidth, x, y, text: txt,
      };
      setShapes((p) => [...p, sh]);
      setSelectedShapeId(sh.id);
    } else {
      const pinNum = shapes.filter((s) => s.stateId === activeStateId && s.type === "pin").length + 1;
      const sh: AnnotShape = {
        id: uid("sh"), stateId: activeStateId, turn: activeState.turn, t: Number(videoTime.toFixed(2)),
        type: "pin", color, width: strokeWidth, x, y, pinNum, text: txt || `Pin #${pinNum}`,
      };
      setShapes((p) => [...p, sh]);
      setComments((p) => [
        ...p,
        {
          id: uid("cmt"), stateId: activeStateId, turn: activeState.turn, t: Number(videoTime.toFixed(2)),
          tag: commentTag, text: `[Pin #${pinNum}] ${txt || "(marked spot)"}`, pinShapeId: sh.id,
          createdAt: new Date().toISOString(),
        },
      ]);
      setSelectedShapeId(sh.id);
    }
  };

  // --- Comments & Exports ---
  const addComment = () => {
    const txt = commentInput.trim();
    if (!txt) return;
    pushUndo();
    setComments((p) => [
      ...p,
      {
        id: uid("cmt"), stateId: activeStateId, turn: activeState.turn, t: Number(videoTime.toFixed(2)),
        tag: commentTag, text: txt, createdAt: new Date().toISOString(),
      },
    ]);
    setCommentInput("");
  };

  const downloadBlob = (text: string, name: string, mime: string) => {
    const url = URL.createObjectURL(new Blob([text], { type: mime }));
    const a = document.createElement("a");
    a.href = url;
    a.download = name;
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };

  const exportJson = () => {
    downloadBlob(
      JSON.stringify({ exportedAt: new Date().toISOString(), states, shapes, comments }, null, 2),
      "trion_sidebyside_annotations.json",
      "application/json"
    );
    notify("Exported trion_sidebyside_annotations.json");
  };

  const exportMd = () => {
    const lines = [
      "# Trion Tactics — Side-by-Side Original vs Vertical Prototype Review",
      "",
      `- **Comments:** ${comments.length} · **Drawings:** ${shapes.length}`,
      "",
    ];
    for (const st of states) {
      const cs = comments.filter((c) => c.stateId === st.id);
      const ss = shapes.filter((s) => s.stateId === st.id);
      if (!cs.length && !ss.length) continue;
      lines.push(`## [${fmtTime(st.t)} · T${st.turn}] ${st.title} (${st.unit})`);
      if (st.banner) lines.push(`> Original prompt: ${st.banner}`);
      for (const c of cs) lines.push(`- **[${c.tag}]** (@ ${fmtTime(c.t)}): ${c.text}`);
      if (ss.length) lines.push(`- *Markings:* ${ss.map((x) => `${x.type}${x.text ? `("${x.text}")` : ""}`).join(", ")}`);
      lines.push("");
    }
    downloadBlob(lines.join("\n"), "trion_sidebyside_review.md", "text/markdown");
    notify("Exported trion_sidebyside_review.md");
  };

  // --- Shortcuts ---
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const tag = (e.target as HTMLElement)?.tagName?.toLowerCase();
      if (tag === "input" || tag === "textarea" || tag === "select") return;
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "z") {
        e.preventDefault();
        if (e.shiftKey) handleRedo();
        else handleUndo();
        return;
      }
      const k = e.key.toLowerCase();
      if (e.code === "Space") { e.preventDefault(); togglePlay(); }
      else if (k === "escape") setTool("interact");
      else if (k === "v") setTool("select");
      else if (k === "r") setTool("rect");
      else if (k === "a") setTool("arrow");
      else if (k === "p") setTool("pen");
      else if (k === "h") setTool("highlight");
      else if (k === "t") setTool("text");
      else if (k === "c") setTool("pin");
      else if (k === "e") setTool("erase");
      else if (k === "[") stepState(-1);
      else if (k === "]") stepState(1);
      else if (k === ",") { videoRef.current?.pause(); seekTo(videoTime - 1 / 30); }
      else if (k === ".") { videoRef.current?.pause(); seekTo(videoTime + 1 / 30); }
      else if (e.key === "ArrowLeft") { e.preventDefault(); seekTo(videoTime - 1); }
      else if (e.key === "ArrowRight") { e.preventDefault(); seekTo(videoTime + 1); }
      else if (k === "l") setLoopState((v) => !v);
      else if ((e.key === "Backspace" || e.key === "Delete") && selectedShapeId) {
        e.preventDefault();
        pushUndo();
        setShapes((p) => p.filter((s) => s.id !== selectedShapeId));
        setSelectedShapeId(null);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  });

  // Left sidebar grouped states
  const groupedStates = useMemo(() => {
    const q = search.trim().toLowerCase();
    const filtered = states.filter((st) => {
      if (filterTurn !== "all" && String(st.turn) !== filterTurn) return false;
      if (filterPhase === "annotated") {
        if (!shapes.some((s) => s.stateId === st.id) && !comments.some((c) => c.stateId === st.id)) return false;
      } else if (filterPhase !== "all" && st.phase !== filterPhase) {
        return false;
      }
      if (q) {
        const hay = `${st.title} ${st.banner} ${st.unit} turn ${st.turn}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    const map = new Map<number, MatchStateRecord[]>();
    for (const st of filtered) {
      if (!map.has(st.turn)) map.set(st.turn, []);
      map.get(st.turn)!.push(st);
    }
    return { filteredCount: filtered.length, groups: Array.from(map.entries()) };
  }, [states, shapes, comments, filterTurn, filterPhase, search]);

  const displayedComments = showAllComments ? comments : comments.filter((c) => c.stateId === activeStateId);
  const activeStateShapes = shapes.filter((s) => s.stateId === activeStateId);
  const isAnnotating = tool !== "interact";

  return (
    <div className="h-screen w-screen grid grid-rows-[auto_1fr] bg-[#0b0e14] text-[#edf2f7] overflow-hidden text-xs">
      {/* === TOP ANNOTATOR TOOLBAR === */}
      <header className="flex flex-wrap items-center justify-between gap-1.5 px-2.5 py-1.5 bg-[#11161f] border-b border-[#263042]">
        <div className="flex items-center gap-2">
          <span className="font-extrabold tracking-wide text-[12px]">
            Trion Tactics · Side-by-Side Annotator
          </span>
          <span className="font-mono text-[10px] text-[#8492a8] bg-[#171d29] border border-[#263042] rounded px-1.5 py-0.5">
            Original MP4 ↔ Vertical Prototype · 20T · {states.length} states
          </span>
          <a href="#play" className="font-bold text-[10px] text-amber-300 border border-amber-400/60 rounded px-1.5 py-0.5 hover:bg-amber-400/10">
            ▶ Play Prototype
          </a>
        </div>

        <div className="flex flex-wrap items-center gap-1">
          <Button
            size="sm"
            variant={tool === "interact" ? "default" : "outline"}
            className="h-6 px-2 text-[11px]"
            onClick={() => setTool("interact")}
            title="Interact with video & vertical prototype (Esc)"
          >
            <Play className="h-3 w-3 fill-current" /> Interact
          </Button>

          <div className="h-4 w-px bg-[#263042] mx-0.5" />

          {(
            [
              { id: "select", label: "Select", k: "V", icon: MousePointer2 },
              { id: "rect", label: "Rect", k: "R", icon: Square },
              { id: "arrow", label: "Arrow", k: "A", icon: MoveUpRight },
              { id: "pen", label: "Pen", k: "P", icon: Pencil },
              { id: "highlight", label: "Highlight", k: "H", icon: Highlighter },
              { id: "text", label: "Text", k: "T", icon: Type },
              { id: "pin", label: "Pin", k: "C", icon: MapPin },
              { id: "erase", label: "Erase", k: "E", icon: Eraser },
            ] as const
          ).map(({ id, label, k, icon: Icon }) => (
            <button
              key={id}
              onClick={() => setTool(id)}
              title={`${label} (${k})`}
              className={`h-6 px-1.5 rounded border text-[11px] inline-flex items-center gap-1 cursor-pointer ${
                tool === id
                  ? "bg-sky-500/20 border-sky-400 text-sky-100"
                  : "bg-[#171d29] border-[#263042] text-[#a9b4c7] hover:bg-[#1f2737]"
              }`}
            >
              <Icon className="h-3 w-3" />
              <span className="hidden xl:inline">{label}</span>
              <kbd className="font-mono text-[9px] px-1 rounded bg-[#0b0e14] border border-[#263042] text-[#6f7c93]">
                {k}
              </kbd>
            </button>
          ))}

          <div className="h-4 w-px bg-[#263042] mx-0.5" />

          <div className="flex items-center gap-1">
            {SWATCHES.map((sw) => (
              <button
                key={sw}
                onClick={() => setColor(sw)}
                style={{ backgroundColor: sw }}
                className={`h-4 w-4 rounded-sm border-2 cursor-pointer ${
                  color === sw ? "border-white scale-110" : "border-transparent opacity-80"
                }`}
              />
            ))}
            <input
              type="range"
              min={1}
              max={14}
              value={strokeWidth}
              onChange={(e) => setStrokeWidth(Number(e.target.value))}
              className="w-12 accent-sky-400"
            />
          </div>

          <div className="h-4 w-px bg-[#263042] mx-0.5" />

          <Button size="icon" variant="outline" className="h-6 w-6" onClick={handleUndo} title="Undo (Cmd+Z)">
            <Undo2 className="h-3 w-3" />
          </Button>
          <Button size="icon" variant="outline" className="h-6 w-6" onClick={handleRedo} title="Redo (Cmd+Shift+Z)">
            <Redo2 className="h-3 w-3" />
          </Button>
          <Button
            size="icon"
            variant="outline"
            className="h-6 w-6 text-red-300"
            onClick={() => {
              pushUndo();
              setShapes((p) => p.filter((s) => s.stateId !== activeStateId));
              setSelectedShapeId(null);
            }}
            title="Clear drawings on active state"
          >
            <Trash2 className="h-3 w-3" />
          </Button>
        </div>

        <div className="flex items-center gap-1">
          <label className="inline-flex items-center gap-1 border border-[#263042] bg-[#0b0e14] rounded px-1.5 h-6 text-[10px] text-[#a9b4c7] cursor-pointer">
            <Tag className="h-2.5 w-2.5 text-sky-400" />
            UI Names
            <Switch checked={showLabels} onCheckedChange={setShowLabels} />
          </label>
          <Button size="sm" variant="outline" className="h-6 px-2 text-[10px]" onClick={exportMd}>
            <Download className="h-3 w-3" /> MD
          </Button>
          <Button size="sm" className="h-6 px-2 text-[10px]" onClick={exportJson}>
            <Download className="h-3 w-3" /> JSON
          </Button>
          <Button size="sm" variant="outline" className="h-6 px-2 text-[10px]" onClick={() => importRef.current?.click()}>
            <Upload className="h-3 w-3" />
          </Button>
          <input
            ref={importRef}
            type="file"
            accept=".json"
            className="hidden"
            onChange={(e) => {
              const f = e.target.files?.[0];
              if (!f) return;
              const r = new FileReader();
              r.onload = () => {
                try {
                  const d = JSON.parse(String(r.result));
                  if (Array.isArray(d.states) && d.states.length) setStates(d.states);
                  if (Array.isArray(d.shapes)) setShapes(d.shapes);
                  if (Array.isArray(d.comments)) setComments(d.comments);
                  notify("Imported JSON annotations");
                } catch {
                  notify("Invalid JSON file");
                }
              };
              r.readAsText(f);
              e.target.value = "";
            }}
          />
        </div>
      </header>

      {/* === 3-PANE ANNOTATOR WORKSPACE === */}
      <div className="grid grid-cols-[270px_1fr_290px] min-h-0 overflow-hidden">
        {/* LEFT SIDEBAR: 232 SEPARATED MATCH STATES & ACTIONS */}
        <aside className="flex flex-col bg-[#11161f] border-r border-[#263042] min-h-0">
          <div className="p-2 border-b border-[#263042] space-y-1.5">
            <div className="flex items-center justify-between">
              <span className="font-bold text-[10px] uppercase tracking-wider text-[#a9b4c7]">
                STATES &amp; ACTIONS ({groupedStates.filteredCount}/{states.length})
              </span>
              <button
                onClick={() => {
                  const anyOpen = MATCH_DATA.turns.some((t) => !collapsedTurns[t.turn]);
                  const next: Record<number, boolean> = {};
                  for (const t of MATCH_DATA.turns) next[t.turn] = anyOpen;
                  setCollapsedTurns(next);
                }}
                className="text-[10px] text-[#6f7c93] hover:text-[#edf2f7] cursor-pointer"
              >
                Toggle Turns
              </button>
            </div>

            <input
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="Filter action, unit, error…"
              className="w-full rounded border border-[#263042] bg-[#0b0e14] px-2 py-1 text-[11px] outline-none focus:border-sky-400"
            />

            <div className="flex flex-wrap gap-1">
              {(["all", "plan", "target", "action_set", "error", "execute", "annotated"] as const).map((ph) => (
                <button
                  key={ph}
                  onClick={() => setFilterPhase(ph)}
                  className={`px-1.5 py-0.5 rounded text-[10px] border cursor-pointer ${
                    filterPhase === ph
                      ? "bg-sky-500/20 border-sky-400 text-sky-200"
                      : "bg-[#0b0e14] border-[#263042] text-[#8492a8]"
                  }`}
                >
                  {ph === "action_set" ? "Action" : ph === "execute" ? "Exec" : ph[0].toUpperCase() + ph.slice(1)}
                </button>
              ))}
            </div>

            {/* Turn quick-jump pills */}
            <div className="flex gap-1 overflow-x-auto pb-0.5">
              <button
                onClick={() => setFilterTurn("all")}
                className={`font-mono text-[9.5px] px-1.5 py-0.5 rounded border shrink-0 cursor-pointer ${
                  filterTurn === "all" ? "bg-sky-500/20 border-sky-400 text-white" : "bg-[#0b0e14] border-[#263042] text-[#8492a8]"
                }`}
              >
                All
              </button>
              {MATCH_DATA.turns.map((t) => (
                <button
                  key={t.turn}
                  onClick={() => setFilterTurn(String(t.turn))}
                  className={`font-mono text-[9.5px] px-1.5 py-0.5 rounded border shrink-0 cursor-pointer ${
                    filterTurn === String(t.turn)
                      ? "bg-sky-500/20 border-sky-400 text-white"
                      : "bg-[#0b0e14] border-[#263042] text-[#8492a8]"
                  }`}
                >
                  {t.turn === 0 ? "Pre" : `T${t.turn}`}
                </button>
              ))}
            </div>
          </div>

          <div className="flex-1 min-h-0 overflow-y-auto p-1.5 space-y-1.5">
            {groupedStates.groups.map(([turnNum, items]) => {
              const tMeta = MATCH_DATA.turns.find((t) => t.turn === turnNum);
              const collapsed = !!collapsedTurns[turnNum] && !search;
              return (
                <div key={turnNum} className="rounded border border-[#263042] bg-[#0b0e14] overflow-hidden">
                  <div
                    onClick={() => setCollapsedTurns((p) => ({ ...p, [turnNum]: !collapsed }))}
                    className="px-2 py-1 bg-[#171d29] hover:bg-[#1f2737] flex items-center justify-between cursor-pointer select-none"
                  >
                    <span className="font-bold text-[11px] flex items-center gap-1.5">
                      <span>{collapsed ? "▸" : "▾"}</span>
                      <span>{turnNum === 0 ? "Pre-Match" : `Turn ${turnNum}`}</span>
                      <span className="font-mono text-[9px] px-1 rounded bg-[#0b0e14] text-[#8492a8]">{items.length}</span>
                    </span>
                    <span className="font-mono text-[9.5px] text-[#6f7c93]">
                      {fmtTime(items[0].t)}
                    </span>
                  </div>

                  {tMeta?.hp && Object.values(tMeta.hp).some(Boolean) && (
                    <div className="px-2 py-0.5 border-t border-[#263042] bg-[#11161f]/80 font-mono text-[9px] text-[#8492a8] flex gap-2">
                      {(["Assassin", "Sniper", "Scout"] as const).map((u) => {
                        const val = tMeta.hp[u] || "—";
                        return (
                          <span key={u} className={val === "OUT" ? "text-red-400" : ""}>
                            {u.slice(0, 2)}: <b>{val}</b>
                          </span>
                        );
                      })}
                    </div>
                  )}

                  {!collapsed &&
                    items.map((st) => {
                      const col = PHASE_COLORS[st.phase] || "#38bdf8";
                      const shC = shapes.filter((s) => s.stateId === st.id).length;
                      const cmC = comments.filter((c) => c.stateId === st.id).length;
                      const isAct = st.id === activeStateId;
                      return (
                        <div
                          key={st.id}
                          onClick={() => seekTo(st.t)}
                          className={`grid grid-cols-[4px_1fr] border-t border-[#263042]/60 cursor-pointer ${
                            isAct ? "bg-sky-500/18" : "hover:bg-sky-500/8"
                          }`}
                        >
                          <div style={{ backgroundColor: col }} />
                          <div className="px-2 py-1 min-w-0 space-y-0.5">
                            <div className="flex items-center justify-between gap-1">
                              <span className="font-semibold text-[11px] truncate">{st.title}</span>
                              <span className="font-mono text-[9px] text-[#6f7c93] shrink-0">{fmtTime(st.t)}</span>
                            </div>
                            <div className="flex items-center gap-1 flex-wrap">
                              <span
                                className="font-mono text-[8.5px] font-bold uppercase px-1 rounded border"
                                style={{ color: col, borderColor: `${col}66`, backgroundColor: `${col}18` }}
                              >
                                {PHASE_LABELS[st.phase] || st.phase}
                              </span>
                              <span className="font-mono text-[8.5px] px-1 rounded bg-[#171d29] text-[#a9b4c7]">
                                {st.unit}
                              </span>
                              {shC > 0 && <span className="font-mono text-[8.5px] text-amber-300">✎{shC}</span>}
                              {cmC > 0 && <span className="font-mono text-[8.5px] text-sky-300">💬{cmC}</span>}
                            </div>
                          </div>
                        </div>
                      );
                    })}
                </div>
              );
            })}
          </div>
        </aside>

        {/* === CENTER STAGE: ORIGINAL RECORDING (LEFT) SIDE-BY-SIDE WITH VERTICAL PROTOTYPE (RIGHT) === */}
        <section className="flex flex-col min-w-0 min-h-0 bg-[#06080c]">
          {/* Active State Banner */}
          <div className="h-9 px-3 bg-[#11161f] border-b border-[#263042] flex items-center justify-between gap-2 shrink-0">
            <div className="flex items-center gap-2 min-w-0">
              <span
                className="font-mono text-[10px] font-bold uppercase px-1.5 py-0.5 rounded border shrink-0"
                style={{
                  color: PHASE_COLORS[activeState.phase] || "#38bdf8",
                  borderColor: `${PHASE_COLORS[activeState.phase] || "#38bdf8"}66`,
                  backgroundColor: `${PHASE_COLORS[activeState.phase] || "#38bdf8"}20`,
                }}
              >
                {activeState.turn === 0 ? "PRE" : `T${activeState.turn}`} · {PHASE_LABELS[activeState.phase]}
              </span>
              <span className="font-bold text-xs truncate">{activeState.title}</span>
              <span
                className={`font-mono text-[9.5px] px-1.5 py-0.5 rounded border shrink-0 ${
                  isAnnotating
                    ? "bg-amber-500/20 border-amber-400 text-amber-200"
                    : "bg-emerald-500/15 border-emerald-400/50 text-emerald-300"
                }`}
              >
                {isAnnotating ? `DRAW: ${tool.toUpperCase()} (Esc to interact)` : "SYNCED SIDE-BY-SIDE"}
              </span>
            </div>
            <div className="flex items-center gap-1 shrink-0">
              <Button size="sm" variant="outline" className="h-6 px-2 text-[10px]" onClick={() => stepState(-1)}>
                <ChevronLeft className="h-3 w-3" /> Prev
              </Button>
              <Button size="sm" variant="outline" className="h-6 px-2 text-[10px]" onClick={() => stepState(1)}>
                Next <ChevronRight className="h-3 w-3" />
              </Button>
            </div>
          </div>

          {/* SIDE-BY-SIDE COMPARISON STAGE WITH SHARED ANNOTATION CANVAS */}
          <div ref={stageRef} className="relative flex-1 min-h-0 grid grid-cols-[1fr_345px] gap-2.5 p-2.5 overflow-hidden">
            {/* LEFT HALF: ORIGINAL SCREEN RECORDING (match.mp4) */}
            <div className="flex flex-col min-w-0 min-h-0 rounded-xl border border-[#263042] bg-[#0b0e14] overflow-hidden">
              <div className="h-7 px-2.5 border-b border-[#263042] bg-[#11161f] flex items-center justify-between shrink-0">
                <span className="font-mono text-[10px] font-bold uppercase tracking-wider text-[#a9b4c7]">
                  ORIGINAL RECORDING · match.mp4
                </span>
                <span className="font-mono text-[10px] text-[#6f7c93]">
                  {fmtTime(videoTime)} / {fmtTime(videoDuration)}
                </span>
              </div>

              <div className="flex-1 min-h-0 bg-black flex items-center justify-center relative overflow-hidden">
                <video
                  ref={videoRef}
                  src="/match.mp4"
                  preload="auto"
                  playsInline
                  muted={muted}
                  onLoadedMetadata={(e) => {
                    const dur = e.currentTarget.duration;
                    if (Number.isFinite(dur) && dur > 0) setVideoDuration(dur);
                  }}
                  onPlay={() => setIsPlaying(true)}
                  onPause={() => setIsPlaying(false)}
                  onTimeUpdate={(e) => {
                    if (!isPlaying) setVideoTime(e.currentTarget.currentTime);
                  }}
                  onClick={togglePlay}
                  className="max-w-full max-h-full w-full h-full object-contain cursor-pointer"
                />
              </div>

              {/* Original Video On-Screen Prompt Mirror */}
              <div className="px-2.5 py-1.5 border-t border-[#263042] bg-[#11161f] text-[10.5px] flex items-center justify-between gap-2 shrink-0">
                <span className="text-[#a9b4c7] truncate">
                  <b className="text-[#edf2f7]">Original Prompt:</b> {activeState.banner || "—"}
                </span>
                <span className="font-mono text-[9.5px] text-[#6f7c93] shrink-0">
                  Unit: {activeState.unit}
                </span>
              </div>
            </div>

            {/* RIGHT HALF: NEW VERTICAL PROTOTYPE (9:16 PHONE FRAME, MIMICKING EXACT ACTIONS) */}
            <div className="flex flex-col min-w-0 min-h-0 items-center justify-center">
              <div className="w-full h-full max-h-[780px] rounded-[20px] border-2 border-[#2e3e5a] bg-[#090c12] shadow-[0_14px_45px_rgba(0,0,0,0.75)] overflow-hidden flex flex-col">
                <SyncedVerticalPrototype
                  frame={mirrored}
                  showLabels={showLabels}
                  videoPlaying={isPlaying}
                  onSeekVideo={seekTo}
                />
              </div>
            </div>

            {/* SHARED ANNOTATION CANVAS OVERLAY ACROSS BOTH PANELS */}
            <canvas
              ref={canvasRef}
              onPointerDown={onCanvasDown}
              onPointerMove={onCanvasMove}
              onPointerUp={onCanvasUp}
              style={{
                pointerEvents: isAnnotating ? "auto" : "none",
                cursor:
                  tool === "select"
                    ? "default"
                    : tool === "erase"
                      ? "not-allowed"
                      : tool === "text"
                        ? "text"
                        : "crosshair",
              }}
              className="absolute inset-0 z-50 w-full h-full touch-none"
            />

            {inlinePrompt && (
              <div
                style={{
                  left: `${Math.max(3, Math.min(72, inlinePrompt.x * 100))}%`,
                  top: `${Math.max(3, Math.min(78, inlinePrompt.y * 100))}%`,
                }}
                className="absolute z-[60] w-[220px] rounded-md border border-sky-400 bg-[#0b0e14]/95 p-2 shadow-2xl space-y-1.5"
              >
                <input
                  autoFocus
                  value={inlinePrompt.val}
                  onChange={(e) => setInlinePrompt({ ...inlinePrompt, val: e.target.value })}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") commitInlinePrompt();
                    if (e.key === "Escape") setInlinePrompt(null);
                  }}
                  placeholder={inlinePrompt.kind === "pin" ? "Pin comment…" : "Callout text…"}
                  className="w-full rounded border border-[#263042] bg-[#11161f] px-2 py-1 text-[11px] outline-none focus:border-sky-400"
                />
                <div className="flex justify-end gap-1">
                  <Button size="sm" variant="outline" className="h-6 px-2 text-[10px]" onClick={() => setInlinePrompt(null)}>
                    Cancel
                  </Button>
                  <Button size="sm" className="h-6 px-2 text-[10px]" onClick={commitInlinePrompt}>
                    Apply
                  </Button>
                </div>
              </div>
            )}
          </div>

          {/* BOTTOM TRANSPORT + 232-SEGMENT COLOR-CODED TIMELINE SCRUBBER */}
          <div className="px-3 py-2 bg-[#11161f] border-t border-[#263042] space-y-1.5 shrink-0">
            <div
              onPointerDown={(e) => {
                const el = e.currentTarget;
                const scrub = (cx: number) => {
                  const r = el.getBoundingClientRect();
                  const f = Math.max(0, Math.min(1, (cx - r.left) / r.width));
                  seekTo(f * videoDuration);
                };
                scrub(e.clientX);
                const onM = (ev: PointerEvent) => scrub(ev.clientX);
                const onU = () => {
                  window.removeEventListener("pointermove", onM);
                  window.removeEventListener("pointerup", onU);
                };
                window.addEventListener("pointermove", onM);
                window.addEventListener("pointerup", onU);
              }}
              className="relative h-6 rounded border border-[#263042] bg-[#0b0e14] cursor-pointer overflow-hidden select-none"
            >
              {states.map((st) => {
                const left = (st.t / Math.max(1, videoDuration)) * 100;
                const width = Math.max(0.25, ((st.end_t - st.t) / Math.max(1, videoDuration)) * 100);
                const hasAnn = shapes.some((s) => s.stateId === st.id) || comments.some((c) => c.stateId === st.id);
                return (
                  <div
                    key={st.id}
                    style={{
                      left: `${left}%`,
                      width: `${width}%`,
                      backgroundColor: PHASE_COLORS[st.phase] || "#38bdf8",
                      opacity: st.id === activeStateId ? 0.95 : 0.42,
                    }}
                    className={`absolute top-0 bottom-0 border-r border-[#0b0e14]/70 ${
                      st.id === activeStateId ? "outline outline-1 outline-white z-10" : ""
                    }`}
                  >
                    {hasAnn && (
                      <span className="absolute top-0.5 left-1/2 -translate-x-1/2 h-1.5 w-1.5 rounded-full bg-white" />
                    )}
                  </div>
                );
              })}
              <div
                className="absolute top-0 bottom-0 w-[2px] bg-white pointer-events-none z-20"
                style={{ left: `${(videoTime / Math.max(1, videoDuration)) * 100}%` }}
              />
            </div>

            <div className="flex items-center justify-between gap-2 flex-wrap">
              <div className="flex items-center gap-1">
                <Button size="sm" className="h-6 px-2.5 text-[11px]" onClick={togglePlay}>
                  {isPlaying ? <Pause className="h-3 w-3" /> : <Play className="h-3 w-3 fill-current" />}
                  {isPlaying ? "Pause" : "Play"}
                </Button>
                <Button size="sm" variant="outline" className="h-6 px-1.5 text-[10px]" onClick={() => { videoRef.current?.pause(); seekTo(videoTime - 1 / 30); }}>
                  -1f
                </Button>
                <Button size="sm" variant="outline" className="h-6 px-1.5 text-[10px]" onClick={() => { videoRef.current?.pause(); seekTo(videoTime + 1 / 30); }}>
                  +1f
                </Button>
                <Button size="sm" variant="outline" className="h-6 px-1.5 text-[10px]" onClick={() => seekTo(videoTime - 1)}>
                  -1s
                </Button>
                <Button size="sm" variant="outline" className="h-6 px-1.5 text-[10px]" onClick={() => seekTo(videoTime + 1)}>
                  +1s
                </Button>
                <span className="font-mono text-[11px] bg-[#0b0e14] border border-[#263042] rounded px-2 py-0.5 ml-1">
                  {fmtTime(videoTime)} / {fmtTime(videoDuration)}
                </span>
              </div>

              <div className="flex items-center gap-1.5">
                <Button
                  size="sm"
                  variant={loopState ? "default" : "outline"}
                  className="h-6 px-2 text-[10px]"
                  onClick={() => setLoopState((v) => !v)}
                >
                  <Repeat className="h-3 w-3" /> Loop State
                </Button>
                <select
                  value={speed}
                  onChange={(e) => {
                    const s = Number(e.target.value);
                    setSpeed(s);
                    if (videoRef.current) videoRef.current.playbackRate = s;
                  }}
                  className="h-6 rounded border border-[#263042] bg-[#0b0e14] px-1.5 text-[10px] font-mono"
                >
                  <option value={0.5}>0.5×</option>
                  <option value={1}>1.0×</option>
                  <option value={1.5}>1.5×</option>
                  <option value={2}>2.0×</option>
                </select>
                <Button
                  size="sm"
                  variant="outline"
                  className="h-6 px-2 text-[10px]"
                  onClick={() => setMuted((m) => !m)}
                >
                  {muted ? <VolumeX className="h-3 w-3" /> : <Volume2 className="h-3 w-3" />}
                </Button>
              </div>
            </div>
          </div>
        </section>

        {/* === RIGHT SIDEBAR: COMMENTS, DRAWINGS & STATE INFO === */}
        <aside className="flex flex-col bg-[#11161f] border-l border-[#263042] min-h-0">
          <div className="grid grid-cols-3 border-b border-[#263042] bg-[#0b0e14]">
            {(
              [
                ["comments", `Comments (${comments.length})`],
                ["layers", `Drawings (${activeStateShapes.length})`],
                ["inspector", "State Info"],
              ] as const
            ).map(([t, lbl]) => (
              <button
                key={t}
                onClick={() => setRightTab(t)}
                className={`py-2 text-[11px] font-semibold border-b-2 cursor-pointer ${
                  rightTab === t ? "border-sky-400 text-[#edf2f7] bg-[#11161f]" : "border-transparent text-[#8492a8]"
                }`}
              >
                {lbl}
              </button>
            ))}
          </div>

          {rightTab === "comments" && (
            <div className="flex-1 overflow-y-auto p-2.5 space-y-2.5">
              <div className="rounded-md border border-[#263042] bg-[#0b0e14] p-2 space-y-2">
                <div className="flex items-center justify-between text-[10px] font-mono text-[#8492a8]">
                  <span>ADD COMMENT</span>
                  <span className="text-sky-300">@ {fmtTime(videoTime)}</span>
                </div>
                <div className="flex flex-wrap gap-1">
                  {COMMENT_TAGS.map((tg) => (
                    <button
                      key={tg}
                      onClick={() => setCommentTag(tg)}
                      className={`px-1.5 py-0.5 rounded text-[10px] border cursor-pointer ${
                        commentTag === tg
                          ? "bg-sky-500/20 border-sky-400 text-sky-200"
                          : "bg-[#171d29] border-[#263042] text-[#a9b4c7]"
                      }`}
                    >
                      {tg}
                    </button>
                  ))}
                </div>
                <textarea
                  rows={3}
                  value={commentInput}
                  onChange={(e) => setCommentInput(e.target.value)}
                  onKeyDown={(e) => {
                    if ((e.metaKey || e.ctrlKey) && e.key === "Enter") addComment();
                  }}
                  placeholder="Compare old vs new vertical UI… (Cmd+Enter)"
                  className="w-full rounded border border-[#263042] bg-[#11161f] p-1.5 text-[11px] outline-none focus:border-sky-400"
                />
                <div className="flex items-center justify-between">
                  <label className="inline-flex items-center gap-1.5 text-[10px] text-[#a9b4c7] cursor-pointer">
                    <input
                      type="checkbox"
                      checked={showAllComments}
                      onChange={(e) => setShowAllComments(e.target.checked)}
                    />
                    Show all ({comments.length})
                  </label>
                  <Button size="sm" className="h-6 px-2.5 text-[10px]" onClick={addComment}>
                    <Plus className="h-3 w-3" /> Add
                  </Button>
                </div>
              </div>

              {displayedComments.length === 0 ? (
                <div className="rounded-md border border-dashed border-[#263042] p-4 text-center text-[11px] text-[#6f7c93]">
                  No comments on this state yet. Draw across both sides or add a note above.
                </div>
              ) : (
                <div className="space-y-1.5">
                  {displayedComments.map((c) => (
                    <div key={c.id} className="rounded-md border border-[#263042] bg-[#0b0e14] p-2 space-y-1">
                      <div className="flex items-center justify-between gap-1 font-mono text-[10px]">
                        <div className="flex items-center gap-1.5">
                          <span className="px-1 rounded bg-sky-500/20 border border-sky-400/40 text-sky-300 font-bold">
                            {c.tag}
                          </span>
                          <button onClick={() => seekTo(c.t)} className="text-[#8492a8] hover:text-sky-300 underline cursor-pointer">
                            @ {fmtTime(c.t)}
                          </button>
                        </div>
                        <button
                          onClick={() => {
                            pushUndo();
                            setComments((p) => p.filter((x) => x.id !== c.id));
                          }}
                          className="text-red-300 cursor-pointer px-1"
                        >
                          ×
                        </button>
                      </div>
                      <div className="text-[11px] text-[#edf2f7] whitespace-pre-wrap">{c.text}</div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}

          {rightTab === "layers" && (
            <div className="flex-1 overflow-y-auto p-2.5 space-y-1.5">
              {activeStateShapes.length === 0 ? (
                <div className="rounded-md border border-dashed border-[#263042] p-4 text-center text-[11px] text-[#6f7c93]">
                  No drawings on this state. Press R / A / P / H / T / C to draw across both views.
                </div>
              ) : (
                activeStateShapes.map((sh) => (
                  <div
                    key={sh.id}
                    onClick={() => setSelectedShapeId(sh.id)}
                    className={`rounded-md border p-2 flex items-center justify-between cursor-pointer ${
                      selectedShapeId === sh.id ? "border-sky-400 bg-sky-500/10" : "border-[#263042] bg-[#0b0e14]"
                    }`}
                  >
                    <div className="flex items-center gap-2 min-w-0">
                      <span className="h-2.5 w-2.5 rounded-sm shrink-0" style={{ backgroundColor: sh.color }} />
                      <span className="font-mono text-[10px] font-bold uppercase truncate">
                        {sh.type}{sh.pinNum ? ` #${sh.pinNum}` : ""}
                      </span>
                    </div>
                    <button
                      onClick={(e) => {
                        e.stopPropagation();
                        pushUndo();
                        setShapes((p) => p.filter((x) => x.id !== sh.id));
                      }}
                      className="text-red-300 px-1 cursor-pointer"
                    >
                      ×
                    </button>
                  </div>
                ))
              )}
            </div>
          )}

          {rightTab === "inspector" && (
            <div className="flex-1 overflow-y-auto p-2.5 space-y-2.5">
              <div className="rounded-md border border-[#263042] bg-[#0b0e14] p-2.5 space-y-1.5">
                <div className="text-[10px] font-mono uppercase text-[#6f7c93]">SYNCED ACTION SUMMARY</div>
                <div className="text-xs font-bold">{activeState.title}</div>
                <div className="text-[11px] text-[#a9b4c7]">{activeState.banner}</div>
                <div className="text-[10.5px] text-sky-300 pt-1 border-t border-[#263042]">
                  {mirrored.uxComparisonNote}
                </div>
              </div>

              <div className="rounded-md border border-[#263042] bg-[#0b0e14] p-2.5 space-y-1.5">
                <div className="text-[10px] font-mono uppercase text-[#6f7c93]">TURN {mirrored.turn} COMBAT LOG</div>
                <div className="font-mono text-[10px] text-[#a9b4c7] whitespace-pre-wrap max-h-[200px] overflow-y-auto">
                  {mirrored.combatLog || "No combat log for this turn."}
                </div>
              </div>
            </div>
          )}
        </aside>
      </div>

      {toast && (
        <div className="fixed bottom-4 left-1/2 -translate-x-1/2 z-[80] rounded-md border border-sky-400 bg-[#1f2737] px-3 py-1.5 text-xs shadow-xl">
          {toast}
        </div>
      )}
    </div>
  );
}
