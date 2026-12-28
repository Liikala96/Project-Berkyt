#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Audit legacy SELinux mapping attributes without modifying policy."""

import re
import sys
from pathlib import Path

ATTRIBUTES = [
    "base_typeattr_524_30_0",
    "base_typeattr_523_30_0",
    "base_typeattr_443_30_0",
    "base_typeattr_446_30_0",
    "base_typeattr_447_30_0",
    "base_typeattr_472_30_0",
    "base_typeattr_514_30_0",
    "base_typeattr_190_30_0",
    "base_typeattr_205_30_0",
]


def extract_expression(text, attribute):
    marker = f"(typeattributeset {attribute} "
    start = text.find(marker)

    if start < 0:
        return None

    pos = start
    depth = 0
    in_string = False
    escaped = False

    while pos < len(text):
        char = text[pos]

        if in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
        else:
            if char == '"':
                in_string = True
            elif char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
                if depth == 0:
                    return text[start:pos + 1]

        pos += 1

    raise ValueError(f"Unclosed expression: {attribute}")


def main():
    if len(sys.argv) != 3:
        raise SystemExit(
            "Usage: fix_legacy_mapping.py "
            "<plat_pub_versioned.cil> <plat_sepolicy.cil>"
        )

    pub_path = Path(sys.argv[1])
    platform_path = Path(sys.argv[2])

    if not pub_path.is_file() or not platform_path.is_file():
        raise SystemExit("ERROR: Required SELinux input file missing")

    pub = pub_path.read_text(
        encoding="utf-8", errors="replace"
    )
    platform = platform_path.read_text(
        encoding="utf-8", errors="replace"
    )

    output = []

    for attribute in ATTRIBUTES:
        expression = extract_expression(pub, attribute)

        output.append(f"\n===== {attribute} =====")

        if expression is None:
            output.append("NOT FOUND")
            continue

        output.append(expression)

    output.append("\n===== PLATFORM FILE TYPE DECLARATIONS =====")

    for line in platform.splitlines():
        if re.match(
            r"^\(typeattributeset file_type\b", line
        ):
            output.append(line)

    print("\n".join(output))


if __name__ == "__main__":
    main()
