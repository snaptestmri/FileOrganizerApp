# File Organizer App

A macOS app for organizing files with **AI-powered classification**. Built with SwiftUI and Swift Package Manager.

## Features

| Feature | Description |
|---------|-------------|
| **AI Classification** | Sort files and whole folders with Ollama, OpenAI, or Anthropic. Review first, undo after |
| **Duplicate Checker** | Find duplicate files across folders, show them in Finder, and move extra copies to the Trash |
| **iCloud File Browser** | Placeholder; lists nothing yet |
| **Settings** | API keys, your profile, known people, logs |

## Requirements

- macOS 14+
- Swift 5.9+
- [Ollama](https://ollama.com/) for local AI classification, or an OpenAI or Anthropic API key

## Quick start

```bash
# Clone and enter the repo
cd FileOrganizerApp

# Build and run
swift build
swift run

# Run tests (GitHub also runs them on every pull request)
swift test

# Run a focused test suite
swift test --filter EvaluationHarnessTests
swift test --filter ClassifierComparisonTests
```

### Local AI (Ollama)

```bash
brew install ollama
ollama serve
ollama pull qwen2.5:7b
```

Then choose **Ollama (Local AI)** in the app’s AI Classification flow.

### Cloud AI (optional)

Configure API keys via **Settings** in the app, or see [API_KEY_CONFIGURATION.md](API_KEY_CONFIGURATION.md).

---

## Classification backends

| Backend | Internet | API key | Best for |
|---------|----------|---------|----------|
| **Ollama** | No (localhost) | None | Private, offline AI filing |
| **OpenAI** | Yes | Required | High-quality cloud classification |
| **Anthropic** | Yes | Required | Claude-based classification |

The app sends **file metadata and a short text preview** (when available) to the chosen service. If no service is available, it says what to set up and stops.

Evaluation and comparison tooling lives under `FileOrganizerApp/Models/Services/Evaluation/`.

---

## Project structure

```
FileOrganizerApp/
├── FileOrganizerApp/           # App target
│   ├── FileOrganizerApp.swift  # App entry point
│   ├── Views/                  # SwiftUI views
│   └── Models/
│       ├── Core/               # FileMetadata, ClassificationResult, …
│       ├── Services/
│       │   ├── Classification/ # Manager, prompts, filing
│       │   ├── Evaluation/     # Harness, compare, config
│       │   ├── Folders/        # Whole folders, system folders
│       │   └── LLM/            # Ollama, OpenAI, Anthropic
│       ├── Storage/            # Profiles, labels, API keys
│       ├── Utilities/          # Logs, CSV
│       └── Constants/          # Taxonomy, regions
├── Tests/                      # XCTest suites
├── .github/workflows/          # CI: build and test on GitHub
├── Docs/Guides/                # Cross-cutting developer guides
└── FileOrganizerApp/Docs/      # Detailed app documentation
```

See also [FileOrganizerApp/Models/README.md](FileOrganizerApp/Models/README.md) for the models layer.

---

## Documentation

All project documentation is indexed here. Start with the section that matches your goal.

### Getting started

| Document | Description |
|----------|-------------|
| [Offline Classification Guide](FileOrganizerApp/Docs/Guides/OFFLINE_CLASSIFICATION_GUIDE.md) | Install, run offline, troubleshoot |
| [How Ollama Works](FileOrganizerApp/Docs/Guides/HOW_OLLAMA_WORKS.md) | Local LLM setup and behavior |
| [API Key Configuration](API_KEY_CONFIGURATION.md) | OpenAI and Anthropic key setup |
| [Logs](FileOrganizerApp/Docs/Guides/LOGS.md) | Where the logs are, what they hold, debug logging, size limits |
| [LLM Classification Requirements](FileOrganizerApp/Docs/Guides/LLM_CLASSIFICATION_REQUIREMENTS.md) | What the app must do, and what is done |

### Architecture & design

| Document | Description |
|----------|-------------|
| [Design Document](FileOrganizerApp/Docs/Architecture/DESIGN_DOCUMENT.md) | System architecture, components, data flow |
| [Architecture Blocks](FileOrganizerApp/Docs/Architecture/ARCHITECTURE_BLOCKS.md) | Visual diagrams and component blocks |
| [Classification Evaluation Design](FileOrganizerApp/Docs/Architecture/CLASSIFICATION_EVALUATION_DESIGN.md) | Evaluation harness design (phases 0–3) |
| [Subject & Location Filing](FileOrganizerApp/Docs/Architecture/SUBJECT_AND_LOCATION_FILING_DESIGN.md) | Subject/location-based filing design |
| [Subfolder Analysis](FileOrganizerApp/Docs/Architecture/SUBFOLDER_ANALYSIS.md) | How files in subfolders are handled |
| [Keeping Folders Together](FileOrganizerApp/Docs/Architecture/FOLDER_BUNDLE_DESIGN.md) | When folders move whole and when they are opened |

### Testing & evaluation

| Document | Description |
|----------|-------------|
| [Evaluation Guide](FileOrganizerApp/Docs/Testing/EVALUATION.md) | **Start here** — harness, env vars, compare runs |
| [How to Test Classifiers](FileOrganizerApp/Docs/Testing/HOW_TO_TEST_CLASSIFIERS.md) | Manual and automated classifier testing |
| [Classifier Testing Guide](FileOrganizerApp/Docs/Testing/CLASSIFIER_TESTING_GUIDE.md) | Detailed testing strategies and scenarios |
| [Manual Test Instructions](FileOrganizerApp/Docs/Testing/MANUAL_TEST_INSTRUCTIONS.md) | Step-by-step manual QA |
| [AI Classification Tests](FileOrganizerApp/Docs/Testing/AIClassificationTests_README.md) | `AIClassificationTests` suite |
| [Automated Tests](FileOrganizerApp/Docs/Testing/AutomatedTests-README.md) | Automated test overview |
| [XCTest HTML Report Setup](FileOrganizerApp/Docs/Testing/XCTEST_HTML_REPORT_SETUP.md) | Single-page test report, as an alternative to Allure |

**Common evaluation commands:**

```bash
# Harness tests (no Ollama required)
swift test --filter EvaluationHarnessTests

# Compare Fallback vs Ollama on your folder
EVAL_FOLDER=~/Downloads EVAL_MAX_FILES=10 \
  swift test --filter ClassifierComparisonTests.testCompareWithOllamaWhenAvailable

# Compare all available backends
EVAL_FOLDER=~/Downloads swift test --filter ClassifierComparisonTests.testCompareAll
```

### Tuning & optimization

| Document | Description |
|----------|-------------|
| [Tuning Ollama Classifier](FileOrganizerApp/Docs/Tuning/TUNING_OLLAMA_CLASSIFIER.md) | Model, temperature, prompt tuning |
| [Tuning Test Guide](FileOrganizerApp/Docs/Tuning/TUNING_TEST_GUIDE.md) | How to run tuning experiments |
| [Run Tuning Test](FileOrganizerApp/Docs/Tuning/RUN_TUNING_TEST.md) | Quick tuning test commands |
| [Quick Tuning Reference](FileOrganizerApp/Docs/Tuning/QUICK_TUNING_REFERENCE.md) | Cheat sheet for tuning parameters |
| [Tuning Summary](FileOrganizerApp/Docs/Tuning/TUNING_SUMMARY.md) | Tuning results and notes |

### Developer guides

| Document | Description |
|----------|-------------|
| [Best Practices](Docs/Guides/BEST_PRACTICES.md) | Code quality, security, performance, testing |
| [Classifier Improvements](FileOrganizerApp/Docs/Guides/CLASSIFIER_IMPROVEMENTS.md) | What was improved and why, and ideas |
| [Models README](FileOrganizerApp/Models/README.md) | Models directory layout |
| [Diagrams](Docs/diagrams/file-organizer-diagrams.html) | Flows and decision trees, as a page |

---

## Key concepts

**Privacy:** For each file, the AI gets its name, type, size, dates and parent folder name, up to 5 neighbouring file names, its keywords, the web site it was downloaded from (never the full address), and up to 500 characters of its text. It also gets your name, aliases and default region. A known person is named only when the file mentions them. Whole files, full paths and document authors are never sent. With Ollama this stays on your Mac; with OpenAI or Anthropic it goes to them. Files that are already filed are not sent at all.

**Folders:** A folder stays whole until its contents have different themes. System folders never move.

**Nothing moves unseen:** every run is a dry run first, and a move can be undone.

**Logs:** Errors are saved in `~/Library/Logs/FileOrganizerApp`, without file names, contents or keys. For more detail, turn on **Debug Logging** in Settings. See [Logs](FileOrganizerApp/Docs/Guides/LOGS.md).

**When the AI fails:** the file is not guessed by rules. It is listed under Needs Review with the reason and stays where it is. `FallbackClassifier` (filename, preview and extension rules) is used only by the evaluation tools and tests.

**Evaluation phases:**

| Phase | Status | Purpose |
|-------|--------|---------|
| 0 — Shared harness | Done | `EvaluationConfig`, `ClassificationEvaluationHarness`, reports |
| 1 — Compare | Done | Side-by-side Fallback / Ollama / OpenAI comparison |
| 2 — Tuning / A/B | Planned | Multi-config sweeps, `ABTestingService` wiring |
| 3 — Labeled accuracy | Done | 51 labelled files, right folder / right category, `AccuracyTests` |

---

## Implementation status

**Done:** AI classification, dry run with review, undo, whole folders, system folder protection, person and region filing, learning from corrections, duplicate checker, error and debug logs, evaluation harness and comparison.

**Not working:** iCloud File Browser (placeholder).

**Planned:** AI theme test for folders, tuning sweeps, image content.

Open gaps and fixes are in the [backlog](Docs/BACKLOG.md).

---

## License

See repository settings for license information.
