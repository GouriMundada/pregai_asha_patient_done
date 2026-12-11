import re

from flask import Flask, jsonify
from flask_cors import CORS
from flask_jwt_extended import JWTManager
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from config import Config
from models import db
from routes.patient_routes import bp as patient_bp
from routes.pregnancy_routes import bp as pregnancy_bp
from routes.anc_routes import bp as anc_bp
from routes.risk_routes import bp as risk_bp
from routes.report_routes import bp as report_bp
from routes.auth_routes import bp as auth_bp
from routes.admin_routes import bp as admin_bp
from routes.doctor_profile_routes import bp as doctor_profiles_bp
from routes.nutrition_routes import bp as nutrition_bp


def create_app(config_object=Config):
    app = Flask(__name__)
    app.config.from_object(config_object)
    app.config.setdefault("MAX_CONTENT_LENGTH", 10 * 1024 * 1024)

    origins = [origin.strip() for origin in app.config["CORS_ORIGINS"].split(",") if origin.strip()]
    origins.append(re.compile(r"^http://(?:localhost|127\.0\.0\.1):\d+$"))
    CORS(app, resources={r"/api/*": {
        "origins": origins,
        "methods": ["GET", "POST", "PUT", "DELETE", "OPTIONS"],
        "allow_headers": ["Content-Type", "Authorization"],
    }})
    JWTManager(app)

    if app.config.get("DATABASE_URL"):
        db.init_app(app)

    for blueprint in (patient_bp, pregnancy_bp, anc_bp, risk_bp, report_bp, auth_bp, admin_bp, doctor_profiles_bp, nutrition_bp):
        app.register_blueprint(blueprint, url_prefix="/api")

    @app.get("/")
    def home(): return jsonify({"status": "success", "data": {"message": "PregAI-Rural Backend is running"}})

    @app.get("/api/health")
    def health():
        if not app.config.get("DATABASE_URL"):
            return jsonify({
                "status": "error",
                "message": "The application database is not configured.",
            }), 503
        try:
            db.session.execute(text("SELECT 1"))
        except SQLAlchemyError as exc:
            db.session.rollback()
            app.logger.warning(
                "Health check database unavailable (exception_type=%s)",
                type(exc).__name__,
            )
            return jsonify({
                "status": "error",
                "message": "The application database is unavailable.",
            }), 503
        return jsonify({"status": "success", "data": {"message": "Backend and database are available", "database_configured": True, "database_available": True, "ai_rule_set_version": app.config.get("AI_RULE_SET_VERSION")}})

    @app.errorhandler(404)
    def not_found(_error): return jsonify({"status": "error", "message": "Resource not found"}), 404
    @app.errorhandler(500)
    def unexpected_error(_error): return jsonify({"status": "error", "message": "An unexpected server error occurred"}), 500
    return app


app = create_app()

if __name__ == "__main__":
    app.run(debug=False)
