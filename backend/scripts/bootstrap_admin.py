"""Create the first Admin account through a local, interactive operation.

This is intentionally not an HTTP registration endpoint. Run only after the
Admin role migration has been reviewed and applied to the intended database.
"""
import getpass
import re
import sys
import uuid
from datetime import datetime, timezone

from app import create_app
from config import Config
from models import AuthUser, db
from sqlalchemy import text
from werkzeug.security import generate_password_hash


def main():
    if not Config.DATABASE_URL:
        print("DATABASE_URL is not configured.", file=sys.stderr)
        return 2
    name = input("Admin full name: ").strip()
    email = input("Admin email: ").strip().lower()
    if not name or len(name) > 200 or not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", email):
        print("Enter a valid name and email address.", file=sys.stderr)
        return 2
    password = getpass.getpass("Admin password (12+ characters): ")
    confirmation = getpass.getpass("Confirm Admin password: ")
    if len(password) < 12 or password != confirmation:
        print("Passwords must match and contain at least 12 characters.", file=sys.stderr)
        return 2

    app = create_app(Config)
    with app.app_context():
        try:
            db.session.execute(text("SELECT pg_advisory_xact_lock(741920817)"))
            if AuthUser.query.filter_by(role="admin").count():
                print("An Admin already exists; bootstrap is first-Admin only.", file=sys.stderr)
                return 2
            if AuthUser.query.filter_by(email=email).first() is not None:
                print("That email already belongs to an account; no account was changed.", file=sys.stderr)
                return 2
            user = AuthUser(
                id=str(uuid.uuid4()),
                full_name=name,
                email=email,
                password_hash=generate_password_hash(password),
                role="admin",
                email_verified=True,
                created_at=datetime.now(timezone.utc),
            )
            db.session.add(user)
            db.session.commit()
            print("First Admin account created.")
            return 0
        except Exception:
            db.session.rollback()
            print("Admin bootstrap failed; no account change was committed.", file=sys.stderr)
            return 1
        finally:
            db.session.remove()


if __name__ == "__main__":
    raise SystemExit(main())
