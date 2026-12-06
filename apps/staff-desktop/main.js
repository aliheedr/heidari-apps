const { app, BrowserWindow, Menu, shell, ipcMain } = require('electron');
const path = require('path');

const CONSOLE_URL = 'https://drmohsenheidari.ir/' + 'modir.html';
const ALLOWED_HOSTS = new Set(['drmohsenheidari.ir', 'www.drmohsenheidari.ir']);

let mainWindow = null;

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1360,
    height: 860,
    minWidth: 1024,
    minHeight: 680,
    title: 'پنل مطب دکتر محسن حیدری',
    backgroundColor: '#1B4D3E',
    icon: path.join(__dirname, 'build', process.platform === 'win32' ? 'icon.ico' : 'icon.png'),
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: false
    }
  });

  const archTag = process.platform === 'darwin'
    ? (process.arch === 'arm64' ? 'mac-arm' : 'mac-intel')
    : 'win';
  const ua = `${mainWindow.webContents.getUserAgent()} HeidariApp/${app.getVersion()} (desktop-${archTag})`;
  mainWindow.webContents.setUserAgent(ua);
  mainWindow.loadURL(CONSOLE_URL);

  mainWindow.webContents.on('did-fail-load', (_event, errorCode, _desc, _url, isMainFrame) => {
    if (isMainFrame && errorCode !== -3) {
      mainWindow.loadFile(path.join(__dirname, 'offline.html'));
    }
  });

  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    try {
      const parsed = new URL(url);
      if (ALLOWED_HOSTS.has(parsed.hostname)) {
        mainWindow.loadURL(url);
        return { action: 'deny' };
      }
    } catch (_) {}
    shell.openExternal(url);
    return { action: 'deny' };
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
          accelerator: 'CmdOrCtrl+H',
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
