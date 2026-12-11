"""ORM mappings for the existing cloud schema.

These mappings never call create_all(): schema ownership remains with the
database/Supabase team. They are used only when DATABASE_URL is configured.
"""
from flask_sqlalchemy import SQLAlchemy

db = SQLAlchemy()


class SerializableMixin:
    def to_dict(self):
        result = {}
        for column in self.__table__.columns:
            value = getattr(self, column.name)
            result[column.name] = value.isoformat() if hasattr(value, "isoformat") else value
        return result


class Patient(SerializableMixin, db.Model):
    __tablename__ = "patients"
    id = db.Column(db.Text, primary_key=True)
    name = db.Column(db.Text, nullable=False)
    email = db.Column(db.Text)
    age = db.Column(db.Integer, nullable=False)
    phone = db.Column(db.Text, nullable=False)
    address = db.Column(db.Text, nullable=False)
    preferred_language = db.Column(db.Text, nullable=False)
    emergency_contact_name = db.Column(db.Text)
    emergency_contact_phone = db.Column(db.Text)
    emergency_contact_relationship = db.Column(db.Text)
    notes = db.Column(db.Text)
    created_at = db.Column(db.DateTime)
    updated_at = db.Column(db.DateTime)
    sync_status = db.Column(db.Text)
    auth_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id"))
    created_by_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id"))
    assigned_doctor_id = db.Column(db.Text, db.ForeignKey("auth_users.id"))


class PatientDoctorAssignment(SerializableMixin, db.Model):
    """Auditable requests and grants for doctor access to a patient."""
    __tablename__ = "patient_doctor_assignments"
    id = db.Column(db.Text, primary_key=True)
    patient_id = db.Column(db.Text, db.ForeignKey("patients.id", ondelete="CASCADE"), nullable=False, index=True)
    doctor_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id"), nullable=False, index=True)
    assigned_by_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id"), nullable=False)
    status = db.Column(db.Text, nullable=False)
    reason = db.Column(db.Text)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False)
    updated_at = db.Column(db.DateTime(timezone=True), nullable=False)


class PregnancyRecord(SerializableMixin, db.Model):
    __tablename__ = "pregnancy_records"
    id = db.Column(db.Text, primary_key=True)
    patient_id = db.Column(db.Text, nullable=False)
    lmp = db.Column(db.Date)
    gestational_age_weeks = db.Column(db.Integer)
    edd = db.Column(db.Date)
    gravidity = db.Column(db.Integer)
    parity = db.Column(db.Integer)
    pregnancy_type = db.Column(db.Text)
    previous_preeclampsia = db.Column(db.Integer)
    previous_gestational_diabetes = db.Column(db.Integer)
    previous_c_section = db.Column(db.Integer)
    created_at = db.Column(db.DateTime)
    updated_at = db.Column(db.DateTime)
    sync_status = db.Column(db.Text)


class AncVisit(SerializableMixin, db.Model):
    __tablename__ = "anc_visits"
    id = db.Column(db.Text, primary_key=True)
    patient_id = db.Column(db.Text, nullable=False)
    pregnancy_id = db.Column(db.Text, nullable=False)
    visit_date = db.Column(db.Date)
    visit_number = db.Column(db.Integer)
    gestational_age_weeks = db.Column(db.Integer)
    systolic_bp = db.Column(db.Integer)
    diastolic_bp = db.Column(db.Integer)
    maternal_heart_rate = db.Column(db.Integer)
    fetal_heart_rate = db.Column(db.Integer)
    weight = db.Column(db.Float)
    temperature = db.Column(db.Float)
    hemoglobin = db.Column(db.Float)
    urine_protein = db.Column(db.Text)
    blood_glucose = db.Column(db.Float)
    blood_glucose_type = db.Column(db.Text)
    symptoms = db.Column(db.Text)
    decreased_fetal_movement = db.Column(db.Integer)
    severe_headache_blurred_vision = db.Column(db.Integer)
    epigastric_ruq_pain = db.Column(db.Integer)
    vaginal_bleeding = db.Column(db.Integer)
    fluid_leakage = db.Column(db.Integer)
    notes = db.Column(db.Text)
    created_at = db.Column(db.DateTime)
    updated_at = db.Column(db.DateTime)
    sync_status = db.Column(db.Text)


class RiskAssessment(SerializableMixin, db.Model):
    __tablename__ = "risk_assessments"
    id = db.Column(db.Text, primary_key=True)
    patient_id = db.Column(db.Text)
    pregnancy_id = db.Column(db.Text)
    anc_visit_id = db.Column(db.Text)
    risk_level = db.Column(db.Text)
    risk_reason = db.Column(db.Text)
    recommendation = db.Column(db.Text)
    rule_set_version = db.Column(db.Text)
    rules_applied = db.Column(db.Text)
    assessed_at = db.Column(db.DateTime)
    created_at = db.Column(db.DateTime)
    updated_at = db.Column(db.DateTime)
    sync_status = db.Column(db.Text)


class NutritionPreference(SerializableMixin, db.Model):
    """Patient-owned dietary preferences for educational meal suggestions."""
    __tablename__ = "nutrition_preferences"
    patient_id = db.Column(db.Text, db.ForeignKey("patients.id", ondelete="CASCADE"), primary_key=True)
    budget_category = db.Column(db.Text)
    daily_budget_inr = db.Column(db.Float)
    budget_period = db.Column(db.Text, nullable=False, default="daily")
    dietary_pattern = db.Column(db.Text, nullable=False)
    allergies = db.Column(db.Text, nullable=False, default="")
    restrictions = db.Column(db.Text, nullable=False, default="")
    foods_to_avoid = db.Column(db.Text, nullable=False, default="")
    preferred_language = db.Column(db.Text, nullable=False, default="English")
    food_preferences = db.Column(db.Text, nullable=False, default="[]")
    locally_available_foods = db.Column(db.Text, nullable=False, default="[]")
    updated_at = db.Column(db.DateTime(timezone=True), nullable=False)


class AuthUser(db.Model):
    """Server-owned identity for patient and care-team accounts."""
    __tablename__ = "auth_users"
    id = db.Column(db.Text, primary_key=True)
    full_name = db.Column(db.Text, nullable=False)
    email = db.Column(db.Text, nullable=False, unique=True, index=True)
    password_hash = db.Column(db.Text, nullable=False)
    role = db.Column(db.Text, nullable=False, default="patient")
    email_verified = db.Column(db.Boolean, nullable=False, default=False)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False)


class DoctorProfile(SerializableMixin, db.Model):
    """Professional details and approval state for a Doctor identity."""
    __tablename__ = "doctor_profiles"
    user_id = db.Column(db.Text, db.ForeignKey("auth_users.id", ondelete="CASCADE"), primary_key=True)
    phone = db.Column(db.Text)
    hospital_or_clinic = db.Column(db.Text)
    specialization = db.Column(db.Text)
    qualification = db.Column(db.Text)
    location = db.Column(db.Text)
    profile_photo_path = db.Column(db.Text)
    medical_registration_number = db.Column(db.Text)
    state_medical_council = db.Column(db.Text)
    registration_year = db.Column(db.Integer)
    years_experience = db.Column(db.Integer)
    additional_qualifications = db.Column(db.Text)
    clinic_type = db.Column(db.Text)
    address = db.Column(db.Text)
    state = db.Column(db.Text)
    district = db.Column(db.Text)
    city = db.Column(db.Text)
    locality = db.Column(db.Text)
    pin_code = db.Column(db.Text)
    consultation_timings = db.Column(db.Text)
    working_days = db.Column(db.Text)
    consultation_fees = db.Column(db.Numeric(10, 2))
    languages_spoken = db.Column(db.Text)
    services_offered = db.Column(db.Text)
    profile_completion = db.Column(db.Integer, nullable=False, default=0)
    approval_status = db.Column(db.Text, nullable=False, default="pending")
    is_active = db.Column(db.Boolean, nullable=False, default=True)
    reviewed_by_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id", ondelete="SET NULL"))
    reviewed_at = db.Column(db.DateTime(timezone=True))
    created_at = db.Column(db.DateTime(timezone=True), nullable=False)


class DoctorVerificationDocument(SerializableMixin, db.Model):
    __tablename__ = "doctor_verification_documents"
    id = db.Column(db.Text, primary_key=True)
    doctor_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id", ondelete="CASCADE"), nullable=False, index=True)
    storage_path = db.Column(db.Text, nullable=False, unique=True)
    original_name = db.Column(db.Text, nullable=False)
    content_type = db.Column(db.Text, nullable=False)
    status = db.Column(db.Text, nullable=False, default="pending")
    uploaded_at = db.Column(db.DateTime(timezone=True), nullable=False)


class DoctorVerificationEvent(SerializableMixin, db.Model):
    __tablename__ = "doctor_verification_events"
    id = db.Column(db.Text, primary_key=True)
    doctor_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id", ondelete="CASCADE"), nullable=False, index=True)
    actor_user_id = db.Column(db.Text, db.ForeignKey("auth_users.id", ondelete="SET NULL"))
    action = db.Column(db.Text, nullable=False)
    reason = db.Column(db.Text)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False)


class EmailOtp(db.Model):
    __tablename__ = "email_otps"
    email = db.Column(db.Text, primary_key=True)
    code_hash = db.Column(db.Text, nullable=False)
    role = db.Column(db.Text, nullable=True)
    expires_at = db.Column(db.DateTime(timezone=True), nullable=False)
    requested_at = db.Column(db.DateTime(timezone=True), nullable=True)
    attempts = db.Column(db.Integer, nullable=False, default=0)


class PasswordResetToken(db.Model):
    __tablename__ = "password_reset_tokens"
    id = db.Column(db.Text, primary_key=True)
    user_id = db.Column(db.Text, db.ForeignKey("auth_users.id", ondelete="CASCADE"), nullable=False, index=True)
    token_hash = db.Column(db.Text, nullable=False, unique=True)
    created_at = db.Column(db.DateTime(timezone=True), nullable=False)
    expires_at = db.Column(db.DateTime(timezone=True), nullable=False)
    consumed_at = db.Column(db.DateTime(timezone=True))


class PasswordResetRateLimit(db.Model):
    __tablename__ = "password_reset_rate_limits"
    key_hash = db.Column(db.Text, primary_key=True)
    window_started_at = db.Column(db.DateTime(timezone=True), nullable=False)
    request_count = db.Column(db.Integer, nullable=False, default=0)
