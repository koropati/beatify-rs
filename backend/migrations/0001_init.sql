CREATE TABLE users (
    id                 BIGSERIAL PRIMARY KEY,
    email              TEXT NOT NULL UNIQUE,
    username           TEXT NOT NULL UNIQUE,
    hashed_password    TEXT NOT NULL,
    profile_picture    TEXT,
    role               TEXT NOT NULL DEFAULT 'user',
    is_verified        BOOLEAN NOT NULL DEFAULT FALSE,
    reset_token        TEXT,
    reset_token_expiry BIGINT -- unix seconds
);

CREATE TABLE songs (
    id               BIGSERIAL PRIMARY KEY,
    title            TEXT NOT NULL,
    artist           TEXT NOT NULL,
    album            TEXT,
    duration         BIGINT NOT NULL DEFAULT 0,
    file_path        TEXT NOT NULL,
    cover_image_path TEXT,
    owner_id         BIGINT REFERENCES users(id)
);
CREATE INDEX songs_artist ON songs(artist);

CREATE TABLE playlists (
    id       BIGSERIAL PRIMARY KEY,
    name     TEXT NOT NULL,
    owner_id BIGINT NOT NULL REFERENCES users(id)
);
CREATE INDEX playlists_owner ON playlists(owner_id);

CREATE TABLE playlist_songs (
    playlist_id BIGINT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
    song_id     BIGINT NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    position    BIGSERIAL, -- urutan lagu ditambahkan
    PRIMARY KEY (playlist_id, song_id)
);
CREATE INDEX playlist_songs_song ON playlist_songs(song_id);
