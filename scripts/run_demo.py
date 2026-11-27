#!/usr/bin/env python3
"""Run the public synthetic pipeline locally; mock classifier, no API keys required."""
import hashlib
import json
import re
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data" / "sample_signals.json"
OUT = ROOT / "output" / "demo_report.json"


def normalize(signal):
    required = ("id", "company", "title", "source_url", "published_at", "content")
    if not isinstance(signal, dict) or any(not isinstance(signal.get(k), str) or not signal[k].strip() for k in required):
        raise ValueError("signal must contain non-empty string fields: " + ", ".join(required))
    datetime.fromisoformat(signal["published_at"].replace("Z", "+00:00"))
    normalized = {key: signal[key].strip() for key in required}
    normalized["content"] = normalized["content"].replace("\r\n", "\n")
    return normalized


def classify(signal):
    text = (signal["title"] + " " + signal["content"]).lower()
    rules = (("funding", ("raised", "funding", "series ")), ("product_launch", ("launch", "release", "released", "added ")), ("partnership", ("partner", "reseller agreement")), ("acquisition", ("acquired", "acquisition")), ("hiring", ("hire", "hiring", "appoint", "engineering office")), ("financial_result", ("revenue growth", "reported")))
    category = next((name for name, terms in rules if any(term in text for term in terms)), "other")
    uncertain = any(term in text for term in ("unverified", "may be", "does not specify", "did not announce"))
    confidence = 0.62 if uncertain else (0.88 if category != "other" else 0.70)
    return {"category": category, "severity": "high" if category in ("funding", "acquisition") else "medium", "confidence": confidence, "summary": signal["content"], "classifier": "deterministic_mock_v1"}


def main():
    source = json.loads(DATA.read_text(encoding="utf-8"))
    seen = set()
    results, duplicates = [], []
    for raw in source:
        signal = normalize(raw)
        # Keep insertion order aligned with the n8n workflow's JSON.stringify
        # object (company, title, content) so both implementations hash alike.
        canonical = json.dumps({"company": " ".join(signal["company"].lower().split()), "title": " ".join(signal["title"].lower().split()), "content": " ".join(signal["content"].lower().split())}, ensure_ascii=False, separators=(",", ":"))
        digest = hashlib.sha256(canonical.encode("utf-8")).hexdigest()
        if digest in seen:
            duplicates.append({"signal_id": signal["id"], "duplicate_of_hash": digest})
            continue
        seen.add(digest)
        analysis = classify(signal)
        results.append({"signal": signal, "content_hash": digest, "evidence": {"sha256": hashlib.sha256(signal["content"].encode("utf-8")).hexdigest(), "content": signal["content"]}, "analysis": analysis})
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps({"mode": "mock", "notice": "Deterministic rule-based fixture; no LLM was called.", "processed": len(results), "duplicates": duplicates, "results": results}, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Wrote {OUT.relative_to(ROOT)} ({len(results)} unique signals; {len(duplicates)} duplicate).")


if __name__ == "__main__":
    main()
