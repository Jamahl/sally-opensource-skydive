# Sally — OpenSource Skydive

**Control your Mac by voice.** Sally is a native macOS menu bar app that listens for English commands, reads the active interface and acts on what you say. It is an independent project, unaffiliated with OpenAI.

**Version 0.29.0 · macOS 26 · Swift 6.2**

The source is public. No open-source license has been granted.

## Try Sally

Use a Mac with the macOS 26 SDK, a Swift 6.2 toolchain and an installed English dictation language. Development and testing have been on Apple silicon.

```sh
git clone https://github.com/Jamahl/sally-opensource-skydive.git
cd sally-opensource-skydive
Scripts/build.sh
open outputs/Sally.app
```

1. Open Sally from the menu bar. Allow **Microphone** for voice input and **Accessibility** to control apps. **Screen Recording** enables additional visual features.
2. Open [section practice](outputs/Sally-Section-Practice.html) from your local clone in Chrome.
3. Press **Control Shift Space** and say “Click on the first article in the Newest section.” The lighthouse headline should turn green and the page should show **Newest 1**.
4. Say “Stop listening” or press **Escape twice**. To enter a typed command, press **Control Shift Return**.

The build script signs the local app ad hoc by default. Replacing that build can require granting permissions again. Set `SALLY_SIGN_ID` to a reusable signing identity before building if you have one.

## What to say

| Say | What Sally does |
| --- | --- |
| “Open Chrome, open a new tab” | Runs two direct commands in sequence. |
| “Search for the best decision models” | Uses the browser's search bar. |
| “Highlight the second paragraph” | Selects body text and can bring the paragraph into view. |
| “Highlight the second sentence in the third paragraph” | Selects a text range in a supported article or editor. |
| “Get rid of that banner” | Looks for a dismissal control on a visible overlay. |
| “Click the link under my cursor” | Checks what is under the pointer. |
| “Scroll down” while Sally is thinking | Replaces pending reasoning once the new command is recognized. |

See the [command guide](outputs/Sally-Commands.md) for dictation, shortcuts, custom phrases, and more practice pages.

## How it works

- **Speech** uses Apple's on-device DictationTranscriber. Partial speech prepares relevant context. Only finalized speech can trigger an action.
- **Direct commands** use native macOS controls, Accessibility and keyboard or pointer events. These work without a model server.
- **Optional reasoning** uses Ollama at `http://127.0.0.1:11437` with a local `muse-glimmer-1.5:latest` model. The optional browser classifier checks for specific builds of `sally-router:v2.1` or `sally-router:v1`. Model weights are excluded. See the [training notes](Training/README.md) for synthetic datasets, evaluation and the model checks.

### How Sally chooses an action

Recognised commands run directly. For less familiar requests the local planner can choose among 27 tools and planning decisions, including Finder folders, existing Chrome tabs, windows, playback, article links, paragraphs and text editing. It receives a shortlist for simple tasks and a broader list for recovery. The app validates arguments and applies approval settings before execution. Screen-dependent steps recheck live targets. The planner can request an active-window image when labels are insufficient.

For some folder, playback and navigation requests, Sally can begin local interpretation during a pause in speech. A changed transcript discards the prediction. Only a final command can trigger an action. For follow-ups, Sally can pass a short description of the previous action to the planner in the same app for 45 seconds. This hint excludes typed values, URLs, clipboard text and control names. Stopping listening clears it.

Run `zsh Scripts/intent-bench.sh --full` with local Glimmer running to score 24 synthetic requests with ten lead-ins each. This measures the planner’s first validated choice independently of speech and app execution. Run `zsh Scripts/ScreenBench/finder.sh --planner` to also exercise a real Downloads window. The latter brings Finder forward.

## Learn Mode

Open **Learn Mode** in Setup or from the menu bar. Explain your goal, perform the task yourself, then stop and review the timeline. Voice control is suspended while recording or paused. Screenshots and microphone clips are optional. Pause before sensitive activity. Remove private examples and attachments before saving. Unsaved recordings are lost on quit.

Reviewed examples are stored under `~/Library/Application Support/Sally/Lessons`. Use **Saved lessons** to find or delete them. A saved lesson provides training examples for later analysis. **Create workflow** separately saves a reviewed phrase and direct commands for immediate use through Sally’s normal approval rules.

## Privacy and control

While listening, nearby speech can trigger actions. Many commands execute immediately, including typing, following links and pressing Return in a focused field. Check the [approval rules](Resources/Approvals.md) before using Sally with sensitive data. Stopping a task cannot undo actions already sent to an app.

Depending on the command and permissions, Sally can process visible text, control labels and screen images locally. Websites, browser searches and the apps Sally controls can still send data to their own services. Ambiguous controls and apps with limited Accessibility support can prevent an action.

## Verify a build

```sh
swift test
Scripts/check.sh
```

The broader checks use synthetic speech, mock interfaces and command scenarios. For a separate integration check, run `zsh Scripts/ScreenBench/chrome.sh --sections` with Chrome installed and Accessibility available to the test process. Keep its temporary window in front. The test checks which links receive clicks and whether Sally ignores a delayed model response.
