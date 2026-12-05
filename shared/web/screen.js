// The standard screen's behaviour and its report to the host (electron: preload.js; webview2: Program.cs; tauri: main.rs).
// The page never writes the state file: it sends { state, rects, dpr } whenever it changed, with rects as
// [x, y, w, h] in physical px relative to the viewport, already rounded edge by edge (PROTOCOL.md "Duties"); the host
// only adds the client area's screen origin (the page fills the client area) and writes the file. devicePixelRatio
// includes the page zoom, so CSS px * dpr is physical px.
(() => {
  'use strict';
  // Bridge: Electron's preload exposes window.winopHost; Tauri (app.withGlobalTauri) window.__TAURI__, tested before
  // chrome.webview, which its WebView2 has too; WebView2 provides window.chrome.webview
  const post = window.winopHost ? m => window.winopHost.report(m)
    : window.__TAURI__ ? m => window.__TAURI__.core.invoke('report', { m })
    : window.chrome && window.chrome.webview ? m => window.chrome.webview.postMessage(m)
    : () => {};

  const names = ['singleLine', 'multiLine', 'incrementButton', 'counterLabel', 'itemList', 'slider'];
  const el = Object.fromEntries(names.map(n => [n, document.getElementById(n)]));
  const items = 200;
  const thumbW = 11, thumbH = 21; // style.css
  let count = 0;

  const options = document.createDocumentFragment();
  for (let i = 1; i <= items; i++) options.appendChild(new Option(`Item ${String(i).padStart(3, '0')}`));
  el.itemList.appendChild(options);
  el.incrementButton.addEventListener('click', () => { el.counterLabel.textContent = `Count: ${++count}`; report(); });

  // CSS px [x, y, w, h] -> physical px, edge by edge; round half away from zero (Math.round rounds -0.5 up)
  const round = v => Math.sign(v) * Math.round(Math.abs(v)) || 0;
  const px = (x, y, w, h) => {
    const k = window.devicePixelRatio;
    const l = round(x * k), t = round(y * k);
    return [l, t, round((x + w) * k) - l, round((y + h) * k) - t];
  };
  let last = '';
  function report() {
    const rects = Object.fromEntries(names.map(n => {
      const r = el[n].getBoundingClientRect();
      return [n, px(r.left, r.top, r.width, r.height)];
    }));
    const s = el.slider.getBoundingClientRect(), v = Number(el.slider.value);
    const cx = s.left + thumbW / 2 + (s.width - thumbW) * v / 100, cy = s.top + s.height / 2;
    rects.sliderThumb = px(cx - thumbW / 2, cy - thumbH / 2, thumbW, thumbH);
    const a = document.activeElement;
    const list = el.itemList;
    const m = {
      state: {
        singleLine: el.singleLine.value,
        multiLine: el.multiLine.value.replace(/\r\n?/g, '\n'),
        counter: count,
        listTop: list.scrollHeight > 0 ? Math.floor(list.scrollTop / (list.scrollHeight / items) + 0.01) : 0,
        slider: v,
        // like the native targets: nothing is focused while the window is inactive
        focused: document.hasFocus() && a && names.includes(a.id) ? a.id : '',
      },
      rects,
      dpr: window.devicePixelRatio,
    };
    const json = JSON.stringify(m);
    if (json === last) return;
    last = json;
    post(m);
  }

  for (const e of ['input', 'change', 'focusin', 'focusout', 'keyup', 'mouseup']) document.addEventListener(e, report, true);
  el.itemList.addEventListener('scroll', report);
  window.addEventListener('resize', report);
  window.addEventListener('focus', report);
  window.addEventListener('blur', report);
  setInterval(report, 100);
  report();
})();
