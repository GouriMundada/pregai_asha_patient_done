"""Input validation for personal, pregnancy, and ANC records.

Clinical alert thresholds live in the reviewed rule engine. These checks
reject malformed values and impossible calendar relationships only.
"""
import re
from datetime import date, datetime, timedelta
from numbers import Real

from flask import current_app, has_app_context

BOOLEAN_FIELDS = {
    "previous_preeclampsia", "previous_gestational_diabetes", "previous_c_section",
    "decreased_fetal_movement", "severe_headache_blurred_vision", "epigastric_ruq_pain",
    "vaginal_bleeding", "fluid_leakage",
}
GLUCOSE_TYPES = {"fasting", "random", "post_ogtt"}
URINE_PROTEIN_VALUES = {"negative", "trace", "1+", "2+", "3+", "4+"}
DEFAULT_LANGUAGES = {"English", "Hindi", "Marathi"}


def _number(value):
    return isinstance(value, Real) and not isinstance(value, bool)


def _date_value(value):
    if isinstance(value, date) and not isinstance(value, datetime):
        return value
    if not isinstance(value, str):
        return None
    try:
        return date.fromisoformat(value)
    except ValueError:
        try:
            return datetime.strptime(value, "%d/%m/%Y").date()
        except ValueError:
            return None


def _nonnegative_int(value):
    return isinstance(value, int) and not isinstance(value, bool) and value >= 0


def normalize_optional_patient_email(data):
    """Normalize only representations that mean an optional email is absent."""
    if "email" not in data:
        return
    value = data["email"]
    if value is None:
        return
    if isinstance(value, str):
        normalized = value.strip()
        if not normalized or normalized.casefold() in {"none", "null"}:
            data["email"] = None
        else:
            data["email"] = normalized.lower()


def validate_patient(data, partial=False):
    errors = []
    required = ("name", "age", "phone", "address", "preferred_language")
    for field in required:
        if not partial and (field not in data or data[field] is None or str(data[field]).strip() == ""):
            errors.append(f"{field.replace('_', ' ').capitalize()} is required")
    if "name" in data:
        name = data["name"]
        if not isinstance(name, str) or len(name.strip()) > 200 or not any(char.isalpha() for char in name):
            errors.append("Name must contain letters and be 200 characters or fewer")
    if "age" in data:
        low = current_app.config.get("PATIENT_AGE_MIN", 10) if has_app_context() else 10
        high = current_app.config.get("PATIENT_AGE_MAX", 60) if has_app_context() else 60
        age = data["age"]
        if not isinstance(age, int) or isinstance(age, bool) or not low <= age <= high:
            errors.append(f"Age must be a whole number from {low} to {high}")
    if "phone" in data and (not isinstance(data["phone"], str) or not re.fullmatch(r"[6-9][0-9]{9}", data["phone"].strip())):
        errors.append("Phone number must be a 10-digit Indian mobile number starting with 6-9")
    if "address" in data and (not isinstance(data["address"], str) or not data["address"].strip()):
        errors.append("Address is required")
    if "preferred_language" in data:
        languages = set(current_app.config.get("SUPPORTED_LANGUAGES", DEFAULT_LANGUAGES)) if has_app_context() else DEFAULT_LANGUAGES
        if data["preferred_language"] not in languages:
            errors.append("Select a supported preferred language")
    if "email" in data and data["email"] not in (None, ""):
        if not isinstance(data["email"], str) or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", data["email"].strip()):
            errors.append("Enter a valid email address")
    for field in ("emergency_contact_phone",):
        if data.get(field) not in (None, "") and (not isinstance(data[field], str) or not re.fullmatch(r"[6-9][0-9]{9}", data[field].strip())):
            errors.append("Emergency contact number must be a 10-digit Indian mobile number starting with 6-9")
    for field in ("emergency_contact_name", "emergency_contact_relationship", "notes"):
        value = data.get(field)
        if value is not None and (not isinstance(value, str) or len(value) > (2000 if field == "notes" else 200)):
            errors.append(f"{field.replace('_', ' ').capitalize()} is too long or invalid")
    return errors


def validate_pregnancy(data, partial=False):
    errors = []
    if not partial and "gestational_age_weeks" not in data:
        errors.append("Gestational age weeks is required")
    if "gestational_age_weeks" in data:
        ga = data["gestational_age_weeks"]
        if not isinstance(ga, int) or isinstance(ga, bool) or not 0 <= ga <= 42:
            errors.append("Gestational age must be a whole number from 0 to 42 weeks")
    if "gravidity" in data and (not isinstance(data["gravidity"], int) or isinstance(data["gravidity"], bool) or data["gravidity"] < 1):
        errors.append("Gravidity must be a positive whole number")
    if "parity" in data and not _nonnegative_int(data["parity"]):
        errors.append("Parity must be a non-negative whole number")
    if "gravidity" in data and "parity" in data and _nonnegative_int(data["gravidity"]) and _nonnegative_int(data["parity"]) and data["parity"] >= data["gravidity"]:
        errors.append("Parity cannot be greater than or equal to gravidity while this pregnancy is ongoing")
    if "pregnancy_type" in data and data["pregnancy_type"] not in {"singleton", "twins_or_more", "twinsOrMore"}:
        errors.append("Pregnancy type must be singleton or twins_or_more")
    for field in ("previous_preeclampsia", "previous_gestational_diabetes", "previous_c_section"):
        if field in data and not isinstance(data[field], bool):
            errors.append(f"{field.replace('_', ' ')} must be a boolean")

    lmp = _date_value(data.get("lmp")) if "lmp" in data else None
    if "lmp" in data:
        if lmp is None:
            errors.append("LMP must be a valid date (YYYY-MM-DD)")
        elif lmp > date.today():
            errors.append("LMP cannot be in the future")
    edd = _date_value(data.get("edd")) if "edd" in data else None
    if "edd" in data and edd is None:
        errors.append("EDD must be a valid date (YYYY-MM-DD)")
    if lmp is not None and edd is not None and edd != lmp + timedelta(days=280):
        errors.append("EDD must be 280 days after LMP")
    if lmp is not None and isinstance(data.get("gestational_age_weeks"), int):
        weeks_from_lmp = (date.today() - lmp).days // 7
        if abs(weeks_from_lmp - data["gestational_age_weeks"]) > 2:
            errors.append("Gestational age is inconsistent with LMP by more than two weeks")
    return errors


def validate_anc(data, partial=False):
    errors = []
    if not partial:
        for field in ("visit_date", "visit_number", "gestational_age_weeks", "systolic_bp", "diastolic_bp"):
            if field not in data or data[field] in (None, ""):
                errors.append(f"{field.replace('_', ' ').capitalize()} is required")
    if "visit_date" in data:
        visit_date = _date_value(data["visit_date"])
        if visit_date is None:
            errors.append("Visit date must be a valid date (YYYY-MM-DD)")
        elif visit_date > date.today():
            errors.append("Visit date cannot be in the future")
    for field in ("visit_number", "gestational_age_weeks", "systolic_bp", "diastolic_bp", "maternal_heart_rate", "fetal_heart_rate"):
        if field in data and data[field] is not None and (not isinstance(data[field], int) or isinstance(data[field], bool) or data[field] <= 0):
            errors.append(f"{field.replace('_', ' ').capitalize()} must be a positive whole number")
    if "gestational_age_weeks" in data and isinstance(data["gestational_age_weeks"], int) and data["gestational_age_weeks"] > 42:
        errors.append("Gestational age must be 42 weeks or less")
    for field in ("weight", "temperature", "hemoglobin", "blood_glucose"):
        if field in data and data[field] is not None and (not _number(data[field]) or data[field] < 0 or (field in {"weight", "temperature"} and data[field] == 0)):
            errors.append(f"{field.replace('_', ' ').capitalize()} must be a valid non-negative measurement")
    if data.get("blood_glucose") is not None and data.get("blood_glucose_type") not in GLUCOSE_TYPES:
        errors.append("blood_glucose_type must be fasting, random, or post_ogtt when blood_glucose is provided")
    if "urine_protein" in data and str(data["urine_protein"]).lower() not in URINE_PROTEIN_VALUES:
        errors.append("urine_protein must be Negative, Trace, 1+, 2+, 3+, or 4+")
    if "symptoms" in data and data["symptoms"] is not None and not isinstance(data["symptoms"], (str, list)):
        errors.append("Symptoms must be text or a list of text values")
    for field in BOOLEAN_FIELDS - {"previous_preeclampsia", "previous_gestational_diabetes", "previous_c_section"}:
        if field in data and not isinstance(data[field], bool):
            errors.append(f"{field.replace('_', ' ')} must be a boolean")
    return errors


def validate_risk_payload(data):
    if not isinstance(data, dict):
        return ["Request body must be a JSON object"]
    patient, pregnancy, anc_visit = data.get("patient"), data.get("pregnancy"), data.get("anc_visit")
    if not all(isinstance(part, dict) for part in (patient, pregnancy, anc_visit)):
        return ["patient, pregnancy, and anc_visit objects are required"]
    missing_vitals = [field for field in ("systolic_bp", "diastolic_bp") if field not in anc_visit]
    errors = validate_patient(patient) + validate_pregnancy(pregnancy, partial=True) + validate_anc(anc_visit, partial=True)
    return missing_vitals and errors + [f"{field.replace('_', ' ').capitalize()} is required" for field in missing_vitals] or errors
