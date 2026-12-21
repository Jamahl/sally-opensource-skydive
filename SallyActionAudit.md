# Sally action coverage · build 41

## What breaks first

Of 120 deliberately challenging utterances across 12 areas, 50 produced a direct action and 70 deferred. Of the 50, I flagged 10 interpretations as suspect. The other 40 have a plausible direct route. These counts describe the selected phrases, not overall success on the Mac. The test starts with text and ends at the direct speech parser. It does not measure microphone accuracy, custom workflows, model recovery, target visibility or completion.

The most urgent issue is a confident interpretation that selects the wrong kind of object. Session.handleCommand dispatches a direct action ahead of the browser model and goal planner. Better screen recognition alone cannot repair that decision.

| Request or group | Observed direct interpretation | Required distinction |
|---|---|---|
| Search this page for price | Fill Search with price | Browser Find versus a website's own search |
| Select Australia from the country dropdown | Highlight text | Choose an option inside a specific control |
| Set the date to next Friday | Fill date with literal words | Resolve the date and inspect the control's format |
| Set the slider to 30 percent | Fill a field called slider | Adjust a numeric control in its supported range |
| Open my downloads folder | Launch an app | Folder versus application |
| Select the first three files | Highlight text | Finder selection versus text selection |
| Switch to desktop two | Launch an app | Space versus application |
| Set brightness to 50 percent | Fill a field called brightness | Display setting versus an editable field |
| Set playback speed to 1.5 | Fill a field called playback speed | Player control versus text input |
| Select rows two through five | Highlight text | List or spreadsheet selection versus text |

These are interpretations, not ten confirmed wrong actions. For example, a form may expose a real date text field, and an application may refuse a mismatched action.

## Prioritized coverage map

Reliable direct support means an explicit code path exists. Menus, shortcuts, grid clicks and planning can cover some of the gaps on individual screens. Each row describes the missing general behavior and a proposed acceptance test.

| Priority | Area | Existing foundation | Missing behavior and proof |
|---|---|---|---|
| P0 | Choosing the target type | Parser and visible Accessibility roles | Resolve app, file, tab, row, option, setting and text range separately. Test the ten examples above with misleading fields present. An unsupported command must never type into a decoy field. |
| P0 | Mouse and trackpad | Cursor clicks, grid, ordinal links, authors | Apply hover, right/double/modifier click and drag to a named item. Test a moved target and interrupted drag. Always release held input. |
| P0 | Browser links | Headline, section, author and label matching | Open in background, copy URL, bring up context menu or save a link. Verify a new destination with the original tab still active, or verify clipboard URL instead of copied title. |
| P0 | Page changes | Visit and search wait for results | After a link, tab switch, address submission or expansion, wait for relevant state change before processing the next instruction. Test delayed loads, no-op clicks, overlays and same-URL updates. Never blindly retry a press. |
| P0 | Text and selection | Paragraphs, sentence spans, unique phrase selection, URL edits | Replace the second occurrence, insert at a named boundary, delete a range, extend a selection, select arbitrary text on static pages. Test duplicate phrases, emoji, formatted text and focus changes. Verify exactly one changed range. |
| P0 | Clipboard and dictation | Copy/paste shortcuts, paragraph copy, dictated text | Copy a named range and paste into a destination, correct a draft with “scratch that”, add line breaks without sending. Test refused copy, stale clipboard, secure fields and literal command words. |
| P1 | Forms and native controls | Focus, fill, profile details, checkboxes, generic menu clicks | Set dropdowns, combo boxes, radios, dates and sliders. Handle repeated shipping and billing sections. Read back selected value and surface validation errors. |
| P1 | Tabs and browsing | Named Chrome tabs, new, close, reopen and cycle | Distinguish last-used from adjacent. Pin, mute, duplicate, group, move or close others. Extend lookup to Safari. Test duplicate titles, different windows, bookmarks, downloads, history and page Find. |
| P1 | Scrolling and reference | Directional scrolling, pointer and recent click | Scroll a named pane by amount, to a boundary or until a target appears. Resolve “the one below it” after reflow. Verify the intended pane moved and stop on no progress. |
| P1 | Finder and file dialogs | Open apps, generic keys, menus and Save | Locate by name, type or recency. Preview, multi-select, create, rename, duplicate, move, tag, compress, upload and restore. Test in temporary folders with duplicate names and overwrite conflicts. Preserve destructive-action approvals. |
| P1 | Windows and displays | Focus by title, location or pointer, close/minimize | Tile, move, resize, restore and choose a display or Space. Test two windows with the same title, mixed scaling and a disconnected display. Verify actual bounds. |
| P1 | Media | Play/pause, history, system volume | Target a specific player, seek, adjust speed, toggle captions, change tracks, mute one player. Test two players and a focused editor. Never type a space into the editor. |
| P1 | Menus and notifications | Direct menu child, notification dismissal, prompt cancel | Traverse nested, context and menu-bar menus. Scope a button to the correct overlay. Test disabled items, duplicate labels and protected prompts. Respect macOS restrictions. |
| P2 | System and hardware | Open settings, change volume and Bluetooth | Choose audio devices, brightness, Wi-Fi, Focus, appearance, window screenshots and device connections. Check availability per device and OS, then read back the result. |
| P2 | Keyboard | Shortcuts and ANSI key mapping | Repeat, hold and release keys, support alternate layouts and extended keys. Test cancellation and non-US keyboards. |
| P2 | App-specific work | Generic shortcuts and planning | App-aware export, mail archive/reply, calendar scheduling, spreadsheet ranges, presentation controls and editor commands. Verify the document or selected object. Keep sending and destructive steps under existing policy. |
| P2 | Longer tasks | Bounded goal loop, queue and interruption | “Do the same for the next three”, conditional actions and waiting for downloads need scoped references, completion conditions and cancellation. Confirm each outcome and stop on a changed user target. |

## Recommended first release

1. Fix the ten suspect interpretations before adding synonyms. Reject guesses that conflict with the target type. Resolve from current context or ask a short question when two valid targets remain.
2. Build one reusable target lookup for visible links and controls. Exercise it with “click the second link”, “copy the second link's address”, “open the second link in a background tab” and “right-click the second link”. Require live target validation for every action. Keep the current direct path for easy commands.
3. Add per-action completion checks and use them before continuing a sequence. Then apply the same design to text ranges, forms and Finder items. Do not let generated plans bypass action policy.
4. Promote each family after testing app state in isolated fixtures, including a stale page and a missing target. Measure speed from speech end, count wrong actions separately from refusals, and retain existing regression scenarios.

## How to reproduce

From the repository root, run the following with the Mac toolchain. The resulting TSV can be opened in Numbers. Each area contains ten prompts. The existing Scripts/ScenarioAudit.swift is a separate regression suite for established phrases.

```sh
swift build -c release
mkdir -p work/checks outputs
swiftc -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o Scripts/CapabilityAudit.swift -o work/checks/capabilities
work/checks/capabilities > outputs/Sally-Capabilities.tsv
```

Review points include Sources/SallyCore/Parser.swift, Command.swift, Goal.swift and GoalLoop.swift, plus Sources/Sally/Session.swift, Target.swift, MacControls.swift, TextSpan.swift, WindowFocus.swift, MouseGrid.swift, Keyboard.swift, AdaptiveTask.swift and AppCommand.swift. GoalStep.Tool exposes a narrower set of operations than Action. A deferred request may succeed through an available control, but a planner cannot reliably create a missing operation.

## Build 42 follow-up

Rerunning the same 120 parser inputs changed 13 results. Search this page now uses browser Find and Downloads resolves as a folder. The other eight suspect phrases defer for object interpretation, with extra checks against treating those requests as model-generated typing or app launches. Dedicated date, slider, option, multi-selection, Space, display brightness and media-speed handlers remain future work. Three previously deferred phrases now have direct routes for command-click, background tabs and occurrence-specific replacement. The resulting 45 direct and 75 deferred outcomes measure routing, not live success. See outputs/Sally-Changes-42.csv.

Run `zsh Scripts/ScreenBench/links.sh` on an unlocked test Mac with Accessibility granted to your test host. It creates an isolated Chrome profile, serves a synthetic page on loopback, and checks second-occurrence replacement after an emoji, address extraction, hover, context click, Find with a decoy form, and foreground/background tab destinations. The second page is deliberately delayed. The harness does not write the system clipboard.
