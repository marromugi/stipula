/** Each entry runs once, in order, and is never edited after it has shipped: a change to what is stored is a new entry. */
export const MIGRATIONS = [
  `
  CREATE TABLE projects (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    lastNumber INTEGER NOT NULL DEFAULT 0
  ) STRICT;
  CREATE TABLE tasks (
    id TEXT PRIMARY KEY,
    project TEXT NOT NULL REFERENCES projects,
    parent TEXT REFERENCES tasks,
    title TEXT NOT NULL,
    words TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    state TEXT NOT NULL CHECK (state IN ('proposed', 'ready', 'done', 'dropped'))
  ) STRICT;
  CREATE TABLE sessions (
    id TEXT PRIMARY KEY,
    place TEXT NOT NULL,
    url TEXT,
    lastSeen INTEGER NOT NULL
  ) STRICT;
  CREATE TABLE claims (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    task TEXT NOT NULL REFERENCES tasks,
    session TEXT NOT NULL REFERENCES sessions,
    branch TEXT,
    touches TEXT NOT NULL,
    readTo INTEGER NOT NULL DEFAULT 0,
    endedAt INTEGER
  ) STRICT;
  CREATE UNIQUE INDEX oneHolder ON claims (task) WHERE endedAt IS NULL;
  CREATE TABLE waits (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    task TEXT NOT NULL REFERENCES tasks,
    onTask TEXT REFERENCES tasks,
    until INTEGER,
    why TEXT NOT NULL,
    writer TEXT NOT NULL,
    CHECK ((onTask IS NULL) <> (until IS NULL))
  ) STRICT;
  CREATE INDEX waitsOnTask ON waits (onTask);
  CREATE TABLE decisions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    task TEXT NOT NULL REFERENCES tasks,
    what TEXT NOT NULL,
    why TEXT NOT NULL,
    source TEXT NOT NULL CHECK (source IN ('developer', 'heard', 'session')),
    quote TEXT CHECK ((source = 'heard') = (quote IS NOT NULL)),
    replaces INTEGER UNIQUE REFERENCES decisions
  ) STRICT;
  CREATE TABLE questions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    task TEXT NOT NULL REFERENCES tasks,
    words TEXT NOT NULL,
    options TEXT NOT NULL,
    recommended INTEGER,
    kind TEXT NOT NULL CHECK (kind IN ('direction', 'approval')),
    decision INTEGER REFERENCES decisions
  ) STRICT;
  CREATE TABLE asking (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    domain TEXT,
    host TEXT NOT NULL,
    code TEXT NOT NULL,
    askedAt INTEGER NOT NULL,
    state TEXT NOT NULL DEFAULT 'waiting' CHECK (state IN ('waiting', 'allowed', 'refused'))
  ) STRICT;
  CREATE TABLE connections (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    domain TEXT,
    host TEXT NOT NULL,
    allowedAt INTEGER NOT NULL,
    lastUsed INTEGER NOT NULL
  ) STRICT;
  CREATE TABLE events (
    seq INTEGER PRIMARY KEY AUTOINCREMENT,
    at INTEGER NOT NULL,
    writer TEXT NOT NULL,
    kind TEXT NOT NULL,
    task TEXT REFERENCES tasks,
    detail TEXT NOT NULL
  ) STRICT;
  CREATE INDEX eventsOfTask ON events (task, seq);
  `,
  `
  ALTER TABLE projects ADD COLUMN icon TEXT;
  ALTER TABLE projects ADD COLUMN color TEXT;
  ALTER TABLE tasks ADD COLUMN kind TEXT;
  `,
  `
  ALTER TABLE claims ADD COLUMN branchUrl TEXT;
  `,
  `
  ALTER TABLE decisions ADD COLUMN allows INTEGER NOT NULL DEFAULT 0;
  ALTER TABLE questions ADD COLUMN permits INTEGER;
  `,
  `
  ALTER TABLE decisions ADD COLUMN proposal TEXT;
  `,
];
