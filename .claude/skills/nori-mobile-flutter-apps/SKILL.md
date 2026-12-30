---
name: nori-mobile-flutter-apps
description: >-
  Staff Mobile & Flutter Web PWA engineering playbook for NORI Booking (customer-app/) and NORI Partner
  (driver-app/), including the Zero-Plugin Native Bridge (MethodChannel 'vn.nori.app/launcher' across
  AppDelegate.swift, MainActivity.kt, and Web APIs). Activate whenever editing Flutter screens, widgets,
  stores, native iOS/Android bridges, paper OCR scanning, or Vietnamese voice input (STT).
---

# NORI Mobile Flutter Apps Skill (`customer-app` & `driver-app`)

Follow these rules whenever modifying `customer-app/` (**NORI Booking**) or `driver-app/` (**NORI Partner**).

## 1. Zero-Third-Party-Plugin Native Bridge (`MethodChannel('vn.nori.app/launcher')`)

- **Do NOT add third-party hardware plugins** (`url_launcher`, `geolocator`, `speech_to_text`, `image_picker`, `local_auth`, `flutter_tts`) to `pubspec.yaml`—they break reproducible iOS/Android/Web builds.
- All **10 platform capabilities** are implemented cleanly in `lib/services/nori_transport_{io,web,stub}.dart` bridged to `ios/Runner/AppDelegate.swift` and `android/app/src/main/kotlin/.../MainActivity.kt`:
  1. `dialPhone` (`tel://` / `ACTION_DIAL`) + global floating **SOS** button on all screens
  2. `openUrl` (`comgooglemaps://`, `geo:`, `https:`)
  3. `speakTts` / `stopTts` (`AVSpeechSynthesizer` / `TextToSpeech` + `/api/tts` MP3 fallback)
  4. `playAlertSound` (`AudioToolbox` / `RingtoneManager` + Haptics)
  5. `showLocalNotification` (`UNUserNotificationCenter` / `NotificationChannel("nori_alerts")`)
  6. `getCurrentLocation` (`CLLocationManager` / `LocationManager`)
  7. `authenticateBiometric` (`LAContext` Face ID / `BiometricPrompt` bound strictly to enrolled account)
  8. `_kvFile()` persistent token/session storage in `Application Support` / `<AppData>/files/` — protected by `nori_local_kv_cipher.dart` (`nkv:v1:<nonce>:<ciphertext>:<hmac_tag>` via official pure-Dart `crypto`) and daily Vietnam `UTC+7` re-login guard (`nori_{cus,drv}_login_day`, preserving enrolled `biometric_token` across days)
  9. `pickReportPhoto` (Camera/Gallery JPEG `<=1600px` compression + iOS `VNRecognizeTextRequest` native OCR text extraction; test hook: `testMockPickedReportPhoto`)
  10. `requestVoiceRecognition` / `stopVoiceRecognition` (iOS `SFSpeechRecognizer + AVAudioEngine`, Android `RecognizerIntent.ACTION_RECOGNIZE_SPEECH`, Web `SpeechRecognition`/`webkitSpeechRecognition`; test hook: `testMockVoiceTranscript`)

---

## 2. Critical Screen & Widget UX Rules

1. **Driver App — `DailyWorkingReportSheet` (`driver-app/lib/widgets/`):**
   - **Default Manual-First View (`>= 52px` tall inputs):** Opening the sheet MUST go straight to manual entry (`NoriSpaciousReportField` `minHeight: 52px`, `68px` notes, `100%` full-width `Từ` & `Đến`, `2×2` grid for `Giờ đi/đến` & `KM đầu/cuối`, per-leg separated `2+1` box for `Đỗ xe/Cầu phà`, `ACV`, `VETC ex-VAT`, explicit `⛽ Xăng` / `🛢️ Dầu DO` toggle, and 16-item inspection checklist).
   - **Compact Header `[📷🎤 Hỗ trợ]` Popup (`btn_drv_open_input_assist_popup` -> `dlg_drv_input_assist_popup`):** Keep the 2 quick-fill tools (**1. Quét Ảnh Phiếu Giấy OCR** & **2. Nhập Nhanh Bằng Giọng Nói** with target leg chips `Chặng #1`, `#2`..., `+ Chặng mới`) inside the modal popup—never render bulky full-width banners above the manual form by default! Show `DailyReportAssistActivityBar` (slim 1-line dismissible chip) **only** while actively scanning/listening or right after auto-fill.
   - **Anti-Overflow in Widget Tests:** Flutter's test environment uses the wide square `Ahem` font. Always use `Wrap` or `Expanded` + `TextOverflow.ellipsis` on leg/header action bars so `360px–430px` viewports never throw `RenderFlex overflowed`.
   - **Standard Formatted Numeric Inputs (`lib/core/utils/nori_number_formatter.dart`):** Attach `NoriThousandsNumberFormatter(allowDecimal: ...)` to all numeric ODO/fee/fuel `TextField`s (blocking letters, formatting `xxx,xxx,xxx`, preserving caret & Backspace over `,`, converting Vietnamese keypad `,` -> `.`), and always parse controller text via `NoriNumberFormat.parseInt` / `NoriNumberFormat.parseDouble`. Use `FilteringTextInputFormatter.digitsOnly` on 6-digit OTP fields.

2. **Driver App — Tab 1 (`SCR_DRV_004`) & Tab 2 (`SCR_DRV_005`):**
   - **Tab 1 (`Lịch & Khách`):** Horizontal scrollable multi-trip strip (`driver_today_multi_trip_strip.dart`) activates `<` `>` scroll controls when `> 3 trips/day`. 1-way step bar prompts ODO at `2. Khách trên xe` (`odo_start_km`, `actual_pickup_time`) and `3. Hoàn thành` (`odo_end_km`, `actual_dropoff_time`), displaying planned vs actual times without per-trip overtime badges.
   - **Tab 2 (`Chuyến & Km`):** Omits the route map and places the **Daily Working Report card at the very top** above GPS/ODO mileage summary (`Σ(KM cuối − KM đầu)`). Tapping any past date row opens `DailyReportHistoryViewerSheet` in strict Read-Only mode.

3. **Customer App — Tab 1 (`SCR_CUS_005`) & Tab 2 (`SCR_CUS_006`):**
   - **Tab 1 (`Hôm nay`):** Prioritizes expanding the active/upcoming trip; *"Các chuyến tiếp theo"* renders below driver/map info and filters out completed (`DONE`) trips.
   - **Tab 2 (`Lịch trình`):** Defaults to Today **Day View** (`06:00–22:00`, multi-hour blocks span full proportional height). Logged-in user's own trips always render in **personal Blue** (never red busy-slot styling). `+ Lên lịch đi mới` opens a clean Bottom Sheet and resets all form fields immediately after creation.

---

## 3. Analyze, Test & Local Web Build Commands

```bash
export PATH="$HOME/snap/flutter/common/flutter/bin:$HOME/flutter/bin:$PATH"

# Driver App (30 widget/unit tests)
cd "/home/dungdao/Documents/Base Clone AI/VnDriverZ/driver-app"
flutter analyze && flutter test
flutter build web --release --pwa-strategy=none --no-tree-shake-icons \
  --dart-define=NORI_API_BASE=http://localhost:8088/api/v1 -o build/web-local

# Customer App (31 widget/unit tests)
cd "/home/dungdao/Documents/Base Clone AI/VnDriverZ/customer-app"
flutter analyze && flutter test
flutter build web --release --pwa-strategy=none --no-tree-shake-icons \
  --dart-define=NORI_API_BASE=http://localhost:8088/api/v1 -o build/web-local
```
