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
- Author, keywords and download source, if the file has them
- Up to 500 characters of text from text, PDF and Word files
- Your profile and known people, if you filled them in under Settings
- Your earlier answers for similar files

It does not get the whole file or its full path. With Ollama, all of this goes only to `localhost:11434`.

## What stays put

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

### Many files under Needs Review with "LLM failed"

The model is probably missing. Check with `ollama list`, and pull it with `ollama pull qwen2.5:7b`. An "HTTP 404" in the reason means the same.

### Slow, or timeouts

The first file is slower because the model has to load. The app sends 10 files at a time and waits up to 2 minutes for each, with 2 retries. Close other heavy apps, or organize a smaller folder first. A smaller model is faster but less accurate; the model is set in code, see [Tuning](../Tuning/TUNING_OLLAMA_CLASSIFIER.md).

## See also

- [How Ollama Works](HOW_OLLAMA_WORKS.md)
- [API Key Configuration](../../../API_KEY_CONFIGURATION.md) for the cloud services
