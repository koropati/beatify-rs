-- Mix hasil analisis AI (berlaku untuk semua user; urutannya di beranda dipersonalisasi).
-- Genre lagu boleh lebih dari satu: disimpan dipisah koma di songs.genre ("Indie, Pop").
CREATE TABLE ai_mixes (
    id       BIGSERIAL PRIMARY KEY,
    name     TEXT NOT NULL UNIQUE,
    song_ids BIGINT[] NOT NULL
);
