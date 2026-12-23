#!/usr/bin/env python3
"""Fail if a target in Package.swift depends on something ADR 0005 does not allow.

Usage: scripts/check-architecture.py [PACKAGE_DIR]

Imports that are missing from Package.swift are a separate check:
swift build --explicit-target-dependency-import-check error
"""
import json
import pathlib
import subprocess
import sys

FEATURE = {"Domain", "DesignSystem"}
CLIENT = {"Domain"}

# Keep in step with the table in docs/adr/0005-single-local-package-with-feature-targets.md.
# External products must be listed here too, for the target that uses them.
ALLOWED = {
    "Domain": set(),
    "DesignSystem": set(),
    "RepositoryFeature": FEATURE,
    "WorkItemFeature": FEATURE,
    "SessionFeature": FEATURE | {"SwiftTerm"},
    "BoardFeature": FEATURE,
    "SettingsFeature": FEATURE,
    "GitHubClient": CLIENT,
    "GitClient": CLIENT,
    "AgentClient": CLIENT,
    "Persistence": CLIENT,
}


def dependency_name(dependency):
    """A dependency is encoded as {"byName" | "target" | "product": [name, ...]}."""
    (value,) = dependency.values()
    return value[0]


def violations(targets):
    names = {target["name"] for target in targets}
    for missing in sorted(ALLOWED.keys() - names):
        yield f"{missing}: listed in ADR 0005 but missing from Package.swift"

    for target in targets:
        name = target["name"]
        subject = name.removesuffix("Tests") if target["type"] == "test" else name
        if subject not in ALLOWED:
            yield f"{name}: not listed in ADR 0005"
            continue
        # Tests may also use the target they test.
        allowed = ALLOWED[subject] | ({subject} if target["type"] == "test" else set())
        for dependency in sorted(map(dependency_name, target["dependencies"])):
            if dependency not in allowed:
                yield f"{name}: must not depend on {dependency}"


def main():
    root = pathlib.Path(__file__).resolve().parent.parent
    package = sys.argv[1] if len(sys.argv) > 1 else root / "Packages/FervKit"
    dump = subprocess.run(
        ["swift", "package", "--package-path", package, "dump-package"],
        check=True, stdout=subprocess.PIPE,
    ).stdout
    found = list(violations(json.loads(dump)["targets"]))
    for violation in found:
        print(f"error: {violation}", file=sys.stderr)
    if found:
        sys.exit(1)
    print("Target dependencies follow ADR 0005.")


if __name__ == "__main__":
    main()
