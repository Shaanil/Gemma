# Verification — 19 September 2026

- Baseline build passed before implementation.
- 14 unit/integration tests passed using Xcode's macOS test runner. Web-provider requests use a URLProtocol fixture, not a live key.
- A separate executable ran the production AgentCore against the installed `qwen3:1.7b` through local Ollama:
  - `What's 17.5% of 8950?`: `1,566.25`, first/result time 0.010 seconds; no model call.
  - `What date is next Friday?`: `Friday, 25 September 2026`, 0.015 seconds; no model call.
  - `Explain DNS simply.`: a correct 306-character explanation, first token 2.537 seconds, total 6.144 seconds.
- These are single-run measurements, not representative latency percentiles. UI drawing time and whole-system memory usage are not included.
- Installed application lookup was checked against Safari and Calculator. Safari's symlink initially failed discovery and was fixed; both now resolve to one unique installed application.
- The built app launched and logged successful Option–Space registration. The computer-use service timed out while inspecting Gemma, so actual global key delivery, focus, and visual layout are not verified in this run.
- No live Tavily search was made: a user-provided API key is still needed. Missing-key, authentication, rate-limit, bounded-excerpt, invalid-URL, and duplicate-source behavior are tested with fixtures. Keychain saving awaits a real key and signed app verification.

Later phases such as model-selected actions, personal-data tools, and multi-tool planning were not added. This version uses deterministic routing and a single-tool limit.
