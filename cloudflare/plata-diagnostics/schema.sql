CREATE TABLE IF NOT EXISTS diagnostic_reports (
    id TEXT PRIMARY KEY,
    created_at TEXT NOT NULL,
    platform TEXT NOT NULL,
    app_version TEXT NOT NULL,
    build_number TEXT NOT NULL,
    device_model TEXT NOT NULL,
    os_version TEXT NOT NULL,
    gpu_name TEXT NOT NULL,
    trigger_kind TEXT NOT NULL,
    warnings_count INTEGER NOT NULL DEFAULT 0,
    errors_count INTEGER NOT NULL DEFAULT 0,
    user_note TEXT NOT NULL DEFAULT '',
    report_text TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_diagnostic_reports_created_at
    ON diagnostic_reports (created_at DESC);
