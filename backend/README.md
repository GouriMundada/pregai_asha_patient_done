# PregAI Rural backend

Flask API for authentication and maternal health records. The existing rule
engine provides decision support and is not a medical diagnosis. Clinical
thresholds and advice require qualified clinical review before deployment.

## Start

From `backend/`:

```powershell
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
python app.py
```

Supply `SECRET_KEY`, `JWT_SECRET_KEY`, `DATABASE_URL`, SMTP configuration, and
allowed development `CORS_ORIGINS` through environment variables. Do not commit
secrets. The backend does not create schema or substitute an in-memory store.

Before deploying, inspect the existing Supabase schema and apply migrations in
order through the database migration process: `001_auth_tables.sql`,
`002_bind_otp_to_role.sql`, `003_patient_access_links.sql`,
`004_anc_visit_notes.sql`, and `005_otp_resend_cooldown.sql`. Migrations 003
and 004 expect the existing `patients` and `anc_visits` tables. They are
additive; existing rows remain and are unlinked until explicitly linked.
Then apply `006_password_reset.sql` to add password-reset tokens and rate-limit
storage, followed by `007_patient_doctor_assignments.sql` for auditable Doctor
assignment requests and changes. Migration 007 adds a table and indexes only;
it does not create or assign patient records.
Supabase schema and RLS policies were not verified against a live database.
Review/apply migrations and confirm policies in a non-production environment
before deployment.

## API

Success responses use `{ "status": "success", "data": ... }`; errors use
`{ "status": "error", "message": "..." }`.

| Area | Routes |
| --- | --- |
| Health | `GET /api/health` |
| Auth | `GET /api/auth/status`; `POST /api/auth/otp`; `POST /api/auth/register`; `POST /api/auth/login`; `POST /api/auth/password-reset/request`; `POST /api/auth/password-reset/confirm` |
| Patients | `GET, POST /api/patients`; `GET, PUT, DELETE /api/patients/<id>`; `GET /api/patients/me`; `POST /api/patients/<id>/assignments`; `POST /api/patient-assignments/<id>/accept`; `DELETE /api/patient-assignments/<id>` |
| Pregnancy | `GET, POST /api/patients/<id>/pregnancies`; `GET, PUT /api/pregnancies/<id>` |
| ANC | `GET, POST /api/pregnancies/<id>/visits`; `GET, PUT /api/anc-visits/<id>` |
| Risk | `POST /api/risk-assessment`; `GET /api/patients/<id>/risk-assessments`; `GET /api/risk-assessments/<id>` |
| Reports | `GET /api/patients/<id>/report` |

All patient, pregnancy, ANC, risk, and report operations enforce JWT role and
record ownership/assignment checks on the server. Patient accounts see their
own linked record, ASHA Workers see records they created, and Doctors see
records assigned to them. Unlinked existing records are not visible by default.

`POST /api/risk-assessment` accepts `{"patient_id":"<accessible UUID>"}`. It
loads the latest saved pregnancy and ANC visit for that patient and persists the
assessment when the configured schema permits. Responses include
`assessment_status` and `missing_information`; missing measurements are not
treated as normal. Rule thresholds remain subject to clinician review.

## Tests

From `backend/` run `python -m pytest`. Tests include
three-role registration/login, role mismatch, OTP expiry/attempt/cooldown,
delivery/storage failures, and input validation. Tests use SQLite test
configuration and do not verify a live Supabase instance or SMTP delivery.

## Remaining integration work

OTP codes use hashing, ten-minute expiry, five attempts, and a persisted
60-second resend cooldown. Email delivery requires the configured SMTP
variables. The Flutter app stores patient/pregnancy/ANC records and nutrition
preferences in SQLite with stable IDs and an outbox. On Android and web it
listens for connectivity changes, checks API health, and then attempts sync;
automatic retries are capped and the user can retry manually. Concurrent-edit
conflict resolution, a backend nutrition-preferences API, clinical review of
rule sources, and live Supabase verification remain outstanding. The app
persists its session using `flutter_secure_storage`; browser storage does not
provide the same isolation as Android Keystore.
