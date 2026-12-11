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
Migration `008_admin_doctor_management.sql` adds Admin role support and a
Doctor profile table. Review its live-schema assumptions, role constraint,
row-level security, and legacy Doctor backfill before applying it.
Migration `009_doctor_professional_profiles.sql` additively extends Doctor
profiles, creates private document metadata/history tables, and reconciles the
assignment status constraint with the API's `rejected` status. Confirm migration
008 was applied before 009 and inspect live constraints first; neither migration
is run by the application.
Read-only inspection on 2026-12-07 verified the live public table and column
names, the `auth_users` role check, and current RLS metadata. RLS is enabled on
`auth_users` and `patients` with no listed policies; it is not enabled on
`patient_doctor_assignments`. The server-side connection could read the existing
schema. On 2026-12-10 the configured database connection could not be reached
from the local execution environment, so current migration 008 status is not
confirmed. Verify it with a read-only schema/migration-history query before
applying 009.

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
| Admin Doctor management | `GET, POST /api/admin/doctors`; `GET, PUT /api/admin/doctors/<id>`; `POST /api/admin/doctors/<id>/approve`; `POST /api/admin/doctors/<id>/reject`; `PUT /api/admin/doctors/<id>/status` |

All patient, pregnancy, ANC, risk, and report operations enforce JWT role and
record ownership/assignment checks on the server. Patient accounts see their
own linked record, ASHA Workers see records they created, and Doctors see
records assigned to them. Unlinked existing records are not visible by default.

Admin access is provisioned out of band; public OTP registration accepts only
Patient, Doctor, and ASHA Worker roles. After reviewing and applying
`008_admin_doctor_management.sql` in the approved migration workflow, create the
first Admin from `backend/` with `python scripts/bootstrap_admin.py`. The script
prompts for the name, email, and password, refuses to run if any Admin already
exists or the email is already in use, and stores only the password hash. Do not
run it against production without the required operational approval.

Doctor profiles are separate from `auth_users`. New public Doctor registrations
are pending and can sign in only to complete their profile; patient and clinical
API access remains disabled until approval. The migration marks
existing Doctors as `legacy` and active so their existing accounts and access
remain intact while they are reviewed. Admin-created Doctor accounts start
pending; the Admin supplies an initial password and should deliver it securely.
Admin endpoints enforce the Admin role on the server.

Pending Doctors can sign in to complete their professional profile; protected
patient and clinical APIs still require an active approved or legacy profile.
Admin approval in this demonstration is a review of submitted professional and
clinic profile information. It does not represent official medical credential
verification. Medical certificate upload and credential verification are
future-scope features; they are not required for profile completion or approval,
and the current demo does not require Supabase Storage configuration or a new
Storage bucket. The additive document metadata schema is retained for a future
secure implementation. A Supabase service-role key must never be shipped in the
Flutter app. Optional profile-photo uploads reuse the configured private bucket
and use `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, and
`SUPABASE_DOCTOR_PRIVATE_BUCKET`; these settings are not needed for profile
completion or approval. Do not create a separate certificate bucket for this
demo.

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
preferences in SQLite with stable IDs and an outbox. Nutrition preferences sync
through `PUT /api/patients/<patient_id>/nutrition-preferences` and can be read
through the matching GET endpoint by authorized patient/care-team accounts.
Apply migration `010_nutrition_preferences.sql` before enabling this endpoint.
On Android and web it
listens for connectivity changes, checks API health, and then attempts sync;
automatic retries are capped and the user can retry manually. Concurrent-edit
conflict resolution, clinical review of
rule sources, and live Supabase verification remain outstanding. The app
persists its session using `flutter_secure_storage`; browser storage does not
provide the same isolation as Android Keystore.
