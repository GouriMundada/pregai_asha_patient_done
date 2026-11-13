"""Runtime configuration; secrets are supplied only through environment variables."""
import os
from dotenv import load_dotenv

load_dotenv()


class Config:
    SECRET_KEY = os.getenv("SECRET_KEY")
    JWT_SECRET_KEY = os.getenv("JWT_SECRET_KEY")
    DATABASE_URL = os.getenv("DATABASE_URL")
    SQLALCHEMY_DATABASE_URI = DATABASE_URL
    SQLALCHEMY_TRACK_MODIFICATIONS = False
    AI_RULE_SET_VERSION = os.getenv("AI_RULE_SET_VERSION")
    PATIENT_AGE_MIN = int(os.getenv("PATIENT_AGE_MIN", "10"))
    PATIENT_AGE_MAX = int(os.getenv("PATIENT_AGE_MAX", "60"))
    SUPPORTED_LANGUAGES = tuple(filter(None, os.getenv("SUPPORTED_LANGUAGES", "English,Hindi,Marathi").split(",")))
    CORS_ORIGINS = os.getenv("CORS_ORIGINS", "http://localhost,http://127.0.0.1")
    SMTP_HOST = os.getenv("SMTP_HOST")
    SMTP_PORT = int(os.getenv("SMTP_PORT", "587"))
    SMTP_USERNAME = os.getenv("SMTP_USERNAME")
    SMTP_PASSWORD = os.getenv("SMTP_PASSWORD")
    SMTP_FROM_EMAIL = os.getenv("SMTP_FROM_EMAIL")
    SMTP_USE_TLS = os.getenv("SMTP_USE_TLS", "true").lower() == "true"


class TestConfig(Config):
    TESTING = True
