# Models Directory

Everything except the screens: data types, services, storage and constants.

```
Models/
├── Core/
│   ├── FileMetadata.swift            # What is known about a file; text preview
│   ├── ClassificationResult.swift    # Folder, confidence, reason, needsReview
│   ├── FileMoveResults.swift         # Counts for the summary
│   └── UserProfile.swift             # Profile, known people, person and region results
│
├── Services/
│   ├── AIClassifierMover.swift       # Plan, move and undo a run; move log
│   ├── DryRun.swift                  # Dry run rows and CSV; names and clashes
│   ├── FileScanning.swift            # Reading the disk; what to skip; hashes
│   ├── DuplicateFinder.swift         # Files with identical content; moving a copy to the Trash
│   ├── TelemetryService.swift        # Local statistics, in memory
│   ├── ABTestingService.swift        # Experiments; not connected to the app
│   ├── iCloudFileManager.swift       # Placeholder; lists nothing
│   │
│   ├── Folders/
│   │   ├── FolderTree.swift          # The folder as a tree; what is protected or filed
│   │   ├── FolderPlanner.swift       # Which folders stay whole and which are opened
│   │   ├── ThemeJudge.swift          # Do the contents have one theme?
│   │   ├── NumberedName.swift        # "Part 1", "Part 2", "2023", "2024"
│   │   ├── SystemFolders.swift       # Folders that never move
│   │   └── FolderDecisionStore.swift # The user's choices about folders
│   │
│   ├── Classification/
│   │   ├── FileClassificationManager.swift   # Ask, correct, check
│   │   ├── ClassificationPromptBuilder.swift # The prompt
│   │   ├── PastAnswers.swift                 # Reuse the user's earlier answers
│   │   ├── OrganizePlanner.swift             # Folder + person + region
│   │   ├── SubjectResolver.swift             # Whose document is it?
│   │   ├── LocationResolver.swift            # Which region is it from?
│   │   ├── OrganizePathBuilder.swift         # The final path
│   │   ├── PhraseMatch.swift                 # Whole-word matching
│   │   └── FallbackClassifier.swift          # Rules; evaluation and tests only
│   │
│   ├── LLM/
│   │   ├── LLMService.swift          # Protocol
│   │   ├── OllamaLLMService.swift    # On this Mac
│   │   ├── OllamaStatus.swift        # Is it running, and is the model installed?
│   │   ├── OpenAILLMService.swift
│   │   ├── AnthropicLLMService.swift
│   │   ├── OrderedJSON.swift         # JSON with a fixed field order, for Ollama
│   │   └── FailingLLMService.swift   # Always fails; stands in for a missing key
│   │
│   └── Evaluation/                   # Compare services on the same files
│       ├── EvaluationConfig.swift
│       ├── EvaluationModels.swift
│       ├── ClassificationEvaluationHarness.swift
│       └── ClassifierComparison.swift
│
├── Storage/
│   ├── LabelStore.swift              # Corrections and confirmations
│   ├── ProfileStore.swift            # Profile and known people
│   └── APIKeyStore.swift             # API keys, in the Keychain
│
├── Utilities/
│   ├── ErrorLog.swift                # What went wrong
│   ├── DebugLog.swift                # Each step of a run, when turned on
│   ├── LogFile.swift                 # Writes both; starts a new file when one is full
│   └── CSV.swift                     # Exports that a spreadsheet cannot run
│
└── Constants/
    ├── ClassificationConstants.swift # The folders; corrections of AI mistakes
    ├── ClassificationSchema.swift    # Allowed answers, as a JSON schema
    └── RegionCatalog.swift           # Region names and how to spot them
```

Swift Package Manager picks up new files here by itself.

What the logs hold: [Logs](../Docs/Guides/LOGS.md).

How the parts work together: [Design Document](../Docs/Architecture/DESIGN_DOCUMENT.md).
