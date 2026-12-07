import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'ir.drmohsenheidari.patient',
  appName: 'دکتر محسن حیدری',
  webDir: 'www',
  server: {
    // بارگذاری زنده از سایت تا هر آپدیت drmohsenheidari.ir بلافاصله در اپ اعمال شود
    url: 'https://drmohsenheidari.ir/',
    cleartext: false,
    errorPath: 'index.html',
    allowNavigation: ['drmohsenheidari.ir', '*.drmohsenheidari.ir']
  },
  ios: {
    scheme: 'HeidariPatient',
    appendUserAgent: 'HeidariApp/1.0.0 (patient)',
    contentInset: 'automatic',
    allowsLinkPreview: false,
    preferredContentMode: 'mobile',
    backgroundColor: '#123E33'
  },
  android: {
    appendUserAgent: 'HeidariApp/1.0.0 (patient)',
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
