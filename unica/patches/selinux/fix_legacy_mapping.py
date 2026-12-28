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


def extract_form(text, marker, start=None):
    """Extract one balanced CIL form."""
    if start is None:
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
            continue

        if char == '"':
            in_string = True
        elif char == "(":
            depth += 1
        elif char == ")":
            depth -= 1

            if depth == 0:
                return text[start:pos + 1]

    raise ValueError(f"Unclosed CIL expression: {marker}")


def strip_cil_comments(text):
    """Remove semicolon comments without changing quoted strings."""
    result = []
    in_string = False
    escaped = False
    in_comment = False

    for char in text:
        if in_comment:
            if char == "\n":
                in_comment = False
                result.append(char)
            continue

        if in_string:
            result.append(char)

            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False

            continue

        if char == '"':
            in_string = True
            result.append(char)
        elif char == ";":
            in_comment = True
        else:
            result.append(char)

    return "".join(result)


def tokenize_cil(expression):
    """Tokenize parentheses and CIL symbols."""
    expression = strip_cil_comments(expression)

    return re.findall(
        r'"(?:\\.|[^"\\])*"|[()]|[^\s()]+',
        expression
    )


def parse_cil(tokens):
    """Parse a CIL expression into nested Python lists."""
    pos = 0

    def parse():
        nonlocal pos

        if pos >= len(tokens):
            raise ValueError("Unexpected end of CIL expression")

        token = tokens[pos]
        pos += 1

        if token != "(":
            if token == ")":
                raise ValueError("Unexpected closing parenthesis")
            return token

        result = []

        while pos < len(tokens) and tokens[pos] != ")":
            result.append(parse())

        if pos >= len(tokens):
            raise ValueError("Unclosed CIL expression")

        pos += 1
        return result

    result = parse()

    if pos != len(tokens):
        raise ValueError("Unexpected tokens after CIL expression")

    return result


def normalize_type(name):
    """Remove SELinux version suffixes for comparison."""
    return re.sub(r"_(?:[0-9]+_0|[0-9]{6})$", "", name)


def collect_policy(text):
    """Collect declared types and typeattributeset expressions."""
    clean_text = strip_cil_comments(text)

    types = set(
        re.findall(
            r"\(type\s+([A-Za-z0-9_.-]+)",
            clean_text
        )
    )

    attributes = {}

    pattern = re.compile(
        r"\(typeattributeset\s+([A-Za-z0-9_.-]+)\s+"
    )

    for match in pattern.finditer(clean_text):
        name = match.group(1)

        form = extract_form(
            clean_text,
            match.group(0),
            start=match.start()
        )

        if form is None:
            continue

        expression = form[len(match.group(0)):-1]

        attributes[name] = parse_cil(
            tokenize_cil(expression)
        )

    return types, attributes


def get_attribute_members(text, attribute):
    """
    Evaluate a typeattributeset expression.

    Supported operators:
      and, or, not, xor

    A plain list is interpreted as a union.
    Returns None if the expression cannot be evaluated.
    """
    try:
        universe, attributes = collect_policy(text)

        if attribute not in attributes:
            return None

        cache = {}
        resolving = set()

        def resolve_attribute(name):
            if name in cache:
                return cache[name]

            if name in resolving:
                raise ValueError(
                    f"Circular attribute reference: {name}"
                )

            if name not in attributes:
                raise ValueError(
                    f"Missing attribute definition: {name}"
                )

            resolving.add(name)

            try:
                result = evaluate(attributes[name])
                cache[name] = result
                return result
            finally:
                resolving.remove(name)

        def evaluate(node):
            if isinstance(node, str):
                if node.startswith('"'):
                    raise ValueError(
                        f"Unexpected string in type expression: {node}"
                    )

                if node in universe:
                    return {node}

                if node in attributes:
                    return resolve_attribute(node)

                raise ValueError(
                    f"Unknown CIL type or attribute: {node}"
                )

            if not node:
                return set()

            operator = node[0]
            operands = node[1:]

            if operator == "and":
                if not operands:
                    return set(universe)

                result = evaluate(operands[0])

                for operand in operands[1:]:
                    result &= evaluate(operand)

                return result

            if operator == "or":
                result = set()

                for operand in operands:
                    result |= evaluate(operand)

                return result

            if operator == "not":
                if len(operands) != 1:
                    raise ValueError(
                        "CIL not requires exactly one operand"
                    )

                return universe - evaluate(operands[0])

            if operator == "xor":
                result = set()

                for operand in operands:
                    result ^= evaluate(operand)

                return result

            # A plain list represents a union of expressions.
            result = set()

            for operand in node:
                result |= evaluate(operand)

            return result

        members = resolve_attribute(attribute)

        return {
            normalize_type(item)
            for item in members
        }

    except ValueError as error:
        print(
            f"WARNING: Cannot evaluate {attribute}: {error}",
            file=sys.stderr
        )
        return None


def get_mapping_expression(text, attribute):
    marker = f"(typeattributeset {attribute} "
    return extract_form(text, marker)


def compare_attributes(target, donor, attribute):
    """Compare one attribute between two policies."""
    target_members = get_attribute_members(target, attribute)
    donor_members = get_attribute_members(donor, attribute)

    if target_members is None or donor_members is None:
        print(
            f"  WARNING: Incomplete comparison for {attribute}"
        )
        return

    target_only = sorted(target_members - donor_members)
    donor_only = sorted(donor_members - target_members)

    print(
        f"{attribute}: "
        f"target={len(target_members)}, "
        f"donor={len(donor_members)}"
    )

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


def main():
    if len(sys.argv) != 4:
        raise SystemExit(
            "Usage: fix_legacy_mapping.py "
            "<target_plat_pub_versioned.cil> "
            "<donor_plat_sepolicy.cil> "
            "<target_vendor_sepolicy.cil>"
        )

    pub_path, platform_path, vendor_path = map(
        Path,
        sys.argv[1:]
    )

    for path in (pub_path, platform_path, vendor_path):
        if not path.is_file():
            raise SystemExit(f"ERROR: Missing input: {path}")

    pub = pub_path.read_text(
        encoding="utf-8",
        errors="replace"
    )

    platform = platform_path.read_text(
        encoding="utf-8",
        errors="replace"
    )

    vendor = vendor_path.read_text(
        encoding="utf-8",
        errors="replace"
    )

    print("===== SELINUX INPUTS =====")
    print(f"Target vendor mapping: {pub_path}")
    print(f"Donor platform:        {platform_path}")
    print(f"Target vendor policy:  {vendor_path}")

    print("\n===== LEGACY MAPPING ATTRIBUTE AUDIT =====")

    for attribute in ATTRIBUTES:
        expression = get_mapping_expression(
            pub,
            attribute
        )

        print(f"\n===== {attribute} =====")

        if expression is None:
            print("NOT FOUND")
            continue

        print("EXPRESSION:")
        print(expression)

        symbols = sorted(
            set(
                re.findall(
                    r"[A-Za-z][A-Za-z0-9_.-]*",
                    expression
                )
            )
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
            target = get_attribute_members(
                vendor,
                symbol
            )

            donor = get_attribute_members(
                platform,
                symbol
            )

            if target is None and donor is None:
                continue

            if target is None:
                print(
                    f"{symbol}: target_vendor=UNRESOLVED, "
                    f"donor_platform="
                    f"{len(donor) if donor is not None else 'UNRESOLVED'}"
                )
                continue

            if donor is None:
                print(
                    f"{symbol}: target_vendor={len(target)}, "
                    "donor_platform=UNRESOLVED"
                )
                continue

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

    direct_attributes = [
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
    ]

    for attribute in direct_attributes:
        print(f"\n[{attribute}]")

        compare_attributes(
            vendor,
            platform,
            attribute
        )

    print(
        "\nNOTE: Diagnostic only. "
        "No SELinux policy is modified. "
        "This evaluator supports common set expressions "
        "but does not emulate secilc."
    )


if __name__ == "__main__":
    main()
