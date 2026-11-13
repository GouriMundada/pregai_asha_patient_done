from flask import Blueprint, g

from models import AncVisit, PregnancyRecord, RiskAssessment
from services.authorization import accessible_patient, require_roles
from utils.responses import error, success
from .common import storage_errors

bp = Blueprint("reports", __name__)


@bp.get("/patients/<patient_id>/report")
@require_roles("doctor", "asha_worker")
@storage_errors
def patient_report(patient_id):
    patient = accessible_patient(patient_id, g.auth_user)
    if patient is None:
        return error("Patient not found", 404)
    pregnancies = [item.to_dict() for item in PregnancyRecord.query.filter_by(patient_id=patient_id).all()]
    visits = [item.to_dict() for item in AncVisit.query.filter_by(patient_id=patient_id).all()]
    assessments = [item.to_dict() for item in RiskAssessment.query.filter_by(patient_id=patient_id).all()]
    return success({"patient": patient.to_dict(), "pregnancies": pregnancies, "anc_visits": visits, "risk_assessments": assessments})
