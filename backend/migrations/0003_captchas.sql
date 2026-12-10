-- Captcha login: jawaban sekali pakai dengan masa berlaku.
CREATE TABLE captchas (
    id         TEXT PRIMARY KEY,
    answer     TEXT NOT NULL,
    expires_at BIGINT NOT NULL -- unix seconds
);
