const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('heidariDesktop', {
  isDesktop: true,
  version: ipcRenderer.sendSync('heidari:app-version'),
  platform: process.platform,
  arch: process.arch,
  print: () => ipcRenderer.send('heidari:print'),
  reconnect: () => ipcRenderer.send('heidari:reload-console'),
  checkForUpdates: () => ipcRenderer.send('heidari:update-check'),
  startUpdate: () => ipcRenderer.send('heidari:update-start'),
  cancelUpdate: () => ipcRenderer.send('heidari:update-cancel')
});

/* کارت بروزرسانی درون‌برنامه‌ای دسکتاپ با نوار درصد زنده (۰٪ تا ۱۰۰٪) */
(function () {
  const FA = (n) => String(n).replace(/\d/g, (d) => '۰۱۲۳۴۵۶۷۸۹'[d]);
  const MB = (b) => FA((b / (1024 * 1024)).toFixed(1));
  let box = null;
  let toastTimer = null;

  function ensureStyle() {
    if (document.getElementById('hz-desk-upd-css')) return;
    const s = document.createElement('style');
    s.id = 'hz-desk-upd-css';
    s.textContent =
      '#hz-desk-upd{position:fixed;left:22px;bottom:22px;z-index:2147483647;width:380px;max-width:calc(100vw - 32px);direction:rtl;font-family:Vazirmatn,Estedad,Tahoma,sans-serif;background:#FFFFFF;color:#14231C;border-radius:20px;border:1px solid rgba(27,77,62,.16);box-shadow:0 20px 48px rgba(15,34,25,.22),0 2px 8px rgba(15,34,25,.08);padding:18px;display:grid;gap:12px;animation:hzUpdIn .35s cubic-bezier(.16,1,.3,1)}' +
      '@keyframes hzUpdIn{from{opacity:0;transform:translateY(16px)}to{opacity:1;transform:none}}' +
      '#hz-desk-upd .u-hd{display:flex;justify-content:space-between;align-items:flex-start;gap:10px}' +
      '#hz-desk-upd .u-hd b{display:block;font-size:15px;font-weight:800;line-height:1.45}' +
      '#hz-desk-upd .u-ver{display:inline-block;margin-inline-start:6px;padding:2px 8px;border-radius:999px;background:#E6F0EC;color:#1B4D3E;font-size:11.5px;font-weight:800}' +
      '#hz-desk-upd .u-sub{margin:4px 0 0;font-size:12.5px;color:#516359;line-height:1.65}' +
      '#hz-desk-upd .u-x{width:30px;height:30px;border:0;border-radius:999px;background:#F2F6F4;color:#4A5D52;font-size:16px;cursor:pointer;flex:none;display:grid;place-items:center}' +
      '#hz-desk-upd .u-prog{display:none;gap:6px}' +
      '#hz-desk-upd .u-prog.on{display:grid}' +
      '#hz-desk-upd .u-bar{height:10px;border-radius:999px;background:#E6EFEA;overflow:hidden}' +
      '#hz-desk-upd .u-fill{height:100%;width:0%;border-radius:999px;background:linear-gradient(90deg,#1B4D3E,#2E7D5B);transition:width .18s linear}' +
      '#hz-desk-upd .u-meta{display:flex;justify-content:space-between;font-size:12px;font-weight:700;color:#1B4D3E}' +
      '#hz-desk-upd .u-acts{display:flex;gap:8px}' +
      '#hz-desk-upd .u-go{flex:1;min-height:42px;border:0;border-radius:12px;background:#1B4D3E;color:#fff;font:700 13.5px inherit;cursor:pointer;padding:0 14px}' +
      '#hz-desk-upd .u-go:disabled{opacity:.65;cursor:default}' +
      '#hz-desk-upd .u-no{min-height:42px;border:0;border-radius:12px;background:#F2F6F4;color:#4A5D52;font:600 13px inherit;cursor:pointer;padding:0 14px}';
    (document.head || document.documentElement).appendChild(s);
  }

  function showCard(info) {
    if (!document.body) {
      window.addEventListener('DOMContentLoaded', () => showCard(info), { once: true });
      return;
    }
    ensureStyle();
    if (box) box.remove();
    box = document.createElement('div');
    box.id = 'hz-desk-upd';
    box.setAttribute('role', 'dialog');
    box.innerHTML =
      '<div class="u-hd"><div><b>نسخه جدید پنل مطب آماده است<span class="u-ver" dir="ltr">v' + info.version + '</span></b>' +
      '<p class="u-sub" id="hz-u-msg">نسخه فعلی ' + FA(info.current) + ' ← نسخه جدید ' + FA(info.version) + '. برای دانلود و نصب داخل برنامه روی دکمه زیر بزنید.</p></div>' +
      '<button type="button" class="u-x" id="hz-u-x" aria-label="بستن">×</button></div>' +
      '<div class="u-prog" id="hz-u-prog"><div class="u-meta"><span id="hz-u-pct">۰٪</span><span id="hz-u-mb">در حال اتصال…</span></div><div class="u-bar"><div class="u-fill" id="hz-u-fill"></div></div></div>' +
      '<div class="u-acts"><button type="button" class="u-go" id="hz-u-go">دانلود و نصب خودکار</button><button type="button" class="u-no" id="hz-u-no">بعداً</button></div>';
    document.body.appendChild(box);

    const close = () => {
      if (box) { box.remove(); box = null; }
    };
    box.querySelector('#hz-u-x').onclick = () => { ipcRenderer.send('heidari:update-cancel'); close(); };
    box.querySelector('#hz-u-no').onclick = () => { ipcRenderer.send('heidari:update-cancel'); close(); };
    box.querySelector('#hz-u-go').onclick = () => {
      const go = box.querySelector('#hz-u-go');
      const no = box.querySelector('#hz-u-no');
      const prog = box.querySelector('#hz-u-prog');
      go.disabled = true;
      go.textContent = 'در حال دانلود…';
      no.textContent = 'لغو دانلود';
      prog.classList.add('on');
      ipcRenderer.send('heidari:update-start');
    };
  }

  function showNotice(text) {
    if (!document.body) return;
    ensureStyle();
    if (box) {
      const msg = box.querySelector('#hz-u-msg');
      if (msg) msg.textContent = text;
      return;
    }
    const n = document.createElement('div');
    n.id = 'hz-desk-upd';
    n.innerHTML = '<div class="u-hd"><div><b>بروزرسانی پنل مطب</b><p class="u-sub">' + text + '</p></div><button type="button" class="u-x">×</button></div>';
    document.body.appendChild(n);
    n.querySelector('.u-x').onclick = () => n.remove();
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { if (n.parentNode) n.remove(); }, 5000);
  }

  ipcRenderer.on('heidari:update-available', (_e, info) => showCard(info));
  ipcRenderer.on('heidari:update-progress', (_e, p) => {
    if (!box) return;
    const prog = box.querySelector('#hz-u-prog');
    const fill = box.querySelector('#hz-u-fill');
    const pct = box.querySelector('#hz-u-pct');
    const mb = box.querySelector('#hz-u-mb');
    const go = box.querySelector('#hz-u-go');
    if (prog) prog.classList.add('on');
    const v = Math.max(0, Math.min(100, Number(p.percent) || 0));
    if (fill) fill.style.width = v + '%';
    if (pct) pct.textContent = FA(v) + '٪';
    if (mb) mb.textContent = p.total > 0 ? MB(p.received) + ' از ' + MB(p.total) + ' مگابایت' : MB(p.received) + ' مگابایت';
    if (go) go.textContent = 'در حال دانلود ' + FA(v) + '٪';
  });
  ipcRenderer.on('heidari:update-status', (_e, st) => {
    if (st.state === 'ready' && box) {
      const fill = box.querySelector('#hz-u-fill');
      const pct = box.querySelector('#hz-u-pct');
      const msg = box.querySelector('#hz-u-msg');
      const go = box.querySelector('#hz-u-go');
      const no = box.querySelector('#hz-u-no');
      if (fill) fill.style.width = '100%';
      if (pct) pct.textContent = '۱۰۰٪';
      if (msg) msg.textContent = st.message;
      if (go) { go.disabled = false; go.textContent = 'باز کردن دوباره فایل نصب'; }
      if (no) no.textContent = 'بستن';
    } else if (st.state === 'error' && box) {
      const msg = box.querySelector('#hz-u-msg');
      const go = box.querySelector('#hz-u-go');
      const no = box.querySelector('#hz-u-no');
      if (msg) msg.textContent = st.message;
      if (go) { go.disabled = false; go.textContent = 'تلاش دوباره'; }
      if (no) no.textContent = 'بستن';
    } else if (st.message) {
      showNotice(st.message);
    }
  });
})();
