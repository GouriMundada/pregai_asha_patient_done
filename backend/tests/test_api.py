import sys
import hashlib
from pathlib import Path
import unittest
from unittest.mock import patch

BACKEND = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(BACKEND))
from app import create_app
from config import TestConfig
from models import (
    AuthUser,
    db,
    EmailOtp,
    PasswordResetToken,
    Patient,
    PatientDoctorAssignment,
)
from werkzeug.security import check_password_hash, generate_password_hash
from datetime import datetime, timedelta, timezone
from sqlalchemy.exc import OperationalError, ProgrammingError, SQLAlchemyError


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
        return AuthUser.query.filter_by(email=email).one()

    def auth_headers(self, user):
        login = self.client.post("/api/auth/login", json={
            "email": user.email, "password": "secure-pass-123", "role": user.role,
        })
        self.assertEqual(login.status_code, 200)
        return {"Authorization": f"Bearer {login.json['data']['access_token']}"}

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
            user = self.client.post("/api/auth/login", json={"email":email, "password":"secure-pass-123", "role":role})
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
        self.assertEqual(invalid_role.status_code, 400)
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
