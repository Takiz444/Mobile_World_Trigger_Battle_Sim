(() => {
  "use strict";

  const STORAGE_KEY = "trion_tactics_match_annotator_v1";
  const PHASE_COLORS = {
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
  const PHASE_LABELS = {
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

  // --- App State ---
  const store = {
    meta: { width: 852, height: 480, fps: 30, duration: 597.5, map: "", mode: "" },
    turns: [],
    states: [],
    // shapes: { id, stateId, turn, t, type: rect|arrow|pen|highlight|text|pin, color, width, ...coords, text, pinNum }
    shapes: [],
    // comments: { id, stateId, turn, t, tag, text, pinShapeId?, createdAt }
    comments: [],
    collapsedTurns: {},
  };

  const ui = {
    activeStateId: null,
    selectedShapeId: null,
    tool: "select",
    color: "#ef4444",
    strokeWidth: 3,
    filterPhase: "all",
    filterTurn: "all",
    search: "",
    overlayScope: "state",
    loopState: false,
    showAllComments: false,
    commentTag: "UX Nit",
    zoom: 1.0,
    panX: 0,
    panY: 0,
    undoStack: [],
    redoStack: [],
    drawing: null,
    draggingShape: null,
    panning: null,
    pendingEditor: null,
    spacePan: false,
  };

  // --- DOM refs ---
  const $ = (id) => document.getElementById(id);
  const video = $("video");
  const canvas = $("annotCanvas");
  const ctx = canvas.getContext("2d");
  const mediaStage = $("mediaStage");
  const viewportWrap = $("viewportWrap");

  // --- Helpers ---
  const uid = (prefix) => `${prefix}_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 7)}`;
  const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

  function fmtTime(sec) {
    if (!Number.isFinite(sec) || sec < 0) sec = 0;
    const m = Math.floor(sec / 60);
    const s = sec - m * 60;
    return `${String(m).padStart(2, "0")}:${s < 10 ? "0" : ""}${s.toFixed(1)}`;
  }

  function showToast(msg) {
    const el = $("toast");
    el.textContent = msg;
    el.classList.add("show");
    clearTimeout(showToast._t);
    showToast._t = setTimeout(() => el.classList.remove("show"), 1800);
  }

  function getActiveState() {
    return store.states.find((s) => s.id === ui.activeStateId) || store.states[0] || null;
  }

  function findStateAtTime(t) {
    for (let i = store.states.length - 1; i >= 0; i--) {
      if (t >= store.states[i].t - 0.05) return store.states[i];
    }
    return store.states[0] || null;
  }

  function snapshotForUndo() {
    ui.undoStack.push(
      JSON.stringify({
        states: store.states,
        shapes: store.shapes,
        comments: store.comments,
      })
    );
    if (ui.undoStack.length > 80) ui.undoStack.shift();
    ui.redoStack.length = 0;
  }

  function persist() {
    try {
      const payload = {
        version: 1,
        states: store.states,
        shapes: store.shapes,
        comments: store.comments,
      };
      localStorage.setItem(STORAGE_KEY, JSON.stringify(payload));
      $("saveBadge").textContent = `Saved · ${new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}`;
    } catch (e) {
      $("saveBadge").textContent = "Storage full";
    }
  }

  function restoreSaved(baseData) {
    store.meta = {
      width: baseData.width || 852,
      height: baseData.height || 480,
      fps: baseData.fps || 30,
      duration: baseData.duration || 597.5,
      map: baseData.map || "Tokyo",
      mode: baseData.mode || "Practice vs AI",
    };
    store.turns = baseData.turns || [];
    store.states = (baseData.states || []).map((s) => ({ ...s }));
    store.shapes = [];
    store.comments = [];

    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) {
        const saved = JSON.parse(raw);
        if (Array.isArray(saved.states) && saved.states.length) store.states = saved.states;
        if (Array.isArray(saved.shapes)) store.shapes = saved.shapes;
        if (Array.isArray(saved.comments)) store.comments = saved.comments;
      }
    } catch (_) {}

    if (store.states.length) ui.activeStateId = store.states[0].id;
  }

  // --- Stage Sizing & Zoom ---
  function layoutStage() {
    const rect = viewportWrap.getBoundingClientRect();
    const pad = 16;
    const availW = Math.max(200, rect.width - pad * 2);
    const availH = Math.max(150, rect.height - pad * 2);
    const aspect = store.meta.width / store.meta.height;
    let w = availW;
    let h = w / aspect;
    if (h > availH) {
      h = availH;
      w = h * aspect;
    }
    mediaStage.style.width = `${Math.round(w)}px`;
    mediaStage.style.height = `${Math.round(h)}px`;
    mediaStage.style.transform = `translate(${ui.panX}px, ${ui.panY}px) scale(${ui.zoom})`;
    $("zoomLabel").textContent = `${Math.round(ui.zoom * 100)}%`;

    const dpr = window.devicePixelRatio || 1;
    const cw = Math.max(1, Math.round(w * dpr));
    const ch = Math.max(1, Math.round(h * dpr));
    if (canvas.width !== cw || canvas.height !== ch) {
      canvas.width = cw;
      canvas.height = ch;
    }
    renderCanvas();
  }

  function setZoom(z) {
    ui.zoom = clamp(z, 0.5, 4.0);
    if (Math.abs(ui.zoom - 1.0) < 0.02) {
      ui.zoom = 1.0;
      ui.panX = 0;
      ui.panY = 0;
    }
    layoutStage();
  }

  // --- Visible Shapes Filter ---
  function getVisibleShapes() {
    const st = getActiveState();
    const now = video.currentTime || 0;
    if (!st) return [];
    if (ui.overlayScope === "turn") {
      return store.shapes.filter((sh) => sh.turn === st.turn && !sh.hidden);
    }
    if (ui.overlayScope === "time") {
      return store.shapes.filter((sh) => Math.abs((sh.t ?? st.t) - now) <= 1.5 && !sh.hidden);
    }
    return store.shapes.filter((sh) => sh.stateId === st.id && !sh.hidden);
  }

  // --- Canvas Rendering (Normalized 0..1 Coordinates) ---
  function drawShape(c, sh, W, H, isSelected) {
    const scale = W / store.meta.width;
    const lw = Math.max(1, (sh.width || 3) * scale);
    c.save();

    if (sh.type === "rect") {
      const x = Math.min(sh.x1, sh.x2) * W;
      const y = Math.min(sh.y1, sh.y2) * H;
      const rw = Math.abs(sh.x2 - sh.x1) * W;
      const rh = Math.abs(sh.y2 - sh.y1) * H;
      c.fillStyle = hexToRgba(sh.color, 0.12);
      c.fillRect(x, y, rw, rh);
      c.strokeStyle = sh.color;
      c.lineWidth = lw;
      c.strokeRect(x, y, rw, rh);
      if (sh.text) {
        drawLabelPill(c, x, Math.max(4, y - 20 * scale), sh.text, sh.color, scale);
      }
      if (isSelected) drawSelectionBox(c, x, y, rw, rh);
    } else if (sh.type === "arrow") {
      const x1 = sh.x1 * W, y1 = sh.y1 * H;
      const x2 = sh.x2 * W, y2 = sh.y2 * H;
      const head = Math.max(10 * scale, lw * 4.2);
      const ang = Math.atan2(y2 - y1, x2 - x1);
      c.strokeStyle = sh.color;
      c.fillStyle = sh.color;
      c.lineWidth = lw;
      c.lineCap = "round";
      c.beginPath();
      c.moveTo(x1, y1);
      c.lineTo(x2 - head * 0.65 * Math.cos(ang), y2 - head * 0.65 * Math.sin(ang));
      c.stroke();

      c.beginPath();
      c.moveTo(x2, y2);
      c.lineTo(x2 - head * Math.cos(ang - Math.PI / 6), y2 - head * Math.sin(ang - Math.PI / 6));
      c.lineTo(x2 - head * Math.cos(ang + Math.PI / 6), y2 - head * Math.sin(ang + Math.PI / 6));
      c.closePath();
      c.fill();
      if (isSelected) {
        const bx = Math.min(x1, x2) - 4, by = Math.min(y1, y2) - 4;
        drawSelectionBox(c, bx, by, Math.abs(x2 - x1) + 8, Math.abs(y2 - y1) + 8);
      }
    } else if (sh.type === "pen" || sh.type === "highlight") {
      const pts = sh.points || [];
      if (pts.length >= 2) {
        c.strokeStyle = sh.type === "highlight" ? hexToRgba(sh.color, 0.38) : sh.color;
        c.lineWidth = sh.type === "highlight" ? Math.max(14 * scale, lw * 4.5) : lw;
        c.lineCap = "round";
        c.lineJoin = "round";
        c.beginPath();
        c.moveTo(pts[0][0] * W, pts[0][1] * H);
        for (let i = 1; i < pts.length; i++) {
          c.lineTo(pts[i][0] * W, pts[i][1] * H);
        }
        c.stroke();
        if (isSelected) {
          const b = shapeBounds(sh);
          drawSelectionBox(c, b.x1 * W - 4, b.y1 * H - 4, (b.x2 - b.x1) * W + 8, (b.y2 - b.y1) * H + 8);
        }
      }
    } else if (sh.type === "text") {
      const x = sh.x * W;
      const y = sh.y * H;
      const box = drawLabelPill(c, x, y, sh.text || "Note", sh.color, scale, 13);
      if (isSelected) drawSelectionBox(c, box.x - 2, box.y - 2, box.w + 4, box.h + 4);
    } else if (sh.type === "pin") {
      const x = sh.x * W;
      const y = sh.y * H;
      const r = 11 * scale;
      c.fillStyle = sh.color;
      c.beginPath();
      c.arc(x, y, r, 0, Math.PI * 2);
      c.fill();
      c.lineWidth = 2 * scale;
      c.strokeStyle = "#0b0e14";
      c.stroke();

      c.fillStyle = "#0b0e14";
      c.font = `700 ${Math.round(11 * scale)}px ${getComputedStyle(document.body).getPropertyValue("--mono")}`;
      c.textAlign = "center";
      c.textBaseline = "middle";
      c.fillText(String(sh.pinNum || "•"), x, y + 0.5 * scale);

      if (sh.text) {
        drawLabelPill(c, x + r + 5 * scale, y - 10 * scale, sh.text, sh.color, scale, 11);
      }
      if (isSelected) drawSelectionBox(c, x - r - 3, y - r - 3, (r + 3) * 2, (r + 3) * 2);
    }
    c.restore();
  }

  function drawLabelPill(c, x, y, text, color, scale, fontSize = 11) {
    const fs = Math.max(10, Math.round(fontSize * scale));
    c.font = `600 ${fs}px -apple-system, BlinkMacSystemFont, sans-serif`;
    const padX = 6 * scale;
    const padY = 3 * scale;
    const metrics = c.measureText(text);
    const w = metrics.width + padX * 2;
    const h = fs + padY * 2;
    c.fillStyle = "rgba(11, 14, 20, 0.88)";
    c.fillRect(x, y, w, h);
    c.strokeStyle = color;
    c.lineWidth = Math.max(1, 1.5 * scale);
    c.strokeRect(x, y, w, h);
    c.fillStyle = "#f8fafc";
    c.textAlign = "left";
    c.textBaseline = "top";
    c.fillText(text, x + padX, y + padY);
    return { x, y, w, h };
  }

  function drawSelectionBox(c, x, y, w, h) {
    c.save();
    c.strokeStyle = "#ffffff";
    c.lineWidth = 1.5;
    c.setLineDash([4, 3]);
    c.strokeRect(x, y, w, h);
    c.restore();
  }

  function hexToRgba(hex, a) {
    const h = (hex || "#ef4444").replace("#", "");
    const n = parseInt(h.length === 3 ? h.split("").map((ch) => ch + ch).join("") : h, 16);
    const r = (n >> 16) & 255, g = (n >> 8) & 255, b = n & 255;
    return `rgba(${r},${g},${b},${a})`;
  }

  function shapeBounds(sh) {
    if (sh.type === "rect" || sh.type === "arrow") {
      return {
        x1: Math.min(sh.x1, sh.x2),
        y1: Math.min(sh.y1, sh.y2),
        x2: Math.max(sh.x1, sh.x2),
        y2: Math.max(sh.y1, sh.y2),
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
    if (sh.type === "pin") {
      return { x1: sh.x - 0.02, y1: sh.y - 0.03, x2: sh.x + 0.02, y2: sh.y + 0.03 };
    }
    // text
    const estW = Math.min(0.45, Math.max(0.06, (sh.text || "Note").length * 0.009 + 0.02));
    return { x1: sh.x, y1: sh.y, x2: sh.x + estW, y2: sh.y + 0.045 };
  }

  function hitTestShape(nx, ny) {
    const list = getVisibleShapes();
    for (let i = list.length - 1; i >= 0; i--) {
      const sh = list[i];
      const b = shapeBounds(sh);
      const pad = 0.012;
      if (nx >= b.x1 - pad && nx <= b.x2 + pad && ny >= b.y1 - pad && ny <= b.y2 + pad) {
        return sh;
      }
    }
    return null;
  }

  function moveShape(sh, dx, dy) {
    if (sh.type === "rect" || sh.type === "arrow") {
      sh.x1 += dx; sh.y1 += dy; sh.x2 += dx; sh.y2 += dy;
    } else if (sh.type === "pen" || sh.type === "highlight") {
      sh.points = sh.points.map(([x, y]) => [x + dx, y + dy]);
    } else {
      sh.x += dx; sh.y += dy;
    }
  }

  function renderCanvas() {
    const W = canvas.width;
    const H = canvas.height;
    ctx.clearRect(0, 0, W, H);
    for (const sh of getVisibleShapes()) {
      drawShape(ctx, sh, W, H, sh.id === ui.selectedShapeId);
    }
    if (ui.drawing) {
      drawShape(ctx, ui.drawing, W, H, false);
    }
  }

  // --- Pointer Events on Canvas ---
  function canvasNormPos(ev) {
    const r = canvas.getBoundingClientRect();
    return {
      x: clamp((ev.clientX - r.left) / r.width, 0, 1),
      y: clamp((ev.clientY - r.top) / r.height, 0, 1),
    };
  }

  function openInlineEditor(normX, normY, initialText, onCommit) {
    const ed = $("inlineEditor");
    const inp = $("inlineInput");
    ed.style.display = "flex";
    ed.style.left = `${clamp(normX * 100, 2, 70)}%`;
    ed.style.top = `${clamp(normY * 100, 2, 78)}%`;
    inp.value = initialText || "";
    ui.pendingEditor = onCommit;
    setTimeout(() => { inp.focus(); inp.select(); }, 0);
  }

  function closeInlineEditor(commit) {
    const ed = $("inlineEditor");
    if (ed.style.display === "none") return;
    const val = $("inlineInput").value.trim();
    const cb = ui.pendingEditor;
    ed.style.display = "none";
    ui.pendingEditor = null;
    if (commit && cb) cb(val);
  }

  function updateCursor() {
    if (ui.spacePan) { canvas.style.cursor = "grab"; return; }
    const map = {
      select: "default",
      rect: "crosshair",
      arrow: "crosshair",
      pen: "crosshair",
      highlight: "crosshair",
      text: "text",
      pin: "copy",
      erase: "not-allowed",
    };
    canvas.style.cursor = map[ui.tool] || "crosshair";
  }

  canvas.addEventListener("pointerdown", (ev) => {
    closeInlineEditor(true);
    if (ui.spacePan || ev.button === 1) {
      ui.panning = { sx: ev.clientX, sy: ev.clientY, ox: ui.panX, oy: ui.panY };
      canvas.setPointerCapture(ev.pointerId);
      return;
    }
    if (ev.button !== 0) return;
    const st = getActiveState();
    if (!st) return;

    const pt = canvasNormPos(ev);

    if (ui.tool === "select") {
      const hit = hitTestShape(pt.x, pt.y);
      ui.selectedShapeId = hit ? hit.id : null;
      if (hit) {
        snapshotForUndo();
        ui.draggingShape = { shape: hit, lx: pt.x, ly: pt.y };
        canvas.setPointerCapture(ev.pointerId);
      }
      renderCanvas();
      renderLayers();
      return;
    }

    if (ui.tool === "erase") {
      const hit = hitTestShape(pt.x, pt.y);
      if (hit) {
        snapshotForUndo();
        store.shapes = store.shapes.filter((s) => s.id !== hit.id);
        if (ui.selectedShapeId === hit.id) ui.selectedShapeId = null;
        persist();
        renderAll();
      }
      return;
    }

    // Pause video automatically while drawing
    if (!video.paused) video.pause();

    if (ui.tool === "text") {
      openInlineEditor(pt.x, pt.y, "", (txt) => {
        if (!txt) return;
        snapshotForUndo();
        const sh = {
          id: uid("sh"),
          stateId: st.id,
          turn: st.turn,
          t: round2(video.currentTime),
          type: "text",
          color: ui.color,
          width: ui.strokeWidth,
          x: pt.x,
          y: pt.y,
          text: txt,
        };
        store.shapes.push(sh);
        ui.selectedShapeId = sh.id;
        persist();
        renderAll();
      });
      return;
    }

    if (ui.tool === "pin") {
      const pinNum = store.shapes.filter((s) => s.stateId === st.id && s.type === "pin").length + 1;
      openInlineEditor(pt.x, pt.y, "", (txt) => {
        snapshotForUndo();
        const sh = {
          id: uid("sh"),
          stateId: st.id,
          turn: st.turn,
          t: round2(video.currentTime),
          type: "pin",
          color: ui.color,
          width: ui.strokeWidth,
          x: pt.x,
          y: pt.y,
          pinNum,
          text: txt || `Pin #${pinNum}`,
        };
        store.shapes.push(sh);
        store.comments.push({
          id: uid("cmt"),
          stateId: st.id,
          turn: st.turn,
          t: round2(video.currentTime),
          tag: ui.commentTag,
          text: `[Pin #${pinNum}] ${txt || "(marked spot)"}`,
          pinShapeId: sh.id,
          createdAt: new Date().toISOString(),
        });
        ui.selectedShapeId = sh.id;
        persist();
        renderAll();
      });
      return;
    }

    // Freehand / Rect / Arrow
    canvas.setPointerCapture(ev.pointerId);
    const base = {
      id: uid("sh"),
      stateId: st.id,
      turn: st.turn,
      t: round2(video.currentTime),
      type: ui.tool,
      color: ui.color,
      width: ui.strokeWidth,
    };
    if (ui.tool === "pen" || ui.tool === "highlight") {
      ui.drawing = { ...base, points: [[pt.x, pt.y]] };
    } else {
      ui.drawing = { ...base, x1: pt.x, y1: pt.y, x2: pt.x, y2: pt.y };
    }
    renderCanvas();
  });

  canvas.addEventListener("pointermove", (ev) => {
    if (ui.panning) {
      ui.panX = ui.panning.ox + (ev.clientX - ui.panning.sx);
      ui.panY = ui.panning.oy + (ev.clientY - ui.panning.sy);
      layoutStage();
      return;
    }
    if (ui.draggingShape) {
      const pt = canvasNormPos(ev);
      moveShape(ui.draggingShape.shape, pt.x - ui.draggingShape.lx, pt.y - ui.draggingShape.ly);
      ui.draggingShape.lx = pt.x;
      ui.draggingShape.ly = pt.y;
      renderCanvas();
      return;
    }
    if (ui.drawing) {
      const pt = canvasNormPos(ev);
      if (ui.drawing.type === "pen" || ui.drawing.type === "highlight") {
        const last = ui.drawing.points[ui.drawing.points.length - 1];
        if (Math.hypot(pt.x - last[0], pt.y - last[1]) > 0.002) {
          ui.drawing.points.push([pt.x, pt.y]);
        }
      } else {
        ui.drawing.x2 = pt.x;
        ui.drawing.y2 = pt.y;
      }
      renderCanvas();
    }
  });

  canvas.addEventListener("pointerup", () => {
    if (ui.panning) { ui.panning = null; return; }
    if (ui.draggingShape) {
      ui.draggingShape = null;
      persist();
      return;
    }
    if (ui.drawing) {
      const sh = ui.drawing;
      ui.drawing = null;
      const valid =
        sh.type === "pen" || sh.type === "highlight"
          ? sh.points.length >= 2
          : Math.hypot(sh.x2 - sh.x1, sh.y2 - sh.y1) > 0.008;
      if (valid) {
        snapshotForUndo();
        store.shapes.push(sh);
        ui.selectedShapeId = sh.id;
        persist();
        renderAll();
      } else {
        renderCanvas();
      }
    }
  });

  canvas.addEventListener("dblclick", (ev) => {
    const pt = canvasNormPos(ev);
    const hit = hitTestShape(pt.x, pt.y);
    if (hit && (hit.type === "text" || hit.type === "pin" || hit.type === "rect")) {
      openInlineEditor(pt.x, pt.y, hit.text || "", (txt) => {
        snapshotForUndo();
        hit.text = txt;
        persist();
        renderAll();
      });
    }
  });

  function round2(n) { return Math.round((n || 0) * 100) / 100; }

  // --- Select State & Seek ---
  function selectState(stateId, seekVideo = true) {
    const st = store.states.find((s) => s.id === stateId);
    if (!st) return;
    ui.activeStateId = st.id;
    ui.selectedShapeId = null;
    if (seekVideo) {
      video.currentTime = st.t;
    }
    renderAll();
    const row = document.querySelector(`.state-item[data-id="${st.id}"]`);
    if (row) row.scrollIntoView({ block: "nearest" });
  }

  function stepState(delta) {
    const idx = store.states.findIndex((s) => s.id === ui.activeStateId);
    if (idx < 0) return;
    const next = store.states[clamp(idx + delta, 0, store.states.length - 1)];
    if (next) selectState(next.id, true);
  }

  // --- Rendering UI ---
  function countStateMeta(stateId) {
    let sh = 0, cm = 0;
    for (const s of store.shapes) if (s.stateId === stateId) sh++;
    for (const c of store.comments) if (c.stateId === stateId) cm++;
    return { sh, cm };
  }

  function renderTurnStrip() {
    const wrap = $("turnStrip");
    wrap.innerHTML = "";
    const mk = (val, label, hasAnn) => {
      const b = document.createElement("button");
      b.className = `turn-pill${ui.filterTurn === val ? " active" : ""}${hasAnn ? " has-ann" : ""}`;
      b.textContent = label;
      b.onclick = () => { ui.filterTurn = val; renderTurnStrip(); renderStateList(); };
      wrap.appendChild(b);
    };
    mk("all", "All", false);
    for (const t of store.turns) {
      const hasAnn =
        store.shapes.some((s) => s.turn === t.turn) ||
        store.comments.some((c) => c.turn === t.turn);
      mk(String(t.turn), t.turn === 0 ? "Pre" : `T${t.turn}`, hasAnn);
    }
  }

  function renderStateList() {
    const list = $("stateList");
    list.innerHTML = "";
    const q = ui.search.trim().toLowerCase();

    const filtered = store.states.filter((st) => {
      if (ui.filterTurn !== "all" && String(st.turn) !== ui.filterTurn) return false;
      if (ui.filterPhase === "annotated") {
        const { sh, cm } = countStateMeta(st.id);
        if (sh === 0 && cm === 0) return false;
      } else if (ui.filterPhase !== "all" && st.phase !== ui.filterPhase) {
        return false;
      }
      if (q) {
        const cmts = store.comments.filter((c) => c.stateId === st.id).map((c) => c.text).join(" ");
        const hay = `${st.title} ${st.banner || ""} ${st.unit || ""} turn ${st.turn} ${cmts}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });

    $("stateCount").textContent = `${filtered.length}/${store.states.length}`;
    if (!filtered.length) {
      list.innerHTML = `<div class="empty-hint">No states match current filter.</div>`;
      return;
    }

    // Group by turn
    const groups = new Map();
    for (const st of filtered) {
      if (!groups.has(st.turn)) groups.set(st.turn, []);
      groups.get(st.turn).push(st);
    }

    for (const [turnNum, items] of groups.entries()) {
      const tMeta = store.turns.find((t) => t.turn === turnNum);
      const grp = document.createElement("div");
      grp.className = "turn-group";

      const collapsed = !!store.collapsedTurns[turnNum] && !q;
      const head = document.createElement("div");
      head.className = "turn-group-head";
      head.innerHTML = `
        <span class="turn-group-title">
          <span>${collapsed ? "▸" : "▾"}</span>
          <span>${turnNum === 0 ? "Pre-Match" : `Turn ${turnNum}`}</span>
          <span class="badge badge-unit">${items.length}</span>
        </span>
        <span class="turn-group-time">${fmtTime(items[0].t)} – ${fmtTime(items[items.length - 1].end_t)}</span>
      `;
      head.onclick = () => {
        store.collapsedTurns[turnNum] = !collapsed;
        renderStateList();
      };
      grp.appendChild(head);

      if (tMeta && tMeta.hp && Object.values(tMeta.hp).some(Boolean)) {
        const hpBar = document.createElement("div");
        hpBar.className = "turn-hp";
        hpBar.innerHTML = ["Assassin", "Sniper", "Scout"]
          .map((u) => {
            const v = tMeta.hp[u] || "—";
            const col = v === "OUT" ? "#ef4444" : "#94a3b8";
            return `<span style="color:${col}">${u.slice(0, 2)}: <b>${v}</b></span>`;
          })
          .join("");
        grp.appendChild(hpBar);
      }

      if (!collapsed) {
        for (const st of items) {
          const { sh, cm } = countStateMeta(st.id);
          const color = PHASE_COLORS[st.phase] || "#38bdf8";
          const row = document.createElement("div");
          row.className = `state-item${st.id === ui.activeStateId ? " active" : ""}`;
          row.dataset.id = st.id;
          row.innerHTML = `
            <div class="state-bar" style="background:${color}"></div>
            <div class="state-body">
              <div class="state-row-top">
                <span class="state-title" title="${escapeHtml(st.title)}">${escapeHtml(st.title)}</span>
                <span class="state-time">${fmtTime(st.t)}</span>
              </div>
              <div class="state-row-meta">
                <span class="badge" style="color:${color};border-color:${color}66;background:${color}1a">${PHASE_LABELS[st.phase] || st.phase}</span>
                ${st.unit ? `<span class="badge badge-unit">${escapeHtml(st.unit)}</span>` : ""}
                ${sh ? `<span class="badge badge-ann">✎ ${sh}</span>` : ""}
                ${cm ? `<span class="badge badge-cmt">💬 ${cm}</span>` : ""}
              </div>
              ${st.banner ? `<div class="state-banner-preview" title="${escapeHtml(st.banner)}">${escapeHtml(st.banner)}</div>` : ""}
            </div>
          `;
          row.onclick = () => selectState(st.id, true);
          grp.appendChild(row);
        }
      }
      list.appendChild(grp);
    }
  }

  function renderActiveBar() {
    const st = getActiveState();
    if (!st) return;
    const color = PHASE_COLORS[st.phase] || "#38bdf8";
    const badge = $("activeBadge");
    badge.textContent = `${st.turn === 0 ? "PRE" : `T${st.turn}`} · ${PHASE_LABELS[st.phase] || st.phase}`;
    badge.style.color = color;
    badge.style.borderColor = `${color}88`;
    badge.style.background = `${color}22`;
    $("activeUnit").textContent = st.unit || "Squad";
    $("activeTitle").textContent = st.title;
    $("activeOcr").textContent = st.banner || "";
    $("activeOcr").title = st.banner || "";
  }

  function renderTimeline() {
    const segs = $("timelineSegments");
    segs.innerHTML = "";
    const dur = Math.max(1, video.duration || store.meta.duration || 1);
    for (const st of store.states) {
      const left = (st.t / dur) * 100;
      const width = Math.max(0.25, ((st.end_t - st.t) / dur) * 100);
      const { sh, cm } = countStateMeta(st.id);
      const el = document.createElement("div");
      el.className = `tl-seg${st.id === ui.activeStateId ? " active" : ""}${sh + cm > 0 ? " has-ann" : ""}`;
      el.style.left = `${left}%`;
      el.style.width = `${width}%`;
      el.style.background = PHASE_COLORS[st.phase] || "#38bdf8";
      segs.appendChild(el);
    }
    updatePlayhead();
  }

  function updatePlayhead() {
    const dur = Math.max(1, video.duration || store.meta.duration || 1);
    const cur = video.currentTime || 0;
    $("tlPlayhead").style.left = `${clamp((cur / dur) * 100, 0, 100)}%`;
    $("timecode").textContent = `${fmtTime(cur)} / ${fmtTime(dur)}`;
    $("commentTimeBadge").textContent = `@ ${fmtTime(cur)}`;
  }

  function renderComments() {
    const st = getActiveState();
    const items = ui.showAllComments
      ? store.comments
      : store.comments.filter((c) => st && c.stateId === st.id);
    $("cmtCount").textContent = String(store.comments.length);
    const list = $("commentList");
    list.innerHTML = "";

    if (!items.length) {
      list.innerHTML = `<div class="empty-hint">No comments ${ui.showAllComments ? "yet" : "on this state"}. Use the form above or Pin tool (C).</div>`;
      return;
    }

    for (const c of items) {
      const cst = store.states.find((s) => s.id === c.stateId);
      const el = document.createElement("div");
      el.className = `comment-item${c.pinShapeId && c.pinShapeId === ui.selectedShapeId ? " selected" : ""}`;
      el.innerHTML = `
        <div class="comment-head">
          <div class="comment-meta">
            <span class="badge badge-cmt">${escapeHtml(c.tag || "Note")}</span>
            <span>${cst ? (cst.turn === 0 ? "Pre" : `T${cst.turn}`) : ""}</span>
            <button class="icon-btn" data-jump="${c.t}" title="Seek to comment timestamp">@ ${fmtTime(c.t)}</button>
          </div>
          <div class="comment-actions">
            <button class="icon-btn danger" data-del="${c.id}" title="Delete comment">×</button>
          </div>
        </div>
        <div class="comment-text">${escapeHtml(c.text)}</div>
      `;
      el.querySelector("[data-jump]").onclick = () => {
        if (c.stateId) selectState(c.stateId, false);
        video.currentTime = c.t;
        if (c.pinShapeId) {
          ui.selectedShapeId = c.pinShapeId;
          renderCanvas();
          renderLayers();
        }
      };
      el.querySelector("[data-del]").onclick = () => {
        snapshotForUndo();
        store.comments = store.comments.filter((x) => x.id !== c.id);
        persist();
        renderAll();
      };
      list.appendChild(el);
    }
  }

  function renderLayers() {
    const st = getActiveState();
    const shapes = store.shapes.filter((s) => st && s.stateId === st.id);
    $("layerCount").textContent = String(shapes.length);
    $("btnDeleteSelectedShape").disabled = !ui.selectedShapeId;
    const list = $("layerList");
    list.innerHTML = "";

    if (!shapes.length) {
      list.innerHTML = `<div class="empty-hint">No drawings on this state. Pick Rect (R), Arrow (A), Pen (P), Highlight (H), Text (T), or Pin (C).</div>`;
      return;
    }

    for (const sh of shapes) {
      const el = document.createElement("div");
      el.className = `layer-item${sh.id === ui.selectedShapeId ? " selected" : ""}`;
      el.innerHTML = `
        <div class="layer-head">
          <div style="display:flex;align-items:center;gap:6px;min-width:0;">
            <span class="color-dot" style="background:${sh.color}"></span>
            <b style="text-transform:uppercase;font-size:11px;">${sh.type}${sh.pinNum ? ` #${sh.pinNum}` : ""}</b>
            <span style="font-family:var(--mono);font-size:10px;color:var(--text-2)">@ ${fmtTime(sh.t)}</span>
          </div>
          <div style="display:flex;gap:4px;">
            <button class="icon-btn" data-vis="${sh.id}">${sh.hidden ? "Show" : "Hide"}</button>
            <button class="icon-btn danger" data-del="${sh.id}">×</button>
          </div>
        </div>
        ${sh.text ? `<div style="font-size:11px;color:var(--text-1)">${escapeHtml(sh.text)}</div>` : ""}
      `;
      el.onclick = (e) => {
        if (e.target.closest("button")) return;
        ui.selectedShapeId = sh.id;
        video.currentTime = sh.t;
        renderCanvas();
        renderLayers();
      };
      el.querySelector("[data-vis]").onclick = () => {
        sh.hidden = !sh.hidden;
        persist();
        renderCanvas();
        renderLayers();
      };
      el.querySelector("[data-del]").onclick = () => {
        snapshotForUndo();
        store.shapes = store.shapes.filter((x) => x.id !== sh.id);
        if (ui.selectedShapeId === sh.id) ui.selectedShapeId = null;
        persist();
        renderAll();
      };
      list.appendChild(el);
    }
  }

  function renderInspector() {
    const st = getActiveState();
    if (!st) return;
    $("inspStateId").textContent = st.id;
    $("inspTitle").value = st.title || "";
    $("inspPhase").value = st.phase || "plan";
    $("inspUnit").value = st.unit || "Squad";
    $("inspStart").value = st.t;
    $("inspEnd").value = st.end_t;
    $("inspBanner").value = st.banner || "";
    $("inspTurnLabel").textContent = st.turn === 0 ? "Pre-Match" : `Turn ${st.turn}`;
    const tMeta = store.turns.find((t) => t.turn === st.turn);
    $("inspCombatLog").textContent = (tMeta && tMeta.combat_log) || "No combat log captured for this turn.";
  }

  function renderAll() {
    renderTurnStrip();
    renderStateList();
    renderActiveBar();
    renderTimeline();
    renderComments();
    renderLayers();
    renderInspector();
    renderCanvas();
  }

  function escapeHtml(s) {
    return String(s || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  // --- Exports (PNG, Markdown, JSON) ---
  function exportSnapshotPng() {
    const out = document.createElement("canvas");
    out.width = store.meta.width;
    out.height = store.meta.height;
    const octx = out.getContext("2d");
    octx.drawImage(video, 0, 0, out.width, out.height);
    for (const sh of getVisibleShapes()) {
      drawShape(octx, sh, out.width, out.height, false);
    }
    const st = getActiveState();
    const fname = `trion_${st ? st.id : "frame"}_${fmtTime(video.currentTime).replace(":", "m")}s.png`;
    try {
      const a = document.createElement("a");
      a.href = out.toDataURL("image/png");
      a.download = fname;
      a.click();
      showToast(`Saved ${fname}`);
    } catch (err) {
      // Fallback on file:// origin: export vector annotations overlay PNG or suggest local server
      const ov = document.createElement("canvas");
      ov.width = store.meta.width;
      ov.height = store.meta.height;
      const ovc = ov.getContext("2d");
      for (const sh of getVisibleShapes()) {
        drawShape(ovc, sh, ov.width, ov.height, false);
      }
      const a = document.createElement("a");
      a.href = ov.toDataURL("image/png");
      a.download = fname.replace(".png", "_overlay.png");
      a.click();
      showToast("Saved overlay PNG (serve via http:// for full video+overlay PNG)");
    }
  }

  function exportMarkdown() {
    const lines = [
      `# Trion Tactics — Match Review & Annotations`,
      ``,
      `- **Map:** ${store.meta.map}`,
      `- **Mode:** ${store.meta.mode}`,
      `- **Duration:** ${fmtTime(store.meta.duration)} (${store.states.length} separated states)`,
      `- **Comments:** ${store.comments.length} · **Drawings:** ${store.shapes.length}`,
      ``,
    ];
    for (const t of store.turns) {
      const tStates = store.states.filter((s) => s.turn === t.turn);
      const tHasNotes = tStates.some(
        (s) => store.comments.some((c) => c.stateId === s.id) || store.shapes.some((sh) => sh.stateId === s.id)
      );
      if (!tHasNotes) continue;
      lines.push(`## ${t.label} (${fmtTime(t.start_t)} – ${fmtTime(t.end_t)})`);
      lines.push(``);
      for (const st of tStates) {
        const cmts = store.comments.filter((c) => c.stateId === st.id);
        const shps = store.shapes.filter((sh) => sh.stateId === st.id);
        if (!cmts.length && !shps.length) continue;
        lines.push(`### [${fmtTime(st.t)}] ${st.title} (${PHASE_LABELS[st.phase] || st.phase} · ${st.unit || "Squad"})`);
        if (st.banner) lines.push(`> On-screen prompt: ${st.banner}`);
        for (const c of cmts) {
          lines.push(`- **[${c.tag}]** (@ ${fmtTime(c.t)}): ${c.text}`);
        }
        if (shps.length) {
          lines.push(`- *Canvas markings:* ${shps.map((x) => `${x.type}${x.text ? `("${x.text}")` : ""}`).join(", ")}`);
        }
        lines.push(``);
      }
    }
    if (lines.length <= 7) {
      lines.push(`*No annotated states yet — add comments or drawings and export again.*`);
    }
    downloadBlob(lines.join("\n"), "trion_match_review.md", "text/markdown");
    showToast("Exported trion_match_review.md");
  }

  function exportJson() {
    const payload = {
      exportedAt: new Date().toISOString(),
      meta: store.meta,
      turns: store.turns,
      states: store.states,
      shapes: store.shapes,
      comments: store.comments,
    };
    downloadBlob(JSON.stringify(payload, null, 2), "trion_match_annotations.json", "application/json");
    showToast("Exported trion_match_annotations.json");
  }

  function downloadBlob(text, filename, mime) {
    const blob = new Blob([text], { type: mime });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  // --- Wire Controls ---
  function setTool(tool) {
    ui.tool = tool;
    document.querySelectorAll("#toolGroup [data-tool]").forEach((b) => {
      b.classList.toggle("active", b.dataset.tool === tool);
    });
    updateCursor();
  }

  document.querySelectorAll("#toolGroup [data-tool]").forEach((btn) => {
    btn.onclick = () => setTool(btn.dataset.tool);
  });

  document.querySelectorAll("#swatchGroup .swatch").forEach((btn) => {
    btn.onclick = () => {
      ui.color = btn.dataset.color;
      document.querySelectorAll("#swatchGroup .swatch").forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      if (ui.selectedShapeId) {
        const sh = store.shapes.find((s) => s.id === ui.selectedShapeId);
        if (sh) {
          snapshotForUndo();
          sh.color = ui.color;
          persist();
          renderCanvas();
          renderLayers();
        }
      }
    };
  });

  $("strokeRange").oninput = (e) => {
    ui.strokeWidth = Number(e.target.value);
    $("strokeVal").textContent = `${ui.strokeWidth}px`;
  };

  $("btnUndo").onclick = () => {
    if (!ui.undoStack.length) return;
    ui.redoStack.push(JSON.stringify({ states: store.states, shapes: store.shapes, comments: store.comments }));
    const prev = JSON.parse(ui.undoStack.pop());
    store.states = prev.states;
    store.shapes = prev.shapes;
    store.comments = prev.comments;
    persist();
    renderAll();
    showToast("Undid change");
  };

  $("btnRedo").onclick = () => {
    if (!ui.redoStack.length) return;
    ui.undoStack.push(JSON.stringify({ states: store.states, shapes: store.shapes, comments: store.comments }));
    const next = JSON.parse(ui.redoStack.pop());
    store.states = next.states;
    store.shapes = next.shapes;
    store.comments = next.comments;
    persist();
    renderAll();
    showToast("Redid change");
  };

  $("btnClearState").onclick = () => {
    const st = getActiveState();
    if (!st) return;
    const count = store.shapes.filter((s) => s.stateId === st.id).length;
    if (!count) return;
    snapshotForUndo();
    store.shapes = store.shapes.filter((s) => s.stateId !== st.id);
    ui.selectedShapeId = null;
    persist();
    renderAll();
    showToast(`Cleared ${count} drawing(s)`);
  };

  $("btnSnapPng").onclick = exportSnapshotPng;
  $("btnExportMd").onclick = exportMarkdown;
  $("btnExportJson").onclick = exportJson;
  $("btnImportJson").onclick = () => $("importFile").click();
  $("importFile").onchange = (e) => {
    const file = e.target.files[0];
    if (!file) return;
    const r = new FileReader();
    r.onload = () => {
      try {
        const data = JSON.parse(r.result);
        snapshotForUndo();
        if (Array.isArray(data.states)) store.states = data.states;
        if (Array.isArray(data.shapes)) store.shapes = data.shapes;
        if (Array.isArray(data.comments)) store.comments = data.comments;
        persist();
        renderAll();
        showToast(`Imported ${store.shapes.length} shapes & ${store.comments.length} comments`);
      } catch (err) {
        showToast("Invalid JSON file");
      }
    };
    r.readAsText(file);
    e.target.value = "";
  };

  // Phase filters & Search
  document.querySelectorAll("#phaseFilters .chip").forEach((ch) => {
    ch.onclick = () => {
      ui.filterPhase = ch.dataset.phase;
      document.querySelectorAll("#phaseFilters .chip").forEach((x) => x.classList.remove("active"));
      ch.classList.add("active");
      renderStateList();
    };
  });
  $("stateSearch").oninput = (e) => { ui.search = e.target.value; renderStateList(); };
  $("btnCollapseAll").onclick = () => {
    const anyOpen = store.turns.some((t) => !store.collapsedTurns[t.turn]);
    for (const t of store.turns) store.collapsedTurns[t.turn] = anyOpen;
    renderStateList();
  };

  // Split / Add custom state at current playhead
  $("btnAddState").onclick = () => {
    const t = round2(video.currentTime);
    const cur = findStateAtTime(t) || getActiveState();
    snapshotForUndo();
    const newSt = {
      id: uid("st"),
      t,
      end_t: cur ? Math.max(t + 1.0, cur.end_t) : t + 3.0,
      turn: cur ? cur.turn : 1,
      phase: "custom",
      unit: cur ? cur.unit : "Squad",
      title: `Custom State @ ${fmtTime(t)}`,
      banner: "",
    };
    store.states.push(newSt);
    store.states.sort((a, b) => a.t - b.t);
    for (let i = 0; i < store.states.length - 1; i++) {
      store.states[i].end_t = store.states[i + 1].t;
    }
    ui.activeStateId = newSt.id;
    persist();
    renderAll();
    showToast(`Added state at ${fmtTime(t)}`);
  };

  // Active Bar & Navigation
  $("overlayScope").onchange = (e) => { ui.overlayScope = e.target.value; renderCanvas(); };
  $("btnPrevState").onclick = () => stepState(-1);
  $("btnNextState").onclick = () => stepState(1);

  // Zoom controls
  $("btnZoomIn").onclick = () => setZoom(ui.zoom + 0.25);
  $("btnZoomOut").onclick = () => setZoom(ui.zoom - 0.25);
  $("btnZoomFit").onclick = () => setZoom(1.0);
  viewportWrap.addEventListener("wheel", (e) => {
    if (e.ctrlKey || e.metaKey) {
      e.preventDefault();
      setZoom(ui.zoom + (e.deltaY < 0 ? 0.15 : -0.15));
    }
  }, { passive: false });

  // Inline text editor
  $("inlineOk").onclick = () => closeInlineEditor(true);
  $("inlineCancel").onclick = () => closeInlineEditor(false);
  $("inlineInput").addEventListener("keydown", (e) => {
    if (e.key === "Enter") { e.preventDefault(); closeInlineEditor(true); }
    if (e.key === "Escape") { e.preventDefault(); closeInlineEditor(false); }
  });

  // Transport controls
  function togglePlay() {
    if (video.paused) video.play();
    else video.pause();
  }
  $("btnPlay").onclick = togglePlay;
  $("btnStepBack").onclick = () => { video.pause(); video.currentTime = Math.max(0, video.currentTime - 1 / store.meta.fps); };
  $("btnStepFwd").onclick = () => { video.pause(); video.currentTime = Math.min(video.duration || 999, video.currentTime + 1 / store.meta.fps); };
  $("btnBack1s").onclick = () => { video.currentTime = Math.max(0, video.currentTime - 1.0); };
  $("btnFwd1s").onclick = () => { video.currentTime = Math.min(video.duration || 999, video.currentTime + 1.0); };
  $("speedSelect").onchange = (e) => { video.playbackRate = Number(e.target.value); };
  $("btnMute").onclick = () => {
    video.muted = !video.muted;
    $("btnMute").textContent = video.muted ? "Muted" : "Audio On";
    $("btnMute").classList.toggle("active", video.muted);
  };
  $("btnLoopState").onclick = () => {
    ui.loopState = !ui.loopState;
    $("btnLoopState").classList.toggle("active", ui.loopState);
  };

  // Timeline scrub
  const tlTrack = $("timelineTrack");
  const tlTip = $("tlHoverTip");
  let scrubbing = false;
  function scrubAt(ev) {
    const r = tlTrack.getBoundingClientRect();
    const frac = clamp((ev.clientX - r.left) / r.width, 0, 1);
    const dur = video.duration || store.meta.duration || 1;
    const t = frac * dur;
    video.currentTime = t;
    const st = findStateAtTime(t);
    if (st && st.id !== ui.activeStateId) {
      ui.activeStateId = st.id;
      renderAll();
    } else {
      updatePlayhead();
    }
  }
  tlTrack.addEventListener("pointerdown", (e) => { scrubbing = true; tlTrack.setPointerCapture(e.pointerId); scrubAt(e); });
  tlTrack.addEventListener("pointermove", (e) => {
    const r = tlTrack.getBoundingClientRect();
    const frac = clamp((e.clientX - r.left) / r.width, 0, 1);
    const dur = video.duration || store.meta.duration || 1;
    const t = frac * dur;
    const st = findStateAtTime(t);
    tlTip.style.display = "block";
    tlTip.style.left = `${frac * 100}%`;
    tlTip.textContent = `${fmtTime(t)}${st ? ` · T${st.turn} ${st.title}` : ""}`;
    if (scrubbing) scrubAt(e);
  });
  tlTrack.addEventListener("pointerup", () => { scrubbing = false; });
  tlTrack.addEventListener("pointerleave", () => { tlTip.style.display = "none"; });

  // Video events
  video.addEventListener("play", () => { $("btnPlay").textContent = "❚❚ Pause"; });
  video.addEventListener("pause", () => { $("btnPlay").textContent = "▶ Play"; });
  video.addEventListener("timeupdate", () => {
    const st = getActiveState();
    if (ui.loopState && st && video.currentTime >= st.end_t - 0.05) {
      video.currentTime = st.t;
    } else {
      const cur = findStateAtTime(video.currentTime);
      if (cur && cur.id !== ui.activeStateId && !ui.loopState) {
        ui.activeStateId = cur.id;
        renderActiveBar();
        renderComments();
        renderLayers();
        renderInspector();
        renderTimeline();
        document.querySelectorAll(".state-item.active").forEach((x) => x.classList.remove("active"));
        const row = document.querySelector(`.state-item[data-id="${cur.id}"]`);
        if (row) {
          row.classList.add("active");
          row.scrollIntoView({ block: "nearest" });
        }
        renderCanvas();
      }
    }
    updatePlayhead();
    if (ui.overlayScope === "time") renderCanvas();
  });
  video.addEventListener("loadedmetadata", () => {
    if (video.videoWidth && video.videoHeight) {
      store.meta.width = video.videoWidth;
      store.meta.height = video.videoHeight;
    }
    if (Number.isFinite(video.duration)) store.meta.duration = video.duration;
    layoutStage();
    renderTimeline();
  });

  // Right sidebar tabs
  document.querySelectorAll(".tab-btn").forEach((btn) => {
    btn.onclick = () => {
      document.querySelectorAll(".tab-btn").forEach((b) => b.classList.remove("active"));
      document.querySelectorAll(".right-pane").forEach((p) => p.classList.remove("active"));
      btn.classList.add("active");
      $(`pane-${btn.dataset.tab}`).classList.add("active");
    };
  });

  // Comments controls
  document.querySelectorAll("#commentTagRow .tag-pill").forEach((p) => {
    p.onclick = () => {
      ui.commentTag = p.dataset.tag;
      document.querySelectorAll("#commentTagRow .tag-pill").forEach((x) => x.classList.remove("active"));
      p.classList.add("active");
    };
  });

  function submitComment() {
    const txt = $("commentInput").value.trim();
    const st = getActiveState();
    if (!txt || !st) return;
    snapshotForUndo();
    store.comments.push({
      id: uid("cmt"),
      stateId: st.id,
      turn: st.turn,
      t: round2(video.currentTime),
      tag: ui.commentTag,
      text: txt,
      createdAt: new Date().toISOString(),
    });
    $("commentInput").value = "";
    persist();
    renderAll();
  }
  $("btnAddComment").onclick = submitComment;
  $("commentInput").addEventListener("keydown", (e) => {
    if ((e.metaKey || e.ctrlKey) && e.key === "Enter") { e.preventDefault(); submitComment(); }
  });
  $("chkAllComments").onchange = (e) => { ui.showAllComments = e.target.checked; renderComments(); };

  $("btnDeleteSelectedShape").onclick = () => {
    if (!ui.selectedShapeId) return;
    snapshotForUndo();
    store.shapes = store.shapes.filter((s) => s.id !== ui.selectedShapeId);
    ui.selectedShapeId = null;
    persist();
    renderAll();
  };

  // Inspector edits
  function bindInspectorEdit(elId, fn) {
    $(elId).onchange = () => {
      const st = getActiveState();
      if (!st) return;
      snapshotForUndo();
      fn(st, $(elId).value);
      persist();
      renderAll();
    };
  }
  bindInspectorEdit("inspTitle", (st, v) => { st.title = v.trim() || st.title; });
  bindInspectorEdit("inspPhase", (st, v) => { st.phase = v; });
  bindInspectorEdit("inspUnit", (st, v) => { st.unit = v; });
  bindInspectorEdit("inspStart", (st, v) => { st.t = Math.max(0, Number(v) || 0); });
  bindInspectorEdit("inspEnd", (st, v) => { st.end_t = Math.max(st.t + 0.1, Number(v) || st.t + 1); });
  bindInspectorEdit("inspBanner", (st, v) => { st.banner = v; });

  $("btnSetStartNow").onclick = () => {
    const st = getActiveState();
    if (!st) return;
    snapshotForUndo();
    st.t = round2(video.currentTime);
    if (st.end_t <= st.t) st.end_t = st.t + 1.0;
    persist();
    renderAll();
  };

  $("btnDeleteState").onclick = () => {
    const st = getActiveState();
    if (!st || store.states.length <= 1) return;
    snapshotForUndo();
    const idx = store.states.findIndex((s) => s.id === st.id);
    store.states.splice(idx, 1);
    ui.activeStateId = store.states[Math.max(0, idx - 1)].id;
    persist();
    renderAll();
    showToast("Deleted state");
  };

  // Keyboard shortcuts
  window.addEventListener("keydown", (e) => {
    const tag = (e.target.tagName || "").toLowerCase();
    const typing = tag === "input" || tag === "textarea" || tag === "select";

    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "z") {
      if (typing) return;
      e.preventDefault();
      if (e.shiftKey) $("btnRedo").click();
      else $("btnUndo").click();
      return;
    }
    if (typing) return;

    const k = e.key.toLowerCase();
    if (e.code === "Space") { e.preventDefault(); togglePlay(); }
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
    else if (k === "l") $("btnLoopState").click();
    else if (k === "m") $("btnMute").click();
    else if (k === ",") $("btnStepBack").click();
    else if (k === ".") $("btnStepFwd").click();
    else if (e.key === "ArrowLeft") { e.preventDefault(); $("btnBack1s").click(); }
    else if (e.key === "ArrowRight") { e.preventDefault(); $("btnFwd1s").click(); }
    else if (k === "=" || k === "+") setZoom(ui.zoom + 0.25);
    else if (k === "-") setZoom(ui.zoom - 0.25);
    else if (k === "0") setZoom(1.0);
    else if ((e.key === "Backspace" || e.key === "Delete") && ui.selectedShapeId) {
      e.preventDefault();
      $("btnDeleteSelectedShape").click();
    }
  });

  window.addEventListener("resize", layoutStage);

  // --- Boot ---
  async function boot() {
    let data = window.MATCH_STATES || null;
    if (!data) {
      try {
        const res = await fetch("match_states.json");
        data = await res.json();
      } catch (err) {
        data = {
          width: 852, height: 480, fps: 30, duration: 597.5,
          map: "Tokyo", mode: "Practice vs AI", turns: [],
          states: [{ id: "st_001", t: 0, end_t: 597.5, turn: 1, phase: "plan", unit: "Squad", title: "Full Match", banner: "" }],
        };
      }
    }
    restoreSaved(data);
    $("matchMeta").textContent = `Akihabara · ${store.turns.length - 1}T · ${store.states.length} states`;
    updateCursor();
    layoutStage();
    renderAll();
  }

  boot();
})();
