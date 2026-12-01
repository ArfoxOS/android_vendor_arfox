#!/usr/bin/env bash
set -Eeuo pipefail

ROOT=$PWD
usage='Usage: arfox-build.sh <product> [--soft] [--jobs N] [--variant NAME] [--ota-only|--fastboot-only] [--clean]'
[[ ${1:-} == -h || ${1:-} == --help ]] && { echo "$usage"; exit 0; }
if (($# == 0)) || [[ $1 == -* ]]; then echo "$usage" >&2; exit 1; fi
product=$1
shift

soft=0 ota_only=0 fastboot_only=0 clean=0 jobs= variant=userdebug
while (($#)); do
  case $1 in
    --jobs|--variant) [[ ${2:-} && $2 != -* ]] || { echo "$1 needs a value" >&2; exit 1; }; printf -v "${1#--}" %s "$2"; shift 2 ;;
    --soft) soft=1; shift ;;
    --ota-only) ota_only=1; shift ;;
    --fastboot-only) fastboot_only=1; shift ;;
    --clean) clean=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 1 ;;
  esac
done

if (( ota_only && fastboot_only )); then echo "--ota-only and --fastboot-only are exclusive" >&2; exit 1; fi

if (( clean )); then
  rm -f "$ROOT"/ArfoxOS-3.0-*.zip "$ROOT"/ArfoxOS-3.0-*.sha256sum out/arfox-build-*.log
  echo "cleaned generated artifacts"
  exit 0
fi


mapfile -t rel < <(sed -n 's/.*declare-release-config,[[:space:]]*\([A-Za-z0-9_.+-]*\).*/\1/p' vendor/arfox/release/release_config_map.mk | sort -u)
((${#rel[@]} == 1)) || { echo "expected one declared release, got ${#rel[@]}" >&2; exit 1; }

[[ $product == lineage_* ]] || product=lineage_$product
target=$product-${rel[0]}-$variant

if (( soft )); then
  mb=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)
  high=$(( (mb*64/100 + 512)/1024 ))G; max=$(( (mb*72/100 + 512)/1024 ))G
  [[ $jobs ]] || jobs=$(( $(nproc) - 4 )); (( jobs >= 2 )) || jobs=2
  if command -v systemd-run >/dev/null && systemctl --user is-system-running >/dev/null 2>&1; then
    wrap=(systemd-run --user --scope -p MemoryHigh=$high -p MemoryMax=$max -p CPUWeight=10 -p IOWeight=10 nice -n 15 ionice -c 3)
  else
    wrap=(nice -n 15 ionice -c 3)
  fi
else
  [[ $jobs ]] || jobs=$(nproc)
  wrap=()
fi

source build/envsetup.sh
lunch "$target"

stamp=$(date +%Y%m%d-%H%M%S)
mkdir -p out
device=$(get_build_var LINEAGE_BUILD 2>/dev/null || :)
buildtype=$(get_build_var LINEAGE_BUILDTYPE 2>/dev/null || :)
device=${device:-${product#lineage_}}
sdk=$(get_build_var PLATFORM_SDK_VERSION 2>/dev/null || echo 37)
outdir=out/target/product/$device
suffix=
[[ $buildtype ]] && suffix=-$buildtype
ver=ArfoxOS-3.0-$(date +%Y%m%d)$suffix-$device
targets=(bacon updatepackage)
(( ota_only )) && targets=(bacon)
(( fastboot_only )) && targets=(updatepackage)
cmd=$(printf '%q ' "${wrap[@]}" build/soong/soong_ui.bash --make-mode "${targets[@]}" -j"$jobs")
script -q -e -c "$cmd" "out/arfox-build-$stamp.log"

shipped=()
ship() {
  local src=$1 name=$2
  [[ -f $src ]] || { echo "missing artifact: $src" >&2; exit 1; }
  rm -f "$ROOT/$name"
  mv "$src" "$ROOT/$name"
  sha256sum "$ROOT/$name" > "$ROOT/$name.sha256sum"
  shipped+=("$ROOT/$name" "$ROOT/$name.sha256sum")
}

write_ota_json() {
  local zip=$1 name=$2 type=$3 version=$4 sdk=$5 out=$ROOT/ota/devices/$device.json
  mkdir -p "$(dirname "$out")"
  python3 - "$out" "$name" "$zip" "$type" "$version" "$sdk" <<'PY'
import json, os, sys
out, name, zip_path, build_type, version, sdk = sys.argv[1:7]
with open(zip_path + '.sha256sum') as f:
    sha256 = f.read().split()[0]
entry = {
    "datetime": int(os.path.getmtime(zip_path)),
    "files": [{
        "filename": name,
        "url": "",
        "sha256": sha256,
        "size": os.path.getsize(zip_path),
        "os_sdk_level": int(sdk),
    }],
    "type": build_type,
    "version": version,
}
builds = []
if os.path.exists(out):
    try:
        with open(out) as f:
            builds = [b for b in json.load(f) if b.get("files", [{}])[0].get("filename") != name]
    except (ValueError, IndexError):
        builds = []
with open(out, "w") as f:
    json.dump([entry] + builds, f, indent=2)
    f.write("\n")
PY
  echo "ota metadata: $out"
}

if (( ota_only )); then
  rom=$(find "$outdir" -maxdepth 1 -name 'lineage-*.zip' -printf '%T@ %p\n' | sort -nr | sed -n '1p' | cut -d' ' -f2-)
  [[ -f $rom ]] || { echo "no bacon zip in $outdir" >&2; exit 1; }
  ship "$rom" "$ver.zip"
  write_ota_json "$ROOT/$ver.zip" "$ver.zip" "${buildtype:-RELEASE}" "${ver#ArfoxOS-}" "$sdk"
elif (( fastboot_only )); then
  fb=$(find "$outdir" -maxdepth 1 -name '*-img.zip' -printf '%T@ %p\n' | sort -nr | sed -n '1p' | cut -d' ' -f2-)
  [[ -f $fb ]] || { echo "no updatepackage zip in $outdir" >&2; exit 1; }
  ship "$fb" "$ver-fastboot.zip"
else
  rom=$(find "$outdir" -maxdepth 1 -name 'lineage-*.zip' -printf '%T@ %p\n' | sort -nr | sed -n '1p' | cut -d' ' -f2-)
  [[ -f $rom ]] || { echo "missing ROM zip in $outdir" >&2; exit 1; }
  ship "$rom" "$ver.zip"
  write_ota_json "$ROOT/$ver.zip" "$ver.zip" "${buildtype:-RELEASE}" "${ver#ArfoxOS-}" "$sdk"
  fb=$(find "$outdir" -maxdepth 1 -name '*-img.zip' -printf '%T@ %p\n' | sort -nr | sed -n '1p' | cut -d' ' -f2-)
  if [[ -f $fb ]]; then
    ship "$fb" "$ver-fastboot.zip"
  else
    echo "no fastboot zip in $outdir; skipping" >&2
  fi
fi
echo "artifacts:"
printf '  %s\n' "${shipped[@]}"
echo "build log: $ROOT/out/arfox-build-$stamp.log"
