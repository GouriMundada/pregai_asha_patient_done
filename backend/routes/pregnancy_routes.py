from uuid import uuid4
from datetime import datetime, timezone

from flask import Blueprint, g

from models import PregnancyRecord
from services.authorization import accessible_patient, require_roles
from services.storage import create_item, get_item, update_item
from utils.responses import error, success
from utils.validation import validate_pregnancy
from .common import json_body, storage_errors

bp = Blueprint("pregnancies", __name__)
DATA_ROLES = ("patient", "doctor", "asha_worker")


@bp.get("/patients/<patient_id>/pregnancies")
@require_roles(*DATA_ROLES)
@storage_errors
def list_pregnancies(patient_id):
    if accessible_patient(patient_id, g.auth_user) is None:
        return error("Patient not found", 404)
    return success([item.to_dict() for item in PregnancyRecord.query.filter_by(patient_id=patient_id).order_by(PregnancyRecord.created_at.desc()).all()])


@bp.get("/pregnancies/<pregnancy_id>")
@require_roles(*DATA_ROLES)
@storage_errors
def get_pregnancy(pregnancy_id):
    item = get_item(PregnancyRecord, pregnancy_id)
    if item is None or accessible_patient(item.patient_id, g.auth_user) is None:
        return error("Pregnancy record not found", 404)
    return success(item.to_dict())


@bp.post("/patients/<patient_id>/pregnancies")
@require_roles(*DATA_ROLES)
@storage_errors
def create_pregnancy(patient_id):
    data = json_body()
    if data is None:
        return error("Request body must be a JSON object")
    if accessible_patient(patient_id, g.auth_user) is None:
        return error("Patient not found", 404)
    errors = validate_pregnancy(data)
    if errors:
        return error(errors[0])
    data.update({"id": str(data.get("id") or uuid4()), "patient_id": patient_id})
    return success(create_item(PregnancyRecord, data), 201)


@bp.put("/pregnancies/<pregnancy_id>")
@require_roles(*DATA_ROLES)
@storage_errors
def update_pregnancy(pregnancy_id):
    data = json_body()
    if data is None:
        return error("Request body must be a JSON object")
    item = get_item(PregnancyRecord, pregnancy_id)
    if item is None:
        patient_id = data.get("patient_id")
        if not isinstance(patient_id, str) or accessible_patient(patient_id, g.auth_user) is None:
            return error("Patient not found", 404)
        errors = validate_pregnancy(data)
        if errors:
            return error(errors[0])
        data["id"] = pregnancy_id
        data["patient_id"] = patient_id
        data["created_at"] = datetime.now(timezone.utc)
        data["updated_at"] = data["created_at"]
        return success(create_item(PregnancyRecord, data), 201)
    if accessible_patient(item.patient_id, g.auth_user) is None:
        return error("Pregnancy record not found", 404)
    errors = validate_pregnancy(data, partial=True)
    if errors:
        return error(errors[0])
    data.pop("id", None)
    data.pop("patient_id", None)
    return success(update_item(PregnancyRecord, pregnancy_id, data))
