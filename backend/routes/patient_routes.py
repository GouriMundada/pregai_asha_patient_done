from uuid import uuid4

from datetime import datetime, timezone
from flask import Blueprint, g
from sqlalchemy.exc import IntegrityError

from models import AncVisit, AuthUser, Patient, PatientDoctorAssignment, PregnancyRecord, RiskAssessment, db
from services.authorization import accessible_patient, patient_scope, require_roles
from services.storage import create_item, delete_item, update_item
from utils.responses import error, success
from utils.validation import validate_patient, validate_pregnancy
from .common import json_body, storage_errors

bp = Blueprint("patients", __name__)
DATA_ROLES = ("patient", "doctor", "asha_worker")


@bp.get("/patients")
@require_roles(*DATA_ROLES)
@storage_errors
def list_patients():
    return success([patient.to_dict() for patient in patient_scope(g.auth_user).order_by(Patient.name).all()])


@bp.get("/patients/me")
@require_roles("patient")
@storage_errors
def get_my_patient():
    patient = Patient.query.filter_by(auth_user_id=g.auth_user.id).first()
    if patient is None and g.auth_user.email_verified:
        patient = Patient.query.filter(
            db.func.lower(Patient.email) == g.auth_user.email.lower(),
            Patient.auth_user_id.is_(None),
        ).first()
        if patient is not None:
            patient.auth_user_id = g.auth_user.id
            db.session.commit()
    if patient is None:
        return success({"patient": None})
    result = patient.to_dict()
    result["pregnancies"] = [item.to_dict() for item in PregnancyRecord.query.filter_by(patient_id=patient.id).order_by(PregnancyRecord.created_at.desc()).all()]
    result["anc_visits"] = [item.to_dict() for item in AncVisit.query.filter_by(patient_id=patient.id).order_by(AncVisit.visit_date.desc()).all()]
    result["risk_assessments"] = [item.to_dict() for item in RiskAssessment.query.filter_by(patient_id=patient.id).order_by(RiskAssessment.assessed_at.desc()).all()]
    return success({"patient": result})


@bp.get("/patients/<patient_id>")
@require_roles(*DATA_ROLES)
@storage_errors
def get_patient(patient_id):
    patient = accessible_patient(patient_id, g.auth_user)
    if patient is None:
        return error("Patient not found", 404)
    result = patient.to_dict()
    result["pregnancies"] = [item.to_dict() for item in PregnancyRecord.query.filter_by(patient_id=patient_id).order_by(PregnancyRecord.created_at.desc()).all()]
    result["anc_visits"] = [item.to_dict() for item in AncVisit.query.filter_by(patient_id=patient_id).order_by(AncVisit.visit_date.desc()).all()]
    result["risk_assessments"] = [item.to_dict() for item in RiskAssessment.query.filter_by(patient_id=patient_id).order_by(RiskAssessment.assessed_at.desc()).all()]
    return success({"patient": result})


@bp.post("/patients")
@require_roles("patient", "asha_worker")
@storage_errors
def create_patient():
    data = json_body()
    if data is None:
        return error("Request body must be a JSON object")
    pregnancy = data.pop("pregnancy", None)
    doctor_email = data.pop("assigned_doctor_email", None)
    errors = validate_patient(data)
    if pregnancy is not None:
        if not isinstance(pregnancy, dict):
            errors.append("Pregnancy information must be an object")
        else:
            errors.extend(validate_pregnancy(pregnancy))
    if errors:
        return error(errors[0])

    auth_user_id = None
    created_by_user_id = None
    assigned_doctor_id = None
    if g.auth_user.role == "patient":
        auth_user_id = g.auth_user.id
        data["email"] = g.auth_user.email
        if Patient.query.filter_by(auth_user_id=auth_user_id).first():
            return error("A health record is already linked to this account.", 409)
    else:
        created_by_user_id = g.auth_user.id
        patient_email = (data.get("email") or "").strip().lower()
        data["email"] = patient_email or None
        if patient_email:
            linked_account = AuthUser.query.filter_by(email=patient_email, role="patient", email_verified=True).first()
            if linked_account is not None:
                if Patient.query.filter_by(auth_user_id=linked_account.id).first():
                    return error("That Patient account already has a linked health record.", 409)
                auth_user_id = linked_account.id
        if doctor_email:
            doctor = AuthUser.query.filter_by(email=str(doctor_email).strip().lower(), role="doctor", email_verified=True).first()
            if doctor is None:
                return error("No verified Doctor account matches that email.", 404)
            assigned_doctor_id = doctor.id

    data["id"] = str(data.get("id") or uuid4())
    data["created_at"] = datetime.now(timezone.utc)
    data["updated_at"] = data["created_at"]
    data["auth_user_id"] = auth_user_id
    data["created_by_user_id"] = created_by_user_id
    data["assigned_doctor_id"] = assigned_doctor_id
    try:
        patient = Patient(**data)
        db.session.add(patient)
        if assigned_doctor_id is not None:
            db.session.add(PatientDoctorAssignment(
                id=str(uuid4()), patient_id=patient.id,
                doctor_user_id=assigned_doctor_id,
                assigned_by_user_id=g.auth_user.id, status="active",
                reason="Assigned during ASHA patient registration",
                created_at=data["created_at"], updated_at=data["updated_at"],
            ))
        pregnancy_record = None
        if pregnancy is not None:
            pregnancy_record = PregnancyRecord(
                id=str(pregnancy.get("id") or uuid4()),
                patient_id=patient.id,
                lmp=pregnancy.get("lmp"),
                gestational_age_weeks=pregnancy.get("gestational_age_weeks"),
                edd=pregnancy.get("edd"),
                gravidity=pregnancy.get("gravidity"),
                parity=pregnancy.get("parity"),
                pregnancy_type=pregnancy.get("pregnancy_type"),
                previous_preeclampsia=pregnancy.get("previous_preeclampsia"),
                previous_gestational_diabetes=pregnancy.get("previous_gestational_diabetes"),
                previous_c_section=pregnancy.get("previous_c_section"),
                created_at=data["created_at"],
                updated_at=data["updated_at"],
            )
            db.session.add(pregnancy_record)
        db.session.commit()
        result = patient.to_dict()
        if pregnancy_record is not None:
            result["pregnancy"] = pregnancy_record.to_dict()
        return success(result, 201)
    except IntegrityError:
        db.session.rollback()
        return error("A linked health record already exists or the supplied record ID is already in use.", 409)


@bp.put("/patients/<patient_id>")
@require_roles(*DATA_ROLES)
@storage_errors
def update_patient(patient_id):
    data = json_body()
    if data is None:
        return error("Request body must be a JSON object")
    errors = validate_patient(data, partial=True)
    if errors:
        return error(errors[0])
    patient = accessible_patient(patient_id, g.auth_user)
    if patient is None:
        if db.session.get(Patient, patient_id) is not None:
            return error("Patient not found", 404)
        if g.auth_user.role not in {"patient", "asha_worker"}:
            return error("This account is not authorized to create patient records.", 403)
        errors = validate_patient(data)
        if errors:
            return error(errors[0])
        doctor_email = data.pop("assigned_doctor_email", None)
        created = {
            **data,
            "id": patient_id,
            "created_at": datetime.now(timezone.utc),
            "updated_at": datetime.now(timezone.utc),
            "auth_user_id": g.auth_user.id if g.auth_user.role == "patient" else None,
            "created_by_user_id": g.auth_user.id if g.auth_user.role == "asha_worker" else None,
        }
        if g.auth_user.role == "patient":
            created["email"] = g.auth_user.email
        else:
            patient_email = str(data.get("email", "")).strip().lower()
            created["email"] = patient_email or None
            linked = AuthUser.query.filter_by(email=patient_email, role="patient", email_verified=True).first() if patient_email else None
            if linked is not None:
                if Patient.query.filter_by(auth_user_id=linked.id).first():
                    return error("That Patient account already has a linked health record.", 409)
                created["auth_user_id"] = linked.id
            if doctor_email:
                doctor = AuthUser.query.filter_by(email=str(doctor_email).strip().lower(), role="doctor", email_verified=True).first()
                if doctor is None:
                    return error("No verified Doctor account matches that email.", 404)
                created["assigned_doctor_id"] = doctor.id
        created_patient = create_item(Patient, created)
        if doctor_email and g.auth_user.role == "asha_worker":
            now = datetime.now(timezone.utc)
            db.session.add(PatientDoctorAssignment(
                id=str(uuid4()), patient_id=patient_id,
                doctor_user_id=created["assigned_doctor_id"],
                assigned_by_user_id=g.auth_user.id, status="active",
                reason="Assigned during ASHA patient synchronization",
                created_at=now, updated_at=now,
            ))
            db.session.commit()
        return success(created_patient, 201)
    # Ownership and assignment are changed only through explicit authorized flows.
    data.pop("id", None)
    for field in ("auth_user_id", "created_by_user_id", "assigned_doctor_id"):
        data.pop(field, None)
    data.pop("email", None)
    doctor_email = data.pop("assigned_doctor_email", None)
    if doctor_email is not None:
        if g.auth_user.role != "asha_worker":
            return error("Only the responsible ASHA Worker may assign a Doctor.", 403)
        doctor = AuthUser.query.filter_by(email=str(doctor_email).strip().lower(), role="doctor", email_verified=True).first()
        if not str(doctor_email).strip():
            now = datetime.now(timezone.utc)
            PatientDoctorAssignment.query.filter_by(patient_id=patient_id, status="active").update(
                {"status": "revoked", "updated_at": now}, synchronize_session=False
            )
            patient.assigned_doctor_id = None
        else:
            if doctor is None:
                return error("No verified Doctor account matches that email.", 404)
            active_assignment = PatientDoctorAssignment.query.filter_by(
                patient_id=patient_id,
                doctor_user_id=doctor.id,
                status="active",
            ).first()
            if patient.assigned_doctor_id != doctor.id or active_assignment is None:
                now = datetime.now(timezone.utc)
                PatientDoctorAssignment.query.filter(
                    PatientDoctorAssignment.patient_id == patient_id,
                    PatientDoctorAssignment.status == "active",
                    PatientDoctorAssignment.doctor_user_id != doctor.id,
                ).update(
                    {"status": "revoked", "updated_at": now}, synchronize_session=False
                )
                patient.assigned_doctor_id = doctor.id
                if active_assignment is None:
                    db.session.add(PatientDoctorAssignment(
                        id=str(uuid4()), patient_id=patient_id, doctor_user_id=doctor.id,
                        assigned_by_user_id=g.auth_user.id, status="active",
                        reason="Assigned by the responsible ASHA Worker",
                        created_at=now, updated_at=now,
                    ))
    result = update_item(Patient, patient_id, data)
    if doctor_email is not None:
        db.session.commit()
        result["assigned_doctor_id"] = patient.assigned_doctor_id
    return success(result)


@bp.delete("/patients/<patient_id>")
@require_roles("asha_worker")
@storage_errors
def remove_patient(patient_id):
    if accessible_patient(patient_id, g.auth_user) is None:
        return error("Patient not found", 404)
    return ("", 204) if delete_item(Patient, patient_id) else error("Patient not found", 404)


@bp.post("/patients/<patient_id>/assignments")
@require_roles("patient", "asha_worker")
@storage_errors
def request_doctor_assignment(patient_id):
    """ASHA owners can grant access; patients can request a named Doctor."""
    patient = accessible_patient(patient_id, g.auth_user)
    if patient is None:
        return error("Patient not found", 404)
    data = json_body()
    if data is None:
        return error("Request body must be a JSON object")
    doctor_email = str(data.get("doctor_email", "")).strip().lower()
    doctor = AuthUser.query.filter_by(email=doctor_email, role="doctor", email_verified=True).first()
    if doctor is None:
        return error("No verified Doctor account matches that email.", 404)
    reason = data.get("reason")
    if reason is not None and (not isinstance(reason, str) or len(reason) > 1000):
        return error("Assignment reason must be 1000 characters or fewer.")
    now = datetime.now(timezone.utc)
    status = "active" if g.auth_user.role == "asha_worker" else "requested"
    assignment = PatientDoctorAssignment(
        id=str(uuid4()), patient_id=patient_id, doctor_user_id=doctor.id,
        assigned_by_user_id=g.auth_user.id, status=status, reason=reason,
        created_at=now, updated_at=now,
    )
    if status == "active":
        # Reassignment revokes prior access while retaining its audit row.
        PatientDoctorAssignment.query.filter_by(patient_id=patient_id, status="active").update(
            {"status": "revoked", "updated_at": now}, synchronize_session=False
        )
        patient.assigned_doctor_id = doctor.id
    db.session.add(assignment)
    db.session.commit()
    return success(assignment.to_dict(), 201)


@bp.post("/patient-assignments/<assignment_id>/accept")
@require_roles("doctor")
@storage_errors
def accept_doctor_assignment(assignment_id):
    assignment = db.session.get(PatientDoctorAssignment, assignment_id)
    if assignment is None or assignment.doctor_user_id != g.auth_user.id or assignment.status != "requested":
        return error("Assignment request not found", 404)
    patient = db.session.get(Patient, assignment.patient_id)
    if patient is None:
        return error("Patient not found", 404)
    now = datetime.now(timezone.utc)
    PatientDoctorAssignment.query.filter_by(patient_id=patient.id, status="active").update(
        {"status": "revoked", "updated_at": now}, synchronize_session=False
    )
    patient.assigned_doctor_id = g.auth_user.id
    assignment.status = "active"
    assignment.updated_at = now
    db.session.commit()
    return success(assignment.to_dict())


@bp.delete("/patient-assignments/<assignment_id>")
@require_roles("patient", "doctor", "asha_worker")
@storage_errors
def revoke_doctor_assignment(assignment_id):
    assignment = db.session.get(PatientDoctorAssignment, assignment_id)
    if assignment is None or assignment.status != "active":
        return error("Active assignment not found", 404)
    patient = db.session.get(Patient, assignment.patient_id)
    user = g.auth_user
    allowed = (
        user.role == "asha_worker" and patient.created_by_user_id == user.id
        or user.role == "patient" and patient.auth_user_id == user.id
        or user.role == "doctor" and assignment.doctor_user_id == user.id
    )
    if not allowed:
        return error("This account is not authorized to revoke the assignment.", 403)
    now = datetime.now(timezone.utc)
    assignment.status = "revoked"
    assignment.updated_at = now
    if patient.assigned_doctor_id == assignment.doctor_user_id:
        patient.assigned_doctor_id = None
    db.session.commit()
    return success(assignment.to_dict())
