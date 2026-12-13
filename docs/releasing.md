# Releasing Frek IRC

Frek IRC ships as unsigned archives for macOS, Windows and Linux attached to a
GitHub Release, plus an `update.json` manifest that the in-app About panel reads.
`.github/workflows/release.yml` does all of it on a `v*` tag.

## What a release contains

| Asset | Platform | Purpose |
| --- | --- | --- |
| `Frek-IRC-<version>.dmg` | macOS | The app, ready to drag into `/Applications` |
| `Frek-IRC-<version>-windows-x64.zip` | Windows | The release folder; unzip and run `frek_irc.exe` |
| `Frek-IRC-<version>-linux-x64.tar.gz` | Linux | The bundle; untar and run `frek_irc` |
| `Frek-IRC-<version>-linux-x64.deb` | Linux | Same bundle installed to `/opt/frek-irc`, with a desktop entry and icon |
| `update.json` | all | Manifest the About panel checks |

`update.json` is also published as the release's "latest" asset, and the app
reads `https://github.com/evrenbetimen/frek-irc/releases/latest/download/update.json`
by default. Override the feed at build time with
`--dart-define=FREK_UPDATE_URL=<url>`.

## The shape of update.json

```json
{
  "version": "0.6.0",
  "build": 6,
  "published_at": "2026-12-13T10:00:00Z",
  "notes": "Unsigned build …",
  "url": "https://…/Frek-IRC-0.6.0.dmg",
  "sha256": "…",
  "size": 41234567,
  "kind": "dmg",
  "platforms": {
    "macos":   { "url": "…dmg",    "sha256": "…", "size": 0, "kind": "dmg" },
    "windows": { "url": "…zip",    "sha256": "…", "size": 0, "kind": "zip" },
    "linux":   { "url": "…tar.gz", "sha256": "…", "size": 0, "kind": "tar.gz",
                 "deb": { "url": "…deb", "sha256": "…", "size": 0, "kind": "deb" } }
  }
}
```

The app picks `platforms[its own OS]` and verifies that artefact's sha256 before
opening it. The top-level `url`/`sha256`/`size` stay for older builds, which read
only the flat form and are therefore macOS-only; a Windows or Linux build that
finds a flat manifest with no `platforms` entry for itself reports the update as
unavailable rather than downloading a DMG. `platforms.linux.deb` is written for
people who prefer a package but is not used by the updater, which follows the
tarball.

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

4. Watch the `Release` workflow. `version` checks the tag against
   `pubspec.yaml`, then macOS, Windows and Linux each analyze, test and build in
   release mode and package their artefact in parallel; `publish` collects the
   three, writes `update.json` from the sizes and hashes each build job reported,
   and creates the GitHub Release with every asset.

5. Verify the published release the way a user would. On macOS, download the
   DMG, check that `shasum -a 256` matches `update.json`, mount it, drag the app
   out and launch it. On Windows and Linux, unzip or untar and launch — see
   *What CI does and does not prove*.

Running the workflow from *Actions › Release › Run workflow* builds everything
and opens the release as a **draft**, which is how a dry run is done.

## Publishing when Actions cannot run

The workflow is the normal path, but a release can also be finished by hand when
Actions is unavailable — an exhausted minutes budget, a billing hold, an outage.
A release run that built every platform but never reached `publish` still leaves
its artefacts downloadable, and `tool/publish_release.sh` does the rest:

```bash
tool/publish_release.sh --version 0.6.0 --build 6 --tag v0.6.0 --run 49107442036
```

It downloads the run's `release-*` artefacts, reads each one back (the tarball
must contain `./frek_irc`, the zip `frek_irc.exe`, the `.deb` its binary and
`control`, the DMG must verify), writes `update.json` in exactly the shape the
publish job writes, creates the release (or uploads to it if it already exists)
and then re-reads the release over the API to confirm every asset the manifest
names is attached at the size it claims. `--dry-run` does everything except
publish, and `--artifacts <dir>` works from artefacts already on disk instead of
a run. It needs `gh` and `python3`; the `.deb` is only fully parsed where
`dpkg-deb` exists, and the DMG only where `hdiutil` does.

This is how v0.6.0 was published: run 49107442036 built macOS, Windows and Linux
successfully, the publish job was never scheduled by the account's billing state,
and the release was finished from the run's three artefacts.

The repository is public, so `releases/latest/download/update.json` resolves
without a token and the About panel's update check works against the real
release. A private repository would not: GitHub does not serve release downloads
anonymously, and the feed would return 404.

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

## What CI does and does not prove

The three build jobs prove that each platform's runner can analyze, test and
compile the app in release mode, and that the packaging step produces an archive
with a recorded sha256 and size. They do not launch the result:

- **macOS** is launched by hand on a real machine, and the DMG has been
  installed this way.
- **Windows** and **Linux** binaries are built on CI heads and verified by
  hand only when someone runs them on that OS. `test/platform_test.dart` pins the
  command lines and manifest decisions behind those code paths (file manager,
  notification, artefact selection), so the logic is tested even where the
  binary is not.
- Signing, notarisation, MSI and distro packages are out of scope: everything is
  unsigned, and first launch needs an explicit override on macOS and Windows.

## Version rules the updater relies on

- `compareVersions` orders dotted numbers numerically, ignores a leading `v`,
  and treats a `-prerelease` as older than its release: `0.4.0-rc1 < 0.4.0`.
- When the versions are equal, a higher build number wins.
- The download is only offered when the manifest is strictly newer than the
  running build, so re-publishing a manifest never nags.
- A downloaded artefact — DMG, ZIP or tarball — is hashed while it streams; a
  mismatch deletes the file and the panel reports the expected and actual
  prefixes. Nothing unverified is ever opened.
- On Windows and Linux the ready button reads *Show download*: the panel opens
  the verified archive with the OS handler (`start` or `xdg-open`) and reveals it
  in the file manager, leaving the unpack-and-replace step to the user. In-place
  self-replacement is not implemented on any platform.
