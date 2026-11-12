# Gemma

A minimal macOS menubar assistant. Type a request and get a result. Qwen 3 1.7B handles language; small Swift tools handle deterministic work.

Start Ollama with `qwen3:1.7b` installed, then run the Gemma scheme in Xcode.

- Click the menubar sparkle or press **Option–Space**.
- As you type a recognized action, the sparkle changes into its tool icon; nothing runs until you press **Return**.
- Type a question and press **Return**.
- Press **Return twice within 350 ms** to search the typed text on Google in your default browser. Single Return waits briefly to distinguish the two actions.
- Right-click (or Control-click) the menubar sparkle and choose **Quit Gemma** to exit.
- Use the small grid button or type **/tools** to browse built-in commands and saved tools. Use arrow keys and Return to choose one, then add your input.
- Type **/history** to review and reuse your last 50 typed requests, or press **Up Arrow** from the prompt. History stays on this Mac and can be cleared from the history view.
- Click the clipboard button before Return to include the current clipboard with the prompt. Use `{{clipboard}}` in a prompt to place the copied text exactly there.
- Type **workflows** to see practical Mac + LLM usage patterns.
- Use **Stop** or **⌘.** to cancel an answer, and **Copy answer** to copy the result.
- The answer appears below. Select text to copy it.
- Edit the question and press Return to replace the answer.
- Press **Escape** or click outside to dismiss the launcher.

Each question is independent. The last 50 prompts you type are stored locally for reusable request history; clipboard-expanded content and answers are not added to that history. Generated tool definitions are also saved locally, while their inputs and outputs are not. There is no conversation transcript or permanent toolbar. Local generation goes to Ollama at `127.0.0.1:11434` using `qwen3:1.7b`.

## Try it

| Request | What happens |
| --- | --- |
| Explain DNS simply. | Streams a local answer. |
| What's 17.5% of 8,950? | Swift calculates 1,566.25 without model inference. |
| (12 + 8) / 4 | Calculates 5. Supports +, −, ×, ÷, parentheses, and percent. |
| What date is next Friday? | Uses the Mac's calendar and time zone; “next” means the next occurrence, strictly after today. |
| What time is it? | Reads the current local time. |
| Open Safari | Opens an installed application by exact name. If it is missing, the local model resolves and opens a validated official HTTPS website. |
| Play Superstition | Searches your Music library and plays the first matching song; falls back to Music search. |
| Message Alex saying I am running late | Finds Alex in Contacts and opens Messages with the recipient and message text filled in for review. `msg` also works. |
| Email alex@example.com subject Notes saying Here are the notes | Opens a Mail draft with recipient, subject, and body. |
| Call Alex | Searches Contacts for Alex, then opens the Mac call handoff using the saved phone number. |
| Send this to Alex | After copying a Finder file or web link, prepares it for Alex in WhatsApp. Links are filled in; copied files remain ready to paste. |
| Make a temp file for verify the release | Creates a Markdown action note in `.gemma-actions` when running from this source tree. |
| Terminal run tests | Creates an action note and opens Terminal in the action workspace. |
| Explain this, with clipboard on | Sends the copied text along with the prompt. |
| Workflows | Shows practical loops for clipboard work, Mac actions, task cycles, and reusable tools. |
| What happened with Apple today? | Retrieves web excerpts, summarizes locally, and shows source links. |
| Search the web for today's major AI news | Explicit web search. |

## Mac-native actions

Gemma routes common Mac requests through native tools before involving the model: Music playback, Messages drafts, Mail drafts, call handoff, Terminal workspace setup, temporary action files, app launching, date/time, calculation, and web search. Communication tools open drafts or handoff screens instead of silently sending, so natural-language mistakes still get a human review step.

Music and Terminal automation use Apple Events. Messages and calls search the Contacts database first and require Contacts permission. Small spelling mistakes use the uniquely closest contact; weak or tied matches are not used. A signed build may ask for permission the first time; allowing it lets Gemma control Music playback, open a Terminal command window, or find a contact before opening a message draft or call handoff. If automation is denied, Gemma falls back to opening the relevant app or action folder where possible.

When running from this source tree, action notes are written to `.gemma-actions/`. In a packaged app outside the project, Gemma writes them under Application Support instead.

## Human + Gemma loop

Gemma is most useful when the human and assistant keep a clean split of responsibility:

- The human provides intent, judgment, credentials, and final approval.
- Gemma prepares drafts, explains copied context, routes safe Mac actions, creates action notes, and suggests the next validation step.
- For larger goals, use `build a task cycle for ...` so Gemma can split the work into sub-workstreams, action steps, checks, and the next command.
- For repeated work, create a reusable tool instead of asking the model to improvise each time.

This keeps the assistant fast and helpful without pretending it can secretly operate every private app or complete risky actions without review.

## Free web-search setup

Web search uses [Tavily](https://www.tavily.com/pricing), which offers 1,000 free credits per month without a credit card. A free account/API key is required. Gemma requests basic search (one credit), three results, and no cloud-generated answer or raw pages. Stay on the free plan; Gemma does not subscribe or upgrade your account. Queries are sent to Tavily and are subject to its [privacy policy](https://www.tavily.com/privacy). Other questions stay local.

Type **configure web search**, follow the link to create your account, and paste the API key into Gemma's secure field. It is saved in macOS Keychain, never in project files or logs. Use a signed Xcode build for Keychain access. The same command replaces a key. No key is bundled with the application.

The setup form also appears automatically for the first web request. Once saved, that request is retried. With Ollama offline, successful searches still display their excerpts and source links. Without a key, Gemma reports that setup is needed instead of inventing current information.

## Architecture and limits

`ChatStore` owns presentation, cancellation, and optional clipboard inclusion. `AgentCore` first checks saved-tool invocations and management commands, then routes built-in requests through `AgentRouter`. Built-in routes execute at most one registered tool. Calculator, date/time, Mac actions, and app commands use no inference. Local answers use one generation; search uses one request followed by one local summary.

For new calculations, conversions, text operations, or explicit tool-creation requests that have no built-in route, `RecipePlanner` first compiles common conversions, percentage adjustments, and text utilities directly. Other recipes use local JSON-schema-constrained generation with at most one repair attempt. Swift validates the recipe before running or saving it. A recipe has at most three steps and never executes source code, shell commands, downloads, or model-generated app actions. The model can still produce an incorrect formula or transformation; validation checks structure and allowed operations, not universal correctness. Check important results.

`ToolRegistry` rejects unknown tools and unexpected arguments. Most tools keep a 500-character argument limit; draft/action tools opt into longer bounded input. The calculator parses a bounded arithmetic grammar without evaluating code. App commands first resolve exact names in standard Applications directories. If the app is missing, the local model may suggest its official homepage; Gemma opens it only when it is a public HTTPS URL. Arbitrary paths and unrestricted shell commands are unavailable. An ambiguous app name produces an error.

Web-provider code is replaceable through `SearchProvider`. Search results are bounded to three sources with 900-character excerpts. Only HTTP(S) links are shown. Normal search content only enters final generation and cannot trigger tools. A separate **Review tool proposal from this source** action offers an untrusted preview; importing requires **Test & Create**, restricted deterministic tests, and revalidation before saving. See [external tool import](docs/external-tool-import.md). Summaries may still be inaccurate; the original sources remain available. Search uses a 15-second timeout and does not automatically retry paid API requests.

The model receives a 4,096-token context budget and generates up to 512 tokens for answers (700 for a recipe). Requests are limited to 12,000 characters; a new submission cancels the previous task. Recipe creation uses zero to two planning calls; each text-transformation step uses one more call. Reusing calculation/text-utility recipes requires no planning call. Debug logs contain built-in tool names and durations, not questions, credentials, or source content.

Natural-language routing covers common commands and freshness questions, not every wording. Use explicit `search for …`, `calculate …`, `open …`, `play …`, `message NAME saying …` (or `msg NAME: …`), `email ADDRESS subject SUBJECT saying …`, `call …`, `make a temp file for …`, or the date/time examples above when needed. File access beyond action notes, calendar, reminders, and weather APIs still need native integrations; generated recipes cannot invent those capabilities or permissions.

## Automatically created tools

Try these requests:

- `Convert 25 Celsius to Fahrenheit` — build a reusable conversion and run it with 25.
- `Create a tool called tidy that removes duplicate lines then sorts them` — create a two-step tool.
- `Create a tool called polish that rewrites text professionally` — create a local language transformation.
- `tidy zebra` or `run tidy: YOUR TEXT` — run a saved tool. Multiline input can be pasted after the name.
- `my tools` — list the saved names, descriptions, and invocation syntax.
- `forget tool tidy` — remove that tool definition.

Direct local text commands also work: `uppercase: hello`, `count words: some text`, and `deduplicate: YOUR LINES`. Text after the colon is input data and cannot select or rename a tool. Questions about tools remain ordinary questions. Requests without input ask for it before creating anything.

Tool names use lowercase letters, digits, and hyphens. Recipes accept one input string and support numeric calculation, local text transformation, upper/lowercase, sorting lines, deduplicating lines, counting whitespace-separated words, counting characters, and creating ASCII slugs. Steps refer only to the original input or the previous result. Recipes are revalidated when loaded and before every execution. At most 50 definitions are kept; conflicting names require an explicit removal or a new name.

Creation alone saves a definition without inventing test input. When the request includes input, execution must succeed before saving. An unsupported request should lead to a specific next step or request for missing information, never an invented successful action. This is automatic composition of local capabilities, not unrestricted self-modifying software.

## Verification

Run `xcodebuild -scheme Gemma -only-testing:GemmaTests test`. Tests cover the demo routes, calculator validation, calendar boundaries, tool validation, local-only behavior, source handling, missing keys, provider errors, and source URL filtering. Provider tests use fixtures; a real web-search smoke test requires your API key.
