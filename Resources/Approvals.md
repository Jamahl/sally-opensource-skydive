# Sally approval rules · 0.30.0

By default Sally asks for “confirm” or “cancel” before the actions below. A pending review expires after 25 seconds. macOS permissions and prompts from other apps are separate. Change switches in Approvals to skip selected reviews. Each matching rule must be off to bypass a review. Restore defaults turns all reviews back on. Workflow steps use the same rules as direct commands.

## Direct requests that need review

• File changes including creating a folder, copying, moving and renaming files. Only direct children of standard user folders are supported. Sally refuses overwrites and does not delete files. Revealing a file and opening supported document or media types run immediately.

• Turning Bluetooth on or off, closing a whole window, running a named app menu command, or dragging between grid cells.

• Opening an app whose name contains Terminal, iTerm, Console, Script Editor, Automator, Shell, Warp, Ghostty, Kitty, Alacritty, WezTerm, Hyper, Tabby, Termius or Rio. The match ignores case and also uses the app’s identifier, so a translated name still counts.

• Typing, pasting, filling a field or pressing Return while one of those apps is in front. This includes Return in a focused field. Open dictation is the exception. It shows a draft and types it after you say “done”, and Return still needs review. Sally cannot recognise a terminal panel inside another app, such as a code editor.

• Clicking, finding and clicking, or setting a checkbox or switch when the spoken label contains any of these whole words or phrases, ignoring case. Send, submit, post, publish, pay, buy, order, purchase, checkout, book, confirm, delete, remove, erase, trash, share, invite, transfer, allow, install, accept, unsubscribe, clear, reset, sign, agree, discard, empty, join, approve, place, save, merge, deploy, replace, overwrite, block, revoke, uninstall, wipe, logout, signout, deactivate, terminate, withdraw, donate, log out, log off, sign off, shut down, check out and restart on their own or before words like “now”, force push, report spam, report abuse, close account, and cancel followed by subscription, membership, plan, order, booking, reservation, flight or appointment. An unexpected sensitive label found during matching can stop the click and ask you to name it explicitly.

• Every supported keyboard shortcut outside the immediate list below. This includes Return outside an editable field, Command W, Command Q, Option Delete and the screenshot shortcut. “Close this tab” has its own immediate action. “Press Command W” can close a document.

## Immediate keyboard shortcuts

“Press Enter on the input box” requires a focused editable field. A standalone “press Enter” also skips review there, except in terminal and automation apps. Return may send a message or submit a form. The Return rule still applies to plain Return in workflows, sequences and planned tasks. A planned task may press Return without review in a search field, or in an app where it only finishes a line. On a web page, or if it might send something, Sally asks.

Plain keys — Tab, Shift Tab, Escape, Space, arrows, Page Up, Page Down, Home, End and Delete.

Command with one of — T, N, L, [, ], R, =, minus, A, C, X, V, Z, B, I, U, G, P, any arrow, M, H, Tab, Space, F or S.

Other combinations — Control Tab, Control Shift Tab, Command Shift T, Command Option Shift V, Command Shift G, Command Control F, Command Shift S and Command Shift Z.

## Direct requests with several steps

Sally reviews the whole sequence if any step needs individual review or falls outside this list. Allowed steps include opening apps and websites, scrolling, opening settings, volume, numbered links, named clicks, focus, named fills, input with supplied text, personal details, play or pause, paragraph copying, text selection, dismissing one visible Mac notification and closing a tab.

The sequence shortcut list is narrower. Tab, Shift Tab, Command T, Command A, Command X, Command C, Command V, Command B, Command I and Command U. A sequence made entirely of the routine actions below can also run immediately. Opening an ordinary app followed immediately by typing into its focused field runs directly as a two-step command. Terminal and automation apps still require review. Other mixes involving free typing or cursor clicks need review.

## Goals handled by local Glimmer

Muse Glimmer chooses one step at a time. Ordinary steps such as opening an app, clicking, filling a field with your words, scrolling and searching run without asking. The rules above decide what needs review. They cover sending, deleting, buying, closing windows, file changes, app menus and terminal apps, and they apply to a planned step exactly as they do to a direct command.

Setting a reminder runs without asking. Sally adds it to your default Reminders list, only once per request, and shows the time she saved. The reminder has to use at least one of your own words. macOS asks for access the first time.

Confirm approves only the displayed step. Sally checks the live target again after approval. Cancel ends the task and leaves previous changes in place. She never repeats a step that may have sent, deleted or bought something.

Model-generated actions covers details you did not say. Sally asks before she types, searches for or visits something that is not in your request, and before she pastes when you did not ask her to. Disabling a group does not disable other matching rules.

The planner can use local Accessibility labels, visible text and optional active-window images. “Search for …” in a browser submits the query to its search provider. Address-like or numeric terms and planner searches use Google. A form can save entries before submission. Do not include secrets in profile notes.

## Important limits

Reading or dismissing a specific visible macOS notification runs immediately. “Close it” just after a notification read refers to that banner for 12 seconds. Sally can only use a single-banner dismissal. The notification’s other actions, such as installing an update, are separate.

Play and pause, direct typing outside terminal apps, direct form fills, inserting saved details, clipboard editing, ordinary web navigation and individual pointer clicks normally run immediately. Direct cursor or grid clicks and numbered links do not inspect the consequences of the target. A click can submit something. No automatic rule catches every sensitive action. Stop listening when you are not giving commands.
