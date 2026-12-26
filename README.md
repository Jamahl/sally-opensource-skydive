# Sally — OpenSource Skydive

**Control your Mac by voice.** Sally is a native macOS menu bar app that listens for English commands, reads the active interface and acts on what you say. It is an independent project, unaffiliated with OpenAI.

**Version 0.30.0 · macOS 26 · Swift 6.2**

[Project Overview](docs/project-overview.md) covers the goal, current evidence, development priorities and open research questions.

The source is public. No open-source license has been granted.

## Try Sally

Use a Mac with the macOS 26 SDK, a Swift 6.2 toolchain and an installed English dictation language. Development and testing have been on Apple silicon.

```sh
git clone https://github.com/Jamahl/sally-opensource-skydive.git
cd sally-opensource-skydive
Scripts/build.sh
open outputs/Sally.app
```

1. Open Sally from the menu bar. To start it at login, add `outputs/Sally.app` in **System Settings → General → Login Items**. Allow **Microphone** for voice input and **Accessibility** to control apps. **Screen Recording** enables additional visual features.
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
| “Open the Alicia Park article” | Finds the closest match on screen by title, byline, source or nearby text, in any visible window. |
| “Press later on the app update notification” | Presses that button on a visible notification or dialog, even when its app isn't in focus. Install, delete and similar buttons ask first. |
| “Click the link under my cursor” | Checks what is under the pointer. |
| “Open this”, “drag that to here” | Uses where the pointer was as you said each word. Positions are kept in memory only while listening. |
| “Remind me to hang out the washing in two hours” | Adds it to your default list in Reminders and says the time she set. macOS asks for Reminders access the first time. |
| “Scroll down” while Sally is thinking | Replaces pending reasoning once the new command is recognized. |

See the [command guide](outputs/Sally-Commands.md) for dictation, shortcuts, custom phrases, and more practice pages.

## How it works

- **Speech** uses Apple's on-device DictationTranscriber. Partial speech prepares relevant context. Only finalized speech can trigger an action.
- **Optional second listener** uses Cohere Transcribe 2 nano. When Apple's words are no command Sally knows, name an app you don't have, or include a word Apple wasn't sure of, Cohere hears the same audio again on this Mac. Its words are used only when they make sense and sound similar. Audio stays in memory. See [setup](#second-listener).
- **Direct commands** use native macOS controls, Accessibility and keyboard or pointer events. These work without a model server.
- **Optional reasoning** uses Ollama at `http://127.0.0.1:11437` with a local `muse-glimmer-1.5:latest` model. The optional browser classifier checks for specific builds of `sally-router:v2.1` or `sally-router:v1`. Model weights are excluded. See the [training notes](Training/README.md) for synthetic datasets, evaluation and the model checks.

### Second listener

Sally works without this model. To add it, download the 0.5 GB file and restart listening:

```sh
folder="$HOME/Library/Application Support/Sally/Models/Cohere"
mkdir -p "$folder"
curl -L -o "$folder/cohere-transcribe-2.0-nano-Q8_0.gguf" https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf/resolve/e964315c3683c5c767418452ccce0819f455ac11/cohere-transcribe-2.0-nano-Q8_0.gguf
shasum -a 256 "$folder/cohere-transcribe-2.0-nano-Q8_0.gguf"
# 2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89
```

The model is Apache 2.0. It runs in [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) (MIT), which Swift Package Manager downloads at a pinned checksum.

### How Sally chooses an action

Recognised commands run directly. Muse Glimmer handles everything else, one step at a time: she reads the window, chooses a step, sees what changed and chooses the next. She can click, type, open apps and websites, use menus, search and more. Sally checks every step against the live window and the approval rules before it runs.

Each task is one continuous conversation. The instructions come first, then the screen, then the request, and each later step adds only what changed. Ollama remembers what it has already read, so while you are still speaking Sally has Muse read the instructions and the screen. Only the request is left when you stop. On the development Mac a first step takes about 0.4 seconds, compared with 5 to 7 when the whole page was read again for every step.

When several things on screen fit equally well, Sally opens the first one, unless they are plain buttons in different places. If she asks you something, her task waits up to 45 seconds and carries on with your answer, such as “the second one”. Say “cancel” to drop it.

Sally grows out of the notch, or hangs from the top edge on a screen without one. She is black and white until she needs you. An amber light along her lower edge means she is waiting for an answer or an OK, and it closes in as the time runs out.

Every control has a number that stays with it for the whole task, and controls that share a name also show their position and which one has the cursor. After opening an app or page, Sally waits for its window to appear and stop changing. “Search for coffee cups” uses the search field of the site in front when it fits. Say “search the web for” to skip that.

Try “center this window”, “snap this window to the left half”, “hover over Card”, “right click Card”, “double click Card” or “drag Card to Tray”. Use the actual control names in the active window. Unique exact labels can skip model inference. Sally checks the target again before acting. The local planner can also use visible app positions and relevant enabled menu items.

Try “open the latest PDF in Downloads” or “create a folder called Projects in Documents”. Latest means most recently modified. File operations cover direct children of Desktop, Documents, Downloads, Pictures, Movies and Music. File changes have a separate approval setting. Existing destinations, aliases and symbolic link sources are rejected.

Correct yourself mid-command and Sally uses the final choice: “click the first, actually the second link” or “open Safari, I mean Chrome”. Typed and dictated text keeps your exact words. After a search or typing phrase, or one ending in a word like “the” or “to”, Sally waits about two thirds of a second for the rest. Other commands wait about a third of a second or less, or up to half a second when a phrase could easily continue.

Sally can choose simple browser actions during a pause in speech. A changed transcript discards the prediction. Only a final command can trigger an action. For follow-ups, Sally can pass a short description of the previous action to the planner in the same app for 45 seconds. This hint excludes typed values, URLs, clipboard text and control names. Stopping listening clears it.

Run `zsh Scripts/intent-bench.sh --full` with local Glimmer running to score 24 synthetic requests with ten lead-ins each. This measures the planner’s first validated choice independently of speech and app execution. Run `zsh Scripts/ScreenBench/finder.sh --planner` to also exercise a real Downloads window. The latter brings Finder forward.

Run `zsh Scripts/intent-bench.sh --compare gemma4:12b-it-qat` to test a smaller local planner against Glimmer. Both get Sally’s own planner conversation over 104 synthetic requests: 52 on small screens, 32 on full screens with 60 controls, and 20 for things that are not on screen. The report covers right and wrong actions, speed and memory, then says whether the smaller model is good enough to replace Glimmer for one-step screen requests. Quit Sally first so its own requests do not affect the timings. List several models to compare them together, or add `--quick` to try 18 requests. Nothing on the Mac is clicked.

Run `zsh Scripts/desktop-bench.sh` for temporary file tests and `zsh Scripts/intent-bench.sh --desktop` for first-choice scoring. The interactive `zsh Scripts/ScreenBench/desktop.sh` opens a temporary Chrome profile and moves the mouse. Leave Chrome in focus until it finishes.

## Copy My Workflow

Open **Copy My Workflow** from the menu bar or Setup. Start recording, switch to the app you want and perform the task. Stop from the floating bar. Sally builds an editable list of app switches, labelled clicks, scroll directions and common shortcuts. She finds controls by name during replay, so the target screen must be available.

Replace or delete each marked step. Typing is omitted, so add a direct command for any text you want to reuse. Keep secrets out of saved steps. Choose a unique phrase and save up to 12 actions. Start listening and say the phrase, or type it in Sally. Normal approval settings apply. Manage phrases under **Voice workflows**.

Voice control pauses during recording. Narration, audio clips and snapshots are optional and off by default. Pause before sensitive activity. Saving a workflow keeps the phrase and commands locally and discards unsaved recording data. To keep examples separately, review the **Recording** tab and save them before saving the workflow. **Saved recordings** opens `~/Library/Application Support/Sally/Lessons`. Unsaved recordings are lost on quit.

Tool preferences use local counts by app and task category from verified planner steps and supported single-action examples in saved recordings. You can disable or clear them in Copy My Workflow. Recording does not train model weights.

## Command timing

Sally records how long each command took and how it ended in `~/Library/Application Support/Sally/commands.jsonl`. The file stays on your Mac, under about 512 KB. It holds times, the kind of action, such as “click”, and the stage reached. It never holds spoken text, app names, control names or typed values. Run `zsh Scripts/command-report.sh` for a summary. To turn recording off, run `defaults write local.sally.voice commandLog -bool false`.

## Privacy and control

While listening, nearby speech can trigger actions. Many commands execute immediately, including typing, following links and pressing Return in a focused field. Check the [approval rules](Resources/Approvals.md) before using Sally with sensitive data. Stopping a task cannot undo actions already sent to an app.

Depending on the command and permissions, Sally can process visible text, control labels and screen images locally. Websites, browser searches and the apps Sally controls can still send data to their own services. Ambiguous controls and apps with limited Accessibility support can prevent an action.

## Verify a build

```sh
swift test
Scripts/check.sh
```

The broader checks use synthetic speech, mock interfaces and command scenarios. For a separate integration check, run `zsh Scripts/ScreenBench/chrome.sh --sections` with Chrome installed and Accessibility available to the test process. Keep its temporary window in front. The test checks which links receive clicks and whether Sally ignores a delayed model response.
