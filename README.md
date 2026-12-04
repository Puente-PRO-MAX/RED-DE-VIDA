# Red de Vida

Sitio hecho con HTML, CSS, Flask y MySQL. Flask sirve el sitio, el registro/inicio de sesión y las APIs. Cada perfil, check-in y paso de meditación pertenece a la cuenta que inició sesión; las APIs privadas requieren sesión. Configura `RED_VIDA_ALLOWED_EMAIL` para limitar el registro y el inicio de sesión a tu correo.

## Desarrollo local

1. Instala Python 3 y MySQL Server.
2. Desde la carpeta del proyecto crea el entorno e instala dependencias:

   ```powershell
   py -m venv .venv
   .\.venv\Scripts\Activate.ps1
   python -m pip install -r requirements.txt
   ```

3. En MySQL Workbench crea la base y un usuario de aplicación. Sustituye el marcador de contraseña localmente; no compartas ni subas la contraseña:

   ```sql
   CREATE DATABASE red_de_vida_db
     CHARACTER SET utf8mb4
     COLLATE utf8mb4_unicode_ci;
   CREATE USER 'redvida_app'@'localhost' IDENTIFIED BY '<tu-clave-local>';
   GRANT SELECT, INSERT, UPDATE, DELETE, CREATE
     ON red_de_vida_db.* TO 'redvida_app'@'localhost';
   ```

4. Copia `.env.example` como `.env` en la raíz y completa la contraseña, tu correo autorizado y una clave aleatoria para `FLASK_SECRET_KEY`. Para generar la clave ejecuta `python -c "import secrets; print(secrets.token_hex(32))"`. `.env` está excluido de Git.
5. Pulsa F5 en VS Code. Flask crea las tablas que falten en `database/mysql-schema.sql` y sirve `http://127.0.0.1:5500`. Comprueba `/health`.

Las tablas nuevas `user_profiles`, `user_checkins` y `user_meditation_steps` se relacionan con `users`. Si existían tablas locales antiguas `profile`, `checkins` o `meditation_steps`, se dejan intactas y no se importan. La instancia remota de Railway empezará con una base nueva.

## Publicar en Railway para acceder fuera de casa

1. Sube el proyecto a un repositorio **privado** de GitHub. Comprueba que `.env` no esté entre los archivos a subir; sube `.env.example`, nunca las contraseñas reales.
2. En Railway crea un proyecto, añade un servicio MySQL y despliega el repositorio como servicio web Flask. El `Procfile` inicia Flask con Gunicorn; el servicio escucha en `0.0.0.0` y usa el puerto `PORT` que Railway proporciona.
3. En las variables del servicio web configura:

   - `FLASK_SECRET_KEY`: una clave aleatoria nueva.
   - `FLASK_HTTPS_ONLY=true`.
   - `RED_VIDA_ALLOWED_EMAIL`: el correo con el que crearás e iniciarás sesión.
   - `RED_VIDA_MYSQL_HOST`, `RED_VIDA_MYSQL_PORT`, `RED_VIDA_MYSQL_DATABASE`, `RED_VIDA_MYSQL_USER` y `RED_VIDA_MYSQL_PASSWORD`: usa las variables referenciadas del servicio MySQL de Railway; no copies estas credenciales al código o GitHub.

   En Railway las variables del servicio MySQL se llaman `MYSQLHOST`, `MYSQLPORT`, `MYSQLDATABASE`, `MYSQLUSER` y `MYSQLPASSWORD`. En las variables del servicio web, usa referencias al servicio MySQL, por ejemplo `RED_VIDA_MYSQL_HOST=${{MySQL.MYSQLHOST}}`; cambia `MySQL` por el nombre real de tu servicio. El servicio MySQL debe permanecer privado dentro del proyecto.

4. Despliega y espera a que el health check de Railway indique que el servicio está activo. La primera ejecución crea las tablas de la base MySQL nueva.
5. Entra por el dominio HTTPS de Railway, registra la cuenta usando el correo autorizado y luego inicia sesión. Guarda el dominio para usarlo desde otros dispositivos.

La cuenta solo puede iniciar sesión y registrarse con el correo autorizado cuando se configura `RED_VIDA_ALLOWED_EMAIL`. No abras MySQL a internet ni configures port forwarding en el router. Configura copias de seguridad de la base MySQL de Railway y prueba una restauración. La SQLite local y los datos de las tablas anteriores se conservan; no se migran a Railway. Las contraseñas de usuarios se almacenan como hashes y las consultas SQL son parametrizadas.
