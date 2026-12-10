-- Buku PDF yang dibagikan ke publik (galeri pribadi tetap lokal di perangkat).
CREATE TABLE books (
    id        BIGSERIAL PRIMARY KEY,
    title     TEXT NOT NULL,
    file_path TEXT NOT NULL,
    owner_id  BIGINT NOT NULL REFERENCES users(id)
);
