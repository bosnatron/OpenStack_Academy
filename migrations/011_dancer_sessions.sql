-- Dancer2::Session::DBIC storage; authorization is separately checked in the registry.
CREATE TABLE academy_dancer_sessions (
    sessions_id TEXT PRIMARY KEY,
    session_data TEXT NOT NULL
);
