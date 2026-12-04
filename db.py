import os

import pymysql
from flask import g

CONFIG = dict(
    host=os.getenv("DB_HOST", "localhost"),
    port=int(os.getenv("DB_PORT", "3306")),
    user=os.getenv("DB_USER", "root"),
    password=os.getenv("DB_PASSWORD", "1234"),
    database=os.getenv("DB_NAME", "red_de_vida"),
    charset="utf8mb4",
    cursorclass=pymysql.cursors.DictCursor,
    autocommit=True,
)


def conexion():
    """Una conexión por petición."""
    if "db" not in g:
        g.db = pymysql.connect(**CONFIG)
    return g.db


def cerrar(error=None):
    conn = g.pop("db", None)
    if conn is not None:
        conn.close()


def consultar(sql, params=(), uno=False):
    """SELECT: devuelve una lista de diccionarios (o uno solo si uno=True)."""
    with conexion().cursor() as cur:
        cur.execute(sql, params)
        return cur.fetchone() if uno else cur.fetchall()


def ejecutar(sql, params=()):
    """INSERT / UPDATE: devuelve el id insertado."""
    with conexion().cursor() as cur:
        cur.execute(sql, params)
        return cur.lastrowid
