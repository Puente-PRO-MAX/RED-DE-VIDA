# Red de Vida

Sitio hecho con HTML y CSS. El servidor local de PowerShell guarda los check-ins en SQLite, sin JavaScript en el navegador.

Abre el proyecto en VS Code y pulsa F5. El servidor queda en `http://localhost:5500`; envía un check-in y revisa el perfil para ver la semana.

La base se crea en `data/red-de-vida.db` al iniciar el servidor. Solo se guarda un estado por día en esta computadora. No publiques esa base: contiene información personal.

El servidor usa la biblioteca SQLite integrada en Windows (`winsqlite3.dll`), por lo que este modo local requiere Windows.

La sección de música usa el reproductor del navegador y carga las muestras con el servidor local.
