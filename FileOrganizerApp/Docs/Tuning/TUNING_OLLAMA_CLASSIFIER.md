# Tuning the Ollama Classifier

What can be tuned, and what was learned so far. For the settings at a glance see [QUICK_TUNING_REFERENCE.md](QUICK_TUNING_REFERENCE.md); for measuring see [TUNING_TEST_GUIDE.md](TUNING_TEST_GUIDE.md).

## 1. Your own corrections

The cheapest tuning needs no code. Correct a file in the dry run, and:

- the same file gets your answer next time;
- up to 5 of your answers for similar files are added to the end of the prompt. This works only with Ollama.

They are at the end because `qwen2.5:7b` ignored them further up.

## 2. The prompt

In [ClassificationPromptBuilder.swift](../../Models/Services/Classification/ClassificationPromptBuilder.swift). Its parts: profile, allowed folders, principles, examples, file details, output format, your answers.

- **Add an example** when one kind of file goes wrong. Give the real name pattern and the reason.
- **Add a principle** when several kinds go wrong for the same reason.
- **Say what it is not** when two folders are confused: "reference letter → Career/Work (NOT Identity)".
- Keep the example fields in the same order as `ClassificationSchema.fieldOrder`.
- Do not use an example as a rule. The model copies examples too eagerly; Identity and Resumes needed correction rules because of that.

A longer prompt makes every file slower.

## 3. The answer format

The JSON schema allows only valid category and subfolder pairs, so the model cannot invent folders. Two lessons, both covered by `ClassificationSchemaTests`:

- **Field order matters.** Ollama builds its grammar in the order the schema is sent. With a random order, the model was pushed into Projects. With an alphabetical order, it got stuck in "reasoning".
- **Leave room for the answer.** At 200 tokens some answers were cut off. It is now 300.

## 4. The model

The default is `qwen2.5:7b`. To try another:

```bash
ollama pull llama3.1:8b
```

```bash
EVAL_MODEL=llama3.1:8b EVAL_FOLDER=~/Downloads swift test --filter ClassifierComparisonTests.testCompareAll
```

Smaller models such as `llama3.2:3b` are faster and need less memory, but follow the prompt less well. Measure on your own files before changing `OllamaLLMService.defaultModel`.

## 5. Parameters

| Parameter | Now | Effect |
|---|---|---|
| `temperature` | 0.1 | Higher gives more variation, which filing does not need |
| `topP` | 0.95 | Little effect at a low temperature |
| `topK` | 40 | Same |
| `timeoutInterval` | 120 s | Raise it if a large model times out while loading |
| `maxResponseTokens` | 300 | Too low cuts answers off |

## 6. Correction rules

`ClassificationConstants.normalizeLLMClassification` fixes mistakes the model keeps making, such as bank statements filed as taxes. Use it for clear, narrow cases, and add a test to `LLMNormalizationTests`. An answer that follows the user's own correction is not changed.

Do not add a rule that picks a folder when the AI gives no answer. Those files are held for review on purpose.

## 7. Review thresholds

In `ClassificationResult`: 0.70, and 0.80 for Personal/General, where models put unclear files with about 75% confidence. Lower values move more files without asking, including wrong ones.

## 8. Speed

- Files are sent 10 at a time. Ollama may still handle them one by one, and the waiting counts toward the timeout. Use a smaller batch in `AIClassifierMover.classifyAll` if you see timeouts.
- The first request loads the model.
- Whole folders cost one request, so keeping folders together also saves time.

## Not built

Several prompt forms, a sweep over many settings, and a score against labeled files. `ABTestingService` exists but is not connected to classification. `useExamples` and `promptVariant` can be set but change nothing.
