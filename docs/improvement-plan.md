# Sally improvement plan

Reviewed against 0.30.0 (commit a670c12). This merges two independent reviews of the [project overview](project-overview.md) and the code.

**How far to trust this.** The parser, planner loop, approval rules and screen-revision logic were compiled and run on Linux. Everything that touches macOS (Accessibility, speech, capture, model speed) was read, not run. Millisecond figures come from this repo's own benchmark notes unless marked as an estimate.

## Recommendation

Make Sally fast and predictable for a narrow set of commands before making it smarter. In order:

1. Record timing and outcome for every command.
2. Make always-on listening safe, and close the safety gaps below.
3. Delete the continuous background screen capture.
4. Take the 19 GB model out of the path for single-step requests. Keep it for multi-step work.

**Decided: Sally is always on.** Hold-to-talk was considered and dropped. Two costs follow. The silence wait stays the largest delay for direct commands, and Sally has to work out for itself which speech is meant for it.

**Strongest argument against this order:** Glimmer is the most capable part of Sally, and narrowing its role could make Sally feel less clever. The answer is to narrow only single-step requests, and to measure both routes on the same phrases first.

## Where 10x is available

| What | Now | Change | After | Status |
| --- | --- | --- | --- | --- |
| Model time for a single-step request | At least 2 calls to the big model at 847 ms each, about 1,700 ms | Route to the small fine-tuned model and skip the second "am I done?" call when the result is verified | 13–15 ms, over 100x | Shown for 13 browser actions. Coverage of the other tools is unproven. |
| Screen captures while idle | About 170–200 a minute | Capture only when a command needs it | 0 | Clear from the code. Battery saving needs a Mac. |
| Accessibility lookups after speech ends | Up to 2,000 controls, capped at 1.2 s | Keep the list prepared during speech and re-check only the chosen control | About 6–15 | Clear from the code. Time saved needs a Mac. |

**Combined effect.** A single-step request that needs the big model costs about 356 + 1,694 = 2,050 ms in speech and model time, before screen scans and any confirmation. With the small model it is about 370 ms (5.5x). The shorter silence wait described below does not help here, because it applies only to commands Sally already recognises without a model.

### Where 10x is not available

- **Direct commands, speech to action.** Today's median is 356 ms, of which about 320 ms is waiting for silence. Always-on listening cannot remove that wait, only shorten it. Using the existing 160 ms wait for every complete command would give about 196 ms (1.8x, estimated). Today only 22 exact phrases get it (`SpeechEngine.swift`, `shortCommands`).
- **Model memory.** An earlier version of this plan said 19 GB could fall to 2 GB. That holds only if Sally drops its planner. The best-supported smaller planner is about 7 GB, a 2.6x saving.
- **Accidental triggers.** No baseline exists, so no multiple can be claimed.
- **Parsing.** It takes about 4 ms, so there is nothing worth gaining.
- **Accuracy.** Nobody has measured how often real spoken tasks succeed. Any multiple would be invented.
- **Swapping the speech recogniser.** Apple's scored best on direct actions in the repo's test (33 of 36).

## Defects found

### Wrong or repeated actions

| Defect | Evidence | Fix |
| --- | --- | --- |
| **Fixed.** The overview's own correction example failed. "Click the first… actually the second link" becomes a click on a control called "first… actually the second". | Ran the parser | Resolve corrections before parsing, with tests for each form |
| **Partly fixed.** Search and typing phrases, and phrases ending mid-sentence, now wait 0.65 s. A longer pause still splits them, and fragments are not joined. Pauses split commands. "Search for the best", pause, "decision models" searches for "the best" straight away, then sends "decision models" to the planner. | Parser run. Default wait is 320 ms (`SpeechEngine.swift:297`). | Wait 600–700 ms after open-ended search and typing phrases. Join fragments. |
| Speech during a planner task is queued and run afterwards, up to 12 items, even if it was conversation. | `Session.swift:357-364` | Queue only recognised commands |
| After a planner click, any change to visible labels or text counts as proof, including an unrelated ticker. A click that changes nothing visible is reported as unverified after 2 s, which invites a repeat. | `ObservedWindow.swift`, `evidence`; `MacGoal.swift:211-222` | Define the expected result for each action |
| The app is fixed when speech starts, but the window is not. A dialog that appears mid-sentence can receive the click. | `Session.swift:369`, `Target.swift:44` | Fix the window at the start of speech |
| **Fixed.** Sally's planner could answer the same request differently each time. Ollama makes the model write its reply fields in the order the request lists them, and Sally listed them in a random order. | Three requests in each of 12 launches used all six possible orders (run on Linux). With Gemma 4 12B, one request gave `open` in two orders and `folder`, the right answer, in another. | The order is now always tool, control, value (`PlannerPrompt` in `Glimmer.swift`), with a test. The older `plan` and visual `locate` calls still use a random order. |

### Safety

| Defect | Evidence | Fix |
| --- | --- | --- |
| **Fixed**, except for terminal panels inside other apps such as code editors. With Terminal already in front, "type …" then "press enter" can run a shell command with no review. | "Type" has no approval rule (ran it). Return skips review in a focused field (`Session.swift:416`). Not tried on a Mac. | Always review typing and Return in terminal apps |
| **Fixed for these labels.** "Click merge pull request", "replace", "deploy", "log out" and "block" need no review. | Ran the approval rules | Extend the list, or review anything not known to be harmless |
| Everyday speech acts. Of 66 phrases written for this review, 33 would act at once and 32 would go to the planner. The set deliberately includes short, command-like phrases, so this is not a real-world rate. | Parser run; the wake phrase is optional (`Session.swift:120`) | See [Always-on listening](#always-on-listening) |

### Speed work that defeats itself

- **Fixed for named clicks, fills and focus; not yet timed on a Mac.** **Prepared controls are thrown away.** Any pixel change marks the prepared list as stale (`LiveWindow.swift:21`, `Session.swift:372`). With an assumed 350 ms capture cycle and a 356 ms wait, the list survived 0% of the time on a moving page and 27% with a blinking caret. Granting Screen Recording can therefore make clicks slower. The code already re-checks the chosen control before pressing, so this rule can go.
- **"Click the second link" never uses prepared work.** It always scans after speech ends (`MacControls.swift:1119`).
- **The big model is loaded at launch only** and is kept for 15 minutes. The first request after that may exceed the 12 s limit, fail, and make the next one fail too (`LocalModel.swift:77-88`). Load time is an estimate.
- **The planner prompt puts the request before the screen contents.** Reversing that would let Sally preload the screen while the user is still talking.

## Always-on listening

The microphone stays on and no key or wake word is needed for ordinary commands. What changes is how sure Sally must be before it acts:

| What Sally heard | What happens |
| --- | --- |
| A complete, harmless command, such as "scroll down" or "new tab" | Acts at once, after a 160 ms wait |
| A command that sends, deletes, buys, publishes or runs something | Asks for "confirm", as it does now, with the gaps above closed |
| Speech that is not a recognised command | Ignored unless it starts with "Hey Sally" or follows a Sally reply within a few seconds. Today it goes to the planner. |
| An open-ended phrase, such as "search for the best" | Waits 600–700 ms for the rest |

**The cost:** a natural request that Sally does not recognise will need "Hey Sally" in front. Measure how often that annoys people against how often it prevents a wrong action.

**Test:** play two hours of ordinary conversation, calls and video near the Mac and count actions taken. The suggested target is no consequential actions and fewer than one harmless action an hour.

## Which model does what

A smaller model should not replace Glimmer everywhere. It should take the requests that need one decision.

| Job | Model | Download | Why |
| --- | --- | ---: | --- |
| Choose one action from a fixed list, without seeing the screen | The existing FunctionGemma 270M router, retrained for more actions | [301 MB](https://ollama.com/library/functiongemma) for the standard tag; the training build is larger | Already 13–15 ms in this repo. Rules extract the names and values. |
| Choose one action or control from what is on screen | Glimmer for now. `gemma4:12b-it-qat` did poorly in a first test | [7.2 GB](https://ollama.com/library/gemma4/tags) | The 12B has the best published evidence at its size for a similar job, but got 21 of 52 right with Sally's instructions. |
| Multi-step tasks and questions about the screen | Glimmer 1.5 | [19 GB](https://ollama.com/library/muse-glimmer-1.5) | Keep. It is the most capable model Sally has. |

### Evidence

[A 2026 study of a home-automation assistant](https://arxiv.org/pdf/2610.09021) tested the same job: turn a request and a list of real devices into the right action, or do nothing if the device is not there. It used 116 cases, and did not test Glimmer.

| Model | Correct | Acted when it should have done nothing |
| --- | ---: | ---: |
| Qwen 3.5 2B | 62.1% | 66.7% |
| Qwen 3.5 4B | 50.9% | Rarely, but it also did nothing on 72.7% of valid requests |
| Gemma 4 E2B | 56.0% | 87.2% |
| Gemma 4 E4B | 81.9% | About 21% (counted from the paper's sub-groups) |
| Gemma 4 12B | 95.7% | About 5% (counted from the paper's sub-groups) |

The device list there was over 20,000 tokens. Sally's largest is about 3,000, so the smaller models may do better here. That is a reason to test them, not to assume it.

- **Avoid Gemma 4 E4B as the default.** Its download is only 1.1 GB smaller than the 12B, and it acted wrongly far more often. An always-on app cannot afford that.
- **Worth one benchmark run:** [LFM3 1.7B](https://ollama.com/library/lfm3), about 1.1 GB and built for tool calling. No comparable accuracy result was found, and it has its own licence.
- **Memory:** the development Mac is an M5 Pro with 48 GB, so Glimmer (19 GB) and the 12B (7.2 GB) should both stay loaded. That is about 26 GB. In a Linux test the 12B grew to 13.9 GB over a few dozen requests, which would make it about 33 GB. Memory is therefore not a reason to replace Glimmer on this Mac. Speed and accuracy decide it. Memory matters again only if Sally ships to people with smaller Macs.

### First test with Sally's own requests

`gemma4:12b-it-qat` was run on Linux with Sally's planner instructions, on 72 of the benchmark's 104 requests. The 32 full-screen requests were not run, and neither was Glimmer.

| Requests | Right | Did nothing | Wrong action |
| --- | ---: | ---: | ---: |
| Small screens (52) | 21 | 26 | 5 |
| Item not on screen (20) | 15 | – | 5 |

- **It is not a drop-in replacement for Glimmer.** Sally would have asked for confirmation before 8 of the 10 wrong actions.
- **About half of the idle results were format slips.** It often chose the right action but filled in the ID or text field incorrectly, so Sally rejected it. Re-scoring the same replies with those slips repaired gives 35 of 52 right and 7 wrong. This was worked out after seeing the replies, so it needs a fresh test.
- **Field order made little difference overall.** Three orders gave 21, 21 and 23 right on small screens.

Keep Glimmer unless the comparison below shows otherwise on the Mac.

### Prompt size matters as much as model size

Models read the screen description before they answer. Published Mac figures for reading speed are about [650 tokens a second for Gemma 4 E4B on a base M4](https://latlas.dev/en/benchmarks/mac-mini-m4-24gb), [227 for the 12B on an M4 Pro](https://omlx.ai/benchmarks/performance/a4cpsa8e) and [540 for the 12B on an M4 Max](https://omlx.ai/benchmarks/performance/a15cnaop).

At those speeds a full 3,000-token screen would take the 12B about 13 seconds on an M4 Pro, or 5.6 on an M4 Max, if nothing is already loaded. Glimmer is about 2.3 times larger, so it should be slower still and could pass Sally's 12-second limit. These are estimates from other people's machines and software, and none is for the M5 Pro this project uses. Measure there before relying on them.

So before changing models:

1. Send the 10–15 most relevant controls, not 60.
2. Put the screen before the request, so it can be loaded while the user is speaking.
3. Skip the second "am I done?" call when the result is already verified.

### How to decide

```sh
OLLAMA_HOST=127.0.0.1:11437 ollama pull gemma4:12b-it-qat
zsh Scripts/intent-bench.sh --compare gemma4:12b-it-qat
```

This gives both models the same 104 requests, instructions and output format, and scores what Sally would do after its own checks. The 12B passes only if it makes no more wrong actions than Glimmer, gets at least as many requests right, and is at least twice as fast on full screens. The second rule matters because a model that never acts also makes no wrong actions.

What it does not cover: only the first decision is scored, not multi-step tasks, screenshots or speech. The requests are invented and typed. With 104 of them, a gap of one or two is not a real difference.

## Corrections to the overview

- **The scores are regression tests.** 102/102 and 291/291 both reproduce, but on phrases the parser was built around. The repo's harder 120-phrase audit gives 45 direct and 75 deferred, and is missing from the results table.
- **The 11/12 and 847 ms planner results need re-running.** They were measured while the reply order was random (see Defects).
- **847 ms is a best case.** It is one warm call with a 344-byte screen description. A scene with 60 controls and 36 text excerpts is about 10,500 bytes, and even a one-step task makes two calls.
- **The largest known delay is not named.** The repo's own speech notes show the 356 ms wait.
- **Missing topics:** accidental triggers, the 19 GB requirement, installation, and who the product is for.
- **Priority 2 is too early.** A richer screen model should wait for data on which failures are common.

## Ranked work

| # | Change | Size | Done when |
| --- | --- | --- | --- |
| 1 | **Built, needs a Mac run.** Timing and outcome log for each command, with no private content (`zsh Scripts/command-report.sh`) | S | Every failure names the stage that failed |
| 2 | **Safety fixes and corrections built.** Queued chatter is still open | S | Every example above is a passing test |
| 3 | Always-on rules above: ignore unrecognised speech, shorter waits for complete commands, longer after open-ended phrases | S–M | Split commands and accidental triggers are measured on recorded human speech |
| 4 | Remove continuous capture. **The pixel-change rule is gone for named controls** | S | No idle captures; prepared controls are used in at least 90% of named clicks |
| 5 | Prepare numbered links during speech | S | Post-speech lookups fall below 20 |
| 6 | Shrink the planner prompt, benchmark `gemma4:12b-it-qat` against Glimmer, then extend the small router to more actions | M–L | Small models handle 80% of single-step requests with no added wrong actions |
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

1. **Always-on listening keeps misfiring.** If ordinary conversation still triggers actions after item 3, Sally will need "Hey Sally" for everything, or a model trained to tell commands from conversation.
2. **The small model cannot cover enough requests safely.** The biggest speed gain would then apply only to browser navigation. Test this on unseen phrases before investing in item 6.
