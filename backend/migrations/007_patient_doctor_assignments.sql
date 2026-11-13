-- Preserve assignment requests, grants, and revocations as an audit history.
CREATE TABLE IF NOT EXISTS patient_doctor_assignments (
    id TEXT PRIMARY KEY,
    patient_id TEXT NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
    doctor_user_id TEXT NOT NULL REFERENCES auth_users(id),
    assigned_by_user_id TEXT NOT NULL REFERENCES auth_users(id),
    status TEXT NOT NULL CHECK (status IN ('requested', 'active', 'revoked')),
    reason TEXT,
    created_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_patient_doctor_assignments_patient
    ON patient_doctor_assignments(patient_id, created_at);
CREATE INDEX IF NOT EXISTS ix_patient_doctor_assignments_doctor
    ON patient_doctor_assignments(doctor_user_id, status);
