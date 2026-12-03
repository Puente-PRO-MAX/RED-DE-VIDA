# Red de Vida

Sitio hecho con HTML y CSS, con una base SQLite local para los datos que la persona elige guardar.

Abre el proyecto en VS Code y pulsa F5. Usa `http://localhost:5500`; abrir los HTML directamente o con Live Server no conecta la base.

El perfil, los check-ins de ánimo y las casillas de meditación se guardan automáticamente en `data/red-de-vida.db`. La base se crea al iniciar el servidor. Los datos no se envían a GitHub y permanecen en esta computadora. Los datos de perfil y ánimo que hubiera guardado una versión anterior en el navegador se copian a SQLite al abrir el perfil, y la copia antigua se elimina solo después de confirmar la migración.

El servidor usa la biblioteca SQLite integrada en Windows (`winsqlite3.dll`), por lo que este modo local requiere Windows.

La sección de música carga muestras de Deezer y requiere conexión a internet.
