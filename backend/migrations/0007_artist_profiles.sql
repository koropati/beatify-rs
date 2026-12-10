-- Profil artis (diisi admin): foto, backdrop, deskripsi singkat.
-- Kunci = nama artis (di-trim) seperti di songs.artist; tanpa profil, foto = cover lagu.
CREATE TABLE artist_profiles (
    name          TEXT PRIMARY KEY,
    photo_path    TEXT,
    backdrop_path TEXT,
    description   TEXT
);
