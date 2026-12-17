-- Agent access: single values that can expire, and the fields of hashes.
CREATE TABLE entries (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  -- Milliseconds since 1970; NULL never expires.
  expires_at INTEGER
) WITHOUT ROWID;

CREATE INDEX entries_by_expiry ON entries (expires_at) WHERE expires_at IS NOT NULL;

CREATE TABLE hash_fields (
  key TEXT NOT NULL,
  field TEXT NOT NULL,
  value TEXT NOT NULL,
  PRIMARY KEY (key, field)
) WITHOUT ROWID;
