CREATE TABLE users (
    id                 INTEGER PRIMARY KEY AUTOINCREMENT,
    email              TEXT NOT NULL UNIQUE,
    username           TEXT NOT NULL UNIQUE,
    hashed_password    TEXT NOT NULL,
    profile_picture    TEXT,
    role               TEXT NOT NULL DEFAULT 'user',
    is_verified        BOOLEAN NOT NULL DEFAULT 0,
    reset_token        TEXT,
    reset_token_expiry INTEGER -- unix seconds
);

CREATE TABLE songs (
    id               INTEGER PRIMARY KEY AUTOINCREMENT,
    title            TEXT NOT NULL,
    artist           TEXT NOT NULL,
    album            TEXT,
    duration         INTEGER NOT NULL DEFAULT 0,
    file_path        TEXT NOT NULL,
    cover_image_path TEXT,
    owner_id         INTEGER REFERENCES users(id)
);
CREATE INDEX songs_artist ON songs(artist);

CREATE TABLE playlists (
    id       INTEGER PRIMARY KEY AUTOINCREMENT,
    name     TEXT NOT NULL,
    owner_id INTEGER NOT NULL REFERENCES users(id)
);
CREATE INDEX playlists_owner ON playlists(owner_id);

CREATE TABLE playlist_songs (
    playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
    song_id     INTEGER NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
    position    INTEGER PRIMARY KEY AUTOINCREMENT,
    UNIQUE (playlist_id, song_id)
);
