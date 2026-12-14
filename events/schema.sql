CREATE TABLE IF NOT EXISTS events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  received TEXT NOT NULL,
  at TEXT NOT NULL,
  install TEXT NOT NULL,
  app TEXT NOT NULL,
  version TEXT NOT NULL,
  os TEXT NOT NULL,
  name TEXT NOT NULL,
  props TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS events_install ON events (install, id);
CREATE INDEX IF NOT EXISTS events_name ON events (name, id);

-- Events accepted per UTC day, for the daily cap.
CREATE TABLE IF NOT EXISTS days (
  day TEXT PRIMARY KEY,
  n INTEGER NOT NULL
);
