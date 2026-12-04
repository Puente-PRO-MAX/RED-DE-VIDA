import io
import json
import os
from contextlib import contextmanager
from datetime import datetime
from functools import wraps
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import urlparse
from urllib.request import urlopen

import mysql.connector
from dotenv import load_dotenv
from flask import (
    Flask,
    abort,
    current_app,
    jsonify,
    redirect,
    render_template,
    request,
    send_file,
    send_from_directory,
    session,
    url_for,
)
from mysql.connector import IntegrityError
from werkzeug.security import check_password_hash, generate_password_hash


PROJECT_ROOT = Path(__file__).resolve().parents[1]
SCHEMA_PATH = PROJECT_ROOT / "database" / "mysql-schema.sql"
load_dotenv(PROJECT_ROOT / ".env")

ALLOWED_TRACK_IDS = {"1557745322", "2238153377", "2813262722", "3886148671"}
MOODS = {"agotado", "bajon", "neutral", "bien", "feliz", "ansioso"}
ROOT_ASSET_EXTENSIONS = {".html", ".css", ".js"}
IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".gif", ".svg", ".webp"}
AUDIO_EXTENSIONS = {".mp3", ".wav"}

app = Flask(__name__)
app.secret_key = os.environ.get("FLASK_SECRET_KEY")
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Lax",
    SESSION_COOKIE_SECURE=os.environ.get("FLASK_HTTPS_ONLY", "").lower() == "true",
)


def get_db_connection():
    username = os.environ.get("RED_VIDA_MYSQL_USER")
    password = os.environ.get("RED_VIDA_MYSQL_PASSWORD")
    if not username or not password:
        raise RuntimeError(
            "Configura RED_VIDA_MYSQL_USER y RED_VIDA_MYSQL_PASSWORD en el entorno de Windows."
        )

    try:
        port = int(os.environ.get("RED_VIDA_MYSQL_PORT", "3306"))
    except ValueError as error:
        raise RuntimeError("RED_VIDA_MYSQL_PORT debe ser un puerto válido.") from error
    if not 1 <= port <= 65535:
        raise RuntimeError("RED_VIDA_MYSQL_PORT debe ser un puerto válido.")

    return mysql.connector.connect(
        host=os.environ.get("RED_VIDA_MYSQL_HOST", "localhost"),
        port=port,
        database=os.environ.get("RED_VIDA_MYSQL_DATABASE", "red_de_vida_db"),
        user=username,
        password=password,
        charset="utf8mb4",
    )


@contextmanager
def database_cursor():
    connection = get_db_connection()
    try:
        cursor = connection.cursor()
        try:
            yield connection, cursor
        finally:
            cursor.close()
    finally:
        connection.close()


def init_db():
    schema = SCHEMA_PATH.read_text(encoding="utf-8")
    with database_cursor() as (connection, cursor):
        for statement in schema.split(";"):
            if statement.strip():
                cursor.execute(statement)
        connection.commit()


def normalize_mood(mood):
    if not isinstance(mood, str):
        raise ValueError("El estado de ánimo no es válido.")
    if mood == "triste":
        mood = "bajon"
    if mood not in MOODS:
        raise ValueError("El estado de ánimo no es válido.")
    return mood


def validate_day(day):
    if not isinstance(day, str):
        raise ValueError("La fecha no es válida.")
    try:
        parsed_day = datetime.strptime(day, "%Y-%m-%d")
    except ValueError as error:
        raise ValueError("La fecha no es válida.") from error
    if parsed_day.strftime("%Y-%m-%d") != day:
        raise ValueError("La fecha no es válida.")
    return day


def validate_profile(profile):
    if not isinstance(profile, dict):
        raise ValueError("Los datos del perfil no son válidos.")
    fields = ("avatar", "name", "description")
    if any(not isinstance(profile.get(field), str) for field in fields):
        raise ValueError("Los datos del perfil no son válidos.")
    normalized = {field: profile[field].strip() for field in fields}
    limits = {"avatar": 4, "name": 60, "description": 180}
    if any(len(normalized[field]) > limit for field, limit in limits.items()):
        raise ValueError("Los datos del perfil superan el largo permitido.")
    return normalized


def bad_request(message):
    return jsonify(error=message), 400


def login_required(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        if not session.get("usuario_id"):
            return jsonify(error="Iniciá sesión para acceder a tus datos."), 401
        return view(*args, **kwargs)

    return wrapped


@app.errorhandler(mysql.connector.Error)
def handle_database_error(error):
    current_app.logger.exception("Error al acceder a MySQL")
    if request.path.startswith("/api/") or request.path == "/health":
        return jsonify(error="No se pudo acceder a la base de datos."), 500
    return "No se pudo acceder a la base de datos.", 500


@app.get("/")
def index():
    if not session.get("usuario_id"):
        return redirect(url_for("login"))
    return send_from_directory(PROJECT_ROOT, "index.html")


@app.get("/<path:asset_path>")
def site_asset(asset_path):
    path = Path(asset_path)
    if path.parts and path.parts[0] == "imagenes":
        allowed = IMAGE_EXTENSIONS | AUDIO_EXTENSIONS
    elif len(path.parts) == 1:
        allowed = ROOT_ASSET_EXTENSIONS
    else:
        abort(404)
    if path.suffix.lower() not in allowed:
        abort(404)
    if path.suffix.lower() == ".html" and not session.get("usuario_id"):
        return redirect(url_for("login"))
    return send_from_directory(PROJECT_ROOT, asset_path)


@app.get("/health")
def health():
    with database_cursor() as (_, cursor):
        cursor.execute("SELECT 1;")
        cursor.fetchone()
    return "Red de Vida Flask + MySQL listo (cuentas separadas)", 200


@app.get("/api/state")
@login_required
def api_state():
    profile = {"avatar": "", "name": "", "description": ""}
    checkins = {}
    meditation = {}
    with database_cursor() as (_, cursor):
        user_id = session["usuario_id"]
        cursor.execute(
            "SELECT avatar, name, description FROM user_profiles WHERE user_id = %s;",
            (user_id,),
        )
        row = cursor.fetchone()
        if row:
            profile = {"avatar": row[0], "name": row[1], "description": row[2]}

        cursor.execute(
            "SELECT day, mood FROM user_checkins WHERE user_id = %s;",
            (user_id,),
        )
        checkins = {day.isoformat(): mood for day, mood in cursor.fetchall()}

        cursor.execute(
            "SELECT step_id, completed FROM user_meditation_steps WHERE user_id = %s;",
            (user_id,),
        )
        meditation = {step_id: bool(completed) for step_id, completed in cursor.fetchall()}
    return jsonify(profile=profile, checkins=checkins, meditation=meditation)


@app.post("/api/profile")
@login_required
def api_save_profile():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return bad_request("El contenido JSON no es válido.")
    try:
        profile = validate_profile(payload.get("profile"))
    except ValueError as error:
        return bad_request(str(error))

    with database_cursor() as (connection, cursor):
        cursor.execute(
            """
            INSERT INTO user_profiles (user_id, avatar, name, description)
            VALUES (%s, %s, %s, %s)
            ON DUPLICATE KEY UPDATE
                avatar = VALUES(avatar),
                name = VALUES(name),
                description = VALUES(description);
            """,
            (
                session["usuario_id"],
                profile["avatar"],
                profile["name"],
                profile["description"],
            ),
        )
        connection.commit()
    return jsonify(ok=True)


@app.post("/api/checkin")
@login_required
def api_save_checkin():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return bad_request("El contenido JSON no es válido.")
    try:
        day = validate_day(payload.get("day"))
        mood = normalize_mood(payload.get("mood"))
    except ValueError as error:
        return bad_request(str(error))

    with database_cursor() as (connection, cursor):
        cursor.execute(
            """
            INSERT INTO user_checkins (user_id, day, mood)
            VALUES (%s, %s, %s)
            ON DUPLICATE KEY UPDATE mood = VALUES(mood);
            """,
            (session["usuario_id"], day, mood),
        )
        connection.commit()
    return jsonify(ok=True)


@app.post("/api/meditation")
@login_required
def api_save_meditation():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return bad_request("El contenido JSON no es válido.")
    step_id = payload.get("stepId")
    completed = payload.get("completed")
    if (
        not isinstance(step_id, str)
        or step_id not in {"o1", "o2", "o3"}
        or not isinstance(completed, bool)
    ):
        return bad_request("La opción de meditación no es válida.")

    with database_cursor() as (connection, cursor):
        cursor.execute(
            """
            INSERT INTO user_meditation_steps (user_id, step_id, completed)
            VALUES (%s, %s, %s)
            ON DUPLICATE KEY UPDATE completed = VALUES(completed);
            """,
            (session["usuario_id"], step_id, completed),
        )
        connection.commit()
    return jsonify(ok=True)


@app.post("/api/import-legacy")
@login_required
def api_import_legacy():
    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        return bad_request("El contenido JSON no es válido.")

    profile = payload.get("profile")
    checkins = payload.get("checkins")
    try:
        normalized_profile = validate_profile(profile) if profile is not None else None
        if checkins is not None and not isinstance(checkins, dict):
            raise ValueError("Los estados de ánimo anteriores no son válidos.")
        normalized_checkins = {
            validate_day(day): normalize_mood(mood)
            for day, mood in (checkins or {}).items()
        }
    except ValueError as error:
        return bad_request(str(error))

    with database_cursor() as (connection, cursor):
        if normalized_profile:
            cursor.execute(
                """
                INSERT IGNORE INTO user_profiles (user_id, avatar, name, description)
                VALUES (%s, %s, %s, %s);
                """,
                (
                    session["usuario_id"],
                    normalized_profile["avatar"],
                    normalized_profile["name"],
                    normalized_profile["description"],
                ),
            )
        for day, mood in normalized_checkins.items():
            cursor.execute(
                "INSERT IGNORE INTO user_checkins (user_id, day, mood) VALUES (%s, %s, %s);",
                (session["usuario_id"], day, mood),
            )
        connection.commit()
    return jsonify(ok=True)


@app.route("/register", methods=["GET", "POST"])
def register():
    error = None
    if request.method == "POST":
        name = request.form.get("nombre", "").strip()
        email = request.form.get("correo", "").strip().lower()
        password = request.form.get("password", "")
        allowed_email = os.environ.get("RED_VIDA_ALLOWED_EMAIL", "").strip().lower()
        if not name or not email or not password:
            error = "Completá todos los campos."
        elif len(name) > 60 or len(email) > 254:
            error = "El nombre o el correo superan el largo permitido."
        elif allowed_email and email != allowed_email:
            error = "El registro está limitado a la cuenta autorizada."
        else:
            password_hash = generate_password_hash(password)
            try:
                with database_cursor() as (connection, cursor):
                    cursor.execute(
                        "INSERT INTO users (nombre, email, password_hash) VALUES (%s, %s, %s);",
                        (name, email, password_hash),
                    )
                    connection.commit()
                return redirect(url_for("login"))
            except IntegrityError:
                error = "Ese correo ya está registrado."
    return render_template("register.html", error=error)


@app.route("/login", methods=["GET", "POST"])
def login():
    error = None
    if request.method == "POST":
        email = request.form.get("correo", "").strip().lower()
        password = request.form.get("password", "")
        allowed_email = os.environ.get("RED_VIDA_ALLOWED_EMAIL", "").strip().lower()
        user = None
        if not allowed_email or email == allowed_email:
            with database_cursor() as (_, cursor):
                cursor.execute(
                    "SELECT id, nombre, password_hash FROM users WHERE email = %s;",
                    (email,),
                )
                user = cursor.fetchone()
        if user and check_password_hash(user[2], password):
            session.clear()
            session["usuario_id"] = user[0]
            session["usuario_nombre"] = user[1]
            return redirect(url_for("index"))
        error = "Correo o contraseña incorrectos."
    return render_template("login.html", error=error)


@app.get("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


@app.get("/preview")
@login_required
def preview():
    track_id = request.args.get("id", "")
    if track_id not in ALLOWED_TRACK_IDS:
        abort(404)

    try:
        with urlopen(f"https://api.deezer.com/track/{track_id}", timeout=10) as response:
            track = json.loads(response.read())
        if not isinstance(track, dict):
            abort(502)
        preview_url = track.get("preview")
        if not isinstance(preview_url, str):
            abort(502)
        parsed_url = urlparse(preview_url)
        hostname = parsed_url.hostname or ""
        if (
            parsed_url.scheme != "https"
            or not (hostname == "dzcdn.net" or hostname.endswith(".dzcdn.net"))
        ):
            abort(502)
        with urlopen(preview_url, timeout=10) as response:
            audio = response.read(10 * 1024 * 1024 + 1)
        if not audio or len(audio) > 10 * 1024 * 1024:
            abort(502)
    except (HTTPError, URLError, TimeoutError, json.JSONDecodeError):
        current_app.logger.exception("No se pudo obtener la vista previa de Deezer.")
        abort(502)

    response = send_file(
        io.BytesIO(audio),
        mimetype="audio/mpeg",
        download_name="preview.mp3",
        conditional=True,
    )
    response.headers["Cache-Control"] = "no-store"
    return response


def create_app():
    if not app.secret_key:
        raise RuntimeError("Configura FLASK_SECRET_KEY en las variables de entorno.")
    railway_port = os.environ.get("PORT")
    if railway_port and not os.environ.get("RED_VIDA_ALLOWED_EMAIL", "").strip():
        raise RuntimeError(
            "Configura RED_VIDA_ALLOWED_EMAIL antes de publicar para limitar la cuenta autorizada."
        )
    init_db()
    return app


def run():
    create_app()
    railway_port = os.environ.get("PORT")
    port = int(railway_port or "5500")
    host = "0.0.0.0" if railway_port else "127.0.0.1"
    app.run(host=host, port=port, debug=False)


if __name__ == "__main__":
    run()
