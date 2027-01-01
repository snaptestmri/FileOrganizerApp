# Keeping folders together: design

How the AI organizer decides whether to move a folder whole or open it and sort what is inside.

**Status:** Approved 2026-12-26. Phases 1 and 2 implemented; phase 3 is not. Phase 4 (keyword organizer) was dropped on 2026-12-27, when the keyword organizer and the rule-based service were removed from the app.

---

## 1. Problem

Before this design, the organizer listed every file in every subfolder and filed each one on its own. `Japan Trip 2024/` with tickets, photos and a budget ended up in three places, and the folder name was lost.

Only code projects and packages (`.app` and similar) avoided this, because they were skipped.

## 2. The rule

1. **A folder stays whole until its contents have different themes or functions.**
2. **The same test repeats at each level, from the deepest folder up.** The highest folder that passes moves as one item, with everything below it untouched.

*Theme* means what the contents are for, not their file type or category. A trip folder with PDFs, photos and a spreadsheet has one theme. A folder with a tax return, a resume and a game installer has three.

### Goals

- Never split a folder without evidence that its contents differ.
- Let the user override the decision for any folder in the dry run, and remember the choice.
- Give the same result on a second run: a filed folder is not reopened.
- Never merge two folders, and never overwrite anything.

### Non-goals

- Creating new folders from loose files that seem related.
- Renaming folders.
- Protecting more project types (Unity, Unreal, Godot, Blender). This can be done separately.
- Changing the duplicate finder, which keeps scanning file by file.

## 3. Terms

| Term | Meaning |
|---|---|
| **Item** | A loose file, a subfolder, or a numbered set, directly inside a folder |
| **Container** | A folder that is part of the filing structure. Always opened, never moved |
| **Protected** | A code project or package, as detected today, or a system folder (section 4.5). Never opened or moved on its own |
| **Bundle** | A folder, or numbered set, that moves as one item |
| **Split folder** | A folder whose items have different themes. Its items are handled separately |

### Containers

Containers are recognized by position, ignoring letter case:

- the folder being organized
- `[prefix/]Category` and `[prefix/]Category/Subfolder`, where the pair is in the app's taxonomy
- the prefix folders themselves: `region`, `Others`, `Others/person`, `Others/person/region`. A top-level region or `Others` folder counts only if category folders are inside it, so the user's own `India` folder is treated like any other

The pairs come from `ClassificationSchema.validPairs`.

### Filed bundles

Any folder directly inside `[prefix/]Category/Subfolder/` is **already filed**. It is not opened, tested or moved. This makes repeat runs stable without a separate record, and respects folders the user put there by hand.

Loose files directly inside `Category/Subfolder/` are still checked on each run, as today.

## 4. Deciding, level by level

**In short:** folders are judged from the bottom up, then what moves is picked from the top down. The highest folder that holds together wins.

For example, `Misc` holds two resumes, two invoices and a `Japan Trip` folder of Japan files:

1. **Going up:** `Japan Trip` is judged first and has one theme. `Misc` is judged next and has different themes.
2. **Going down:** `Misc` is opened. `Japan Trip` moves whole, and the resumes and invoices are sorted one by one.

This check looks only at file and folder names. File contents matter later, when the AI chooses where each whole folder or loose file goes.

### 4.1 Going up: test each folder

Visit folders deepest first. For each folder that is not a container, protected or already filed:

1. Collect its items. A subfolder that passed counts as **one item with one theme**. A subfolder that failed contributes **each of its themes**, by having its own items weighed in the parent. A protected folder counts as one item, known only by its name.
2. Run the theme test (§5) on those items.
3. Record **one theme**, **different themes** or **unsure**.

A failed subfolder does not automatically fail its parent. `Japan Trip/Misc/` may look mixed on its own, yet everything in it can still belong to the trip.

### 4.2 Going down: pick what moves

Start at the folder being organized and visit each folder:

| Result | What happens |
|---|---|
| Container | Open it |
| Protected or already filed | Leave in place |
| One theme | Bundle. Stop here; nothing below is considered |
| Unsure | Bundle, held for review. Stop here |
| Different themes | Open it. File its loose files one by one, and visit each subfolder |

Loose files in containers and split folders go through today's per-file path, unchanged.

### 4.3 Examples

```text
Downloads/                          container
├── Japan Trip 2024/                one theme          → moves whole
│   ├── tickets.pdf
│   ├── budget.xlsx
│   └── Photos/                     one theme          → travels inside
├── Old Desktop/                    different themes   → opened
│   ├── Resume.docx                                    → Career/Resumes/
│   ├── W2-2023.pdf                                    → Finance/Taxes/
│   └── Smith v Jones/              one theme          → moves whole
└── installer.dmg                                      → filed as a single file
```

`Smith v Jones` goes to `Legal/Court Cases/Smith v Jones/`.

`Old Desktop` is opened here because the user chose **Sort individually**, or by the LLM once phase 3 is built. The rules alone need at least two items of each of two intents (§5.1), so today it would be held as unsure.

### 4.4 Protected folders inside other folders

If a folder contains a protected folder at any depth, it is not moved automatically, even with one theme. It is held for review, and the reason names the protected folder. If the user chooses **Keep together**, the whole folder moves, including the project.

If the outer folder is split, the protected folder stays where it is.

### 4.5 System folders

Added 2026-12-27. System folders never move, and **Keep together** cannot override this. They are recognized by location, not name, so the user's own `Documents` folder inside `Downloads` is ordinary.

| Folder | Moves? | Contents |
|---|---|---|
| `/System`, `/Library`, `/Applications`, `/usr`, `~/Library`, `~/Applications` and similar | Never | Never touched, even if the user chooses the folder |
| `Desktop`, `Documents`, `Downloads`, `Movies`, `Music`, `Pictures`, `Public` in the home folder | Never | Organized only when the user chooses that folder itself |
| iCloud Drive and other cloud drives, mounted disks, home folders | Never | Organized only when the user chooses that folder itself |
| The Music and TV apps' library folders | Never | Left alone when `Music` or `Movies` is organized |
| Any folder that contains one of these | Never | Its other contents only when the user chooses that folder itself |

Tidying up never removes a system folder, even an empty one. The duplicate checker still scans them, because it moves nothing while scanning. It never trashes a file from a folder whose contents are never touched.

Packages such as `.app` or `.pages` do not trigger this. They are safe to move inside a bundle.

## 5. The theme test

The checks run in order, and the first one that gives an answer wins.

**Today:** check 4 is phase 3 and is not built, so a folder the rules cannot settle is unsure. Folders are therefore seldom opened without the user's choice.

| # | Check | Result |
|---|---|---|
| 1 | The user already chose for this folder (§7) | The user's choice |
| 2 | The folder has only one item | One theme, or that subfolder's own result |
| 3 | Rules (§5.1) | One theme or different themes |
| 4 | LLM (§5.2) | One theme, different themes or unsure |
| 5 | No LLM, or it failed | Unsure |

Empty folders are ignored and left in place.

### 5.1 Rules

**One theme** if any of these is true:

- All items form a single numbered set (§6), or a numbered run of files such as `scan_001` to `scan_014`.
- The folder is a saved web page: an HTML file and its assets folder.
- At least 80% of items share a distinctive word with the folder name.
- Every item has a detected intent, and it is the same one.

**Different themes** only if both are true:

- The folder name says nothing about its contents: `Misc`, `Stuff`, `New Folder`, `untitled folder`, `Old Desktop`, `Backup` and similar.
- At least two different detected intents are present, each on two or more items.

If both results apply, the answer is **unsure**, and the LLM decides.

Distinctive words come from `PastAnswers.words(in:)`, which already drops common words. Intents come from `FileMetadata.detectedIntent`.

Different file types or categories are never evidence for a split.

### 5.2 LLM

One request per folder that the rules cannot settle.

**Sent:** the folder name, the names of its parent folders within the organized folder, and up to 60 items (name, extension and detected intent, plus the theme of each subfolder). For larger folders, the sample is evenly spaced through the name-sorted list, so it is the same every time. File contents are not sent.

**Asked:** do these items serve one purpose, or the purpose of a parent folder? The prompt states that mixed file types are normal within one purpose.

**Returned:**

```json
{ "themes": ["Japan trip"], "same_purpose": true, "confidence": 0.9, "reasoning": "…" }
```

| Answer | Result |
|---|---|
| `same_purpose: true`, confidence ≥ 0.70 | One theme |
| `same_purpose: false`, confidence ≥ 0.70, two or more themes | Different themes |
| Anything else, including an unusable reply | Unsure |

0.70 is the existing `ClassificationResult.reviewThreshold`.

`OllamaLLMService` currently fixes its reply format to the file classification schema when it is created. The theme test needs its own instance with a theme schema. The schema's field order must match the prompt's example, for the reason noted in `ClassificationSchema.fieldOrder`.

## 6. Numbered sibling folders

Sibling folders that differ only by a number or year are treated as **one item**: one decision, one destination and one dry-run row.

**A set is** two or more sibling folders whose names are equal, ignoring case, after removing a trailing number and an optional marker before it: `part`, `disc`, `disk`, `cd`, `vol`, `volume`, `chapter`, `week` or `module`.

- `Course Week 1`, `Course Week 2` → a set
- `Disc 1`, `Disc 2` → a set
- `Taxes 2023`, `Taxes 2024` → a set. Years count like any other number
- `2023`, `2024` → a set
- `Smith Part 1`, `Jones Part 2` → not a set, because the names differ

Gaps in the numbering are allowed. A member that is protected, or has different themes, is left out and handled by itself. A set is never merged: each member keeps its own folder and contents.

Unrelated folders can share a name, such as `Projects 2023` for work and `Projects 2024` for home. The dry-run row lists the members, and **Sort individually** separates them (§7).

**Where a set goes:** when the parent stays whole, the set travels inside it. When the parent is opened, the members move side by side and keep their names.

If the names are only a number, year, or marker and number, such as `2023` or `Disc 1`, they would lose their meaning. They go inside a folder named after their old parent: `Abbey Road/Disc 1`. If the parent is a container, there is no useful name to borrow, so they move side by side.

If any member's name is taken at the destination, the whole set is held for review, so its parts are never separated.

## 7. Three choices in the dry run

Every bundle and split folder has a menu:

| Choice | Effect |
|---|---|
| **Keep together** | Move the folder whole, to the proposed place or one the user picks |
| **Sort individually** | Open this folder. Its loose files are classified, and its subfolders keep their own results |
| **Leave in place** | Do not move the folder or anything in it |

**Sort individually** opens one level only. The user can choose it again on a subfolder. On a numbered set, it separates the members: each becomes its own row with its own decision, and none is opened.

Files inside an opened folder have not been classified yet, so that happens when the user makes the choice, with progress shown.

### Remembering choices

Choices are appended to `folder-decisions.jsonl`, next to `labels.jsonl` in Application Support. The latest entry for a folder wins. Each one holds:

- the organized folder's path and the folder's path within it, which together identify it. A choice for a set is saved for each member. **Sort individually** on a set is saved as "not part of a set", so later runs separate the members without opening them
- the choice, and the category and subfolder if the user picked them
- the date, and what the theme test had said

A choice applies only to that exact folder, not to others with the same name. If a folder is renamed or moved, it is tested again. After each run, choices for folders that are gone are forgotten, so a new folder with the same name is tested afresh.

If a parent now stays whole, it moves with everything in it, whatever was chosen earlier for its subfolders. The exception is **Leave in place**: a parent containing such a folder is held for review.

These are kept apart from `LabelStore`, whose accuracy figure is about single files.

## 8. Where a bundle goes

A bundle lands at `[prefix/]Category/Subfolder/<folder name>/`.

- **Category and subfolder:** `classifyFile` runs once, on metadata that describes the folder: its name, an empty extension, and a preview made of the theme and item names. The preview goes only where file previews go today.
- **Low confidence:** the existing `needsReview` rule applies. A bundle moves only if both the theme test and the destination are confident, or the user confirms it.
- **Person and region:** taken from the folder name. If it gives none, use the person or region that at least 80% of the loose files resolve to. Names in the preview are not used, so one mention of a person cannot send a whole folder to `Others/`. A new name is held with the same question as for files: is this about that person?

### Name clashes

| At the destination | Action |
|---|---|
| Nothing with that name | Move |
| A folder with identical contents (same relative paths, same file hashes, ignoring `.DS_Store`) | Skip and leave the source in place |
| Anything else with that name | Move with a timestamp added to the name, and a number if several clash, as files do |

Folders are never merged. Dots in folder names are not treated as extensions, so `App v1.2` becomes `App v1.2_<timestamp>`.

A bundle is never moved into itself or one of its own subfolders. If that is where it would go, it is held for review.

## 9. Dry run display

- A bundle is **one row** with its item count: `Japan Trip 2024 (14 files)`. Its reason gives the theme.
- A split folder has a row reading **Opened: different themes**, naming the themes found. It is not counted as a move. Without this row, the user could not choose **Keep together**.
- An unsure folder appears under **Needs Review**, with "Kept together: not sure the contents belong together".
- The summary counts folders and files separately: `3 folders (52 files) and 18 files would move`.
- The CSV gains `Kind` (File, Folder or Set) and `File Count` columns at the end, so existing columns keep their positions.

## 10. Keyword organizer (dropped)

The draft also covered the keyword organizer. It was removed from the app on 2026-12-27, so this section no longer applies. The number is kept so that references to later sections stay valid.

## 11. Moving and undo

- A bundle is one `moveItem` call and one `MoveLog` entry. The log format does not change.
- A set is one entry per member.
- As with files, the entry is written before the move, so an interrupted run can be undone.
- Undo moves the folder back whole, including anything the user added to it since.
- If the original path is taken, the folder stays where it is and is reported as a conflict, as today.
- Hidden files travel with their folder. Symbolic links are moved as they are and never followed.
- Before each move, the app checks that the names of everything in the folder, at every depth, still match the dry run. If they do not, the folder is skipped and reported.

## 12. Components

| Component | Responsibility | Change |
|---|---|---|
| `FolderTree` | Read the disk once into a tree. Mark containers, protected and filed folders, and numbered sets | New |
| `ThemeJudge` | Protocol: items in, theme result out. `RuleThemeJudge`; `LLMThemeJudge` comes with phase 3 | New |
| `FolderPlanner` | Go up, then down (§4). Output bundles, loose files and split folders | New |
| `FolderDecisionStore` | Save and look up the user's choices | New |
| `FileScanning` | Folder comparison and folder name clashes. `organizableFiles` stays for the duplicate finder | Extend |
| `SystemFolders` | Say which folders never move and which may not be touched | New |
| `AIClassifierMover` | Plan from `FolderPlanner` output instead of a flat file list | Change |
| `DryRunRow`, `DryRunListView` | Kind, file count, folder rows and the three choices | Change |

`FolderPlanner` does not touch the disk or the network. It takes a tree and a judge, so tests can use a made-up tree and a stub judge.

## 13. Errors

| Problem | Behavior |
|---|---|
| Folder cannot be read | Leave in place and report it. Its parent is held for review |
| LLM unavailable or times out | Unsure: keep whole and hold for review |
| Run cancelled during planning | Nothing has moved |
| Move fails | Folder stays at the source, is counted as an error, and the run continues |
| `folder-decisions.jsonl` has a bad line | Skip that line, as `LabelStore` does |

## 14. Testing

**Planner, with a stub judge**
- One theme at the top stops the search below it.
- A split parent with a one-theme child moves the child whole.
- A split child inside a one-theme parent travels with the parent.
- An unsure folder is kept whole and does not move.
- A protected folder at any depth holds its parent for review.

**Rules**
- Mixed file types alone never cause a split.
- A folder with a specific name is never split by rules alone.
- Numbered sets: markers, bare names, years, bare years, gaps and mismatched names.

**On disk, in temporary folders**
- Plan, apply, then plan again: the second plan moves no bundles.
- Apply then undo restores the exact original tree, including hidden files.
- Name clashes: identical folder, different folder, and a file with the same name.
- A folder changed after the dry run is skipped.
- An interrupted run that moved a folder can be undone.

**Choices**
- Each of the three choices changes the plan, and is still applied on the next run.

`SubfolderHandlingTests` covers the new rule. System folders are covered by `SystemFoldersTests`.

### Measuring quality

Add labelled example folders to the evaluation harness, covering trips, legal cases, courses, tax years, catch-all folders and nested mixes. Report two figures:

- **Wrong splits:** folders that belong together but were opened. This is the costly mistake. The target is zero on the example set.
- **Wrong keeps:** mixed folders that were kept whole. This is tolerable, since the user can choose **Sort individually**.

## 15. Delivery

Phases 1 and 2 shipped together: without the menu, an unsure folder has no way forward. Phase 3 can ship separately.

1. **Rules only.** (Done) Tree, planner, rules, bundle moves, clashes, undo, and folder rows in the dry run. Unsure folders are held for review.
2. **Three choices.** (Done) The menu, on-demand classification and remembered choices.
3. **LLM theme test.** (Not started) Settles most unsure folders. Add the evaluation set here.
4. **Keyword organizer.** (Dropped)

## 16. Decisions

**Set by the user**
- Folders stay whole until their contents have different themes or functions, applied at every level up.
- The dry run offers Keep together, Sort individually and Leave in place.
- Numbered sibling folders are treated as one, including folders that differ only by year.

**Proposed in the draft, approved 2026-12-26**
- Unsure folders stay where they are until the user confirms, rather than moving whole automatically.
- Anything directly inside `Category/Subfolder/` counts as filed and is not reopened.
- A folder containing a code project is never moved without confirmation.

**Added on 2026-12-27**
- System folders never move (section 4.5).
- The keyword organizer and the rule-based service are removed. A file the AI cannot place is held for review.
