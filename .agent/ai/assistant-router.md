# Hybrid AI Assistant Router (`AiAgentRouter`)

Located in `lib/core/ai/ai_agent_router.dart` (`aiAgentRouterProvider`). Routes every Hecwa Assistant prompt through a strict 3-layer fail-safe architecture.

---

## Routing Layers

```
User Prompt
   │
   ▼
[Layer 0: < 1 ms, Always On, Offline & Online]
EmergencyRedFlagGate.isEmergency(message)
   ├── TRUE  -> Localized Nearest Emergency Room escalation + Google Maps search
   │            (NEVER calls Cloud, NEVER mentions 1122)
   └── FALSE
        │
        ▼
[Layer 1: Online Cloud Vertex AI] (when isOnline && !preferOffline)
Firebase Function `sehatAssistantChat` (Vertex AI Gemini 3.8 Flash)
   ├── Injects profile, allergies, conditions, active meds, 6-turn history
   ├── Mirrors any extracted `vitalLogged` to SQLite + computes VitalTrendEvaluator delta
   ├── Enriches `careNavigation` via `PlacesService.findNearbyCare`
   └── On timeout/error -> Seamless automatic failover to Layer 2
        │
        ▼
[Layer 2: Offline / Failover Engine]
   ├── 2a. HealthTopicGuard.isClearlyOffTopic -> Politely declines cricket/coding/politics/movies
   ├── 2b. Offline conversational vital parser -> Logs BP/Sugar directly to SQLite sync queue
   ├── 2c. On-Device Gemma 3 (LiteRT-LM) if installed on Android -> Injects SQLite doses & vitals
   └── 2d. Deterministic Local SQLite Clinical Responder -> Next pending dose, food guide,
           offline care navigation (with English doctor handover note & Maps link), or vault summary
```

---

## Key Guarantees
- Every reply includes `trace` (`List<AgentTraceEntry>`) for transparent progressive-disclosure verification.
- Never displays raw engine names (`Cloud Gemini` / `Offline Gemma`) as a noisy header card above AI replies in the chat UI.
- Never crashes when offline, unauthenticated, or when GCP billing/API is unreachable.
