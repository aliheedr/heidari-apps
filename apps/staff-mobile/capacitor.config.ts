import type { CapacitorConfig } from '@capacitor/cli';

const STAFF_BASE = 'https://drmohsenheidari.ir';
const STAFF_ENTRY = 'modir.html';

const config: CapacitorConfig = {
  appId: 'ir.drmohsenheidari.staff',
  appName: 'پنل مطب دکتر حیدری',
  webDir: 'www',
  server: {
    url: `${STAFF_BASE}/${STAFF_ENTRY}`,
    cleartext: false,
    errorPath: 'index.html',
    allowNavigation: ['drmohsenheidari.ir', '*.drmohsenheidari.ir']
  },
  ios: {
    scheme: 'HeidariStaff',
    appendUserAgent: 'HeidariApp/1.0.3 (staff)',
    contentInset: 'automatic',
    allowsLinkPreview: false,
    preferredContentMode: 'mobile',
    backgroundColor: '#123E33'
  },
  android: {
    appendUserAgent: 'HeidariApp/1.0.3 (staff)',
    backgroundColor: '#123E33',
    allowMixedContent: false,
    captureInput: true,
    webContentsDebuggingEnabled: false
  },
  plugins: {
    SplashScreen: {
      launchShowDuration: 1100,
      launchAutoHide: true,
      launchFadeOutDuration: 350,
      backgroundColor: '#123E33',
      androidSplashResourceName: 'splash',
      showSpinner: false
    },
    StatusBar: {
      style: 'LIGHT',
      backgroundColor: '#123E33'
    }
  }
};

export default config;
