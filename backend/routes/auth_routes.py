import hashlib
import html
import re
import secrets
import smtplib
import uuid
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
from email.utils import formataddr

from flask import Blueprint, current_app, g, jsonify, request
from flask_jwt_extended import create_access_token
from sqlalchemy.exc import DBAPIError, IntegrityError, InterfaceError, OperationalError, SQLAlchemyError
from werkzeug.security import check_password_hash, generate_password_hash

from models import AuthUser, DoctorProfile, EmailOtp, PasswordResetRateLimit, PasswordResetToken, Patient, db
from utils.responses import error, success
from services.authorization import require_roles
from services.email_delivery import send_smtp_email

bp = Blueprint("auth", __name__)
VALID_ROLES = {"patient", "doctor", "asha_worker"}
LOGIN_ROLES = VALID_ROLES | {"admin"}
OTP_LIFETIME = timedelta(minutes=10)
OTP_RESEND_COOLDOWN = timedelta(seconds=60)
OTP_MAX_ATTEMPTS = 5
PASSWORD_RESET_LIFETIME = timedelta(minutes=15)
PASSWORD_RESET_RATE_WINDOW = timedelta(hours=1)
PASSWORD_RESET_EMAIL_LIMIT = 3
PASSWORD_RESET_IP_LIMIT = 20
PASSWORD_RESET_RESPONSE = "If an account exists for this email, password-reset instructions will be sent."


def _profile_data(user):
    patient = Patient.query.filter_by(auth_user_id=user.id).first() if user.role == "patient" else None
    return {
        "full_name": user.full_name,
        "email": user.email,
        "role": user.role,
        "phone": patient.phone if patient else None,
        "address": patient.address if patient else None,
    }


@bp.get("/auth/me")
@require_roles(*VALID_ROLES)
def get_profile():
    try:
        user = g.auth_user
        if user.role == "patient":
            patient = Patient.query.filter_by(auth_user_id=user.id).first()
            if patient is None:
                patient = Patient.query.filter(
                    db.func.lower(Patient.email) == user.email.lower(),
                    Patient.auth_user_id.is_(None),
                ).first()
                if patient is not None:
                    patient.auth_user_id = user.id
                    db.session.commit()
        return success({"user": _profile_data(user)})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to load profile information right now.", 503)


@bp.put("/auth/me")
@require_roles(*VALID_ROLES)
def update_profile():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("Request body must be a JSON object.", 400)
    if set(data) - {"full_name", "phone"}:
        return error("Only full name and patient phone can be updated.", 400)
    user = g.auth_user
    name = data.get("full_name")
    phone = data.get("phone")
    if name is not None:
        if not isinstance(name, str) or not name.strip() or len(name.strip()) > 200:
            return error("Enter a valid full name.", 400)
        user.full_name = name.strip()
    if phone is not None:
        if user.role != "patient":
            return error("Phone details can only be changed from a patient account.", 403)
        if not isinstance(phone, str) or not re.fullmatch(r"[+0-9 ()-]{7,20}", phone.strip()):
            return error("Enter a valid phone number.", 400)
        patient = Patient.query.filter_by(auth_user_id=user.id).first()
        if patient is None:
            return error("No patient health record is linked to this account.", 404)
        patient.phone = phone.strip()
    try:
        db.session.commit()
        return success({"user": _profile_data(user)})
    except SQLAlchemyError:
        db.session.rollback()
        return error("Unable to save profile changes right now.", 503)


def _configured():
    if not current_app.config.get("DATABASE_URL"):
        return False
    return True


def _sqlstate(exc):
    """Return a safe database error code without logging query parameters."""
    original = getattr(exc, "orig", None)
    return (getattr(original, "sqlstate", None)
            or getattr(original, "pgcode", None)
            or "unknown")


def _send_otp(email, code):
    config = current_app.config
    required = ("SMTP_HOST", "SMTP_USERNAME", "SMTP_PASSWORD", "SMTP_FROM_EMAIL")
    if not all(config.get(key) for key in required):
        raise RuntimeError("Email OTP delivery is not configured.")
    message = EmailMessage()
    message["Subject"] = "Your PregAI Rural email verification code"
    message["From"] = formataddr(("PregAI Rural", config["SMTP_FROM_EMAIL"]))
    message["To"] = email
    message.set_content(
        "Hello,\n\n"
        "Use this one-time code to verify your email address for your PregAI Rural account:\n\n"
        f"{code}\n\n"
        "This code expires in 10 minutes. Do not share it with anyone. "
        "If you did not request this code, you can ignore this email.\n\n"
        "PregAI Rural"
    )
    safe_code = html.escape(code)
    message.add_alternative(
        "<!doctype html>"
        '<html><body style="margin:0;padding:24px;background-color:#f5f7fa;'
        'font-family:Arial,Helvetica,sans-serif;color:#243247;">'
        '<main style="max-width:520px;margin:0 auto;padding:28px;background:#ffffff;'
        'border:1px solid #e3e8ef;border-radius:8px;">'
        '<p style="margin:0 0 20px;font-size:18px;font-weight:600;">PregAI Rural</p>'
        '<h1 style="margin:0 0 16px;font-size:22px;">Verify your email address</h1>'
        '<p style="margin:0 0 16px;line-height:1.5;">Use this one-time code to verify '
        'the email address for your PregAI Rural account.</p>'
        f'<p style="margin:0 0 16px;padding:14px;background:#f5f7fa;'
        f'font-size:28px;font-weight:700;letter-spacing:6px;text-align:center;">{safe_code}</p>'
        '<p style="margin:0 0 12px;line-height:1.5;">This code expires in 10 minutes. '
        'Do not share it with anyone.</p>'
        '<p style="margin:0;color:#526174;line-height:1.5;">If you did not request '
        'this code, you can ignore this email.</p>'
        '</main></body></html>',
        subtype="html",
    )
    send_smtp_email(message)


def _send_password_reset(email, token):
    config = current_app.config
    required = ("SMTP_HOST", "SMTP_USERNAME", "SMTP_PASSWORD", "SMTP_FROM_EMAIL")
    if not all(config.get(key) for key in required):
        raise RuntimeError("Email password reset delivery is not configured.")
    message = EmailMessage()
    message["Subject"] = "Reset your PregAI password"
    message["From"] = config["SMTP_FROM_EMAIL"]
    message["To"] = email
    message.set_content(
        "A password reset was requested for this PregAI account.\n\n"
        "Open PregAI, choose Forgot Password, then enter this one-time reset token "
        "and your new password:\n\n"
        f"{token}\n\n"
        "This token expires in 15 minutes and can only be used once. "
        "If you did not request this, you can ignore this email."
    )
    with smtplib.SMTP(config["SMTP_HOST"], config["SMTP_PORT"], timeout=15) as smtp:
        if config.get("SMTP_USE_TLS", True):
            smtp.starttls()
        smtp.login(config["SMTP_USERNAME"], config["SMTP_PASSWORD"])
        smtp.send_message(message)


def _reset_rate_key(scope, value):
    return hashlib.sha256(f"{scope}:{value}".encode("utf-8")).hexdigest()


def _consume_password_reset_rate(email, remote_addr, now):
    """Atomically count reset requests per normalized email and source IP."""
    allowed = True
    limits = (
        (_reset_rate_key("email", email), PASSWORD_RESET_EMAIL_LIMIT),
        (_reset_rate_key("ip", remote_addr or "unknown"), PASSWORD_RESET_IP_LIMIT),
    )
    try:
        # Keep the rate-limit table bounded without touching reset tokens or
        # account data. Old buckets no longer contribute to any active limit.
        PasswordResetRateLimit.query.filter(
            PasswordResetRateLimit.window_started_at < now - timedelta(days=1)
        ).delete(synchronize_session=False)
        for key_hash, limit in limits:
            record = PasswordResetRateLimit.query.filter_by(key_hash=key_hash).with_for_update().first()
            if record is None:
                record = PasswordResetRateLimit(key_hash=key_hash, window_started_at=now, request_count=1)
                db.session.add(record)
            else:
                window_started_at = record.window_started_at
                if window_started_at.tzinfo is None:
                    window_started_at = window_started_at.replace(tzinfo=timezone.utc)
                if window_started_at + PASSWORD_RESET_RATE_WINDOW <= now:
                    record.window_started_at = now
                    record.request_count = 1
                elif record.request_count >= limit:
                    allowed = False
                else:
                    record.request_count += 1
        db.session.commit()
        return allowed
    except SQLAlchemyError:
        db.session.rollback()
        raise


@bp.get("/auth/status")
def auth_status():
    return success({"configured": _configured(), "otp_delivery_configured": bool(current_app.config.get("SMTP_HOST") and current_app.config.get("SMTP_USERNAME") and current_app.config.get("SMTP_PASSWORD") and current_app.config.get("SMTP_FROM_EMAIL"))})


@bp.post("/auth/otp")
def send_otp():
    if not _configured():
        return error("Authentication database is not configured.", 503)
    data = request.get_json(silent=True) or {}
    email = str(data.get("email", "")).strip().lower()
    role = data.get("role")
    if "@" not in email or len(email) > 254:
        return error("Enter a valid email address.", 400)
    if not isinstance(role, str) or role not in VALID_ROLES:
        return error("Select a valid account role.", 400)
    current_app.logger.info("Registration OTP selected_role=%s", role)
    if not all(current_app.config.get(key) for key in ("SMTP_HOST", "SMTP_USERNAME", "SMTP_PASSWORD", "SMTP_FROM_EMAIL")):
        return error("Email OTP delivery is not configured.", 503)
    now = datetime.now(timezone.utc)
    code = f"{secrets.randbelow(1_000_000):06d}"
    code_hash = generate_password_hash(code)
    issued_expiry = now + OTP_LIFETIME
    stage = "storage"
    previous = None
    try:
        if AuthUser.query.filter_by(email=email).first() is not None:
            return error("An account with this email already exists.", 409)
        # PostgreSQL serializes concurrent resend attempts on an existing row.
        record = EmailOtp.query.filter_by(email=email).with_for_update().first()
        if record is not None:
            old_expiry = record.expires_at
            if old_expiry.tzinfo is None:
                old_expiry = old_expiry.replace(tzinfo=timezone.utc)
            requested_at = record.requested_at
            if requested_at is None:
                requested_at = old_expiry - OTP_LIFETIME
            elif requested_at.tzinfo is None:
                requested_at = requested_at.replace(tzinfo=timezone.utc)
            if old_expiry > now and record.attempts >= OTP_MAX_ATTEMPTS:
                return error("Verification attempts are exhausted. Request a new code after the current code expires.", 429)
            if now < requested_at + OTP_RESEND_COOLDOWN:
                retry_after = max(1, int((requested_at + OTP_RESEND_COOLDOWN - now).total_seconds() + 0.999))
                return jsonify({"status": "error", "message": "Please wait before requesting another verification code.", "data": {"retry_after_seconds": retry_after}}), 429
            previous = (record.code_hash, record.role, record.expires_at, record.attempts)
        else:
            record = EmailOtp(email=email, code_hash=code_hash, role=role, expires_at=issued_expiry, requested_at=now, attempts=0)
            db.session.add(record)

        # Keep the failed-attempt count throughout a live challenge. Only an
        # expired challenge starts with a fresh verification budget.
        old_expiry = previous[2] if previous else None
        challenge_active = old_expiry is not None and (old_expiry.replace(tzinfo=timezone.utc) if old_expiry.tzinfo is None else old_expiry) > now
        record.code_hash = code_hash
        record.role = role
        record.expires_at = issued_expiry
        record.requested_at = now
        record.attempts = previous[3] if challenge_active else 0
        db.session.commit()

        stage = "delivery"
        _send_otp(email, code)
        return success({"message": "Verification code sent.", "resend_after_seconds": int(OTP_RESEND_COOLDOWN.total_seconds())})
    except (SQLAlchemyError, smtplib.SMTPException, OSError, RuntimeError) as exc:
        db.session.rollback()
        if stage == "delivery":
            try:
                # Invalidate only this issued code. Retaining the row keeps
                # cooldown and failed-attempt history if email delivery fails.
                invalid_hash = generate_password_hash(secrets.token_urlsafe(32))
                invalidated = EmailOtp.query.filter_by(email=email, code_hash=code_hash).update(
                    {"code_hash": invalid_hash}, synchronize_session=False
                )
                if invalidated:
                    db.session.commit()
            except SQLAlchemyError:
                db.session.rollback()
                current_app.logger.warning("OTP invalidation after delivery failure failed (%s)", type(exc).__name__)
        current_app.logger.warning("OTP request failed during %s (%s)", stage, type(exc).__name__)
        if stage == "storage":
            return error("Unable to store a verification request. Please try again later.", 503)
        return error("Email delivery failed. Please try again later.", 503)


@bp.post("/auth/password-reset/request")
def request_password_reset():
    if not _configured():
        return error("Password reset service is temporarily unavailable.", 503)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("Request body must be a JSON object.", 400)
    email = str(data.get("email", "")).strip().lower()
    if len(email) > 254 or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
        return error("Enter a valid email address.", 400)
    smtp_keys = ("SMTP_HOST", "SMTP_USERNAME", "SMTP_PASSWORD", "SMTP_FROM_EMAIL")
    if not all(current_app.config.get(key) for key in smtp_keys):
        return error("Password reset email is not configured.", 503)

    now = datetime.now(timezone.utc)
    try:
        if not _consume_password_reset_rate(email, request.remote_addr, now):
            return success({"message": PASSWORD_RESET_RESPONSE})
        user = AuthUser.query.filter_by(email=email, email_verified=True).first()
        if user is None:
            return success({"message": PASSWORD_RESET_RESPONSE})

        token = secrets.token_urlsafe(32)
        token_hash = hashlib.sha256(token.encode("utf-8")).hexdigest()
        # New requests supersede outstanding tokens for this account.
        PasswordResetToken.query.filter_by(user_id=user.id, consumed_at=None).update(
            {"consumed_at": now}, synchronize_session=False
        )
        reset = PasswordResetToken(
            id=str(uuid.uuid4()),
            user_id=user.id,
            token_hash=token_hash,
            created_at=now,
            expires_at=now + PASSWORD_RESET_LIFETIME,
        )
        db.session.add(reset)
        db.session.commit()
    except SQLAlchemyError as exc:
        db.session.rollback()
        current_app.logger.warning("Password reset request storage failed (%s)", type(exc).__name__)
        return error("Password reset service is temporarily unavailable.", 503)

    try:
        _send_password_reset(email, token)
    except (SQLAlchemyError, smtplib.SMTPException, OSError, RuntimeError) as exc:
        db.session.rollback()
        try:
            PasswordResetToken.query.filter_by(id=reset.id, token_hash=token_hash, consumed_at=None).update(
                {"consumed_at": datetime.now(timezone.utc)}, synchronize_session=False
            )
            db.session.commit()
        except SQLAlchemyError:
            db.session.rollback()
        # Do not make delivery failure disclose whether this email is registered.
        current_app.logger.warning("Password reset email delivery failed (%s)", type(exc).__name__)
    return success({"message": PASSWORD_RESET_RESPONSE})


@bp.post("/auth/password-reset/confirm")
def confirm_password_reset():
    if not _configured():
        return error("Password reset service is temporarily unavailable.", 503)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("Request body must be a JSON object.", 400)
    token = data.get("token")
    password = data.get("new_password")
    confirmation = data.get("confirm_password")
    if not isinstance(token, str) or not 32 <= len(token) <= 256:
        return error("Enter a valid password reset token.", 400)
    if not isinstance(password, str) or len(password) < 8:
        return error("Use a password with at least 8 characters.", 400)
    if password != confirmation:
        return error("The passwords do not match.", 400)

    token_hash = hashlib.sha256(token.encode("utf-8")).hexdigest()
    now = datetime.now(timezone.utc)
    try:
        reset = PasswordResetToken.query.filter_by(token_hash=token_hash, consumed_at=None).with_for_update().first()
        if reset is None:
            return error("This password reset token is invalid, expired, or already used.", 400)
        expires_at = reset.expires_at
        if expires_at.tzinfo is None:
            expires_at = expires_at.replace(tzinfo=timezone.utc)
        if expires_at <= now:
            return error("This password reset token is invalid, expired, or already used.", 400)
        user = AuthUser.query.filter_by(id=reset.user_id).with_for_update().first()
        if user is None or not user.email_verified:
            return error("This password reset token is invalid, expired, or already used.", 400)

        user.password_hash = generate_password_hash(password)
        reset.consumed_at = now
        PasswordResetToken.query.filter(
            PasswordResetToken.user_id == user.id,
            PasswordResetToken.id != reset.id,
            PasswordResetToken.consumed_at.is_(None),
        ).update({"consumed_at": now}, synchronize_session=False)
        db.session.commit()
        return success({"message": "Password reset successfully."})
    except SQLAlchemyError as exc:
        db.session.rollback()
        current_app.logger.warning("Password reset confirmation failed (%s)", type(exc).__name__)
        return error("Password reset service is temporarily unavailable.", 503)


@bp.post("/auth/register")
def register():
    if not _configured():
        return error("Authentication database is not configured.", 503)
    data = request.get_json(silent=True) or {}
    name = str(data.get("full_name", "")).strip()
    email = str(data.get("email", "")).strip().lower()
    password = data.get("password", "")
    code = str(data.get("otp", "")).strip()
    role = data.get("role")
    if not name or len(name) > 200 or "@" not in email or len(email) > 254 or not isinstance(password, str) or len(password) < 8:
        return error("Provide a name, valid email, and password with at least 8 characters.", 400)
    if not isinstance(role, str) or role not in VALID_ROLES:
        return error("Select a valid account role.", 400)
    current_app.logger.info("Registration submitted_role=%s", role)
    if not code:
        return error("Email verification code is required.", 400)
    try:
        otp = EmailOtp.query.filter_by(email=email).with_for_update().first()
        now = datetime.now(timezone.utc)
        expiry = now if otp is None else (otp.expires_at if otp.expires_at.tzinfo else otp.expires_at.replace(tzinfo=timezone.utc))
        if otp is None or otp.attempts >= OTP_MAX_ATTEMPTS or expiry <= now or otp.role != role or not check_password_hash(otp.code_hash, code):
            if otp is not None:
                otp.attempts += 1
                db.session.commit()
            return error("Invalid or expired verification code.", 400)
        user = AuthUser(id=str(uuid.uuid4()), full_name=name, email=email, password_hash=generate_password_hash(password), role=role, email_verified=True, created_at=now)
        db.session.add(user)
        if role == "doctor":
            db.session.flush()
            db.session.add(DoctorProfile(user_id=user.id, approval_status="pending", is_active=True, created_at=now))
        db.session.delete(otp)
        db.session.commit()
        return success({"message": "Account created successfully", "email": user.email}, 201)
    except IntegrityError:
        db.session.rollback()
        return error("An account with this email already exists.", 409)
    except SQLAlchemyError as exc:
        db.session.rollback()
        current_app.logger.error("Registration failed: %s", exc)
        return error("Unable to create account right now.", 503)


@bp.post("/auth/login")
def login():
    if not _configured():
        current_app.logger.error("Login unavailable: authentication database is not configured")
        return error("Authentication database is not configured.", 503)
    if not (current_app.config.get("JWT_SECRET_KEY") or current_app.config.get("SECRET_KEY")):
        current_app.logger.error("Login unavailable: JWT signing key is not configured")
        return error("Authentication is temporarily unavailable.", 503)
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error("Request body must be a JSON object.", 400)
    email = str(data.get("email", "")).strip().lower()
    password = data.get("password", "")
    requested_role = data.get("role")
    if not isinstance(password, str) or not password:
        return error("Email and password are required.", 400)
    if len(email) > 254 or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
        return error("Enter a valid email address.", 400)
    if not isinstance(requested_role, str) or requested_role not in LOGIN_ROLES:
        return error("Select a valid account role.", 400)
    login_stage = "user_lookup"
    try:
        user = AuthUser.query.filter_by(email=email).first()
        login_stage = "password_verification"
        if user is None or not check_password_hash(user.password_hash, password):
            return error("Invalid email or password.", 401)
        if requested_role != user.role:
            return error("This account is not authorized for the selected role.", 403)
        login_stage = "jwt_creation"
        token = create_access_token(identity=user.id, additional_claims={"role": user.role})
        login_stage = "patient_profile_lookup"
        patient = Patient.query.filter_by(auth_user_id=user.id).first() if user.role == "patient" else None
        return success({"access_token": token, "user": {"id": user.id, "full_name": user.full_name, "email": user.email, "role": user.role, "patient_id": patient.id if patient else None}})
    except (OperationalError, InterfaceError) as exc:
        db.session.rollback()
        current_app.logger.warning(
            "Login database dependency unavailable (stage=%s exception_type=%s sqlstate=%s)",
            login_stage,
            type(exc).__name__,
            _sqlstate(exc),
        )
        return error("Unable to authenticate right now.", 503)
    except DBAPIError as exc:
        db.session.rollback()
        if exc.connection_invalidated:
            current_app.logger.warning(
                "Login database connection invalidated (stage=%s exception_type=%s sqlstate=%s)",
                login_stage,
                type(exc).__name__,
                _sqlstate(exc),
            )
            return error("Unable to authenticate right now.", 503)
        current_app.logger.error(
            "Login database query failed (stage=%s exception_type=%s sqlstate=%s)",
            login_stage,
            type(exc).__name__,
            _sqlstate(exc),
        )
        return error("Unable to complete authentication due to a server error.", 500)
    except SQLAlchemyError as exc:
        db.session.rollback()
        current_app.logger.error(
            "Login database operation failed (stage=%s exception_type=%s sqlstate=%s)",
            login_stage,
            type(exc).__name__,
            _sqlstate(exc),
        )
        return error("Unable to complete authentication due to a server error.", 500)
    except Exception as exc:
        db.session.rollback()
        current_app.logger.error(
            "Login failed unexpectedly (stage=%s exception_type=%s)",
            login_stage,
            type(exc).__name__,
        )
        return error("Unable to complete authentication due to a server error.", 500)
