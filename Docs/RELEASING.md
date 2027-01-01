# Making a release

`FileOrganizerApp/scripts/release.sh` builds the app for Apple silicon and Intel, signs it, has Apple check it (notarizing), and makes a zip.

## Once

You need a paid Apple Developer membership.

1. In Xcode, open **Settings → Accounts → Manage Certificates** and add a **Developer ID Application** certificate.
2. Find its name with `security find-identity -v -p codesigning`.
3. Create an app-specific password at [account.apple.com](https://account.apple.com), then save it for notarizing. The command asks for it, so it does not end up in your shell history:

   ```bash
   xcrun notarytool store-credentials file-organizer --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
   ```

## Each release

1. Check that the tests passed on `main`, and update your copy: `git switch main && git pull`.
2. Build:

   ```bash
   SIGN_IDENTITY="Developer ID Application: NAME (TEAMID)" NOTARY_PROFILE=file-organizer ./FileOrganizerApp/scripts/release.sh 1.0.0
   ```

3. Open the app from `dist/1.0.0/` and try a dry run and an undo. With **Debug Logging** on, the "Debug logging on" line in `debug.log` must show the new version. See [Logs](../FileOrganizerApp/Docs/Guides/LOGS.md).
4. Push the tag the script names, and attach the zip and its `.sha256` file to a GitHub release.

The script stops when there are uncommitted changes, when you are not on the latest `main`, or when `dist/<version>` exists. The build number is the number of commits.

## Trying it without an Apple membership

`release.sh 1.0.0 --local` makes an app for your own Mac. Other Macs will refuse to open it. macOS may ask again for access to your saved API keys after each such build, because it sees a different app every time.
