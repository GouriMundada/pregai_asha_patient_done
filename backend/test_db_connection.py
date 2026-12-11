from app import app
from models import db
from sqlalchemy import text

with app.app_context():
    try:
        db.session.execute(text("SELECT 1"))
        print("DATABASE CONNECTION SUCCESSFUL")
    except Exception as e:
        print("DATABASE CONNECTION FAILED")
        print(type(e).__name__)
        print(str(e))
    finally:
        db.session.remove()