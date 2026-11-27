# Competitive Intelligence Pipeline

This repository contains the original portfolio case study and a small, reproducible public implementation using synthetic signals. The diagrams describe a proposed larger architecture; they are not evidence that a production n8n, PostgreSQL, MinIO, Gemini, or Claude system is running.

## What is implemented

- `scripts/run_demo.py` reads the synthetic dataset, normalizes required fields, computes SHA-256 content and evidence hashes, drops duplicate content, applies a deterministic mock classifier, and writes a JSON report.
- `workflows/signal-analysis.json` is an importable no-cost mock workflow.
- `workflows/signal-cascade-gemini-claude.json` is the live Gemini → confidence gate → conditional Claude workflow. It uses PostgreSQL for durable signal deduplication and completed-result reuse.
- The live cascade records request latency, provider-reported input/output tokens, and a per-call estimated USD cost in its result JSON. Its public-list rate card is versioned in the workflow and should be updated when provider prices change.
- `scripts/benchmark_live.py` measures Claude on every unique sample versus Gemini followed by Claude below a confidence threshold. It writes measured API usage, latency, estimated costs, and exact-category accuracy to `output/live_benchmark.json`.
- `database/001_signal_pipeline.sql` creates the signal, source-evidence, and analysis-run tables used by the live workflow.
- `data/sample_signals.json` has 12 fictional market signals, including launches, funding, partnership, ambiguity, and a duplicate. The input contract is in `schemas/signal.schema.json`.
- `index.html` and its assets retain the separate portfolio presentation demo.

The Python runner and mock workflow make no paid model calls. The mock classifier's confidence is a deterministic fixture value, not an LLM measurement. The live cascade requires model credentials and a PostgreSQL instance. The previous root-level `the workflow.json` is a design artifact; use the named workflow exports under `workflows/`.

## Run the local example

Requires Python 3. No third-party Python packages or API keys are needed.

```powershell
python scripts/run_demo.py
```

The generated report is `output/demo_report.json` and is not committed. It contains each unique signal, its content hash, source evidence and evidence digest, mock analysis, and a list of duplicates. Re-running the script recreates the same report.

## Run the n8n workflow

1. Run a local n8n instance and configure its Code node to allow the Node.js built-in `crypto` module (`NODE_FUNCTION_ALLOW_BUILTIN=crypto`), then restart n8n.
2. In n8n, choose **Import from File** and select `workflows/signal-analysis.json`.
3. Activate the workflow and copy its production webhook URL. It accepts a single signal object matching `schemas/signal.schema.json`.
4. POST one object from `data/sample_signals.json` to that URL with `Content-Type: application/json`.

The mock workflow returns normalized signal data, SHA-256 hashes, evidence, and its deterministic classification as JSON. The unauthenticated webhook is intended for local use only.

## Run the Gemini and Claude cascade

1. Apply [`database/001_signal_pipeline.sql`](database/001_signal_pipeline.sql) to the application database. Run the migration as a role allowed to create the `pgcrypto` extension, then grant the n8n database role access to the `intel` schema and tables.
2. Import [`workflows/signal-cascade-gemini-claude.json`](workflows/signal-cascade-gemini-claude.json) into n8n.
3. Select a PostgreSQL credential on each Postgres node. Configure Header Auth credentials for Gemini (`x-goog-api-key`) and Anthropic (`x-api-key`); the workflow supplies Anthropic's version header.
4. Allow the Code node's `crypto` built-in (`NODE_FUNCTION_ALLOW_BUILTIN=crypto`) and restart n8n.
5. Activate the workflow and POST a signal from the dataset to its webhook. Include an optional `threshold` from `0.50` to `0.99`.

The database uniquely identifies normalized signal content. Source observations are retained separately. Tier 1 and Tier 2 results are stored with a pipeline version; a retry with the same signal, threshold, and version returns the completed result. If Claude fails after Gemini succeeds, the stored Tier 1 result lets a retry skip Gemini. Different thresholds have separate run rows and currently repeat model calls; the cache is for exact replays, not cross-threshold reuse. A lease prevents concurrent requests from launching the same run; a failed or abandoned lease can be reclaimed. This is durable result reuse in PostgreSQL, not a separate Redis cache.

### Cost and benchmark measurement

Each live model result includes `latency_ms`, token counts, `estimated_cost_usd`, and `pricing_version`. Latency is measured around that provider request, including any n8n HTTP retries. The estimated cost uses public standard API rates and provider-reported token usage; it is not the provider invoice and does not account for negotiated discounts, free-tier credits, or billing adjustments. Update the embedded rate card in the workflow and benchmark script together when rates change.

To run a paid benchmark on the unique signals in the fixed sample dataset, set `GEMINI_API_KEY` and `ANTHROPIC_API_KEY`, then run:

```powershell
$env:CONFIDENCE_THRESHOLD = "0.80"
python scripts/benchmark_live.py
```

The script calls both providers directly, runs Claude for every signal in the baseline, and escalates in the cascade only when Gemini confidence is below the threshold. It writes the run-specific report to `output/live_benchmark.json`. Its gold categories are manually assigned synthetic labels and its accuracy metric is exact category accuracy. No measured benchmark result is committed until the script is run with live credentials; do not treat the cost-reduction percentage as evidence until then.

## Portfolio case study

The original case study describes an event-driven architecture with n8n, PostgreSQL, Redis, MinIO, Gemini Flash, and Claude. Its diagrams and design notes remain useful architectural material, but client-specific configuration, source data, credentials, and production workflow exports are not part of this public implementation. The browser page's hosted demo endpoint is a separate presentation integration; use the local script and workflow above to reproduce the committed implementation.

## Roadmap

The mock runner, live cascade observability, and a live benchmark runner are implemented. PostgreSQL persistence is included for signals, source evidence, and analyses. MinIO evidence objects and measured benchmark results are not included. Any cost comparison must count both tiers and use a fixed dataset.

## Design notes

- [Architecture](docs/architecture.md)
- [Technical decisions](docs/technical-decisions.md)
- [Implementation plan](docs/implementation-plan.md)
- [Portfolio case study page](index.html)
