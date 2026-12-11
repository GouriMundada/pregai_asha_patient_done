-- Additive Doctor profile fields and private verification document metadata.
-- Apply only through the reviewed migration process; never run on production
-- automatically. Existing identities, assignments, and clinical records remain.
BEGIN;

DO $$
DECLARE constraint_row RECORD;
BEGIN
    IF to_regclass('public.doctor_profiles') IS NULL THEN
        RAISE EXCEPTION 'Migration 008 doctor_profiles table is required before migration 009';
    END IF;
    FOR constraint_row IN
        SELECT conname FROM pg_constraint
        WHERE conrelid = 'public.doctor_profiles'::regclass
          AND contype = 'c'
          AND pg_get_constraintdef(oid) ILIKE '%approval_status%'
    LOOP
        EXECUTE format('ALTER TABLE public.doctor_profiles DROP CONSTRAINT %I', constraint_row.conname);
    END LOOP;
END $$;

ALTER TABLE public.doctor_profiles
    ADD COLUMN IF NOT EXISTS profile_photo_path TEXT,
    ADD COLUMN IF NOT EXISTS medical_registration_number TEXT,
    ADD COLUMN IF NOT EXISTS state_medical_council TEXT,
    ADD COLUMN IF NOT EXISTS registration_year INTEGER,
    ADD COLUMN IF NOT EXISTS years_experience INTEGER,
    ADD COLUMN IF NOT EXISTS additional_qualifications TEXT,
    ADD COLUMN IF NOT EXISTS clinic_type TEXT,
    ADD COLUMN IF NOT EXISTS address TEXT,
    ADD COLUMN IF NOT EXISTS state TEXT,
    ADD COLUMN IF NOT EXISTS district TEXT,
    ADD COLUMN IF NOT EXISTS city TEXT,
    ADD COLUMN IF NOT EXISTS locality TEXT,
    ADD COLUMN IF NOT EXISTS pin_code TEXT,
    ADD COLUMN IF NOT EXISTS consultation_timings TEXT,
    ADD COLUMN IF NOT EXISTS working_days TEXT,
    ADD COLUMN IF NOT EXISTS consultation_fees NUMERIC(10,2),
    ADD COLUMN IF NOT EXISTS languages_spoken TEXT,
    ADD COLUMN IF NOT EXISTS services_offered TEXT,
    ADD COLUMN IF NOT EXISTS profile_completion INTEGER NOT NULL DEFAULT 0;

ALTER TABLE public.doctor_profiles
    ADD CONSTRAINT doctor_profiles_approval_status_check
    CHECK (approval_status IN ('pending','approved','rejected','legacy','additional_documents','suspended'));

CREATE TABLE IF NOT EXISTS public.doctor_verification_documents (
    id TEXT PRIMARY KEY,
    doctor_user_id TEXT NOT NULL REFERENCES public.auth_users(id) ON DELETE CASCADE,
    storage_path TEXT NOT NULL UNIQUE,
    original_name TEXT NOT NULL,
    content_type TEXT NOT NULL CHECK (content_type IN ('application/pdf','image/jpeg','image/png')),
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected','superseded')),
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_doctor_verification_documents_doctor
    ON public.doctor_verification_documents(doctor_user_id, uploaded_at DESC);

CREATE TABLE IF NOT EXISTS public.doctor_verification_events (
    id TEXT PRIMARY KEY,
    doctor_user_id TEXT NOT NULL REFERENCES public.auth_users(id) ON DELETE CASCADE,
    actor_user_id TEXT REFERENCES public.auth_users(id) ON DELETE SET NULL,
    action TEXT NOT NULL CHECK (action IN ('approved','rejected','additional_documents','suspended','resubmitted')),
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_doctor_verification_events_doctor
    ON public.doctor_verification_events(doctor_user_id, created_at DESC);

ALTER TABLE public.doctor_verification_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.doctor_verification_events ENABLE ROW LEVEL SECURITY;

-- Migration 007 omitted 'rejected' although the API supports rejecting requests.
-- Keep the historical audit status and allow the existing reject endpoint.
DO $$
DECLARE constraint_row RECORD;
BEGIN
    IF to_regclass('public.patient_doctor_assignments') IS NOT NULL THEN
        FOR constraint_row IN
            SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.patient_doctor_assignments'::regclass
              AND contype = 'c'
              AND pg_get_constraintdef(oid) ILIKE '%status%'
        LOOP
            EXECUTE format('ALTER TABLE public.patient_doctor_assignments DROP CONSTRAINT %I', constraint_row.conname);
        END LOOP;
        ALTER TABLE public.patient_doctor_assignments
            ADD CONSTRAINT patient_doctor_assignments_status_check
            CHECK (status IN ('requested','active','revoked','rejected'));
    END IF;
END $$;

COMMIT;
