# Sally voice commands

Press **Control Shift Space** once to start listening. Speak directly. Stop with **“Stop listening”**, the same shortcut, or double Escape. Any nearby speech can trigger actions while listening.

To check a phrase without doing anything, open **Sally → Commands & preview** and type it in the preview. This shows the direct interpretation before any local model or screen lookup. To actually run a typed command, press **Control Shift Return**.

Say **“Open Apps and type in Stremio”** or **“Open Apps”**, then **“Type S T R E M I O”**. Sally uses the focused editable field. Say “Dictate in the morning” to keep a leading “in”. In Spotlight, Sally joins three or more individually spelled letters into one search term. Check the results before saying “Press Return”. Ordinary text fields keep the spaces.

## Teach Sally

Open **Learn Mode** from Sally’s menu or Setup. Turn on snapshots for screen context and voice clips for speech testing if you want them. Press **Start recording**. Say your intention, demonstrate it with your mouse or keyboard, and explain your reasoning. Sally observes app switches, clicks, scrolling and common shortcuts. Typed characters are excluded. Snapshots can still show visible text, so pause before handling private information.

Use **Pause** between demonstrations to separate them. **Stop** or Control Shift Space opens review. Correct “What you meant”, check the suggested matches and remove unwanted examples, audio or snapshots. Save locally before quitting. **Saved lessons** opens the folder containing examples.json and any attachments. Nothing is sent for training. To teach an immediately usable command, review the steps and choose **Create workflow**. That workflow is separate from the saved examples.

## While you speak

Sally starts reading relevant controls and interpreting likely requests while you speak. She waits for a final transcript before acting. She allows a shorter pause after familiar commands such as “Open Google Chrome” and more time after “Click Send” or the start of dictation. Say a correction like “actually, don’t” in the same breath. A longer pause can still end a command. For several sentences, use “Start dictation”.

If Sally is still thinking, give a direct command like **“Scroll down”**. Once she recognizes the full command, it replaces the unfinished request. A late answer cannot take over. Completed clicks and keystrokes stay in effect. Two quick direct commands still run in order. During dictation, speech stays in your draft.

When you start listening, Sally gives the local speech recognizer a short vocabulary including running app names and saved workflow phrases. Restart listening after changing your phrases to refresh those hints.

In an active browser, try “I need a fresh browser tab”, “Would you navigate back one page” or “Would you zoom the page in a little”. Look for **FunctionGemma ready** in Setup. The new local browser model can propose 13 actions covering tabs, windows, refresh, scrolling, Find, the address bar, history and zoom. Sally checks the words independently before taking a shortcut. Saved workflows and direct commands take priority. Glimmer handles more complex requests. If v2.1 is unavailable Sally can use the original eight-action model or continue without it.

## Notifications and the whole screen

| Say | What happens |
| --- | --- |
| Close the Settings notification | Sally asks macOS to dismiss the matching visible banner. Chrome stays in front. This leaves the update schedule alone. |
| Dismiss the notification from Messages | Matches the app or title. If several banners match, include distinctive title words. |
| What does that notification say? | Shows the banner text in Sally's bar. |
| Close it | Immediately after reading a banner, this targets that same banner for 12 seconds in the same foreground app. If it has disappeared, Sally stops. |
| Can you get rid of that banner? | In a browser, Sally looks for a single visible prompt with a separate dismissal control. |
| Close the bottom banner | Narrows the choice to the lower part of the page. You can also name the donation prompt or newsletter. |
| Dismiss the cookie banner | Uses a separate close or “Not now” control. If the site requires a cookie choice, Sally stops and asks which one you want. |
| What’s in the top right corner? | Checks the display under the pointer for a single visible banner first. Otherwise Sally uses a visual description. |
| Describe my whole screen | Takes one image of the display under the pointer for a read-only answer from local Glimmer. This may take several seconds. |
| What am I pointing at? | Can identify another app under the pointer and report its control when macOS exposes one. |

Banner commands use Accessibility directly. They do not require Screen Recording or a model. Say “notification” or name a sender for macOS notifications. Sally never clears notification history. On websites, dismissal looks for a visible close control inside the prompt and checks that it disappears. A site controls what its own close button does.

Display questions require Screen Recording for visual answers. A full-display image can include private information from other apps. Sally excludes its own windows and processes the image locally. Routine visual tasks and the optional live preview still use the active window.

## Windows, icons and follow-ups

Open [spatial practice](Sally-Spatial-Practice.html) to try the directional and icon commands locally. Say one phrase at a time.

| Say | What happens |
| --- | --- |
| Switch to the Downloads window | Brings forward a uniquely matching window on the current desktop. |
| Click Preview in the Notes window | Checks the selected window after switching, then looks for Preview. |
| Focus the window under my cursor | Checks which window owns the point under the mouse. |
| Click Alpha, then say “the one underneath that” | Charlie lights up on the practice page. |
| The one to the right of that | Moves from Charlie to Delta. |
| Click the button above Delta | Bravo lights up. |
| Click the gear in the toolbar | Looks for Settings or an identifiable gear on a button in that toolbar. |

Sally keeps one verified click in memory for up to 15 seconds. Use above, below, underneath, to the left of or to the right of. A movement, page change, ambiguous row or missing control can stop the click. A separate action clears the reference. For duplicate choices you can also answer a clarification with a direction.

For icons with no usable name, enable **Screen Recording**. Sally checks the active window locally for a magnifier, gear, plus, three dots, menu lines, play, pause, back, forward, bell, star or filter. This works on identifiable buttons. Custom artwork and canvases may still require “click here” or the grid.

## Choosing a screen area

Open [target practice](Sally-Target-Practice.html) in a browser. The status line names each control that responded. No data leaves the page.

| Say | What to check |
| --- | --- |
| Click Show more in the sidebar | The sidebar responds once. |
| Click Show more in the main content | The other Show more button responds. |
| Click Preview next to Invoice | Only the Invoice row responds. |
| Click Show more | Wait for “Which…” and say “the one in the sidebar”. Only that button should respond. |
| Click Preview | When Sally asks, say “the second one” or “next to Invoice”. The Invoice row responds once. |
| Click Open dialog | A practice dialog appears. |
| Cancel that pop-up | The Cancel button inside the dialog responds. |

For duplicate buttons or links in a single click request, reply within 12 seconds. Sally checks the same window, page and choices again. Positions work best in a single row or column. A different command clears the question. If the layout changes, start again with the name and location.

On other screens, try “Click Settings in the toolbar”, “Click Help in the footer”, “Click Copy in the open menu”, “Click the second suggestion” or “Focus Email in the dialog”. For a row reference, include the exact text beside the control. A suggestion needs a visible, ordered list of accessible choices. In a dialog, “click Cancel” stays inside the dialog. If a site hides its structure, point and say “click here”.

## Multi-step goals

Give Sally the goal in one request. Direct commands and saved phrases run as usual. Unfamiliar tasks automatically use the local Glimmer loop.

- On Sally’s practice form, say “Put Perth as my city and show me the preview”. Confirm the City edit if prompted. Check that the preview actually displays Perth.
- Say “Open Safari and find the latest news about Perth”. Sally can open Safari, search the web through Google, read results and choose the next action. Search queries leave the Mac. Glimmer inference stays local.
- Ask “What can you see on this screen?” for a visual answer. Screen Recording must be enabled.

Sally displays the current step in the listening bar. Confirmation applies only to that step. Say “cancel”, use the cancel button, or take over with a click or key. Any steps already completed remain in place. A question or timeout ends the task. Give a fresh request including any missing details.

## Adaptive tasks

- “Fill my name and email without submitting.” Sally checks for matching saved values in My context. If the form asks for separate names, set First name and Last name too.
- “Fill this form with my details.” Applies all matching saved profile fields visible on the current page. A conflicting existing value stops the task. No Submit or Enter step is generated. A site may still save edits automatically.
- “Check the Notifications checkbox.” Sally reads the state first and verifies it afterward. Use “uncheck” to switch it off.
- “Find and click Leaderboards.” Sally looks for one exact accessible label and can scroll down up to eight times on a web page. Keep the pointer over the page. It stops if progress stalls.
- “Press Enter on the input box.” Presses Return immediately in the focused editable field. This can send or submit. Outside a field, the qualified phrase stops and plain Return uses your review rule.

Say “cancel”, click Stop or double-press Escape to interrupt. Earlier changes remain. Use the practice form and dummy details for testing.

## Menu bar and playback

Choose **Open Sally** from the waveform or microphone menu. Opening setup stops listening. **Listening bar** changes the position and width. **Approval rules** lists actions that need review.

**Filter Mac playback** is on by default. It reduces speaker audio reaching dictation while you talk. To check it, play a video with speech, start listening and stay quiet for ten seconds. The bar should stay clear. Say “show grid” yourself and check the grid appears once. Say “hide grid” to dismiss it.

The filter cannot identify individual speakers. Other people in the room can still trigger commands. If playback triggers Sally, stop listening and try the built-in microphone and speakers or headphones. If your device cannot run the filter, use headphones before turning it off. Changing the setting restarts active listening and drops any draft.

Say **“Play video”**, **“Pause the video”** or **“Resume playback”** with the player in front. Sally checks playback menus, buttons and labeled icons. For a combined Play/Pause button, the app must indicate which action is available. If several players match, point at the intended control and say “click here”.

Say **“Go back”**, **“Take me back one screen”** or **“Go forward”**. A browser uses its history. In other apps Sally looks for an enabled navigation menu item or a Back or Forward button. A literal request like “press Command left bracket” still sends that key.

In **Stremio**, start a video, say “pause video” twice and check that it stays paused. Say “resume playback”, then “go back”. Sally can use Space after checking the player state and Escape for Back when there’s no Back control. Those are [Stremio’s documented shortcuts](https://stremio.zendesk.com/hc/en-us/articles/360022892811-What-keyboard-shortcuts-can-I-use-in-Stremio). If the search box is focused, Sally avoids sending player keys to it.

## My context

Open **My context** and set only the details you want Sally to use. They are saved in local preferences. Use **Clear all** to remove them. “Enter my name” uses Full name. First name and Last name can be set separately. Try “Enter my email”, “Enter my username” or “Enter my phone number”. Focus a field first, or specify a field, as in “Enter my email into the email field”. “Dictate my name” types the literal words.

## Workflows and preferences

In **Workflows**, choose **Use example** or enter a phrase such as “Morning briefing”. Put one direct command on each line and select **Save workflow**.

    Open Chrome
    New tab
    Go to Techmeme

Start listening and say “Morning briefing”. A saved phrase runs its steps without model planning. The editor validates the commands and shows which review rules apply. Keep triggers distinct from everyday speech. Do not store passwords or secrets.

**Context → Free-text notes** adds background for local Glimmer, up to 2,000 characters. For example, “When I refer to the tech news site I mean techmeme.com.” Notes do not trigger actions. Use a workflow for a guaranteed command sequence and Personal details to insert your saved values.

**Approvals** lets you switch individual review rules on or off. On means ask first. If a request matches several rules, any enabled rule can still require confirmation. Restore defaults enables all the original reviews. The switches do not alter macOS permissions.

## Point and click

| Say | What happens |
|---|---|
| Click where the mouse is | Clicks at the pointer when the command runs. Keep the pointer still. |
| Right click here | Opens the context menu if one is available. |
| Double click where my cursor is | Sends a double click. |
| Click the link under my cursor | Checks for a web link in the active window first. |
| What am I pointing at? | Reports location and an available control label. |
| Click the Pricing tab | Looks for Pricing in the current window. |
| Click the button that says Learn more | Looks for the named control. |
| Click on Show more | Expands a matching section, even if the button's accessible name adds the section title. For two matching buttons, try “click Show more at the bottom”. |
| Click Preview at the bottom | Uses position to distinguish matching controls. |
| Click on the second link / Open story number two | On numbered lists such as Hacker News, opens the headline beside **2** when visible. On feeds, product grids and other unnumbered lists, looks for the second visible main item in reading order. A linked picture and title with the same destination count once. |
| Click on the first article in the Newest section | Counts visible headlines below the named heading, even in a sidebar. Try “Open the second story under Latest News” or use the [practice page](Sally-Section-Practice.html). Keep the heading and desired story in view. |
| Click the second visible link | Counts visible stories from the top, even when the first visible story is numbered 12. |
| Click the second page link | Counts visible named links in page order, including navigation. |
| Show grid | Say “Zoom fourteen” to narrow the area, then “Click seven”. |

## Write and edit

Try [the practice article](Sally-Paragraph-Practice.html) in Chrome. Say “Get rid of that banner and highlight the first paragraph”. The banner should disappear and only “The rain stopped.” should be selected.

| Say | What happens |
|---|---|
| Enter blue shoes into the input box | Inserts **blue shoes**. A focused field takes priority over the pointer. |
| Fill username with sam underscore lee | Sets the username to **sam_lee**. |
| Fill email with Sam at example dot org | Sets the email to **Sam@example.org** if recognized as spoken. |
| Start dictation | Wait for the prompt. Speak several sentences. Pause and say **done** to insert or **cancel** to discard. |
| Dictate click Send then open Chrome | Types the words after “dictate” literally. |
| Highlight the last three words and copy it | Selects text before the caret in an accessible editor, then copies. |
| Highlight the first paragraph | Selects the first visible body paragraph, skipping common article metadata and search boxes. In a populated multiline editor it selects the first nonblank paragraph. |
| Highlight the second sentence in the third paragraph | Selects “The baker hung a sign outside.” in the practice article. |
| Select from old jetty to the swell | Includes both phrases and the link in between. Both endpoints must be unique in one visible paragraph. |
| Select from baker to sign in the second sentence of the third paragraph | Narrows the search to one sentence. Add “and copy it” to copy after verification. |
| Highlight the second paragraph | Selects the second body paragraph. Add “on this page” to target the article while editing a field. |
| Highlight the last paragraph and copy it | Selects the last paragraph and copies after Sally verifies the selection. |
| Highlight blue shoes | Selects a unique matching phrase in the focused text box. |
| Copy the paragraph at the top | Copies the first visible body paragraph on an accessible webpage. |
| Paste it here | Pastes into the current selection or insertion point. |
| Undo the last action | Sends Command Z. |

On a webpage, Sally counts from the first visible body paragraph. For a numbered selection, she can scroll down to a nearby paragraph and verify its text again. “Last paragraph” and direct paragraph copying use visible text. For a partial selection, keep both ends in view. Chrome can take a moment to supply letter positions when first activated. Sally stops if a range is ambiguous, starts on a clickable link or cannot be verified.

## Navigate and control the Mac

| Say | What happens |
|---|---|
| Open Chrome, go to Techmeme, then click the first main link | Runs the steps in sequence. |
| Search for the best decision models | In a supported browser, Sally submits the query through the current tab’s address bar. In other apps she fills a Search field without pressing Return. |
| Open a new tab and search for Perth cafés | Opens a tab in the active browser and searches there. |
| Search this site for local AI | Fills the page’s Search field without submitting. |
| Search for local AI then click the first link | Waits for a loaded results page with the matching query before looking for a link. |
| Close this tab / Close this tab too / Also close this tab | Closes just the active tab without a Sally confirmation. |
| Reopen the last closed tab | Sends Command Shift T. |
| Scroll to the bottom | Sends Command Down. |
| Minimize this window | Sends Command M. |
| Close this window | Asks for review before pressing the window close button. |
| Switch apps | Sends Command Tab. |
| Open Spotlight | Sends Command Space. |
| Open Wi-Fi settings | Opens the corresponding Settings pane. |
| Set volume to 40 percent | Changes output volume. |
| Choose Export from the File menu | Looks for an exact menu item and asks for review. |
| Press Command Shift S | Sends a keyboard shortcut. Its effect depends on the app. |

For a review prompt, check the target and say **confirm** or **cancel**. A completed action cannot always be undone. If a page does not expose a control, point at it and say **click here**. Enable Screen Recording for visual lookup.
