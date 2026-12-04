#!/usr/bin/env python3
"""Summarise UI-test stability from an xcodebuild log, as Markdown for the GitHub job summary.

With `-retry-tests-on-failure`, a failed test is re-run. A test that fails and then passes is
FLAKY: the build stays green, but it is listed here so retries never hide instability.

Handles both console formats:
  Test Case '-[Module.Class testName]' passed (1.2 seconds).          (older Xcode)
  Test case 'Class.testName()' passed on 'My Mac ...' (1.2 seconds)   (Xcode 16+)
"""
import re
import sys

PATTERN = re.compile(
    r"Test [Cc]ase '(?:-\[(?:[\w.]+\.)?(\w+) (\w+)\]|(\w+)\.(\w+)\(\))' (passed|failed|skipped)"
)


def main(path: str) -> int:
    history: dict[str, list[str]] = {}
    try:
        with open(path, errors="replace") as log:
            for line in log:
                m = PATTERN.search(line)
                if not m:
                    continue
                cls = m.group(1) or m.group(3)
                name = m.group(2) or m.group(4)
                history.setdefault(f"{cls}.{name}", []).append(m.group(5))
    except FileNotFoundError:
        print("## UI test stability\n\nNo xcodebuild log found (the build may have failed before tests ran).")
        return 0

    flaky = sorted(t for t, h in history.items() if "failed" in h and h[-1] == "passed")
    failed = sorted(t for t, h in history.items() if h[-1] == "failed")
    skipped = sorted(t for t, h in history.items() if h[-1] == "skipped")
    passed = sorted(t for t, h in history.items() if h == ["passed"])

    print("## UI test stability\n")
    print(f"| Result | Count |\n|---|---|")
    print(f"| Passed first time | {len(passed)} |")
    print(f"| Flaky (passed on retry) | {len(flaky)} |")
    print(f"| Failed | {len(failed)} |")
    print(f"| Skipped | {len(skipped)} |\n")
    for title, tests in (("Flaky: investigate before they become failures", flaky),
                         ("Failed", failed),
                         ("Skipped (see reason in the log)", skipped)):
        if tests:
            print(f"### {title}")
            for t in tests:
                print(f"- `{t}`: {' → '.join(history[t])}")
            print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "xcodebuild.log"))
