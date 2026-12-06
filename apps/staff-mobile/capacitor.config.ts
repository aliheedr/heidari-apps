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
    appendUserAgent: 'HeidariApp/1.0.0 (staff)',
    contentInset: 'automatic',
    allowsLinkPreview: false,
    preferredContentMode: 'mobile',
    backgroundColor: '#1B4D3E'
  },
  android: {
    appendUserAgent: 'HeidariApp/1.0.0 (staff)',
    backgroundColor: '#1B4D3E',
    allowMixedContent: false,
    captureInput: true,
    webContentsDebuggingEnabled: false
  },
  plugins: {
    SplashScreen: {
      launchShowDuration: 1200,
      launchAutoHide: true,
      backgroundColor: '#1B4D3E',
      androidSplashResourceName: 'splash',
      showSpinner: false
    },
    StatusBar: {
      style: 'LIGHT',
      backgroundColor: '#1B4D3E'
    },
    PushNotifications: {
      presentationOptions: ['badge', 'sound', 'alert']
    }
  }
};

export default config;
