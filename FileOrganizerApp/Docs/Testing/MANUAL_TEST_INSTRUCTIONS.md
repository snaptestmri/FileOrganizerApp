# Manual Test Instructions

Checks to do by hand in the app, on a copy of real files.

## Before you start

1. Make a copy of a folder with 10 to 30 mixed files and a few subfolders. Do not test on the original.
2. Start Ollama (`ollama serve`) and make sure `ollama list` shows `qwen2.5:7b`.
3. Start the app from the project root:

```bash
swift run
```

## 1. Dry run

1. Open **AI Classification** and choose the copy.
2. Press **Run AI Classification**, choose **Ollama (Local AI)**, press **Dry Run**.

Expect the tabs **Will Move**, **Needs Review**, **Won't Move** and **All Files**. The files in Finder have not changed.

## 2. Review

1. In **Needs Review**, read the reasons.
2. Change the folder of one file. It moves to **Will Move**.
3. Press **Looks right** on another.
4. On a folder row, try **Sort individually**, then **Keep together**. The list changes each time.

## 3. Move and undo

1. Press **Move …**. Check the summary and the folders in Finder.
2. Press **Undo These Moves**. The copy is as it was.

## 4. Learning

Run the dry run again. The file you changed gets your answer, and your folder choice is still applied.

## 5. No AI available

1. Quit Ollama, then press **Dry Run**.
2. Expect a message saying what to set up. Nothing starts.

## 6. System folders

1. Choose your home folder and do a **dry run only**. This can take a while; press **Stop** when you have seen enough.
2. Desktop, Documents, Downloads and Library must not be listed as moves.
3. Press **Cancel**.

## 7. Duplicate Checker

1. Put the same file in two subfolders of the copy.
2. Open **Duplicate Checker**, add the copy, and scan. Both files are in one group.
3. Press **Show in Finder** on one of them. Finder selects that file.
4. Press **Move to Trash** on one of them. It is in the Trash, the other is still in its folder, and the group is gone from the list.
5. Put the file back from the Trash and scan again. Edit one copy in another app, then press **Move to Trash** on it. The app says it changed and keeps it.

## 8. Logs

1. In **Settings**, turn on **Debug Logging**. Do a dry run, a move and an undo on the copy.
2. Press **Show Logs**. Finder selects `debug.log`, and `errors.log` if anything failed.
3. Open `debug.log`. It lists the run, each item by number, the move and the undo. No file or folder names are in it.
4. Turn **Debug Logging** off and do another dry run. `debug.log` gets no new lines.

## Check answers from the terminal

This prints answers for a few files without the app. It moves nothing.

```bash
QUICK_TUNING_FOLDER=~/Downloads swift test --filter QuickTuningTestMinimal.testQuickTuningSimple
```
