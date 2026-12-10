-- Lagu yang disukai user ("Lagu Disukai"); urutan = urutan menyukai.
CREATE TABLE liked_songs (
    user_id  BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    song_id  BIGINT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    position BIGSERIAL,
    PRIMARY KEY (user_id, song_id)
);
CREATE INDEX liked_songs_song ON liked_songs(song_id);
