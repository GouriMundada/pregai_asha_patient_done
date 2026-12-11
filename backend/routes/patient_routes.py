from uuid import uuid4

from datetime import datetime, timezone
from flask import Blueprint, current_app, g, request
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from models import AncVisit, AuthUser, DoctorProfile, Patient, PatientDoctorAssignment, PregnancyRecord, RiskAssessment, db
from services.authorization import accessible_patient, patient_scope, require_roles
from services.storage import create_item, delete_item, update_item
from utils.responses import error, success
from utils.validation import normalize_optional_patient_email, validate_patient, validate_pregnancy
from services.private_storage import PrivateStorageError, signed_private_url
from .common import json_body, storage_errors

bp = Blueprint("patients", __name__)
DATA_ROLES = ("patient", "doctor", "asha_worker")
ELIGIBLE_DOCTOR_STATUSES = ("approved", "legacy")


def _selectable_doctors():
    return AuthUser.query.join(
        DoctorProfile, DoctorProfile.user_id == AuthUser.id
    ).filter(
        AuthUser.role == "doctor",
        AuthUser.email_verified.is_(True),
        DoctorProfile.approval_status.in_(ELIGIBLE_DOCTOR_STATUSES),
        DoctorProfile.is_active.is_(True),
    )


def _selectable_doctor(user_id):
    if not isinstance(user_id, str) or not user_id.strip():
        return None
    return _selectable_doctors().filter(AuthUser.id == user_id.strip()).first()


def _selectable_doctor_by_email(email):
    if not isinstance(email, str) or not email.strip():
        return None
    return _selectable_doctors().filter(
        AuthUser.email == email.strip().lower()
    ).first()


@bp.get("/doctors/directory")
@require_roles("patient", "asha_worker")
@storage_errors
def doctor_directory():
    try:
        query = AuthUser.query.join(
            DoctorProfile, DoctorProfile.user_id == AuthUser.id
        ).filter(
            AuthUser.role == "doctor",
            AuthUser.email_verified.is_(True),
            DoctorProfile.approval_status.in_(ELIGIBLE_DOCTOR_STATUSES),
            DoctorProfile.is_active.is_(True),
        )
        filters = {
            "name": AuthUser.full_name,
            "specialization": DoctorProfile.specialization,
            "hospital": DoctorProfile.hospital_or_clinic,
            "city": DoctorProfile.city,
            "district": DoctorProfile.district,
            "state": DoctorProfile.state,
            "pin_code": DoctorProfile.pin_code,
        }
        for key, column in filters.items():
            value = request.args.get(key, "").strip()
            if value:
                query = query.filter(column.ilike(f"%{value}%"))
        doctors = query.order_by(AuthUser.full_name).all()
        profiles = {
            profile.user_id: profile
            for profile in DoctorProfile.query.filter(
                DoctorProfile.user_id.in_([doctor.id for doctor in doctors])
            ).all()
        } if doctors else {}
        results = []
        for doctor in doctors:
            profile = profiles[doctor.id]
            item = {
                "id": doctor.id,
                "full_name": doctor.full_name,
                "specialization": profile.specialization,
                "qualification": profile.qualification,
                "years_experience": profile.years_experience,
                "hospital_or_clinic": profile.hospital_or_clinic,
                "clinic_type": profile.clinic_type,
                "city": profile.city,
                "district": profile.district,
                "state": profile.state,
                "pin_code": profile.pin_code,
                "languages_spoken": profile.languages_spoken,
                "profile_approved": profile.approval_status == "approved",
            }
            if profile.profile_photo_path and current_app.config.get("SUPABASE_SERVICE_ROLE_KEY"):
                try:
                    item["photo_url"] = signed_private_url(profile.profile_photo_path, 300)
                except PrivateStorageError:
                    item["photo_url"] = None
            results.append(item)
        return success(results)
    except SQLAlchemyError:
        db.session.rollback()
        return error("Doctor directory is unavailable right now.", 503)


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
    normalize_optional_patient_email(data)
    pregnancy = data.pop("pregnancy", None)
    selected_doctor_id = data.pop("assigned_doctor_id", None)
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
    requested_doctor_id = None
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
        if doctor_email and selected_doctor_id is None:
            doctor = _selectable_doctor_by_email(doctor_email)
            if doctor is None:
                return error("No verified Doctor account matches that email.", 404)
            assigned_doctor_id = doctor.id

    if selected_doctor_id is not None:
        doctor = _selectable_doctor(selected_doctor_id)
        if doctor is None:
            return error("The selected Doctor is not available for assignment.", 404)
        if g.auth_user.role == "patient":
            requested_doctor_id = doctor.id
        else:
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
        if assigned_doctor_id is not None or requested_doctor_id is not None:
            doctor_user_id = requested_doctor_id or assigned_doctor_id
            assignment_status = "requested" if requested_doctor_id else "active"
            db.session.add(PatientDoctorAssignment(
                id=str(uuid4()), patient_id=patient.id,
                doctor_user_id=doctor_user_id,
                assigned_by_user_id=g.auth_user.id, status=assignment_status,
                reason=("Assigned during ASHA patient registration"
                        if g.auth_user.role == "asha_worker"
                        else "Requested during patient registration"),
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
    normalize_optional_patient_email(data)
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
        selected_doctor_id = data.pop("assigned_doctor_id", None)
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
            # The payload may contain JSON null. Never stringify None here:
            # str(None).lower() becomes the colliding literal "none".
            patient_email = data.get("email")
            created["email"] = patient_email
            linked = AuthUser.query.filter_by(email=patient_email, role="patient", email_verified=True).first() if patient_email else None
            if linked is not None:
                if Patient.query.filter_by(auth_user_id=linked.id).first():
                    return error("That Patient account already has a linked health record.", 409)
                created["auth_user_id"] = linked.id
            if patient_email and Patient.query.filter(
                db.func.lower(Patient.email) == patient_email
            ).first():
                return error("A patient record with this email already exists.", 409)
            if doctor_email and selected_doctor_id is None:
                doctor = _selectable_doctor_by_email(doctor_email)
                if doctor is None:
                    return error("No verified Doctor account matches that email.", 404)
                created["assigned_doctor_id"] = doctor.id
        requested_doctor_id = None
        if selected_doctor_id is not None:
            doctor = _selectable_doctor(selected_doctor_id)
            if doctor is None:
                return error("The selected Doctor is not available for assignment.", 404)
            if g.auth_user.role == "patient":
                requested_doctor_id = doctor.id
            else:
                created["assigned_doctor_id"] = doctor.id
        created_patient = create_item(Patient, created)
        if created.get("assigned_doctor_id") is not None or requested_doctor_id is not None:
            now = datetime.now(timezone.utc)
            doctor_user_id = requested_doctor_id or created["assigned_doctor_id"]
            assignment_status = "requested" if requested_doctor_id else "active"
            db.session.add(PatientDoctorAssignment(
                id=str(uuid4()), patient_id=patient_id,
                doctor_user_id=doctor_user_id,
                assigned_by_user_id=g.auth_user.id, status=assignment_status,
                reason=("Assigned during ASHA patient synchronization"
                        if g.auth_user.role == "asha_worker"
                        else "Requested during patient registration"),
                created_at=now, updated_at=now,
            ))
            db.session.commit()
        return success(created_patient, 201)
    # Ownership and assignment are changed only through explicit authorized flows.
    data.pop("id", None)
    for field in ("auth_user_id", "created_by_user_id"):
        data.pop(field, None)
    data.pop("email", None)
    # Older null handling may have persisted Python's None as the literal
    # "none". Clear only that non-address placeholder on this authorized row;
    # any real existing email remains untouched.
    existing_email = {"email": patient.email}
    normalize_optional_patient_email(existing_email)
    if patient.email is not None and existing_email["email"] is None:
        patient.email = None
    selected_doctor_id = data.pop("assigned_doctor_id", None)
    doctor_email = data.pop("assigned_doctor_email", None)
    if selected_doctor_id is not None and doctor_email not in (None, ""):
        return error("Submit one Doctor selection.")
    if selected_doctor_id is not None:
        doctor = _selectable_doctor(selected_doctor_id)
        if doctor is None:
            return error("The selected Doctor is not available for assignment.", 404)
        if g.auth_user.role not in {"patient", "asha_worker"}:
            return error("This account is not authorized to assign a Doctor.", 403)
        if g.auth_user.role == "patient":
            requested_assignment = PatientDoctorAssignment.query.filter_by(
                patient_id=patient_id,
                doctor_user_id=doctor.id,
                status="requested",
            ).first()
            if requested_assignment is None:
                now = datetime.now(timezone.utc)
                db.session.add(PatientDoctorAssignment(
                    id=str(uuid4()), patient_id=patient_id,
                    doctor_user_id=doctor.id,
                    assigned_by_user_id=g.auth_user.id, status="requested",
                    reason="Requested during patient registration",
                    created_at=now, updated_at=now,
                ))
        else:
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
                        id=str(uuid4()), patient_id=patient_id,
                        doctor_user_id=doctor.id,
                        assigned_by_user_id=g.auth_user.id, status="active",
                        reason="Assigned by the responsible ASHA Worker",
                        created_at=now, updated_at=now,
                    ))
    if doctor_email is not None and selected_doctor_id is None:
        if g.auth_user.role != "asha_worker":
            return error("Only the responsible ASHA Worker may assign a Doctor.", 403)
        doctor = _selectable_doctor_by_email(doctor_email) if str(doctor_email).strip() else None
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
    if selected_doctor_id is not None or doctor_email is not None:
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
    doctor = _selectable_doctor_by_email(doctor_email)
    if doctor is None:
        return error("No verified Doctor account matches that email.", 404)
    reason = data.get("reason")
    if reason is not None and (not isinstance(reason, str) or len(reason) > 1000):
        return error("Assignment reason must be 1000 characters or fewer.")
    now = datetime.now(timezone.utc)
    status = "active" if g.auth_user.role == "asha_worker" else "requested"
    existing = PatientDoctorAssignment.query.filter_by(
        patient_id=patient_id,
        doctor_user_id=doctor.id,
        status=status,
    ).first()
    if existing is not None:
        # Repeated submissions must not create duplicate active grants or
        # duplicate pending requests. Return the existing auditable row.
        return success(existing.to_dict())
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


@bp.get("/patient-assignment-requests")
@require_roles("doctor")
@storage_errors
def list_patient_assignment_requests():
    """Return only minimal pending requests addressed to the signed-in Doctor."""
    requests = (
        db.session.query(PatientDoctorAssignment, Patient)
        .join(Patient, Patient.id == PatientDoctorAssignment.patient_id)
        .filter(
            PatientDoctorAssignment.doctor_user_id == g.auth_user.id,
            PatientDoctorAssignment.status == "requested",
        )
        .order_by(PatientDoctorAssignment.created_at.desc())
        .all()
    )
    return success([{
        "id": assignment.id,
        "patient_name": patient.name,
        "requested_at": assignment.created_at.isoformat(),
    } for assignment, patient in requests])


@bp.post("/patient-assignments/<assignment_id>/reject")
@require_roles("doctor")
@storage_errors
def reject_doctor_assignment(assignment_id):
    assignment = db.session.get(PatientDoctorAssignment, assignment_id)
    if (assignment is None or assignment.doctor_user_id != g.auth_user.id
            or assignment.status != "requested"):
        return error("Assignment request not found", 404)
    assignment.status = "rejected"
    assignment.updated_at = datetime.now(timezone.utc)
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
