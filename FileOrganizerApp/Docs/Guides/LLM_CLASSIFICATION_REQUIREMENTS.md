# File Organizer — Requirements

What the app must do, and whether it does it yet. Updated 2026-12-27.

**Status:** ✅ built · 🟡 partly built · ⬜ not built · ❌ dropped

---

## 1. Core rules

These decide what may move. They take priority over everything below.

| # | Requirement | Status |
|---|---|---|
| R1 | **System folders never move.** Nothing inside `/System`, `/Library`, `/Applications`, `~/Library` or `~/Applications` is touched, except the cloud drives stored under `~/Library`. Desktop, Documents, Downloads, Movies, Music, Pictures, Public, home folders, disks and cloud drives stay where they are; their contents are organized only when the user chooses that folder. | ✅ |
| R2 | System folders are recognized by location, not by name. A folder called "Documents" inside Downloads is an ordinary folder. | ✅ |
| R3 | **The AI decides where files go.** There is no rule-based service and no keyword organizer. When a correction rule disagrees with the AI about the folder, its folder is only a suggestion and the file waits for review. | ✅ |
| R4 | When the AI cannot place a file, the app does not guess. The file is listed under Needs Review with the reason and stays where it is. | ✅ |
| R5 | **A folder stays whole until its contents have different themes.** The same test is applied to each folder up the chain. | ✅ |
| R6 | Numbered and yearly sibling folders (`Taxes 2023`, `Taxes 2024`) stay together as a set. | ✅ |
| R7 | Folders are never merged into each other. | ✅ |
| R8 | Nothing moves before the user has seen a dry run and pressed Move. | ✅ |
| R9 | Every move is logged before it happens and can be undone, even after a crash, after closing the window, or after renaming the organized folder. Undo never overwrites and never reaches outside the organized folder. | ✅ |
| R10 | Code projects, `.app` bundles and hidden items are left alone. | ✅ |

Details: [Keeping Folders Together](../Architecture/FOLDER_BUNDLE_DESIGN.md) for R1–R7.

---

## 2. Classification

| # | Requirement | Status |
|---|---|---|
| C1 | Services: Ollama (on this Mac), OpenAI, Anthropic. New ones can be added behind one protocol. | ✅ |
| C2 | Answers are limited to a fixed set of 6 categories and 36 subfolders. An answer outside it is rejected. | ✅ |
| C3 | Each answer has a confidence and a reason that the user can read. | ✅ |
| C4 | Answers under 70% confidence are held for review (under 80% for Personal/General). | ✅ |
| C5 | If the chosen service is unavailable, or the Ollama model is not installed, the app says what to set up and does not start. | ✅ |
| C6 | Documents about another person go under that person's folder, once the user has confirmed the name. | ✅ |
| C7 | Documents from a region other than the home region go under that region. When only the text names the region, not the file name, the app asks first. | ✅ |
| C8 | An LLM settles folder themes that the theme rules leave unsure. | ⬜ Phase 3. Until then those folders are kept together and held for review |
| C9 | Choose the model in the app. | ⬜ Set in code |
| C10 | Custom instructions or templates ("by project", "by client"). | ⬜ |
| C11 | Classify images by what they show. | ⬜ |

Theme rules (R5) decide only whether a folder has one theme. They do not choose a destination.

### Taxonomy

| Category | Subfolders |
|---|---|
| Career | Resumes, Cover Letters, Performance Reviews, Job Prep, Certifications, Work, PM Courses, University, Books, Notes |
| Finance | Bank Statements, Taxes, Investments, Bills, Receipts |
| Legal | Immigration, Court Cases, Probate, Evidence, Contracts |
| Personal | Health, Identity, Insurance, Rent, General |
| Media | Photos, Videos, Audio, Screenshots, App UI, Creative |
| Projects | Apps, Experiments, Assets, Code, Scaffold |

---

## 3. Review and learning

| # | Requirement | Status |
|---|---|---|
| U1 | Dry run lists every item with its current and proposed location, in tabs: Will Move, Needs Review, Won't Move, All Files. | ✅ |
| U2 | The user can correct the folder or confirm it. | ✅ |
| U3 | For a folder: Keep together, Sort individually, Leave in place, or Keep together in a chosen folder. The choice is remembered. | ✅ |
| U4 | Corrections are saved on this Mac. The same file gets the user's answer next time, with any service. | ✅ |
| U5 | Similar past answers are shown to the AI as examples, only when it runs on this Mac (Ollama). | ✅ |
| U6 | Export the dry run and the results as CSV. | ✅ |
| U7 | Move only some of the listed files, with checkboxes. | ⬜ Held items stay put, but there is no per-row selection |
| U8 | Report how often the AI was right over time. | 🟡 After each answer the app shows how often it was right on the files checked. `AccuracyTests` measures it on a labelled set. There is no history |

---

## 4. Privacy

| # | Requirement | Status |
|---|---|---|
| P1 | Whole files and full paths are never sent to the AI. | ✅ |
| P2 | What is sent for each file: its name, type, size, dates and parent folder name, up to 5 neighbouring file names, its keywords, the web site it was downloaded from (never the full address), and up to 500 characters of its text. | ✅ |
| P3 | With Ollama nothing leaves the Mac. | ✅ |
| P4 | Saved corrections are not sent to cloud services. | ✅ |
| P5 | The user can turn the text preview off. | ⬜ **Gap:** the preview is always included, also for OpenAI and Anthropic |
| P6 | API keys are stored in the Keychain. | ✅ |
| P7 | Saved corrections do not hold file text, and the user can clear them. | ✅ |
| P8 | Files that are already filed are not sent to the AI again, unless the user asks. | ✅ |
| P9 | Nothing goes to a cloud service before the user has seen how many items and the estimated cost, and agreed. | ✅ |
| P10 | Text in a file is never treated as instructions. A file that seems to give the AI orders waits for review. | ✅ |
| P11 | The error log and the debug log hold no file names, contents or keys. | ✅ |
| P12 | The debug log is off until the user turns it on. | ✅ |

The user's name, aliases and home region are also part of the prompt. A known person is included only when the file's name or text mentions them.

---

## 5. Cost and performance

| # | Requirement | Status |
|---|---|---|
| F1 | Files are classified in batches of 10; Stop, or closing the window, cancels the requests under way and leaves no dry run. A move that has started is finished. | ✅ |
| F2 | Ollama timeouts are retried (up to 2 retries). | ✅ |
| F3 | Cost estimate, usage tracking and spending limits for paid services. | 🟡 Estimate only |
| F4 | Rate limiting and retries for cloud services. | ⬜ |
| F5 | Reuse earlier answers. | 🟡 Only for files the user labeled |

---

## 6. Other tools

| # | Requirement | Status |
|---|---|---|
| T1 | Find files with identical content across one or more folders and their subfolders. | ✅ |
| T1a | Show any copy in Finder or move it to the Trash. The copies are checked again first, and the last one is never trashed. | ✅ |
| T2 | iCloud File Browser. | ⬜ The page exists but lists nothing |
| T3 | Save errors, and on request each step of a run, in [logs](LOGS.md) of limited size. | ✅ |

---

## 7. Dropped

| Requirement | Why |
|---|---|
| ❌ Keyword organizer and keyword manager | Removed 2026-12-27: the AI decides |
| ❌ Rule-based service, and rules as a fallback when the AI fails | Removed 2026-12-27: held for review instead |
| ❌ Applying confident answers without review | Conflicts with R8 |

`FallbackClassifier` remains in the code as a baseline for the [evaluation tools](../Testing/EVALUATION.md). It never decides where a file goes in the app.

---

## 8. User flow

1. Open **AI Classification**, choose a folder, and press **Run AI Classification**.
2. Choose a service and press **Dry Run**.
3. Check the list. Correct, confirm, or decide what happens to a folder.
4. Press **Move**.
5. If something is wrong, press **Undo These Moves**. Later, open the same folder again and choose a run under **Runs You Can Undo**.

---

## 9. Ideas for later

Suggested file names · semantic duplicates · archive for old files · Dropbox and other cloud accounts · related-file detection across folders
