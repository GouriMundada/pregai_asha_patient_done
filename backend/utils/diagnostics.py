"""Safe local diagnostics for storage failures on patient synchronization."""
import re
import traceback

from flask import current_app, has_request_context, request


_PATIENT_SYNC_ROUTE = "/api/patients/<patient_id>"


def is_patient_sync_request():
    return (
        has_request_context()
        and request.method == "PUT"
        and request.url_rule is not None
        and request.url_rule.rule == _PATIENT_SYNC_ROUTE
    )


def _request_values():
    if not has_request_context():
        return []
    values = []

    def collect(value):
        if isinstance(value, dict):
            for nested in value.values():
                collect(nested)
        elif isinstance(value, (list, tuple)):
            for nested in value:
                collect(nested)
        elif isinstance(value, (str, int, float)) and not isinstance(value, bool):
            text = str(value).strip()
            if len(text) >= 2:
                values.append(text)

    collect(request.get_json(silent=True))
    collect(request.view_args or {})
    return sorted(set(values), key=len, reverse=True)


def _redact(value):
    text = str(value)
    for secret in _request_values():
        if secret.isdigit():
            text = re.sub(rf"(?<!\w){re.escape(secret)}(?!\w)", "[redacted]", text)
        else:
            text = re.sub(re.escape(secret), "[redacted]", text, flags=re.IGNORECASE)
    text = re.sub(r"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}", "[redacted-email]", text, flags=re.IGNORECASE)
    text = re.sub(r"(?<!\d)[6-9]\d{9}(?!\d)", "[redacted-phone]", text)
    text = re.sub(r"(?i)\bBearer\s+\S+", "Bearer [redacted]", text)
    text = re.sub(r"(?i)(password|token|secret|authorization)\s*[=:]\s*[^\s,;]+", r"\1=[redacted]", text)
    text = re.sub(r"(://)[^/@\s:]+:[^/@\s]+@", r"\1[redacted]@", text)
    return text[:600]


def log_patient_sync_database_failure(exc, *, source):
    """Log exception classes, safe driver detail, and traceback frames only."""
    if not is_patient_sync_request():
        return

    chain = []
    seen = set()
    current = exc
    while current is not None and id(current) not in seen:
        seen.add(id(current))
        chain.append(current)
        current = current.__cause__ or current.__context__

    leaf = chain[-1]
    driver_error = getattr(leaf, "orig", None) or leaf
    diag = getattr(driver_error, "diag", None)
    sqlstate = (getattr(driver_error, "sqlstate", None)
                or getattr(driver_error, "pgcode", None))
    if sqlstate is None and diag is not None:
        sqlstate = getattr(diag, "sqlstate", None)
    constraint = getattr(diag, "constraint_name", None) if diag else None

    frames = []
    seen_frames = set()
    for error in chain:
        for frame in traceback.extract_tb(error.__traceback__):
            key = (frame.filename, frame.lineno, frame.name)
            if key not in seen_frames:
                seen_frames.add(key)
                frames.append(f"{frame.filename.rsplit('/', 1)[-1]}:{frame.lineno}:{frame.name}")

    current_app.logger.error(
        "Patient sync database failure source=%s exception_chain=%s "
        "sqlstate=%s constraint=%s detail=%s traceback_frames=%s",
        source,
        " -> ".join(type(error).__name__ for error in chain),
        sqlstate or "unavailable",
        _redact(constraint) if constraint else "unavailable",
        _redact(driver_error),
        " <- ".join(frames) or "unavailable",
    )
