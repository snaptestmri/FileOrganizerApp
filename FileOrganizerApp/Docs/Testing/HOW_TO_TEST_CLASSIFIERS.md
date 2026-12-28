# How to Test the AI Services

Short version. Details are in [CLASSIFIER_TESTING_GUIDE.md](CLASSIFIER_TESTING_GUIDE.md).

## Automated

```bash
swift test --filter AIClassificationTests
```

No setup needed.

## In the app

1. Open **AI Classification**, choose a folder, and press **Run AI Classification**.
2. Choose a service and press **Dry Run**.
3. Read the list. Nothing has moved.
4. Press **Cancel** to leave everything as it is.

| Service | Needs |
|---|---|
| Ollama | `ollama serve` and `ollama pull qwen2.5:7b` |
| OpenAI, Anthropic | An API key in **Settings**, and internet |

## Compare on the same files

```bash
EVAL_FOLDER=~/Downloads EVAL_MAX_FILES=10 swift test --filter ClassifierComparisonTests.testCompareAll
```

This runs plain rules as a baseline and Ollama if it is running. It reads files and moves nothing. See [EVALUATION.md](EVALUATION.md).

## Problems

| Problem | Check |
|---|---|
| Ollama is "(Unavailable)" | `curl http://localhost:11434/api/tags`; start it with `ollama serve` |
| Everything needs review with "LLM failed" | `ollama list` must show the model. For cloud services, check the key, the credit and the model name |
| Slow | The first file waits for the model to load. Try a smaller folder |
