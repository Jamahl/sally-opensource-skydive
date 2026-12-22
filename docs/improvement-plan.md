# Sally improvement plan

Reviewed against 0.30.0 (commit a670c12). This merges two independent reviews of the [project overview](project-overview.md) and the code.

**How far to trust this.** The parser, planner loop, approval rules and screen-revision logic were compiled and run on Linux. Everything that touches macOS (Accessibility, speech, capture, model speed) was read, not run. Millisecond figures come from this repo's own benchmark notes unless marked as an estimate.

## Recommendation

Make Sally fast and predictable for a narrow set of commands before making it smarter. In order:

1. Record timing and outcome for every command.
2. Offer hold-to-talk, and close the safety gaps below.
3. Delete the continuous background screen capture.
4. Take the 19 GB model out of the path for single-step requests.

**Strongest argument against this:** the intended user may need always-on, hands-free control. Hold-to-talk is then the wrong default, and the work shifts to a wake word and better detection of when someone has finished speaking.

## Where 10x is available

| What | Now | Change | After | Status |
| --- | --- | --- | --- | --- |
| Model time for a single-step request | At least 2 calls to the big model at 847 ms each, about 1,700 ms | Route to the small fine-tuned model and skip the second "am I done?" call when the result is verified | 13–15 ms, over 100x | Shown for 13 browser actions. Coverage of the other tools is unproven. |
| Screen captures while idle | About 170–200 a minute | Capture only when a command needs it | 0 | Clear from the code. Battery saving needs a Mac. |
| Accessibility lookups after speech ends | Up to 2,000 controls, capped at 1.2 s | Keep the list prepared during speech and re-check only the chosen control | About 6–15 | Clear from the code. Time saved needs a Mac. |
| Model memory | About 19 GB | Small router by default, big model optional | About 2 GB or less | Plausible. Accuracy is the risk. |
| Accidental triggers | Any speech can act | Hold-to-talk | Near zero while the key is up | Plausible. No baseline exists. |

**Combined effect.** A single-step request that needs the big model costs about 356 + 1,694 = 2,050 ms in speech and model time, before screen scans and any confirmation. With the small model it is about 370 ms (5.5x). Adding hold-to-talk brings it to an estimated 50–115 ms (18–40x).

### Where 10x is not available

- **Direct commands, speech to action.** Today's median is 356 ms, of which about 320 ms is waiting for silence. Hold-to-talk should give 50–100 ms, or 4–7x. The reviews disagreed here: subtracting the wait leaves 36 ms (10x), but that ignores key-release timing and is unmeasured.
- **Parsing.** It takes about 4 ms, so there is nothing worth gaining.
- **Accuracy.** Nobody has measured how often real spoken tasks succeed. Any multiple would be invented.
- **Swapping the speech recogniser.** Apple's scored best on direct actions in the repo's test (33 of 36).

## Defects found

### Wrong or repeated actions

| Defect | Evidence | Fix |
| --- | --- | --- |
| The overview's own correction example fails. "Click the first… actually the second link" becomes a click on a control called "first… actually the second". | Ran the parser | Resolve corrections before parsing, with tests for each form |
| Pauses split commands. "Search for the best", pause, "decision models" searches for "the best" straight away, then sends "decision models" to the planner. | Parser run. Default wait is 320 ms (`SpeechEngine.swift:297`). | Wait 600–700 ms after open-ended search and typing phrases. Join fragments. |
| Speech during a planner task is queued and run afterwards, up to 12 items, even if it was conversation. | `Session.swift:357-364` | Queue only recognised commands |
| After a planner click, any change to visible labels or text counts as proof, including an unrelated ticker. A click that changes nothing visible is reported as unverified after 2 s, which invites a repeat. | `ObservedWindow.swift`, `evidence`; `MacGoal.swift:211-222` | Define the expected result for each action |
| The app is fixed when speech starts, but the window is not. A dialog that appears mid-sentence can receive the click. | `Session.swift:369`, `Target.swift:44` | Fix the window at the start of speech |

### Safety

| Defect | Evidence | Fix |
| --- | --- | --- |
| With Terminal already in front, "type …" then "press enter" can run a shell command with no review. | "Type" has no approval rule (ran it). Return skips review in a focused field (`Session.swift:416`). Not tried on a Mac. | Always review typing and Return in terminal apps |
| "Click merge pull request", "replace", "deploy", "log out" and "block" need no review. | Ran the approval rules | Extend the list, or review anything not known to be harmless |
| Everyday speech acts. Of 66 phrases written for this review, 33 would act at once and 32 would go to the planner. The set deliberately includes short, command-like phrases, so this is not a real-world rate. | Parser run; the wake phrase is optional (`Session.swift:120`) | Hold-to-talk or a required wake word |

### Speed work that defeats itself

- **Prepared controls are thrown away.** Any pixel change marks the prepared list as stale (`LiveWindow.swift:21`, `Session.swift:372`). With an assumed 350 ms capture cycle and a 356 ms wait, the list survived 0% of the time on a moving page and 27% with a blinking caret. Granting Screen Recording can therefore make clicks slower. The code already re-checks the chosen control before pressing, so this rule can go.
- **"Click the second link" never uses prepared work.** It always scans after speech ends (`MacControls.swift:1119`).
- **The big model is loaded at launch only** and is kept for 15 minutes. The first request after that may exceed the 12 s limit, fail, and make the next one fail too (`LocalModel.swift:77-88`). Load time is an estimate.
- **The planner prompt puts the request before the screen contents.** Reversing that would let Sally preload the screen while the user is still talking.

## Corrections to the overview

- **The scores are regression tests.** 102/102 and 291/291 both reproduce, but on phrases the parser was built around. The repo's harder 120-phrase audit gives 45 direct and 75 deferred, and is missing from the results table.
- **847 ms is a best case.** It is one warm call with a 344-byte screen description. A scene with 60 controls and 36 text excerpts is about 10,500 bytes, and even a one-step task makes two calls.
- **The largest known delay is not named.** The repo's own speech notes show the 356 ms wait.
- **Missing topics:** accidental triggers, the 19 GB requirement, installation, and who the product is for.
- **Priority 2 is too early.** A richer screen model should wait for data on which failures are common.

## Ranked work

| # | Change | Size | Done when |
| --- | --- | --- | --- |
| 1 | Timing and outcome log for each command, with no private content | S | Every failure names the stage that failed |
| 2 | Safety fixes, correction parsing, no queued chatter | S | Every example above is a passing test |
| 3 | Hold-to-talk, plus longer waits after open-ended phrases | S–M | Split commands and accidental triggers are measured on recorded human speech |
| 4 | Remove continuous capture and the pixel-change rule | S | No idle captures; prepared controls are used in at least 90% of named clicks |
| 5 | Prepare numbered links during speech | S | Post-speech lookups fall below 20 |
| 6 | Extend the small model to more tools, with rules extracting names and values | M–L | It handles 80% of single-step requests with no added wrong actions |
| 7 | Automated tests on every push, and a signed download | M | A new user can run Sally without building it |

Item 7 is cheap to start. With `ScreenLayout`, `VisionRouter`, `Glimmer` and their tests excluded, the core builds on Linux and 98 tests pass.

**Worth a short experiment:** browsers expose a built-in accessibility search (`AXUIElementsForSearchPredicate`). It might find a control in one request instead of walking the page. Bug reports suggest it is unreliable, and it has not been confirmed here.

**Stop work on** the Gemma second opinion, the extra vision models, Learn Mode and site-specific rules until the first 50-task measurement shows they matter.

## Product position

- **Apple's Voice Control is the real competitor.** It is free, built in and works across apps. Sally has to win on natural phrasing, speed and recovery.
- **When models get cheaper, the planner stops being an advantage.** Competitors will have the same models. What lasts is fast, checked action on the Mac and data on which commands fail for real users.
- **Suggested first user:** people with repetitive strain injury or limited hand use. Their need is frequent and Voice Control is a clear benchmark. This is a judgement, not a researched finding.
- **Cheap test in Australia:** ask 5–10 of these users to try the same 50 tasks with Sally and Voice Control. Continue only if Sally wins on first-attempt success, not just speed.
- **Licensing:** the repo is public but grants no open-source licence, so others cannot safely reuse or contribute to it.

## What would most likely prove this wrong

1. **Users rarely pause mid-command, or cannot hold a key.** Item 3 then drops, and finding the right target matters more.
2. **The small model cannot cover enough requests safely.** The biggest speed gain would then apply only to browser navigation. Test this on unseen phrases before investing in item 6.
