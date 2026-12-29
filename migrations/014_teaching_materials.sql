-- No instructional content is provisioned by this migration.
CREATE TABLE academy_teaching_materials (
    id INTEGER PRIMARY KEY,
    lesson_id INTEGER NOT NULL REFERENCES academy_lessons(id),
    kind TEXT NOT NULL CHECK(kind IN ('teaching','solution')),
    title_bs TEXT NOT NULL, title_en TEXT NOT NULL,
    body_bs TEXT NOT NULL, body_en TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','published','withdrawn')),
    revision INTEGER NOT NULL DEFAULT 1 CHECK(revision > 0)
);
CREATE TABLE academy_material_audit (
    id INTEGER PRIMARY KEY,
    actor_id INTEGER NOT NULL REFERENCES academy_accounts(id),
    material_id INTEGER NOT NULL REFERENCES academy_teaching_materials(id),
    action TEXT NOT NULL CHECK(action IN ('create','update','publish','withdraw')),
    revision INTEGER NOT NULL,
    occurred_at INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER))
);
