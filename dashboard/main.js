const { app, BrowserWindow } = require('electron');
const path = require('path');
const fs = require('fs');

const APP_ROOT = path.resolve(__dirname, '..');
const PID_FILE = path.join(APP_ROOT, 'keycounter_dashboard_pid.txt');
const NAV_FILE = path.join(APP_ROOT, 'keycounter_dashboard_nav.txt');
const TITLE = 'KeyCounter Dashboard';

const apiPort = process.argv[2] || '55555';
const initialHash = normalizeHash(process.argv[3] || '');

let win = null;
let navTimer = null;

function normalizeHash(h) {
  if (!h) return '';
  return h.startsWith('#') ? h : `#${h}`;
}

function buildUrl(hash) {
  const h = normalizeHash(hash);
  return `http://localhost:${apiPort}/?electron=1${h}`;
}

function writePid() {
  try {
    fs.writeFileSync(PID_FILE, String(process.pid), 'utf8');
  } catch (_) {}
}

function clearPid() {
  try {
    if (fs.existsSync(PID_FILE)) fs.unlinkSync(PID_FILE);
  } catch (_) {}
}

function navigateToHash(hash) {
  if (!win || win.isDestroyed()) return;
  const target = normalizeHash(hash);
  if (!target) return;
  win.webContents.executeJavaScript(
    `(function(){
      if (location.hash !== ${JSON.stringify(target)}) {
        location.hash = ${JSON.stringify(target.slice(1))};
      }
      var nav = document.querySelector('.nav-item[data-page="preferences"]');
      if (${JSON.stringify(target)} === '#preferences' && nav) nav.click();
    })();`
  ).catch(() => {
    win.loadURL(buildUrl(target));
  });
}

function focusWindow() {
  if (!win || win.isDestroyed()) return;
  if (win.isMinimized()) win.restore();
  win.show();
  win.focus();
}

function processNavFile() {
  if (!fs.existsSync(NAV_FILE)) return;
  let hash = '';
  try {
    hash = fs.readFileSync(NAV_FILE, 'utf8').trim();
    fs.unlinkSync(NAV_FILE);
  } catch (_) {
    return;
  }
  navigateToHash(hash);
}

function startNavWatcher() {
  if (navTimer) return;
  navTimer = setInterval(processNavFile, 300);
}

function stopNavWatcher() {
  if (navTimer) {
    clearInterval(navTimer);
    navTimer = null;
  }
}

function createWindow() {
  win = new BrowserWindow({
    width: 900,
    height: 600,
    minWidth: 720,
    minHeight: 480,
    show: false,
    backgroundColor: '#f7f7f7',
    title: TITLE,
    titleBarStyle: 'hidden',
    titleBarOverlay: {
      color: '#f7f7f7',
      symbolColor: '#1a1a1a',
      height: 32
    },
    webPreferences: {
      nodeIntegration: false,
      contextIsolation: true
    }
  });

  win.setMenuBarVisibility(false);

  win.once('ready-to-show', () => {
    writePid();
    win.show();
    focusWindow();
  });

  win.on('closed', () => {
    stopNavWatcher();
    clearPid();
    win = null;
  });

  win.loadURL(buildUrl(initialHash));
  startNavWatcher();
}

const gotLock = app.requestSingleInstanceLock({
  port: apiPort,
  hash: initialHash
});

if (!gotLock) {
  app.quit();
} else {
  app.on('second-instance', (_event, argv) => {
    const hash = normalizeHash(argv[3] || '');
    focusWindow();
    if (hash) navigateToHash(hash);
    else processNavFile();
  });

  app.whenReady().then(createWindow);

  app.on('window-all-closed', () => {
    app.quit();
  });
}