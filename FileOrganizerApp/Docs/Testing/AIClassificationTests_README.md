# AI Classification Tests

What `AIClassificationTests` and `AIClassificationIntegrationTests` cover. For all suites see [AutomatedTests-README.md](AutomatedTests-README.md).

```bash
swift test --filter AIClassificationTests
```

```bash
swift test --filter AIClassificationIntegrationTests
```

No AI service is needed. `StubLLMService` stands in for one.

## AIClassificationTests

| Area | Tests |
|---|---|
| `FileMetadata` | `testFileMetadataExtraction`, `testFileMetadataWithPreview`, `testFileMetadataWithoutPreview`, `testFileMetadataPatternDetection`, `testFileMetadataSiblingFiles`, `testFileMetadataToJSON`, `testFileMetadataToDescription` |
| `ClassificationResult` | `testClassificationResultCreation`, `testClassificationResultCodable`, `testClassificationResultWithoutReasoning` |
| `FallbackClassifier` | `testFallbackClassifierBasic`, `…PDF`, `…Image`, `…Video`, `…Code`, `…Batch`, `…Performance` |
| `FileClassificationManager` | `testFileClassificationManagerInitialization`, `testFileClassificationManagerWithFallback`, `testStubLLMService`, `testCompleteClassificationWorkflow`, `testClassificationWithInvalidMetadata`, `testBatchClassificationPerformance` |
| `AIClassifierMover` | `testAIClassifierMoverInitialization`, `testAIClassifierMoverWithEmptyFolder` |

## AIClassificationIntegrationTests

| Test | Checks |
|---|---|
| `testEndToEndClassificationWorkflow` | From files to classified results |
| `testFileOrganizationWithAIClassifier` | Files arrive in the right folders |
| `testFileClassificationManagerFallbackChain` | Rules answer when the AI fails (evaluation setting) |
| `testFileClassificationManagerWithMultipleServices` | More than one service |
| `testLargeBatchProcessing` | Many files |
| `testClassificationWithMissingFiles` | Files that disappear |
| `testMetadataConsistency`, `testClassificationConsistency` | Same input, same result |

## About the fallback tests

`FallbackClassifier` is a baseline for the evaluation tools. The app does not use its answers: it sets `useFallbackOnFailure = false`, and a file the AI cannot place waits for review. That is covered by `testWithoutRulesAFailedAnswerWaitsForReviewAndSaysWhy` in `ReviewAndLearningTests`.

## Not covered

- Live requests to OpenAI and Anthropic, apart from `testCompareAllWithOpenAIWhenKeyConfigured`, which runs only with a key
- The screens. Check those by hand: [MANUAL_TEST_INSTRUCTIONS.md](MANUAL_TEST_INSTRUCTIONS.md)
