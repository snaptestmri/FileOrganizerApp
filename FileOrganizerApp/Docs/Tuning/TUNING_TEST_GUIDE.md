# Tuning Test Guide

How to tell whether a change made classification better.

## 1. Choose a folder

Use the same files before and after. A copy with 10 to 30 files whose right folder you know is best. Tests only read it.

## 2. Measure before

```bash
EVAL_FOLDER=~/tuning-files EVAL_MAX_FILES=20 EVAL_RUN_LABEL=before swift test --filter ClassifierComparisonTests.testCompareAll
```

This prints the answer, confidence and time per file for plain rules (the baseline) and for Ollama.

## 3. Change one thing

| Change | How |
|---|---|
| Model | `EVAL_MODEL=llama3.1:8b` in front of the command, after `ollama pull` |
| Temperature | `EVAL_TEMPERATURE=0.2` |
| Prompt | Edit `ClassificationPromptBuilder` |
| Correction rules | Edit `ClassificationConstants.normalizeLLMClassification` |

`EVAL_USE_EXAMPLES` and `EVAL_PROMPT_VARIANT` are read but have no effect: the prompt always has its examples and has one form.

## 4. Measure after and compare

Look at, in this order:

1. **Wrong and confident.** Wrong folder with 70% or more. These would move, so they matter most.
2. **Wrong but held.** The user has to fix them.
3. **Right but held.** Extra work, no harm.
4. **Time per file.**

Average confidence is not accuracy. A model can be sure and wrong.

Agreement with the plain rules is not accuracy either. It only shows where the two differ.

## 5. Make it permanent

- **Model:** change `OllamaLLMService.defaultModel`. The app and the tools both use it.
- **Other parameters:** change the defaults in `OllamaLLMService.init`.
- Run `swift test`. `ClassificationSchemaTests` and `LLMNormalizationTests` protect earlier fixes.

## What evaluation leaves out

The profile, known people, your earlier corrections, and whole-folder decisions. To judge those, use a dry run in the app.

A sweep over many settings and scoring against labeled files are planned. See [the design](../Architecture/CLASSIFICATION_EVALUATION_DESIGN.md).
