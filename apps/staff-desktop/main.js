const { app, BrowserWindow, Menu, shell, ipcMain, session } = require('electron');
const path = require('path');
const { initUpdater } = require('./updater');

// فقط دامنهٔ مطب (و زیردامنه‌هایش) با HTTPS مجاز است. هر چیز دیگر به مرورگر بیرونی می‌رود.
const CONSOLE_URL = 'https://drmohsenheidari.ir/modir.html';
const APEX = 'drmohsenheidari.ir';
const EXTERNAL_PROTOCOLS = /^(https?|mailto|tel):/i;
const ALLOWED_PERMISSIONS = new Set(['fullscreen', 'clipboard-read', 'clipboard-sanitized-write']);

let mainWindow = null;
let updater = null;

function isAllowedUrl(url) {
  try {
    const { protocol, hostname } = new URL(url);
    if (protocol !== 'https:') return false;
    return hostname === APEX || hostname.endsWith('.' + APEX);
  } catch (_) {
    return false;
  }
}

function openExternalSafe(url) {
  if (EXTERNAL_PROTOCOLS.test(url)) shell.openExternal(url);
}

function webPreferences() {
  return {
    preload: path.join(__dirname, 'preload.js'),
    contextIsolation: true,
    nodeIntegration: false,
    sandbox: true,
    spellcheck: false
  };
}

// هر پنجره و هر صفحه (از جمله پنجره‌های فرعی) با همین قوانین کنترل می‌شود.
app.on('web-contents-created', (_event, contents) => {
  const guard = (event, url) => {
    if (!isAllowedUrl(url)) {
      event.preventDefault();
      openExternalSafe(url);
    }
  };
  contents.on('will-navigate', guard);
  contents.on('will-redirect', guard);

  contents.setWindowOpenHandler(({ url }) => {
    if (isAllowedUrl(url)) {
      // پنجرهٔ جدا برای صفحات مطب، تا صفحهٔ فعلی (مثلاً فرم نیمه‌کاره یا پیش‌نمایش چاپ) از بین نرود
      return {
        action: 'allow',
        overrideBrowserWindowOptions: {
          width: 1200,
          height: 800,
          minWidth: 900,
          minHeight: 600,
          title: 'پنل مطب دکتر محسن حیدری',
          backgroundColor: '#1B4D3E',
          webPreferences: webPreferences()
        }
      };
    }
    openExternalSafe(url);
    return { action: 'deny' };
  });
});

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1360,
    height: 860,
    minWidth: 1024,
    minHeight: 680,
    title: 'پنل مطب دکتر محسن حیدری',
    backgroundColor: '#1B4D3E',
    icon: path.join(__dirname, 'build', process.platform === 'win32' ? 'icon.ico' : 'icon.png'),
    webPreferences: webPreferences()
  });

  const archTag = process.platform === 'darwin'
    ? (process.arch === 'arm64' ? 'mac-arm' : 'mac-intel')
    : 'win';
  const ua = `${mainWindow.webContents.getUserAgent()} HeidariApp/${app.getVersion()} (desktop-${archTag})`;
  mainWindow.webContents.setUserAgent(ua);
  mainWindow.loadURL(CONSOLE_URL);
  if (updater) updater.attachToWindow(mainWindow);

  mainWindow.webContents.on('did-fail-load', (_event, errorCode, _desc, _url, isMainFrame) => {
    if (isMainFrame && errorCode !== -3 && mainWindow) {
      mainWindow.loadFile(path.join(__dirname, 'offline.html'));
    }
  });

  mainWindow.on('closed', () => {
    mainWindow = null;
  });
}

function buildMenu() {
  const template = [
    ...(process.platform === 'darwin'
      ? [{ role: 'appMenu', label: 'پنل مطب دکتر محسن حیدری' }]
      : []),
    {
      label: 'پنل مطب',
      submenu: [
        {
          label: 'صفحه اصلی پنل',
          // Cmd+H روی مک میانبر «پنهان کردن برنامه» است، پس اینجا استفاده نمی‌شود
          accelerator: 'CmdOrCtrl+Shift+H',
          click: () => mainWindow && mainWindow.loadURL(CONSOLE_URL)
        },
        {
          label: 'بارگذاری مجدد',
          accelerator: 'CmdOrCtrl+R',
          click: () => mainWindow && mainWindow.reload()
        },
        {
          label: 'چاپ',
          accelerator: 'CmdOrCtrl+P',
          click: () => mainWindow && mainWindow.webContents.print({ silent: false, printBackground: true })
        },
        {
          label: 'بررسی بروزرسانی',
          click: () => updater && updater.checkForUpdates(true)
        },
        { type: 'separator' },
        { role: 'quit', label: 'خروج' }
      ]
    },
    { role: 'editMenu', label: 'ویرایش' },
    { role: 'viewMenu', label: 'نمایش' },
    { role: 'windowMenu', label: 'پنجره' }
  ];
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

ipcMain.on('heidari:print', (event) => {
  event.sender.print({ silent: false, printBackground: true });
});

ipcMain.on('heidari:reload-console', () => {
  if (mainWindow) mainWindow.loadURL(CONSOLE_URL);
});

const gotLock = app.requestSingleInstanceLock();
if (!gotLock) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (mainWindow) {
      if (mainWindow.isMinimized()) mainWindow.restore();
      mainWindow.focus();
    }
  });

  app.whenReady().then(() => {
    // رد کردن همهٔ درخواست‌های دسترسی (دوربین، میکروفون، موقعیت، اعلان) مگر موارد لازم
    session.defaultSession.setPermissionRequestHandler((_wc, permission, callback) => {
      callback(ALLOWED_PERMISSIONS.has(permission));
    });
    session.defaultSession.setPermissionCheckHandler((_wc, permission) => {
      return ALLOWED_PERMISSIONS.has(permission);
    });

    updater = initUpdater(() => mainWindow);
    buildMenu();
    createWindow();
    app.on('activate', () => {
      if (BrowserWindow.getAllWindows().length === 0) createWindow();
    });
  });

  app.on('window-all-closed', () => {
    if (process.platform !== 'darwin') app.quit();
  });
}
