import type { CapacitorConfig } from '@capacitor/cli'

// Spectrelo Android app. The UI is the React app from ../web, built with VITE_NATIVE=1 and vite.native.config.ts (see scripts/build-apk.sh)
// and bundled into the APK, so it opens offline. Data comes from https://spectrelo.com/api/v1.
const config: CapacitorConfig = {
  appId: 'com.spectrelo.app',
  appName: 'Spectrelo',
  // Native build output (web/vite.native.config.ts), kept apart from the website's web/dist.
  webDir: '../web/dist-native',
  // Bundled files are served from https://localhost (secure context: service worker, crypto, IndexedDB persist).
  server: {
    androidScheme: 'https',
    // No allowNavigation: the WebView stays on the bundled app, and every link to the website (or anywhere else)
    // opens in the browser. Pages from spectrelo.com (admin, uploaded files, public pages) must never
    // load inside the WebView, because Capacitor would give them the native bridge (SecureStore token, AppUpdater).
    // The app reaches the API with fetch() (CORS allows https://localhost), which needs no navigation rights.
  },
  android: {
    // Release builds never allow mixed content or WebView debugging.
    allowMixedContent: false,
  },
  plugins: {
    // Capacitor 8 core plugin. targetSdk 36 is always edge-to-edge; "native" keeps env(safe-area-inset-*)
    // correct on new WebViews (index.html sets viewport-fit=cover) and pads the WebView on old ones (< Chromium 140).
    SystemBars: {
      insetsHandling: 'native',
      initialViewportFitValueHint: 'cover',
      style: 'DEFAULT', // follows the system light/dark theme
    },
    SplashScreen: {
      launchShowDuration: 0, // the app hides it when the first screen is ready (SplashScreen.hide())
      launchAutoHide: true,
      launchFadeOutDuration: 200,
      backgroundColor: '#3447C9',
      showSpinner: false,
    },
  },
}

export default config
