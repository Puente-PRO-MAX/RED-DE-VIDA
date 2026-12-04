USE red_de_vida;

-- Canciones ordenadas por cantidad de reproducciones
SELECT c.titulo, c.artista, COUNT(r.id) AS veces
FROM canciones c
LEFT JOIN reproducciones r ON r.cancion_id = c.id
GROUP BY c.id
ORDER BY veces DESC;

-- Historial completo de reproducciones
SELECT r.reproducida_en, r.usuario_id, c.titulo, c.artista
FROM reproducciones r
JOIN canciones c ON c.id = r.cancion_id
ORDER BY r.reproducida_en DESC;

-- Objetivos marcados por cada usuario
SELECT ou.usuario_id, o.texto, ou.actualizado_en
FROM objetivos_usuario ou
JOIN objetivos o ON o.id = ou.objetivo_id
WHERE ou.completado = 1
ORDER BY ou.usuario_id, o.orden;

-- Cuántos usuarios marcaron cada objetivo
SELECT o.codigo, o.texto, COALESCE(SUM(ou.completado), 0) AS usuarios
FROM objetivos o
LEFT JOIN objetivos_usuario ou ON ou.objetivo_id = o.id
GROUP BY o.id
ORDER BY o.orden;
