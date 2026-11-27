-- Store one assessment record per signal and pipeline version.
-- Stop/deactivate the n8n workflow while applying this migration.
-- If older runs exist for multiple thresholds, keep the newest route row and
-- merge the best available model assessments into it before dropping duplicates.
WITH ranked AS (
  SELECT id, signal_id, pipeline_version,
         row_number() OVER (
           PARTITION BY signal_id, pipeline_version
           ORDER BY (tier1_json IS NOT NULL) DESC,
                    (tier2_json IS NOT NULL) DESC,
                    (status = 'complete') DESC,
                    updated_at DESC,
                    created_at DESC
         ) AS rn
  FROM intel.analysis_runs
), keepers AS (
  SELECT id, signal_id, pipeline_version
  FROM ranked WHERE rn = 1
), artifacts AS (
  SELECT signal_id, pipeline_version,
         (array_agg(tier1_json ORDER BY (tier1_json IS NOT NULL) DESC, updated_at DESC)
           FILTER (WHERE tier1_json IS NOT NULL))[1] AS tier1_json,
         (array_agg(tier2_json ORDER BY (tier2_json IS NOT NULL) DESC, updated_at DESC)
           FILTER (WHERE tier2_json IS NOT NULL))[1] AS tier2_json
  FROM intel.analysis_runs
  GROUP BY signal_id, pipeline_version
)
UPDATE intel.analysis_runs AS target
SET tier1_json = COALESCE(target.tier1_json, artifacts.tier1_json),
    tier2_json = COALESCE(target.tier2_json, artifacts.tier2_json)
FROM keepers
JOIN artifacts USING (signal_id, pipeline_version)
WHERE target.id = keepers.id;

WITH ranked AS (
  SELECT id,
         row_number() OVER (
           PARTITION BY signal_id, pipeline_version
           ORDER BY (tier1_json IS NOT NULL) DESC,
                    (tier2_json IS NOT NULL) DESC,
                    (status = 'complete') DESC,
                    updated_at DESC,
                    created_at DESC
         ) AS rn
  FROM intel.analysis_runs
)
DELETE FROM intel.analysis_runs AS target
USING ranked
WHERE target.id = ranked.id AND ranked.rn > 1;

DO $$
DECLARE c record;
BEGIN
  FOR c IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'intel.analysis_runs'::regclass
      AND contype = 'u'
      AND pg_get_constraintdef(oid) = 'UNIQUE (signal_id, confidence_threshold, pipeline_version)'
  LOOP
    EXECUTE format('ALTER TABLE intel.analysis_runs DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS analysis_runs_signal_pipeline_uidx
  ON intel.analysis_runs (signal_id, pipeline_version);

COMMENT ON COLUMN intel.analysis_runs.confidence_threshold IS
  'Threshold for the most recently computed route; model assessments are reused across threshold changes.';
