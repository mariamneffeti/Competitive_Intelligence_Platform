# Competitive Intelligence Platform

An event-driven n8n pipeline that turns market signals into traceable, cost-aware intelligence using a tiered LLM cascade.

[![n8n](https://img.shields.io/badge/orchestration-n8n-EA4B71)](https://n8n.io/)
[![Live Demo](https://img.shields.io/badge/demo-live-2EA44F)](https://competitive-intelligence-platform.onrender.com/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

> [!NOTE]
> **Implementation & Confidentiality Notice:**  
> This repository serves as an architectural case study and public interactive demo of an event-driven automation platform originally architected and deployed in production during a freelance client engagement. In accordance with client confidentiality and NDAs, proprietary client data, credentials, and internal production endpoints remain private. This repository documents the system architecture, tiered LLM cascade strategy, data model, and provides a standalone interactive demo with synthetic signals.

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
