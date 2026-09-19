# Search provider choice

Checked against official documentation on 19 September 2026.

| | Tavily | Brave Search |
| --- | --- | --- |
| Account / key | Required; free signup without a card | Required; credit card required for subscription |
| Starter allowance | 1,000 credits per month; basic search uses one credit | $5 monthly credits, equivalent to 1,000 Search queries |
| Integration | HTTPS POST, Bearer token, JSON results with snippets | HTTPS GET, subscription-token header, JSON results with snippets |
| Content | Search excerpts; optional raw content (disabled in Gemma) | Web snippets and separate content endpoints |
| Rate limits | Plan-specific; handle HTTP 429 | Plan-specific; handle HTTP 429 |
| Privacy | Search query is disclosed to Tavily; local prompts are not | Search query is disclosed to Brave; local prompts are not |

Tavily was selected for no-card onboarding and a simple basic-search response that supplies enough bounded text for a small local model. No comparative relevance benchmark was performed, so this is not a claim that one provider has better search quality. Gemma does not automatically upgrade, buy credits, or retry a rate-limited request.

References: [Tavily pricing](https://www.tavily.com/pricing), [Tavily API](https://docs.tavily.com/documentation/api-reference/endpoint/search), [Tavily rate limits](https://docs.tavily.com/documentation/rate-limits), [Tavily privacy](https://www.tavily.com/privacy), [Brave API](https://brave.com/search/api/), [Brave credit policy](https://api-dashboard.search.brave.com/documentation/resources/help-feedback).
