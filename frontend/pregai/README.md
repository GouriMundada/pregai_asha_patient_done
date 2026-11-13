# PregAI - Maternal Care Assistant (Flutter frontend)

A Flutter/Dart, Material 3 frontend for **PregAI**, a maternal healthcare
application. Patient records and rule-based assessment remain local/offline
features; account registration and login use the Flask authentication API.

## Getting started

1. Install the [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel).
2. From the project root:
   ```bash
   flutter pub get
   flutter run
   ```
3. Designed primarily for a **Pixel 7** emulator, but responsive across
   Android screen sizes.

## Project structure

```
lib/
├── main.dart                     # App entry point, theme, named routes
├── theme/
│   └── app_theme.dart            # Colors, spacing, ThemeData (red/pink/white)
├── models/
│   └── patient.dart              # Patient + RiskLevel data model
├── data/
│   └── dummy_data.dart           # Static/dummy data used across screens
├── widgets/                      # Reusable UI building blocks
│   ├── app_button.dart
│   ├── app_text_field.dart
│   ├── action_card.dart
│   ├── patient_card.dart         # includes RiskBadge
│   ├── section_header.dart
│   └── bottom_navigation.dart
└── screens/
    ├── splash_screen.dart
    ├── home_screen.dart
    ├── patient_registration_screen.dart
    ├── anc_entry_screen.dart
    ├── patient_records_screen.dart
    ├── patient_details_screen.dart
    ├── risk_assessment_screen.dart
    ├── risk_result_screen.dart
    ├── health_guidance_screen.dart
    ├── reports_screen.dart
    ├── sync_screen.dart
    └── settings_screen.dart
```

## Navigation

- The five bottom-navigation tabs (**Home, Patients, Risk, Guidance,
  Settings**) are named routes (`/home`, `/patient-records`,
  `/risk-assessment`, `/health-guidance`, `/settings`) and switch via
  `pushReplacementNamed`, so the tab bar stays persistent and the back
  stack doesn't pile up.
- Drill-down screens (Patient Registration, ANC Entry, Patient Details,
  Risk Result, Reports, Data Sync) are pushed with `MaterialPageRoute`
  so they get a normal back arrow and can take arguments (e.g. a
  selected `Patient`).

## Design system

- Palette: Primary `#E91E63`, Secondary `#FF4081`, Accent Red `#D81B60`,
  Light Pink `#FFF0F5`, Very Light Pink `#FFF7FA`, plus status colors
  (success/warning/danger). All defined once in `AppColors`
  (`lib/theme/app_theme.dart`) — never hard-coded per screen.
- 16–24px rounded corners, soft shadows, generous spacing, large touch
  targets — tuned for readability in a rural healthcare / low-connectivity
  context.

## Local and offline features

Patient, pregnancy, and ANC records are saved in SQLite with stable UUIDs and a
durable outbox. Nutrition preferences are stored locally in SQLite and remain
local-only because there is no matching backend API yet. A queued clinical
record is marked synchronized only after the authenticated API confirms it.
Sync runs on app resume, on connectivity changes after an API health check,
and from Data Synchronization. Automatic retry uses bounded backoff; the user
can manually retry after the automatic attempt limit.

The session token is restored from `flutter_secure_storage` only while its JWT
expiry is still in the future. Android uses platform-secure storage. Web uses
browser storage, which does not provide the same protection as Android
Keystore. The API has no refresh-token route, so an expired session requires
signing in again. Pending local records remain stored after logout and require
the correct authorized account before they can sync.

The automated Flutter suite does not exercise actual SQLite persistence,
Chrome browser storage, physical network transitions, or live API syncing.
# Authentication connection

Set `PREG_API_BASE_URL` at build/run time, including `/api`. For a USB-connected
Android phone, enable USB debugging, connect and authorize the phone, then run
these commands from the repository root (the debug manifest permits local HTTP
only in debug builds):

```powershell
adb devices
adb reverse tcp:5000 tcp:5000
cd frontend/pregai
flutter pub get
flutter run -d <device-id> --dart-define=PREG_API_BASE_URL=http://127.0.0.1:5000/api
```

The `adb reverse` command forwards the phone's loopback port to the computer's
Flask port. Reapply it after reconnecting the device. The backend must already
be running and configured with a reachable PostgreSQL database and SMTP
service. The Flutter app cannot verify that the backend and Supabase target
the same project. Do not use the debug HTTP configuration for release builds.
