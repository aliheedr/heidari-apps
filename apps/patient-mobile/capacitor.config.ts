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
    appendUserAgent: 'HeidariApp/1.0.19 (patient)',
    contentInset: 'never',
    allowsLinkPreview: false,
    preferredContentMode: 'mobile',
    backgroundColor: '#F7F9F7'
  },
  android: {
    appendUserAgent: 'HeidariApp/1.0.19 (patient)',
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
