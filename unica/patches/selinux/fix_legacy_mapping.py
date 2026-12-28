#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Diagnostic audit of legacy SELinux mapping attributes."""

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

CHECK_TYPES = [
    "dsms_data_file",
    "vendor_hdm_internal_prop",
    "vendor_hdm_restricted_prop",
]


def extract_form(text, marker):
    start = text.find(marker)
    if start < 0:
        return None

    depth = 0
    in_string = False
    escaped = False

    for pos in range(start, len(text)):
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

    raise ValueError(f"Unclosed CIL expression: {marker}")


def normalize_type(name):
    return re.sub(r"_(?:[0-9]+_0|[0-9]{6})$", "", name)


def get_attribute_members(text, attribute):
    marker = f"(typeattributeset {attribute} "
    form = extract_form(text, marker)

    if form is None:
        return None

    body = form[len(marker):].strip()

    if not body.startswith("("):
        return set()

    members = set(re.findall(r"[A-Za-z0-9_.-]+", body[1:-1]))

    return {normalize_type(item) for item in members}


def get_mapping_expression(text, attribute):
    return extract_form(
        text,
        f"(typeattributeset {attribute} "
    )


def main():
    if len(sys.argv) != 4:
        raise SystemExit(
            "Usage: fix_legacy_mapping.py "
            "<target_plat_pub_versioned.cil> "
            "<donor_plat_sepolicy.cil> "
            "<target_vendor_sepolicy.cil>"
        )

    pub_path, platform_path, vendor_path = map(Path, sys.argv[1:])

    for path in (pub_path, platform_path, vendor_path):
        if not path.is_file():
            raise SystemExit(f"ERROR: Missing input: {path}")

    pub = pub_path.read_text(
        encoding="utf-8", errors="replace"
    )
    platform = platform_path.read_text(
        encoding="utf-8", errors="replace"
    )
    vendor = vendor_path.read_text(
        encoding="utf-8", errors="replace"
    )

    print("===== SELINUX INPUTS =====")
    print(f"Target vendor mapping: {pub_path}")
    print(f"Donor platform:        {platform_path}")
    print(f"Target vendor policy:  {vendor_path}")

    print("\n===== LEGACY MAPPING ATTRIBUTE AUDIT =====")

    for attribute in ATTRIBUTES:
        expression = get_mapping_expression(pub, attribute)

        print(f"\n===== {attribute} =====")

        if expression is None:
            print("NOT FOUND")
            continue

        print("EXPRESSION:")
        print(expression)

        symbols = sorted(
            set(re.findall(
                r"[A-Za-z][A-Za-z0-9_.-]*",
                expression
            ))
            - {
                "typeattributeset",
                attribute,
                "and",
                "or",
                "not",
                "xor",
            }
        )

        print("\nREFERENCED ATTRIBUTES:")

        for symbol in symbols:
            target = get_attribute_members(vendor, symbol)
            donor = get_attribute_members(platform, symbol)

            if target is None and donor is None:
                continue

            target = target or set()
            donor = donor or set()

            print(
                f"{symbol}: "
                f"target_vendor={len(target)}, "
                f"donor_platform={len(donor)}"
            )

            for type_name in CHECK_TYPES:
                if type_name in target or type_name in donor:
                    print(
                        f"  {type_name}: "
                        f"target={type_name in target}, "
                        f"donor={type_name in donor}"
                    )

            target_only = sorted(target - donor)
            donor_only = sorted(donor - target)

            if target_only:
                print(
                    "  target_only="
                    + " ".join(target_only[:40])
                )

            if donor_only:
                print(
                    "  donor_only="
                    + " ".join(donor_only[:40])
                )

    print("\n===== DIRECT ATTRIBUTE MEMBERSHIP =====")

    for attribute in (
        "file_type",
        "core_data_file_type",
        "vendor_file_type",
        "exec_type",
        "system_file_type",
        "data_file_type",
        "fs_type",
        "netdomain",
        "service_manager_type",
        "appdomain",
        "contextmount_type",
    ):
        target = get_attribute_members(vendor, attribute)
        donor = get_attribute_members(platform, attribute)

        if target is None and donor is None:
            continue

        target = target or set()
        donor = donor or set()

        print(f"\n[{attribute}]")
        print(
            f"target_vendor={len(target)} "
            f"donor_platform={len(donor)}"
        )

        for type_name in CHECK_TYPES:
            print(
                f"{type_name}: "
                f"target={type_name in target}, "
                f"donor={type_name in donor}"
            )

        print(
            "target_only_count="
            f"{len(target - donor)}"
        )
        print(
            "donor_only_count="
            f"{len(donor - target)}"
        )

    print(
        "\nNOTE: Diagnostic only. "
        "No SELinux policy is modified. "
        "This script does not emulate secilc."
    )


if __name__ == "__main__":
    main()
