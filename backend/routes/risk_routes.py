import json
from datetime import datetime, timezone
from uuid import uuid4

from flask import Blueprint, current_app, g, request
from sqlalchemy.exc import SQLAlchemyError

from models import AncVisit, PregnancyRecord, RiskAssessment
from services.authorization import accessible_patient, require_roles
from services.risk_service import assess
from services.storage import get_item
from utils.responses import error, success
from .common import storage_errors

bp = Blueprint("risk", __name__)
DATA_ROLES = ("patient", "doctor", "asha_worker")


@bp.post("/risk-assessment")
@require_roles(*DATA_ROLES)
@storage_errors
def risk_assessment():
    # The assessment always reads persisted clinical inputs. Client-supplied
    # demographics or vital values are never treated as another patient's data.
    request_data = request.get_json(silent=True)
    if not isinstance(request_data, dict):
        return error("Request body must be a JSON object")
    patient_id = request_data.get("patient_id")
    if not isinstance(patient_id, str) or not patient_id:
        return error("A saved patient record is required for risk assessment.")
    patient = accessible_patient(patient_id, g.auth_user)
    if patient is None:
        return error("Patient not found", 404)

    pregnancy = PregnancyRecord.query.filter_by(patient_id=patient_id).order_by(PregnancyRecord.created_at.desc()).first()
    if pregnancy is None:
        return error("Pregnancy information must be saved before risk assessment.", 400)
    # Only assess a visit linked to the selected patient's current pregnancy.
    # A newer visit from a previous pregnancy must never supply current vitals.
    visit = (
        AncVisit.query.filter_by(
            patient_id=patient_id,
            pregnancy_id=pregnancy.id,
        )
        .order_by(AncVisit.visit_date.desc(), AncVisit.created_at.desc())
        .first()
    )
    if visit is None:
        return error("An ANC visit with measured values is required before risk assessment.", 400)
    if visit.systolic_bp is None or visit.diastolic_bp is None:
        return error("An ANC visit with measured values is required before risk assessment.", 400)

    patient_data = patient.to_dict()
    pregnancy_data = pregnancy.to_dict()
    anc_data = visit.to_dict()
    result = assess(patient_data, pregnancy_data, anc_data)
    result["rule_set_version"] = current_app.config.get("AI_RULE_SET_VERSION")
    result["persistence"] = "pending"
    assessment = RiskAssessment(
        id=str(uuid4()),
        patient_id=patient_id,
        pregnancy_id=pregnancy.id,
        anc_visit_id=visit.id,
        risk_level=result.get("risk_level"),
        risk_reason="; ".join(result.get("explanation", [])),
        recommendation="; ".join(result.get("recommendations", [])),
        rule_set_version=result.get("rule_set_version"),
        rules_applied=json.dumps(result.get("triggered_rules", [])),
        assessed_at=datetime.now(timezone.utc),
    )
    try:
        from models import db
        db.session.add(assessment)
        db.session.commit()
        result["persistence"] = "saved"
        result["assessment_id"] = assessment.id
        return success(result, 201)
    except SQLAlchemyError as exc:
        from models import db
        db.session.rollback()
        current_app.logger.warning("Risk assessment persistence failed (%s)", type(exc).__name__)
        return error("Risk assessment could not be saved. Please try again.", 503)


@bp.get("/patients/<patient_id>/risk-assessments")
@require_roles(*DATA_ROLES)
@storage_errors
def list_risk_assessments(patient_id):
    if accessible_patient(patient_id, g.auth_user) is None:
        return error("Patient not found", 404)
    return success([item.to_dict() for item in RiskAssessment.query.filter_by(patient_id=patient_id).order_by(RiskAssessment.assessed_at.desc()).all()])


@bp.get("/risk-assessments/<assessment_id>")
@require_roles(*DATA_ROLES)
@storage_errors
def get_risk_assessment(assessment_id):
    item = get_item(RiskAssessment, assessment_id)
    if item is None or accessible_patient(item.patient_id, g.auth_user) is None:
        return error("Risk assessment not found", 404)
    return success(item.to_dict())
