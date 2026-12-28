# Subfolder Handling

How the AI organizer treats folders inside the chosen folder. The full design is in [FOLDER_BUNDLE_DESIGN.md](FOLDER_BUNDLE_DESIGN.md).

> **History:** the first version ignored subfolders. The second pulled every file out of them. Since December 2026 folders stay whole unless their contents have different themes. The keyword organizer, which had its own scan, was removed on 2026-12-27.

## What happens to each folder

| Folder | Result |
|---|---|
| Contents share a theme | Moves whole |
| Contents have different themes | Opened; each file and subfolder is judged separately |
| Unsure | Kept together and held for review |
| Numbered or yearly siblings | Move as a set |
| Already one of the app's own folders (`Finance/Taxes`) | Left as it is |
| Code project | Left as it is |
| System folder | Never moved |

```
Downloads/
├── scan.pdf              classified as a file
├── Taxes 2023/  ┐
├── Taxes 2024/  ┘        one set → Finance/Taxes
├── Stuff/                different themes → opened
│   ├── resume.docx       → Career/Resumes
│   └── lease.pdf         → Legal/Contracts
└── MyApp/ (Package.swift) code project, stays
```

The user can overrule this for any folder in the dry run, and the choice is remembered.

## Folder context in the prompt

For a single file the AI also gets:

- **Parent folder name.** `report.pdf` in `Financial` is easier to place than `report.pdf` alone.
- **Folder depth.**
- **Names of other files in the folder.**

These help when the name and the text are unclear. What the file is for still comes first.

A folder that moves whole is described by its own name, a list of what is in it, and the intent its files share, if any.
