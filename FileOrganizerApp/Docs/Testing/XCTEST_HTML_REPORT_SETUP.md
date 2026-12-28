# HTML Test Reports

The usual report is Allure, described in [AutomatedTests-README.md](AutomatedTests-README.md#allure-report). `xchtmlreport` is an alternative that makes a single page.

Both need an `.xcresult` file, which only `xcodebuild` makes. `swift test` does not.

## Steps

```bash
brew install xctesthtmlreport
```

Run the tests with `xcodebuild` (this also makes the Allure report):

```bash
./FileOrganizerApp/scripts/run_tests_with_allure.sh
```

Then make the page from the result:

```bash
xchtmlreport -r TestResults/TestResults.xcresult
```

It prints where the page is. `xchtmlreport --help` lists the options. Project page: https://github.com/XCTestHTMLReport/XCTestHTMLReport

## Known problem

`FileOrganizerApp/scripts/run_tuning_with_report.sh` runs the tuning test but cannot make its report. It looks for `.build/test-results`, which `swift test` does not create. Use the steps above, with `--filter QuickTuningTestMinimal/testQuickTuningSimple` on the first script.
