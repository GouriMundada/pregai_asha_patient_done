"""Completion rules for the professional and clinic profile used in review."""

REQUIRED_PROFILE_FIELDS = (
    "phone",
    "qualification",
    "specialization",
    "years_experience",
    "hospital_or_clinic",
    "clinic_type",
    "address",
    "state",
    "district",
    "city",
    "pin_code",
    "consultation_timings",
    "working_days",
    "languages_spoken",
    "services_offered",
)


def profile_completion(profile):
    complete = sum(bool(getattr(profile, field, None)) for field in REQUIRED_PROFILE_FIELDS)
    return round(100 * complete / len(REQUIRED_PROFILE_FIELDS))
