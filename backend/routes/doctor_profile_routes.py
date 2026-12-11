import json
import re
import uuid
from datetime import datetime, timezone

from flask import Blueprint, current_app, g, request
from sqlalchemy.exc import SQLAlchemyError

from models import AuthUser, DoctorProfile, DoctorVerificationEvent, db
from services.authorization import require_roles
from services.doctor_profile_completion import profile_completion
from services.email_delivery import notify_doctor_approved
from services.private_storage import PrivateStorageError, signed_private_url, upload_private
from utils.responses import error, success

bp = Blueprint("doctor_profiles", __name__)
PROFILE_FIELDS = {
    "phone": 30, "medical_registration_number": 120, "state_medical_council": 160,
    "additional_qualifications": 2000, "clinic_type": 80, "hospital_or_clinic": 200,
    "address": 500, "state": 100, "district": 100, "city": 100,
    "locality": 150, "pin_code": 10, "consultation_timings": 300,
    "working_days": 200, "languages_spoken": 500, "services_offered": 1500,
    "specialization": 160, "qualification": 240,
}
LIST_FIELDS = {"working_days", "languages_spoken", "services_offered"}
ALLOWED_FILES = {"image/jpeg": ".jpg", "image/png": ".png"}
MAX_UPLOAD = 10 * 1024 * 1024


def _completion(profile):
    return profile_completion(profile)


def _decode(value):
    if value is None:
        return []
    try:
        decoded = json.loads(value)
        return decoded if isinstance(decoded, list) else value
    except (ValueError, TypeError):
        return value


def _profile_data(user, profile, *, public=False):
    result = {"id": user.id, "full_name": user.full_name}
    for key in PROFILE_FIELDS:
        result[key] = _decode(getattr(profile, key, None)) if key in LIST_FIELDS else getattr(profile, key, None)
    result.update({
        "registration_year": profile.registration_year,
        "years_experience": profile.years_experience,
        "consultation_fees": float(profile.consultation_fees) if profile.consultation_fees is not None else None,
        "approval_status": profile.approval_status,
        "is_active": profile.is_active,
        "profile_completion": _completion(profile),
        "profile_approved": profile.approval_status == "approved",
        "created_at": profile.created_at.isoformat() if profile.created_at else None,
    })
    if not public:
        result.update({
            "medical_registration_number": profile.medical_registration_number,
            "state_medical_council": profile.state_medical_council,
            "profile_photo_path": profile.profile_photo_path,
        })
    if profile.profile_photo_path and current_app.config.get("SUPABASE_SERVICE_ROLE_KEY"):
        try:
            result["photo_url"] = signed_private_url(profile.profile_photo_path, 300)
        except PrivateStorageError:
            result["photo_url"] = None
    return result


def _doctor_profile(user):
    profile = DoctorProfile.query.filter_by(user_id=user.id).first()
    if profile is None:
        profile = DoctorProfile(user_id=user.id, approval_status="pending", is_active=True, created_at=user.created_at)
        db.session.add(profile)
        db.session.flush()
    return profile


@bp.get("/doctors/me/profile")
@require_roles("doctor", allow_pending_doctor=True)
def my_doctor_profile():
    try:
        profile = _doctor_profile(g.auth_user)
        events = DoctorVerificationEvent.query.filter_by(doctor_user_id=g.auth_user.id).order_by(DoctorVerificationEvent.created_at.desc()).limit(50).all()
        db.session.commit()
        data = _profile_data(g.auth_user, profile)
        data["verification_history"] = [{"action": e.action, "reason": e.reason, "created_at": e.created_at.isoformat()} for e in events]
        return success({"profile": data})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to load Doctor profile.", 503)


@bp.put("/doctors/me/profile")
@require_roles("doctor", allow_pending_doctor=True)
def update_my_doctor_profile():
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or not data:
        return error("Request body must be a non-empty JSON object.", 400)
    allowed = set(PROFILE_FIELDS) | {"full_name", "registration_year", "years_experience", "consultation_fees"}
    if set(data) - allowed:
        return error("The profile contains unsupported fields.", 400)
    name = data.get("full_name")
    if name is not None and (not isinstance(name, str) or not name.strip() or len(name.strip()) > 200):
        return error("Enter a valid full name.", 400)
    profile = _doctor_profile(g.auth_user)
    try:
        sensitive_changed = any(
            key in data and getattr(profile, key, None) != data[key]
            for key in ("medical_registration_number", "state_medical_council", "registration_year", "qualification", "specialization")
        )
        for key, limit in PROFILE_FIELDS.items():
            if key not in data:
                continue
            value = data[key]
            if key in LIST_FIELDS:
                if not isinstance(value, list) or any(not isinstance(v, str) for v in value):
                    return error(f"{key.replace('_', ' ').capitalize()} must be a list of text values.", 400)
                value = json.dumps([v.strip()[:100] for v in value if v.strip()][:30])
            elif value is not None:
                if not isinstance(value, str) or len(value.strip()) > limit:
                    return error(f"{key.replace('_', ' ').capitalize()} must be {limit} characters or fewer.", 400)
                value = value.strip() or None
            setattr(profile, key, value)
        if profile.phone and not re.fullmatch(r"[+0-9 ()-]{7,30}", profile.phone):
            return error("Enter a valid phone number.", 400)
        if profile.pin_code and not re.fullmatch(r"[0-9]{6}", profile.pin_code):
            return error("Enter a valid six-digit Indian PIN code.", 400)
        if "registration_year" in data:
            value = data["registration_year"]
            if value is not None and (not isinstance(value, int) or value < 1900 or value > datetime.now().year):
                return error("Enter a valid registration year.", 400)
            profile.registration_year = value
        if "years_experience" in data:
            value = data["years_experience"]
            if value is not None and (not isinstance(value, int) or value < 0 or value > 80):
                return error("Enter valid years of experience.", 400)
            profile.years_experience = value
        if "consultation_fees" in data:
            value = data["consultation_fees"]
            if value is not None and (not isinstance(value, (int, float)) or value < 0 or value > 1000000):
                return error("Enter valid consultation fees.", 400)
            profile.consultation_fees = value
        if name is not None:
            g.auth_user.full_name = name.strip()
        profile.profile_completion = _completion(profile)
        if sensitive_changed and profile.approval_status == "approved":
            profile.approval_status = "pending"
        profile.approval_status = "pending" if profile.approval_status in {"rejected", "additional_documents"} else profile.approval_status
        db.session.add(DoctorVerificationEvent(
            id=str(uuid.uuid4()), doctor_user_id=g.auth_user.id, actor_user_id=g.auth_user.id,
            action="resubmitted", reason="Professional profile updated", created_at=datetime.now(timezone.utc)))
        db.session.commit()
        return success({"profile": _profile_data(g.auth_user, profile)})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to save Doctor profile.", 503)


@bp.post("/doctors/me/photo")
@require_roles("doctor", allow_pending_doctor=True)
def upload_doctor_photo():
    uploaded = request.files.get("file")
    extension = uploaded.filename.rsplit(".", 1)[-1].lower() if uploaded and "." in uploaded.filename else ""
    if uploaded is None or uploaded.mimetype.lower() not in {"image/jpeg", "image/png"} or extension not in {"jpg", "jpeg", "png"}:
        return error("Choose a JPG or PNG profile photograph.", 400)
    payload = uploaded.stream.read(MAX_UPLOAD + 1)
    if not payload or len(payload) > MAX_UPLOAD:
        return error("Photograph must be smaller than 10 MB.", 400)
    content_type = uploaded.mimetype.lower()
    if not ((content_type == "image/jpeg" and payload.startswith(b"\xff\xd8\xff")) or
            (content_type == "image/png" and payload.startswith(b"\x89PNG\r\n\x1a\n"))):
        return error("The file contents do not match the image type.", 400)
    path = f"{g.auth_user.id}/photo/{uuid.uuid4()}{ALLOWED_FILES[content_type]}"
    try:
        upload_private(path, payload, content_type)
        profile = _doctor_profile(g.auth_user)
        profile.profile_photo_path = path
        profile.profile_completion = _completion(profile)
        db.session.commit()
        return success({"photo_url": signed_private_url(path, 300)})
    except (PrivateStorageError, SQLAlchemyError):
        db.session.rollback()
        return error("Private profile photo storage is unavailable.", 503)


@bp.get("/doctors/directory/<user_id>")
@require_roles("patient", "asha_worker")
def get_directory_doctor(user_id):
    user = AuthUser.query.filter_by(id=user_id, role="doctor", email_verified=True).first()
    profile = DoctorProfile.query.filter_by(user_id=user_id).first()
    if user is None or profile is None or not profile.is_active or profile.approval_status not in {"approved", "legacy"}:
        return error("Doctor profile not found.", 404)
    data = _profile_data(user, profile, public=True)
    data.pop("medical_registration_number", None)
    data.pop("state_medical_council", None)
    data.pop("profile_photo_path", None)
    return success({"profile": data})


@bp.post("/admin/doctors/<user_id>/verification")
@require_roles("admin")
def review_professional_verification(user_id):
    user = AuthUser.query.filter_by(id=user_id, role="doctor").first()
    if user is None:
        return error("Doctor account not found.", 404)
    if g.auth_user.id == user.id:
        return error("Doctors cannot approve their own profiles.", 403)
    data = request.get_json(silent=True) or {}
    action = data.get("action")
    reason = data.get("reason", "")
    if action not in {"approve", "reject", "additional_documents", "suspend"}:
        return error("Choose a valid verification action.", 400)
    if not isinstance(reason, str) or len(reason) > 1000 or (action in {"reject", "additional_documents", "suspend"} and not reason.strip()):
        return error("Provide a reason of no more than 1000 characters.", 400)
    profile_query = DoctorProfile.query.filter_by(user_id=user_id)
    if action == "approve":
        profile_query = profile_query.with_for_update()
    profile = profile_query.first()
    if profile is None:
        return error("Doctor professional profile not found.", 404)
    was_pending = profile.approval_status == "pending"
    doctor_email = user.email
    doctor_name = user.full_name
    profile.profile_completion = _completion(profile)
    if action == "approve":
        if profile.profile_completion < 100:
            return error("Complete the professional profile before approval.", 409)
        profile.approval_status = "approved"
    elif action == "reject":
        profile.approval_status = "rejected"
    elif action == "additional_documents":
        profile.approval_status = "additional_documents"
    else:
        profile.approval_status = "suspended"
        profile.is_active = False
    profile.reviewed_by_user_id = g.auth_user.id
    profile.reviewed_at = datetime.now(timezone.utc)
    profile.profile_completion = _completion(profile)
    db.session.add(DoctorVerificationEvent(
        id=str(uuid.uuid4()), doctor_user_id=user_id, actor_user_id=g.auth_user.id,
        action={"approve": "approved", "reject": "rejected", "additional_documents": "additional_documents", "suspend": "suspended"}[action],
        reason=reason.strip() or None, created_at=datetime.now(timezone.utc)))
    try:
        db.session.commit()
        if action == "approve" and was_pending:
            notify_doctor_approved(doctor_email, doctor_name)
        return success({"doctor": _profile_data(user, profile)})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to update professional verification.", 503)


@bp.get("/admin/doctors/<user_id>/verification-history")
@require_roles("admin")
def verification_history(user_id):
    events = DoctorVerificationEvent.query.filter_by(doctor_user_id=user_id).order_by(DoctorVerificationEvent.created_at.desc()).limit(100).all()
    return success([{"action": e.action, "reason": e.reason, "actor_user_id": e.actor_user_id, "created_at": e.created_at.isoformat()} for e in events])
