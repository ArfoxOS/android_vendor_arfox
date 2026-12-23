#!/usr/bin/env bash
# Rebase ArfoxOS fork branches (17) onto their upstreams. Never pushes.
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
BRANCH=17
# path|upstream repo|upstream branch
FORKS=(
  'manifest|LineageOS/android|lineage-24.0'
  'build/make|LineageOS/android_build|lineage-24.0'
  'build/soong|LineageOS/android_build_soong|lineage-24.0'
  'vendor/arfox|LineageOS/android_vendor_lineage|lineage-24.0'
  'frameworks/base|LineageOS/android_frameworks_base|lineage-24.0'
  'packages/apps/Launcher3|LineageOS/android_packages_apps_Launcher3|lineage-24.0'
  'packages/apps/Settings|LineageOS/android_packages_apps_Settings|lineage-24.0'
  'packages/apps/SetupWizard|LineageOS/android_packages_apps_SetupWizard|lineage-24.0'
  'packages/apps/Updater|LineageOS/android_packages_apps_Updater|lineage-24.0'
  'bootable/recovery|LineageOS/android_bootable_recovery|lineage-24.0'
)

ok=0 failed=0 skipped=0
for entry in "${FORKS[@]}"; do
  IFS='|' read -r path repo ubranch <<< "$entry"
  dir=$ROOT/$path
  printf '\n=== %s ===\n' "$path"
  if [[ ! -d $dir/.git ]]; then
    echo 'skip: not a git checkout'; ((skipped++)); continue
  fi
  if ! git -C "$dir" diff --quiet || ! git -C "$dir" diff --cached --quiet; then
    echo 'skip: dirty worktree'; ((skipped++)); continue
  fi
  cur=$(git -C "$dir" branch --show-current)
  if [[ $cur != "$BRANCH" ]]; then
    if git -C "$dir" show-ref --verify --quiet "refs/heads/$BRANCH"; then
      git -C "$dir" checkout --quiet "$BRANCH" || { echo 'skip: checkout failed'; ((skipped++)); continue; }
    else
      git -C "$dir" checkout --quiet -b "$BRANCH" || { echo 'skip: branch create failed'; ((skipped++)); continue; }
    fi
    echo "switched to branch '$BRANCH'"
  fi

  url=https://github.com/$repo.git
  if git -C "$dir" remote get-url upstream >/dev/null 2>&1; then
    git -C "$dir" remote set-url upstream "$url"
  else
    git -C "$dir" remote add upstream "$url"
  fi
  if ! git -C "$dir" fetch --quiet upstream "$ubranch"; then
    echo 'FAILED: fetch upstream'; ((failed++)); continue
  fi
  ref=upstream/$ubranch
  old=$(git -C "$dir" rev-parse --short=7 HEAD)
  if git -C "$dir" rebase "$ref"; then
    new=$(git -C "$dir" rev-parse --short=7 HEAD)
    echo "rebased $old -> $new onto $ref"
    ((ok++))
  else
    echo "CONFLICT: resolve in $dir, then 'git rebase --continue' (or --abort)"
    ((failed++))
  fi
done

printf '\nsummary: rebased=%d conflicts=%d skipped=%d\n' "$ok" "$failed" "$skipped"
echo 'no pushes performed — review and push manually'
(( failed == 0 ))
