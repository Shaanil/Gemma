# External tool import

After a normal web search finishes, choose **Review tool proposal from this source** under a result. Review its name, purpose, URL, inspected excerpt, capabilities, exact operations, required examples, and warnings. Choose **Cancel** or **Test & Create**. The view shows each test's input, expected output, actual output, pass/fail, and runtime error if present. A failed import is never saved; review a new proposal to try again.

## Separate lifecycle

`AgentCore.makeExternalImport` shares the existing `ToolRecipeStore` with a UI-owned `ExternalRecipeImport`. `AgentCore.respond` continues to summarize searches and never calls the importer. Extraction uses the existing local structured Ollama interface, with a separate system instruction and JSON envelope identifying source fields as untrusted data. It does not use the user-request `RecipePlanner.propose` flow, call `ToolRegistry`, or follow links.

`ExternalRecipeProposal` contains the existing `ToolRecipe` plus proposed example tests. Swift validates recipe structure and capabilities and requires 2–6 distinct, bounded test inputs. It constructs an immutable `ExternalRecipeCandidate` with a fresh ID, source snapshot, timestamp, derived capabilities, and application-authored warnings. The source cannot supply approval, capabilities, or an execution policy.

Only `approve(candidateID:)` in the awaiting-approval phase can transition to testing. The **Test & Create** button supplies the displayed candidate's ID. Approval is consumed before suspension; old IDs and repeated approval calls do nothing. Cancellation, replacement, Escape, and a new chat submission invalidate the pending import. Task cancellation is checked before/after extraction, around tests, and before saving. A generation token also blocks late results from dependencies that ignore cancellation.

## Restricted execution and persistence

The allowlist admits calculation and deterministic text processing. Imported model transforms are rejected. Network, filesystem, app launching, shell/process execution, and other side effects have no allowed recipe operations. Capability mapping switches exhaustively over the existing operation enum so additions require an explicit policy decision. Unknown operations fail decoding.

Tests reuse `ToolRecipeRunner`, with policy checked before execution and a model closure that always throws. This is an in-process restricted interpreter, not an OS process sandbox. The runner has no registry or filesystem/network capabilities. Existing input, output, step, template, and calculator limits still apply.

Every expected/actual comparison is exact Swift string equality. There is no model grading or automatic repair. All required tests must finish and pass. Swift then validates the complete proposal and capability policy again, applies any additional application policy, checks cancellation, and calls the existing validating store synchronously without an intervening suspension. Failed tests, runtime errors, changed policy, cancellation, name conflicts, and store errors never produce a successful import.

Examples and expected outputs are model/source proposals, not independent proof of correctness. The preview explicitly asks the user to review them. Passing examples demonstrate those cases only. Only the search excerpt is inspected; this feature does not fetch the complete webpage. No candidate or test report is persisted before approval; on success only the existing recipe definition is saved.

## Testing seams

Extraction, restricted execution, an additional policy check, and the store are injectable. The built-in policy cannot be replaced by the additional check. Extraction's structured request also accepts a fixture closure so envelope and injection boundaries can be tested without Ollama. Production uses the restricted runner; execution injection is trusted application/test code, never source data.

`ExternalRecipeImportTests` covers malformed/valid proposals, unknown operations, capability rejection, injection and false approval claims, no execution/persistence before approval, rejection, repeated/stale approvals, test mismatches and runtime errors, successful persistence, cancellation, and revalidation. Existing search and recipe tests remain applicable.
