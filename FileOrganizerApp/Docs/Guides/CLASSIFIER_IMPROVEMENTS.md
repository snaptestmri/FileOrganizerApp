# Classifier Improvements

A record of what went wrong and what fixed it. Newest first.

## 2026-12: No more guessing

| Problem | Fix |
|---|---|
| When the AI failed, rules filed the file anyway | The rule-based fallback is out of the app. The file is held under Needs Review with the reason |
| Rejected answers were replaced with the first subfolder of the category | They are rejected; only code files get a default (Projects/Code) |
| The model invented folders, or looped inside its reasoning | A JSON schema with the allowed pairs, sent in a fixed field order |
| Low-confidence files moved | Held below 70%, or 80% for Personal/General |
| The same mistakes came back | Corrections are saved and reused |
| Titles with a comma were read as a person's name | Stricter name patterns, and the user confirms new names |
| Files were pulled out of folders that belong together | [Folders stay whole](../Architecture/FOLDER_BUNDLE_DESIGN.md) until their contents have different themes |

## Intent before file type

The first version sorted by file type into Documents, Media, Projects and Archive. These files came back wrong with 95% confidence:

| File | Answer then | Cause |
|---|---|---|
| `VisheshSoni_IIT(BHU)Varanasi.pptx` | Documents/Invoices | Ignored the extension |
| `bookmark.webp` | Documents/Financial | Ignored the extension |
| `vecteezy_phoenix-logo-vector-design__800.zip` | Documents/Financial | Did not see it as a design asset |
| `mandalorian-bookmark.stl` | Documents/Financial | Did not know 3D model files |

The first fix was to make the extension the main signal. That was later replaced by life areas (Career, Finance, Legal, Personal, Media, Projects): a PDF can be a tax form or a résumé, so what a file is *for* comes first. The extension still matters for photos, video, audio and code.

The old folder names above no longer exist. The current list is in the [requirements](LLM_CLASSIFICATION_REQUIREMENTS.md#taxonomy).

## Adding an improvement

1. Correct the file in the dry run. That alone fixes the same file, and with Ollama helps similar ones.
2. If a whole kind of file is wrong, change the principles or examples in `ClassificationPromptBuilder`.
3. If the model keeps making one specific mistake, add a correction to `ClassificationConstants.normalizeLLMClassification` with a test in `LLMNormalizationTests`.
4. Compare before and after with the [evaluation tools](../Testing/EVALUATION.md).
