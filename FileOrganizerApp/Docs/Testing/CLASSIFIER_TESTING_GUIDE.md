# Classifier Testing Guide

How to check that files are classified well, and that nothing moves when it should not. For a quick start see [HOW_TO_TEST_CLASSIFIERS.md](HOW_TO_TEST_CLASSIFIERS.md).

## Ways to test

| Way | Use it for |
|---|---|
| `swift test` | Logic, safety and failures, without an AI service |
| [Evaluation tools](EVALUATION.md) | Comparing services or models on the same files |
| Dry run in the app | Judging the answers on your own files |

## Test one file in code

```swift
let manager = FileClassificationManager(llmService: OllamaLLMService())
manager.useFallbackOnFailure = false   // as the app does

if let metadata = FileMetadata.extract(from: fileURL, includePreview: true, maxPreviewLength: 500) {
    let result = await manager.classifyFile(metadata)
    print(result.destinationPath, result.confidence, result.reasoning ?? "", result.needsReview)
}
```

For a cloud service use `OpenAILLMService(apiKey:)` or `AnthropicLLMService(apiKey:)`. For a predictable answer in a test, use `StubLLMService`.

## What to expect

| File | Folder |
|---|---|
| `Taxes2025.pdf` | Finance/Taxes |
| `eStmt_2024-06-05.pdf` | Finance/Bank Statements |
| `GeicoVehiclePolicy.pdf` | Personal/Insurance |
| `IMG_2344.HEIC` | Media/Photos |
| `Screenshot 2025-03-11 at 10.40.18 PM.png` | Media/Screenshots |
| `lucy.css` | Projects/Code |
| `document.pdf` with no clear text | Held for review |

An AI can answer differently from this table. What must always hold: the folder is one of the 36 allowed ones, and an uncertain answer is held.

## Scenarios

### Unclear files
Names like `file1.pdf` or `scan.pdf`. Expect low confidence and **Needs Review**, not a confident wrong folder.

### The AI fails
Stop Ollama, then press **Dry Run**. Expect the message that Ollama is not running. Stop it during a run: the remaining files appear under **Needs Review** with the reason, and stay put.

### The model is missing
With Ollama running, remove the model with `ollama rm qwen2.5:7b`, then press **Dry Run**. Expect a message with the `ollama pull` command, and no run. Pull it again afterwards (about 4.7 GB).

### Stopping
Press **Stop** during a dry run, or close the window. Expect no dry run, and no more requests.

### A region only in the text
Set your home region under Settings. Use a file whose name has no place in it and whose text names another state, such as a payment address. Expect the question "Is this a New-York document?" under **Needs Review**. Yes adds the region folder, No leaves it out.

### Folders
A trip folder with mixed file types stays whole. A folder called `Misc` with tax files and résumés (at least two of each) is opened. `Taxes 2023` and `Taxes 2024` move as a set.

### System folders
Choose your home folder. Library, Applications, Desktop, Documents and Downloads must not appear as moves. Use the dry run only.

### Corrections
Correct a file, then run again. The same file gets your answer.

### Move and undo
On a copy of a folder: move, then **Undo These Moves**. The folder must be exactly as before.

## Checklist

- [ ] Nothing changes on disk during a dry run
- [ ] Uncertain and failed files are under Needs Review, with a reason
- [ ] Folders that belong together are one row
- [ ] Code projects and system folders are not moved
- [ ] A new person's name is asked about first
- [ ] A region named only in the text is asked about first
- [ ] Undo restores everything
- [ ] The app says what to set up when no service is available

## Debugging

Run the app with `swift run`. It prints each answer, its reason, corrections (`↪️`) and errors (`⚠️`) in the terminal.

To see what the AI is told about a file, print `metadata.toDescription()`. For the full prompt, print `ClassificationPromptBuilder().buildPrompt(metadata: metadata, preCategory: nil)`.

## Recording results

```
Service and model:
Date:
Files:
Right folder:            of
Held for review:         of which really unclear:
Wrong and not held:      (the ones that matter most)
Notes:
```
