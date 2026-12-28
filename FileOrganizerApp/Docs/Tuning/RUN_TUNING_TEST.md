# Run the Tuning Test

Classifies up to 5 of your files with Ollama and prints the answers. It moves nothing.

```bash
ollama serve
```

In another terminal, from the project root:

```bash
QUICK_TUNING_FOLDER=~/Downloads swift test --filter QuickTuningTestMinimal.testQuickTuningSimple
```

Without `QUICK_TUNING_FOLDER` it uses `~/Downloads`. If the folder has no files, it makes sample files. To test more files, change `maxFiles` in [QuickTuningTestMinimal.swift](../../../Tests/QuickTuningTestMinimal.swift).

## Output

```
   Taxes2025.pdf
      → Finance/Taxes
      Method: llm
      Confidence: 0.95
      Time: …ms
      Reasoning: 'taxes' keyword → Finance/Taxes
```

`Method: fallback` means Ollama failed for that file and plain rules answered. In the app, that file would be held for review.

## Problems

| Message | Fix |
|---|---|
| Ollama is not available (test skipped) | `ollama serve`, then `ollama pull qwen2.5:7b` |
| Test folder does not exist (test skipped) | Check the path |

To compare models or services see [TUNING_TEST_GUIDE.md](TUNING_TEST_GUIDE.md).
