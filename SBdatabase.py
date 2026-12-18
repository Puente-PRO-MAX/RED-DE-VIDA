import mysql.connector

def db():
    con = mysql.connector.connect(host="localhost", user="root", password="")
    cur = con.cursor()
    cur.execute("CREATE DATABASE IF NOT EXISTS SBdatabase")
    cur.execute("USE SBdatabase")
    cur.execute("CREATE TABLE IF NOT EXISTS usuarios (id INT AUTO_INCREMENT PRIMARY KEY, nombre VARCHAR(100), correo VARCHAR(150), clave VARCHAR(100))")
    con.commit()
    return con, cur

def registrar(nombre, correo, clave):
    con, cur = db()
    cur.execute("INSERT INTO usuarios (nombre, correo, clave) VALUES (%s, %s, %s)", (nombre, correo, clave))
    con.commit()
    con.close()

def login(correo, clave):
    con, cur = db()
    cur.execute("SELECT id FROM usuarios WHERE correo=%s AND clave=%s", (correo, clave))
    ok = cur.fetchone() is not None
    con.close()
    return ok