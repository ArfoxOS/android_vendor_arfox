#!/usr/bin/env bash
set -Eeuo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
SRC="$ROOT/lineage/scripts/lineage-priv-template"
DST="$ROOT/vendor/arfox-priv/keys"
force=0

for arg in "$@"; do
  case $arg in
    --force) force=1 ;;
    -h|--help) echo 'Usage: gen_keys.sh [--force]'; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

[[ -d $SRC ]] || { echo "missing template: $SRC" >&2; exit 1; }

if [[ -e $DST && $force -eq 0 ]]; then
  echo "$DST already exists (pass --force to replace)" >&2
  exit 1
fi

rm -rf "$DST"
mkdir -p "$(dirname "$DST")"
cp -r "$SRC" "$DST"
sed -i 's|vendor/lineage-priv/keys|vendor/arfox-priv/keys|g' "$DST/keys.mk"

cd "$DST"
./keys.sh
echo "generated signing keys in $DST"
