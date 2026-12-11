import json
from datetime import datetime, timezone

from flask import Blueprint, g, request

from models import NutritionPreference, db
from services.authorization import accessible_patient, require_roles
from utils.responses import error, success
from .common import storage_errors

bp = Blueprint("nutrition", __name__)
DATA_ROLES = ("patient", "doctor", "asha_worker")
FIELDS = ("budget_category", "daily_budget_inr", "budget_period", "dietary_pattern",
          "allergies", "restrictions", "foods_to_avoid", "preferred_language",
          "food_preferences", "locally_available_foods")


def _serialize(item):
    return {key: getattr(item, key) for key in ("patient_id",) + FIELDS} | {
        "updated_at": item.updated_at.isoformat() if item.updated_at else None,
        "sync_status": "synced",
    }


@bp.get("/patients/<patient_id>/nutrition-preferences")
@require_roles(*DATA_ROLES)
@storage_errors
def get_preferences(patient_id):
    if accessible_patient(patient_id, g.auth_user) is None:
        return error("Patient not found", 404)
    item = NutritionPreference.query.filter_by(patient_id=patient_id).first()
    return success({"preference": _serialize(item) if item else None})


@bp.put("/patients/<patient_id>/nutrition-preferences")
@require_roles(*DATA_ROLES)
@storage_errors
def save_preferences(patient_id):
    if accessible_patient(patient_id, g.auth_user) is None:
        return error("Patient not found", 404)
    data = request.get_json(silent=True)
    if not isinstance(data, dict) or data.get("patient_id") != patient_id:
        return error("Nutrition preferences must match the selected patient.")
    if data.get("dietary_pattern") not in {"vegetarian", "nonVegetarian", "vegan", "other"}:
        return error("Select a supported dietary pattern.")
    for key in ("allergies", "restrictions", "foods_to_avoid", "preferred_language"):
        if not isinstance(data.get(key, ""), str):
            return error("Dietary preferences must be valid text.")
    for key in ("food_preferences", "locally_available_foods"):
        if not isinstance(data.get(key, "[]"), str):
            return error("Food selections must be valid.")
        try:
            values = json.loads(data.get(key, "[]"))
        except (TypeError, ValueError):
            return error("Food selections must be valid.")
        if not isinstance(values, list) or any(not isinstance(value, str) for value in values):
            return error("Food selections must be valid.")
    item = NutritionPreference.query.filter_by(patient_id=patient_id).first()
    if item is None:
        item = NutritionPreference(patient_id=patient_id, dietary_pattern=data["dietary_pattern"],
                                   updated_at=datetime.now(timezone.utc))
        db.session.add(item)
    for key in FIELDS:
        if key in data:
            setattr(item, key, data[key])
    item.updated_at = datetime.now(timezone.utc)
    db.session.commit()
    return success(_serialize(item))
