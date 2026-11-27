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
- [PostgreSQL migration](database/001_signal_pipeline.sql)

Run the no-dependency Python example with Python 3:

```powershell
python scripts/run_demo.py
```

It writes `output/demo_report.json`. To run the n8n workflow, import the workflow JSON, allow the Code node's `crypto` built-in with `NODE_FUNCTION_ALLOW_BUILTIN=crypto`, activate it, and POST one dataset signal to its webhook. The workflow returns the result JSON. Duplicate tracking uses n8n workflow static data and is suitable for demonstration; durable deduplication needs a database constraint. The unauthenticated webhook is for local use only.

For the live cascade workflow, apply `database/001_signal_pipeline.sql` to your application database, then import `workflows/signal-cascade-gemini-claude.json`. Run the migration as a role allowed to create `pgcrypto`, then grant the n8n Postgres role access to the `intel` schema and tables. Select a PostgreSQL credential on each Postgres node. Create Header Auth credentials for Gemini (`x-goog-api-key`) and Anthropic (`x-api-key`), then select them on the corresponding HTTP Request nodes; the workflow sends Anthropic's version header. Allow `crypto` in the n8n Code node with `NODE_FUNCTION_ALLOW_BUILTIN=crypto` and restart n8n.

PostgreSQL enforces unique signal hashes, preserves source observations, tracks run state and leases, and returns completed results for exact replays (same signal, threshold, and pipeline version). Tier 1 is saved before escalation so a retry after a Claude failure can skip Gemini. Different thresholds create separate run rows and currently repeat model calls; the stored-result reuse is for exact replays, not cross-threshold reuse. Model outputs and route results are stored in PostgreSQL; there is no separate Redis cache. An abandoned processing lease expires and can be reclaimed.

The previous root `the workflow.json` remains a design artifact; use the workflow under `workflows/` for the runnable mock path. The browser demo below is a separate hosted presentation integration.

---
## Live Interactive Demo

The public demo provides an interactive visualization of the Tier 1 confidence gate, conditional Tier 2 routing, and evidence capture.

🔗 **[Launch the Live Interactive Demo](https://competitive-intelligence-platform.onrender.com/)**

*The live demo operates with synthetic market signals to protect proprietary customer data while accurately showcasing the routing and cascade behavior.*

---

## System Architecture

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

### Architecture Highlights
1. **Tiered LLM Cascade:** High-throughput signals are initially classified by **Gemini Flash** (fast, low cost). Only signals scoring below a defined confidence threshold escalate to **Claude** for in-depth reasoning—cutting overall API expenditure by **~70%**.
2. **Decoupled Evidence Storage:** Raw HTML captures and source documents are preserved as immutable objects in **MinIO (S3-compatible)**, while structured entities, confidence scores, and costs are indexed in **PostgreSQL**.
3. **Fault-Tolerant Resilience:** Bounded exponential backoff retries on transient network failures, paired with a global error handler that dispatches actionable SMTP alerts with full execution context.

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

## The Six Core Workflows

1. **Signal Intake & Ingestion:** Webhooks and scheduled triggers ingest multi-channel market feeds with request validation and source metadata tagging.
2. **Normalization & Deduplication:** Standardizes incoming JSON payloads and computes SHA-256 content hashes against PostgreSQL to suppress duplicate events.
3. **Tier 1 Structured Assessment:** Evaluates normalized signals through Gemini Flash to generate an immediate assessment, entity extraction, and confidence rating.
4. **Conditional Tier 2 Escalation:** Applies confidence thresholds. Signals flagged as ambiguous or critical automatically route to Claude 3.5 Sonnet for deeper synthesis.
5. **Persistence & Evidence Archival:** Writes enriched records, model latency, and token cost metrics to PostgreSQL; stores source snapshots in MinIO.
6. **Global Error Recovery & Alerting:** Intercepts uncaught workflow exceptions across the pipeline, logs full error traces, and sends SMTP notifications to operators.

---

## Tech Stack

* **Workflow Orchestration:** [n8n](https://n8n.io/) (Queue mode with Redis)
* **LLM Engine:** Gemini 1.5 Flash (Tier 1) & Claude 3.5 Sonnet (Tier 2 Escalation)
* **Relational Database:** PostgreSQL (Signals, metadata, confidence, and audit metrics)
* **Object Storage:** MinIO / S3 (Raw payload and snapshot evidence)
* **Queue & Concurrency:** Redis
* **Interactive Showcase:** HTML5, Modern CSS, Vanilla JavaScript

---

## Key Engineering Decisions

* **Cost Optimization over Brute-Force:** Routing 100% of signals to frontier models creates unsustainable API bills. The tiered cascade enforces a cost-aware architecture that scales predictably with volume.
* **Separation of Evidence vs. Metadata:** Keeping multi-megabyte raw HTML and documents out of PostgreSQL prevents table bloat and preserves high query performance for analytical reporting.
* **Zero Silent Failures:** Event-driven systems fail when individual webhooks silently die. A dedicated global error workflow guarantees immediate operational awareness.

---

## Contact

**Meriem Neffeti**  
AI Automation Engineer  
Email: [neffetimeriem@gmail.com](mailto:neffetimeriem@gmail.com) · [LinkedIn](https://www.linkedin.com/in/meriem-neffeti-8a488a385/) · [GitHub](https://github.com/mariamneffeti)
