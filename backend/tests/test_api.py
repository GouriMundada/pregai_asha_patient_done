import sys
import hashlib
import io
from pathlib import Path
import unittest
from unittest.mock import patch
from flask_jwt_extended import decode_token
from sqlalchemy import text

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))
from app import create_app
from config import TestConfig
from models import (
    AuthUser,
    DoctorProfile,
    DoctorVerificationEvent,
    db,
    EmailOtp,
    PasswordResetToken,
    Patient,
    PatientDoctorAssignment,
    PregnancyRecord,
    RiskAssessment,
    NutritionPreference,
    AncVisit,
)
from werkzeug.security import check_password_hash, generate_password_hash
from datetime import datetime, timedelta, timezone
from sqlalchemy.exc import IntegrityError, OperationalError, ProgrammingError, SQLAlchemyError
from services.storage import StorageUnavailable


class AuthTestConfig(TestConfig):
    DATABASE_URL = "sqlite://"
    SQLALCHEMY_DATABASE_URI = "sqlite://"
    SECRET_KEY = "test-secret-key-for-unit-tests-only"
    JWT_SECRET_KEY = "test-jwt-secret-key-for-unit-tests-only"
    SMTP_HOST = "smtp.test"
    SMTP_USERNAME = "test"
    SMTP_PASSWORD = "test"
    SMTP_FROM_EMAIL = "no-reply@test"


class NoCloudTestConfig(TestConfig):
    # Test fail-closed behavior deterministically even when a developer's
    # shell or ignored .env file supplies a DATABASE_URL.
    DATABASE_URL = None
    SQLALCHEMY_DATABASE_URI = None


def payload(age=26, systolic_bp=118, diastolic_bp=76, hemoglobin=12.1):
    return {
        "patient": {"name": "Test Patient", "age": age, "phone": "9999999999", "address": "Village", "preferred_language": "English"},
        "pregnancy": {"gestational_age_weeks": 24, "pregnancy_type": "singleton", "previous_preeclampsia": False, "previous_gestational_diabetes": False, "previous_c_section": False},
        "anc_visit": {"systolic_bp": systolic_bp, "diastolic_bp": diastolic_bp, "maternal_heart_rate": 78, "fetal_heart_rate": 140, "hemoglobin": hemoglobin, "blood_glucose": 88, "blood_glucose_type": "fasting", "urine_protein": "Negative", "decreased_fetal_movement": False, "severe_headache_blurred_vision": False, "epigastric_ruq_pain": False, "vaginal_bleeding": False, "fluid_leakage": False},
    }


class ApiTests(unittest.TestCase):
    def setUp(self):
        self.client = create_app(NoCloudTestConfig).test_client()

    def test_auth_not_configured_fails_closed(self):
        # Include all required request fields so this exercises the intended
        # missing-database response, independent of auth payload validation.
        response = self.client.post("/api/auth/login", json={"email":"x@y.com", "password":"x", "role":"patient"})
        self.assertEqual(response.status_code, 503)

    def test_health(self):
        response = self.client.get("/api/health")
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json["status"], "error")
        self.assertIn("database is not configured", response.json["message"])

    def test_patients_requires_configured_cloud_store(self):
        response = self.client.get("/api/patients")
        self.assertEqual(response.status_code, 503)

    def test_patient_create_fails_closed_without_database(self):
        response = self.client.post("/api/patients", json=payload()["patient"])
        self.assertEqual(response.status_code, 503)

    def test_patient_create_without_auth_database_fails_closed(self):
        response = self.client.post("/api/patients", json={"age": -1})
        # This protected endpoint must authenticate before inspecting patient
        # data. Authorized validation is covered in AuthApiTests below.
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json["status"], "error")

    def test_risk_assessment_fails_closed_without_auth_database(self):
        response = self.client.post("/api/risk-assessment", json={"patient_id":"not-authorized"})
        self.assertEqual(response.status_code, 503)


class AuthApiTests(unittest.TestCase):
    def setUp(self):
        self.app = create_app(AuthTestConfig)
        self.ctx = self.app.app_context()
        self.ctx.push()
        db.create_all()
        self.client = self.app.test_client()

    def tearDown(self):
        db.session.remove()
        db.drop_all()
        self.ctx.pop()

    def test_health_checks_the_configured_database(self):
        response = self.client.get("/api/health")
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json["data"]["database_available"])

    def test_health_reports_database_query_failure_as_unavailable(self):
        with patch(
            "app.db.session.execute",
            side_effect=OperationalError("SELECT 1", {}, Exception("offline")),
        ):
            response = self.client.get("/api/health")
        self.assertEqual(response.status_code, 503)
        self.assertNotIn("offline", response.get_data(as_text=True))

    def add_otp(self, email="person@example.com", code="123456", role="patient", expires_at=None):
        db.session.add(EmailOtp(email=email, code_hash=generate_password_hash(code), role=role, expires_at=expires_at or datetime.now(timezone.utc) + timedelta(minutes=5), attempts=0))
        db.session.commit()

    def register(self, email="person@example.com", code="123456", password="secure-pass-123", role="patient"):
        return self.client.post("/api/auth/register", json={"full_name":"Test Person", "email":email, "password":password, "otp":code, "role":role})

    def create_user(self, email="person@example.com", password="secure-pass-123", role="patient"):
        self.add_otp(email=email, role=role)
        response = self.register(email=email, password=password, role=role)
        self.assertEqual(response.status_code, 201)
        user = AuthUser.query.filter_by(email=email).one()
        if role == "doctor":
            DoctorProfile.query.filter_by(user_id=user.id).update({"approval_status": "approved"})
            db.session.commit()
        return user

    def create_admin(self, email="admin@example.com", password="secure-pass-123"):
        user = AuthUser(
            id="admin-test-id", full_name="Test Admin", email=email,
            password_hash=generate_password_hash(password), role="admin",
            email_verified=True, created_at=datetime.now(timezone.utc),
        )
        db.session.add(user)
        db.session.commit()
        return user

    def complete_demo_doctor_profile(self, profile):
        values = {
            "phone": "+91 98765 43210",
            "qualification": "MBBS",
            "specialization": "Obstetrics",
            "years_experience": 10,
            "hospital_or_clinic": "Rural Clinic",
            "clinic_type": "Clinic",
            "address": "Main Road",
            "state": "Maharashtra",
            "district": "Pune",
            "city": "Pune",
            "pin_code": "411001",
            "consultation_timings": "9am to 1pm",
            "working_days": '["Monday"]',
            "languages_spoken": '["Hindi"]',
            "services_offered": '["ANC"]',
        }
        for field, value in values.items():
            setattr(profile, field, value)
        profile.profile_completion = 100

    def auth_headers(self, user):
        login = self.client.post("/api/auth/login", json={
            "email": user.email, "password": "secure-pass-123", "role": user.role,
        })
        self.assertEqual(login.status_code, 200)
        return {"Authorization": f"Bearer {login.json['data']['access_token']}"}

    def test_patient_sync_storage_503_logs_safe_database_diagnostics(self):
        worker = self.create_user(
            email="sync-diagnostics-worker@example.com", role="asha_worker"
        )
        body = {
            "name": "Diagnostic Patient Name",
            "age": 26,
            "phone": "9876543210",
            "address": "Diagnostic Village",
            "preferred_language": "English",
        }

        def fail_create(*_args, **_kwargs):
            try:
                raise IntegrityError(
                    "INSERT INTO patients", body,
                    RuntimeError(
                        "duplicate key for Diagnostic Patient Name "
                        "9876543210 access_token=diagnostic-worker-secret"
                    ),
                )
            except IntegrityError as cause:
                raise StorageUnavailable(
                    "Cloud database is unavailable or rejected the supplied data."
                ) from cause

        with patch("routes.patient_routes.create_item", side_effect=fail_create):
            with self.assertLogs(self.app.logger, level="ERROR") as captured:
                response = self.client.put(
                    "/api/patients/diagnostic-patient-id",
                    headers=self.auth_headers(worker),
                    json=body,
                )

        self.assertEqual(response.status_code, 503)
        log = "\n".join(captured.output)
        self.assertIn("source=storage_errors", log)
        self.assertIn("StorageUnavailable -> IntegrityError", log)
        self.assertIn("traceback_frames=", log)
        self.assertNotIn(body["name"], log)
        self.assertNotIn(body["phone"], log)
        self.assertNotIn("diagnostic-worker-secret", log)
        self.assertNotIn(worker.email, log)

    def test_asha_patient_put_normalizes_absent_email_and_preserves_real_emails(self):
        worker = self.create_user(
            email="offline-email-normalization-worker@example.com",
            role="asha_worker",
        )
        headers = self.auth_headers(worker)
        base = {
            "name": "Offline Patient",
            "age": 28,
            "phone": "9876543210",
            "address": "Village A",
            "preferred_language": "Hindi",
        }

        # Both a JSON null (the normal Flutter payload) and the legacy literal
        # "none" become SQL NULL; retrying a stable ID updates, not duplicates.
        for patient_id, email_value in (
            ("offline-no-email-null", None),
            ("offline-no-email-placeholder", "none"),
        ):
            body = {**base, "email": email_value}
            created = self.client.put(
                f"/api/patients/{patient_id}", headers=headers, json=body
            )
            self.assertEqual(created.status_code, 201, created.json)
            saved = Patient.query.filter_by(id=patient_id).one()
            self.assertIsNone(saved.email)
            retried = self.client.put(
                f"/api/patients/{patient_id}", headers=headers, json=body
            )
            self.assertEqual(retried.status_code, 200, retried.json)
            self.assertEqual(Patient.query.filter_by(id=patient_id).count(), 1)

        for patient_id, address in (
            ("offline-valid-email-a", "patient-a@example.test"),
            ("offline-valid-email-b", "patient-b@example.test"),
        ):
            response = self.client.put(
                f"/api/patients/{patient_id}",
                headers=headers,
                json={**base, "email": address},
            )
            self.assertEqual(response.status_code, 201, response.json)
            self.assertEqual(
                Patient.query.filter_by(id=patient_id).one().email, address
            )

        duplicate = self.client.put(
            "/api/patients/offline-duplicate-email",
            headers=headers,
            json={**base, "email": "PATIENT-A@example.test"},
        )
        self.assertEqual(duplicate.status_code, 409)
        self.assertIsNone(Patient.query.filter_by(
            id="offline-duplicate-email"
        ).first())

    def test_patient_put_retry_preserves_existing_email_and_doctor_assignment(self):
        worker = self.create_user(
            email="offline-retry-worker@example.com", role="asha_worker"
        )
        doctor = self.create_user(
            email="offline-retry-doctor@example.com", role="doctor"
        )
        DoctorProfile.query.filter_by(user_id=doctor.id).update(
            {"approval_status": "legacy"}
        )
        db.session.commit()
        patient_id = "offline-retry-stable-patient-id"
        headers = self.auth_headers(worker)
        body = {
            "name": "Stable Offline Patient",
            "age": 29,
            "phone": "9876543211",
            "address": "Village B",
            "preferred_language": "English",
            "email": "stable@example.test",
            "assigned_doctor_id": doctor.id,
        }
        created = self.client.put(
            f"/api/patients/{patient_id}", headers=headers, json=body
        )
        self.assertEqual(created.status_code, 201, created.json)
        retried = self.client.put(
            f"/api/patients/{patient_id}",
            headers=headers,
            json={**body, "email": None, "assigned_doctor_id": None},
        )
        self.assertEqual(retried.status_code, 200, retried.json)
        saved = Patient.query.filter_by(id=patient_id).one()
        self.assertEqual(saved.email, "stable@example.test")
        self.assertEqual(saved.assigned_doctor_id, doctor.id)
        self.assertEqual(Patient.query.filter_by(id=patient_id).count(), 1)

        legacy = Patient(
            id="legacy-none-email-patient",
            name="Legacy Offline Patient",
            age=27,
            phone="9876543212",
            address="Village C",
            preferred_language="English",
            email="none",
            created_by_user_id=worker.id,
        )
        db.session.add(legacy)
        db.session.commit()
        normalized = self.client.put(
            "/api/patients/legacy-none-email-patient",
            headers=headers,
            json={
                "name": "Legacy Offline Patient",
                "age": 27,
                "phone": "9876543212",
                "address": "Village C",
                "preferred_language": "English",
                "email": "none",
            },
        )
        self.assertEqual(normalized.status_code, 200, normalized.json)
        self.assertIsNone(legacy.email)

    def test_patient_sync_authorization_503_logs_exception_class_and_frames(self):
        worker = self.create_user(
            email="sync-auth-diagnostics-worker@example.com", role="asha_worker"
        )
        headers = self.auth_headers(worker)
        with patch(
            "services.authorization.db.session.get",
            side_effect=OperationalError(
                "SELECT auth_users", {}, RuntimeError("database connection failed")
            ),
        ):
            with self.assertLogs(self.app.logger, level="ERROR") as captured:
                response = self.client.put(
                    "/api/patients/auth-diagnostic-patient",
                    headers=headers,
                    json={"name": "Patient Name", "age": 26},
                )

        self.assertEqual(response.status_code, 503)
        log = "\n".join(captured.output)
        self.assertIn("source=authorization", log)
        self.assertIn("OperationalError", log)
        self.assertIn("traceback_frames=", log)
        self.assertNotIn(headers["Authorization"].removeprefix("Bearer "), log)

    def test_patient_nutrition_preferences_are_patient_scoped_and_syncable(self):
        owner = self.create_user(email="nutrition-owner@example.com")
        other = self.create_user(email="nutrition-other@example.com")
        worker = self.create_user(email="nutrition-worker@example.com", role="asha_worker")
        patient = Patient(id="nutrition-owner-patient", name="Owner", age=25,
                          phone="9999999999", address="Village", preferred_language="Hindi",
                          auth_user_id=owner.id, created_by_user_id=worker.id)
        db.session.add(patient)
        db.session.commit()
        body = {
            "patient_id": patient.id, "budget_category": "medium", "daily_budget_inr": None,
            "budget_period": "daily", "dietary_pattern": "vegan", "allergies": "peanuts",
            "restrictions": "", "foods_to_avoid": "milk", "preferred_language": "Hindi",
            "food_preferences": '["Lentils (Dal)"]', "locally_available_foods": '[]',
            "updated_at": datetime.now(timezone.utc).isoformat(),
        }
        owner_headers = self.auth_headers(owner)
        saved = self.client.put(f"/api/patients/{patient.id}/nutrition-preferences",
                                headers=owner_headers, json=body)
        self.assertEqual(saved.status_code, 200)
        self.assertEqual(saved.json["data"]["dietary_pattern"], "vegan")
        self.assertEqual(NutritionPreference.query.filter_by(patient_id=patient.id).count(), 1)
        self.assertEqual(self.client.get(f"/api/patients/{patient.id}/nutrition-preferences",
                                         headers=owner_headers).json["data"]["preference"]["allergies"], "peanuts")
        denied = self.client.get(f"/api/patients/{patient.id}/nutrition-preferences",
                                 headers=self.auth_headers(other))
        self.assertEqual(denied.status_code, 404)
        mismatched = dict(body, patient_id="another-patient")
        rejected = self.client.put(f"/api/patients/{patient.id}/nutrition-preferences",
                                   headers=self.auth_headers(worker), json=mismatched)
        self.assertEqual(rejected.status_code, 400)

    def test_profile_requires_auth_and_exposes_registered_identity(self):
        user = self.create_user(role="doctor")
        self.assertEqual(self.client.get("/api/auth/me").status_code, 401)
        response = self.client.get("/api/auth/me", headers=self.auth_headers(user))
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["data"]["user"], {
            "full_name": "Test Person", "email": user.email, "role": "doctor",
            "phone": None, "address": None,
        })

    def test_profile_update_changes_name_but_not_email_or_role(self):
        user = self.create_user(role="asha_worker")
        headers = self.auth_headers(user)
        updated = self.client.put("/api/auth/me", headers=headers, json={"full_name": "Priya Sharma"})
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.json["data"]["user"]["full_name"], "Priya Sharma")
        self.assertEqual(user.email, "person@example.com")
        denied = self.client.put("/api/auth/me", headers=headers, json={"role": "doctor"})
        self.assertEqual(denied.status_code, 400)

    def test_patient_profile_reads_and_updates_only_linked_contact(self):
        user = self.create_user(role="patient")
        patient = Patient(
            id="profile-patient", name="Test Person", age=28,
            phone="9999999999", address="Village", preferred_language="Hindi",
            auth_user_id=user.id,
        )
        db.session.add(patient)
        db.session.commit()
        headers = self.auth_headers(user)
        response = self.client.get("/api/auth/me", headers=headers)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["data"]["user"]["phone"], "9999999999")
        updated = self.client.put("/api/auth/me", headers=headers,
                                  json={"full_name": "Priya Sharma", "phone": "8888888888"})
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(patient.phone, "8888888888")

    def test_patient_reads_own_official_anc_records_but_cannot_write_them(self):
        patient_user = self.create_user(email="patient-health-records@example.com")
        other_patient = self.create_user(email="other-health-records@example.com")
        worker = self.create_user(email="worker-health-records@example.com", role="asha_worker")
        patient = Patient(
            id="official-health-record-patient", name="Health Records Patient",
            age=28, phone="9876543210", address="Village",
            preferred_language="Hindi", auth_user_id=patient_user.id,
            created_by_user_id=worker.id,
        )
        pregnancy_id = "official-health-record-pregnancy"
        pregnancy = PregnancyRecord(
            id=pregnancy_id, patient_id=patient.id,
            lmp=datetime.now(timezone.utc).date() - timedelta(weeks=24),
            gestational_age_weeks=24, gravidity=1, parity=0,
        )
        other_patient_record = Patient(
            id="other-official-health-record-patient",
            name="Other Health Records Patient", age=29,
            phone="9876543211", address="Other Village",
            preferred_language="Hindi", auth_user_id=other_patient.id,
            created_by_user_id=worker.id,
        )
        other_pregnancy = PregnancyRecord(
            id="other-official-health-record-pregnancy",
            patient_id=other_patient_record.id,
            lmp=datetime.now(timezone.utc).date() - timedelta(weeks=20),
            gestational_age_weeks=20, gravidity=1, parity=0,
        )
        db.session.add_all([patient, pregnancy, other_patient_record, other_pregnancy])
        db.session.commit()

        worker_headers = self.auth_headers(worker)
        saved_visit = self.client.post(
            f"/api/pregnancies/{pregnancy_id}/visits",
            headers=worker_headers,
            json={
                "visit_date": datetime.now(timezone.utc).date().isoformat(),
                "visit_number": 1,
                "gestational_age_weeks": 24,
                "systolic_bp": 118,
                "diastolic_bp": 76,
                "notes": "Official ASHA checkup note",
            },
        )
        self.assertEqual(saved_visit.status_code, 201)
        visit_id = saved_visit.json["data"]["id"]
        other_saved_visit = self.client.post(
            f"/api/pregnancies/{other_pregnancy.id}/visits",
            headers=worker_headers,
            json={
                "visit_date": datetime.now(timezone.utc).date().isoformat(),
                "visit_number": 1,
                "gestational_age_weeks": 20,
                "systolic_bp": 120,
                "diastolic_bp": 80,
                "notes": "Other patient's private checkup note",
            },
        )
        self.assertEqual(other_saved_visit.status_code, 201)

        patient_headers = self.auth_headers(patient_user)
        health_record = self.client.get("/api/patients/me", headers=patient_headers)
        self.assertEqual(health_record.status_code, 200)
        self.assertEqual(
            health_record.json["data"]["patient"]["id"], patient.id
        )
        self.assertEqual(
            [item["id"] for item in health_record.json["data"]["patient"]["anc_visits"]],
            [visit_id],
        )
        self.assertEqual(
            health_record.json["data"]["patient"]["anc_visits"][0]["notes"],
            "Official ASHA checkup note",
        )
        self.assertEqual(
            self.client.get(
                f"/api/anc-visits/{visit_id}",
                headers=self.auth_headers(other_patient),
            ).status_code,
            404,
        )
        self.assertEqual(
            self.client.post(
                f"/api/pregnancies/{pregnancy_id}/visits",
                headers=patient_headers,
                json={
                    "visit_date": datetime.now(timezone.utc).date().isoformat(),
                    "visit_number": 2,
                    "gestational_age_weeks": 25,
                    "systolic_bp": 118,
                    "diastolic_bp": 76,
                },
            ).status_code,
            403,
        )
        self.assertEqual(
            self.client.put(
                f"/api/anc-visits/{visit_id}",
                headers=patient_headers,
                json={"notes": "Patient cannot edit official records"},
            ).status_code,
            403,
        )
        self.assertEqual(
            self.client.delete(
                f"/api/anc-visits/{visit_id}", headers=patient_headers
            ).status_code,
            405,
        )

    def test_doctor_anc_writes_require_active_patient_assignment(self):
        doctor = self.create_user(email="anc-assigned-doctor@example.com", role="doctor")
        other_doctor = self.create_user(
            email="anc-other-doctor@example.com", role="doctor"
        )
        worker = self.create_user(email="anc-owner-worker@example.com", role="asha_worker")
        other_worker = self.create_user(
            email="anc-other-worker@example.com", role="asha_worker"
        )
        today = datetime.now(timezone.utc).date()

        assigned = Patient(
            id="anc-active-assignment-patient", name="Assigned Patient", age=28,
            phone="9876543210", address="Village", preferred_language="Hindi",
            created_by_user_id=worker.id, assigned_doctor_id=doctor.id,
        )
        requested = Patient(
            id="anc-requested-assignment-patient", name="Requested Patient", age=29,
            phone="9876543211", address="Village", preferred_language="Hindi",
            created_by_user_id=worker.id,
        )
        other_assigned = Patient(
            id="anc-other-doctor-patient", name="Other Doctor Patient", age=30,
            phone="9876543212", address="Village", preferred_language="Hindi",
            created_by_user_id=worker.id, assigned_doctor_id=other_doctor.id,
        )
        pregnancies = [
            PregnancyRecord(
                id="anc-active-assignment-pregnancy", patient_id=assigned.id,
                lmp=today - timedelta(weeks=24), gestational_age_weeks=24,
            ),
            PregnancyRecord(
                id="anc-requested-assignment-pregnancy", patient_id=requested.id,
                lmp=today - timedelta(weeks=24), gestational_age_weeks=24,
            ),
            PregnancyRecord(
                id="anc-other-doctor-pregnancy", patient_id=other_assigned.id,
                lmp=today - timedelta(weeks=24), gestational_age_weeks=24,
            ),
        ]
        now = datetime.now(timezone.utc)
        assignments = [
            PatientDoctorAssignment(
                id="anc-active-assignment", patient_id=assigned.id,
                doctor_user_id=doctor.id, assigned_by_user_id=worker.id,
                status="active", created_at=now, updated_at=now,
            ),
            PatientDoctorAssignment(
                id="anc-requested-assignment", patient_id=requested.id,
                doctor_user_id=doctor.id, assigned_by_user_id=worker.id,
                status="requested", created_at=now, updated_at=now,
            ),
            PatientDoctorAssignment(
                id="anc-other-active-assignment", patient_id=other_assigned.id,
                doctor_user_id=other_doctor.id, assigned_by_user_id=worker.id,
                status="active", created_at=now, updated_at=now,
            ),
        ]
        db.session.add_all([assigned, requested, other_assigned, *pregnancies, *assignments])
        db.session.commit()

        doctor_headers = self.auth_headers(doctor)
        other_doctor_headers = self.auth_headers(other_doctor)
        visit_payload = {
            "visit_date": today.isoformat(), "visit_number": 1,
            "gestational_age_weeks": 24, "systolic_bp": 120,
            "diastolic_bp": 80,
        }
        created = self.client.put(
            "/api/anc-visits/doctor-assigned-visit",
            headers=doctor_headers,
            json={
                **visit_payload,
                "pregnancy_id": pregnancies[0].id,
            },
        )
        self.assertEqual(created.status_code, 201)
        self.assertEqual(created.json["data"]["patient_id"], assigned.id)

        self.assertEqual(
            self.client.post(
                f"/api/pregnancies/{pregnancies[1].id}/visits",
                headers=doctor_headers, json=visit_payload,
            ).status_code,
            404,
        )
        self.assertEqual(
            self.client.post(
                f"/api/pregnancies/{pregnancies[2].id}/visits",
                headers=doctor_headers, json=visit_payload,
            ).status_code,
            404,
        )
        self.assertEqual(
            self.client.put(
                "/api/anc-visits/doctor-assigned-visit",
                headers=other_doctor_headers,
                json={"notes": "Unassigned doctor must not edit"},
            ).status_code,
            404,
        )
        updated = self.client.put(
            "/api/anc-visits/doctor-assigned-visit",
            headers=doctor_headers,
            json={"notes": "Authorized doctor update"},
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.json["data"]["notes"], "Authorized doctor update")

        worker_created = self.client.post(
            f"/api/pregnancies/{pregnancies[1].id}/visits",
            headers=self.auth_headers(worker),
            json=visit_payload,
        )
        self.assertEqual(worker_created.status_code, 201)
        self.assertEqual(
            self.client.post(
                f"/api/pregnancies/{pregnancies[1].id}/visits",
                headers=self.auth_headers(other_worker),
                json={**visit_payload, "visit_number": 2},
            ).status_code,
            404,
        )

    def test_anc_upsert_persists_measurements_and_risk_uses_saved_values(self):
        worker = self.create_user(email="worker-anc-measurements@example.com", role="asha_worker")
        patient = Patient(
            id="anc-measurement-patient", name="Measured ANC Patient", age=28,
            phone="9876543210", address="Village", preferred_language="Hindi",
            created_by_user_id=worker.id,
        )
        today = datetime.now(timezone.utc).date()
        pregnancy = PregnancyRecord(
            id="anc-measurement-pregnancy", patient_id=patient.id,
            lmp=today - timedelta(weeks=24), edd=today + timedelta(weeks=16),
            gestational_age_weeks=24, gravidity=1, parity=0,
            pregnancy_type="singleton", previous_preeclampsia=False,
            previous_gestational_diabetes=False, previous_c_section=False,
            created_at=datetime.now(timezone.utc),
        )
        db.session.add_all([patient, pregnancy])
        db.session.commit()
        visit_payload = {
            "patient_id": patient.id,
            "pregnancy_id": pregnancy.id,
            "visit_date": today.isoformat(),
            "visit_number": 2,
            "gestational_age_weeks": 24,
            "systolic_bp": 130,
            "diastolic_bp": 85,
            "maternal_heart_rate": 82,
            "fetal_heart_rate": 140,
            "weight": 60.0,
            "temperature": 36.8,
            "hemoglobin": 10.5,
            "urine_protein": "Negative",
            "blood_glucose": 88.0,
            "blood_glucose_type": "fasting",
            "symptoms": ["nausea"],
            "decreased_fetal_movement": False,
            "severe_headache_blurred_vision": False,
            "epigastric_ruq_pain": False,
            "vaginal_bleeding": False,
            "fluid_leakage": False,
            "notes": "Recorded measurements",
        }
        headers = self.auth_headers(worker)
        saved = self.client.put(
            "/api/anc-visits/anc-measurement-visit",
            headers=headers, json=visit_payload,
        )
        self.assertEqual(saved.status_code, 201)
        saved_values = saved.json["data"]
        for field in (
            "visit_number", "gestational_age_weeks", "systolic_bp",
            "diastolic_bp", "maternal_heart_rate", "fetal_heart_rate",
            "weight", "temperature", "hemoglobin", "urine_protein",
            "blood_glucose", "blood_glucose_type", "decreased_fetal_movement",
            "severe_headache_blurred_vision", "epigastric_ruq_pain",
            "vaginal_bleeding", "fluid_leakage", "notes",
        ):
            self.assertEqual(saved_values[field], visit_payload[field], field)
        self.assertEqual(saved_values["symptoms"], '["nausea"]')

        patient_record = self.client.get(
            f"/api/patients/{patient.id}", headers=headers
        ).json["data"]["patient"]
        self.assertEqual(patient_record["anc_visits"][0]["weight"], 60.0)
        self.assertEqual(patient_record["anc_visits"][0]["hemoglobin"], 10.5)

        assessed = self.client.post(
            "/api/risk-assessment", headers=headers,
            json={"patient_id": patient.id},
        )
        self.assertEqual(assessed.status_code, 201)
        result = assessed.json["data"]
        self.assertEqual(result["assessment_status"], "complete")
        self.assertIn("Hemoglobin (10.5 g/dL)", " ".join(result["explanation"]))
        self.assertIn("Systolic BP (130 mmHg)", " ".join(result["explanation"]))

    def test_risk_assessment_reports_missing_anc_measurements_without_imputing(self):
        worker = self.create_user(email="worker-anc-missing@example.com", role="asha_worker")
        patient = Patient(
            id="anc-missing-patient", name="Incomplete ANC Patient", age=28,
            phone="9876543210", address="Village", preferred_language="Hindi",
            created_by_user_id=worker.id,
        )
        today = datetime.now(timezone.utc).date()
        pregnancy = PregnancyRecord(
            id="anc-missing-pregnancy", patient_id=patient.id,
            lmp=today - timedelta(weeks=24), edd=today + timedelta(weeks=16),
            gestational_age_weeks=24, gravidity=1, parity=0,
            pregnancy_type="singleton", previous_preeclampsia=False,
            previous_gestational_diabetes=False, previous_c_section=False,
        )
        db.session.add_all([patient, pregnancy])
        db.session.commit()
        saved = self.client.put(
            "/api/anc-visits/anc-missing-visit",
            headers=self.auth_headers(worker),
            json={
                "patient_id": patient.id,
                "pregnancy_id": pregnancy.id,
                "visit_date": today.isoformat(),
                "visit_number": 1,
                "gestational_age_weeks": 24,
                "systolic_bp": 118,
                "diastolic_bp": 76,
            },
        )
        self.assertEqual(saved.status_code, 201)
        assessed = self.client.post(
            "/api/risk-assessment", headers=self.auth_headers(worker),
            json={"patient_id": patient.id},
        )
        self.assertEqual(assessed.status_code, 201)
        result = assessed.json["data"]
        self.assertEqual(result["assessment_status"], "incomplete")
        self.assertIn("hemoglobin", result["missing_information"])
        self.assertNotIn("HB_MOD", result["triggered_rules"])
        self.assertNotIn("HB_HIGH", result["triggered_rules"])

    def test_risk_assessment_uses_latest_visit_from_current_pregnancy(self):
        worker = self.create_user(email="risk-current-pregnancy@example.com", role="asha_worker")
        patient = Patient(
            id="risk-current-pregnancy-patient", name="Pregnancy Scope Patient",
            age=28, phone="9876543210", address="Village",
            preferred_language="Hindi", created_by_user_id=worker.id,
        )
        now = datetime.now(timezone.utc)
        old_pregnancy = PregnancyRecord(
            id="risk-old-pregnancy", patient_id=patient.id,
            gestational_age_weeks=40, created_at=now - timedelta(days=280),
        )
        current_pregnancy = PregnancyRecord(
            id="risk-current-pregnancy", patient_id=patient.id,
            gestational_age_weeks=24, gravidity=2, parity=1,
            pregnancy_type="singleton", previous_preeclampsia=False,
            previous_gestational_diabetes=False, previous_c_section=False,
            created_at=now,
        )
        visits = [
            # Newer visit date, but linked to the previous pregnancy.
            AncVisit(id="risk-old-pregnancy-latest-date", patient_id=patient.id,
                     pregnancy_id=old_pregnancy.id, visit_date=now.date(),
                     visit_number=8, gestational_age_weeks=40,
                     systolic_bp=150, diastolic_bp=95, created_at=now),
            AncVisit(id="risk-current-pregnancy-visit-1", patient_id=patient.id,
                     pregnancy_id=current_pregnancy.id,
                     visit_date=(now - timedelta(days=7)).date(),
                     visit_number=1, gestational_age_weeks=23,
                     systolic_bp=118, diastolic_bp=76, created_at=now - timedelta(days=7)),
            AncVisit(id="risk-current-pregnancy-visit-2", patient_id=patient.id,
                     pregnancy_id=current_pregnancy.id,
                     visit_date=(now - timedelta(days=1)).date(),
                     visit_number=2, gestational_age_weeks=24,
                     systolic_bp=122, diastolic_bp=78, created_at=now - timedelta(days=1)),
        ]
        db.session.add_all([patient, old_pregnancy, current_pregnancy, *visits])
        db.session.commit()

        response = self.client.post(
            "/api/risk-assessment", headers=self.auth_headers(worker),
            json={"patient_id": patient.id},
        )
        self.assertEqual(response.status_code, 201)
        saved = RiskAssessment.query.filter_by(patient_id=patient.id).one()
        self.assertEqual(saved.pregnancy_id, current_pregnancy.id)
        self.assertEqual(saved.anc_visit_id, "risk-current-pregnancy-visit-2")
        self.assertNotIn("SBP_HIGH", response.json["data"]["triggered_rules"])

    def test_risk_assessment_does_not_use_visit_from_another_pregnancy(self):
        worker = self.create_user(email="risk-no-current-anc@example.com", role="asha_worker")
        patient = Patient(
            id="risk-no-current-anc-patient", name="No Current ANC Patient",
            age=28, phone="9876543210", address="Village",
            preferred_language="Hindi", created_by_user_id=worker.id,
        )
        now = datetime.now(timezone.utc)
        previous = PregnancyRecord(
            id="risk-no-current-anc-old", patient_id=patient.id,
            created_at=now - timedelta(days=200), gestational_age_weeks=40,
        )
        current = PregnancyRecord(
            id="risk-no-current-anc-current", patient_id=patient.id,
            created_at=now, gestational_age_weeks=20,
        )
        previous_visit = AncVisit(
            id="risk-no-current-anc-visit", patient_id=patient.id,
            pregnancy_id=previous.id, visit_date=now.date(), visit_number=1,
            gestational_age_weeks=40, systolic_bp=118, diastolic_bp=76,
        )
        db.session.add_all([patient, previous, current, previous_visit])
        db.session.commit()

        response = self.client.post(
            "/api/risk-assessment", headers=self.auth_headers(worker),
            json={"patient_id": patient.id},
        )
        self.assertEqual(response.status_code, 400)
        self.assertIn("ANC visit", response.json["message"])

    def test_risk_assessment_rejects_visit_missing_required_blood_pressure(self):
        worker = self.create_user(email="risk-missing-bp@example.com", role="asha_worker")
        patient = Patient(
            id="risk-missing-bp-patient", name="Missing BP Patient", age=28,
            phone="9876543210", address="Village", preferred_language="Hindi",
            created_by_user_id=worker.id,
        )
        now = datetime.now(timezone.utc)
        pregnancy = PregnancyRecord(
            id="risk-missing-bp-pregnancy", patient_id=patient.id,
            created_at=now, gestational_age_weeks=24,
        )
        visit = AncVisit(
            id="risk-missing-bp-visit", patient_id=patient.id,
            pregnancy_id=pregnancy.id, visit_date=now.date(), visit_number=1,
            gestational_age_weeks=24, systolic_bp=None, diastolic_bp=76,
        )
        db.session.add_all([patient, pregnancy, visit])
        db.session.commit()
        response = self.client.post(
            "/api/risk-assessment", headers=self.auth_headers(worker),
            json={"patient_id": patient.id},
        )
        self.assertEqual(response.status_code, 400)
        self.assertEqual(RiskAssessment.query.filter_by(patient_id=patient.id).count(), 0)

    def test_patient_cannot_assess_another_patients_anc_records(self):
        owner = self.create_user(email="risk-record-owner@example.com")
        other = self.create_user(email="risk-record-other@example.com")
        patient = Patient(
            id="risk-private-patient", name="Private Patient", age=28,
            phone="9876543210", address="Village", preferred_language="Hindi",
            auth_user_id=owner.id,
        )
        now = datetime.now(timezone.utc)
        pregnancy = PregnancyRecord(
            id="risk-private-pregnancy", patient_id=patient.id,
            created_at=now, gestational_age_weeks=24,
        )
        visit = AncVisit(
            id="risk-private-visit", patient_id=patient.id,
            pregnancy_id=pregnancy.id, visit_date=now.date(), visit_number=1,
            gestational_age_weeks=24, systolic_bp=118, diastolic_bp=76,
        )
        db.session.add_all([patient, pregnancy, visit])
        db.session.commit()
        response = self.client.post(
            "/api/risk-assessment", headers=self.auth_headers(other),
            json={"patient_id": patient.id},
        )
        self.assertEqual(response.status_code, 404)

    def reset_password(self, token, password="new-secure-pass-456", confirmation=None, **extra):
        return self.client.post("/api/auth/password-reset/confirm", json={
            "token": token,
            "new_password": password,
            "confirm_password": password if confirmation is None else confirmation,
            **extra,
        })

    @patch("routes.auth_routes._send_otp")
    def test_otp_delivery_and_server_verification(self, send):
        events = []
        original_commit = db.session.commit

        def tracked_commit():
            events.append("storage_commit")
            original_commit()

        def verify_stored_before_delivery(email, code):
            events.append("email_delivery")
            self.assertEqual(email, "person@example.com")
            stored_before_send = db.session.get(EmailOtp, email)
            self.assertIsNotNone(stored_before_send)
            self.assertTrue(check_password_hash(stored_before_send.code_hash, code))
            self.assertEqual(stored_before_send.role, "patient")

        send.side_effect = verify_stored_before_delivery
        with patch("routes.auth_routes.db.session.commit", side_effect=tracked_commit):
            response = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(events, ["storage_commit", "email_delivery"])
        send.assert_called_once()
        code = send.call_args.args[1]
        stored = db.session.get(EmailOtp, "person@example.com")
        self.assertTrue(check_password_hash(stored.code_hash, code))
        self.assertEqual(stored.role, "patient")
        self.assertEqual(self.register(code=code).status_code, 201)

    @patch("routes.auth_routes._send_otp")
    @patch("routes.auth_routes.db.session.commit", side_effect=SQLAlchemyError("storage failure"))
    def test_otp_storage_failure_does_not_attempt_email_delivery(self, commit, send):
        response = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"asha_worker"})
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json["message"], "Unable to store a verification request. Please try again later.")
        send.assert_not_called()

    @patch("routes.auth_routes._send_otp", side_effect=RuntimeError("delivery failure"))
    def test_otp_delivery_failure_invalidates_new_stored_code(self, send):
        response = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"doctor"})
        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json["message"], "Email delivery failed. Please try again later.")
        stored = db.session.get(EmailOtp, "person@example.com")
        self.assertIsNotNone(stored)
        self.assertEqual(stored.role, "doctor")
        self.assertIsNotNone(stored.requested_at)
        self.assertFalse(check_password_hash(stored.code_hash, send.call_args.args[1]))
        self.assertEqual(self.register(code=send.call_args.args[1], role="doctor").status_code, 400)

    @patch("routes.auth_routes._send_otp", side_effect=RuntimeError("delivery failure"))
    def test_failed_delivery_keeps_resend_cooldown(self, send):
        failed = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})
        self.assertEqual(failed.status_code, 503)
        blocked = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})
        self.assertEqual(blocked.status_code, 429)
        self.assertGreater(blocked.json["data"]["retry_after_seconds"], 0)
        self.assertEqual(send.call_count, 1)

    @patch("routes.auth_routes._send_otp")
    def test_failed_old_delivery_does_not_delete_newer_otp(self, send):
        def replace_with_newer_otp(email, _code):
            current = db.session.get(EmailOtp, email)
            current.code_hash = generate_password_hash("654321")
            current.role = "doctor"
            current.expires_at = datetime.now(timezone.utc) + timedelta(minutes=10)
            db.session.commit()
            raise RuntimeError("delivery failure")

        send.side_effect = replace_with_newer_otp
        response = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})

        self.assertEqual(response.status_code, 503)
        newer = db.session.get(EmailOtp, "person@example.com")
        self.assertIsNotNone(newer)
        self.assertEqual(newer.role, "doctor")
        self.assertTrue(check_password_hash(newer.code_hash, "654321"))

    @patch("routes.auth_routes._send_otp")
    def test_otp_resend_cooldown_and_attempt_budget(self, send):
        first = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})
        self.assertEqual(first.status_code, 200)
        immediate = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})
        self.assertEqual(immediate.status_code, 429)
        self.assertGreater(immediate.json["data"]["retry_after_seconds"], 0)
        issued_code = send.call_args.args[1]
        wrong_code = "000000" if issued_code != "000000" else "000001"
        for _ in range(5):
            self.assertEqual(self.register(code=wrong_code).status_code, 400)
        exhausted = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})
        self.assertEqual(exhausted.status_code, 429)
        self.assertEqual(send.call_count, 1)

    @patch("routes.auth_routes._send_otp")
    def test_otp_resend_after_cooldown_preserves_failed_attempts(self, send):
        self.add_otp(expires_at=datetime.now(timezone.utc) + timedelta(minutes=9))
        otp = db.session.get(EmailOtp, "person@example.com")
        otp.attempts = 2
        db.session.commit()

        response = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"patient"})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(db.session.get(EmailOtp, "person@example.com").attempts, 2)
        send.assert_called_once()

    def test_registration_validation_and_invalid_otp(self):
        self.assertEqual(self.register(password="short").status_code, 400)
        self.add_otp()
        self.assertEqual(self.register(code="000000").status_code, 400)

    def test_all_roles_register_and_login(self):
        for role in ("patient", "doctor", "asha_worker"):
            email = f"{role}@example.com"
            self.add_otp(email=email, role=role)
            response = self.register(email=email, role=role)
            self.assertEqual(response.status_code, 201, role)
            login_payload = {"email":email, "password":"secure-pass-123", "role":role}
            user = self.client.post("/api/auth/login", json=login_payload)
            if role == "doctor":
                self.assertEqual(user.status_code, 200, "pending Doctors can sign in to complete profiles")
                doctor = AuthUser.query.filter_by(email=email).one()
                profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
                self.assertEqual(profile.approval_status, "pending")
            self.assertEqual(user.status_code, 200, role)
            data = user.json["data"]
            self.assertTrue(data["access_token"])
            self.assertEqual(data["user"]["role"], role)
            self.assertEqual(data["user"]["full_name"], "Test Person")
            self.assertEqual(data["user"]["email"], email)
            self.assertTrue(data["user"]["id"])

    def test_patient_assignment_request_acceptance_and_revocation_scope_access(self):
        worker = self.create_user(email="worker-assign@example.com", role="asha_worker")
        patient_user = self.create_user(email="patient-assign@example.com", role="patient")
        doctor_a = self.create_user(email="doctor-a-assign@example.com", role="doctor")
        doctor_b = self.create_user(email="doctor-b-assign@example.com", role="doctor")
        patient = Patient(
            id="assignment-patient", name="Assigned Patient", age=27,
            phone="9999999999", address="Village", preferred_language="Hindi",
            auth_user_id=patient_user.id, created_by_user_id=worker.id,
        )
        db.session.add(patient)
        db.session.commit()

        patient_headers = self.auth_headers(patient_user)
        request = self.client.post(
            f"/api/patients/{patient.id}/assignments", headers=patient_headers,
            json={"doctor_email": doctor_a.email, "reason": "Patient request"},
        )
        self.assertEqual(request.status_code, 201)
        self.assertEqual(request.json["data"]["status"], "requested")
        repeated_request = self.client.post(
            f"/api/patients/{patient.id}/assignments", headers=patient_headers,
            json={"doctor_email": doctor_a.email, "reason": "Patient request"},
        )
        self.assertEqual(repeated_request.status_code, 200)
        self.assertEqual(
            repeated_request.json["data"]["id"], request.json["data"]["id"]
        )
        self.assertEqual(
            PatientDoctorAssignment.query.filter_by(
                patient_id=patient.id, doctor_user_id=doctor_a.id,
                status="requested",
            ).count(),
            1,
        )
        self.assertEqual(self.client.get("/api/patients", headers=self.auth_headers(doctor_a)).json["data"], [])

        accepted = self.client.post(
            f"/api/patient-assignments/{request.json['data']['id']}/accept",
            headers=self.auth_headers(doctor_a),
        )
        self.assertEqual(accepted.status_code, 200)
        self.assertEqual(self.client.get("/api/patients", headers=self.auth_headers(doctor_a)).json["data"][0]["id"], patient.id)
        self.assertEqual(self.client.get(f"/api/patients/{patient.id}", headers=self.auth_headers(doctor_b)).status_code, 404)

        revoked = self.client.delete(
            f"/api/patient-assignments/{request.json['data']['id']}",
            headers=self.auth_headers(doctor_a),
        )
        self.assertEqual(revoked.status_code, 200)
        self.assertEqual(revoked.json["data"]["status"], "revoked")
        self.assertEqual(self.client.get(f"/api/patients/{patient.id}", headers=self.auth_headers(doctor_a)).status_code, 404)

    def test_doctor_patient_scope_honors_active_historical_assignment_rows(self):
        worker = self.create_user(email="worker-history@example.com", role="asha_worker")
        doctor = self.create_user(email="doctor-history@example.com", role="doctor")
        other_doctor = self.create_user(email="doctor-history-other@example.com", role="doctor")
        patient = Patient(
            id="historical-assignment-patient", name="Historical Patient", age=31,
            phone="9999999999", address="Village", preferred_language="Hindi",
            created_by_user_id=worker.id,
        )
        now = datetime.now(timezone.utc)
        db.session.add(patient)
        db.session.flush()
        db.session.add(PatientDoctorAssignment(
            id="historical-assignment", patient_id=patient.id,
            doctor_user_id=doctor.id, assigned_by_user_id=worker.id,
            status="active", reason="Existing authorized assignment",
            created_at=now, updated_at=now,
        ))
        db.session.commit()

        assigned = self.client.get("/api/patients", headers=self.auth_headers(doctor))
        unauthorized = self.client.get("/api/patients", headers=self.auth_headers(other_doctor))
        self.assertEqual([row["id"] for row in assigned.json["data"]], [patient.id])
        self.assertEqual(unauthorized.json["data"], [])

    def test_doctor_assignment_requests_are_private_and_can_be_accepted_or_rejected(self):
        worker = self.create_user(email="worker-request-feature@example.com", role="asha_worker")
        doctor = self.create_user(email="doctor-request-feature@example.com", role="doctor")
        other_doctor = self.create_user(email="doctor-request-other@example.com", role="doctor")
        patients = []
        assignments = []
        now = datetime.now(timezone.utc)
        for suffix in ("accept", "reject"):
            patient = Patient(
                id=f"request-feature-{suffix}", name=f"Request Patient {suffix}",
                age=27, phone="9999999999", address="Village",
                preferred_language="Hindi", created_by_user_id=worker.id,
                notes="must not be included in the request response",
            )
            db.session.add(patient)
            db.session.flush()
            assignment = PatientDoctorAssignment(
                id=f"request-feature-assignment-{suffix}", patient_id=patient.id,
                doctor_user_id=doctor.id, assigned_by_user_id=worker.id,
                status="requested", reason="Patient request",
                created_at=now, updated_at=now,
            )
            db.session.add(assignment)
            patients.append(patient)
            assignments.append(assignment)
        db.session.commit()

        requests = self.client.get(
            "/api/patient-assignment-requests", headers=self.auth_headers(doctor)
        )
        self.assertEqual(requests.status_code, 200)
        self.assertEqual(
            {item["id"] for item in requests.json["data"]},
            {item.id for item in assignments},
        )
        self.assertEqual(
            {item["patient_name"] for item in requests.json["data"]},
            {patient.name for patient in patients},
        )
        self.assertTrue(all("notes" not in item for item in requests.json["data"]))
        self.assertEqual(
            self.client.get(
                "/api/patient-assignment-requests",
                headers=self.auth_headers(other_doctor),
            ).json["data"],
            [],
        )

        unauthorized_reject = self.client.post(
            f"/api/patient-assignments/{assignments[0].id}/reject",
            headers=self.auth_headers(other_doctor), json={},
        )
        self.assertEqual(unauthorized_reject.status_code, 404)
        self.assertEqual(assignments[0].status, "requested")

        rejected = self.client.post(
            f"/api/patient-assignments/{assignments[1].id}/reject",
            headers=self.auth_headers(doctor), json={},
        )
        self.assertEqual(rejected.status_code, 200)
        self.assertEqual(rejected.json["data"]["status"], "rejected")
        self.assertIsNone(patients[1].assigned_doctor_id)

        accepted = self.client.post(
            f"/api/patient-assignments/{assignments[0].id}/accept",
            headers=self.auth_headers(doctor), json={},
        )
        self.assertEqual(accepted.status_code, 200)
        self.assertEqual(accepted.json["data"]["status"], "active")
        self.assertEqual(patients[0].assigned_doctor_id, doctor.id)
        self.assertEqual(
            [item["id"] for item in self.client.get(
                "/api/patients", headers=self.auth_headers(doctor)
            ).json["data"]],
            [patients[0].id],
        )

    def test_asha_can_assign_existing_patient_to_one_doctor(self):
        worker = self.create_user(email="worker-existing@example.com", role="asha_worker")
        doctor_a = self.create_user(email="doctor-existing-a@example.com", role="doctor")
        doctor_b = self.create_user(email="doctor-existing-b@example.com", role="doctor")
        worker_headers = self.auth_headers(worker)
        created = self.client.post(
            "/api/patients",
            headers=worker_headers,
            json={
                "name": "Existing Patient",
                "age": 28,
                "phone": "9876543210",
                "address": "Village",
                "preferred_language": "Hindi",
            },
        )
        self.assertEqual(created.status_code, 201)
        patient_id = created.json["data"]["id"]

        assigned = self.client.put(
            f"/api/patients/{patient_id}",
            headers=worker_headers,
            json={"assigned_doctor_email": doctor_a.email},
        )
        self.assertEqual(assigned.status_code, 200)
        self.assertEqual(assigned.json["data"]["assigned_doctor_id"], doctor_a.id)
        doctor_a_patients = self.client.get(
            "/api/patients", headers=self.auth_headers(doctor_a)
        )
        self.assertEqual(
            [patient["id"] for patient in doctor_a_patients.json["data"]],
            [patient_id],
        )
        self.assertEqual(
            self.client.get(
                f"/api/patients/{patient_id}", headers=self.auth_headers(doctor_b)
            ).status_code,
            404,
        )
        self.assertEqual(
            self.client.get("/api/patients", headers=worker_headers).json["data"][0]["id"],
            patient_id,
        )

    def test_asha_directory_id_assignment_is_immediately_active_and_reassignable(self):
        worker = self.create_user(email="worker-directory-assignment@example.com", role="asha_worker")
        doctor_a = self.create_user(email="doctor-directory-a@example.com", role="doctor")
        doctor_b = self.create_user(email="doctor-directory-b@example.com", role="doctor")
        created = self.client.post(
            "/api/patients",
            headers=self.auth_headers(worker),
            json={
                "name": "Directory Assigned Patient",
                "age": 28,
                "phone": "9876543210",
                "address": "Village",
                "preferred_language": "Hindi",
            },
        )
        self.assertEqual(created.status_code, 201)
        patient_id = created.json["data"]["id"]
        headers = self.auth_headers(worker)

        first = self.client.put(
            f"/api/patients/{patient_id}", headers=headers,
            json={"assigned_doctor_id": doctor_a.id},
        )
        self.assertEqual(first.status_code, 200)
        self.assertEqual(first.json["data"]["assigned_doctor_id"], doctor_a.id)
        first_assignment = PatientDoctorAssignment.query.filter_by(
            patient_id=patient_id, doctor_user_id=doctor_a.id
        ).one()
        self.assertEqual(first_assignment.status, "active")
        self.assertEqual(first_assignment.assigned_by_user_id, worker.id)

        second = self.client.put(
            f"/api/patients/{patient_id}", headers=headers,
            json={"assigned_doctor_id": doctor_b.id},
        )
        self.assertEqual(second.status_code, 200)
        self.assertEqual(second.json["data"]["assigned_doctor_id"], doctor_b.id)
        self.assertEqual(first_assignment.status, "revoked")
        second_assignment = PatientDoctorAssignment.query.filter_by(
            patient_id=patient_id, doctor_user_id=doctor_b.id
        ).one()
        self.assertEqual(second_assignment.status, "active")

    def test_doctor_directory_lists_only_approved_active_doctors_without_emails(self):
        patient = self.create_user(email="directory-patient@example.com")
        approved = self.create_user(email="directory-rakhi@example.com", role="doctor")
        legacy_doctors = [
            ("Yati", "directory-yati@example.com"),
            ("Priti", "directory-priti@example.com"),
            ("Anil", "directory-anil@example.com"),
        ]
        legacy_users = [
            (name, self.create_user(email=email, role="doctor"))
            for name, email in legacy_doctors
        ]
        pending = self.create_user(email="directory-pending@example.com", role="doctor")
        rejected = self.create_user(email="directory-rejected@example.com", role="doctor")
        inactive = self.create_user(email="directory-inactive@example.com", role="doctor")
        AuthUser.query.filter_by(id=approved.id).update({"full_name": "Rakhi"})
        DoctorProfile.query.filter_by(user_id=approved.id).update(
            {"specialization": "Obstetrics"}
        )
        for name, user in legacy_users:
            AuthUser.query.filter_by(id=user.id).update({"full_name": name})
            DoctorProfile.query.filter_by(user_id=user.id).update(
                {"approval_status": "legacy"}
            )
        DoctorProfile.query.filter_by(user_id=pending.id).update(
            {"approval_status": "pending"}
        )
        DoctorProfile.query.filter_by(user_id=rejected.id).update(
            {"approval_status": "rejected"}
        )
        DoctorProfile.query.filter_by(user_id=inactive.id).update(
            {"is_active": False}
        )
        db.session.commit()

        self.assertEqual(self.client.get("/api/doctors/directory").status_code, 401)
        response = self.client.get(
            "/api/doctors/directory", headers=self.auth_headers(patient)
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            [(item["id"], item["full_name"], item["specialization"]) for item in response.json["data"]],
            [
                (next(user.id for name, user in legacy_users if name == "Anil"), "Anil", None),
                (next(user.id for name, user in legacy_users if name == "Priti"), "Priti", None),
                (approved.id, "Rakhi", "Obstetrics"),
                (next(user.id for name, user in legacy_users if name == "Yati"), "Yati", None),
            ],
        )
        self.assertNotIn("email", str(response.json))

    def test_patient_and_asha_registration_assign_by_doctor_id_and_scope_access(self):
        patient_user = self.create_user(email="directory-self-patient@example.com")
        worker = self.create_user(email="directory-worker@example.com", role="asha_worker")
        doctor = self.create_user(email="directory-assigned-doctor@example.com", role="doctor")
        other_doctor = self.create_user(email="directory-other-doctor@example.com", role="doctor")
        DoctorProfile.query.filter_by(user_id=doctor.id).update(
            {"approval_status": "legacy"}
        )
        db.session.commit()
        doctor_headers = self.auth_headers(doctor)

        patient_id = "directory-self-patient"
        patient_created = self.client.put(
            f"/api/patients/{patient_id}",
            headers=self.auth_headers(patient_user),
            json={
                "name": "Patient Selected Doctor",
                "age": 28,
                "phone": "9876543210",
                "address": "Village A",
                "preferred_language": "Hindi",
                "assigned_doctor_id": doctor.id,
            },
        )
        self.assertEqual(patient_created.status_code, 201)
        self.assertIsNone(patient_created.json["data"]["assigned_doctor_id"])
        assignment = PatientDoctorAssignment.query.filter_by(
            patient_id=patient_id, doctor_user_id=doctor.id, status="requested"
        ).one()
        self.assertEqual(assignment.assigned_by_user_id, patient_user.id)
        retried = self.client.put(
            f"/api/patients/{patient_id}",
            headers=self.auth_headers(patient_user),
            json={
                "name": "Patient Selected Doctor",
                "age": 28,
                "phone": "9876543210",
                "address": "Village A",
                "preferred_language": "Hindi",
                "assigned_doctor_id": doctor.id,
            },
        )
        self.assertEqual(retried.status_code, 200)
        self.assertEqual(
            PatientDoctorAssignment.query.filter_by(
                patient_id=patient_id, doctor_user_id=doctor.id, status="requested"
            ).count(),
            1,
        )
        accepted = self.client.post(
            f"/api/patient-assignments/{assignment.id}/accept",
            headers=doctor_headers,
        )
        self.assertEqual(accepted.status_code, 200)
        self.assertEqual(accepted.json["data"]["status"], "active")

        worker_patient_id = "directory-asha-patient"
        worker_created = self.client.put(
            f"/api/patients/{worker_patient_id}",
            headers=self.auth_headers(worker),
            json={
                "name": "ASHA Selected Doctor",
                "age": 31,
                "phone": "9876543211",
                "address": "Village B",
                "preferred_language": "Hindi",
                "assigned_doctor_id": doctor.id,
            },
        )
        self.assertEqual(worker_created.status_code, 201)
        self.assertEqual(
            Patient.query.filter_by(id=worker_patient_id).one().assigned_doctor_id,
            doctor.id,
        )

        assigned_ids = {
            item["id"]
            for item in self.client.get("/api/patients", headers=doctor_headers).json["data"]
        }
        self.assertEqual(assigned_ids, {patient_id, worker_patient_id})
        self.assertEqual(
            self.client.get(
                "/api/patients", headers=self.auth_headers(other_doctor)
            ).json["data"],
            [],
        )

    def test_registration_rejects_unapproved_or_inactive_doctor_ids(self):
        patient = self.create_user(email="directory-validation-patient@example.com")
        pending = self.create_user(email="directory-validation-doctor@example.com", role="doctor")
        DoctorProfile.query.filter_by(user_id=pending.id).update(
            {"approval_status": "pending"}
        )
        db.session.commit()
        response = self.client.post(
            "/api/patients",
            headers=self.auth_headers(patient),
            json={
                "name": "Patient Without Doctor",
                "age": 28,
                "phone": "9876543210",
                "address": "Village",
                "preferred_language": "Hindi",
                "assigned_doctor_id": pending.id,
            },
        )
        self.assertEqual(response.status_code, 404)
        self.assertEqual(Patient.query.filter_by(auth_user_id=patient.id).count(), 0)

    def test_email_assignment_paths_reject_doctors_without_active_approval(self):
        worker = self.create_user(email="assignment-eligibility-worker@example.com", role="asha_worker")
        patient_user = self.create_user(email="assignment-eligibility-patient@example.com")
        pending = self.create_user(email="assignment-eligibility-doctor@example.com", role="doctor")
        DoctorProfile.query.filter_by(user_id=pending.id).update({
            "approval_status": "pending",
        })
        db.session.add(Patient(
            id="assignment-eligibility-patient-record",
            name="Patient Record", age=27, phone="9999999999",
            address="Village", preferred_language="Hindi",
            auth_user_id=patient_user.id,
            created_at=datetime.now(timezone.utc),
            updated_at=datetime.now(timezone.utc),
        ))
        db.session.commit()

        worker_headers = self.auth_headers(worker)
        registration = self.client.post("/api/patients", headers=worker_headers, json={
            "name": "New Patient", "age": 26, "phone": "9999999998",
            "address": "Village", "preferred_language": "Hindi",
            "assigned_doctor_email": pending.email,
        })
        self.assertEqual(registration.status_code, 404)
        self.assertEqual(Patient.query.filter_by(name="New Patient").count(), 0)

        update = self.client.put(
            "/api/patients/assignment-eligibility-patient-record",
            headers=worker_headers,
            json={"assigned_doctor_email": pending.email},
        )
        self.assertEqual(update.status_code, 404)
        patient = Patient.query.filter_by(id="assignment-eligibility-patient-record").one()
        self.assertIsNone(patient.assigned_doctor_id)

        request = self.client.post(
            "/api/patients/assignment-eligibility-patient-record/assignments",
            headers=self.auth_headers(patient_user),
            json={"doctor_email": pending.email},
        )
        self.assertEqual(request.status_code, 404)
        self.assertEqual(
            PatientDoctorAssignment.query.filter_by(
                patient_id="assignment-eligibility-patient-record"
            ).count(),
            0,
        )

    def test_asha_can_assign_historical_records_idempotently_without_changing_record_data(self):
        worker = self.create_user(email="worker-historical-backfill@example.com", role="asha_worker")
        other_worker = self.create_user(email="worker-historical-other@example.com", role="asha_worker")
        doctor = self.create_user(email="doctor-historical-backfill@example.com", role="doctor")
        other_doctor = self.create_user(email="doctor-historical-other@example.com", role="doctor")
        now = datetime.now(timezone.utc)
        patient_ids = ["historical-backfill-one", "historical-backfill-two", "historical-backfill-three"]
        for index, patient_id in enumerate(patient_ids, start=1):
            db.session.add(Patient(
                id=patient_id,
                name=f"Historical Patient {index}",
                age=24 + index,
                phone="9999999999",
                address="Village",
                preferred_language="Hindi",
                notes=f"Existing clinical note {index}",
                created_by_user_id=worker.id,
                created_at=now,
                updated_at=now,
            ))
        db.session.commit()

        owner_headers = self.auth_headers(worker)
        other_worker_headers = self.auth_headers(other_worker)
        for index, patient_id in enumerate(patient_ids, start=1):
            assignment_payload = {
                "name": f"Historical Patient {index}",
                "age": 24 + index,
                "phone": "9999999999",
                "address": "Village",
                "preferred_language": "Hindi",
                "assigned_doctor_email": doctor.email,
            }
            first = self.client.put(
                f"/api/patients/{patient_id}", headers=owner_headers,
                json=assignment_payload,
            )
            repeated = self.client.put(
                f"/api/patients/{patient_id}", headers=owner_headers,
                json=assignment_payload,
            )
            self.assertEqual(first.status_code, 200)
            self.assertEqual(repeated.status_code, 200)
            self.assertEqual(
                PatientDoctorAssignment.query.filter_by(
                    patient_id=patient_id,
                    doctor_user_id=doctor.id,
                    status="active",
                ).count(),
                1,
            )
            self.assertEqual(
                Patient.query.filter_by(id=patient_id).one().notes,
                f"Existing clinical note {index}",
            )
            self.assertEqual(
                self.client.put(
                    f"/api/patients/{patient_id}", headers=other_worker_headers,
                    json=assignment_payload,
                ).status_code,
                404,
            )

        doctor_patients = self.client.get("/api/patients", headers=self.auth_headers(doctor))
        self.assertEqual(doctor_patients.status_code, 200)
        self.assertEqual(
            {patient["id"] for patient in doctor_patients.json["data"]},
            set(patient_ids),
        )
        for patient_id in patient_ids:
            self.assertEqual(
                self.client.get(
                    f"/api/patients/{patient_id}", headers=self.auth_headers(other_doctor),
                ).status_code,
                404,
            )

    def test_asha_patient_pregnancy_anc_and_risk_share_the_same_record_ids(self):
        user = self.create_user(email="worker@example.com", role="asha_worker")
        headers = self.auth_headers(user)
        today = datetime.now(timezone.utc).date()
        lmp = today - timedelta(weeks=24)
        patient_response = self.client.post(
            "/api/patients",
            headers=headers,
            json={
                "name": "Sonal Mundada",
                "age": 28,
                "phone": "9876543210",
                "address": "Village",
                "preferred_language": "Hindi",
            },
        )
        self.assertEqual(patient_response.status_code, 201)
        patient = patient_response.json["data"]
        pregnancy_id = "pregnancy-for-anc-flow"
        pregnancy_response = self.client.put(
            f"/api/pregnancies/{pregnancy_id}",
            headers=headers,
            json={
                "id": pregnancy_id,
                "patient_id": patient["id"],
                "lmp": lmp.isoformat(),
                "edd": (lmp + timedelta(days=280)).isoformat(),
                "gestational_age_weeks": 24,
                "gravidity": 2,
                "parity": 1,
                "pregnancy_type": "singleton",
                "previous_preeclampsia": False,
                "previous_gestational_diabetes": False,
                "previous_c_section": False,
            },
        )
        self.assertEqual(pregnancy_response.status_code, 201)
        pregnancy = pregnancy_response.json["data"]

        anc_response = self.client.post(
            f"/api/pregnancies/{pregnancy['id']}/visits",
            headers=headers,
            json={
                "visit_date": today.isoformat(),
                "visit_number": 1,
                "gestational_age_weeks": 24,
                "systolic_bp": 118,
                "diastolic_bp": 76,
                "maternal_heart_rate": 78,
                "fetal_heart_rate": 140,
                "weight": 60.0,
                "hemoglobin": 12.1,
                "blood_glucose": 88.0,
                "blood_glucose_type": "fasting",
                "urine_protein": "Negative",
                "symptoms": ["fatigue"],
                "decreased_fetal_movement": False,
                "severe_headache_blurred_vision": False,
                "epigastric_ruq_pain": False,
                "vaginal_bleeding": False,
                "fluid_leakage": False,
                "notes": "Routine check",
            },
        )
        self.assertEqual(anc_response.status_code, 201)
        anc = anc_response.json["data"]
        self.assertEqual(anc["patient_id"], patient["id"])
        self.assertEqual(anc["pregnancy_id"], pregnancy["id"])

        risk_response = self.client.post(
            "/api/risk-assessment",
            headers=headers,
            json={"patient_id": patient["id"]},
        )
        self.assertEqual(risk_response.status_code, 201)
        self.assertEqual(risk_response.json["data"]["persistence"], "saved")

        detail = self.client.get(f"/api/patients/{patient['id']}", headers=headers)
        self.assertEqual(detail.status_code, 200)
        saved = detail.json["data"]["patient"]
        self.assertEqual(saved["pregnancies"][0]["id"], pregnancy["id"])
        self.assertEqual(saved["anc_visits"][0]["id"], anc["id"])
        self.assertEqual(saved["risk_assessments"][0]["anc_visit_id"], anc["id"])

    def test_risk_assessment_does_not_return_success_when_persistence_fails(self):
        user = self.create_user(email="risk-save@example.com", role="asha_worker")
        headers = self.auth_headers(user)
        today = datetime.now(timezone.utc).date()
        lmp = today - timedelta(weeks=24)
        patient_response = self.client.post(
            "/api/patients",
            headers=headers,
            json={
                "name": "Test Patient",
                "age": 28,
                "phone": "9876543210",
                "address": "Village",
                "preferred_language": "Hindi",
            },
        )
        patient_id = patient_response.json["data"]["id"]
        pregnancy_id = "risk-save-pregnancy"
        pregnancy = self.client.put(
            f"/api/pregnancies/{pregnancy_id}",
            headers=headers,
            json={
                "id": pregnancy_id,
                "patient_id": patient_id,
                "lmp": lmp.isoformat(),
                "edd": (lmp + timedelta(days=280)).isoformat(),
                "gestational_age_weeks": 24,
                "gravidity": 2,
                "parity": 1,
                "pregnancy_type": "singleton",
                "previous_preeclampsia": False,
                "previous_gestational_diabetes": False,
                "previous_c_section": False,
            },
        )
        self.assertEqual(pregnancy.status_code, 201)
        visit = self.client.post(
            f"/api/pregnancies/{pregnancy_id}/visits",
            headers=headers,
            json={
                "visit_date": today.isoformat(),
                "visit_number": 1,
                "gestational_age_weeks": 24,
                "systolic_bp": 118,
                "diastolic_bp": 76,
                "maternal_heart_rate": 78,
                "fetal_heart_rate": 140,
                "weight": 60,
                "hemoglobin": 12,
                "blood_glucose": 88,
                "blood_glucose_type": "fasting",
                "urine_protein": "Negative",
                "symptoms": [],
                "decreased_fetal_movement": False,
                "severe_headache_blurred_vision": False,
                "epigastric_ruq_pain": False,
                "vaginal_bleeding": False,
                "fluid_leakage": False,
            },
        )
        self.assertEqual(visit.status_code, 201)

        with patch(
            "models.db.session.commit",
            side_effect=SQLAlchemyError("private database diagnostic"),
        ):
            response = self.client.post(
                "/api/risk-assessment",
                headers=headers,
                json={"patient_id": patient_id},
            )
        self.assertEqual(response.status_code, 503)
        self.assertNotIn("private database diagnostic", response.get_data(as_text=True))

    def test_asha_worker_registration_stores_asha_worker_role(self):
        email = "asha-worker-test@example.com"
        self.add_otp(email=email, role="asha_worker")

        response = self.register(email=email, role="asha_worker")

        self.assertEqual(response.status_code, 201)
        user = AuthUser.query.filter_by(email=email).one()
        self.assertEqual(user.role, "asha_worker")

    def test_public_doctor_registration_is_pending_and_can_log_in_to_complete_profile(self):
        self.add_otp(email="new-doctor@example.com", role="doctor")
        response = self.register(email="new-doctor@example.com", role="doctor")
        self.assertEqual(response.status_code, 201)
        user = AuthUser.query.filter_by(email="new-doctor@example.com").one()
        profile = DoctorProfile.query.filter_by(user_id=user.id).one()
        self.assertEqual(profile.approval_status, "pending")
        login = self.client.post("/api/auth/login", json={
            "email": user.email, "password": "secure-pass-123", "role": "doctor",
        })
        self.assertEqual(login.status_code, 200)
        headers = {"Authorization": f"Bearer {login.json['data']['access_token']}"}
        profile_response = self.client.get("/api/doctors/me/profile", headers=headers)
        self.assertEqual(profile_response.status_code, 200)

    def test_legacy_doctor_account_keeps_login_access(self):
        user = self.create_user(email="legacy-doctor@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=user.id).one()
        profile.approval_status = "legacy"
        db.session.commit()
        login = self.client.post("/api/auth/login", json={
            "email": user.email, "password": "secure-pass-123", "role": "doctor",
        })
        self.assertEqual(login.status_code, 200)

    def test_doctor_without_profile_can_sign_in_and_profile_can_be_created(self):
        user = self.create_user(email="missing-profile-doctor@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=user.id).one()
        db.session.delete(profile)
        db.session.commit()
        login = self.client.post("/api/auth/login", json={
            "email": user.email, "password": "secure-pass-123", "role": "doctor",
        })
        self.assertEqual(login.status_code, 200)
        headers = {"Authorization": f"Bearer {login.json['data']['access_token']}"}
        self.assertEqual(self.client.get("/api/doctors/me/profile", headers=headers).status_code, 200)
        self.assertIsNotNone(DoctorProfile.query.filter_by(user_id=user.id).first())

    def test_admin_routes_deny_ordinary_users_and_admin_self_registration(self):
        patient = self.create_user()
        self.assertEqual(self.client.get("/api/admin/doctors").status_code, 401)
        self.assertEqual(self.client.get("/api/admin/doctors", headers=self.auth_headers(patient)).status_code, 403)
        self.assertEqual(self.client.post("/api/auth/otp", json={"email": "admin2@example.com", "role": "admin"}).status_code, 400)
        self.assertEqual(self.register(email="admin2@example.com", role="admin").status_code, 400)

    def test_admin_can_register_review_and_deactivate_doctors(self):
        admin = self.create_admin()
        headers = self.auth_headers(admin)
        created = self.client.post("/api/admin/doctors", headers=headers, json={
            "full_name": "New Doctor", "email": "new-admin-doctor@example.com",
            "password": "secure-doctor-password-789", "phone": "+91 98765 43210",
            "hospital_or_clinic": "Rural Clinic", "specialization": "Obstetrics",
            "qualification": "MBBS", "location": "Village A",
        })
        self.assertEqual(created.status_code, 201)
        doctor_data = created.json["data"]["doctor"]
        self.assertEqual(doctor_data["approval_status"], "pending")
        self.assertNotIn("password_hash", str(created.json))
        doctor = AuthUser.query.filter_by(email="new-admin-doctor@example.com").one()
        self.assertTrue(check_password_hash(doctor.password_hash, "secure-doctor-password-789"))
        pending_list = self.client.get("/api/admin/doctors?status=pending", headers=headers)
        self.assertEqual(pending_list.status_code, 200)
        self.assertEqual([item["id"] for item in pending_list.json["data"]], [doctor.id])
        updated = self.client.put(
            f"/api/admin/doctors/{doctor.id}", headers=headers,
            json={"hospital_or_clinic": "Updated Clinic", "location": "Village B"},
        )
        self.assertEqual(updated.status_code, 200)
        self.assertEqual(updated.json["data"]["doctor"]["hospital_or_clinic"], "Updated Clinic")
        self.assertEqual(self.client.post("/api/auth/login", json={
            "email": doctor.email, "password": "secure-doctor-password-789", "role": "doctor",
        }).status_code, 200)

        doctor_profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
        doctor_profile.medical_registration_number = "REG-12345"
        doctor_profile.state_medical_council = "Maharashtra Medical Council"
        doctor_profile.registration_year = 2015
        doctor_profile.phone = "+91 98765 43210"
        doctor_profile.qualification = "MBBS"
        doctor_profile.specialization = "Obstetrics"
        doctor_profile.years_experience = 10
        doctor_profile.hospital_or_clinic = "Rural Clinic"
        doctor_profile.clinic_type = "Clinic"
        doctor_profile.address = "Main Road"
        doctor_profile.state = "Maharashtra"
        doctor_profile.district = "Pune"
        doctor_profile.city = "Pune"
        doctor_profile.locality = "Market area"
        doctor_profile.pin_code = "411001"
        doctor_profile.consultation_timings = "9am–1pm"
        doctor_profile.working_days = '["Monday"]'
        doctor_profile.languages_spoken = '["Hindi"]'
        doctor_profile.services_offered = '["ANC"]'
        doctor_profile.profile_photo_path = f"{doctor.id}/photo/test.png"
        doctor_profile.profile_completion = 100
        db.session.commit()
        with patch("services.email_delivery.send_smtp_email"):
            approved = self.client.post(
                f"/api/admin/doctors/{doctor.id}/approve", headers=headers
            )
        self.assertEqual(approved.status_code, 200)
        self.assertEqual(approved.json["data"]["doctor"]["approval_status"], "approved")
        approved_list = self.client.get("/api/admin/doctors?status=approved", headers=headers)
        self.assertEqual([item["id"] for item in approved_list.json["data"]], [doctor.id])
        doctor_login = self.client.post("/api/auth/login", json={
            "email": doctor.email, "password": "secure-doctor-password-789", "role": "doctor",
        })
        self.assertEqual(doctor_login.status_code, 200)
        doctor_headers = {"Authorization": f"Bearer {doctor_login.json['data']['access_token']}"}
        deactivated = self.client.put(
            f"/api/admin/doctors/{doctor.id}/status", headers=headers,
            json={"is_active": False},
        )
        self.assertEqual(deactivated.status_code, 200)
        self.assertFalse(deactivated.json["data"]["doctor"]["is_active"])
        self.assertEqual(self.client.get("/api/patients", headers=doctor_headers).status_code, 403)
        self.assertEqual(self.client.post("/api/auth/login", json={
            "email": doctor.email, "password": "secure-doctor-password-789", "role": "doctor",
        }).status_code, 200)
        activated = self.client.put(
            f"/api/admin/doctors/{doctor.id}/status", headers=headers,
            json={"is_active": True},
        )
        self.assertEqual(activated.status_code, 200)
        self.assertTrue(activated.json["data"]["doctor"]["is_active"])
        self.assertEqual(self.client.get("/api/patients", headers=doctor_headers).status_code, 200)
        rejected_create = self.client.post("/api/admin/doctors", headers=headers, json={
            "full_name": "Rejected Doctor", "email": "rejected-doctor@example.com",
            "password": "secure-doctor-password-789",
        })
        rejected_id = rejected_create.json["data"]["doctor"]["id"]
        rejected = self.client.post(f"/api/admin/doctors/{rejected_id}/reject", headers=headers, json={"reason": "Professional profile details need correction."})
        self.assertEqual(rejected.status_code, 200)
        self.assertEqual(rejected.json["data"]["doctor"]["approval_status"], "rejected")
        rejected_account = AuthUser.query.filter_by(id=rejected_id).one()
        self.assertEqual(self.client.post("/api/auth/login", json={
            "email": rejected_account.email,
            "password": "secure-doctor-password-789", "role": "doctor",
        }).status_code, 200)
    def test_doctor_profile_completion_and_admin_approval_do_not_require_certificate(self):
        doctor = self.create_user(email="profile-doctor@example.com", role="doctor")
        login = self.client.post("/api/auth/login", json={
            "email": doctor.email, "password": "secure-pass-123", "role": "doctor",
        })
        doctor_headers = {"Authorization": f"Bearer {login.json['data']['access_token']}"}
        initial = self.client.get("/api/doctors/me/profile", headers=doctor_headers)
        self.assertEqual(initial.status_code, 200)
        self.assertEqual(initial.json["data"]["profile"]["profile_completion"], 0)
        self.assertEqual(self.client.post("/api/doctors/me/documents", headers=doctor_headers).status_code, 404)
        saved = self.client.put("/api/doctors/me/profile", headers=doctor_headers, json={
            "full_name": "Profile Doctor", "phone": "+91 98765 43210",
            "qualification": "MBBS, MD", "specialization": "Obstetrics",
            "years_experience": 10,
            "hospital_or_clinic": "Rural Clinic", "clinic_type": "Clinic",
            "address": "Main Road", "state": "Maharashtra", "district": "Pune",
            "city": "Pune", "locality": "Market area", "pin_code": "411001",
            "consultation_timings": "9am–1pm", "working_days": ["Monday", "Tuesday"],
            "languages_spoken": ["Hindi", "Marathi"], "services_offered": ["ANC"],
            "consultation_fees": 500,
        })
        self.assertEqual(saved.status_code, 200)
        self.assertEqual(saved.json["data"]["profile"]["profile_completion"], 100)
        self.assertIsNone(saved.json["data"]["profile"]["medical_registration_number"])
        self.assertIsNone(saved.json["data"]["profile"]["state_medical_council"])
        self.assertIsNone(saved.json["data"]["profile"]["registration_year"])
        self.assertNotIn("documents", saved.json["data"]["profile"])

        admin = self.create_admin()
        admin_headers = self.auth_headers(admin)
        with patch("services.email_delivery.send_smtp_email"):
            approved = self.client.post(f"/api/admin/doctors/{doctor.id}/verification", headers=admin_headers,
                json={"action": "approve", "reason": "Professional and clinic profile reviewed."})
        self.assertEqual(approved.status_code, 200)
        self.assertEqual(approved.json["data"]["doctor"]["approval_status"], "approved")
        self.assertEqual(approved.json["data"]["doctor"]["profile_completion"], 100)
        self.assertNotIn("verification_document", approved.json["data"]["doctor"])

    def test_admin_approval_recalculates_completion_without_official_credentials(self):
        doctor = self.create_user(email="demo-doctor-no-credentials@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
        essential_fields = {
            "phone": "+91 98765 43210",
            "qualification": "MBBS",
            "specialization": "Obstetrics",
            "years_experience": 10,
            "hospital_or_clinic": "Rural Clinic",
            "clinic_type": "Clinic",
            "address": "Main Road",
            "state": "Maharashtra",
            "district": "Pune",
            "city": "Pune",
            "pin_code": "411001",
            "consultation_timings": "9am to 1pm",
            "working_days": '["Monday"]',
            "languages_spoken": '["Hindi"]',
            "services_offered": '["ANC"]',
        }
        for field, value in essential_fields.items():
            setattr(profile, field, value)
        # Simulate an existing stored percentage calculated with the old 18-field rule.
        profile.profile_completion = 83
        db.session.commit()

        admin_headers = self.auth_headers(self.create_admin())
        details = self.client.get(
            f"/api/admin/doctors/{doctor.id}", headers=admin_headers
        )
        self.assertEqual(details.json["data"]["doctor"]["profile_completion"], 100)
        with patch("services.email_delivery.send_smtp_email"):
            approved = self.client.post(
                f"/api/admin/doctors/{doctor.id}/approve", headers=admin_headers
            )
        self.assertEqual(approved.status_code, 200)
        data = approved.json["data"]["doctor"]
        self.assertEqual(data["approval_status"], "approved")
        self.assertEqual(data["profile_completion"], 100)
        self.assertIsNone(data["medical_registration_number"])
        self.assertIsNone(data["state_medical_council"])
        self.assertIsNone(data["registration_year"])
        self.assertEqual(
            DoctorVerificationEvent.query.filter_by(doctor_user_id=doctor.id).one().action,
            "approved",
        )

        incomplete = self.create_user(
            email="incomplete-demo-doctor@example.com", role="doctor"
        )
        incomplete_profile = DoctorProfile.query.filter_by(user_id=incomplete.id).one()
        incomplete_profile.approval_status = "pending"
        for field, value in essential_fields.items():
            if field != "qualification":
                setattr(incomplete_profile, field, value)
        incomplete_profile.profile_completion = 100
        db.session.commit()
        denied = self.client.post(
            f"/api/admin/doctors/{incomplete.id}/verification",
            headers=admin_headers,
            json={"action": "approve", "reason": "Review submitted profile."},
        )
        self.assertEqual(denied.status_code, 409)
        self.assertEqual(
            incomplete_profile.approval_status,
            "pending",
        )

    def test_pending_doctor_approval_sends_email_and_updates_route_access(self):
        doctor = self.create_user(email="newly-approved-doctor@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
        profile.approval_status = "pending"
        self.complete_demo_doctor_profile(profile)
        db.session.commit()
        doctor_headers = self.auth_headers(doctor)
        self.assertEqual(self.client.get("/api/patients", headers=doctor_headers).status_code, 403)

        admin_headers = self.auth_headers(self.create_admin())
        with patch("services.email_delivery.send_smtp_email") as send_email:
            approved = self.client.post(
                f"/api/admin/doctors/{doctor.id}/verification",
                headers=admin_headers,
                json={"action": "approve", "reason": "Profile reviewed."},
            )

        self.assertEqual(approved.status_code, 200)
        self.assertEqual(approved.json["data"]["doctor"]["approval_status"], "approved")
        send_email.assert_called_once()
        message = send_email.call_args.args[0]
        self.assertEqual(
            message["Subject"],
            "Your PregAI Rural Doctor Account Has Been Approved",
        )
        self.assertEqual(message["To"], doctor.email)
        body = message.get_body(preferencelist=("plain",)).get_content()
        self.assertIn("Dear Dr. Test Person", body)
        self.assertIn("approved by the Admin", body)
        self.assertIn("log in to PregAI Rural", body)
        self.assertIn("Doctor Dashboard", body)
        self.assertIn("does not represent independent verification of medical credentials", body)
        self.assertEqual(self.client.get("/api/patients", headers=doctor_headers).status_code, 200)

    def test_doctor_authorization_refreshes_identity_and_enforces_all_profile_states(self):
        doctor = self.create_user(email="authorization-state-doctor@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
        profile.approval_status = "pending"
        profile.is_active = True
        db.session.commit()

        login = self.client.post("/api/auth/login", json={
            "email": doctor.email,
            "password": "secure-pass-123",
            "role": "doctor",
        })
        self.assertEqual(login.status_code, 200)
        self.assertEqual(login.json["data"]["user"]["id"], doctor.id)
        claims = decode_token(login.json["data"]["access_token"])
        self.assertEqual(claims["sub"], doctor.id)
        self.assertEqual(claims["role"], "doctor")
        headers = {"Authorization": f"Bearer {login.json['data']['access_token']}"}
        self.assertEqual(self.client.get("/api/patients", headers=headers).status_code, 403)

        session = db.session()

        def update_profile_outside_the_cached_orm_state(status, active=True):
            previous_expire_on_commit = session.expire_on_commit
            session.expire_on_commit = False
            try:
                session.execute(
                    text("""
                        UPDATE doctor_profiles
                        SET approval_status = :status, is_active = :active
                        WHERE user_id = :user_id
                    """),
                    {"status": status, "active": active, "user_id": doctor.id},
                )
                session.commit()
            finally:
                session.expire_on_commit = previous_expire_on_commit

        # Simulate an Admin commit after a prior request has cached the pending row.
        update_profile_outside_the_cached_orm_state("approved")
        self.assertEqual(profile.approval_status, "pending")
        self.assertEqual(self.client.get("/api/patients", headers=headers).status_code, 200)

        update_profile_outside_the_cached_orm_state("rejected")
        self.assertEqual(self.client.get("/api/patients", headers=headers).status_code, 403)
        update_profile_outside_the_cached_orm_state("suspended", active=False)
        self.assertEqual(self.client.get("/api/patients", headers=headers).status_code, 403)
        update_profile_outside_the_cached_orm_state("approved", active=False)
        self.assertEqual(self.client.get("/api/patients", headers=headers).status_code, 403)
        update_profile_outside_the_cached_orm_state("legacy")
        self.assertEqual(self.client.get("/api/patients", headers=headers).status_code, 200)

    def test_approval_email_failure_does_not_undo_admin_approval(self):
        doctor = self.create_user(email="email-failure-doctor@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
        profile.approval_status = "pending"
        self.complete_demo_doctor_profile(profile)
        db.session.commit()
        admin_headers = self.auth_headers(self.create_admin())

        with patch(
            "services.email_delivery.send_smtp_email",
            side_effect=OSError("private SMTP failure details"),
        ) as send_email, self.assertLogs(self.app.logger.name, level="WARNING") as logs:
            response = self.client.post(
                f"/api/admin/doctors/{doctor.id}/approve", headers=admin_headers
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            db.session.get(DoctorProfile, doctor.id).approval_status,
            "approved",
        )
        send_email.assert_called_once()
        self.assertTrue(any("error_type=OSError" in entry for entry in logs.output))
        self.assertNotIn("private SMTP failure details", " ".join(logs.output))
        self.assertNotIn(doctor.email, " ".join(logs.output))

    def test_repeated_approval_and_legacy_approval_do_not_send_duplicate_email(self):
        admin_headers = self.auth_headers(self.create_admin())
        doctor = self.create_user(email="repeat-approval-doctor@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
        profile.approval_status = "pending"
        self.complete_demo_doctor_profile(profile)
        db.session.commit()
        with patch("services.email_delivery.send_smtp_email") as send_email:
            first = self.client.post(
                f"/api/admin/doctors/{doctor.id}/approve", headers=admin_headers
            )
            repeated = self.client.post(
                f"/api/admin/doctors/{doctor.id}/approve", headers=admin_headers
            )
            self.assertEqual(first.status_code, 200)
            self.assertEqual(repeated.status_code, 200)
            send_email.assert_called_once()

            legacy = self.create_user(email="legacy-no-email@example.com", role="doctor")
            legacy_profile = DoctorProfile.query.filter_by(user_id=legacy.id).one()
            legacy_profile.approval_status = "legacy"
            self.complete_demo_doctor_profile(legacy_profile)
            db.session.commit()
            legacy_approved = self.client.post(
                f"/api/admin/doctors/{legacy.id}/approve", headers=admin_headers
            )
            self.assertEqual(legacy_approved.status_code, 200)
            send_email.assert_called_once()

        rejected = self.create_user(email="rejected-doctor-access@example.com", role="doctor")
        DoctorProfile.query.filter_by(user_id=rejected.id).update(
            {"approval_status": "rejected"}
        )
        db.session.commit()
        self.assertEqual(
            self.client.get("/api/patients", headers=self.auth_headers(rejected)).status_code,
            403,
        )

    def test_admin_can_inspect_full_doctor_profile_and_request_information(self):
        admin = self.create_admin()
        doctor = self.create_user(email="admin-review-doctor@example.com", role="doctor")
        profile = DoctorProfile.query.filter_by(user_id=doctor.id).one()
        profile.phone = "+91 98765 43210"
        profile.qualification = "MBBS"
        profile.specialization = "Obstetrics"
        profile.medical_registration_number = "MMC-2020-123"
        profile.state_medical_council = "Maharashtra Medical Council"
        profile.registration_year = 2015
        profile.years_experience = 10
        profile.additional_qualifications = "MD"
        profile.hospital_or_clinic = "Rural Clinic"
        profile.clinic_type = "Clinic"
        profile.address = "Main Road"
        profile.state = "Maharashtra"
        profile.district = "Pune"
        profile.city = "Pune"
        profile.locality = "Market area"
        profile.pin_code = "411001"
        profile.consultation_timings = "9am to 1pm"
        profile.working_days = '["Monday"]'
        profile.languages_spoken = '["Hindi"]'
        profile.services_offered = '["ANC"]'
        profile.profile_completion = 100
        profile.profile_photo_path = f"{doctor.id}/photo/profile.png"
        db.session.commit()

        headers = self.auth_headers(admin)
        details = self.client.get(f"/api/admin/doctors/{doctor.id}", headers=headers)
        self.assertEqual(details.status_code, 200)
        self.assertEqual(details.json["data"]["doctor"]["qualification"], "MBBS")
        self.assertEqual(details.json["data"]["doctor"]["services_offered"], '["ANC"]')
        self.assertNotIn("photo_url", details.json["data"]["doctor"])
        self.app.config["SUPABASE_SERVICE_ROLE_KEY"] = "test-service-key"
        with patch(
            "routes.admin_routes.signed_private_url",
            return_value="https://storage.example/signed-photo",
        ) as sign_photo:
            photo_details = self.client.get(
                f"/api/admin/doctors/{doctor.id}", headers=headers
            )
        self.assertEqual(
            photo_details.json["data"]["doctor"]["photo_url"],
            "https://storage.example/signed-photo",
        )
        sign_photo.assert_called_once_with(profile.profile_photo_path, 300)
        self.app.config.pop("SUPABASE_SERVICE_ROLE_KEY")

        requested = self.client.post(
            f"/api/admin/doctors/{doctor.id}/verification",
            headers=headers,
            json={"action": "additional_documents", "reason": "Please clarify the clinic address."},
        )
        self.assertEqual(requested.status_code, 200)
        self.assertEqual(requested.json["data"]["doctor"]["approval_status"], "additional_documents")
        event = DoctorVerificationEvent.query.filter_by(doctor_user_id=doctor.id).one()
        self.assertEqual(event.action, "additional_documents")

    def test_invalid_roles_are_rejected(self):
        for role in ("admin", "Doctor", "", None):
            otp_response = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":role})
            self.assertEqual(otp_response.status_code, 400)
            registration = self.register(role=role)
            self.assertEqual(registration.status_code, 400)

    def test_otp_role_cannot_be_changed(self):
        self.add_otp(role="doctor")
        self.assertEqual(self.register(role="patient").status_code, 400)
        self.assertEqual(self.register(role="doctor").status_code, 201)

    def test_expired_otp(self):
        self.add_otp(expires_at=datetime.now(timezone.utc) - timedelta(seconds=1))
        self.assertEqual(self.register().status_code, 400)

    def test_otp_attempt_limit(self):
        self.add_otp()
        for _ in range(5):
            self.assertEqual(self.register(code="000000").status_code, 400)
        self.assertEqual(self.register().status_code, 400)

    def test_duplicate_email(self):
        self.add_otp()
        self.assertEqual(self.register().status_code, 201)
        self.add_otp()
        self.assertEqual(self.register().status_code, 409)

    @patch("routes.auth_routes._send_otp")
    def test_otp_request_rejects_existing_email(self, send):
        self.add_otp()
        self.register()
        response = self.client.post("/api/auth/otp", json={"email":"person@example.com", "role":"doctor"})
        self.assertEqual(response.status_code, 409)
        send.assert_not_called()

    def test_invalid_login_success_and_role_authorization(self):
        self.add_otp()
        self.register()
        unknown = self.client.post("/api/auth/login", json={"email":"missing@example.com", "password":"secure-pass-123", "role":"patient"})
        self.assertEqual(unknown.status_code, 401)
        self.assertEqual(self.client.post("/api/auth/login", json={"email":"person@example.com", "password":"wrong", "role":"patient"}).status_code, 401)
        wrong_role = self.client.post("/api/auth/login", json={"email":"person@example.com", "password":"secure-pass-123", "role":"doctor"})
        self.assertEqual(wrong_role.status_code, 403)
        response = self.client.post("/api/auth/login", json={"email":"person@example.com", "password":"secure-pass-123", "role":"patient"})
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json["data"]["access_token"])
        self.assertEqual(response.json["data"]["user"]["role"], "patient")
        invalid_role = self.client.post("/api/auth/login", json={"email":"person@example.com", "password":"secure-pass-123", "role":"admin"})
        self.assertEqual(invalid_role.status_code, 403)
        invalid_case = self.client.post("/api/auth/login", json={"email":"person@example.com", "password":"secure-pass-123", "role":"Patient"})
        self.assertEqual(invalid_case.status_code, 400)

    def test_login_rejects_malformed_json_and_invalid_email(self):
        malformed = self.client.post("/api/auth/login", data="{", content_type="application/json")
        not_object = self.client.post("/api/auth/login", json=["person@example.com", "password"])
        invalid_email = self.client.post("/api/auth/login", json={"email":"not-an-email", "password":"password", "role":"asha_worker"})
        self.assertEqual(malformed.status_code, 400)
        self.assertEqual(not_object.status_code, 400)
        self.assertEqual(invalid_email.status_code, 400)

    def test_login_returns_503_when_database_is_unavailable(self):
        with patch("routes.auth_routes.AuthUser.query") as query:
            query.filter_by.return_value.first.side_effect = OperationalError(
                "SELECT auth_users", {}, OSError("database is unavailable")
            )
            response = self.client.post("/api/auth/login", json={
                "email":"asha@example.com", "password":"secret-value", "role":"asha_worker"
            })
        self.assertEqual(response.status_code, 503)
        self.assertNotIn("secret-value", response.get_data(as_text=True))

    def test_login_does_not_report_schema_query_error_as_service_unavailable(self):
        with patch("routes.auth_routes.AuthUser.query") as query:
            query.filter_by.return_value.first.side_effect = ProgrammingError(
                "SELECT auth_users", {}, RuntimeError("missing relation")
            )
            response = self.client.post("/api/auth/login", json={
                "email":"asha@example.com", "password":"secret-value", "role":"asha_worker"
            })
        self.assertEqual(response.status_code, 500)
        self.assertNotIn("secret-value", response.get_data(as_text=True))

    def test_login_fails_closed_when_jwt_signing_configuration_is_missing(self):
        self.create_user(role="asha_worker")
        self.app.config["JWT_SECRET_KEY"] = None
        self.app.config["SECRET_KEY"] = None
        response = self.client.post("/api/auth/login", json={
            "email":"person@example.com", "password":"secure-pass-123", "role":"asha_worker"
        })
        self.assertEqual(response.status_code, 503)

    def test_invalid_patient_is_rejected_after_authentication(self):
        email = "patient-validation@example.com"
        self.add_otp(email=email, role="patient")
        self.assertEqual(self.register(email=email, role="patient").status_code, 201)
        login = self.client.post("/api/auth/login", json={"email": email, "password": "secure-pass-123", "role": "patient"})
        self.assertEqual(login.status_code, 200)
        token = login.json["data"]["access_token"]

        response = self.client.post(
            "/api/patients",
            headers={"Authorization": f"Bearer {token}"},
            json={"name": "Test Patient", "age": -1, "phone": "9999999999", "address": "Village", "preferred_language": "English"},
        )

        self.assertEqual(response.status_code, 400)
        self.assertIn("Age must be a whole number", response.json["message"])

    def test_invalid_patient_is_not_validated_before_authentication(self):
        response = self.client.post("/api/patients", json={"age": -1})
        self.assertEqual(response.status_code, 401)

    @patch("routes.auth_routes._send_password_reset")
    def test_password_reset_request_sends_hashed_token_for_registered_user(self, send):
        user = self.create_user(email="reset@example.com", role="doctor")

        response = self.client.post("/api/auth/password-reset/request", json={"email": user.email})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["data"]["message"], "If an account exists for this email, password-reset instructions will be sent.")
        send.assert_called_once()
        sent_email, raw_token = send.call_args.args
        self.assertEqual(sent_email, user.email)
        stored = PasswordResetToken.query.filter_by(user_id=user.id).one()
        self.assertEqual(stored.token_hash, hashlib.sha256(raw_token.encode()).hexdigest())
        self.assertNotEqual(stored.token_hash, raw_token)
        self.assertIsNone(stored.consumed_at)

    @patch("routes.auth_routes._send_password_reset")
    def test_password_reset_unknown_email_has_same_generic_response(self, send):
        response = self.client.post("/api/auth/password-reset/request", json={"email": "missing@example.com"})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["data"]["message"], "If an account exists for this email, password-reset instructions will be sent.")
        send.assert_not_called()
        self.assertEqual(PasswordResetToken.query.count(), 0)

    def test_password_reset_rejects_invalid_and_expired_tokens(self):
        user = self.create_user(email="expired-reset@example.com")
        expired = PasswordResetToken(
            id="expired-token-id",
            user_id=user.id,
            token_hash=hashlib.sha256(b"expired-reset-token-value-123456").hexdigest(),
            created_at=datetime.now(timezone.utc) - timedelta(minutes=20),
            expires_at=datetime.now(timezone.utc) - timedelta(minutes=5),
        )
        db.session.add(expired)
        db.session.commit()

        invalid = self.reset_password("invalid-reset-token-value-123456789")
        expired_response = self.reset_password("expired-reset-token-value-123456")

        self.assertEqual(invalid.status_code, 400)
        self.assertEqual(expired_response.status_code, 400)
        self.assertTrue(check_password_hash(user.password_hash, "secure-pass-123"))

    @patch("routes.auth_routes._send_password_reset")
    def test_password_reset_rejects_password_mismatch_and_weak_password(self, send):
        user = self.create_user(email="validation-reset@example.com")
        self.client.post("/api/auth/password-reset/request", json={"email": user.email})
        token = send.call_args.args[1]

        mismatch = self.reset_password(token, password="new-secure-pass-456", confirmation="different-pass-789")
        weak = self.reset_password(token, password="short")

        self.assertEqual(mismatch.status_code, 400)
        self.assertIn("do not match", mismatch.json["message"])
        self.assertEqual(weak.status_code, 400)
        self.assertIn("at least 8 characters", weak.json["message"])

    @patch("routes.auth_routes._send_password_reset")
    def test_password_reset_is_single_use_preserves_role_and_replaces_password(self, send):
        user = self.create_user(email="doctor-reset@example.com", role="doctor")
        self.client.post("/api/auth/password-reset/request", json={"email": user.email})
        token = send.call_args.args[1]

        changed = self.reset_password(token, role="patient")
        reused = self.reset_password(token)

        self.assertEqual(changed.status_code, 200)
        self.assertEqual(reused.status_code, 400)
        db.session.refresh(user)
        self.assertEqual(user.role, "doctor")
        self.assertTrue(user.email_verified)
        self.assertTrue(check_password_hash(user.password_hash, "new-secure-pass-456"))
        self.assertFalse(check_password_hash(user.password_hash, "secure-pass-123"))

        new_login = self.client.post("/api/auth/login", json={"email": user.email, "password": "new-secure-pass-456", "role": "doctor"})
        old_login = self.client.post("/api/auth/login", json={"email": user.email, "password": "secure-pass-123", "role": "doctor"})
        self.assertEqual(new_login.status_code, 200)
        self.assertEqual(old_login.status_code, 401)

    @patch("routes.auth_routes._send_password_reset")
    def test_password_reset_request_is_rate_limited_without_changing_response(self, send):
        user = self.create_user(email="limited-reset@example.com")
        responses = [
            self.client.post("/api/auth/password-reset/request", json={"email": user.email})
            for _ in range(4)
        ]

        self.assertTrue(all(response.status_code == 200 for response in responses))
        messages = [response.json["data"]["message"] for response in responses]
        self.assertEqual(len(set(messages)), 1)
        self.assertEqual(send.call_count, 3)

    def test_password_reset_request_validates_email(self):
        response = self.client.post("/api/auth/password-reset/request", json={"email": "not-an-email"})
        self.assertEqual(response.status_code, 400)

    @patch("routes.auth_routes._send_password_reset", side_effect=RuntimeError("delivery failure"))
    def test_password_reset_delivery_failure_keeps_generic_response_and_invalidates_token(self, send):
        user = self.create_user(email="delivery-reset@example.com")
        response = self.client.post("/api/auth/password-reset/request", json={"email": user.email})

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["data"]["message"], "If an account exists for this email, password-reset instructions will be sent.")
        sent_email, raw_token = send.call_args.args
        self.assertEqual(sent_email, user.email)
        stored = PasswordResetToken.query.filter_by(user_id=user.id).one()
        self.assertIsNotNone(stored.consumed_at)
        self.assertEqual(self.reset_password(raw_token).status_code, 400)
