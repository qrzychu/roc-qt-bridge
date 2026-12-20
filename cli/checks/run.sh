#!/usr/bin/env bash
# Checks of roc-qt itself, from the repo folder: bash cli/checks/run.sh
# Strong handles (Slots.Owned) in a plain List stop roc-qt; in a QtList they don't.
cd "$(dirname "$0")/../.." || exit 1
fails=0
out=$(roc cli/roc-qt.roc -- types cli/checks/handles-in-list 2>&1)
if [ $? -eq 0 ] \
  || ! grep -qF "Board.items is a List(Owned(...)): keep handles in a QtList or QtCache, where removing frees them at once" <<<"$out" \
  || ! grep -qF "Board.pairs is a List(... Owned(...) ...)" <<<"$out"; then
  echo "FAIL handles in Lists"; echo "$out" | tail -20; fails=1
else
  echo "pass handles in Lists stop roc-qt"
fi
out=$(roc cli/roc-qt.roc -- types cli/checks/handles-in-qtlist 2>&1)
if [ $? -ne 0 ] || grep -q "keep handles in a QtList" <<<"$out"; then
  echo "FAIL handles in a QtList"; echo "$out" | tail -20; fails=1
else
  echo "pass handles in a QtList"
fi
exit $fails
