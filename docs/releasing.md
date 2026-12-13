# Releasing Frek IRC

Frek IRC ships as an unsigned macOS DMG attached to a GitHub Release, plus an
`update.json` manifest that the in-app About panel reads. `.github/workflows/
release.yml` does all of it on a `v*` tag.

## What a release contains

| Asset | Purpose |
| --- | --- |
| `Frek-IRC-<version>.dmg` | The app, ready to drag into `/Applications` |
| `update.json` | Manifest the About panel checks: version, build, url, sha256, size |

`update.json` is also published as the release's "latest" asset, and the app
reads `https://github.com/evrenbetimen/frek-irc/releases/latest/download/update.json`
by default. Override the feed at build time with
`--dart-define=FREK_UPDATE_URL=<url>`.

## Cut a release

1. Bump both numbers in `pubspec.yaml`. `version:` is `major.minor.patch+build`;
   the build number must increase even for a rebuild of the same version, since
   it is the tie-breaker in the update check.

   ```yaml
   version: 0.4.1+5
   ```

2. Land the bump on `main` with everything that ships in the release, and make
   sure CI is green.

3. Tag the version and push the tag. The tag must match the `pubspec.yaml`
   version exactly, or the workflow fails before it builds anything:

   ```bash
   git tag v0.4.1
   git push origin v0.4.1
   ```

4. Watch the `Release` workflow. It analyzes, tests, builds macOS in release
   mode, packages the DMG, writes `update.json`, and creates the GitHub Release
   with both assets.

5. Verify the published release the way a user would: open the release page,
   download the DMG, check that `shasum -a 256` matches `update.json`, mount it,
   drag the app out, and launch it.

Running the workflow from *Actions › Release › Run workflow* builds everything
and opens the release as a **draft**, which is how a dry run is done.

## Build metadata in the app

The About panel shows `version (build) · sha`. Those values come from
`--dart-define`s the workflow passes to `flutter build`:

| Define | Source |
| --- | --- |
| `FREK_VERSION` | `pubspec.yaml` version, checked against the tag |
| `FREK_BUILD` | `pubspec.yaml` build number |
| `FREK_GIT_SHA` | `github.sha` |
| `FREK_UPDATE_URL` | Optional feed override |

Without them the app falls back to the constants in `lib/app_info.dart`, which
`test/app_info_test.dart` keeps in sync with `pubspec.yaml`. A local
`flutter run` therefore reports the right version and `dev` as the sha.

## Signing and notarisation

**Releases are unsigned and not notarised on purpose.** No certificate or
notary credentials live in this repository, and the workflow never touches a
keychain. macOS therefore warns on first launch:

> "Frek IRC" can't be opened because Apple cannot check it for malicious software.

Users clear it one of two ways:

- System Settings › Privacy & Security › **Open Anyway**, or
- `xattr -dr com.apple.quarantine "/Applications/Frek IRC.app"`

The About panel and the release notes both say this. To sign later:

1. Export a Developer ID Application certificate as `.p12`, base64 it, and add
   it as the `MACOS_CERTIFICATE_P12` secret; add its password as
   `MACOS_CERTIFICATE_PASSWORD` and the identity name as `MACOS_SIGN_IDENTITY`.
2. Add `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD` for `notarytool` if
   you also want notarisation.
3. Uncomment the signing block in `.github/workflows/release.yml` and add a
   notarisation step after the DMG is created (`xcrun notarytool submit --wait`,
   then `xcrun stapler staple`).
4. Drop the unsigned notice from `AppInfo.unsignedNotice` and from the workflow's
   release notes.

## Version rules the updater relies on

- `compareVersions` orders dotted numbers numerically, ignores a leading `v`,
  and treats a `-prerelease` as older than its release: `0.4.0-rc1 < 0.4.0`.
- When the versions are equal, a higher build number wins.
- The download is only offered when the manifest is strictly newer than the
  running build, so re-publishing a manifest never nags.
- A downloaded DMG is hashed while it streams; a mismatch deletes the file and
  the panel reports the expected and actual prefixes. Nothing unverified is
  ever opened.
