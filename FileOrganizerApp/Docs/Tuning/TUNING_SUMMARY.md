# Tuning Summary

Where things stand, updated 2026-12-27.

## Results so far

| Change | Why |
|---|---|
| Default model `llama3.2:3b` → `qwen2.5:7b` | Followed the prompt and folder list better |
| JSON schema instead of free JSON | No more invented folders |
| Fixed field order in the schema | Stopped wrong Projects answers and endless reasoning |
| Answer limit 200 → 300 tokens | Answers were cut off |
| Past answers at the end of the prompt | Ignored further up |
| Files held below 70%, or 80% for Personal/General | Unclear files were moved |
| No rules when the AI fails | Guesses looked like answers |

## Tools

| Tool | Use |
|---|---|
| [`QuickTuningTestMinimal`](RUN_TUNING_TEST.md) | Look at a few answers |
| [`ClassifierComparisonTests`](TUNING_TEST_GUIDE.md) | Compare models and services on the same files |
| `EvaluationHarnessTests` | Check that the tools themselves work |

## Next

1. ~~Labeled files, to measure accuracy instead of confidence~~ Done: see [EVALUATION.md](../Testing/EVALUATION.md#accuracy)
2. A sweep over models and settings
3. An AI test for whether a folder has one theme, measured on example folders ([design](../Architecture/FOLDER_BUNDLE_DESIGN.md#measuring-quality))
