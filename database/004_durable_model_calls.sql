-- Durable call ledger for Gemini, Claude, and Gemini Embedding requests.
-- A completed raw response can be replayed into parsing/persistence without a second API call.
CREATE TABLE IF NOT EXISTS intel.model_calls (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  signal_id           uuid NOT NULL REFERENCES intel.signals(id) ON DELETE CASCADE,
  pipeline_version    text NOT NULL,
  call_key            text NOT NULL CHECK (call_key IN ('embedding','tier1','tier2')),
  model               text NOT NULL,
  status              text NOT NULL DEFAULT 'pending'
                      CHECK (status IN ('pending','in_progress','complete','uncertain')),
  response_json       jsonb,
  attempts            integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  lease_until         timestamptz,
  request_started_at  timestamptz,
  response_received_at timestamptz,
  last_error          text,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now(),
  UNIQUE (signal_id, pipeline_version, call_key),
  CHECK (status <> 'complete' OR response_json IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS model_calls_status_lease_idx
  ON intel.model_calls (status, lease_until)
  WHERE status IN ('pending','in_progress','uncertain');

COMMENT ON TABLE intel.model_calls IS
  'Durable provider-call ledger. Expired in-progress calls become uncertain and are not retried automatically.';
