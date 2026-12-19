#!/bin/sh
# Bump VERSION, commit, tag and push — GitHub Actions builds and publishes the release.
#   scripts/release.sh 1.2.0
set -eu
cd "$(dirname "$0")/.."
V="${1:?usage: scripts/release.sh <version>}"
case "$V" in v*) V="${V#v}" ;; esac
[ -z "$(git status --porcelain)" ] || { echo "working tree not clean" >&2; exit 1; }
echo "$V" > VERSION
git add VERSION
git commit -m "Release v$V"
git tag -a "v$V" -m "v$V"
git push origin HEAD "v$V"
echo "Pushed v$V — watch the Release workflow on GitHub."
