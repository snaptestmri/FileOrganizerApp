# Offline File Classification Guide

The app works without internet when you use **Ollama**, which runs the AI on your Mac. Your files, their names and their text stay on the Mac.

OpenAI and Anthropic need internet and an API key. There is no rule-based mode: without an AI service the app cannot classify files.

## Set up Ollama

```bash
brew install ollama
```

```bash
ollama serve
```

In another terminal:

```bash
ollama pull qwen2.5:7b
```

The app uses `qwen2.5:7b` (about 4.7 GB). Internet is needed only for the install and the download.

## Organize a folder

1. Open **AI Classification** and choose a folder.
2. Press **Run AI Classification**.
3. Choose **Ollama (Local AI)**. It is selected automatically when it is running.
4. Press **Dry Run**. Nothing moves yet.
5. Check the list and correct anything that is wrong.
6. Press **Move**. **Undo These Moves** puts everything back.

## What the AI sees

- File name, extension, type, size and dates
- Parent folder name and the names of other files in it
- Keywords and the web site it was downloaded from, if the file has them
- Up to 500 characters of text from text, PDF and Word files
- Your name, aliases and region, if you filled them in under Settings, and any known person the file mentions
- Your earlier answers for similar files

It does not get the whole file or its full path. With Ollama, all of this goes only to `localhost:11434`.

## What stays put

- **Files that are already filed**, such as anything directly in `Finance/Taxes`. They are not sent to the AI. Turn on **Check files that are already filed again** to include them.
- **Anything the AI is unsure about**, or could not answer. It is listed under **Needs Review** with the reason.
- **System folders**, such as Library and Applications. Desktop, Documents and Downloads never move themselves.
- **Code projects**, `.app` bundles and hidden files.

Folders whose contents belong together move as one. See [Keeping Folders Together](../Architecture/FOLDER_BUNDLE_DESIGN.md).

## Troubleshooting

### "Ollama is not running"

```bash
curl http://localhost:11434/api/tags
```

If there is no answer, run `ollama serve`, then press **Dry Run** again.

### "Ollama is running, but the model qwen2.5:7b is not installed"

The model was never downloaded, or was removed. Run `ollama pull qwen2.5:7b`, then press **Dry Run** again. `ollama list` shows what is installed.

### Many files under Needs Review with "LLM failed"

Ollama stopped or gave no usable answer during the run. The reason on each file says which. An "HTTP 404" means the model was removed. Check that Ollama is running, then do the dry run again.

### Slow, or timeouts

The first file is slower because the model has to load. The app sends 10 files at a time and waits up to 2 minutes for each, with 2 retries. Close other heavy apps, or organize a smaller folder first. A smaller model is faster but less accurate; the model is set in code, see [Tuning](../Tuning/TUNING_OLLAMA_CLASSIFIER.md).

### Something else

Turn on **Debug Logging** in Settings, repeat what went wrong, and press **Show Logs**. See [Logs](LOGS.md).

## See also

- [How Ollama Works](HOW_OLLAMA_WORKS.md)
- [API Key Configuration](../../../API_KEY_CONFIGURATION.md) for the cloud services
