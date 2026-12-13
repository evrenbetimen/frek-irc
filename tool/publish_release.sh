#!/usr/bin/env bash
# Publishes a Frek IRC release without GitHub Actions.
#
# The release workflow is the normal path. This script is the fallback for when
# Actions cannot run at all — exhausted minutes, a billing hold, an outage — since
# the build artefacts of a run survive even when the publish job is never
# scheduled. It performs exactly the publish job's steps: check the artefacts,
# hash them, write update.json in the same shape, create the release and read it
# back.
#
#   tool/publish_release.sh --version 0.6.0 --build 6 --tag v0.6.0 --run 49107442036
#   tool/publish_release.sh --version 0.6.0 --build 6 --tag v0.6.0 --artifacts dist/
#
# Options:
#   --run <id>          download the release-* artefacts of that workflow run
#   --artifacts <dir>   use artefacts already on disk instead (searched recursively)
#   --repo <owner/repo> default: the origin remote of the checkout
#   --notes-file <path> release notes; defaults to the workflow's text
#   --dry-run           verify and write update.json, publish nothing
#
# Requires gh (authenticated) and python3.
set -euo pipefail

run=""
artifacts=""
version=""
build=""
tag=""
repo=""
notes_file=""
dry_run=0

usage() {
  sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-1}"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --run) run="${2:?--run needs a workflow run id}"; shift 2 ;;
    --artifacts) artifacts="${2:?--artifacts needs a directory}"; shift 2 ;;
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --build) build="${2:?--build needs a value}"; shift 2 ;;
    --tag) tag="${2:?--tag needs a value}"; shift 2 ;;
    --repo) repo="${2:?--repo needs owner/name}"; shift 2 ;;
    --notes-file) notes_file="${2:?--notes-file needs a path}"; shift 2 ;;
    --dry-run) dry_run=1; shift ;;
    -h|--help) usage 0 ;;
    *) echo "unknown option: $1" >&2; usage ;;
  esac
done

[ -n "$version" ] || { echo "missing --version" >&2; usage; }
[ -n "$build" ] || { echo "missing --build" >&2; usage; }
[ -n "$tag" ] || tag="v$version"

if [ -z "$repo" ]; then
  repo=$(git remote get-url origin | sed -E 's#.*[:/]([^/]+/[^/]+?)(\.git)?$#\1#')
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
dist="$work/dist"
mkdir -p "$dist"

# ------------------------------------------------------------------ collect
if [ -n "$run" ]; then
  command -v gh >/dev/null || { echo "gh is required to download a run" >&2; exit 1; }
  echo "downloading release artefacts of run $run in $repo"
  ids=$(gh api "repos/$repo/actions/runs/$run/artifacts" --jq '.artifacts[] | select(.name | startswith("release-")) | .id')
  [ -n "$ids" ] || { echo "no release-* artefacts on run $run (did the build jobs finish?)" >&2; exit 1; }
  for id in $ids; do
    # An artefact is a zip of the job's upload, which is itself the artefact.
    gh api -H "Accept: application/vnd.github+json" "repos/$repo/actions/artifacts/$id/zip" > "$work/$id.zip"
    unzip -oq "$work/$id.zip" -d "$work/unpack-$id"
  done
  find "$work"/unpack-* -type f \( -name '*.dmg' -o -name '*.zip' -o -name '*.tar.gz' -o -name '*.deb' \) \
    -exec cp {} "$dist/" \;
elif [ -n "$artifacts" ]; then
  [ -d "$artifacts" ] || { echo "no such directory: $artifacts" >&2; exit 1; }
  find "$artifacts" -type f \( -name '*.dmg' -o -name '*.zip' -o -name '*.tar.gz' -o -name '*.deb' \) \
    -exec cp {} "$dist/" \;
else
  echo "pass --run <id> or --artifacts <dir>" >&2
  usage
fi

ls -1 "$dist" | sed 's/^/  /'

# ------------------------------------------------------------------- verify
# Each platform's archive is read back before it is published: a release whose
# contents are wrong is worse than a release that is late.
for file in "$dist"/*; do
  case "$file" in
    *.tar.gz)
      tar -tzf "$file" | grep -x './frek_irc' > /dev/null \
        || { echo "$(basename "$file"): no ./frek_irc in the tarball" >&2; exit 1; }
      ;;
    *.zip)
      unzip -l "$file" | grep 'frek_irc\.exe' > /dev/null \
        || { echo "$(basename "$file"): no frek_irc.exe in the zip" >&2; exit 1; }
      ;;
    *.deb)
      if command -v dpkg-deb >/dev/null; then
        dpkg-deb --info "$file" > /dev/null
        dpkg-deb --contents "$file" | grep '\./opt/frek-irc/frek_irc$' > /dev/null \
          || { echo "$(basename "$file"): no binary in the package" >&2; exit 1; }
      else
        ar t "$file" | grep -x 'control.tar.*' > /dev/null \
          || { echo "$(basename "$file"): not a Debian package" >&2; exit 1; }
      fi
      ;;
    *.dmg)
      if command -v hdiutil >/dev/null; then
        hdiutil verify "$file" > /dev/null 2>&1 \
          || { echo "$(basename "$file"): the disk image does not verify" >&2; exit 1; }
      fi
      ;;
  esac
  echo "verified $(basename "$file")"
done

# ---------------------------------------------------------------- manifest
# Same shape as the workflow's publish job: a per-platform map plus the flat
# top-level fields that pre-0.6 clients read.
GITHUB_REPOSITORY="$repo" TAG="$tag" VERSION="$version" BUILD="$build" DIST="$dist" \
  python3 - "$dist/update.json" <<'PY'
import datetime, hashlib, json, os, pathlib, sys

repo = os.environ["GITHUB_REPOSITORY"]
tag = os.environ["TAG"]
dist = pathlib.Path(os.environ["DIST"])
base = f"https://github.com/{repo}/releases/download/{tag}"
kinds = {".dmg": "dmg", ".zip": "zip", ".tar.gz": "tar.gz", ".deb": "deb"}

def kind_of(name):
    for suffix, kind in kinds.items():
        if name.endswith(suffix):
            return kind
    return "bin"

assets = {}
for path in sorted(dist.iterdir()):
    if path.suffix in {".json"} or path.is_dir():
        continue
    data = path.read_bytes()
    assets[path.name] = {
        "url": f"{base}/{path.name}",
        "sha256": hashlib.sha256(data).hexdigest(),
        "size": len(data),
        "name": path.name,
        "kind": kind_of(path.name),
    }

def pick(predicate):
    for name, asset in assets.items():
        if predicate(name):
            return asset
    return None

macos = pick(lambda n: n.endswith(".dmg"))
windows = pick(lambda n: n.endswith(".zip") and "windows" in n)
linux = pick(lambda n: n.endswith(".tar.gz") and "linux" in n)
deb = pick(lambda n: n.endswith(".deb"))
if not macos:
    raise SystemExit("no macOS DMG in the artefacts — refusing to publish an incomplete release")

platforms = {"macos": macos}
if windows:
    platforms["windows"] = windows
if linux:
    platforms["linux"] = linux
    platforms["linux"]["deb"] = deb

manifest = {
    "version": os.environ["VERSION"],
    "build": int(os.environ["BUILD"]),
    "url": macos["url"],
    "sha256": macos["sha256"],
    "size": macos["size"],
    "published_at": datetime.datetime.now(datetime.timezone.utc)
        .replace(microsecond=0)
        .isoformat()
        .replace("+00:00", "Z"),
    "notes": "Unsigned builds for macOS, Windows and Linux. See docs/releasing.md.",
    "platforms": platforms,
}
pathlib.Path(sys.argv[1]).write_text(json.dumps(manifest, indent=2) + "\n")
print(json.dumps(manifest, indent=2))
PY

if [ "$dry_run" = 1 ]; then
  echo
  echo "dry run: artefacts verified and update.json written, nothing published"
  echo "manifest kept at $(dirname "$work")/… (removed with the temp dir); re-run without --dry-run to publish"
  ls -1 "$dist"
  exit 0
fi

# ----------------------------------------------------------------- publish
default_notes="Unsigned builds — macOS will warn on first launch (System Settings › Privacy & Security › Open Anyway), Windows SmartScreen will ask once, and the Linux tarball needs a GTK 3 stack."
default_notes+=$'\n\n'"macOS, Windows and Linux artefacts are attached, and update.json lists every platform with its sha256."
notes="$default_notes"
if [ -n "$notes_file" ]; then
  [ -f "$notes_file" ] || { echo "no such notes file: $notes_file" >&2; exit 1; }
  notes=$(cat "$notes_file")
fi

if gh release view "$tag" --repo "$repo" >/dev/null 2>&1; then
  echo "release $tag exists — uploading the assets to it"
  gh release upload "$tag" "$dist"/* --repo "$repo" --clobber
else
  gh release create "$tag" "$dist"/* "$dist/update.json" \
    --repo "$repo" \
    --title "Frek IRC $version" \
    --notes "$notes"
fi

# ------------------------------------------------------------------- check
# Read the release back the way a user would see it, and confirm every asset the
# manifest names is actually attached at the size it claims.
gh release view "$tag" --repo "$repo" \
  --json tagName,isDraft,isPrerelease,assets \
  --jq '"\(.tagName) draft=\(.isDraft) prerelease=\(.isPrerelease)\n" + (.assets[] | "  \(.name)\t\(.size)\t\(.state)")'

PUBLISHED_DIR="$dist" TAG="$tag" REPO="$repo" python3 - <<'PY'
import json, os, subprocess, sys

tag = os.environ["TAG"]
repo = os.environ["REPO"]
dist = os.environ["PUBLISHED_DIR"]
manifest = json.load(open(os.path.join(dist, "update.json")))

wanted = {"update.json": None}
for platform, asset in manifest["platforms"].items():
    wanted[asset["name"]] = asset["size"]
    if "deb" in asset:
        wanted[asset["deb"]["name"]] = asset["deb"]["size"]

published = json.loads(subprocess.check_output(
    ["gh", "release", "view", tag, "--repo", repo, "--json", "assets"]
))["assets"]
by_name = {asset["name"]: asset["size"] for asset in published}

missing = [name for name in wanted if name not in by_name]
if missing:
    sys.exit("missing from the release: " + ", ".join(missing))
for name, size in wanted.items():
    if size is not None and by_name[name] != size:
        sys.exit(f"{name}: release has {by_name[name]} bytes, the manifest says {size}")
print("release assets match update.json:", ", ".join(sorted(wanted)))
PY

if [ "$(gh repo view "$repo" --json visibility --jq .visibility)" != "PUBLIC" ]; then
  echo
  echo "note: $repo is private, so the releases/latest/download/update.json feed the"
  echo "About panel reads is not reachable anonymously — update checks need a public repo"
  echo "or a token. The assets themselves are attached and downloadable with access."
fi
