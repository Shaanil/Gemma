# Generated tools — 20 September 2026

Gemma can create reusable local recipes from plain-language requests. This extends what users can name and combine; it does not grant new operating-system permissions or turn model output into executable code.

## How it works

1. Existing named tools and built-in commands take the direct route.
2. Common unit conversions, percentage adjustments, and text utilities compile to a recipe in Swift.
3. Other tool descriptions go to local `qwen3:1.7b` with a constrained JSON schema. One repair attempt is allowed.
4. Swift checks names, operation types, formula syntax, template references, limits, and dependencies.
5. If supplied input is available, the recipe must execute successfully before it is saved. Otherwise Gemma saves the definition and explains how to invoke it.
6. Later invocations reuse the validated definition without calling the planner.

Recipes contain at most three steps. Each step after the first must consume the preceding result. Operations are calculation, local text transformation, uppercase/lowercase, line sorting, line deduplication, word/character counting, and ASCII slug creation. The planner can select and compose these operations but cannot introduce another executable operation.

Saved definitions live under `generatedToolRecipes.v1` in the app's local preferences (maximum 50). Invocation inputs and results are not separately persisted. Descriptions may themselves contain user-provided text, so avoid putting secrets in a tool definition. Input provided after a colon is excluded from model recipe planning. Definitions are revalidated at load time and on each execution.

`my tools` lists saved definitions. `forget tool NAME` removes a definition. A conflicting name is not overwritten automatically.

## Examples

- `Convert 25 Celsius to Fahrenheit` → 77; creates `celsius-to-fahrenheit`.
- `celsius-to-fahrenheit 100` → 212 without model inference.
- `Create a tool called tidy that removes duplicate lines then sorts them`.
- `tidy: zebra` followed by pasted lines → deduplicated, sorted text.
- `Create a tool called vat that adds 18 percent tax to a price`; `vat 100` → 118.
- `Create a tool called study-cards that turns notes into five question and answer flashcards`; `study-cards: YOUR NOTES` → a local transformation.

## Verification and limits

Live testing initially caught model mistakes: missing placeholders, invented example input, duplicate transformations, and a formula that computed tax rather than price including tax. Common cases now compile directly, definitions never use invented example inputs, duplicate steps using the original input are removed, and a single writing step preserves the user's stated constraints. These checks improve reliability but do not prove arbitrary generated formulas or text are semantically correct.

Live checks returned 77 for 25 °C, 25.4 for 10 inches, and generated a study-card tool that produced five question-and-answer cards from supplied networking notes. Common creation took about 1–12 ms in individual runs; model recipe generation took about 4–5 seconds, before transformation time. These are single-run timings.

Requests requiring reminders/calendar, arbitrary files, shell execution, messaging, or other unconnected services receive a practical next step. They are not reported as completed actions. Search and installed-app launching retain their existing direct commands and boundaries.
