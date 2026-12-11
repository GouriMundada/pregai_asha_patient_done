from functools import wraps

from flask import current_app, g
from flask_jwt_extended import get_jwt, get_jwt_identity, verify_jwt_in_request
from flask_jwt_extended.exceptions import JWTExtendedException
from sqlalchemy import and_, or_
from sqlalchemy.exc import SQLAlchemyError

from models import AuthUser, DoctorProfile, Patient, PatientDoctorAssignment, db
from utils.diagnostics import is_patient_sync_request, log_patient_sync_database_failure
from utils.responses import error


def require_roles(*roles, allow_pending_doctor=False):
    """Require a valid server-side account and one of the specified roles."""
    def decorate(view):
        @wraps(view)
        def wrapped(*args, **kwargs):
            if not current_app.config.get("DATABASE_URL"):
                if is_patient_sync_request():
                    current_app.logger.error(
                        "Patient sync database failure source=authorization "
                        "reason=database_url_not_configured"
                    )
                return error("Authentication database is not configured.", 503)
            try:
                verify_jwt_in_request()
                user = db.session.get(
                    AuthUser, get_jwt_identity(), populate_existing=True
                )
                if user is None or not user.email_verified:
                    return error("Authentication is required.", 401)
                # Do not trust stale role claims if the account role changed.
                if get_jwt().get("role") != user.role:
                    return error("Account authorization has changed. Please sign in again.", 401)
                if roles and user.role not in roles:
                    return error("This account is not authorized for this action.", 403)
                if user.role == "doctor":
                    doctor_profile = (
                        DoctorProfile.query.filter_by(user_id=user.id)
                        .populate_existing()
                        .first()
                    )
                    # Migration 008 creates active legacy profiles for existing Doctors.
                    # A missing row therefore indicates an incomplete or invalid account.
                    if not allow_pending_doctor and (doctor_profile is None or (
                        not doctor_profile.is_active
                        or doctor_profile.approval_status not in {"approved", "legacy"}
                    )):
                        return error("Doctor access is awaiting administrator approval or is inactive.", 403)
                g.auth_user = user
                return view(*args, **kwargs)
            except JWTExtendedException:
                return error("Authentication is required.", 401)
            except SQLAlchemyError as exc:
                log_patient_sync_database_failure(exc, source="authorization")
                return error("Unable to verify account access right now.", 503)
        return wrapped
    return decorate


def patient_scope(user):
    """Return a query restricted to records the authenticated role may access."""
    query = Patient.query
    if user.role == "patient":
        return query.filter(Patient.auth_user_id == user.id)
    if user.role == "asha_worker":
        return query.filter(Patient.created_by_user_id == user.id)
    if user.role == "doctor":
        active_assignment = PatientDoctorAssignment.query.filter_by(
            patient_id=Patient.id, doctor_user_id=user.id, status="active"
        ).exists()
        assignment_history = PatientDoctorAssignment.query.filter_by(
            patient_id=Patient.id
        ).exists()
        # Read auditable assignment rows as the source of truth when present.
        # Keep the older FK-only link working for databases predating the
        # assignment table's use, without allowing stale FKs to override it.
        legacy_assignment = and_(
            Patient.assigned_doctor_id == user.id, ~assignment_history
        )
        return query.filter(or_(active_assignment, legacy_assignment))
    return query.filter(Patient.id == "")


def accessible_patient(patient_id, user):
    return patient_scope(user).filter(Patient.id == patient_id).first()
