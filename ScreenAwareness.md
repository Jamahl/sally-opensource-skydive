# Sally screen awareness plan

Proposed for review against 0.27.0 build 40. The first milestone is a measurable improvement in finding a visible control on the first attempt, including when the page changes mid-command.

## What Sally already knows

LiveWindow samples the active window while listening, with a 300 ms pause between captures. SpeechPreview starts some Accessibility scans and asks for OCR on phrases beginning with click or tap. MacControls can reuse an ordinary snapshot for 1.2 seconds and a planner snapshot for 450 ms. LocalModel can use recent captions for 650 ms. These checks reduce repeated work, but the same window can show a different tab, a scrolled feed or a new dialog within those intervals.

The hypothesis to test is that sharing a current view across these paths will resolve more requests before speech ends. A newer screenshot alone cannot tell Sally that a byline belongs to a headline.

## Start with one interaction

Say “click the article by Satya” while a page shows a byline, a profile link and a separate headline. While the user speaks, group each visible story with its author, headline, section and destination. On the final transcript, select the story's headline. If a donation dialog has appeared, stop before pressing anything underneath it. If the user then asks to dismiss the banner, target the foreground banner's own dismiss control. Re-read the page before handling a follow-up. Never automatically replay a blocked click.

## Delivery sequence

| Milestone | Work | What proves it works |
|---|---|---|
| 1. Measure build 40 | Instrument Session, SpeechPreview, LiveWindow and dispatch with a shared request ID and monotonic timestamps. Compare the final transcript with the intended utterance separately from target selection. | Every failed trial identifies the first failing stage, including missing permissions, stale state, wrong interpretation, wrong target, failed press or failed verification. |
| 2. Share the current view | Introduce one immutable view per active window with a revision number. Combine existing Accessibility controls, recognized text, position, focus, pointer and visible overlays. Keep AX handles local to the Mac adapter. | Run alongside existing decisions without executing predictions. Show how often the correct candidate was ready at speech end, and when an old result was discarded. |
| 3. Understand relationships | Group controls by container, article, row, form, section and dialog. Prefer structural evidence, then geometry. Use role, label, surrounding text and requested scope to resolve references. | Correctly select a headline over an author's profile, a field over its label, and a dialog's Cancel over a page button. Ask a short question on a genuine tie. |
| 4. Use the view during speech | Update candidate rankings on partial speech. Cancel superseded work. Use the final transcript and current revision to commit. Keep direct shortcuts independent. | “Click the first… actually the second link” performs exactly one action. A new command interrupts pending reasoning. |
| 5. Verify and expand | Recheck window, surface, control identity and coverage before dispatch. Check a relevant result after dispatch. Expand from browser and system overlays to native apps, secondary displays and references to other windows. | Verify a changed URL, expanded section, focused field, selected text or dismissed overlay. Report an uncertain result when evidence is unavailable. Never duplicate an uncertain action. |

### Freshness and resource rules

- Refresh on focus, tab, navigation, scroll, layout and overlay changes. Use a low-rate visual check for apps that miss events. Compare regions before repeating OCR. Coalesce updates during scrolling, discard outdated work and prioritize the newest stable view.
- Track visible windows, display coordinates and overlay ownership separately from the focused app. Begin with the active window and intersecting surfaces. Inspect another visible window in detail only when the request points to it. Exclude Sally's own UI. Treat protected prompts as restricted even when their contents cannot be read.
- Cache relationships within a revision. Reuse a prior reference only if the same object can be found again. Never carry a screen coordinate across a layout change. Recheck after every step in a sequence.
- Keep observations in memory during listening. Clear them on stop, lock and session changes. Keep secure field values out of the index. Do not log screenshots, recognized text, URLs or transcripts in diagnostic metrics. Retain current permission checks, local inference and approval settings. Provide a native-only path when capture is disabled.
- Do not run continuous model inference. Compare deterministic selection, current D1 routing and selective model fallback on identical requests. Use model predictions only as hints that can be checked against the live target. Leave unsupported icons in the existing clarification or grid path.

## Test and release plan

Start with 60 distinct cases, ten per group. Include two deliberate no-action cases per group. Reserve 20 cases across groups for evaluation after tuning. Repeat each case three times in each build, alternating build order. Report distinct cases and repeats separately. Use identical transcripts first, then replay the same consented audio for timing. Finish with live voice trials on the Mac.

| Group | Examples |
|---|---|
| Articles and feeds | Second main link, newest section, author versus profile, repeated authors |
| Visible controls | Show more versus More, logo versus text, duplicate buttons, icon-only controls |
| Overlays | Donation banner, cookie options, duplicate Cancel, protected prompt, hidden target |
| Forms and text | Focused app search, two email fields, second paragraph, second sentence in paragraph three |
| Native apps and windows | Media playback, Back, competing windows, pointer on another display |
| Changes and follow-ups | Scroll during speech, tab switch, new overlay, correction, “the one underneath that” |

Reuse Scripts/ScreenBench fixtures and existing timing, overlay, section, paragraph, spatial and Stremio checks. Add moving fixtures for late overlays, reordered content and same-window tab changes. Use harmless local controls for execution trials. Validate unfamiliar live layouts in observation-only mode first.

### Proposed release gates

- Record time from last voiced audio sample to final transcript, target ready, dispatch and verified effect. Report median and p95 by command type, including cold starts, misses, timeouts and unnecessary clarifications. Count correct abstentions separately from successful actions.
- Aim for at least 90% of eligible visible targets ready by speech end and at least 95% correct first actions on actionable cases. Require zero wrong, duplicate or blocked actions in the release suite. A clean sample cannot establish zero risk in use.
- Aim for median speech-end to dispatch below 200 ms for routine controls and below one second for visually resolved requests. Preserve existing shortcut p95 within 10%. Track verification time separately from dispatch.
- Compare CPU, memory, energy impact, OCR frequency and model calls over matched ten-minute idle, scrolling and video sessions. Reject unbounded queues or memory growth. Set resource budgets from the baseline before enabling continuous updates.
- Ship behind a reversible setting after the comparison. Start with named controls and overlays, then promote other groups independently as they pass. Preserve the current signed installation and existing fallback paths during evaluation.

The first review should show paired results for unchanged, scrolled and obstructed pages. Use the failure breakdown to decide whether the next investment belongs in capture, interpretation or execution.
