-- Personalisasi AI per user: status analisis terakhir, rekomendasi, dan mix pribadi.
CREATE TABLE user_ai (
    user_id     BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    state       TEXT NOT NULL,            -- running, done, error
    message     TEXT,
    started_at  BIGINT NOT NULL,          -- unix detik, percobaan terakhir
    analyzed_at BIGINT,                   -- unix detik, terakhir berhasil
    recommended BIGINT[] NOT NULL DEFAULT '{}'
);

CREATE TABLE user_ai_mixes (
    id       BIGSERIAL PRIMARY KEY,
    user_id  BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name     TEXT NOT NULL,
    song_ids BIGINT[] NOT NULL,
    UNIQUE (user_id, name)
);
