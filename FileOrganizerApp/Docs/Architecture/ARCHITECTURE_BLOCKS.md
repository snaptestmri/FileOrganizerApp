# Architecture Blocks

Diagrams of how the app works. Updated 2026-12-27. The text is in [DESIGN_DOCUMENT.md](DESIGN_DOCUMENT.md); more detailed figures are in [file-organizer-diagrams.html](../../../Docs/diagrams/file-organizer-diagrams.html).

## System overview

```mermaid
flowchart TB
  subgraph UI["Views"]
    CV["ContentView<br/>sidebar"]
    FSV["FolderSelectionView"]
    AIV["AIClassificationView<br/>DryRunListView"]
    DCV["DuplicateCheckerView"]
    ICV["iCloudFileBrowserView<br/>lists nothing yet"]
    SV["SettingsView"]
  end
  subgraph ORG["Organizer"]
    MOV["AIClassifierMover<br/>plan · move · undo"]
    DRY["DryRunPlanner"]
    DUP["DuplicateFinder<br/>DuplicateTrash"]
  end
  subgraph FOL["Folders"]
    TREE["FolderTree"]
    SYS["SystemFolders"]
    PLAN["FolderPlanner"]
    THEME["RuleThemeJudge"]
  end
  subgraph CLS["Classification"]
    FCM["FileClassificationManager"]
    PB["ClassificationPromptBuilder"]
    PA["PastAnswers"]
    OP["OrganizePlanner<br/>person · region"]
  end
  subgraph LLM["LLMService"]
    OL["Ollama"]
    OA["OpenAI"]
    AN["Anthropic"]
  end
  CV --> FSV & DCV & ICV & SV
  FSV --> AIV --> MOV
  DCV --> DUP
  MOV --> TREE --> SYS
  MOV --> PLAN --> THEME
  MOV --> FCM --> OL & OA & AN
  FCM --> PB --> PA
  MOV --> OP
  MOV --> DRY
```

## A run

```mermaid
flowchart TD
  A([Dry Run]) --> S{Service available?}
  S -->|no| MSG[Say what to set up. Stop]
  S -->|yes| T[Read the folder tree]
  T --> P[Decide which folders stay whole]
  P --> C[Classify whole folders, then loose files]
  C -->|Stop or close| ST([Run ends, no dry run])
  C --> D[Work out destinations, clashes, copies]
  D --> R{{Dry run<br/>nothing has moved}}
  R -->|correct, confirm, answer, choose| D
  R -->|Cancel| X([Nothing changed])
  R -->|Move| M[Log each move, then make it]
  M --> E([Results])
  E -->|Undo These Moves| U([Everything back in place])
```

## What happens to a folder

```mermaid
flowchart TD
  F([Folder]) --> Y{System folder<br/>or code project?}
  Y -->|yes| STAY[Not touched]
  Y -->|no| O{Already filed in<br/>Category/Subfolder?}
  O -->|yes| STAY
  O -->|no| CH{Saved choice?}
  CH -->|Leave in place| LEFT[Left in place]
  CH -->|Keep together| WHOLE
  CH -->|Sort individually| OPEN
  CH -->|none| TH{Theme of the contents}
  TH -->|one| WHOLE[Moves whole,<br/>with its numbered siblings]
  TH -->|different| OPEN[Opened: each part judged separately]
  TH -->|unsure| HOLD[Kept together, needs review]
```

## Classifying one item

```mermaid
flowchart TD
  A([File or whole folder]) --> FI{File already in<br/>Category/Subfolder?}
  FI -->|yes| KEEP[Stays, the AI is not asked]
  FI -->|no| L{Answered by the<br/>user before?}
  L -->|yes| USER[Use that answer]
  L -->|no| Q[Ask the AI]
  Q --> OK{Usable answer, one of<br/>the 36 folders?}
  OK -->|no| H[Needs review, with the reason]
  OK -->|yes| N{New person's name?}
  N -->|yes| ASK[Needs review: ask who it is]
  N -->|no| K{Confident enough?<br/>70%, or 80% for Personal/General}
  K -->|no| H
  K -->|yes| G{Region found<br/>only in the text?}
  G -->|yes| ASKR[Needs review: ask if it is from there]
  G -->|no| M[Will move]
  USER --> N
```

In the evaluation tools and tests, a failed answer goes to `FallbackClassifier` instead of review.

## Destination path

```
[Others / person] / [region] / Category / Subfolder / file
```

The first two parts appear only when they apply: the document is about a known other person, or from a region other than home.

## Main types

```mermaid
classDiagram
  class LLMService {
    <<protocol>>
    generateCompletion(prompt) String
  }
  LLMService <|.. OllamaLLMService
  LLMService <|.. OpenAILLMService
  LLMService <|.. AnthropicLLMService
  class ThemeJudge {
    <<protocol>>
    judge(question) ThemeResult
  }
  ThemeJudge <|.. RuleThemeJudge
  AIClassifierMover --> FileClassificationManager
  AIClassifierMover --> ThemeJudge
  AIClassifierMover --> FolderDecisionStore
  FileClassificationManager --> LLMService
  FileClassificationManager --> ClassificationPromptBuilder
  AIClassifierMover ..> PlannedMove
  AIClassifierMover ..> DryRunReport
  AIClassifierMover ..> MoveLog
```

## Network

| Service | Endpoint | Sign-in | Default model |
|---|---|---|---|
| Ollama | `http://localhost:11434/api/generate` | None | `qwen2.5:7b` |
| OpenAI | `https://api.openai.com/v1/chat/completions` | API key | `gpt-5.6-terra` |
| Anthropic | `https://api.anthropic.com/v1/messages` | API key | `claude-sonnet-5-6` |

## Screen states

```mermaid
stateDiagram-v2
  [*] --> ChooseService
  ChooseService --> Classifying: Dry Run
  ChooseService --> ChooseService: Undo a listed run
  Classifying --> ChooseService: Stop
  Classifying --> [*]: Close
  Classifying --> Review: done
  Review --> ChooseService: Cancel
  Review --> Moving: Move
  Moving --> Results
  Results --> Results: Undo These Moves
  Results --> [*]: Close
```

## Using the pieces in code

```swift
let manager = FileClassificationManager(llmService: OllamaLLMService())
manager.useFallbackOnFailure = false   // as the app does

let mover = AIClassifierMover(sourceFolder: folder, classificationManager: manager)
let (plan, report) = try await mover.planWithDryRun()
try report.write(to: csvURL)                 // nothing has moved
let (results, logURL) = try mover.applyMoves(plan)
if let logURL { try AIClassifierMover.undo(logAt: logURL) }
```

Two internal services support experiments and are not shown in the app: `TelemetryService` (success rate, confidence and time per attempt, kept in memory until the app quits) and `ABTestingService` (experiment bookkeeping).
