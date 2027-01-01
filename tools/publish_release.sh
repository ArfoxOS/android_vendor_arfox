#!/usr/bin/env bash
set -Eeuo pipefail

usage='Usage: publish_release.sh <zip> [--repo owner/repo] [--maintainer NAME] [--tag TAG] [--title TITLE] [--notes TEXT] [--notes-file FILE] [--type RELEASE] [--ota-repo owner/repo] [--ota-branch BRANCH] [--no-images] [--dry-run]'
[[ ${1:-} == -h || ${1:-} == --help ]] && { echo "$usage"; exit 0; }
if (($# == 0)) || [[ $1 == -* ]]; then echo "$usage" >&2; exit 1; fi

zip=$(realpath "$1")
shift

repo= maintainer= tag= title= notes= notes_file=
build_type=RELEASE
ota_repo=ArfoxOS/android_vendor_Arfox-OTA
ota_branch=17
dry_run=0
include_images=1

while (($#)); do
  case $1 in
    --repo|--maintainer|--tag|--title|--notes|--notes-file|--ota-repo|--ota-branch)
      [[ ${2:-} && $2 != -* ]] || { echo "$1 needs a value" >&2; exit 1; }
      key=${1#--}
      key=${key//-/_}
      printf -v "$key" '%s' "$2"
      shift 2
      ;;
    --type)
      [[ ${2:-} && $2 != -* ]] || { echo "$1 needs a value" >&2; exit 1; }
      build_type=$2
      shift 2
      ;;
    --no-images)
      include_images=0
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    *)
      echo "unknown option: $1" >&2
      exit 1
      ;;
  esac
done

[[ -f $zip ]] || { echo "zip not found: $zip" >&2; exit 1; }

filename=$(basename "$zip")
meta=$(unzip -p "$zip" META-INF/com/android/metadata)
meta_get() {
  sed -n "s/^$1=//p" <<< "$meta" | head -n1 | tr -d '\r'
}

codename=$(meta_get pre-device)
timestamp=$(meta_get post-timestamp)
sdk=$(meta_get post-sdk-level)
spl=$(meta_get post-security-patch-level)

[[ -n $codename && -n $timestamp && -n $sdk ]] || {
  echo "missing required metadata in $filename (pre-device/post-timestamp/post-sdk-level)" >&2
  exit 1
}

if [[ $filename =~ ^ArfoxOS-([0-9.]+)-([0-9]{8})- ]]; then
  rom_ver=${BASH_REMATCH[1]}
  date_raw=${BASH_REMATCH[2]}
  date_fmt="${date_raw:0:4}-${date_raw:4:2}-${date_raw:6:2}"
else
  rom_ver=3.0
  date_raw=$(date -u -d "@$timestamp" +%Y%m%d)
  date_fmt=$(date -u -d "@$timestamp" +%Y-%m-%d)
fi

[[ -n $tag ]] || tag="$rom_ver-$date_raw"
[[ -n $title ]] || title="ArfoxOS $rom_ver | $codename | $date_fmt"

if [[ -z $repo ]]; then
  repo=$(gh repo list ArfoxOS --limit 100 --json nameWithOwner --jq \
    "[.[] | select(.nameWithOwner | test(\"^ArfoxOS/android_device_[^_]+_${codename}$\"))][0].nameWithOwner // empty")
  [[ -n $repo ]] || { echo "could not auto-detect device repo for '$codename'; pass --repo" >&2; exit 1; }
fi

sha_file="$zip.sha256sum"
if [[ -f $sha_file ]]; then
  sha256=$(awk '{print $1}' "$sha_file")
else
  sha256=$(sha256sum "$zip" | awk '{print $1}')
  (( dry_run )) || printf '%s  %s\n' "$sha256" "$filename" > "$sha_file"
fi

size=$(stat -c '%s' "$zip")
size_gb=$(python3 -c "print(f'{$size / (1024**3):.2f} GB')")
download_url="https://github.com/$repo/releases/download/$tag/$filename"

if [[ -n $notes_file ]]; then
  [[ -f $notes_file ]] || { echo "notes file not found: $notes_file" >&2; exit 1; }
  notes=$(cat "$notes_file")
elif [[ -z $notes ]]; then
  maintainer_row=
  [[ -n $maintainer ]] && maintainer_row="| Maintainer | $maintainer |"$'\n'
  notes=$(cat <<EOF
## Build Info
| Field | Value |
| --- | --- |
| Device | \`$codename\` |
${maintainer_row}| Version | ArfoxOS $rom_ver (Android 17, API $sdk) |
| Security Patch | ${spl:-unknown} |
| File | \`$filename\` ($size_gb) |
| SHA-256 | \`$sha256\` |
EOF
)
fi

ota_json=$(python3 - "$filename" "$download_url" "$sha256" "$size" "$sdk" "$timestamp" "$build_type" "${filename%.zip}" "$maintainer" "$ota_repo" "$ota_branch" "$codename" <<'PY'
import base64, json, subprocess, sys

filename, url, sha256, size, sdk, timestamp, build_type, full_ver, maintainer, ota_repo, ota_branch, codename = sys.argv[1:13]

existing = []
prev_maintainer = ""
p = subprocess.run(
    ["gh", "api", f"repos/{ota_repo}/contents/devices/{codename}.json?ref={ota_branch}", "--jq", ".content"],
    capture_output=True, text=True
)
if p.returncode == 0 and p.stdout.strip():
    try:
        decoded = base64.b64decode(p.stdout.strip()).decode()
        parsed = json.loads(decoded)
        if parsed and isinstance(parsed[0], dict):
            prev_maintainer = parsed[0].get("maintainer", "")
        existing = [
            b for b in parsed
            if b.get("files", [{}])[0].get("filename") != filename
        ]
    except Exception:
        existing = []

entry = {
    "datetime": int(timestamp),
    "files": [{
        "filename": filename,
        "url": url,
        "sha256": sha256,
        "size": int(size),
        "os_sdk_level": int(sdk),
    }],
    "type": build_type,
    "version": full_ver.removeprefix("ArfoxOS-"),
}
final_maintainer = maintainer or prev_maintainer
if final_maintainer:
    entry["maintainer"] = final_maintainer

print(json.dumps([entry] + existing, indent=2))
PY
)

assets=("$zip")
[[ -f $sha_file ]] && assets+=("$sha_file")
if (( include_images )); then
  out_dir="$(dirname "$zip")/out/target/product/$codename"
  for img in boot.img init_boot.img vendor_boot.img dtbo.img recovery.img vbmeta.img; do
    [[ -f "$out_dir/$img" ]] && assets+=("$out_dir/$img")
  done
fi

if (( dry_run )); then
  echo "repo:  $repo"
  echo "tag:   $tag"
  echo "title: $title"
  echo "url:   $download_url"
  echo "sha:   $sha256"
  echo "size:  $size ($size_gb)"
  echo "assets:"
  printf '  %s\n' "${assets[@]}"
  echo "--- notes ---"
  printf '%s\n' "$notes"
  echo "--- ota json ($ota_repo:$ota_branch/devices/$codename.json) ---"
  printf '%s\n' "$ota_json"
  exit 0
fi

if gh release view "$tag" -R "$repo" >/dev/null 2>&1; then
  echo "updating existing release $tag on $repo"
  gh release edit "$tag" -R "$repo" --title "$title" --notes "$notes"
  gh release upload "$tag" -R "$repo" --clobber "${assets[@]}"
else
  echo "creating release $tag on $repo"
  gh release create "$tag" -R "$repo" --title "$title" --notes "$notes" "${assets[@]}"
fi

remote_sha=$(gh api "repos/$ota_repo/contents/devices/$codename.json?ref=$ota_branch" --jq '.sha' 2>/dev/null || true)
content_b64=$(printf '%s\n' "$ota_json" | base64 -w 0)

args=(
  -X PUT
  "repos/$ota_repo/contents/devices/$codename.json"
  -f "message=$codename: Publish $filename"
  -f "branch=$ota_branch"
  -f "content=$content_b64"
)
[[ -n $remote_sha ]] && args+=(-f "sha=$remote_sha")

gh api "${args[@]}" >/dev/null
echo "published release: https://github.com/$repo/releases/tag/$tag"
echo "updated OTA feed:  https://raw.githubusercontent.com/$ota_repo/$ota_branch/devices/$codename.json"
