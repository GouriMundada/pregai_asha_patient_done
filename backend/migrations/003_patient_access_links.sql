-- Additive access links for patient records. Existing rows remain unchanged
-- and unlinked until an authorized user explicitly links or assigns them.
ALTER TABLE patients
    ADD COLUMN IF NOT EXISTS auth_user_id TEXT REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE patients
    ADD COLUMN IF NOT EXISTS email TEXT;

ALTER TABLE patients
    ADD COLUMN IF NOT EXISTS created_by_user_id TEXT REFERENCES auth_users(id) ON DELETE SET NULL;

ALTER TABLE patients
    ADD COLUMN IF NOT EXISTS assigned_doctor_id TEXT REFERENCES auth_users(id) ON DELETE SET NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_patients_auth_user_id
    ON patients (auth_user_id)
    WHERE auth_user_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_patients_normalized_email
    ON patients (lower(email))
    WHERE email IS NOT NULL AND btrim(email) <> '';

CREATE INDEX IF NOT EXISTS ix_patients_created_by_user_id
    ON patients (created_by_user_id);

CREATE INDEX IF NOT EXISTS ix_patients_assigned_doctor_id
    ON patients (assigned_doctor_id);
