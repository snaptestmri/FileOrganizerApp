# Automated Tests

```bash
swift test
```

Tests use stub services and temporary folders. No test moves files outside them. The evaluation and tuning tests use made-up sample files, and Ollama when it is running. They read your own files only if you name a folder in `EVAL_FOLDER` or `QUICK_TUNING_FOLDER`.

## Suites

| Suite | Covers |
|---|---|
| **Moving and safety** | |
| `SystemFoldersTests` | System folders never move, and their contents are not touched |
| `OrganizerSafetyTests` | Clashes, identical copies, projects, duplicate finder |
| `DuplicateTrashTests` | Either copy can be trashed, never the last, changed or system one |
| `RunReliabilityTests` | Many files with one name; stopping a run |
| `RegionQuestionTests` | Asking about a region found only in the text |
| `OllamaStatusTests` | Ollama running, and its model installed |
| `OpenAILLMServiceTests` | The request to OpenAI and its errors |
| `KeywordHintTests` | Keywords match whole words; a rule never files on its own |
| `UndoLaterTests` | Undo after closing, renaming, or missing files |
| `UndoListTests` | The list of runs that can be undone, their order, and naming items that did not go back |
| `UndoSafetyTests` | Move logs that point outside the organized folder |
| `ServiceFailureTests` | Stopping when the AI does not answer, asking again, retries |
| `ReadingLimitsTests` | Time, memory and disk used to read files; text encodings |
| `APIKeyStoreTests` | Keys in the Keychain, and moving old ones there |
| `CloudConfirmationTests` | Nothing is sent to a cloud service before the user agrees |
| `UntrustedTextTests` | Files that try to give the AI orders |
| `ErrorLogTests` | The error log, and what it leaves out |
| `DebugLogTests` | The debug log: off by default, follows items by number, and what it leaves out |
| `CSVTests` | Exports that a spreadsheet cannot run |
| `ProfileStoreTests` | Where the profile is kept, moving old files there, damaged files |
| `MoveReviewAndUndoTests` | Nothing moves before confirming; the log; undo; interrupted runs |
| `DryRunTests` | Rows, counts and CSV |
| **Folders** | |
| `FolderTreeTests` | Containers, protected and filed folders |
| `ThemeRulesTests` | One theme, different themes, unsure |
| `NumberedNameTests` | Numbered and yearly names |
| `FolderPlannerTests` | Which folders stay whole, are opened, or form sets |
| `FolderDestinationTests` | Person and region for whole folders |
| `FolderMoveTests` | Moving and undoing whole folders |
| `FolderDecisionStoreTests` | Remembered choices |
| `SubfolderHandlingTests` | Files in subfolders and their context |
| **Classification** | |
| `AIClassificationTests`, `AIClassificationIntegrationTests` | See [AIClassificationTests_README.md](AIClassificationTests_README.md) |
| `ClassificationSchemaTests` | Allowed folders and the request sent to Ollama |
| `FiledFilesTests` | Files already filed stay put and cost no request |
| `PromptPrivacyTests` | What the prompt may and may not hold |
| `LabelPrivacyTests` | Saved answers hold no file text and can be cleared |
| `AccuracyTests` | Score on the labelled files; the live part needs Ollama |
| `AnthropicLLMServiceTests` | The request sent to Claude and reading its answers |
| `LLMNormalizationTests` | Corrections of known AI mistakes |
| `ReviewAndLearningTests` | Holding uncertain files, reusing answers, AI failures |
| `CorrectionAndLabelTests` | Saving corrections |
| `SubjectLocationTests`, `DestinationTests` | Person, region and final path |
| **Tools** | |
| `EvaluationHarnessTests`, `ClassifierComparisonTests` | See [EVALUATION.md](EVALUATION.md) |
| `QuickTuningTestMinimal` | See [RUN_TUNING_TEST.md](../Tuning/RUN_TUNING_TEST.md) |
| `NewArchitectureTests`, `ABTestingServiceTests` | Manager, telemetry, A/B testing |
| `iCloudFileManagerTests` | The iCloud placeholder |

Shared helpers: `StubLLMService`, `AllureSteps`, `TestUtilities`.

## Run some of them

```bash
swift test --filter SystemFoldersTests
```

```bash
swift test --filter ReviewAndLearningTests.testWithoutRulesAFailedAnswerWaitsForReviewAndSaysWhy
```

`FileOrganizerApp/scripts/run_tests.sh` deletes `.build` and runs everything. Run it from the project root.

## On GitHub (CI)

[tests.yml](../../../.github/workflows/tests.yml) builds the app and runs every suite on each pull request and each push to `main`. There is no Ollama and no API key there, so the tests that need a real AI service skip themselves. Run those on your Mac, with Ollama running, before changing the prompt or the model.

## Allure report

Shows pass or fail for each step. Needs Xcode and Node.js.

```bash
./FileOrganizerApp/scripts/run_tests_with_allure.sh --open
```

For one test, add `--filter AIClassificationIntegrationTests/testEndToEndClassificationWorkflow`.

To rebuild the report without running the tests again:

```bash
./FileOrganizerApp/scripts/regenerate_allure_report.sh
```

```bash
npx allure open allure-report
```

Opening `index.html` directly often shows an empty report, because the page loads its data over HTTP.

Reports (`allure-report*/`, `TestResults/`) are not kept in git. Make them again when you need them.

To add steps to a test:

```swift
AllureStep.run("Plan the moves") {
    XCTAssertEqual(plan.count, 1)
}
```

## Adding tests

- Put the test in the suite for the feature, or make a new file in `Tests/`.
- Use a temporary folder and remove it in `tearDown`.
- **Never use a store's default location** (`LabelStore.shared`, `ProfileStore.shared`, `FolderDecisionStore.shared`). They are the user's own files. Pass a temporary `fileURL`. Two old tests overwrote the user's keyword file this way.
- Use `StubLLMService` instead of a real service.
