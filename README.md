# PregAI Rural

PregAI Rural is a Flutter application with a Flask API for maternal health records and rule-based decision support. It stores supported records on-device in SQLite and sends queued records to the API when connectivity and authentication are available. Risk guidance is educational decision support, not a medical diagnosis.

## Project layout

- `frontend/pregai` — Flutter app for Chrome and Android.
- `backend` — Flask REST API, authentication, validation, authorization, and database mappings.
- `backend/migrations` — additive SQL migrations for the existing Supabase PostgreSQL schema.
- `AI` — rule-engine documentation and implementation.

The API owns account authentication and protected server records. SQLite keeps local patient, pregnancy, ANC, nutrition preference, and sync queue data. The client only marks a queued record synced after a successful API response.

## Run the backend

From PowerShell:

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
Copy-Item .env.example .env
```

Set `SECRET_KEY`, `JWT_SECRET_KEY`, `DATABASE_URL`, and SMTP settings in the local `backend/.env`. Do not commit `.env` or share its values. `DATABASE_URL` must point to a PostgreSQL database whose schema has been reviewed and migrated. Start Flask with:

```powershell
python app.py
```

The API listens on `http://127.0.0.1:5000`. Health check: `http://127.0.0.1:5000/api/health`.

## Database migrations

Review the SQL in `backend/migrations` and compare it with the target Supabase schema before applying anything. Apply migrations in numeric order, `001` through `006`, in a non-production project first. This repository does not apply migrations automatically and has not verified the live Supabase schema or row-level security policies. Never reset the live database to run tests.

## Run the Flutter app

From `frontend/pregai`:

```powershell
flutter pub get
flutter run -d chrome --dart-define=PREG_API_BASE_URL=http://127.0.0.1:5000/api
```

The API base URL includes `/api`. The client times out on network calls and keeps offline queue entries on-device. For Android emulator testing, use `http://10.0.2.2:5000/api`. For a USB-connected physical Android device, run `adb reverse tcp:5000 tcp:5000`, then use `http://127.0.0.1:5000/api`. On Wi-Fi, use the laptop's reachable LAN address and configure Flask/CORS and the firewall accordingly. Production must use a deployed HTTPS API; do not ship a development HTTP endpoint.

The app has no default API host. Pass `--dart-define=PREG_API_BASE_URL=...` for every run/build that needs the API. Example Android emulator command:

```powershell
flutter run -d <emulator-id> --dart-define=PREG_API_BASE_URL=http://10.0.2.2:5000/api
```

For a release build, supply the actual HTTPS service URL:

```powershell
flutter build apk --release --dart-define=PREG_API_BASE_URL=https://your-api-host.example/api
```

## Offline storage and synchronization

On Android, patient registration, pregnancy details, ANC visits, and nutrition preferences are stored in SQLite before any sync attempt. The sync queue keeps stable IDs, binds queued operations to the authenticated user that created them, processes patient records before pregnancy and ANC records, uses bounded exponential retry, and supports a manual retry from Data Synchronization. On Android and web, connectivity changes trigger a backend health check before queued work is sent. Connectivity alone does not prove that the backend is reachable. Nutrition preferences remain local and are not uploaded by the current API. The current SQLite plugin does not provide a configured web database backend, so Chrome offline persistence is not verified and is a known development limitation. Older local queue entries without an account binding are held to prevent upload under a different account.

The automated Flutter suite does not exercise Android SQLite persistence or a real offline/reconnect cycle.

## Password recovery and email

Forgot Password returns a generic response. To deliver OTP and reset emails, configure `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_FROM_EMAIL`, and `SMTP_USE_TLS` in the backend environment. Automated tests mock delivery; verify with a test account and a real email service before demonstration.

## Tests and Android build

Backend (from `backend`):

```powershell
python -m pytest
```

Flutter (from `frontend/pregai`):

```powershell
flutter analyze
flutter test
flutter build apk --release
```

The release APK is written to `frontend/pregai/build/app/outputs/flutter-apk/app-release.apk` when the build succeeds.

## Security and clinical review

Use long, unique backend signing keys; keep database and SMTP credentials server-side; use HTTPS in deployment; review authorization and database policies; and have a qualified clinician review any clinical rules and advice. Sessions use platform secure storage, though web storage does not have Android Keystore's isolation. Live Supabase authorization, email delivery, physical-device behavior, and full clinical workflows require separate verification.

See [backend/README.md](backend/README.md) and [frontend/pregai/README.md](frontend/pregai/README.md) for component-specific notes.
