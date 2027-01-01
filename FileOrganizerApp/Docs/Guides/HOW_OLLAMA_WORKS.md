# How Classification with Ollama Works

What happens to a file between **Dry Run** and **Move** when the service is Ollama. The steps are the same for OpenAI and Anthropic, except that the prompt goes to their servers and does not contain your earlier answers.

## Overview

```
File
 │  1. Read metadata and up to 500 characters of text     FileMetadata
 │  2. Same file answered by you before? Use that answer  PastAnswers
 │  3. Build the prompt                                   ClassificationPromptBuilder
 │  4. POST to localhost:11434                            OllamaLLMService
 │  5. Correct known mistakes, check the answer           ClassificationConstants, ClassificationSchema
 │  6. Add person and region to the path                  OrganizePlanner
 ▼
Dry run row: moves, needs review, or stays
```

A folder that stays whole goes through the same steps once, as one item.

## 1. What is read from the file

| Sent to the model | Not sent |
|---|---|
| Name, extension, type, size, dates | The whole file |
| Parent folder name, sibling names | The full path |
| Keywords, and the web site it was downloaded from | The author, the full download address |
| Up to 500 characters of text (text, PDF, Word) | |
| A detected intent such as `tax` or `resume`, worked out from the name | |

## 2. Your earlier answers

When you correct or confirm a file in the dry run, the answer is saved in `~/Library/Application Support/FileOrganizerApp/labels.jsonl`. The file's text is not saved, only a fingerprint that recognises it. **Settings → Saved Answers** clears them.

- **The same file again:** your answer is used and the model is not asked.
- **Similar files:** up to 5 of your answers are added at the end of the prompt. This happens only with Ollama, because the answers contain file names.

## 3. The prompt

It contains, in order: your profile, the 36 allowed folders, routing principles, examples, this file's details, the output format with a confidence guide, and your earlier answers for similar files.

Principles in short: what a file is *for* matters more than its name; content can settle an unclear name; when in doubt, use Personal/General.

## 4. The request

```json
{
  "model": "qwen2.5:7b",
  "prompt": "…",
  "stream": false,
  "format": { "…": "JSON schema with the allowed category/subfolder pairs" },
  "options": { "temperature": 0.1, "top_p": 0.95, "top_k": 40, "num_predict": 300 }
}
```

The schema restricts the model to valid category and subfolder pairs. The fields are sent in a fixed order (`ClassificationSchema.fieldOrder`), because Ollama builds its grammar in that order and other orders gave wrong or endless answers.

Timeout is 120 seconds, with up to 2 retries after 2 and 4 seconds. Other errors are not retried.

## 5. The answer

```json
{"category": "Finance", "subfolder": "Taxes", "confidence": 0.94, "reasoning": "1099 form → Finance/Taxes"}
```

Known mistakes are corrected first; a bank statement filed under Taxes goes to Bank Statements, for example. An answer that follows your own correction is left alone. Then the folder must be one of the 36.

| Confidence | Result |
|---|---|
| 70% or more (80% for Personal/General) | Listed under Will Move |
| Lower | Held under Needs Review |
| No usable answer | Held under Needs Review, with the reason. The app does not guess with rules |

## 6. The destination

`Category/Subfolder` inside the folder you chose. A region is added when it differs from your home region (`India/Legal/Court Cases`), and a known other person comes first (`Others/Jon Richardson/Finance/Taxes`). A new name is asked about before a folder is made for it.

## Speed

Files are sent 10 at a time, but Ollama may handle them one after another. Time per file depends on the Mac and the model, and the first file waits for the model to load. To measure it on your Mac, see [Evaluation](../Testing/EVALUATION.md).

## See what happens

Run the app from a terminal with `swift run`. For each file it prints the answer, confidence and reason, plus any correction (`↪️`) or error (`⚠️`).

To see the exact prompt, print the result of `buildPrompt(metadata:preCategory:)` in [ClassificationPromptBuilder.swift](../../Models/Services/Classification/ClassificationPromptBuilder.swift).

For an installed app, turn on **Debug Logging** in Settings. It saves each request, how long it took, and retries, without file names. See [Logs](LOGS.md).

## See also

- [Offline Classification Guide](OFFLINE_CLASSIFICATION_GUIDE.md) for setup
- [Tuning Ollama](../Tuning/TUNING_OLLAMA_CLASSIFIER.md)
