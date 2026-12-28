# Classification Evaluation

Shared harness for running files through a classifier and comparing classifiers. It can also score a classifier against labelled files. Tuning sweeps are planned.

> **Fallback here means plain rules** (`FallbackClassifier`). It is a baseline for these tools only. The app itself has no rule-based service: when the AI cannot place a file, it is held for review. Evaluation reads files and never moves them.

**Design (architecture, pros/cons, alternatives):** [CLASSIFICATION_EVALUATION_DESIGN.md](../Architecture/CLASSIFICATION_EVALUATION_DESIGN.md)

## Overview


| Component                         | Role                                                          |
| --------------------------------- | ------------------------------------------------------------- |
| `EvaluationConfig`                | Folder, limits, model/temperature, prompt variant, run label  |
| `ClassificationEvaluationHarness` | Discover files, run classification, build rows                |
| `EvaluationReport`                | Aggregates + `printReport()` / `exportJSON()` / `exportCSV()` |


Implementation lives under `FileOrganizerApp/Models/Services/Evaluation/`.

## Prerequisites

- **Fallback / stub tests:** No extra setup; run in CI (`StubLLMService` lives in the test target only).
- **Ollama comparison:** `ollama serve` and `ollama pull qwen2.5:7b`. It is skipped when Ollama is not running.

## Environment variables


| Variable              | Description                                                 |
| --------------------- | ----------------------------------------------------------- |
| `EVAL_FOLDER`         | Folder to scan (`~` expanded). Alias: `QUICK_TUNING_FOLDER` |
| `EVAL_MAX_FILES`      | Max files per run (default: 5)                              |
| `EVAL_MODEL`          | Ollama model name (default: `qwen2.5:7b`)                   |
| `EVAL_TEMPERATURE`    | LLM temperature (default: `0.1`)                            |
| `EVAL_USE_EXAMPLES`   | Read, but has no effect: the prompt always has the examples |
| `EVAL_PROMPT_VARIANT` | Read, but has no effect: there is one prompt                |
| `EVAL_RUN_LABEL`      | Label in reports and CSV                                    |
| `EVAL_USE_OLLAMA`     | Reserved; not used by any test yet                          |


## Running tests (phase 0)

```bash
# Uses ~/Downloads when EVAL_FOLDER is unset (sample fixtures if empty)
swift test --filter EvaluationHarnessTests

# Override folder and file count
EVAL_FOLDER=~/Documents EVAL_MAX_FILES=5 swift test --filter EvaluationHarnessTests
```

`EvaluationHarnessTests` loads config via `EvaluationConfig.forHarnessTests()`, which calls `fromEnvironment()` and defaults to `~/Downloads` when no folder env var is set.

## Swift usage

```swift
let harness = ClassificationEvaluationHarness()
var config = EvaluationConfig.forHarnessTests { $0.runLabel = "stub" }

let fileSet = try harness.discoverFiles(config: config)
defer {
    if let dir = fileSet.cleanupDirectory {
        try? FileManager.default.removeItem(at: dir)
    }
}

let report = await harness.evaluate(
    fileSet: fileSet,
    config: config,
    llmService: StubLLMService.fast()
)

report.printReport()
let csv = report.exportCSV()
let json = report.exportJSON()
```

### Fallback-only run

```swift
let report = await harness.evaluateFallbackOnly(fileSet: fileSet, config: config)
```

### One-shot discover + evaluate

```swift
let (report, fileSet) = try await harness.evaluateDiscoveredFiles(
    config: config,
    llmService: StubLLMService.fast()
)
```

## Report metrics

- **averageConfidence** — mean model confidence (not the same as accuracy). The app holds anything under 70% for review, or 80% for Personal/General
- **averageDurationMs** — mean latency per file
- **fallbackRate** — share of rows where the LLM failed and rules answered. In the app, these files would be held for review
- **categoryDistribution** / **subfolderDistribution** — counts for tuning

## Phase 1: Compare classifiers

Runs the **same files** through Fallback, Ollama (if running), and OpenAI (if API key set), then reports agreements and disagreements.

```bash
# Fallback always; Ollama/OpenAI when available (OpenAI skipped without key)
swift test --filter ClassifierComparisonTests.testCompareAll

# Controlled fixture folder (fallback only)
swift test --filter ClassifierComparisonTests.testCompareFallbackOnFixtures

# Include Ollama (skips if not running)
swift test --filter ClassifierComparisonTests.testCompareWithOllamaWhenAvailable

EVAL_FOLDER=~/Downloads EVAL_MAX_FILES=10 swift test --filter ClassifierComparisonTests.testCompareAll
```

OpenAI key: `OPENAI_API_KEY` env var or `openai_api_key` in app UserDefaults.

Output: console report (`printReport`) and `exportCSV()` with columns per backend plus `allAgree`.

## Accuracy

`Tests/LabelledFiles.swift` holds 51 invented files, each with the folder a person would choose. `AccuracyTests` classifies them as the app does and compares.

```bash
swift test --filter AccuracyTests.testLiveOllamaAccuracy
```

It takes about a minute, and is skipped when Ollama or its model is missing. To score another local model, set `EVAL_MODEL` (the default model must still be installed). For a cloud service, call `harness.evaluate(labelled:config:llmService:)` with that service.

| Figure | Meaning |
| --- | --- |
| Right folder | Same category and subfolder |
| Right category | Same category |
| Wrong and would be moved without review | The mistakes the user may not notice. Keep this low first |
| Held for review | Waits for the user, right or wrong |

**Baseline, 27 December 2026, `qwen2.5:7b`:**

| Prompt | Right folder | Right category | Wrong and moved | Held |
| --- | --- | --- | --- | --- |
| Before the privacy changes, run 1 | 40 (78%) | 45 (88%) | 4 | 8 |
| Before the privacy changes, run 2 | 39 (76%) | 45 (88%) | 5 | 8 |
| After the privacy changes, run 1 | 39 (76%) | 46 (90%) | 5 | 8 |
| After the privacy changes, run 2 | 39 (76%) | 45 (88%) | 6 | 7 |

The same prompt varies by a file or so between runs, so one file more or less means nothing. The test fails below 70%. The set covers single files without a profile, known people or earlier answers. It is small and invented, so your own files may score differently.

When you add files, follow the rules at the top of `LabelledFiles.swift`.

## Next phases

1. ~~**Compare**~~ — `ClassifierComparisonTests`
2. **Tuning** — multi-config runs + optional `ABTestingService` wiring
3. ~~**Accuracy**~~ — `AccuracyTests`

