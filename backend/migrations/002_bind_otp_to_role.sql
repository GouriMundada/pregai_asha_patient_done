-- Bind each registration code to the role selected when it was issued.
-- Existing pending codes have no role and must be requested again.
ALTER TABLE email_otps
    ADD COLUMN IF NOT EXISTS role TEXT;

ALTER TABLE email_otps
    ADD CONSTRAINT email_otps_role_check
    CHECK (role IS NULL OR role IN ('patient', 'doctor', 'asha_worker'));
