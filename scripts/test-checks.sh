#!/bin/bash
# Prove that the design checks reject violations, by adding one to a throwaway copy of the package.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

for case in declared undeclared; do
  mkdir "$work/$case"
  cp -R "$root/Packages/FervKit/"{Package.swift,Sources,Tests} "$work/$case/"
done

expect_failure() { # NAME EXPECTED_MESSAGE COMMAND...
  local name=$1 message=$2 output
  shift 2
  if output=$("$@" 2>&1); then
    echo "error: $name was accepted" >&2
    return 1
  fi
  if ! grep -qF "$message" <<<"$output"; then
    echo "error: $name failed for another reason:" >&2
    echo "$output" >&2
    return 1
  fi
  echo "ok: $name is rejected"
}

echo 'package.targets.first { $0.name == "SessionFeature" }!.dependencies.append("WorkItemFeature")' \
  >>"$work/declared/Package.swift"
expect_failure "a declared dependency between features" \
  "SessionFeature: must not depend on WorkItemFeature" \
  "$root/scripts/check-architecture.py" "$work/declared"

# BoardFeature has no external packages. Building those first would hide the check behind another error.
echo 'import WorkItemFeature' >>"$work/undeclared/Sources/BoardFeature/BoardFeature.swift"
expect_failure "an undeclared import" \
  "Target BoardFeature imports another target (WorkItemFeature) in the package without declaring it a dependency" \
  swift build --package-path "$work/undeclared" --target BoardFeature \
  --explicit-target-dependency-import-check error
