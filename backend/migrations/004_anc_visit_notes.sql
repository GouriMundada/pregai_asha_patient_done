-- Preserve clinician/ASHA observations recorded with an ANC visit.
ALTER TABLE anc_visits
    ADD COLUMN IF NOT EXISTS notes TEXT;
