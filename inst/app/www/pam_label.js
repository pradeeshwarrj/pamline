/* pam_label_app(): small browser helpers. Plain JavaScript, no libraries.
 *
 * What it does (everything else happens in R):
 *   - mouse wheel on the spectrogram: pan or zoom, sent as input$spec_wheel
 *   - keyboard shortcuts, sent as input$key (ignored while typing)
 *   - in Select mode: move and resize boxes by dragging, sent as
 *     input$box_drag, and click a box, sent as input$box_click
 *   - the two scroll bars (input$t_scroll, input$f_scroll)
 *
 * The server tells this script where the boxes are (pamlab_state), how the plot
 * maps data to pixels (pamlab_geom, taken from Shiny's hover input) and which
 * part of the recording is shown (pamlab_view).
 */
(function () {
  'use strict';

  var st = { mode: 'draw', boxes: [], sel: [], geom: null, dragging: null, scrollBusy: false };
  var EDGE = 6;      // pixels around a box edge that count as the edge
  var MOVED = 3;     // pixels of movement before a press becomes a drag

  function arr(x) { return x === undefined || x === null ? [] : [].concat(x); }
  function send(name, value) {
    if (window.Shiny && Shiny.setInputValue) Shiny.setInputValue(name, value, { priority: 'event' });
  }
  function holder() { return document.getElementById('spec'); }
  function image() { var h = holder(); return h ? h.querySelector('img') : null; }

  // ---- geometry: data <-> pixels of the plot image -------------------------------------
  function panel() {
    var g = st.geom;
    var img = image();
    if (!g || !img) return null;
    var rx = (g.img_css_ratio && g.img_css_ratio.x) || 1;
    var ry = (g.img_css_ratio && g.img_css_ratio.y) || 1;
    return {
      left: g.range.left / rx, right: g.range.right / rx,
      top: g.range.top / ry, bottom: g.range.bottom / ry,
      x0: g.domain.left, x1: g.domain.right, y0: g.domain.bottom, y1: g.domain.top
    };
  }
  function toPx(p, t, f) {
    return {
      x: p.left + (t - p.x0) / (p.x1 - p.x0) * (p.right - p.left),
      y: p.top + (p.y1 - f) / (p.y1 - p.y0) * (p.bottom - p.top)
    };
  }
  function toData(p, x, y) {
    return {
      t: p.x0 + (x - p.left) / (p.right - p.left) * (p.x1 - p.x0),
      f: p.y1 - (y - p.top) / (p.bottom - p.top) * (p.y1 - p.y0)
    };
  }
  function mouse(e) {
    var r = image().getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }
  function hiOf(b, p) { return (b.hi === null || b.hi < 0) ? p.y1 : b.hi; }
  function loOf(b, p) { return (b.lo === null || b.lo < 0) ? p.y0 : b.lo; }
  function boxList() {
    var b = st.boxes, out = [], ids = arr(b.id), s = arr(b.s), e = arr(b.e), lo = arr(b.lo), hi = arr(b.hi);
    for (var i = 0; i < ids.length; i++) {
      out.push({ id: ids[i], s: s[i], e: e[i], lo: lo[i], hi: hi[i] });
    }
    return out;
  }

  // ---- which box and which part is under the mouse -------------------------------------
  function hit(p, m) {
    var list = boxList(), best = null, bestArea = Infinity, sel = arr(st.sel);
    for (var i = 0; i < list.length; i++) {
      var b = list[i];
      var a = toPx(p, b.s, hiOf(b, p));
      var c = toPx(p, b.e, loOf(b, p));
      var left = a.x, right = c.x, top = a.y, bottom = c.y;
      if (m.x < left - EDGE || m.x > right + EDGE || m.y < top - EDGE || m.y > bottom + EDGE) continue;
      var area = (right - left) * (bottom - top);
      var sticky = sel.indexOf(b.id) >= 0;     // a selected box wins when boxes overlap
      if (sticky) area = area / 1000;
      if (area < bestArea) {
        bestArea = area;
        var nearL = Math.abs(m.x - left) <= EDGE, nearR = Math.abs(m.x - right) <= EDGE;
        var nearT = Math.abs(m.y - top) <= EDGE, nearB = Math.abs(m.y - bottom) <= EDGE;
        best = { box: b, l: nearL, r: nearR, t: nearT, b: nearB,
                 inside: m.x >= left && m.x <= right && m.y >= top && m.y <= bottom };
      }
    }
    return best;
  }
  function cursorFor(h) {
    if (!h) return '';
    var ew = h.l || h.r, ns = h.t || h.b;
    if (ew && ns) return (h.l === h.t) ? 'nwse-resize' : 'nesw-resize';
    if (ew) return 'ew-resize';
    if (ns) return 'ns-resize';
    return 'move';
  }

  // ---- overlay canvas for the live outline -----------------------------------------------
  function canvas() {
    var h = holder(), img = image();
    if (!h || !img) return null;
    var c = document.getElementById('spec_overlay');
    if (!c) {
      c = document.createElement('canvas');
      c.id = 'spec_overlay';
      c.style.cssText = 'position:absolute;pointer-events:none;left:0;top:0;';
      h.style.position = 'relative';
      h.appendChild(c);
    }
    var r = img.getBoundingClientRect(), hr = h.getBoundingClientRect();
    c.style.left = (r.left - hr.left) + 'px';
    c.style.top = (r.top - hr.top) + 'px';
    c.width = img.clientWidth;
    c.height = img.clientHeight;
    return c;
  }
  function outline(rect) {
    var c = canvas();
    if (!c) return;
    var g = c.getContext('2d');
    g.clearRect(0, 0, c.width, c.height);
    if (!rect) return;
    g.strokeStyle = '#ffffff';
    g.setLineDash([5, 3]);
    g.lineWidth = 2;
    g.strokeRect(rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top);
  }

  // ---- dragging boxes ----------------------------------------------------------------------
  function onDown(e) {
    send('mods', { shift: e.shiftKey, ctrl: e.ctrlKey || e.metaKey, t: Date.now() });
    if (st.mode !== 'select' || e.button !== 0 || !image()) return;
    var p = panel();
    if (!p) return;
    var m = mouse(e), h = hit(p, m);
    if (!h) return;
    e.stopPropagation();           // keep Shiny's own brush from starting
    e.preventDefault();
    var b = h.box;
    var kind = (h.l || h.r || h.t || h.b) ? 'resize' : 'move';
    st.dragging = { kind: kind, h: h, start: m, orig: b, p: p, moved: false,
                    shift: e.shiftKey, ctrl: e.ctrlKey || e.metaKey, cur: null };
    document.addEventListener('mousemove', onDrag, true);
    document.addEventListener('mouseup', onUp, true);
  }
  function newExtent(d, m) {
    var p = d.p, b = d.orig, h = d.h;
    var dx = m.x - d.start.x, dy = m.y - d.start.y;
    var a = toPx(p, b.s, hiOf(b, p));
    var c = toPx(p, b.e, loOf(b, p));
    var l = a.x, r = c.x, t = a.y, bt = c.y;
    if (d.kind === 'move') { l += dx; r += dx; t += dy; bt += dy; }
    else {
      if (h.l) l += dx;
      if (h.r) r += dx;
      if (h.t) t += dy;
      if (h.b) bt += dy;
    }
    return { left: Math.min(l, r), right: Math.max(l, r), top: Math.min(t, bt), bottom: Math.max(t, bt) };
  }
  function onDrag(e) {
    var d = st.dragging;
    if (!d) return;
    var m = mouse(e);
    if (Math.abs(m.x - d.start.x) + Math.abs(m.y - d.start.y) >= MOVED) d.moved = true;
    if (!d.moved) return;
    d.cur = newExtent(d, m);
    outline(d.cur);
  }
  function onUp(e) {
    document.removeEventListener('mousemove', onDrag, true);
    document.removeEventListener('mouseup', onUp, true);
    var d = st.dragging;
    st.dragging = null;
    outline(null);
    if (!d) return;
    var mods = { shift: e.shiftKey || d.shift, ctrl: e.ctrlKey || e.metaKey || d.ctrl };
    if (!d.moved) {
      send('box_click', { id: d.orig.id, shift: mods.shift, ctrl: mods.ctrl, t: Date.now() });
      return;
    }
    var rc = d.cur || newExtent(d, mouse(e));
    var tl = toData(d.p, rc.left, rc.top), br = toData(d.p, rc.right, rc.bottom);
    send('box_drag', { kind: d.kind, id: d.orig.id, start: tl.t, end: br.t, low: br.f, high: tl.f,
                       t: Date.now() });
  }
  function onMove(e) {
    var img = image();
    if (!img || st.dragging) return;
    if (st.mode !== 'select') { img.style.cursor = ''; return; }
    var p = panel();
    img.style.cursor = p ? cursorFor(hit(p, mouse(e))) : '';
  }

  // ---- mouse wheel ----------------------------------------------------------------------------
  var wheel = { dy: 0, kind: null, timer: null, anchor: null };
  function flushWheel() {
    if (wheel.kind && wheel.dy !== 0) {
      send('spec_wheel', { kind: wheel.kind, dy: wheel.dy, anchor_t: wheel.anchor ? wheel.anchor.t : null,
                           anchor_f: wheel.anchor ? wheel.anchor.f : null, t: Date.now() });
    }
    wheel.dy = 0; wheel.kind = null; wheel.timer = null;
  }
  function onWheel(e) {
    e.preventDefault();
    var kind = e.altKey ? (e.shiftKey ? 'pan_f' : 'zoom_f') : (e.ctrlKey || e.metaKey ? 'zoom_t' : 'pan_t');
    if (wheel.kind && wheel.kind !== kind) flushWheel();
    wheel.kind = kind;
    wheel.dy += e.deltaY !== 0 ? e.deltaY : e.deltaX;
    var p = panel();
    wheel.anchor = (p && image()) ? toData(p, mouse(e).x, mouse(e).y) : null;
    if (!wheel.timer) wheel.timer = setTimeout(flushWheel, 80);
  }

  // ---- keyboard ----------------------------------------------------------------------------------
  var KEYS = ['d', 's', 'z', ' ', 'p', 'Delete', 'Backspace', 'Escape', 'ArrowLeft', 'ArrowRight',
              '+', '=', '-', '_', 'Enter', 'n', 'b'];
  function typing(t) {
    if (!t) return false;
    var tag = (t.tagName || '').toLowerCase();
    return tag === 'input' || tag === 'textarea' || tag === 'select' || t.isContentEditable;
  }
  function onKey(e) {
    if (typing(e.target)) return;
    var ctrl = e.ctrlKey || e.metaKey, k = e.key;
    var lower = k.length === 1 ? k.toLowerCase() : k;
    var handled = (ctrl && (lower === 'z' || lower === 'y' || lower === 'a')) ||
                  (!ctrl && !e.altKey && KEYS.indexOf(lower) >= 0);
    if (!handled) return;
    if (lower === ' ') {
      var au = document.getElementById('lab_audio');
      if (au && !au.paused) { au.pause(); e.preventDefault(); return; }
    }
    e.preventDefault();
    send('key', { key: lower, ctrl: ctrl, shift: e.shiftKey, alt: e.altKey, t: Date.now() });
  }

  // ---- scroll bars -----------------------------------------------------------------------------
  function bindScroll(id, input) {
    var el = document.getElementById(id), timer = null;
    if (!el) return;
    el.addEventListener('input', function () {
      st.scrollBusy = true;
      if (timer) clearTimeout(timer);
      timer = setTimeout(function () {
        send(input, { frac: Number(el.value) / 1000, t: Date.now() });
        st.scrollBusy = false;
      }, 120);
    });
  }
  function setScroll(id, frac) {
    var el = document.getElementById(id);
    if (el && !st.scrollBusy) el.value = Math.round(frac * 1000);
  }

  // ---- playback -------------------------------------------------------------------------------------
  // One audio element for the whole app: a new play stops the old one. The address gets a
  // changing ending so the browser never plays an earlier file from its cache.
  function playAudio(m) {
    var au = document.getElementById('lab_audio');
    if (!au) return;
    au.pause();
    au.src = m.src + '?t=' + Date.now();
    au.load();
    var p = au.play();
    if (p && p.catch) p.catch(function () { au.controls = true; });   // blocked: the user can press play
  }

  // ---- keep the selected table row in view ---------------------------------------------------------
  function scrollToRow(m) {
    [150, 500].forEach(function (ms) {
      setTimeout(function () {
        var row = document.querySelector('.lab-tbl tr[data-id="' + m.id + '"]');
        if (row && row.scrollIntoView) row.scrollIntoView({ block: 'nearest' });
      }, ms);
    });
  }

  // ---- start ---------------------------------------------------------------------------------------
  function install() {
    if (!window.Shiny || !Shiny.addCustomMessageHandler) { return setTimeout(install, 100); }
    Shiny.addCustomMessageHandler('pamlab_state', function (m) {
      st.mode = m.mode; st.boxes = m.boxes || {}; st.sel = m.sel || [];
      var img = image();
      if (img && st.mode !== 'select') img.style.cursor = '';
    });
    Shiny.addCustomMessageHandler('pamlab_geom', function (m) { st.geom = m; });
    Shiny.addCustomMessageHandler('pamlab_play', playAudio);
    Shiny.addCustomMessageHandler('pamlab_scroll_row', scrollToRow);
    Shiny.addCustomMessageHandler('pamlab_view', function (m) {
      setScroll('t_scroll', m.t_frac);
      setScroll('f_scroll', m.f_frac);
    });
    var h = holder();
    if (!h) return setTimeout(install, 100);
    h.addEventListener('mousedown', onDown, true);
    h.addEventListener('mousemove', onMove, false);
    h.addEventListener('wheel', onWheel, { passive: false });
    document.addEventListener('keydown', onKey);
    bindScroll('t_scroll', 't_scroll');
    bindScroll('f_scroll', 'f_scroll');
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', install);
  else install();
})();
