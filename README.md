# TypeTrack

**[Download for macOS](https://github.com/ShawnMenz/TypeTrack/releases/latest/download/TypeTrack-macOS-universal.zip)** · [Releases](https://github.com/ShawnMenz/TypeTrack/releases) · [简体中文](README.zh-CN.md) · [MIT](LICENSE)

Turn a LeetCode problem ID into a Markdown note in [Typora](https://typora.io/). Write your solution, rate how it went, and open the dashboard to see what to review next. TypeTrack launches on demand and quits after opening a note or recording a rating. Your notes stay in a folder you choose.

> [!NOTE]
> **AI disclosure**  
> TypeTrack was built with substantial help from OpenAI Codex, including implementation, tests and documentation. The app uses no AI service at runtime. Automated tests cover the local workflow, but network responses and editor behavior can change. Please back up your notes and [report bugs](https://github.com/ShawnMenz/TypeTrack/issues) with a minimal example that contains no private data.

## Get started

Requires **macOS 13+** and Typora. The universal ZIP supports Apple silicon and Intel. There is no Windows app in this release.

1. Download **TypeTrack-macOS-universal.zip** from [Releases](https://github.com/ShawnMenz/TypeTrack/releases/latest). Extract it and move `TypeTrack.app` to Applications. The automatic source archives contain the code.
2. Launch TypeTrack and choose a dedicated folder. The default is `~/Documents/TypeTrack`. Keep one copy of the app so macOS knows which copy handles links.
3. Enter `283` and press **⌘ Return**. TypeTrack opens a note for *Move Zeroes* under `02 - Two Pointers`. Paste `283, 253, 1101` to import a batch. IDs, slugs and problem URLs work too.
4. Save your solution in Typora. **⌘-click Log practice** in the note, then choose a rating. If your editor blocks custom links, open TypeTrack, search for the ID and use the rating button next to the note.
5. Press **⌘D** in TypeTrack to open your dashboard. Click a problem to revisit its note. Use **Refresh** after midnight or reopen TypeTrack to recalculate what is due.

The build uses an ad-hoc signature and has no Apple notarization. If macOS blocks the download, [build from source](#build-and-test). A SHA-256 checksum is available on the release page.

## Reviews

New imports stay **New** until the first rating. Each rating schedules one review relative to the local date you log it. The dashboard lists overdue problems first, along with topic progress, difficulty counts and your practice streak.

| Rating | When to use it | Default |
| --- | --- | --- |
| 🔴 Retry | I missed the main idea. | 1 day |
| 🟡 Practice | I had the idea but got stuck writing the code. | 3 days |
| 🟢 Fluent | I solved it independently. | 7 days |

Open **Settings (⌘,) → Practice & import** to set each interval to 1–3650 whole days. Changes apply when you next log a rating. They preserve existing due dates. Repeating a rating with the same due date on the same day adds no duplicate. If you correct a rating, the last entry wins.

## Languages and templates

Use the language switch in **Settings** to change the interface and dashboard. New notes can follow the interface or always use English or Simplified Chinese. Original titles, topic folders and stored field names stay stable across languages.

Under **Note templates**, choose a language to edit its Markdown body. Preview the result with problem 283, restore either default, or save both. TypeTrack supplies the YAML header and adds any missing review and dashboard links. Templates affect new notes only. The default Python section has a starter signature for 22 problems and a blank solution prompt for the rest.

| Fields | Rendered value |
| --- | --- |
| `{{id}}`, `{{title}}`, `{{slug}}` | Problem identity |
| `{{difficulty}}`, `{{topic}}`, `{{tags}}` | Difficulty, primary topic and inline tags |
| `{{date}}` | Local creation date |
| `{{url}}`, `{{review_url}}`, `{{hub_url}}` | Address for the original problem, rating window or dashboard |
| `{{statement}}` | Optional statement section, including its heading. Appended if enabled and omitted from the template. |
| `{{python}}` | Python starter text. Put it inside a fenced Python block. |

A minimal custom template works like this.

```markdown
# {{id}}. {{title}}

[Problem]({{url}}) · [Log practice]({{review_url}}) · [Dashboard]({{hub_url}})

{{statement}}
## Invariant

## What I missed
```

## Network and storage

- TypeTrack looks for existing notes first, then checks its offline catalog of 174 problems. If allowed, it queries LeetCode for missing metadata. Disable online lookup to skip all TypeTrack network requests.
- **Include the full problem statement** is off by default. Enable it to fetch public problem text for new notes, including those in the catalog. Chinese notes request Chinese text from leetcode.cn first and fall back to English from leetcode.com. Standard metadata uses leetcode.com. If a statement is unavailable, the note keeps a problem link. No account login, premium access or solution submission is involved.
- Statements use filtered HTML inside Markdown to retain examples, lists and formulas. Images remain remote and may load when an editor displays a note. Some formatting can differ from the original. TypeTrack sends only a problem ID or slug for lookups. It does not upload your notes or ratings.
- Edit individual notes freely below the YAML header. Keep the header and filenames intact. The generated `00 - LeetCode Hub.md` is replaced on refresh. `01 - Review Log.md` preserves practice history. Back up the entire folder. App preferences and custom templates live in macOS user defaults.
- Upgrading from 0.1 keeps existing notes, the review log and scheduled dates. Select the same folder. Reimporting a problem reopens its existing note without adding a statement or applying a new template.

## Build and test

With Xcode or the Apple Command Line Tools installed, run the following in the repository root.

```sh
zsh Test.command
zsh Build.command
open TypeTrack.app
```

For a universal build use `zsh Build.command --universal`. The scripts use Swift and Apple frameworks with no third-party packages. Tests use temporary notes and simulated network responses. If an app already exists, the build script names the new copy with a timestamp.

## Credits and license

Inspired by [Obsidian LeetTrack](https://github.com/Chillaxhson/obsidian-leet-track). Some topic assignments are adapted from its MIT-licensed mapping. See [third-party notices](Resources/NOTICE.txt). TypeTrack is an independent project with no official affiliation with LeetCode, Typora or Obsidian.

TypeTrack source code is available under the [MIT License](LICENSE). LeetCode statements and images belong to their respective rights holders. The distribution includes no problem statements or solutions.
