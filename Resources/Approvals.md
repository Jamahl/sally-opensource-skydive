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

“Press Enter on the input box” requires a focused editable field. A standalone “press Enter” also skips review there, except in terminal and automation apps. Return may send a message or submit a form. The Return rule still applies to plain Return in workflows, sequences and model plans.

Plain keys — Tab, Shift Tab, Escape, Space, arrows, Page Up, Page Down, Home, End and Delete.

Command with one of — T, N, L, [, ], R, =, minus, A, C, X, V, Z, B, I, U, G, P, any arrow, M, H, Tab, Space, F or S.

Other combinations — Control Tab, Control Shift Tab, Command Shift T, Command Option Shift V, Command Shift G, Command Control F, Command Shift S and Command Shift Z.

## Direct requests with several steps

Sally reviews the whole sequence if any step needs individual review or falls outside this list. Allowed steps include opening apps and websites, scrolling, opening settings, volume, numbered links, named clicks, focus, named fills, input with supplied text, personal details, play or pause, paragraph copying, text selection, dismissing one visible Mac notification and closing a tab.

The sequence shortcut list is narrower. Tab, Shift Tab, Command T, Command A, Command X, Command C, Command V, Command B, Command I and Command U. A sequence made entirely of the routine actions below can also run immediately. Opening an ordinary app followed immediately by typing into its focused field runs directly as a two-step command. Terminal and automation apps still require review. Other mixes involving free typing or cursor clicks need review.

## Goals handled by local Glimmer

Named gestures require unique, visible controls. Hovering over a named control can run immediately. Double-clicks and right-clicks use the model review rule and matching sensitive labels. Dragging also uses the Grid drag rule. Discovered menu commands use App menus.

Sally checks each step against the active rules. Confirm approves only the displayed action. Sally checks the live target again after approval. Cancel ends the task and leaves previous changes in place.

Opening an explicitly requested app or website, web searches for a requested topic, scrolling, opening settings and volume changes can run immediately. So can Command T, Command N, Command [, Command ], Command R, Control Tab and Control Shift Tab. A named click can run immediately if the label is in your request and no active click rule applies.

A named standard folder, a request to show downloaded files, an explicit playback direction or a numbered main link can run immediately. A page lookup cannot write its search term into a website form.

Model-generated actions covers window and tab switches, inferred text edits, selection and paragraph copying, overlay dismissal, page Find and other clicks, fills, focus changes, Bluetooth, Command F, Tab, Shift Tab, Escape and Return. Bluetooth and Return may also require their own rules. Disabling a group does not disable other matching rules. Some actions outside the original request are rejected even with review off.

The planner can use local Accessibility labels, visible text and optional active-window images. “Search for …” in a browser submits the query to its search provider. Address-like or numeric terms and planner searches use Google. A form can save entries before submission. Do not include secrets in profile notes.

## Important limits

Reading or dismissing a specific visible macOS notification runs immediately. “Close it” just after a notification read refers to that banner for 12 seconds. Sally can only use a single-banner dismissal. The notification’s other actions, such as installing an update, are separate.

Play and pause, direct typing outside terminal apps, direct form fills, inserting saved details, clipboard editing, ordinary web navigation and individual pointer clicks normally run immediately. Direct cursor or grid clicks and numbered links do not inspect the consequences of the target. A click can submit something. No automatic rule catches every sensitive action. Stop listening when you are not giving commands.
