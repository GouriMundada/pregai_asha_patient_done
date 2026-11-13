from uuid import uuid4
from datetime import datetime, timezone
import json

from flask import Blueprint, g

from models import AncVisit, PregnancyRecord
from services.authorization import accessible_patient, require_roles
from services.storage import create_item, get_item, update_item
from utils.responses import error, success
from utils.validation import validate_anc
from .common import json_body, storage_errors

bp = Blueprint("anc", __name__)
DATA_ROLES = ("patient", "doctor", "asha_worker")


@bp.get("/pregnancies/<pregnancy_id>/visits")
@require_roles(*DATA_ROLES)
@storage_errors
def list_visits(pregnancy_id):
    pregnancy = get_item(PregnancyRecord, pregnancy_id)
    if pregnancy is None or accessible_patient(pregnancy.patient_id, g.auth_user) is None:
        return error("Pregnancy record not found", 404)
    return success([visit.to_dict() for visit in AncVisit.query.filter_by(pregnancy_id=pregnancy_id).order_by(AncVisit.visit_date.desc()).all()])


@bp.get("/anc-visits/<visit_id>")
@require_roles(*DATA_ROLES)
@storage_errors
def get_visit(visit_id):
    item = get_item(AncVisit, visit_id)
    if item is None or accessible_patient(item.patient_id, g.auth_user) is None:
        return error("ANC visit not found", 404)
    return success(item.to_dict())


@bp.post("/pregnancies/<pregnancy_id>/visits")
@require_roles("doctor", "asha_worker")
@storage_errors
def create_visit(pregnancy_id):
    data = json_body()
    if data is None:
        return error("Request body must be a JSON object")
    pregnancy = get_item(PregnancyRecord, pregnancy_id)
    if pregnancy is None or accessible_patient(pregnancy.patient_id, g.auth_user) is None:
        return error("Pregnancy record not found", 404)
    errors = validate_anc(data)
    if errors:
        return error(errors[0])
    data.update({"id": str(data.get("id") or uuid4()), "pregnancy_id": pregnancy_id, "patient_id": pregnancy.patient_id})
    if isinstance(data.get("symptoms"), list):
        data["symptoms"] = json.dumps(data["symptoms"])
    return success(create_item(AncVisit, data), 201)


@bp.put("/anc-visits/<visit_id>")
@require_roles("doctor", "asha_worker")
@storage_errors
def update_visit(visit_id):
    data = json_body()
    if data is None:
        return error("Request body must be a JSON object")
    item = get_item(AncVisit, visit_id)
    if item is None:
        pregnancy_id = data.get("pregnancy_id")
        pregnancy = get_item(PregnancyRecord, pregnancy_id) if isinstance(pregnancy_id, str) else None
        if pregnancy is None or accessible_patient(pregnancy.patient_id, g.auth_user) is None:
            return error("Pregnancy record not found", 404)
        errors = validate_anc(data)
        if errors:
            return error(errors[0])
        if isinstance(data.get("symptoms"), list):
            data["symptoms"] = json.dumps(data["symptoms"])
        data["id"] = visit_id
        data["patient_id"] = pregnancy.patient_id
        data["created_at"] = datetime.now(timezone.utc)
        data["updated_at"] = data["created_at"]
        return success(create_item(AncVisit, data), 201)
    if accessible_patient(item.patient_id, g.auth_user) is None:
        return error("ANC visit not found", 404)
    errors = validate_anc(data, partial=True)
    if errors:
        return error(errors[0])
    for field in ("id", "patient_id", "pregnancy_id"):
        data.pop(field, None)
    return success(update_item(AncVisit, visit_id, data))
