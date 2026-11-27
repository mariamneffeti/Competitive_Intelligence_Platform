-- Public synthetic pipeline schema. Apply once to the application database.
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE SCHEMA IF NOT EXISTS intel;

CREATE TABLE IF NOT EXISTS intel.signals (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  content_hash   char(64) NOT NULL UNIQUE,
  company        text NOT NULL,
  title          text NOT NULL,
  published_at   timestamptz NOT NULL,
  normalized_text text NOT NULL,
  first_seen_at  timestamptz NOT NULL DEFAULT now(),
  last_seen_at   timestamptz NOT NULL DEFAULT now()
);

-- Keep each observed source attached to the deduplicated signal.
CREATE TABLE IF NOT EXISTS intel.signal_sources (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  signal_id      uuid NOT NULL REFERENCES intel.signals(id) ON DELETE CASCADE,
  source_url     text NOT NULL,
  evidence_text  text NOT NULL,
  evidence_sha256 char(64) NOT NULL,
  first_seen_at  timestamptz NOT NULL DEFAULT now(),
  last_seen_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (signal_id, source_url)
);

-- A run represents one route decision policy. Exact replays reuse result_json.
-- A different threshold or pipeline_version gets a separate run.
CREATE TABLE IF NOT EXISTS intel.analysis_runs (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  signal_id         uuid NOT NULL REFERENCES intel.signals(id) ON DELETE CASCADE,
  confidence_threshold numeric(4,3) NOT NULL CHECK (confidence_threshold BETWEEN 0.50 AND 0.99),
  pipeline_version  text NOT NULL,
  status            text NOT NULL DEFAULT 'pending'
                    CHECK (status IN ('pending','processing','complete','failed')),
  tier1_json        jsonb,
  tier2_json        jsonb,
  result_json       jsonb,
  attempts          integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  lease_until       timestamptz,
  last_error        text,
  created_at        timestamptz NOT NULL DEFAULT now(),
  updated_at        timestamptz NOT NULL DEFAULT now(),
  completed_at      timestamptz,
  UNIQUE (signal_id, confidence_threshold, pipeline_version),
  CHECK (status <> 'complete' OR result_json IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS analysis_runs_status_lease_idx
  ON intel.analysis_runs (status, lease_until)
  WHERE status IN ('pending','processing','failed');

CREATE INDEX IF NOT EXISTS signal_sources_signal_idx
  ON intel.signal_sources (signal_id, last_seen_at DESC);
