# ScanStack Mobile

Multi-page document scanner for Android and iOS built with Flutter. Scan pages with your phone camera, import from your photo library, or scan directly from Wi-Fi hardware scanners over **eSCL / AirScan**, reorder or rotate pages, and export or share one PDF.

Companion mobile app to [ScanStack](https://github.com/nathaniel-nyanor/ScanStack) (Windows & Linux desktop).

## Features

- **Camera document scanning:** Automatic edge detection, perspective crop, and cleanup via Google ML Kit Document Scanner on Android and Apple Vision / `VNDocumentCameraViewController` on iOS (no paid/commercial SDKs).
- **Photo library import:** Multi-image selection with manual document cropping.
- **Wi-Fi / LAN hardware scanners (eSCL / AirScan):**
  - Automatic mDNS/DNS-SD discovery (`_uscan._tcp` and `_uscans._tcp`)
  - Manual IP / URL entry fallback (e.g. `192.168.1.45` or `http://192.168.1.45:8080/eSCL`)
  - Flatbed (`Platen`) and Automatic Document Feeder (`Feeder`) multi-page capture
  - Device capability-driven Colour mode, DPI, and Paper size controls
- **Multi-page workspace & crash recovery:** Horizontal drag-to-reorder thumbnail strip, 90° left/right rotation, page deletion, single-page rescan/replace, and disk-persisted sessions with Resume / Discard recovery after app kills.
- **PDF export & sharing:** Pure-Dart PDF generation in a background isolate (`Fit to image`, `A4`, or `Letter` with configurable JPEG quality), shared via the native OS share sheet.

## Develop

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

Build release artifacts:

```bash
flutter build apk --release
flutter build ios --release --no-codesign
```

## Platform requirements

### Android
- Android 7.0+ (`minSdk = 24`, required by ML Kit Document Scanner)
- Permissions configured in `android/app/src/main/AndroidManifest.xml`:
  - `CAMERA` (document camera scanning)
  - `INTERNET`, `ACCESS_NETWORK_STATE`, `CHANGE_WIFI_MULTICAST_STATE` (mDNS discovery & HTTP eSCL scanning)
  - `android:usesCleartextTraffic="true"` (required for local LAN `_uscan._tcp` scanners)

### iOS
- iOS 15.0+ (Flutter 3.50 Swift Package Manager / Vision document scanner)
- Keys configured in `ios/Runner/Info.plist`:
  - `NSCameraUsageDescription`
  - `NSLocalNetworkUsageDescription`
  - `NSBonjourServices` (`_uscan._tcp`, `_uscans._tcp`)
  - `NSAppTransportSecurity` (`NSAllowsLocalNetworking = true`)

## Architecture

```
WorkspaceScreen (Flutter Material 3 UI)
        │ ChangeNotifier
WorkspaceController
  ├── UnifiedScannerService (ScannerAdapter)
  │     ├── CameraScannerService   → cunning_document_scanner (ML Kit / VisionKit)
  │     ├── EsclDiscovery          → nsd mDNS (_uscan._tcp / _uscans._tcp)
  │     └── EsclClient             → HTTP/XML eSCL 2.0 (Platen + ADF)
  ├── ImagePipeline (IdentityImagePipeline)
  ├── DocumentSession              → app documents JSON manifest + crash recovery
  └── exportPdf                    → Isolate.run (image + pdf packages)
```

## Manual test checklist

On physical Android and iOS devices:

1. Scan 3+ pages using **Document Camera** and confirm edge detection/cropping works.
2. Import an existing photo via **Photo Library** and confirm cropping works.
3. With an AirScan / eSCL Wi-Fi scanner on the same LAN (or `airsane` on Linux):
   - Open **Scanner Source** and confirm automatic discovery (or add by IP/URL).
   - Adjust Colour mode / DPI / Paper size and scan from Flatbed and Feeder.
4. Reorder thumbnails, rotate, delete, and rescan/replace a page.
5. Export & Share PDF (`Fit`, `A4`, and `Letter`) and verify rotation and page order in a PDF viewer.
6. Kill the app mid-document, relaunch, and test both **Resume** and **Discard**.
7. Confirm **Save PDF** on an empty document shows a clear message.
