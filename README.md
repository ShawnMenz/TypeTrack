# TypeTrack

**[Download for macOS](https://github.com/ShawnMenz/TypeTrack/releases/latest/download/TypeTrack-macOS-universal.zip)** · [Releases](https://github.com/ShawnMenz/TypeTrack/releases) · [简体中文](README.zh-CN.md) · [MIT](LICENSE)

Choose a LeetCode problem to open its [Typora](https://typora.io/) note and the original problem in your default browser. Rate your practice, ask a follow-up or finish from a small panel. Your Markdown notes and review history stay in a folder you choose.

> [!NOTE]
> **AI disclosure**  
> TypeTrack was built with substantial help from OpenAI Codex, including implementation, tests and documentation. The optional tutor uses the OpenAI API with your own key. All practice and review features work without a key. Automated tests cover the local workflow, but network responses and editor behavior can change. Please back up your notes and [report bugs](https://github.com/ShawnMenz/TypeTrack/issues) with a minimal example that contains no private data.

## Get started

[TypeTrack 0.3.0](https://github.com/ShawnMenz/TypeTrack/releases/tag/v0.3.0) adds the practice panel, automatic window layout, Overview and an optional AI assistant.

Requires **macOS 13+** and Typora. The universal ZIP supports Apple silicon and Intel. There is no Windows app in this release.

1. Download **TypeTrack-macOS-universal.zip** from [Releases](https://github.com/ShawnMenz/TypeTrack/releases/latest). Extract it and move `TypeTrack.app` to Applications. The automatic source archives contain the code.
2. Launch TypeTrack and choose a dedicated folder. The default is `~/Documents/TypeTrack_Notes`. Keep one copy of the app so macOS knows which copy handles links.
3. Enter `283` and press **⌘ Return**. TypeTrack opens *Move Zeroes* in your browser and its note under `02 - Two Pointers` in Typora. Paste `283, 253, 1101` to import a batch. IDs, slugs and problem URLs work too.
4. Save your solution in Typora. Use **Rate** on the bottom-left panel to schedule a review. Change today’s rating from the same menu or the button next to the problem on the home screen.
5. Select **End problem** to return to the list. Click **Overview** or press **⌘D** to see due reviews, topic progress and practice history.

Search by title, topic (English or Chinese), tag, ID or URL. Use ↑ and ↓ to select a result and press Return to open it. Filter by **Due** or **New**. **Overview** has separate Today, History and Topics pages. Search history by date, ID or title. Topic progress counts attempted problems and lists fluent ones separately.

The build uses an ad-hoc signature and has no Apple notarization. If macOS blocks the download, [build from source](#build-and-test). A SHA-256 checksum is available on the release page.

## Updating TypeTrack

- Use **Settings → Updates → Check for updates**. You can download a newer stable GitHub release and install it when TypeTrack quits. **Automatic updates** are off by default. When enabled, TypeTrack checks daily while running. **⌘Q** exits the app and applies a ready update. Hiding the window keeps the current version running.
- Updates trust the official GitHub release, compare its SHA-256 digest with the download, check the application identifier, version and code signature, and swap the bundle at its original path. The app folder must be writable. Local signatures do not establish a Developer ID identity.
- When available, the `.pkg` installer upgrades `/Applications/TypeTrack.app` in place. For a ZIP, quit TypeTrack, move the new bundle to the same folder and choose **Replace**. On startup, the canonical app only considers verified, inactive timestamped backups from its own channel in that folder. Numbered Finder copies and the other channel are preserved.
- **Skip this version** persists across restarts. You can download it manually later. Development builds can check for releases but cannot install them.

## Practice workspace

TypeTrack stays available automatically. The main window gives way to **Ask AI**, **Rate** and **End problem**. On the current display, the note gets about 40% of the available width and LeetCode gets 60%. With enough height, chat opens below the note. On smaller displays, chat uses the note pane temporarily. Press Esc or click **Note** to get back to Typora. On ultrawide screens it can sit beside the note. Closing or minimizing chat restores the note. Use **Window layout → Arrange windows** to reset the layout.

- **Typora.** Use **Settings → System & keys → Enable Accessibility…** to allow Accessibility in macOS. This lets TypeTrack arrange the note and request a normal close for the exact file. If the file cannot be identified, close it yourself with **⌘W** or leave it open when finishing. A save prompt belongs to Typora. Cancelling keeps the session open.
- **Browser.** If Chrome or Safari is your default, allow Automation when prompted to use a separate window in your usual browser profile. TypeTrack only closes the original practice tab if it still shows this problem. Safari also requires a single tab with the session marker in that window. If you closed the page, use **Window layout → Show or reopen problem**. Choose the practice website in **Settings → Practice & import**. Other browsers or denied access use a normal link. Arrange and close that page manually.
- **Stage Manager.** TypeTrack reads the current setting and estimates a margin for the recent apps strip when visible. The controls and chat can join other apps. If the browser and Typora appear in different groups, drag the Typora thumbnail from the strip onto the browser’s stage, then use **Arrange windows**. TypeTrack never changes system settings.
- **Returning home.** Closing the tracked Typora window or quitting Typora also ends practice. This clears unsent problem drafts and preserves saved chats and ratings. Ending never assigns a rating. For reliable detection use a separate window per document. With no Accessibility access, detecting hidden windows or tabs is less reliable.

| Default shortcut | Action |
| --- | --- |
| ⌥ Space | Show TypeTrack |
| ⌥ A | Ask about the active problem, or open the general assistant when idle |
| ⌥ R | Log practice |
| ⌥ N | Open the next due or new problem |
| Esc | Hide the AI panel |

Use **Settings → System & keys** to change or disable individual shortcuts, adjust Dock and menu bar visibility or launch at login. If another app uses a shortcut, try Control + Option. Press **⌘Q** to quit TypeTrack.

## AI Assistant

Open **AI Assistant** at the bottom right of the main window, even without an active problem. Ask a question directly or choose a prompt. Send with **⌘ Return** when ready.

- **Today's review** uses your due and new counts, up to 15 due and 5 new problem summaries, mastery and due dates. Add a time limit to get a shorter plan. Suggestions do not change the review schedule.
- **Learn a concept** explains the topic with an example, common mistakes and practice problems.
- **Practice by level** suggests increasingly difficult LeetCode problems. TypeTrack matches suggestions against its local catalog and shows verified IDs, titles and difficulty levels. Click a title for LeetCode, **Open** for an existing note or **Add & open** to create a note in Typora.

General chat and problem chat have separate drafts and histories. General chat never attaches a note. Only the daily prompt adds review metadata. Follow-ups include recent general exchanges, which may mention an earlier review. Clear this chat, change folders or quit to discard the in-memory general conversation.

### Setup and problem tutor

1. In **Settings → AI Assistant**, enter your OpenAI API key and click **Save**. Choose the models to show, then click **Done**. A replacement updates the same macOS Keychain entry. A blank field keeps the existing key. **Remove…** followed by **Save** deletes the local copy. TypeTrack reuses a successful read in memory until replacement, removal or quit. A local rebuild may require approval again. In a new development build you can click **Unlock Keychain…** in the assistant before asking your first question. Approve the macOS prompt if it appears. Review the draft and press **Send** again. Unlocking alone never sends the message. The default model is `gpt-5.4-mini`. You can set the reply language, preferred programming language and instructions independently.
2. Open a problem from TypeTrack and press **⌥ A**. You can also click **Ask AI** on the practice panel. The title in the floating panel identifies the active problem. Switching Typora tabs does not change the selection. Use the panel’s problem menu to switch. To bring selected text into the draft, try **Services → Ask TypeTrack AI** in apps that offer text services.
3. Save in Typora with **⌘S**. Preview or exclude the saved note. Choose a hint, debugging, line-by-line explanation, complexity analysis, optimization, interview follow-up, test cases or a summary. Enter a question or choose a mode, then press **⌘ Return**. Use **Stop** to interrupt the stream.
4. You can follow up, regenerate, continue or copy an answer. Save any edits in Typora before confirming **Save to note**. It appends the answer to the saved file. Use copy and paste if the editor has unsaved changes.

Both chat windows have a model dropdown at the bottom right. Changing it saves the default for the next message and keeps the conversation intact. The model menu shows selected text chat models. TypeTrack filters the returned model IDs locally to exclude dedicated image, audio, realtime and embedding models. Use **Manage models** to fetch `GET /v1/models`, search and check or uncheck items. This request includes no notes or chats. Existing choices start checked. Keep at least one model. Removing the active model switches to the first remaining one. Click **Done** and **Save**. You can add an ID manually if listing is restricted. Visibility does not guarantee streaming chat support.

Each send, regeneration or continuation uses the OpenAI API and may incur charges. Idle sessions make no AI requests. Problem tutor requests include your question, problem metadata, mastery, tutor preferences and up to six recent exchanges for that problem. With **Include saved note** enabled, a fresh copy of the Markdown goes with the request, including any problem statement and code. Long notes use the first and last 12,000 characters. Disabling this option does not remove information already in chat history. Turn off **Recent chat** to leave earlier exchanges out of the next request.

The app requests `store: false` with the Responses API. Local history is stored as plain text in `.typetrack/chats/<id>.json` inside your chosen folder. A sync service may copy that folder. Clear individual conversations in the panel. Turning off history leaves existing files in place and keeps new exchanges in memory for the session.

Switching problems keeps drafts in memory. Ending the session, changing folders or quitting clears them. A chat conflict leaves the external copy untouched. Copy unsaved text before choosing **Reload saved chat**. Turn off **Recent chat** to omit previous exchanges. Regenerating a daily plan reuses its original summary. Pressing **Continue** keeps the previous teaching mode.

## Reviews

New imports stay **New** until the first rating. Each rating schedules one review relative to the local date you log it. The dashboard lists overdue problems first, along with topic progress, practice history and your practice streak.

| Rating | When to use it | Default |
| --- | --- | --- |
| 🔴 Retry | I missed the main idea. | 1 day |
| 🟡 Practice | I had the idea but got stuck writing the code. | 3 days |
| 🟢 Fluent | I solved it independently. | 7 days |

Open **Settings (⌘,) → Practice & import** to set each interval to 1–3650 whole days. Changes apply when you next log a rating. They preserve existing due dates. Repeating a rating with the same due date on the same day adds no duplicate. If you correct a rating, the last entry wins.

## Languages and templates

New installations default to English. Existing language choices are preserved. Use the language switch in **Settings** to change the interface and dashboard. New notes can follow the interface or always use English or Simplified Chinese. Original titles, topic folders and stored field names stay stable across languages.

Under **Note templates**, choose a language to edit its Markdown body. Preview the result with problem 283, restore either default, or save both. TypeTrack supplies the YAML header. The default templates keep difficulty and tags and omit navigation links. Templates affect new notes only. The default Python section has a starter signature for 22 problems and a blank solution prompt for the rest.

| Fields | Rendered value |
| --- | --- |
| `{{id}}`, `{{title}}`, `{{slug}}` | Problem identity |
| `{{difficulty}}`, `{{topic}}`, `{{tags}}` | Difficulty, primary topic and inline tags |
| `{{date}}` | Local creation date |
| `{{statement}}` | Optional statement section, including its heading. Appended if enabled and omitted from the template. |
| `{{python}}` | Python starter text. Put it inside a fenced Python block. |

A minimal custom template works like this.

```markdown
# {{id}}. {{title}}

**{{difficulty}}**  {{tags}}

{{statement}}
## Invariant

## What I missed
```

## Network and storage

- TypeTrack looks for existing notes first, then checks its offline catalog of 174 problems. If allowed, it queries LeetCode for missing metadata. Disabling online lookup skips metadata and statement requests. Starting practice still opens the problem in your browser. The AI tutor is independent.
- **Include the full problem statement** is off by default. Enable it to fetch public problem text for new notes, including those in the catalog. Chinese notes request Chinese text from leetcode.cn first and fall back to English from leetcode.com. Standard metadata uses leetcode.com. If a statement is unavailable, a short notice appears in the note. No account login, premium access or solution submission is involved.
- Statements use filtered HTML inside Markdown to retain examples, lists and formulas. Images remain remote and may load when an editor displays a note. Some formatting can differ from the original. LeetCode lookups send only a problem ID or slug. The AI tutor’s separate data flow is described above.
- Edit individual notes freely below the YAML header. Keep the header and filenames intact. The generated `00 - LeetCode Hub.md` is replaced on refresh. `01 - Review Log.md` preserves practice history. Back up the entire folder. App preferences and custom templates live in macOS user defaults.
- Upgrading from 0.1 or 0.2 keeps existing notes, the review log and scheduled dates. Select the same folder. Reimporting a problem reopens its existing note without adding a statement or applying a new template. When opening an older note, TypeTrack removes a recognized legacy action row beside the difficulty when it can verify the file is closed. It leaves student-written links and solutions alone.

If a note header or history row fails validation, fix the listed files and click **Reload**. TypeTrack keeps healthy notes available for browsing while protecting the log and overview from partial writes. The last rating can be undone if it is still the final log entry. A modified generated overview is copied to `.typetrack/recovery` before replacement. Save and close a note before **Retry statements**. Only the generated unavailable-statement placeholder is filled.

## Build and test

With Xcode or the Apple Command Line Tools installed, run the following in the repository root.

```sh
zsh Test.command
zsh Build.command
open TypeTrack.app
```

The default build creates the stable app. For both architectures use `zsh Build.command --universal`. Quit the existing app before replacing it. The verified bundle replaces `TypeTrack.app` in place. The build uses Swift and Apple frameworks. Tests use temporary notes and simulated network responses. To use an existing signing identity, set `TYPETRACK_SIGN_IDENTITY`. The default is ad hoc.

### Development only

Run `zsh Build.command --dev` and then `open ".build/Development/TypeTrack Dev.app"` only when testing. Quit the stable app first to avoid global shortcut conflicts. The development app has its own bundle ID, preferences, Keychain entry and default notes folder (`~/Documents/TypeTrack Dev`). It does not register login items, Services or TypeTrack links. Quit it and open `TypeTrack.app` to resume normal use.

## Credits and license

Inspired by [Obsidian LeetTrack](https://github.com/Chillaxhson/obsidian-leet-track). Some topic assignments are adapted from its MIT-licensed mapping. See [third-party notices](Resources/NOTICE.txt). TypeTrack is an independent project with no official affiliation with LeetCode, Typora or Obsidian.

TypeTrack source code is available under the [MIT License](LICENSE). LeetCode statements and images belong to their respective rights holders. The distribution includes no problem statements or solutions.
