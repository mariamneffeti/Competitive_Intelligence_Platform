# Competitive Intelligence Platform

An event-driven n8n pipeline that turns market signals into traceable, cost-aware intelligence using a tiered LLM cascade.

[![n8n](https://img.shields.io/badge/orchestration-n8n-EA4B71)](https://n8n.io/)
[![Live Demo](https://img.shields.io/badge/demo-live-2EA44F)](https://competitive-intelligence-platform.onrender.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

> [!NOTE]
> **Implementation & confidentiality:** This repository combines an architectural case study with a separate, reproducible public implementation using synthetic data. The diagrams describe the larger proposed system; they do not mean that PostgreSQL, MinIO, Gemini, Claude, or a production n8n stack is included or runnable here. Client-specific data, credentials, and configurations are excluded.
---

## Reproducible public implementation

The local implementation validates and normalizes synthetic market signals, computes SHA-256 hashes, suppresses duplicate content, runs a deterministic mock classifier, and writes a JSON report. It makes no paid model calls and does not persist to PostgreSQL or object storage.

- [Synthetic dataset](data/sample_signals.json) (12 signals; one duplicate)
- [Signal input schema](schemas/signal.schema.json)
- [Python runner](scripts/run_demo.py)
- [Importable n8n mock workflow](workflows/signal-analysis.json)
- [Gemini Flash → conditional Claude cascade workflow](workflows/signal-cascade-gemini-claude.json)
- [PostgreSQL base migration](database/001_signal_pipeline.sql)
- [Optional pgvector near-duplicate migration](database/002_signal_similarity.sql)
- [Threshold-independent assessment migration](database/003_threshold_agnostic_assessments.sql)
- [Durable provider-call ledger migration](database/004_durable_model_calls.sql)

Run the no-dependency Python example with Python 3:

```powershell
python scripts/run_demo.py
```

It writes `output/demo_report.json`. To run the n8n workflow, import the workflow JSON, allow the Code node's `crypto` built-in with `NODE_FUNCTION_ALLOW_BUILTIN=crypto`, activate it, and POST one dataset signal to its webhook. The workflow returns the result JSON. Duplicate tracking uses n8n workflow static data and is suitable for demonstration; durable deduplication needs a database constraint. The unauthenticated webhook is for local use only.

For the live cascade workflow, apply `database/001_signal_pipeline.sql`, `database/002_signal_similarity.sql`, and `database/003_threshold_agnostic_assessments.sql`, then `database/004_durable_model_calls.sql` before importing `workflows/signal-cascade-gemini-claude.json`. On an existing deployment, deactivate the workflow while applying migrations 003 and 004. Migration 003 consolidates historical threshold-specific rows, retaining available assessments. Migration 002 requires pgvector to be available on the PostgreSQL server and a role allowed to create the `vector` extension. Grant the n8n Postgres role access to the `intel` schema and tables. Select a PostgreSQL credential on each Postgres node. Create Header Auth credentials for Gemini (`x-goog-api-key`) and Anthropic (`x-api-key`), then select them on the corresponding HTTP Request nodes, including the Gemini embedding node; the workflow sends Anthropic's version header. Allow `crypto` in the n8n Code node with `NODE_FUNCTION_ALLOW_BUILTIN=crypto` and restart n8n.

PostgreSQL enforces unique signal hashes, preserves source observations, stores 768-dimensional Gemini Embedding 2 vectors with pgvector, and tracks model assessments and leases. Analysis results are keyed by signal and pipeline version; the Gemini assessment is reused when the confidence threshold changes, and the route is recomputed from that assessment. If the new threshold requires Claude and a Claude assessment is already stored, that assessment is reused too. A first-time escalation still calls Claude. Completed same-threshold replays return the stored route result without model calls. Migration 004 adds a durable call ledger for embedding, Gemini, and Claude requests: the workflow claims a call before sending it and persists the raw provider response before parsing or writing the assessment. Provider requests are single-attempt; automatic HTTP retries are disabled. Each exact-content signal is embedded once; exact replays reuse the stored vector. For a new signal, the workflow compares its vector with signals seen in the last 90 days, returns and records up to three candidates with cosine similarity >= 0.88, then continues through the normal Gemini/conditional-Claude analysis. The 0.88 cutoff is an initial tuning value, not an evaluated threshold. Embedding requests add API usage and do not yet reduce Gemini or Claude analysis calls: near matches are not automatically discarded, merged, or exempted from analysis. Historical signals created before this migration have no vectors until they are replayed through the workflow, so there is no automatic backfill. Changing the threshold updates the current route snapshot rather than keeping a separate route-history row. Changing the pipeline version creates a separate assessment and can trigger new model calls. Tier 1 is saved before escalation so a retry after a Claude failure can skip Gemini. Model outputs, route results, embeddings, and candidate links are stored in PostgreSQL; there is no separate Redis cache. If embedding generation fails, the workflow continues without similarity candidates. If a provider request fails ambiguously or its in-progress lease expires before the raw response is saved, the call is marked `uncertain`; replay returns HTTP 409 instead of automatically risking another charge. A response already saved in the ledger is reused after later workflow failures. `uncertain` calls require operator review; reset one to `pending` only after deciding that a retry is acceptable (the provider may still have processed or billed the original request). Analysis-run leases continue to expire and can be reclaimed.

### Reviewing an uncertain provider call

Use the `model_call_id` from an HTTP 409 response, or find the row by the signal's content hash:

```sql
SELECT c.id, c.call_key, c.model, c.status, c.attempts,
       c.request_started_at, c.last_error
FROM intel.model_calls AS c
JOIN intel.signals AS s ON s.id = c.signal_id
WHERE s.content_hash = '<content_hash>';
```

If provider records confirm the request was not processed and you accept retrying, reset only that row:

```sql
UPDATE intel.model_calls
SET status = 'pending', lease_until = NULL,
    last_error = 'Operator verified retry is acceptable', updated_at = now()
WHERE id = '<model_call_id>'::uuid AND status = 'uncertain';
```

Then replay the same signal. If you cannot determine whether the provider processed the request, leave it `uncertain`; resetting it may create another charge. A raw response already in PostgreSQL is marked `complete` and is reused automatically.

The previous root `the workflow.json` remains a design artifact; use the workflow under `workflows/` for the runnable mock path. The browser demo below is a separate hosted presentation integration.

---
## Live Interactive Demo

The public demo is a separate synthetic visualization of confidence-based routing. It is not the runnable PostgreSQL-backed workflow described in the Quickstart.

🔗 **[Launch the Live Interactive Demo](https://competitive-intelligence-platform.onrender.com/)**

*The demo uses synthetic signals. Its routing is illustrative and should not be treated as evidence of measured model quality, API cost savings, or backend persistence.*

---

## Broader Target Architecture (Case Study)

The diagram below describes the broader case-study design. It is not the deployed topology of the public workflow. The runnable public subset is: synthetic webhook input → normalization and SHA-256 deduplication → PostgreSQL run state → Gemini assessment → conditional Claude reassessment → PostgreSQL result. The public workflow does not include feed schedulers, Redis queue mode, MinIO, SMTP alerts, or a global error workflow.

```mermaid
flowchart LR
    T[Event trigger / Market signal] --> N[n8n Signal Intake Workflow]
    N --> D[Deduplication & Content Hashing]
    D --> C[Cost-Tiered LLM Cascade<br/>Gemini Flash → Claude on Escalation]
    C --> M[(MinIO S3 Evidence Objects)]
    C --> P[(PostgreSQL<br/>Signals, Analyses, Costs)]
    N -. Failure .-> E[Global Error Workflow]
    C -. Failure .-> E
    M -. Failure .-> E
    P -. Failure .-> E
    E --> S[SMTP Operator Alerts]
```

### Target Design Notes
- The case-study design proposes confidence-based routing, separate evidence storage, and operational alerting.
- These are design goals shown in the diagrams, not all features of the public runnable workflow.
- No benchmark is included yet. The previous approximately 70% API cost-reduction figure is unverified and is not a result of this public implementation.

---

## Architecture & Data Flow Diagrams

| System Topology | Signal Flow |
| :---: | :---: |
| ![Architecture](architecture.png) | ![Signal Flow](signal_flow.png) |

| Database Schema (ERD) | MinIO Object Layout |
| :---: | :---: |
| ![Schema ERD](schema_erd.png) | ![MinIO Layout](minio_layout.png) |

*Full collection of detailed subsystem diagrams available in [`architecture-diagrams/`](architecture-diagrams/).*

---

## Broader Architecture Workflow Responsibilities (Design)

The broader design describes these responsibilities; they are not six imported workflows in this repository. The current public implementation is the single cascade export linked in the Quickstart.

1. Signal intake via a synthetic webhook with payload validation.
2. Normalization and SHA-256 duplicate detection backed by PostgreSQL.
3. Gemini structured analysis with a confidence score.
4. Conditional Claude reassessment when confidence is below the configured threshold.
5. Persistence of signal, run state, model outputs, and result in PostgreSQL.

The public workflow does not currently implement scheduled market feeds, MinIO evidence objects, SMTP notifications, a global error workflow, or a benchmark. Source evidence and embeddings are stored in PostgreSQL; pgvector is an optional database extension used by the cascade export.

---

## Public Implementation Stack

* **Workflow orchestration:** n8n, using the importable workflow export.
* **Models:** Gemini Flash (Tier 1) and Claude (conditional Tier 2); the exact model IDs are set in the workflow export and may need updating as provider APIs change.
* **Persistence:** PostgreSQL for normalized signals, source evidence, analysis runs, and results.
* **Interactive showcase:** HTML, CSS, and JavaScript; it is separate from the backend workflow.

The broader case-study diagrams also show Redis queue mode and MinIO/S3 storage. Those components are not included in the public runnable workflow or its local setup.

---

## Key Engineering Decisions

* **Cost-aware routing (design intent):** The confidence gate can avoid Tier 2 calls for high-confidence signals. Actual total savings depend on model prices, escalation rate, and output quality; this repository does not yet measure them.
* **Evidence and metadata:** The public workflow currently stores submitted evidence text in PostgreSQL. A separate object store is a possible future choice for large source documents; it is not part of this implementation.
* **Durable provider-call recovery:** The workflow stores a provider response before parsing it, so downstream retries can reuse that response. Ambiguous provider failures become `uncertain` and are blocked from automatic retry; database failures still do not have a complete notification workflow.

---

## Contact

**Meriem Neffeti**  
AI Automation Engineer  
Email: [neffetimeriem@gmail.com](mailto:neffetimeriem@gmail.com) · [LinkedIn](https://www.linkedin.com/in/meriem-neffeti-8a488a385/) · [GitHub](https://github.com/mariamneffeti)
