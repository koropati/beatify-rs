-- Token pribadi untuk klien MCP (satu per user, disimpan sebagai SHA-256).
CREATE TABLE mcp_tokens (
    user_id    BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL UNIQUE,
    created_at BIGINT NOT NULL
);
