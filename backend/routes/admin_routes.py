import re
import uuid
from datetime import datetime, timezone

from flask import Blueprint, current_app, g, request
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from werkzeug.security import generate_password_hash

from models import AuthUser, DoctorProfile, DoctorVerificationEvent, db
from services.authorization import require_roles
from services.doctor_profile_completion import profile_completion
from services.email_delivery import notify_doctor_approved
from services.private_storage import PrivateStorageError, signed_private_url
from utils.responses import error, success

bp = Blueprint("admin", __name__)
PROFILE_FIELDS = (
    "phone", "hospital_or_clinic", "specialization", "qualification", "location"
)


def _doctor_data(user, profile, *, include_photo_url=False):
    profile = profile or DoctorProfile(
        user_id=user.id, approval_status="pending", is_active=False,
        created_at=user.created_at,
    )
    result = {
        "id": user.id,
        "full_name": user.full_name,
        "email": user.email,
        "phone": profile.phone,
        "hospital_or_clinic": profile.hospital_or_clinic,
        "specialization": profile.specialization,
        "qualification": profile.qualification,
        "location": profile.location,
        "medical_registration_number": profile.medical_registration_number,
        "state_medical_council": profile.state_medical_council,
        "registration_year": profile.registration_year,
        "years_experience": profile.years_experience,
        "additional_qualifications": profile.additional_qualifications,
        "clinic_type": profile.clinic_type,
        "address": profile.address,
        "state": profile.state,
        "district": profile.district,
        "city": profile.city,
        "locality": profile.locality,
        "pin_code": profile.pin_code,
        "consultation_timings": profile.consultation_timings,
        "working_days": profile.working_days,
        "consultation_fees": float(profile.consultation_fees) if profile.consultation_fees is not None else None,
        "languages_spoken": profile.languages_spoken,
        "services_offered": profile.services_offered,
        "profile_completion": profile_completion(profile),
        "verification_history": [{"action": event.action, "reason": event.reason, "created_at": event.created_at.isoformat()} for event in DoctorVerificationEvent.query.filter_by(doctor_user_id=user.id).order_by(DoctorVerificationEvent.created_at.desc()).limit(20).all()],
        "approval_status": profile.approval_status,
        "is_active": profile.is_active,
        "reviewed_by_user_id": profile.reviewed_by_user_id,
        "reviewed_at": profile.reviewed_at.isoformat() if profile.reviewed_at else None,
        "created_at": user.created_at.isoformat() if user.created_at else None,
    }
    if include_photo_url and profile.profile_photo_path and current_app.config.get("SUPABASE_SERVICE_ROLE_KEY"):
        try:
            result["photo_url"] = signed_private_url(profile.profile_photo_path, 300)
        except PrivateStorageError:
            result["photo_url"] = None
    return result


def _doctor(user_id, *, lock_profile=False):
    user = AuthUser.query.filter_by(id=user_id, role="doctor").first()
    if user is None:
        return None, None
    profile_query = DoctorProfile.query.filter_by(user_id=user.id)
    if lock_profile:
        profile_query = profile_query.with_for_update()
    profile = profile_query.first()
    return user, profile


@bp.get("/admin/doctors")
@require_roles("admin")
def list_doctors():
    status = request.args.get("status")
    query = AuthUser.query.filter_by(role="doctor").order_by(AuthUser.created_at.desc())
    if status:
        query = query.join(DoctorProfile, DoctorProfile.user_id == AuthUser.id).filter(
            DoctorProfile.approval_status == status
        )
    try:
        users = query.all()
        profiles = {
            profile.user_id: profile
            for profile in DoctorProfile.query.filter(
                DoctorProfile.user_id.in_([user.id for user in users])
            ).all()
        } if users else {}
        return success([_doctor_data(user, profiles.get(user.id)) for user in users])
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to load Doctor accounts right now.", 503)


@bp.post("/admin/doctors")
@require_roles("admin")
def register_doctor():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("Request body must be a JSON object.", 400)
    name = data.get("full_name")
    email = data.get("email")
    password = data.get("password")
    if not isinstance(name, str) or not name.strip() or len(name.strip()) > 200:
        return error("Enter a valid Doctor name.", 400)
    if not isinstance(email, str) or len(email) > 254 or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email.strip()):
        return error("Enter a valid email address.", 400)
    if not isinstance(password, str) or len(password) < 12:
        return error("Set an initial password with at least 12 characters.", 400)
    values = {}
    for field in PROFILE_FIELDS:
        value = data.get(field, "")
        if not isinstance(value, str) or len(value.strip()) > 200:
            return error(f"{field.replace('_', ' ').capitalize()} must be 200 characters or fewer.", 400)
        values[field] = value.strip() or None
    if values["phone"] and not re.fullmatch(r"[+0-9 ()-]{7,20}", values["phone"]):
        return error("Enter a valid phone number.", 400)
    now = datetime.now(timezone.utc)
    user = AuthUser(
        id=str(uuid.uuid4()), full_name=name.strip(), email=email.strip().lower(),
        password_hash=generate_password_hash(password), role="doctor",
        email_verified=True, created_at=now,
    )
    profile = DoctorProfile(
        user_id=user.id, approval_status="pending", is_active=True,
        created_at=now, **values,
    )
    try:
        db.session.add_all([user, profile])
        db.session.commit()
        return success({"doctor": _doctor_data(user, profile)}, 201)
    except IntegrityError:
        db.session.rollback()
        return error("An account with this email already exists.", 409)
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to register the Doctor right now.", 503)


@bp.get("/admin/doctors/<user_id>")
@require_roles("admin")
def get_doctor(user_id):
    try:
        user, profile = _doctor(user_id)
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to load Doctor details right now.", 503)
    if user is None:
        return error("Doctor account not found.", 404)
    return success({"doctor": _doctor_data(user, profile, include_photo_url=True)})


@bp.put("/admin/doctors/<user_id>")
@require_roles("admin")
def update_doctor(user_id):
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or not data:
        return error("Request body must be a non-empty JSON object.", 400)
    allowed = {"full_name", *PROFILE_FIELDS}
    if set(data) - allowed:
        return error("Only Doctor name and professional profile fields can be updated.", 400)
    name = data.get("full_name")
    if name is not None and (
        not isinstance(name, str) or not name.strip() or len(name.strip()) > 200
    ):
        return error("Enter a valid Doctor name.", 400)
    values = {}
    for field in PROFILE_FIELDS:
        if field not in data:
            continue
        value = data[field]
        if not isinstance(value, str) or len(value.strip()) > 200:
            return error(f"{field.replace('_', ' ').capitalize()} must be 200 characters or fewer.", 400)
        values[field] = value.strip() or None
    if values.get("phone") and not re.fullmatch(r"[+0-9 ()-]{7,20}", values["phone"]):
        return error("Enter a valid phone number.", 400)
    try:
        user, profile = _doctor(user_id)
        if user is None:
            return error("Doctor account not found.", 404)
        if name is not None:
            user.full_name = name.strip()
        if profile is None:
            profile = DoctorProfile(
                user_id=user.id, approval_status="pending", is_active=False,
                created_at=user.created_at,
            )
            db.session.add(profile)
        for field, value in values.items():
            setattr(profile, field, value)
        db.session.commit()
        return success({"doctor": _doctor_data(user, profile)})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to update Doctor details right now.", 503)


def _review(user_id, approval_status, reason=None):
    try:
        user, profile = _doctor(
            user_id, lock_profile=(approval_status == "approved")
        )
        if user is None:
            return error("Doctor account not found.", 404)
        if profile is None:
            profile = DoctorProfile(
                user_id=user.id, approval_status="pending", is_active=True,
                created_at=user.created_at,
            )
            db.session.add(profile)
        was_pending = profile.approval_status == "pending"
        doctor_email = user.email
        doctor_name = user.full_name
        if approval_status == "approved":
            profile.profile_completion = profile_completion(profile)
            if profile.profile_completion < 100:
                return error("Complete the professional profile before approval.", 409)
        profile.approval_status = approval_status
        profile.reviewed_by_user_id = g.auth_user.id
        profile.reviewed_at = datetime.now(timezone.utc)
        db.session.add(DoctorVerificationEvent(
            id=str(uuid.uuid4()), doctor_user_id=user_id, actor_user_id=g.auth_user.id,
            action=approval_status, reason=reason or "Reviewed in Admin Doctor Management", created_at=datetime.now(timezone.utc)))
        db.session.commit()
        if approval_status == "approved" and was_pending:
            notify_doctor_approved(doctor_email, doctor_name)
        return success({"doctor": _doctor_data(user, profile)})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to update Doctor approval right now.", 503)


@bp.post("/admin/doctors/<user_id>/approve")
@require_roles("admin")
def approve_doctor(user_id):
    return _review(user_id, "approved")


@bp.post("/admin/doctors/<user_id>/reject")
@require_roles("admin")
def reject_doctor(user_id):
    data = request.get_json(silent=True) or {}
    reason = data.get("reason")
    if not isinstance(reason, str) or not reason.strip() or len(reason) > 1000:
        return error("A rejection reason of no more than 1000 characters is required.", 400)
    return _review(user_id, "rejected", reason.strip())


@bp.put("/admin/doctors/<user_id>/status")
@require_roles("admin")
def set_doctor_status(user_id):
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or not isinstance(data.get("is_active"), bool):
        return error("is_active must be a boolean.", 400)
    try:
        user, profile = _doctor(user_id)
        if user is None:
            return error("Doctor account not found.", 404)
        if profile is None:
            profile = DoctorProfile(
                user_id=user.id, approval_status="pending", created_at=user.created_at,
            )
            db.session.add(profile)
        profile.is_active = data["is_active"]
        db.session.commit()
        return success({"doctor": _doctor_data(user, profile)})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to update Doctor status right now.", 503)
