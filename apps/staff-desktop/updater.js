const { app, ipcMain, shell, Notification } = require('electron');
const https = require('https');
const fs = require('fs');
const path = require('path');

/*
 * بررسی خودکار آخرین نسخه از گیتهاب + دانلود درون‌برنامه‌ای با نمایش درصد زنده + اجرای خودکار نصب‌کننده
 * مخزن عمومی آینه (aliheedr/heidari-downloads) اول بررسی می‌شود و در صورت نیاز به aliheedr/heidari-apps برمی‌گردد.
 */
const REPOS = ['aliheedr/heidari-downloads', 'aliheedr/heidari-apps'];
const ALLOWED_DL_HOSTS = ['github.com', 'githubusercontent.com', 'drmohsenheidari.ir'];

let winRef = null;
let latestInfo = null;
let downloading = false;
let activeReq = null;

function isNewer(remote, local) {
  const r = String(remote || '0').replace(/^v/i, '').split('.').map(Number);
  const l = String(local || '0').replace(/^v/i, '').split('.').map(Number);
  for (let i = 0; i < Math.max(r.length, l.length); i++) {
    const rv = r[i] || 0;
    const lv = l[i] || 0;
    if (rv > lv) return true;
    if (rv < lv) return false;
  }
  return false;
}

function isAllowedHost(rawUrl) {
  try {
    const u = new URL(rawUrl);
    if (u.protocol !== 'https:') return false;
    const h = u.hostname.toLowerCase();
    return ALLOWED_DL_HOSTS.some((d) => h === d || h.endsWith('.' + d));
  } catch (_) {
    return false;
  }
}

function getJson(url) {
  return new Promise((resolve, reject) => {
    const req = https.get(
      url,
      {
        headers: {
          'User-Agent': `HeidariConsole/${app.getVersion()}`,
          Accept: 'application/vnd.github+json'
        },
        timeout: 15000
      },
      (res) => {
        if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
          res.resume();
          return getJson(res.headers.location).then(resolve, reject);
        }
        if (res.statusCode !== 200) {
          res.resume();
          return reject(new Error('HTTP ' + res.statusCode));
        }
        let body = '';
        res.setEncoding('utf8');
        res.on('data', (c) => (body += c));
        res.on('end', () => {
          try {
            resolve(JSON.parse(body));
          } catch (e) {
            reject(e);
          }
        });
      }
    );
    req.on('error', reject);
    req.on('timeout', () => {
      req.destroy(new Error('timeout'));
    });
  });
}

function pickAsset(assets) {
  if (!Array.isArray(assets)) return null;
  const list = assets.filter((a) => a && a.name && a.browser_download_url);
  if (process.platform === 'darwin') {
    const want = process.arch === 'arm64' ? /AppleSilicon|arm64/i : /Intel|x64/i;
    return (
      list.find((a) => /\.dmg$/i.test(a.name) && want.test(a.name) && !/-latest\./i.test(a.name)) ||
      list.find((a) => /\.dmg$/i.test(a.name) && want.test(a.name)) ||
      list.find((a) => /\.dmg$/i.test(a.name)) ||
      null
    );
  }
  if (process.platform === 'win32') {
    return (
      list.find((a) => /\.exe$/i.test(a.name) && !/-latest\./i.test(a.name)) ||
      list.find((a) => /\.exe$/i.test(a.name)) ||
      null
    );
  }
  return null;
}

function send(channel, payload) {
  if (winRef && !winRef.isDestroyed()) {
    winRef.webContents.send(channel, payload);
  }
}

async function fetchLatestRelease() {
  for (const repo of REPOS) {
    try {
      const rel = await getJson(`https://api.github.com/repos/${repo}/releases/latest`);
      if (!rel || !rel.tag_name) continue;
      const asset = pickAsset(rel.assets);
      if (!asset) continue;
      return {
        version: String(rel.tag_name).replace(/^v/i, ''),
        tag: rel.tag_name,
        current: app.getVersion(),
        name: asset.name,
        url: asset.browser_download_url,
        size: asset.size || 0,
        releaseUrl: rel.html_url || ''
      };
    } catch (_) {}
  }
  return null;
}

async function checkForUpdates(manual = false) {
  try {
    const info = await fetchLatestRelease();
    if (info && isNewer(info.version, app.getVersion())) {
      latestInfo = info;
      send('heidari:update-available', info);
      return { available: true, info };
    }
    if (manual) {
      send('heidari:update-status', {
        state: 'up-to-date',
        message: `شما از آخرین نسخه (${app.getVersion()}) استفاده می‌کنید.`
      });
    }
    return { available: false, current: app.getVersion() };
  } catch (e) {
    if (manual) {
      send('heidari:update-status', {
        state: 'error',
        message: 'بررسی نسخه جدید انجام نشد. اتصال اینترنت را چک کنید.'
      });
    }
    return { available: false, error: String(e.message || e) };
  }
}

function downloadFile(url, destPath, onProgress, redirects = 0) {
  return new Promise((resolve, reject) => {
    if (redirects > 8) return reject(new Error('تعداد ریدایرکت بیش از حد مجاز است'));
    if (!isAllowedHost(url)) return reject(new Error('آدرس دانلود مجاز نیست'));

    const req = https.get(
      url,
      {
        headers: { 'User-Agent': `HeidariConsole/${app.getVersion()}` },
        timeout: 30000
      },
      (res) => {
        if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
          res.resume();
          const nextUrl = new URL(res.headers.location, url).toString();
          return downloadFile(nextUrl, destPath, onProgress, redirects + 1).then(resolve, reject);
        }
        if (res.statusCode !== 200) {
          res.resume();
          return reject(new Error('خطای دانلود (HTTP ' + res.statusCode + ')'));
        }
        const total = parseInt(res.headers['content-length'] || '0', 10) || (latestInfo ? latestInfo.size : 0) || 0;
        let received = 0;
        let lastPct = -1;
        const out = fs.createWriteStream(destPath);

        res.on('data', (chunk) => {
          received += chunk.length;
          const percent = total > 0 ? Math.min(100, Math.round((received * 100) / total)) : 0;
          if (percent !== lastPct || received === total) {
            lastPct = percent;
            onProgress({ percent, received, total });
          }
        });

        res.pipe(out);
        out.on('finish', () => {
          out.close(() => resolve(destPath));
        });
        out.on('error', (err) => {
          try { fs.unlinkSync(destPath); } catch (_) {}
          reject(err);
        });
        res.on('error', (err) => {
          try { out.destroy(); fs.unlinkSync(destPath); } catch (_) {}
          reject(err);
        });
      }
    );
    activeReq = req;
    req.on('error', reject);
    req.on('timeout', () => req.destroy(new Error('زمان دانلود به پایان رسید')));
  });
}

async function startDownload() {
  if (downloading || !latestInfo || !latestInfo.url) return;
  downloading = true;
  const safeName = path.basename(latestInfo.name || `heidari-update-${latestInfo.version}`);
  const dir = path.join(app.getPath('temp'), 'heidari-updates');
  fs.mkdirSync(dir, { recursive: true });
  const dest = path.join(dir, safeName);
  try { if (fs.existsSync(dest)) fs.unlinkSync(dest); } catch (_) {}

  send('heidari:update-progress', { percent: 0, received: 0, total: latestInfo.size || 0 });
  if (winRef && !winRef.isDestroyed()) winRef.setProgressBar(0.02);

  try {
    await downloadFile(latestInfo.url, dest, (prog) => {
      send('heidari:update-progress', prog);
      if (winRef && !winRef.isDestroyed()) {
        winRef.setProgressBar(prog.total > 0 ? prog.received / prog.total : 2);
      }
    });
    if (winRef && !winRef.isDestroyed()) winRef.setProgressBar(-1);
    send('heidari:update-status', {
      state: 'ready',
      message: 'دانلود کامل شد (۱۰۰٪). فایل نصب در حال باز شدن است…',
      filePath: dest
    });
    const openErr = await shell.openPath(dest);
    if (openErr) shell.showItemInFolder(dest);
    if (Notification.isSupported()) {
      new Notification({
        title: 'آپدیت پنل مطب دکتر حیدری آماده است',
        body: `نسخه ${latestInfo.version} دانلود شد و فایل نصب باز شد.`
      }).show();
    }
  } catch (e) {
    if (winRef && !winRef.isDestroyed()) winRef.setProgressBar(-1);
    send('heidari:update-status', {
      state: 'error',
      message: 'دانلود کامل نشد: ' + (e.message || 'خطای شبکه')
    });
  } finally {
    downloading = false;
    activeReq = null;
  }
}

function initUpdater(getWindow) {
  const syncWin = () => {
    winRef = getWindow();
    return winRef;
  };

  ipcMain.on('heidari:update-check', () => {
    syncWin();
    checkForUpdates(true);
  });

  ipcMain.on('heidari:update-start', () => {
    syncWin();
    startDownload();
  });

  ipcMain.on('heidari:update-cancel', () => {
    if (activeReq) {
      try { activeReq.destroy(); } catch (_) {}
      activeReq = null;
    }
    downloading = false;
    if (winRef && !winRef.isDestroyed()) winRef.setProgressBar(-1);
  });

  ipcMain.on('heidari:app-version', (event) => {
    event.returnValue = app.getVersion();
  });

  const attachToWindow = (win) => {
    winRef = win;
    win.webContents.on('did-finish-load', () => {
      if (latestInfo && isNewer(latestInfo.version, app.getVersion())) {
        send('heidari:update-available', latestInfo);
      }
    });
  };

  setTimeout(() => {
    syncWin();
    checkForUpdates(false);
  }, 3500);

  setInterval(() => {
    syncWin();
    if (!downloading) checkForUpdates(false);
  }, 2 * 60 * 60 * 1000);

  return { checkForUpdates, attachToWindow };
}

module.exports = { initUpdater };
