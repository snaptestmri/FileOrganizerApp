# File Organizer — Design Document

Updated 2026-12-27. Diagrams are in [ARCHITECTURE_BLOCKS.md](ARCHITECTURE_BLOCKS.md); what the app must do is in the [requirements](../Guides/LLM_CLASSIFICATION_REQUIREMENTS.md).

## Contents

1. [Overview](#1-overview)
2. [Architecture](#2-architecture)
3. [A run, step by step](#3-a-run-step-by-step)
4. [Components](#4-components)
5. [Data types](#5-data-types)
6. [Error handling](#6-error-handling)
7. [Storage](#7-storage)
8. [Privacy and security](#8-privacy-and-security)
9. [Performance](#9-performance)
10. [Extending the app](#10-extending-the-app)
11. [Testing](#11-testing)
12. [Known gaps](#12-known-gaps)

---

## 1. Overview

The app files the contents of a folder by what each item is for: Career, Finance, Legal, Personal, Media or Projects. An AI service decides; the user reviews a dry run before anything moves.

### Principles

1. **Nothing moves unseen.** Every run starts as a dry run.
2. **No guessing.** If the AI is unsure or fails, the item stays put and waits for the user.
3. **Folders stay whole** until their contents have different themes.
4. **System folders never move.**
5. **Everything can be undone**, even after a crash.
6. **Private by default.** With Ollama nothing leaves the Mac.

---

## 2. Architecture

| Layer | Contents |
|---|---|
| **Views** | `ContentView` (sidebar), `FolderSelectionView`, `AIClassificationView`, `DryRunListView`, `DuplicateCheckerView`, `iCloudFileBrowserView`, `SettingsView` |
| **Organizer** | `AIClassifierMover` plans, moves and undoes. `DryRunPlanner` works out names and clashes. `FileScanning` reads the disk |
| **Folders** | `FolderTree`, `FolderPlanner`, `ThemeJudge`, `SystemFolders`, `FolderDecisionStore` |
| **Classification** | `FileMetadata`, `FileClassificationManager`, `ClassificationPromptBuilder`, `PastAnswers`, `ClassificationSchema` |
| **Destination** | `OrganizePlanner`, `SubjectResolver`, `LocationResolver`, `OrganizePathBuilder` |
| **AI services** | `LLMService` protocol: `OllamaLLMService`, `OpenAILLMService`, `AnthropicLLMService` |
| **Storage** | `ProfileStore`, `LabelStore`, `FolderDecisionStore`, move logs |
| **Evaluation** | `ClassificationEvaluationHarness` and related types. Used from tests, not from the app |

---

## 3. A run, step by step

1. **Choose.** The user picks a folder and a service. The app selects the first one available: Ollama, then OpenAI, then Anthropic. If the chosen service is not available, it says what to set up and stops.
2. **Read the tree.** `FolderTree` marks system folders, code projects and folders the app made earlier, so they are left alone.
3. **Plan folders.** `FolderPlanner` applies the user's saved choices and the theme rules: move whole, open, or leave in place.
4. **Classify.** Each whole folder once, then the loose files in batches of 10.
5. **Work out destinations.** `OrganizePlanner` adds the person and region.
6. **Build the dry run.** `buildPlan` finds name clashes and identical copies, and holds everything uncertain.
7. **Review.** The user corrects, confirms, or decides about folders. The dry run is rebuilt from the answers already received.
8. **Move.** Each move is written to the log first. A folder whose contents changed since the dry run is skipped.
9. **Undo**, if wanted. Newest move first, never overwriting.

### Dry run actions

| Action | Moves? | Tab |
|---|---|---|
| Move, Move (renamed) | Yes | Will Move |
| Needs review | No | Needs Review |
| Needs review: new name | No, asks whether this is another person | Needs Review |
| Needs review: region | No, asks whether a region named only in the text counts | Needs Review |
| Skip: identical copy already there | No | Won't Move |
| Opened: different themes | The folder itself does not; its contents have their own rows | Won't Move |
| Left in place | No | Won't Move |
| No change: already in place | No | Won't Move |

---

## 4. Components

### AIClassifierMover

| Method | Purpose |
|---|---|
| `classifyAll(reusing:)` | Decide which folders stay whole, then classify. Changes nothing on disk |
| `buildPlan(from:)` | Turn classified items into moves and a `DryRunReport` |
| `correcting(_:category:subfolder:)`, `confirming(_:)` | Apply the user's answer to an item |
| `choose(_:for:)` | Save the user's choice about a folder |
| `applyMoves(_:)` | Move and log |
| `undo(logAt:)` | Move back |

`runWithProgress` plans and moves without a review. It is kept for tests; the app does not use it.

### FileClassificationManager

`classifyFile(_:)` returns the user's own answer if there is one for this file. Otherwise it asks the AI, corrects known mistakes (`normalizeLLMClassification`) and checks the answer against the schema. When a correction changes the folder, not just its spelling, the confidence is capped at 0.65 so the user checks it.

`useFallbackOnFailure` decides what happens when that fails:

| Value | Used by | Result |
|---|---|---|
| `false` | The app | Personal/General with confidence 0 and the reason, so the file is held for review |
| `true` (default) | Evaluation tools and tests | `FallbackClassifier` answers with rules |

### FolderPlanner and ThemeJudge

`RuleThemeJudge` answers one theme, different themes, or unsure. Unsure folders are kept together and held for review. An AI theme test is planned (phase 3). See [FOLDER_BUNDLE_DESIGN.md](FOLDER_BUNDLE_DESIGN.md).

### SystemFolders

`isOffLimits` is true for folders whose contents may never be touched. `isFixed` is true for folders that may not move but whose contents may be organized when the user chooses them. Both compare locations, not names.

### DuplicateFinder and DuplicateTrash

`DuplicateFinder` groups files with identical content. It changes nothing. `DuplicateTrash.trash(_:in:)` moves one copy to the macOS Trash when the user presses **Move to Trash**. It reads the copies again first and refuses when:

- the file changed, moved or was deleted since the scan
- no other identical copy is left
- the file is in a folder that is off limits (`SystemFolders.isOffLimits`)

These files are not in a move log. The user puts them back from the Trash.

### SubjectResolver and LocationResolver

Decide whether a document is about the user or someone in Known People, and which region it is from. New names are only suggested; the user confirms them. See [SUBJECT_AND_LOCATION_FILING_DESIGN.md](SUBJECT_AND_LOCATION_FILING_DESIGN.md).

---

## 5. Data types

```swift
protocol LLMService {
    func generateCompletion(prompt: String) async throws -> String
}

struct ClassificationResult {
    let category: String
    let subfolder: String
    let confidence: Double          // 0.0 to 1.0
    let reasoning: String?
    var method: ClassificationMethod // llm, fallback, hybrid, user
    var needsReview: Bool           // under 0.70, or 0.80 for Personal/General
}
```

| Type | Holds |
|---|---|
| `FileMetadata` | What is known about a file or folder. `fullPath` is always nil |
| `OrganizeDestination` | Classification, person and region |
| `PlannedMove` | One item, its destination and the user's answer |
| `FolderBundle`, `FolderMove` | A folder or numbered set that moves as one |
| `DryRunRow`, `DryRunReport` | What the user sees, and the CSV |
| `MoveLog` | From and to for every move |
| `FileMoveResults` | Counts for the summary |

The AI must answer with JSON containing `category`, `subfolder`, `confidence` and `reasoning`, using one of the 36 allowed folders.

---

## 6. Error handling

| Problem | What happens |
|---|---|
| Service not available, or Ollama model not installed, at the start | A message says what to set up. Nothing runs |
| Request fails or times out | The file is held for review with the reason. OpenAI and Anthropic are tried up to 3 times when busy (`CloudRequest`) |
| The key, account or model is refused, or at least 5 items in a row get no answer | The rest are not sent. They are held for review, and **Ask Again** sends only the unanswered ones |
| The profile or known people cannot be read | The user is told. The next save keeps the old file as `….damaged-<time>.json` |
| The profile cannot be saved | Settings shows why instead of "Saved" |
| Answer cannot be read, or names an unknown folder | Same |
| Ollama timeout | Up to 2 retries first |
| Folder cannot be read | Left in place |
| Same name at the destination | Renamed with the time, plus a number if several clash, or skipped if the content is identical. Folders are never merged |
| File gone, or folder changed, since the dry run | Skipped |
| The app quits while moving | Opening that folder again lists the run under **Runs You Can Undo**, marked Interrupted |
| The window was closed after a run | Opening that folder again shows **Runs You Can Undo**: every run with items that can still go back, newest first, with its date and number of items |
| An older run is undone before a later one | Items the later run put in the same place are left alone. The user is told to undo that run first |
| The organized folder was renamed or moved | Undo still works: the log's paths follow the folder |
| An item is not where the run put it | It stays in the log, so undo can be tried again. Activities names each item that did not go back, and why |
| A move log names a place outside the organized folder, or a system folder | Undo skips that entry. A downloaded folder can bring its own log, so logs are not trusted |
| A category folder is a link to somewhere else | Files are not moved through it, because undo could not bring them back. They count as errors |
| No log can be written | Nothing moves |

---

## 7. Storage

| What | Where |
|---|---|
| Move logs | `.fileorganizer/` inside the organized folder. One for each run that moved something, kept until the run is fully undone. There is no limit, because undo needs them |
| Corrections and confirmations | `~/Library/Application Support/FileOrganizerApp/labels.jsonl`, readable only by the user. It holds file names and answers. A file's text is kept only as a salted fingerprint, enough to recognise the same text again. Settings → Saved Answers clears it |
| Folder choices | `~/Library/Application Support/FileOrganizerApp/folder-decisions.jsonl` |
| Profile and known people | `file_organizer_profile.json` and `file_organizer_known_people.json` in `~/Library/Application Support/FileOrganizerApp/`. Files from older versions are moved there from `~/Documents` |
| API keys | The macOS Keychain (`APIKeyStore`). Keys saved by older versions are moved there when the app starts |
| Error log | `~/Library/Logs/FileOrganizerApp/errors.log`, readable only by the user. It holds the time, the task and an error code, never file names, contents or keys. Above 512 KB it becomes `errors.old.log`, replacing the one before, and a new one starts. Settings → Show Logs opens the folder |
| Debug log | `debug.log` in the same folder, only while **Debug Logging** is on in Settings (off by default). It holds each step of a run: service and model, times, retries, HTTP status, answers, why items were held, moves and undo. Items are numbers; it never holds names, paths, file text, prompts, reasoning or keys. Above 5 MB it becomes `debug.old.log` in the same way |

So the log folder never holds more than four files, about 11 MB. See [Logs](../Guides/LOGS.md).

---

## 8. Privacy and security

| Service | Where the prompt goes |
|---|---|
| Ollama | `localhost:11434`, on this Mac |
| OpenAI | `api.openai.com` |
| Anthropic | `api.anthropic.com` |

The prompt is the same for every service. For each file it contains:

| Sent | Not sent |
|---|---|
| Name, type, size, modified date, parent folder name, folder depth | The whole file, the full path |
| Up to 5 names of files in the same folder | |
| Up to 500 characters of text from text, PDF and Word files. Only the start of a text file (64 KB) or Word document (4 MB of XML) is read | |
| Keywords and Finder tags | The document's author |
| The web site it was downloaded from, such as `irs.gov` | The full address, which can hold private tokens; mail senders |
| The user's name, aliases and default region | Employers and the rest of the profile |
| A known person's name and match words, if the file's name or text mentions them | All other known people |
| Earlier answers for similar files, only with Ollama | Earlier answers, with cloud services |

Files already in a `Category/Subfolder` folder are not sent, unless **Check files that are already filed again** is on.

**Before a cloud run** the app shows how many items would be sent and an estimated cost, and sends nothing until the user agrees. This also covers Ask Again and folder choices. After a no, answers already received are kept.

**File text is not trusted.** A document can contain text aimed at the AI. In the prompt, everything that comes from the file is between `<file_data>` markers that the file cannot fake, and the AI is told not to follow instructions found there. A file whose text reads like orders to an AI is always held for review (`UntrustedText`). This lowers the risk but cannot remove it: the dry run and undo are the safety net.

**CSV exports** put an apostrophe before a value that a spreadsheet would run as a formula (`CSV`).

### Permissions

The app asks for no special permission. Plain HTTP is allowed only to this Mac and the local network, for Ollama.

The app is not sandboxed. It would lose access to a folder after closing, which would break undoing older runs, and it could not run `unzip`, which it uses to read Word files. Releases use the hardened runtime instead. See [RELEASING.md](../../../Docs/RELEASING.md).

---

## 9. Performance

- Files are classified in batches of 10 concurrent requests. Stop, or closing the window, cancels them.
- A whole folder costs one request, however many files it holds.
- After a correction or a folder choice, answers already received are reused.
- The duplicate checker compares sizes first and hashes only files of equal size. Trashing a copy hashes it and the other copies again, in the background.

---

## 10. Extending the app

**Add an AI service:** implement `LLMService`, then add it to `ServiceType`, `serviceProblem()` and `updateClassificationManager()` in `AIClassificationView`, and to Settings if it needs a key.

**Add a folder to the taxonomy:** edit `ClassificationConstants.personalDomainSubfolders`. The schema and the folder list in the prompt follow from it. Add a routing hint to the prompt if the name is not self-explanatory.

**Protect another folder:** add it to `SystemFolders` with a test in `SystemFoldersTests`.

---

## 11. Testing

```bash
swift test
```

Tests use stub services and temporary folders. They never read the user's own files unless `EVAL_FOLDER` or `QUICK_TUNING_FOLDER` names a folder. Some use Ollama when it is running. GitHub builds the app and runs the tests on each pull request and each push to `main`, without a real AI service. See [AutomatedTests-README.md](../Testing/AutomatedTests-README.md) and [EVALUATION.md](../Testing/EVALUATION.md).

---

## 12. Known gaps

- The text preview cannot be turned off, also for cloud services.
- No rate limiting or spending limit for cloud services. The cost shown before a run is an estimate from prices written in the code.
- The iCloud File Browser lists nothing.
- Folders with an unclear theme always need the user (phase 3).
