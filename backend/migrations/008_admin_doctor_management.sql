-- Stage 1: Admin accounts and Doctor professional profiles/approval.
-- Additive only. Run after verifying the target Supabase schema, in a
-- reviewed non-production migration workflow before any production rollout.
BEGIN;

DO $$
BEGIN
    IF to_regclass('public.auth_users') IS NULL THEN
        RAISE EXCEPTION 'Expected public.auth_users table was not found';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'auth_users'
          AND column_name = 'role'
    ) OR NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'auth_users'
          AND column_name = 'password_hash'
    ) THEN
        RAISE EXCEPTION 'auth_users does not match the expected identity schema';
    END IF;
END $$;

-- Migration 001 creates this PostgreSQL check constraint under this name.
-- If the live schema differs, this migration must stop for manual review.
ALTER TABLE public.auth_users
    DROP CONSTRAINT IF EXISTS auth_users_role_check;
ALTER TABLE public.auth_users
    ADD CONSTRAINT auth_users_role_check
    CHECK (role IN ('patient', 'doctor', 'asha_worker', 'admin'));

CREATE TABLE IF NOT EXISTS public.doctor_profiles (
    user_id TEXT PRIMARY KEY REFERENCES public.auth_users(id) ON DELETE CASCADE,
    phone TEXT,
    hospital_or_clinic TEXT,
    specialization TEXT,
    qualification TEXT,
    location TEXT,
    approval_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (approval_status IN ('pending', 'approved', 'rejected', 'legacy')),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    reviewed_by_user_id TEXT REFERENCES public.auth_users(id) ON DELETE SET NULL,
    reviewed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS ix_doctor_profiles_approval_status
    ON public.doctor_profiles (approval_status, created_at);

-- The Flask API accesses the database server-side. With no client policies,
-- row-level security keeps direct client roles from reading this profile data.
ALTER TABLE public.doctor_profiles ENABLE ROW LEVEL SECURITY;

-- Existing Doctor identities and password hashes are preserved. Legacy status
-- keeps their existing access until an Admin explicitly reviews them.
INSERT INTO public.doctor_profiles (user_id, approval_status, is_active, created_at)
SELECT id, 'legacy', TRUE, created_at
FROM public.auth_users
WHERE role = 'doctor'
ON CONFLICT (user_id) DO NOTHING;

COMMIT;
