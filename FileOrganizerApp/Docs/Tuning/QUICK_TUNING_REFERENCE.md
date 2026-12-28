# Quick Tuning Reference

## Current settings

| Setting | Value | Where |
|---|---|---|
| Model | `qwen2.5:7b` | `OllamaLLMService.defaultModel` |
| Temperature | 0.1 | `OllamaLLMService.init` |
| Top P | 0.95 | same |
| Top K | 40 | same |
| Longest answer | 300 tokens | same |
| Timeout | 120 s, up to 2 retries | same |
| Answer format | JSON schema with the allowed folders | `ClassificationSchema` |
| Review below | 70%, or 80% for Personal/General | `ClassificationResult` |
| Text preview | 500 characters | `AIClassifierMover.classifyAll` |
| Files at a time | 10 | same |

## Try another setting without changing code

```bash
EVAL_MODEL=llama3.1:8b EVAL_TEMPERATURE=0.2 EVAL_FOLDER=~/Downloads swift test --filter ClassifierComparisonTests.testCompareAll
```

## In code

```swift
let service = OllamaLLMService(model: "llama3.1:8b", temperature: 0.2)
let manager = FileClassificationManager(llmService: service)
```

## Which knob

| Problem | Try first |
|---|---|
| One kind of file goes wrong | Correct it in the dry run; then a principle or example in the prompt |
| Same wrong answer despite the prompt | A rule in `normalizeLLMClassification`, with a test |
| Many files held with "LLM failed" | Is the model pulled? Is it timing out? |
| Too slow | A smaller model, or fewer files at a time |
| Answers vary between runs | Lower temperature |

`useExamples` and `promptVariant` currently change nothing.

More: [TUNING_OLLAMA_CLASSIFIER.md](TUNING_OLLAMA_CLASSIFIER.md) · [TUNING_TEST_GUIDE.md](TUNING_TEST_GUIDE.md)
