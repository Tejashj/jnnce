"""
PharmaLead AI - Hardened Bridge to Deployed 6-Agent Discovery & Scraping Service.

Features:
- Resolves base URL from `PHARMALEAD_AI_BASE_URL` or `EXTERNAL_DISCOVERY_AGENT_URL`
  (default: `https://jnnce-2qb1.onrender.com`), automatically normalizing `/api/v1`.
- Uses Render cold-start resilient `httpx.Timeout(connect=25.0, read=120.0, write=30.0, pool=15.0)`
  with 1 automatic retry + backoff on `ConnectTimeout`, `ReadTimeout`, or HTTP `502`/`503`/`504`.
- Adapts strictly to the live deployed OpenAPI contract (`LeadCollectionResponse`,
  `LeadRecord`, `LeadClassification`, `LeadPotential`, `LeadAssignment`,
  `ActionRecommendation`, `OpportunityPrediction`, `NetworkConnection`).
- Enforces per-tenant (`org_id`) duplicate deduplication by normalized website domain
  or `(organization_name, city)`, preserves existing verified contact fields, reconciles
  Agent 4 against real `sales_reps` in `DualStore`, and indexes into `HybridRAGEngine`.
- Sanitizes all error logs so API keys, tokens, and PII are never leaked.
"""

from __future__ import annotations

import asyncio
import logging
import os
import re
from datetime import datetime, timedelta, timezone
from typing import Any
from urllib.parse import quote_plus, urlparse

import httpx
from fastapi import HTTPException

from backend.database.dual_store import DualStore
from backend.ml.hybrid_rag import get_hybrid_rag_engine
from backend.ml.inference_engine import evaluate_lead
from backend.services.routing_engine import score_rep_for_lead

logger = logging.getLogger(__name__)

DEFAULT_RENDER_URL = "https://jnnce-2qb1.onrender.com"
_RENDER_TIMEOUT = httpx.Timeout(connect=25.0, read=120.0, write=30.0, pool=15.0)
_TRANSIENT_STATUSES = {502, 503, 504}


def _normalize_base_url(raw_url: str | None) -> str:
    """Normalize base URL so host root or `/api/v1` cleanly resolves to `.../api/v1`."""
    base = (raw_url or DEFAULT_RENDER_URL).strip().rstrip("/")
    if not base:
        base = DEFAULT_RENDER_URL
    if not base.endswith("/api/v1"):
        base = f"{base}/api/v1"
    return base


def _get_base_url() -> str:
    raw = os.getenv("PHARMALEAD_AI_BASE_URL") or os.getenv("EXTERNAL_DISCOVERY_AGENT_URL")
    return _normalize_base_url(raw)


def _sanitize_error_text(text: str) -> str:
    """Strip any bearer tokens, API keys, URL credentials, or email-like PII from logs."""
    cleaned = re.sub(r"(?i)(bearer\s+[a-z0-9\-._~+/]+=*)", "Bearer [REDACTED]", text or "")
    cleaned = re.sub(r"(?i)(api[_-]?key[=:]\s*[^\s,;]+)", "api_key=[REDACTED]", cleaned)
    cleaned = re.sub(r"://[^/@\s]+@", "://[REDACTED]@", cleaned)
    cleaned = re.sub(r"[\w.+-]+@[\w-]+\.[\w.-]+", "[REDACTED_EMAIL]", cleaned)
    return cleaned[:400]


def _build_headers() -> dict[str, str]:
    headers: dict[str, str] = {"Content-Type": "application/json"}
    api_key = os.getenv("EXTERNAL_DISCOVERY_API_KEY", "").strip()
    if api_key:
        headers["X-API-Key"] = api_key
        headers["Authorization"] = f"Bearer {api_key}"
    return headers


def _extract_error_detail(resp: httpx.Response) -> Any:
    try:
        body = resp.json()
        if isinstance(body, dict) and "detail" in body:
            detail = body["detail"]
            return _sanitize_error_text(str(detail)) if isinstance(detail, str) else detail
        return body
    except Exception:
        return _sanitize_error_text(resp.text) or f"Upstream HTTP {resp.status_code}"


async def _post_with_cold_start_retry(
    url: str,
    contract_payload: dict[str, Any],
    operation_label: str,
) -> httpx.Response:
    """Execute POST with 1 retry on Render cold-start timeouts or 502/503/504 responses."""
    last_exc: Exception | None = None
    last_resp: httpx.Response | None = None

    for attempt in range(2):
        try:
            async with httpx.AsyncClient(timeout=_RENDER_TIMEOUT) as client:
                resp = await client.post(url, json=contract_payload, headers=_build_headers())
            if resp.status_code in _TRANSIENT_STATUSES and attempt == 0:
                logger.warning(
                    "%s hit transient HTTP %s (possible Render cold start); retrying once.",
                    operation_label,
                    resp.status_code,
                )
                last_resp = resp
                await asyncio.sleep(1.5)
                continue
            return resp
        except (httpx.ConnectTimeout, httpx.ReadTimeout) as exc:
            last_exc = exc
            if attempt == 0:
                logger.warning(
                    "%s timed out (%s) during attempt 1; retrying once for Render warm-up.",
                    operation_label,
                    type(exc).__name__,
                )
                await asyncio.sleep(1.5)
                continue
            raise HTTPException(
                status_code=504,
                detail=(
                    f"{operation_label} timed out while waiting for the external AI cloud "
                    "pipeline (cold start or slow upstream crawl). Please retry shortly."
                ),
            ) from exc
        except httpx.RequestError as exc:
            logger.warning(
                "%s network error: %s",
                operation_label,
                _sanitize_error_text(f"{type(exc).__name__}: {exc}"),
            )
            raise HTTPException(
                status_code=502,
                detail=(
                    f"{operation_label} could not reach the external AI cloud service "
                    f"({type(exc).__name__}). Check connectivity and retry."
                ),
            ) from exc

    if last_resp is not None and last_resp.status_code in _TRANSIENT_STATUSES:
        return last_resp
    raise HTTPException(
        status_code=504,
        detail=f"{operation_label} timed out waiting for upstream AI cloud service: {_sanitize_error_text(str(last_exc or ''))}",
    )


async def check_agent_status() -> dict[str, Any]:
    """Query GET {base}/leads/status with cold-start retry without leaking internal URLs."""
    base_url = _get_base_url()
    url = f"{base_url}/leads/status"
    status_timeout = httpx.Timeout(connect=20.0, read=35.0, write=15.0, pool=10.0)

    for attempt in range(2):
        try:
            async with httpx.AsyncClient(timeout=status_timeout) as client:
                resp = await client.get(url, headers=_build_headers())
            if resp.status_code in _TRANSIENT_STATUSES and attempt == 0:
                await asyncio.sleep(1.0)
                continue
            if resp.status_code >= 400:
                return {
                    "online": False,
                    "status": "offline",
                    "llm_provider": "offline",
                    "active_engine": "offline",
                    "service_mode": "cloud_6_agent",
                    "error": f"Upstream status HTTP {resp.status_code}",
                }
            data = resp.json() if resp.content else {}
            if not isinstance(data, dict):
                data = {"raw": data}
            provider = (
                data.get("active_llm_provider")
                or data.get("llm_provider")
                or data.get("active_engine")
                or ("groq" if data.get("groq_configured") or data.get("groq_active") else None)
                or ("gemini" if data.get("gemini_configured") or data.get("gemini_active") else None)
                or "heuristic"
            )
            return {
                "online": True,
                "status": str(data.get("status") or "healthy"),
                "llm_provider": str(provider),
                "active_engine": str(provider),
                "service_mode": "cloud_6_agent",
                "ssrf_protection_enabled": bool(data.get("ssrf_protection_enabled", True)),
                "supported_modes": list(
                    data.get("supported_modes") or ["autonomous_discovery", "url_scraping"]
                ),
            }
        except (httpx.ConnectTimeout, httpx.ReadTimeout) as exc:
            if attempt == 0:
                await asyncio.sleep(1.0)
                continue
            logger.warning("Agent status timeout: %s", type(exc).__name__)
            return {
                "online": False,
                "status": "warming_up",
                "llm_provider": "offline",
                "active_engine": "offline",
                "service_mode": "cloud_6_agent",
                "error": "Cloud AI agent timed out waking up; please click Refresh Status again.",
            }
        except Exception as exc:
            logger.warning("Agent status check failed: %s", _sanitize_error_text(str(exc)))
            return {
                "online": False,
                "status": "offline",
                "llm_provider": "offline",
                "active_engine": "offline",
                "service_mode": "cloud_6_agent",
                "error": "Cloud AI service unavailable.",
            }

    return {
        "online": False,
        "status": "offline",
        "llm_provider": "offline",
        "active_engine": "offline",
        "service_mode": "cloud_6_agent",
    }


# ---------------------------------------------------------------------------
# DuckDuckGo URL-discovery fallback helpers
# ---------------------------------------------------------------------------

#: Domains excluded from fallback URL candidates (social, directories, non-clinical)
_DDG_EXCLUDE_DOMAINS: frozenset[str] = frozenset(
    {
        "facebook", "linkedin", "justdial", "practo", "twitter", "instagram",
        "youtube", "wikipedia", "healthgrades", "webmd", "makaan", "naukri",
        "indiamart", "quora", "reddit", "glassdoor", "crunchbase", "zoominfo",
        "yellowpages", "sulekha", "asklaila",
    }
)


def _is_valid_candidate_url(url: str) -> bool:
    """Return True only for valid https:// URLs that don't hit excluded domains."""
    if not url.startswith("https://"):
        return False
    try:
        host = urlparse(url).netloc.lower().lstrip("www.")
    except Exception:
        return False
    if not host:
        return False
    return not any(excl in host for excl in _DDG_EXCLUDE_DOMAINS)


async def _ddg_search_candidate_urls(query: str, limit: int) -> list[str]:
    """Return up to *limit* unique valid https:// healthcare domain URLs via DuckDuckGo.

    Tries the ``duckduckgo_search`` package first (sync → asyncio.to_thread).
    Falls back to scraping ``https://html.duckduckgo.com/html/`` with httpx if
    the package is unavailable.  Never raises; returns an empty list on failure.
    """
    candidates: list[str] = []

    # --- Attempt 1: duckduckgo_search package (sync) -------------------------
    try:
        from duckduckgo_search import DDGS  # type: ignore[import-not-found]

        def _sync_search() -> list[str]:
            results: list[str] = []
            with DDGS() as ddgs:
                for hit in ddgs.text(query, max_results=limit * 4):
                    href = hit.get("href") or hit.get("link") or ""
                    if _is_valid_candidate_url(href) and href not in results:
                        results.append(href)
                        if len(results) >= limit:
                            break
            return results

        candidates = await asyncio.to_thread(_sync_search)
        logger.info("DDG package search returned %d candidate URLs for query '%s'", len(candidates), query[:60])
        return candidates[:limit]

    except (ImportError, ModuleNotFoundError):
        logger.debug("duckduckgo_search not installed; falling back to httpx HTML DDG scrape.")
    except Exception as exc:
        logger.warning("DDG package search failed (%s); falling back to HTML scrape.", type(exc).__name__)

    # --- Attempt 2: httpx HTML scrape of DuckDuckGo --------------------------
    try:
        encoded_q = quote_plus(query)
        ddg_url = f"https://html.duckduckgo.com/html/?q={encoded_q}"
        async with httpx.AsyncClient(
            timeout=httpx.Timeout(connect=10.0, read=20.0, write=10.0, pool=10.0),
            follow_redirects=True,
            headers={"User-Agent": "Mozilla/5.0 (compatible; PharmaLeadBot/1.0)"},
        ) as client:
            resp = await client.get(ddg_url)
        # Extract result__a href attributes which carry the real target URLs
        raw_hrefs = re.findall(r'href="(https://[^"]+)"', resp.text)
        seen: set[str] = set()
        for href in raw_hrefs:
            if _is_valid_candidate_url(href) and href not in seen:
                seen.add(href)
                candidates.append(href)
                if len(candidates) >= limit:
                    break
        logger.info("DDG HTML scrape returned %d candidate URLs for query '%s'", len(candidates), query[:60])
    except Exception as exc:
        logger.warning("DDG HTML scrape also failed: %s", _sanitize_error_text(str(exc)))

    return candidates[:limit]


# ---------------------------------------------------------------------------
# Core discovery / scrape functions
# ---------------------------------------------------------------------------


async def discover_leads(payload: dict[str, Any]) -> dict[str, Any]:
    """Call POST {base}/leads/discover using the verified AutonomousDiscoveryRequest schema.

    If Render returns 0 leads together with an upstream Groq HTTP 429 rate-limit
    error (or ``"status": "failed"``), automatically switches to a DuckDuckGo
    URL-discovery fallback: collects candidate healthcare domains and passes them
    sequentially through ``scrape_website(...)`` (Render heuristic engine, which
    works even under Groq 429).  Returns ``"status": "degraded"`` with a clear
    ``fallback_note`` explaining what happened.
    """
    base_url = _get_base_url()
    url = f"{base_url}/leads/discover"
    desired = max(1, min(25, int(payload.get("desired_number_of_leads", 5))))
    contract_payload = {
        "organization_type": str(payload.get("organization_type") or "Hospitals").strip(),
        "location": str(payload.get("location") or "Bengaluru, India").strip(),
        "industry": str(payload.get("industry") or "Pharmaceutical & Life Sciences").strip(),
        "keywords": [
            str(k).strip() for k in (payload.get("keywords") or []) if str(k).strip()
        ],
        "product_service_interest": str(payload.get("product_service_interest") or "").strip(),
        "desired_number_of_leads": desired,
    }

    resp = await _post_with_cold_start_retry(url, contract_payload, "AI Lead Discovery")
    if resp.status_code in (400, 422):
        raise HTTPException(status_code=resp.status_code, detail=_extract_error_detail(resp))
    if resp.status_code >= 400:
        raise HTTPException(
            status_code=502,
            detail=f"External AI discovery service returned HTTP {resp.status_code}: {_extract_error_detail(resp)}",
        )

    data = resp.json()
    if not isinstance(data, dict):
        raise HTTPException(status_code=502, detail="Unexpected response shape from AI discovery service.")

    # ------------------------------------------------------------------
    # 429 / rate-limit fallback: DuckDuckGo URL collection + scrape loop
    # ------------------------------------------------------------------
    raw_records = data.get("leads") or []
    upstream_errors: list[str] = [str(e) for e in (data.get("errors") or [])]
    upstream_status = str(data.get("status") or "completed")

    _is_rate_limited = any(
        "429" in e or "rate" in e.lower() or "too many" in e.lower()
        for e in upstream_errors
    )
    _should_fallback = (not raw_records) and (_is_rate_limited or upstream_status in ("failed", "degraded"))

    if _should_fallback:
        org_type = str(payload.get("organization_type") or "hospitals")
        location = str(payload.get("location") or "India")
        kws = " ".join(str(k) for k in (payload.get("keywords") or []))
        query = f"{org_type} {location} {kws} official website".strip()

        logger.warning(
            "Groq rate-limit detected (status=%s, errors=%d); activating URL-discovery fallback "
            "via DuckDuckGo for query: '%s'",
            upstream_status, len(upstream_errors), query[:80],
        )

        candidate_urls = await _ddg_search_candidate_urls(query, desired)
        fallback_leads: list[dict[str, Any]] = []
        fallback_errors = list(upstream_errors)

        for candidate_url in candidate_urls:
            if len(fallback_leads) >= desired:
                break
            try:
                scrape_result = await scrape_website({"url": candidate_url, "max_pages": 3})
                scraped = scrape_result.get("leads") or []
                fallback_leads.extend(scraped)
                logger.info("Fallback scrape of %s yielded %d lead(s).", candidate_url, len(scraped))
            except Exception as exc:
                err_msg = f"Fallback scrape failed for {candidate_url}: {type(exc).__name__}"
                fallback_errors.append(err_msg)
                logger.warning(err_msg)

        fallback_note = (
            f"AI provider rate limit reached (HTTP 429) — used URL-discovery fallback via "
            f"DuckDuckGo ({len(candidate_urls)} candidate domain(s) scraped via Render heuristic engine). "
            "Wait 30 seconds then retry, or paste a specific hospital URL in Manual Website Scraper below."
        )
        return {
            "success": bool(fallback_leads),
            "status": "degraded",
            "leads": fallback_leads[:desired],
            "errors": fallback_errors,
            "summary": {
                "mode": "autonomous_fallback_url_discovery",
                "leads_collected": len(fallback_leads[:desired]),
                "candidate_urls_tried": len(candidate_urls),
            },
            "fallback_note": fallback_note,
            "message": fallback_note,
        }

    return data


async def scrape_website(payload: dict[str, Any]) -> dict[str, Any]:
    """Call POST {base}/leads/scrape-url using the verified UrlScrapeRequest schema."""
    base_url = _get_base_url()
    url = f"{base_url}/leads/scrape-url"
    contract_payload = {
        "url": str(payload.get("url") or "").strip(),
        "max_pages": max(1, min(15, int(payload.get("max_pages", 5)))),
        "focus_areas": [
            str(f).strip() for f in (payload.get("focus_areas") or []) if str(f).strip()
        ],
    }

    resp = await _post_with_cold_start_retry(url, contract_payload, "Website Scraper")
    if resp.status_code in (400, 422):
        raise HTTPException(status_code=resp.status_code, detail=_extract_error_detail(resp))
    if resp.status_code >= 400:
        raise HTTPException(
            status_code=502,
            detail=f"External website scraper returned HTTP {resp.status_code}: {_extract_error_detail(resp)}",
        )

    data = resp.json()
    if not isinstance(data, dict):
        raise HTTPException(status_code=502, detail="Unexpected response shape from website scraper.")
    return data


def _normalize_domain(url: str | None) -> str:
    raw = (url or "").strip().lower()
    if not raw:
        return ""
    if "://" not in raw:
        raw = f"https://{raw}"
    try:
        host = urlparse(raw).netloc.lower()
    except Exception:
        return ""
    if host.startswith("www."):
        host = host[4:]
    return host.split(":")[0]


def _normalize_text_key(val: str | None) -> str:
    return re.sub(r"[^a-z0-9]+", " ", (val or "").lower()).strip()


def _find_org_duplicate_lead(
    existing_org_leads: list[dict[str, Any]],
    org_name: str,
    website: str | None,
    city: str | None,
) -> dict[str, Any] | None:
    """Per-tenant deduplication by normalized website domain or `(organization_name, city)`."""
    target_domain = _normalize_domain(website)
    target_name = _normalize_text_key(org_name)
    target_city = _normalize_text_key(city)

    for existing in existing_org_leads:
        ex_url = (
            existing.get("source_provenance_url")
            or (existing.get("enrichment_json") or {}).get("website")
        )
        ex_domain = _normalize_domain(ex_url)
        if target_domain and ex_domain and target_domain == ex_domain:
            return existing

        ex_name = _normalize_text_key(
            existing.get("organization_name") or existing.get("full_name")
        )
        ex_city = _normalize_text_key(
            str(existing.get("city_zone") or "").split(",")[0]
        )
        if target_name and ex_name == target_name:
            if not target_city or not ex_city or target_city == ex_city:
                return existing
    return None


def _map_track_and_org_type(
    raw_entity_type: str, fallback_org_type: str | None = None
) -> tuple[str, str]:
    """Map Agent 2 `classification.entity_type` into DualStore `(track_type, organization_type)`."""
    text = (raw_entity_type or fallback_org_type or "").strip().lower()
    if any(tok in text for tok in ("pharmacy", "distributor", "wholesaler", "retail", "general_store")):
        track_type = "OTC"
    else:
        track_type = "Rx"

    if "pharmacy" in text:
        db_org_type = "Pharmacy"
    elif any(tok in text for tok in ("distributor", "wholesaler", "pharmaceutical company", "pharma")):
        db_org_type = "Distributor"
    elif any(tok in text for tok in ("diagnostic", "lab", "research", "cro")):
        db_org_type = "Diagnostic_Lab"
    elif "hospital" in text or "college" in text:
        db_org_type = "Hospital"
    elif "doctor" in text or "clinic" in text:
        db_org_type = "Clinic"
    else:
        db_org_type = "Clinic" if track_type == "Rx" else "Pharmacy"
    return track_type, db_org_type


def _map_priority(raw_priority: str | None, fallback_score: float) -> str:
    lower = (raw_priority or "").strip().lower()
    if lower in ("high", "hot"):
        return "Hot"
    if lower in ("medium", "moderate", "warm"):
        return "Warm"
    if lower in ("low", "cold"):
        return "Cold"
    return "Hot" if fallback_score >= 70.0 else ("Warm" if fallback_score >= 45.0 else "Cold")


def _map_stall_risk(raw_risk: str | None) -> str:
    lower = (raw_risk or "").strip().lower()
    if lower == "high":
        return "High"
    if lower == "medium":
        return "Medium"
    return "Low"


def _reconcile_rep_assignment(
    store: DualStore,
    org_id: str,
    tenant_id: str,
    lead: dict[str, Any],
    upstream_assignment: dict[str, Any],
    *,
    preserve_existing_rep_if_valid: bool = False,
) -> tuple[dict[str, Any], dict[str, Any] | None]:
    """Reconcile Agent 4 recommendation against live `sales_reps` in `DualStore` for `org_id`."""
    required_role = "MR_Rx" if lead.get("track_type", "Rx") == "Rx" else "Trade_OTC"
    org_reps = store._select_rows("sales_reps", {"org_id": org_id})
    if not org_reps:
        org_reps = store._select_rows("sales_reps", {"tenant_id": tenant_id})

    eligible = [
        r
        for r in org_reps
        if r.get("role_type") == required_role
        and r.get("is_available", True)
        and int(r.get("active_lead_count", 0)) < int(r.get("max_capacity", 50))
    ]
    if not eligible:
        return lead, None

    # Keep valid existing assignment when updating an already-assigned duplicate lead
    existing_rep_id = lead.get("assigned_rep_id")
    if preserve_existing_rep_if_valid and existing_rep_id:
        for rep in org_reps:
            if rep.get("id") == existing_rep_id and rep.get("is_available", True):
                cur_active = int(rep.get("active_lead_count", 0))
                max_cap = int(rep.get("max_capacity", 50))
                return lead, {
                    "rep_id": rep["id"],
                    "rep_name": rep.get("name"),
                    "role_type": rep.get("role_type"),
                    "territory_zone": rep.get("territory_zone"),
                    "workload": f"{cur_active} / {max_cap}",
                    "active_lead_count": cur_active,
                    "max_capacity": max_cap,
                    "routing_score": score_rep_for_lead(lead, rep),
                    "sla_deadline_at": lead.get("sla_deadline_at"),
                }

    upstream_name = str(
        upstream_assignment.get("representative_name")
        or upstream_assignment.get("assigned_rep_name")
        or ""
    ).strip().lower()
    upstream_id = str(
        upstream_assignment.get("representative_id")
        or upstream_assignment.get("assigned_rep_id")
        or ""
    ).strip()

    chosen = None
    for rep in eligible:
        if upstream_id and rep.get("id") == upstream_id:
            chosen = rep
            break
        if upstream_name and str(rep.get("name") or "").strip().lower() == upstream_name:
            chosen = rep
            break

    if chosen is None:
        chosen = max(eligible, key=lambda r: score_rep_for_lead(lead, r))

    sla_deadline = (datetime.now(timezone.utc) + timedelta(hours=2)).isoformat()
    assignment_res = store.assign_lead_to_rep(
        tenant_id=tenant_id,
        lead_id=lead["id"],
        new_rep_id=chosen["id"],
        change_reason="Cloud 6-Agent Discovery reconciled with live org rep roster",
        overridden_by_manager=False,
        sla_deadline_at=sla_deadline,
    )
    updated_rep = store._get_by_id("sales_reps", chosen["id"]) or chosen
    new_active = int(updated_rep.get("active_lead_count", 0))
    max_cap = int(updated_rep.get("max_capacity", 50))
    routing_score = score_rep_for_lead(lead, chosen)
    return assignment_res["lead"], {
        "rep_id": updated_rep["id"],
        "rep_name": updated_rep.get("name"),
        "role_type": updated_rep.get("role_type"),
        "territory_zone": updated_rep.get("territory_zone"),
        "workload": f"{new_active} / {max_cap}",
        "active_lead_count": new_active,
        "max_capacity": max_cap,
        "routing_score": routing_score,
        "sla_deadline_at": sla_deadline,
    }


def _extract_records_list(upstream_response: dict[str, Any]) -> list[dict[str, Any]]:
    for key in ("leads", "results", "data"):
        candidate = upstream_response.get(key)
        if isinstance(candidate, list):
            return [dict(item) for item in candidate if isinstance(item, dict)]
    if isinstance(upstream_response.get("lead"), dict):
        return [dict(upstream_response["lead"])]
    if upstream_response.get("organization_name"):
        return [dict(upstream_response)]
    return []


def _format_completeness_pct(raw_val: Any) -> float | None:
    if raw_val is None:
        return None
    val = float(raw_val)
    return round(val * 100.0, 1) if val <= 1.0 else round(val, 1)


def _normalize_network_connections(raw_potential: dict[str, Any], rec: dict[str, Any]) -> list[dict[str, Any]]:
    raw_conns = raw_potential.get("network_connections") or rec.get("network_connections") or []
    normalized: list[dict[str, Any]] = []
    if not isinstance(raw_conns, list):
        return normalized
    for c in raw_conns:
        if isinstance(c, dict):
            normalized.append(
                {
                    **c,
                    "entity": c.get("entity_name") or c.get("entity") or c.get("name") or "Partner",
                    "relationship": c.get("relationship_type") or c.get("relationship") or c.get("type") or "Network Link",
                }
            )
    return normalized


def ingest_external_lead_records(
    store: DualStore,
    upstream_response: dict[str, Any],
    org_id: str,
    tenant_id: str,
    *,
    source_mode: str,
    fallback_org_type: str | None = None,
    fallback_location: str | None = None,
    product_service_interest: str | None = None,
) -> dict[str, Any]:
    """Persist & deduplicate Render 6-agent `LeadRecord` items into `DualStore` + `HybridRAGEngine`."""
    raw_records = _extract_records_list(upstream_response)
    rag_engine = get_hybrid_rag_engine()
    existing_org_leads = store._select_rows("leads", {"org_id": org_id})
    persisted_leads: list[dict[str, Any]] = []

    for rec in raw_records:
        classification = dict(rec.get("classification") or {})
        potential = dict(rec.get("potential") or {})
        raw_assignment = dict(rec.get("assignment") or {})
        next_action = dict(rec.get("next_action") or {})
        opp_pred = dict(rec.get("opportunity_prediction") or {})

        public_contact = rec.get("public_contact_person")
        designation = rec.get("designation")
        business_email = rec.get("business_email") or rec.get("email")
        business_phone = rec.get("business_phone") or rec.get("phone")
        org_name = str(rec.get("organization_name") or rec.get("name") or "Discovered Account").strip()

        raw_entity_type = str(
            classification.get("entity_type")
            or rec.get("entity_type")
            or rec.get("organization_type")
            or fallback_org_type
            or "Hospital"
        )
        track_type, db_org_type = _map_track_and_org_type(raw_entity_type, fallback_org_type)

        city_part = str(rec.get("city") or "").strip()
        state_part = str(rec.get("state") or "").strip()
        country_part = str(rec.get("country") or "").strip()
        geo_parts = [p for p in (city_part, state_part, country_part) if p]
        city_zone = (
            ", ".join(geo_parts)
            if geo_parts
            else str(rec.get("location") or rec.get("city_zone") or fallback_location or "India").strip()
        )
        city_token = city_part or city_zone.split(",")[0].strip() or "Bengaluru"

        source_urls = list(rec.get("source_urls") or [])
        website = rec.get("website") or (source_urls[0] if source_urls else None)
        departments = list(rec.get("departments") or [])
        services = list(rec.get("services") or [])
        specialty = (
            rec.get("specialty")
            or (", ".join(departments)[:80] if departments else None)
            or ("OTC_Retail" if track_type == "OTC" else "General_Medicine")
        )

        dup = _find_org_duplicate_lead(existing_org_leads, org_name, website, city_token)
        if dup is not None:
            business_email = business_email or dup.get("email")
            business_phone = business_phone or dup.get("phone")

        full_name = str(public_contact or (dup.get("full_name") if dup else None) or org_name).strip()

        network_conns = _normalize_network_connections(potential, rec)
        ml_input = {
            "track_type": track_type,
            "organization_type": db_org_type,
            "specialty": specialty,
            "city": city_token,
            "city_zone": city_zone,
            "consent_verified": True,
            "requested_sample_or_scheme": bool(potential.get("identified_opportunities")),
            "kol_connected": bool(network_conns),
            "interaction_count": max(1, len(source_urls)),
        }
        eval_res = evaluate_lead(ml_input)
        stacked_score = float(eval_res["ml_score"])
        ext_conv = opp_pred.get("conversion_score")
        if ext_conv is not None:
            blended_score = round(
                max(0.0, min(100.0, 0.55 * float(ext_conv) + 0.45 * stacked_score)),
                2,
            )
        else:
            blended_score = stacked_score

        priority = _map_priority(potential.get("priority"), blended_score)
        completeness_pct = _format_completeness_pct(rec.get("data_completeness_score"))

        normalized_potential = {
            **potential,
            "direct_score": potential.get("direct_score")
            if potential.get("direct_score") is not None
            else potential.get("direct_potential_score"),
            "network_score": potential.get("network_score")
            if potential.get("network_score") is not None
            else potential.get("network_potential_score"),
            "network_connections": network_conns,
        }

        enrichment_payload: dict[str, Any] = {
            "agent_source": source_mode,
            "agent_status": upstream_response.get("status", "completed"),
            "description": rec.get("description"),
            "address": rec.get("address"),
            "public_contact_person": public_contact,
            "designation": designation,
            "business_email": business_email,
            "business_phone": business_phone,
            "website": website,
            "location": city_zone,
            "services": services,
            "departments": departments,
            "products_or_technologies": list(rec.get("products_or_technologies") or []),
            "pharmaceutical_relevance": rec.get("pharmaceutical_relevance"),
            "relevance_summary": rec.get("relevance_summary"),
            "network_connections": network_conns,
            "source_urls": source_urls,
            "data_completeness_score": completeness_pct,
            "classification": {
                **classification,
                "entity_type": classification.get("entity_type") or raw_entity_type,
                "evidence": list(classification.get("evidence") or [])
                or ([classification["reason"]] if classification.get("reason") else []),
            },
            "potential": normalized_potential,
            "assignment": {
                **raw_assignment,
                "assigned_rep_name": raw_assignment.get("representative_name")
                or raw_assignment.get("assigned_rep_name"),
                "reasoning": raw_assignment.get("reasoning")
                or ([raw_assignment["assignment_explanation"]] if raw_assignment.get("assignment_explanation") else []),
            },
            "next_action": next_action,
            "opportunity_prediction": {
                **opp_pred,
                "stacked_ensemble_score": stacked_score,
                "blended_conversion_score": blended_score,
            },
        }

        lead_row: dict[str, Any] = {
            "tenant_id": tenant_id,
            "org_id": org_id,
            "full_name": full_name,
            "email": business_email,
            "phone": business_phone,
            "organization_name": org_name,
            "organization_type": db_org_type,
            "track_type": track_type,
            "specialty": specialty,
            "city_zone": city_zone,
            "product_interest": product_service_interest or classification.get("entity_subtype") or raw_entity_type,
            "source": source_mode,
            "source_provenance_url": website,
            "consent_verified": True,
            "suppression_blocked": False,
            "status": "Qualified" if blended_score >= 45.0 else "Enriched",
            "rules_score": float(eval_res["rules_score"]),
            "ml_score": blended_score,
            "ai_confidence": float(eval_res["ai_confidence"]),
            "priority": priority,
            "kol_influence_score": 75.0 if network_conns else 35.0,
            "enrichment_json": enrichment_payload,
        }
        if dup is not None:
            lead_row["id"] = dup["id"]
            if dup.get("created_at"):
                lead_row["created_at"] = dup["created_at"]
            if dup.get("assigned_rep_id"):
                lead_row["assigned_rep_id"] = dup["assigned_rep_id"]
            if dup.get("sla_deadline_at"):
                lead_row["sla_deadline_at"] = dup["sla_deadline_at"]

        saved_lead = store.create_or_update_lead(lead_row)
        if dup is None:
            existing_org_leads.append(saved_lead)

        reconciled_lead, rep_info = _reconcile_rep_assignment(
            store,
            org_id,
            tenant_id,
            saved_lead,
            raw_assignment,
            preserve_existing_rep_if_valid=(dup is not None),
        )

        if rep_info is not None:
            merged_assignment = {
                **enrichment_payload["assignment"],
                "assigned_rep_id": rep_info["rep_id"],
                "assigned_rep_name": rep_info["rep_name"],
                "workload": rep_info["workload"],
                "active_lead_count": rep_info["active_lead_count"],
                "max_capacity": rep_info["max_capacity"],
                "routing_score": rep_info["routing_score"],
                "reconciled_with_org_roster": True,
            }
            enrichment_payload["assignment"] = merged_assignment
            reconciled_lead = store.create_or_update_lead(
                {**reconciled_lead, "enrichment_json": enrichment_payload}
            )

        # Persist Agent 5 / Agent 6 summary into opportunities
        nba_type = next_action.get("action_type") or "Follow Up"
        nba_goal = next_action.get("action_goal") or next_action.get("talking_point") or ""
        opp_payload: dict[str, Any] = {
            "tenant_id": tenant_id,
            "lead_id": reconciled_lead["id"],
            "stage": "Discovery_Meeting",
            "estimated_value_inr": 75000.0 if track_type == "Rx" else 45000.0,
            "conversion_probability": round(blended_score / 100.0, 4),
            "stall_risk": _map_stall_risk(opp_pred.get("loss_risk")),
            "next_best_action": f"{nba_type}: {nba_goal}".strip(": "),
            "counterfactual_tip": opp_pred.get("recommended_sales_focus") or opp_pred.get("explanation"),
            "last_interaction_at": datetime.now(timezone.utc).isoformat(),
        }
        existing_opps = store._select_rows("opportunities", {"lead_id": reconciled_lead["id"]})
        if existing_opps:
            opp_payload["id"] = existing_opps[0]["id"]
            opp_payload["stage"] = existing_opps[0].get("stage", "Discovery_Meeting")
        opp_saved = store.upsert_opportunity(opp_payload)

        rag_text = " ".join(
            part
            for part in [
                org_name,
                raw_entity_type,
                city_zone,
                str(rec.get("relevance_summary") or ""),
                " ".join(str(s) for s in services),
                " ".join(str(d) for d in departments),
                str(potential.get("recommended_approach") or ""),
                str(next_action.get("talking_point") or ""),
                str(opp_pred.get("explanation") or ""),
            ]
            if part
        )
        rag_engine.index_document(
            store=store,
            org_id=org_id,
            tenant_id=tenant_id,
            source_type="external_lead",
            source_id=reconciled_lead["id"],
            title=f"{org_name} ({raw_entity_type})",
            content=rag_text,
            metadata={
                "lead_id": reconciled_lead["id"],
                "track_type": track_type,
                "priority": priority,
                "website": website,
            },
        )

        persisted_leads.append(
            {
                **reconciled_lead,
                "deduplication_action": "updated_existing" if dup is not None else "created_new",
                "stage": opp_saved.get("stage", "Discovery_Meeting"),
                "stall_risk": opp_saved.get("stall_risk", "Low"),
                "estimated_value_inr": opp_saved.get("estimated_value_inr", 0.0),
                "assigned_rep_name": (
                    rep_info["rep_name"]
                    if rep_info
                    else enrichment_payload["assignment"].get("assigned_rep_name")
                ),
            }
        )

    errors_list = list(upstream_response.get("errors") or [])
    summary_obj = upstream_response.get("summary") or {}
    status_str = str(upstream_response.get("status") or ("completed" if persisted_leads else "empty"))
    msg = (
        upstream_response.get("message")
        or ("; ".join(str(e) for e in errors_list) if errors_list else "")
    )
    return {
        "org_id": org_id,
        "status": status_str,
        "message": msg,
        "degraded": status_str.lower() in ("degraded", "failed") or bool(errors_list),
        "count": len(persisted_leads),
        "leads": persisted_leads,
        "summary": summary_obj if isinstance(summary_obj, dict) else {},
        "errors": errors_list,
    }
