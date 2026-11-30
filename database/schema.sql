CREATE TABLE IF NOT EXISTS checkins (
    day TEXT PRIMARY KEY NOT NULL,
    mood TEXT NOT NULL CHECK (mood IN ('agotado', 'bajon', 'neutral', 'bien', 'feliz')),
    updated_at TEXT NOT NULL
);
