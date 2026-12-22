#!/usr/bin/env python3
"""PreToolUse hook: blocks FLOAT/DOUBLE/REAL for monetary columns in SQL migrations."""

import json
import re
import sys

MONEY_FLOAT_PATTERN = re.compile(
    r"\b(amount|balance|value|minor|cents|fx_rate|price|total)[a-z0-9_]*\s+"
    r"(float|float4|float8|double|double\s+precision|real|numeric|decimal)\b",
    re.IGNORECASE,
)


def extract_written_text(args: dict) -> str:
    parts = []
    if isinstance(args.get("Content"), str):
        parts.append(args["Content"])
    if isinstance(args.get("Replacement"), str):
        parts.append(args["Replacement"])
    for edit in args.get("Edits") or []:
        if isinstance(edit, dict) and isinstance(edit.get("Replacement"), str):
            parts.append(edit["Replacement"])
    return "\n".join(parts)


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print(json.dumps({"decision": "allow"}))
        return

    tool_call = payload.get("toolCall") or {}
    args = tool_call.get("args") or {}
    path = str(args.get("Path") or "")

    if path.endswith(".sql"):
        text = extract_written_text(args)
        match = MONEY_FLOAT_PATTERN.search(text)
        if match:
            print(
                json.dumps(
                    {
                        "decision": "deny",
                        "reason": (
                            f"Kasa invariant violation in {path}: detected non-integer "
                            f"monetary column definition '{match.group(0)}'. "
                            "All monetary columns MUST use BIGINT (integer minor units)."
                        ),
                    }
                )
            )
            return

    print(json.dumps({"decision": "allow"}))


if __name__ == "__main__":
    main()
