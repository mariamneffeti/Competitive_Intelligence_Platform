-- Optional semantic near-duplicate detection for the public cascade workflow.
-- Requires PostgreSQL with pgvector installed and permission to create its extension.
CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE IF NOT EXISTS intel.signal_embeddings (
  signal_id       uuid PRIMARY KEY REFERENCES intel.signals(id) ON DELETE CASCADE,
  embedding       vector(768) NOT NULL,
  model           text NOT NULL,
  dimensions      integer NOT NULL CHECK (dimensions = 768),
  stored_at       timestamptz NOT NULL DEFAULT now()
);

-- HNSW supports cosine distance. At small data sizes PostgreSQL may choose an
-- exact scan; the index becomes useful as the signal collection grows.
CREATE INDEX IF NOT EXISTS signal_embeddings_cosine_idx
  ON intel.signal_embeddings USING hnsw (embedding vector_cosine_ops);

-- Candidate pairs are retained for auditing/review; they do not suppress analysis.
CREATE TABLE IF NOT EXISTS intel.signal_duplicate_candidates (
  signal_id           uuid NOT NULL REFERENCES intel.signals(id) ON DELETE CASCADE,
  candidate_signal_id uuid NOT NULL REFERENCES intel.signals(id) ON DELETE CASCADE,
  similarity          numeric(5,4) NOT NULL CHECK (similarity BETWEEN -1 AND 1),
  embedding_model     text NOT NULL,
  threshold           numeric(5,4) NOT NULL CHECK (threshold BETWEEN -1 AND 1),
  first_seen_at       timestamptz NOT NULL DEFAULT now(),
  last_seen_at        timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (signal_id, candidate_signal_id),
  CHECK (signal_id <> candidate_signal_id)
);

CREATE INDEX IF NOT EXISTS signal_duplicate_candidates_signal_idx
  ON intel.signal_duplicate_candidates (signal_id, similarity DESC);
