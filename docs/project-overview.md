# Project Overview

Sally aims to let people operate a Mac by speaking naturally, at the pace they would normally use a mouse and keyboard. It should understand what the user means in the current situation, carry out the action locally and check the result. A user should be able to recover from a mistake by speaking again.

**Our next priority is getting the right target on the first attempt.** Sally 0.30.0 can already perform many individual actions. Reliability still depends on which app is active, how it exposes controls, what changed during speech and how precisely the user describes the target.

**Copy My Workflow** turns a reviewed demonstration into up to 12 direct actions under one phrase. Measure successful replay after window and page changes, how many steps need manual repair and time from phrase to completion. Keep unsupported actions visible during review. Optional recordings and local tool preferences remain separate from saved workflows.

## What success looks like

Imagine saying “open the first article in Newest”, then “highlight the second sentence of the third paragraph and copy it”. Sally should distinguish the section from the main feed, open the headline, wait for the article, skip captions and bylines, select the requested sentence and verify the copy. If a banner appears, “get rid of that” should dismiss the banner without accepting an offer or clicking through to the page behind it.

This is a proposed acceptance test. The aim is to pass it on unfamiliar sites, with different wording, without a rule for each site. The same principles should apply to Finder, media players and unfamiliar native apps. When a target is genuinely ambiguous or macOS blocks access, Sally should explain the specific obstacle.

## What the evidence says

Results below come from the 0.30.0 development run on one Mac. Each test covers a different part of the system.

| Test | Result | What it tells us |
| --- | --- | --- |
| Direct command scenarios | 291/291 matched | Known phrases reached the expected parser result. Speech and execution were outside the test. |
| Interaction benchmark | 102/102 matched, median 3.87 ms and p95 15.01 ms | Direct interpretation is fast on these cases. Total time from speech to action remains unmeasured here. |
| Glimmer desktop decisions | 11/12 expected first choices, median 847 ms | A local model can choose useful tools. The small synthetic sample says little about completing a live task. |
| Isolated Chrome window | Menu discovery, positioning and four exact-name gestures passed | Focus changes interrupted the separate model-driven run. We still need a complete microphone-to-result test. |
| Temporary files | 500 operations across five types, median 1.15 ms | This checks repeated filesystem operations. The goal of 500 distinct user tasks remains open. |

For reproduction, see the [scenario audit](../Scripts/ScenarioAudit.swift), [interaction benchmark](../Scripts/interaction-bench.sh), [desktop decision benchmark](../Scripts/intent-bench.sh) with `--desktop`, [Chrome fixture](../Scripts/ScreenBench/desktop.sh) and [file benchmark](../Scripts/desktop-bench.sh). The Chrome fixture moves the pointer and needs focus.

## Where we expect the largest gains

| Priority | Work remaining | How we will know it helped |
| --- | --- | --- |
| 1. Measure the whole interaction | Connect speech, interpretation, target selection, dispatch and verification timings under one request ID. Record failure categories without saving private content by default. | A failed command can be traced to the first stage that went wrong. We can compare speed and correctness on the same tasks. |
| 2. Understand what belongs together | Combine Accessibility, visible text, pointer position, focus and window order. Associate a byline with its headline, a label with its field and a Cancel button with its dialog. Discard stale targets after navigation, scrolling or a new overlay. | Sally selects the right object on unfamiliar layouts and stops when the target is covered or gone. |
| 3. Prepare while listening | Rank likely controls during speech. Keep direct commands fast. Cancel obsolete predictions when the user corrects themselves or starts another command. Recheck the final choice against the live screen. | “Click the first… actually the second link” performs exactly one click. Fewer requests wait for inference after speech ends. |
| 4. Verify and recover | Define success for each action, such as the expected URL, selected text or active folder. Retry observation when an app is slow. Replan only when the previous effect is understood. | Sally detects a failed action without duplicating a paste, submission or file move. |
| 5. Expand across apps | Test app-specific Back and Pause controls, nested menus, drag destinations, multi-display dialogs and follow-ups such as “the one underneath”. Use reviewed recordings from Copy My Workflow to identify recurring failures. | Improvements generalize to held-out apps and layouts. Track how often the user has to repeat or correct a command. |

## Where we would spend less time

- **Adding a model call to every command.** The timing results cover different tasks, so they cannot establish a speedup ratio. They do justify preserving the direct path for an unambiguous target.
- **Collecting endless synonyms and website exceptions.** A new phrase can fix one example. A reusable distinction between browser Find, site search and a focused input can fix a whole class of mistakes.
- **Running full-screen vision inference on every frame.** First measure which targets remain unresolved after native controls and text recognition. Compare targeted image crops on those cases, including battery and memory cost.
- **Fine-tuning on unreviewed recordings.** A recording can include exploration, corrections and unrelated actions. Extract the goal, relevant screen state, intended action and verified outcome before treating it as training data.
- **Optimizing parser milliseconds in isolation.** First measure the time spent waiting for speech to finish, finding targets, loading a model and waiting for the app to respond.

## What we need to research

| Question | Next experiment | Decision criterion |
| --- | --- | --- |
| Which speech recognizer works best in real use? | Replay the same consented microphone clips through Apple, Gemma and challengers. Include accents, app names, pauses, corrections, dictated text and computer playback. Include playback-only periods. | Compare correct actions, exact dictated values, false activations per hour and time to final speech. See the [speech experiments](../Scripts/SpeechBench/README.md). |
| When does vision beat native targeting? | Compare Accessibility and OCR alone against adding a cropped image for icons, logos and custom controls. Include duplicate labels and blocked controls. | Keep the extra step only where it improves verified completion without increasing wrong clicks. |
| Does a small decision model earn its latency? | Replay identical unseen tasks through direct rules, rules plus Glimmer and a small router plus Glimmer. Measure cold starts and warm runs separately. | Prefer the simplest route that improves completion or tail latency without increasing incorrect actions. |
| Can Sally learn from demonstrations? | Compare the current per-app tool counts with reviewed examples and a baseline with learning disabled. Reserve different tasks and apps for evaluation. | Require improvement on unfamiliar tasks, with an option to inspect and forget learned preferences. |
| How much context is useful? | Compare active-window context with additional window positions, focused elements, recent actions and cursor history on cross-window requests. | Keep only context that resolves more references without adding stale actions, unnecessary data retention or noticeable delay. |

## Next milestone

Start with 50 distinct spoken tasks across browsers, Finder, native apps, media players and system dialogs. Include cases where Sally should stop. Run the same tasks on the current build and each candidate change, then expand toward 500 distinct tasks. Keep unseen apps, pages and phrasings separate from development examples.

Report first-attempt verified completion, wrong actions, correct stops, user corrections and median and p95 times from the end of speech to both first action and verified completion. Publish the failures alongside the gains. A faster wrong click counts as a failure.

The earlier [screen awareness plan](../ScreenAwareness.md) and [action coverage audit](../SallyActionAudit.md) explain the original failure cases. Their figures describe older builds and should be remeasured before prioritizing individual fixes.
