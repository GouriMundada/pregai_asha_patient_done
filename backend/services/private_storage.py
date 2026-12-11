"""Server-side adapter for a private Supabase Storage bucket."""
import json
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import Request, urlopen

from flask import current_app


class PrivateStorageError(Exception):
    pass


def _request(method, path, body=None, content_type="application/json"):
    base = current_app.config.get("SUPABASE_URL")
    key = current_app.config.get("SUPABASE_SERVICE_ROLE_KEY")
    if not base or not key:
        raise PrivateStorageError("Private document storage is not configured.")
    request = Request(
        f"{base.rstrip('/')}/storage/v1/{path}",
        data=body,
        method=method,
        headers={
            "apikey": key,
            "Authorization": f"Bearer {key}",
            "Content-Type": content_type,
        },
    )
    try:
        with urlopen(request, timeout=20) as response:
            payload = response.read()
            return json.loads(payload) if payload else {}
    except (HTTPError, URLError, TimeoutError, ValueError) as exc:
        raise PrivateStorageError("Private document storage request failed.") from exc


def upload_private(path, payload, content_type):
    bucket = quote(current_app.config.get("SUPABASE_DOCTOR_PRIVATE_BUCKET", "doctor-verification-private"), safe="")
    if _request("GET", f"bucket/{bucket}").get("public") is not False:
        raise PrivateStorageError("Doctor document bucket must be private.")
    object_path = quote(path, safe="/")
    _request("POST", f"object/{bucket}/{object_path}", payload, content_type)


def signed_private_url(path, expires_in=120):
    bucket = quote(current_app.config.get("SUPABASE_DOCTOR_PRIVATE_BUCKET", "doctor-verification-private"), safe="")
    if _request("GET", f"bucket/{bucket}").get("public") is not False:
        raise PrivateStorageError("Doctor document bucket must be private.")
    object_path = quote(path, safe="/")
    result = _request("POST", f"object/sign/{bucket}/{object_path}", json.dumps({"expiresIn": expires_in}).encode())
    signed = result.get("signedURL")
    base = current_app.config.get("SUPABASE_URL", "").rstrip("/")
    if not isinstance(signed, str):
        raise PrivateStorageError("Private document storage returned no signed URL.")
    return signed if signed.startswith("http") else f"{base}/storage/v1{signed if signed.startswith('/') else '/' + signed}"
