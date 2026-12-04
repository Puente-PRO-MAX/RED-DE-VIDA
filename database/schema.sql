//esquema del SQLite para la base de datos de la aplicación RED DE VIDA
CREATE TABLE IF NOT EXISTS checkins (
    day TEXT PRIMARY KEY NOT NULL,
    mood TEXT NOT NULL CHECK (mood IN ('agotado', 'bajon', 'neutral', 'bien', 'feliz', 'ansioso')),
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS profile (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    avatar TEXT NOT NULL DEFAULT '',
    name TEXT NOT NULL DEFAULT '',
    description TEXT NOT NULL DEFAULT '',
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS meditation_steps (
    step_id TEXT PRIMARY KEY NOT NULL CHECK (step_id IN ('o1', 'o2', 'o3')),
    completed INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1)),
    updated_at TEXT NOT NULL
);
