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
    appendUserAgent: 'HeidariApp/1.0.17 (staff)',
    contentInset: 'never',
    allowsLinkPreview: false,
    preferredContentMode: 'mobile',
    backgroundColor: '#F7F9F7'
  },
  android: {
    appendUserAgent: 'HeidariApp/1.0.17 (staff)',
    backgroundColor: '#123E33',
    allowMixedContent: false,
    captureInput: true,
    webContentsDebuggingEnabled: false
  },
  plugins: {
    SplashScreen: {
      launchShowDuration: 900,
      launchAutoHide: true,
      launchFadeOutDuration: 300,
      backgroundColor: '#123E33',
      androidSplashResourceName: 'splash',
      showSpinner: false
    },
    StatusBar: {
      style: 'LIGHT',
      overlaysWebView: false,
      backgroundColor: '#F7F9F7'
    }
  }
};

export default config;
