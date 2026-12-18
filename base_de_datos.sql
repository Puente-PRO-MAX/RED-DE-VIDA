-- =====================================================
--  RED DE VIDA - Base de datos MySQL
--  Ejecutar:  mysql -u root -p < base_de_datos.sql
-- =====================================================
CREATE DATABASE IF NOT EXISTS red_de_vida
    CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci;
USE red_de_vida;
SET NAMES utf8mb4;

-- ---------- Usuarios (anónimos, se crean al primer clic) ----------
CREATE TABLE IF NOT EXISTS usuarios (
    id        INT AUTO_INCREMENT PRIMARY KEY,
    creado_en TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB;

-- ---------- Parte común: header y modales ----------
CREATE TABLE IF NOT EXISTS menu (
    id       TINYINT AUTO_INCREMENT PRIMARY KEY,
    endpoint VARCHAR(30) NOT NULL UNIQUE,   -- nombre de la función en app.py
    texto    VARCHAR(40) NOT NULL,
    orden    TINYINT NOT NULL
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS modales (
    id     TINYINT AUTO_INCREMENT PRIMARY KEY,
    clave  VARCHAR(20) NOT NULL UNIQUE,     -- ayuda / ajustes
    titulo VARCHAR(40) NOT NULL,
    texto  TEXT NOT NULL
) ENGINE=InnoDB;

-- Textos sueltos de cada página
CREATE TABLE IF NOT EXISTS textos (
    clave VARCHAR(50) PRIMARY KEY,
    valor TEXT NOT NULL
) ENGINE=InnoDB;

-- ---------- Inicio ----------
CREATE TABLE IF NOT EXISTS secciones (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    endpoint    VARCHAR(30) NOT NULL UNIQUE,
    nombre      VARCHAR(40) NOT NULL,
    descripcion VARCHAR(255) NOT NULL,
    orden       TINYINT NOT NULL
) ENGINE=InnoDB;

-- ---------- Música ----------
CREATE TABLE IF NOT EXISTS canciones (
    id      INT AUTO_INCREMENT PRIMARY KEY,
    codigo  VARCHAR(10) NOT NULL UNIQUE,    -- c1, c2... (id del input en el HTML)
    titulo  VARCHAR(100) NOT NULL,
    artista VARCHAR(100) NOT NULL,
    portada VARCHAR(100) NOT NULL,          -- ruta dentro de static/
    orden   TINYINT NOT NULL
) ENGINE=InnoDB;

-- Cada vez que alguien presiona "reproducir" se inserta una fila
CREATE TABLE IF NOT EXISTS reproducciones (
    id             BIGINT AUTO_INCREMENT PRIMARY KEY,
    usuario_id     INT NOT NULL,
    cancion_id     INT NOT NULL,
    reproducida_en TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    KEY idx_repro_usuario (usuario_id),
    KEY idx_repro_cancion (cancion_id),
    CONSTRAINT fk_repro_usuario FOREIGN KEY (usuario_id) REFERENCES usuarios (id) ON DELETE CASCADE,
    CONSTRAINT fk_repro_cancion FOREIGN KEY (cancion_id) REFERENCES canciones (id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- ---------- Arte ----------
CREATE TABLE IF NOT EXISTS formas_arte (
    id          INT AUTO_INCREMENT PRIMARY KEY,
    nombre      VARCHAR(40) NOT NULL UNIQUE,
    descripcion VARCHAR(255) NOT NULL,
    orden       TINYINT NOT NULL
) ENGINE=InnoDB;

-- ---------- Meditación ----------
CREATE TABLE IF NOT EXISTS objetivos (
    id     INT AUTO_INCREMENT PRIMARY KEY,
    codigo VARCHAR(10) NOT NULL UNIQUE,     -- o1, o2... (id del checkbox)
    texto  VARCHAR(255) NOT NULL,
    orden  TINYINT NOT NULL
) ENGINE=InnoDB;

-- Estado de cada objetivo para cada usuario (tilde puesta o quitada)
CREATE TABLE IF NOT EXISTS objetivos_usuario (
    usuario_id     INT NOT NULL,
    objetivo_id    INT NOT NULL,
    completado     TINYINT(1) NOT NULL DEFAULT 0,
    actualizado_en TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (usuario_id, objetivo_id),
    CONSTRAINT fk_ou_usuario  FOREIGN KEY (usuario_id)  REFERENCES usuarios (id)  ON DELETE CASCADE,
    CONSTRAINT fk_ou_objetivo FOREIGN KEY (objetivo_id) REFERENCES objetivos (id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- ---------- Check-in diario ----------
CREATE TABLE IF NOT EXISTS checkins (
    id         INT AUTO_INCREMENT PRIMARY KEY,
    usuario_id INT NOT NULL,
    animo      VARCHAR(20) NOT NULL,
    creado_en  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    KEY idx_checkin_usuario (usuario_id),
    CONSTRAINT fk_checkin_usuario FOREIGN KEY (usuario_id) REFERENCES usuarios (id) ON DELETE CASCADE
) ENGINE=InnoDB;

-- =====================================================
--  Datos iniciales
-- =====================================================
INSERT IGNORE INTO menu (endpoint, texto, orden) VALUES
 ('index',      'Inicio',     1),
 ('musica',     'Música',     2),
 ('arte',       'Arte',       3),
 ('meditacion', 'Meditación', 4),
 ('match',      'Match',      5),
 ('checkin', 'Check-in',      6);

INSERT IGNORE INTO modales (clave, titulo, texto) VALUES
 ('ayuda',   'Ayuda',   'Elegí una opción del inicio para escuchar música, ver formas de expresión, meditar o conectar con un acompañante.'),
 ('ajustes', 'Ajustes', 'Aquí podrás configurar tu perfil y tus notificaciones.');

INSERT IGNORE INTO textos (clave, valor) VALUES
 ('musica_aviso',         'Estas son unas de nuestras recomendaciones.'),
 ('arte_intro',           'El arte es una forma de expresar emociones y experiencias que a veces cuesta transmitir con palabras.'),
 ('arte_sub',             'Formas de expresion artistica:'),
 ('meditacion_principal', 'Encontrar tranquilidad y aprender a gestionar tus emociones.'),
 ('meditacion_nota',      'Lo importante es hacerlo poco a poco, sin exigirte demasiado, tu puedes.'),
 ('match_mensaje',        'Estamos buscando un acompañante para vos. ¡Muy pronto vas a poder conectar!');

INSERT IGNORE INTO secciones (endpoint, nombre, descripcion, orden) VALUES
 ('musica',     'Música',     'Escuchá canciones recomendadas para acompañar tu momento.', 1),
 ('arte',       'Arte',       'Descubrí formas de expresar lo que sentís.',               2),
 ('meditacion', 'Meditación', 'Objetivos simples para encontrar tranquilidad.',           3),
 ('match',      'Match',      'Conectá con un acompañante.',                              4);

INSERT IGNORE INTO canciones (codigo, titulo, artista, portada, orden) VALUES
 ('c1', 'Duvet',          'Boa',            'img/duvet.png',        1),
 ('c2', 'From The Start', 'Laufey',         'img/fromthestart.png', 2),
 ('c3', 'Dramamine',      'Flawed Mangoes', 'img/dramamine.png',    3),
 ('c4', 'Moon',           'Siggerr',        'img/moon.png',         4);

INSERT IGNORE INTO formas_arte (nombre, descripcion, orden) VALUES
 ('Pintura',    'Expresar sentimientos mediante colores y formas.', 1),
 ('Escritura',  'Transmitir pensamientos mediante poemas, diarios o relatos.', 2),
 ('Musica',     'Expresar emociones a traves de sonidos o melodias.', 3),
 ('Fotografia', 'Capturar momentos y transmitir sensaciones.', 4),
 ('Danza',      'Expresar emociones mediante movimientos.', 5),
 ('Escultura',  'Representar ideas y sentimientos con formas.', 6);

INSERT IGNORE INTO objetivos (codigo, texto, orden) VALUES
 ('o1', 'Meditar: dedica 5 minutos al dia a respirar tranquilamente y concentrarte en el presente.', 1),
 ('o2', 'Desahogarte: escribi o habla sobre lo que sentis, sin juzgarte ni guardarte las cosas.', 2),
 ('o3', 'Reflexionar: antes de dormir, pensa en como estuvo tu dia y que emociones experimentaste.', 3);
