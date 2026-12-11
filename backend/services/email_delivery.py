"""Email message delivery using the configured application SMTP account."""

import html
import smtplib
from email.message import EmailMessage
from email.utils import formataddr

from flask import current_app


def send_smtp_email(message):
    config = current_app.config
    required = ("SMTP_HOST", "SMTP_USERNAME", "SMTP_PASSWORD", "SMTP_FROM_EMAIL")
    if not all(config.get(key) for key in required):
        raise RuntimeError("SMTP email delivery is not configured.")
    with smtplib.SMTP(config["SMTP_HOST"], config["SMTP_PORT"], timeout=15) as smtp:
        if config.get("SMTP_USE_TLS", True):
            smtp.starttls()
        smtp.login(config["SMTP_USERNAME"], config["SMTP_PASSWORD"])
        smtp.send_message(message)


def send_doctor_approval_email(email, full_name):
    config = current_app.config
    name = (full_name or "Doctor").strip() or "Doctor"
    salutation = name if name.casefold().startswith(("dr.", "dr ")) else f"Dr. {name}"
    message = EmailMessage()
    message["Subject"] = "Your PregAI Rural Doctor Account Has Been Approved"
    message["From"] = formataddr(("PregAI Rural", config.get("SMTP_FROM_EMAIL", "")))
    message["To"] = email
    message.set_content(
        f"Dear {salutation},\n\n"
        "Your submitted professional profile has been approved by the Admin.\n\n"
        "You can now log in to PregAI Rural and access your Doctor Dashboard.\n\n"
        "Profile approval means the Admin reviewed the submitted profile information. "
        "It does not represent independent verification of medical credentials.\n\n"
        "Regards,\nPregAI Rural Admin Team"
    )
    safe_name = html.escape(salutation)
    message.add_alternative(
        "<!doctype html><html><body>"
        f"<p>Dear {safe_name},</p>"
        "<p>Your submitted professional profile has been approved by the Admin.</p>"
        "<p>You can now log in to PregAI Rural and access your Doctor Dashboard.</p>"
        "<p>Profile approval means the Admin reviewed the submitted profile information. "
        "It does not represent independent verification of medical credentials.</p>"
        "<p>Regards,<br>PregAI Rural Admin Team</p>"
        "</body></html>",
        subtype="html",
    )
    send_smtp_email(message)


def notify_doctor_approved(email, full_name):
    try:
        send_doctor_approval_email(email, full_name)
    except Exception as exc:
        current_app.logger.warning(
            "Doctor approval email delivery failed (error_type=%s)",
            type(exc).__name__,
        )
