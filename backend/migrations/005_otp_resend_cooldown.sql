-- Persist OTP request timing so failed email delivery cannot reset the
-- server-enforced resend cooldown. Existing challenges remain valid.
ALTER TABLE email_otps
    ADD COLUMN IF NOT EXISTS requested_at TIMESTAMPTZ;

UPDATE email_otps
SET requested_at = expires_at - INTERVAL '10 minutes'
WHERE requested_at IS NULL;
