import os
from datetime import timedelta

from flask import Flask, render_template, jsonify, request, session, redirect, url_for, abort

import db

app = Flask(__name__)
app.secret_key = os.getenv("SECRET_KEY", "cambiame-esta-clave")
app.config["PERMANENT_SESSION_LIFETIME"] = timedelta(days=365)
app.teardown_appcontext(db.cerrar)


# ---------------------------------------------------------------
#  Utilidades
# ---------------------------------------------------------------
def textos(*claves):
    """SELECT de textos sueltos de la tabla `textos` -> {clave: valor}"""
    marcas = ", ".join(["%s"] * len(claves))
    filas = db.consultar(
        f"SELECT clave, valor FROM textos WHERE clave IN ({marcas})", claves
    )
    return {f["clave"]: f["valor"] for f in filas}


def usuario_actual(crear=False):
    """
    Usuario anónimo identificado por la cookie de sesión.
    Se crea en la base de datos recién cuando hace su primer clic (crear=True).
    """
    uid = session.get("uid")
    if uid and db.consultar("SELECT id FROM usuarios WHERE id = %s", (uid,), uno=True):
        return uid
    if not crear:
        return None
    uid = db.ejecutar("INSERT INTO usuarios () VALUES ()")
    session["uid"] = uid
    session.permanent = True
    return uid


def escapar_like(texto):
    return texto.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


@app.context_processor
def datos_comunes():
    """Header y modales: se leen de la base de datos en todas las páginas."""
    return {
        "nav": db.consultar("SELECT endpoint, texto FROM menu ORDER BY orden"),
        "modales": db.consultar("SELECT clave, titulo, texto FROM modales ORDER BY id"),
    }


# ---------------------------------------------------------------
#  Páginas
# ---------------------------------------------------------------
@app.route("/")
def index():
    q = request.args.get("q", "").strip()
    if q:
        # La colación utf8mb4_general_ci ignora tildes y mayúsculas
        like = f"%{escapar_like(q)}%"
        secciones = db.consultar(
            "SELECT endpoint, nombre, descripcion FROM secciones "
            "WHERE nombre LIKE %s OR descripcion LIKE %s ORDER BY orden",
            (like, like),
        )
        canciones = db.consultar(
            "SELECT codigo, titulo, artista FROM canciones "
            "WHERE titulo LIKE %s OR artista LIKE %s ORDER BY orden",
            (like, like),
        )
    else:
        secciones = db.consultar(
            "SELECT endpoint, nombre, descripcion FROM secciones ORDER BY orden"
        )
        canciones = []
    return render_template("index.html", q=q, secciones=secciones, canciones=canciones)


@app.route("/musica")
def musica():
    canciones = db.consultar(
        "SELECT codigo, titulo, artista, portada FROM canciones ORDER BY orden"
    )
    # ?sonando=c1 -> la canción c1 se muestra como "en reproducción"
    sonando = request.args.get("sonando", "")
    if sonando not in {c["codigo"] for c in canciones}:
        sonando = ""
    t = textos("musica_aviso")
    return render_template(
        "musica.html", canciones=canciones, aviso=t.get("musica_aviso", ""), sonando=sonando
    )


@app.route("/arte")
def arte():
    formas = db.consultar("SELECT nombre, descripcion FROM formas_arte ORDER BY orden")
    t = textos("arte_intro", "arte_sub")
    return render_template(
        "arte.html", intro=t.get("arte_intro", ""), sub=t.get("arte_sub", ""), formas=formas
    )


@app.route("/meditacion")
def meditacion():
    uid = usuario_actual() or 0
    # LEFT JOIN: trae todos los objetivos y, si el usuario ya marcó alguno, su tilde
    objetivos = db.consultar(
        "SELECT o.codigo, o.texto, COALESCE(ou.completado, 0) AS marcado "
        "FROM objetivos o "
        "LEFT JOIN objetivos_usuario ou "
        "       ON ou.objetivo_id = o.id AND ou.usuario_id = %s "
        "ORDER BY o.orden",
        (uid,),
    )
    t = textos("meditacion_principal", "meditacion_nota")
    return render_template(
        "meditacion.html",
        principal=t.get("meditacion_principal", ""),
        nota=t.get("meditacion_nota", ""),
        objetivos=objetivos,
    )


@app.route("/match")
def match():
    t = textos("match_mensaje")
    return render_template("match.html", mensaje=t.get("match_mensaje", ""))

@app.route("/checkin", methods=["GET", "POST"])
def checkin():
    if request.method == "POST":
        animo = request.form.get("animo")
        if animo:
            uid = usuario_actual(crear=True)
            db.ejecutar(
                "INSERT INTO checkins (usuario_id, animo) VALUES (%s, %s)",
                (uid, animo),
            )
            return redirect(url_for("index"))
    return render_template("checkin.html")
    
# ---------------------------------------------------------------
#  Acciones: lo que se guarda al hacer clic (formularios, sin JavaScript)
# ---------------------------------------------------------------
@app.route("/musica/reproducir/<codigo>", methods=["POST"])
def reproducir(codigo):
    """Se ejecuta cada vez que se presiona ▷ en una canción."""
    cancion = db.consultar("SELECT id FROM canciones WHERE codigo = %s", (codigo,), uno=True)
    if not cancion:
        abort(404)
    uid = usuario_actual(crear=True)
    db.ejecutar(
        "INSERT INTO reproducciones (usuario_id, cancion_id) VALUES (%s, %s)",
        (uid, cancion["id"]),
    )
    # Redirige a /musica marcando la canción como "sonando" (patrón POST -> redirect)
    return redirect(url_for("musica", sonando=codigo) + f"#cancion-{codigo}")


@app.route("/meditacion/marcar/<codigo>", methods=["POST"])
def marcar_objetivo(codigo):
    """Pone la tilde a un objetivo; si ya la tenía, se la saca."""
    objetivo = db.consultar("SELECT id FROM objetivos WHERE codigo = %s", (codigo,), uno=True)
    if not objetivo:
        abort(404)
    uid = usuario_actual(crear=True)
    # Si no existía la fila se crea marcada (1); si existía, se invierte 1 <-> 0
    db.ejecutar(
        "INSERT INTO objetivos_usuario (usuario_id, objetivo_id, completado) "
        "VALUES (%s, %s, 1) "
        "ON DUPLICATE KEY UPDATE completado = 1 - completado",
        (uid, objetivo["id"]),
    )
    return redirect(url_for("meditacion") + f"#obj-{codigo}")


@app.route("/api/canciones")
def api_canciones():
    return jsonify(db.consultar(
        "SELECT codigo, titulo, artista, portada FROM canciones ORDER BY orden"
    ))


if __name__ == "__main__":
    app.run(debug=True)
