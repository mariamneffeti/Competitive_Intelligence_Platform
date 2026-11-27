# Competitive Intelligence Pipeline

## Scope and client-work boundary

The architecture described in the original freelance case study was developed for a client engagement. Client-specific implementation details, data, credentials, and private workflow exports are not included here.

This repository is a separate public example inspired by that work. Its workflows and scripts are independently maintained, simplified implementations that use synthetic signals. They are not the client's production system, and the public example does not claim that the complete architecture shown in the diagrams is deployed or production-ready. The diagrams describe the broader case-study architecture; the sections below identify what this repository actually implements.

## What is implemented

- `scripts/run_demo.py` reads the synthetic dataset, normalizes required fields, computes SHA-256 content and evidence hashes, drops duplicate content, applies a deterministic mock classifier, and writes a JSON report.
- `workflows/signal-analysis.json` is an importable no-cost mock workflow.
- `workflows/signal-cascade-gemini-claude.json` is the live Gemini → confidence gate → conditional Claude workflow. It uses PostgreSQL for durable signal deduplication and completed-result reuse.
- The live cascade records request latency, provider-reported input/output tokens, and a per-call estimated USD cost in its result JSON. Its public-list rate card is versioned in the workflow and should be updated when provider prices change.
- `scripts/benchmark_live.py` is an optional benchmark tool for comparing Claude on every unique sample with Gemini followed by Claude below a confidence threshold. It can write API usage, latency, estimated costs, and exact-category accuracy to `output/live_benchmark.json` when run with API credentials.
- `database/001_signal_pipeline.sql` creates the signal, source-evidence, and analysis-run tables used by the live workflow.
- `data/sample_signals.json` has 12 fictional market signals, including launches, funding, partnership, ambiguity, and a duplicate. The input contract is in `schemas/signal.schema.json`.
- `index.html` and its assets retain the separate portfolio presentation demo.

The Python runner and mock workflow make no paid model calls. The mock classifier's confidence is a deterministic fixture value, not an LLM measurement. The live cascade requires model credentials and a PostgreSQL instance. Its webhook has no authentication configured in the export and is for local/private use only; do not expose it directly to the public internet. The previous root-level `the workflow.json` is a design artifact; use the named workflow exports under `workflows/`.

## Technical choices: what this example does

| Step | Public example choice | Reason and current limit |
| --- | --- | --- |
| Intake | A caller POSTs one JSON signal to an n8n webhook; the local mock workflow and Python runner also accept fixture data. | This keeps the example easy to trigger. There are no RSS/API feed connectors or scheduled source collection. |
| Validation and normalization | Require the signal fields in `schemas/signal.schema.json`; trim fields and normalize line endings. | The public contract is intentionally small. The live workflow and Python runner now use the same field order and whitespace normalization when creating the hash. |
| Exact duplicate detection | SHA-256 over normalized company, title, and content. | This suppresses exact normalized repeats. It does not identify semantically similar articles that use different wording. The SHA-256 of evidence text is an integrity check, not proof of source authenticity. |
| Durable state and replay | PostgreSQL stores signals, source evidence text, run status, Tier 1/Tier 2 JSON, and completed results. A run is keyed by signal, threshold, and pipeline version. | PostgreSQL is appropriate for this small runnable example. Evidence is stored in database rows; there is no MinIO/S3 integration. A new threshold or pipeline version can invoke models again. |
| Model routing | Gemini produces structured Tier 1 output. The confidence threshold routes low-confidence signals to Claude; high-confidence signals skip Tier 2. | This demonstrates conditional routing. Model confidence is not calibrated by this example, so the threshold is a configurable demonstration value, not a production quality guarantee. |
| Retry and recovery | n8n retries provider HTTP failures; persisted Tier 1 results can be reused on a retry after later-stage failure. PostgreSQL run state and a lease suppress concurrent duplicate runs. | Provider calls and database writes are not one atomic transaction. There is no global error workflow, operator alert, queue-worker deployment, or full recovery path for database outages. |
| Cost and latency visibility | Return provider-reported token counts, per-request latency, and estimated model cost using a versioned public-list rate card. | Estimates exclude account discounts, free credits, and billing adjustments. A retry may incur provider cost that the final response's usage field does not show. Reconcile against provider billing. |
| Optional benchmark tool | `scripts/benchmark_live.py` can compare Claude on every unique signal with Gemini-first conditional escalation on the same synthetic signals. | It makes paid direct API calls when run and writes a local result report. The repository does not publish benchmark results or claim a measured cost reduction. Labels and exact-category accuracy are synthetic and manually assigned. |
| Public access and operations | No webhook authentication, queue mode, scheduled intake, retention policy, backup/restore plan, or public deployment configuration is included. | Keep the webhook private/local. Before hosting, add server-side access control and rate limits, protect model spending, and define operations appropriate to the deployment. These are out of scope for this runnable example. |

These choices intentionally keep the public example small enough to inspect and run. They should not be read as a recommendation to expose the workflow or as a complete production design.

## Run the local example

Requires Python 3. No third-party Python packages or API keys are needed.

```powershell
python scripts/run_demo.py
```

The generated report is `output/demo_report.json` and is not committed. It contains each unique signal, its content hash, source evidence and evidence digest, mock analysis, and a list of duplicates. Re-running the script recreates the same report.

## Run the n8n workflow

1. Run a local n8n instance and configure its Code node to allow the Node.js built-in `crypto` module (`NODE_FUNCTION_ALLOW_BUILTIN=crypto`), then restart n8n.
2. In n8n, choose **Import from File** and select `workflows/signal-analysis.json`.
3. For local use, activate the workflow and use its production webhook URL only from your local machine or private network. The export has no webhook authentication configured.
4. POST one object from `data/sample_signals.json` to that URL with `Content-Type: application/json`.

The mock workflow returns normalized signal data, SHA-256 hashes, evidence, and its deterministic classification as JSON. Its unauthenticated webhook is intended for local/private use only. Keep n8n bound to localhost or behind an access-controlled server-side proxy; do not publish the raw webhook URL.

## Run the Gemini and Claude cascade

1. Apply [`database/001_signal_pipeline.sql`](database/001_signal_pipeline.sql) to the application database. Run the migration as a role allowed to create the `pgcrypto` extension, then grant the n8n database role access to the `intel` schema and tables.
2. Import [`workflows/signal-cascade-gemini-claude.json`](workflows/signal-cascade-gemini-claude.json) into n8n.
3. Select a PostgreSQL credential on each Postgres node. Configure Header Auth credentials for Gemini (`x-goog-api-key`) and Anthropic (`x-api-key`); the workflow supplies Anthropic's version header.
4. Allow the Code node's `crypto` built-in (`NODE_FUNCTION_ALLOW_BUILTIN=crypto`) and restart n8n.
5. Activate the workflow and POST a signal from the dataset to its webhook from a local/private client. The live cascade webhook is also unauthenticated; do not expose it directly to the internet. Include an optional `threshold` from `0.50` to `0.99`.

The database uniquely identifies normalized signal content. Source observations are retained separately. Tier 1 and Tier 2 results are stored with a pipeline version; a retry with the same signal, threshold, and version returns the completed result. If Claude fails after Gemini succeeds, the stored Tier 1 result lets a retry skip Gemini. Different thresholds have separate run rows and currently repeat model calls; the cache is for exact replays, not cross-threshold reuse. A lease prevents concurrent requests from launching the same run; a failed or abandoned lease can be reclaimed. This is durable result reuse in PostgreSQL, not a separate Redis cache.

### Cost observability and optional benchmark tool

Each live model result includes `latency_ms`, token counts, `estimated_cost_usd`, and `pricing_version`. Latency is measured around that provider request, including any n8n HTTP retries. The estimated cost uses public standard API rates and provider-reported token usage; it is not the provider invoice and does not account for negotiated discounts, free-tier credits, or billing adjustments. Update the embedded rate card in the workflow and benchmark script together when rates change.

The benchmark is included as an optional reproducibility tool; it is not a published result or a claim about savings. If you choose to run it, it makes paid API calls on the unique signals in the fixed sample dataset. Set `GEMINI_API_KEY` and `ANTHROPIC_API_KEY`, then run:

```powershell
$env:CONFIDENCE_THRESHOLD = "0.80"
python scripts/benchmark_live.py
```

The script calls both providers directly, runs Claude for every signal in the baseline, and escalates in the cascade only when Gemini confidence is below the threshold. It writes a local report to `output/live_benchmark.json`. Its gold categories are manually assigned synthetic labels and its accuracy metric is exact category accuracy. The repository contains no measured benchmark result and makes no measured cost-reduction claim.

## Client freelance case study

The case study documents architecture and engineering work from a freelance engagement performed for a client. It describes an event-driven design involving n8n, PostgreSQL, Redis, MinIO, Gemini Flash, and Claude. Client-specific source data, credentials, configurations, and private workflow exports remain excluded. The public workflows here are separate examples and should not be presented as the client's exact implementation. The browser page's hosted demo endpoint is a separate presentation integration; use the local script and workflow above to reproduce the public example.

## Roadmap

The synthetic mock runner, live cascade observability, and an optional live benchmark tool are included as example code. PostgreSQL persistence covers signals, source evidence text, and analyses. MinIO evidence objects and measured benchmark results are not included. This repository does not include the production operations shown in the broader case study. Any cost comparison must count both tiers and use a fixed dataset.

## Design notes

- [Architecture](docs/architecture.md)
- [Technical decisions](docs/technical-decisions.md)
- [Implementation plan](docs/implementation-plan.md)
- [Portfolio case study page](index.html)
