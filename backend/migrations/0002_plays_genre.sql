-- Genre lagu (opsional) dan riwayat putar per user untuk statistik & rekomendasi beranda.
ALTER TABLE songs ADD COLUMN genre TEXT;

CREATE TABLE plays (
    id        BIGSERIAL PRIMARY KEY,
    user_id   BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    song_id   BIGINT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    played_at BIGINT NOT NULL -- unix seconds
);
CREATE INDEX plays_user ON plays(user_id, played_at DESC);
CREATE INDEX plays_song ON plays(song_id, played_at);
