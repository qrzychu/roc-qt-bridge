#!/bin/bash
# Copies the repository from /source (the folder on the host computer, mounted
# read-only) into the container's own volume: building in a folder shared with
# Windows is slow, and file watching doesn't work there.
#
# Run it again to get later changes. Files that are newer here stay as they are.
set -euo pipefail

to=/workspaces/roc-qt
skip=(--exclude=build/ --exclude=/platform/targets/ --exclude=/platform/targets-dev/ --exclude='*.sqlite')
# In a git worktree, .git is a file that names a folder on the host computer.
[ -d /source/.git ] || skip+=(--exclude=/.git)

rsync --recursive --links --times --update --chmod=D755,F644 "${skip[@]}" /source/ "$to/"
chmod +x "$to"/.devcontainer/roc-qt "$to"/.devcontainer/*.sh
echo "Copied /source to $to"
