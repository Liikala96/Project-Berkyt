#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate generated legacy SELinux mappings against public policy sets.

This is a diagnostic check. It never edits CIL policy files.
"""

import re
import sys
from pathlib import Path

TOKEN_RE = re.compile(r'"(?:\\.|[^"\\])*"|[()]|[^\s()]+')
BASE_ATTRIBUTE_RE = re.compile(r"base_typeattr_[0-9]+_(?:[0-9]+_[0-9]+|[0-9]{6})$")


def strip_comments(text):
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


def parse_forms(text, source):
    tokens = TOKEN_RE.findall(strip_comments(text))
    position = 0

    def parse_one():
        nonlocal position

        if position >= len(tokens):
            raise ValueError(f"{source}: unexpected end of CIL")

        token = tokens[position]
        position += 1

        if token != "(":
            if token == ")":
                raise ValueError(f"{source}: unexpected closing parenthesis")
            return token

        form = []
        while position < len(tokens) and tokens[position] != ")":
            form.append(parse_one())

        if position >= len(tokens):
            raise ValueError(f"{source}: unclosed CIL form")

        position += 1
        return form

    forms = []
    while position < len(tokens):
        forms.append(parse_one())

    return forms


def collect_policy(paths):
    types = set()
    attributes = set()
    definitions = {}
    forms_by_path = {}

    for path in paths:
        text = Path(path).read_text(encoding="utf-8", errors="replace")
        forms = parse_forms(text, path)
        forms_by_path[path] = forms

        for form in forms:
            if not isinstance(form, list) or not form:
                continue

            if form[0] == "type" and len(form) >= 2:
                types.add(form[1])

            elif form[0] == "typeattribute" and len(form) >= 2:
                attributes.add(form[1])

            elif form[0] == "typeattributeset" and len(form) >= 3:
                attributes.add(form[1])
                definitions.setdefault(form[1], []).append(form[2])

    return types, attributes, definitions, forms_by_path


def find_not_operands(node):
    found = []

    if not isinstance(node, list):
        return found

    if node and node[0] == "not":
        if len(node) != 2:
            raise ValueError("CIL not expression must have one operand")
        found.append(node[1])

    for child in node:
        found.extend(find_not_operands(child))

    return found


def evaluate_policy(types, attributes, definitions):
    cache = {}
    resolving = set()

    def evaluate(node):
        if isinstance(node, str):
            if node in types:
                return {node}
            if node in attributes:
                return resolve_attribute(node)
            raise ValueError(f"unknown CIL type or attribute: {node}")

        if not node:
            return set()

        operator = node[0]

        if operator == "all":
            if len(node) != 1:
                raise ValueError("CIL all expression takes no operands")
            return set(types)

        if operator == "and":
            operands = node[1:]
            if not operands:
                return set(types)
            result = evaluate(operands[0])
            for operand in operands[1:]:
                result &= evaluate(operand)
            return result

        if operator == "or":
            result = set()
            for operand in node[1:]:
                result |= evaluate(operand)
            return result

        if operator == "not":
            if len(node) != 2:
                raise ValueError("CIL not expression must have one operand")
            return set(types) - evaluate(node[1])

        if operator == "xor":
            result = set()
            for operand in node[1:]:
                result ^= evaluate(operand)
            return result

        # A normal CIL list is a union of its members.
        result = set()
        for operand in node:
            result |= evaluate(operand)
        return result

    def resolve_attribute(name):
        if name in cache:
            return cache[name]

        if name in resolving:
            raise ValueError(f"circular CIL attribute reference: {name}")

        resolving.add(name)
        try:
            result = set()
            for expression in definitions.get(name, []):
                result |= evaluate(expression)
            cache[name] = result
            return result
        finally:
            resolving.remove(name)

    return evaluate, resolve_attribute


def main():
    if len(sys.argv) < 5:
        raise SystemExit(
            "Usage: fix_legacy_mapping.py <plat_pub_versioned.cil> "
            "<generated_plat_mapping.cil> <plat_sepolicy.cil> "
            "<vendor_sepolicy.cil> [additional CIL files ...]"
        )

    pub_path, mapping_path, plat_path, vendor_path = sys.argv[1:5]
    policy_paths = [plat_path, vendor_path, *sys.argv[5:]]
    all_paths = [pub_path, mapping_path, *policy_paths]

    for path in all_paths:
        if not Path(path).is_file():
            raise SystemExit(f"ERROR: missing CIL input: {path}")

    types, attributes, definitions, forms_by_path = collect_policy(all_paths)
    evaluate, resolve_attribute = evaluate_policy(types, attributes, definitions)

    pub_forms = forms_by_path[pub_path]
    mapping_forms = forms_by_path[mapping_path]

    base_definitions = {}
    for form in pub_forms:
        if (
            isinstance(form, list)
            and len(form) >= 3
            and form[0] == "typeattributeset"
            and BASE_ATTRIBUTE_RE.fullmatch(form[1])
        ):
            base_definitions[form[1]] = form[2]

    mapping_paths = [mapping_path] + [
        path for path in sys.argv[5:] if "/mapping/" in path
    ]
    mapping_base_attributes = set()
    for path in mapping_paths:
        for form in forms_by_path[path]:
            if (
                isinstance(form, list)
                and len(form) >= 3
                and form[0] == "typeattributeset"
                and BASE_ATTRIBUTE_RE.fullmatch(form[1])
            ):
                mapping_base_attributes.add(form[1])

    errors = []
    print("===== SELINUX LEGACY MAPPING AUDIT =====")
    print(f"CIL files loaded: {len(all_paths)}")
    print(f"Mapping files checked: {len(mapping_paths)}")
    print(f"Declared types: {len(types)}")
    print(f"Declared attributes: {len(attributes)}")
    print(f"Explicit base_typeattr expressions: {len(base_definitions)}")

    if mapping_base_attributes:
        for name in sorted(mapping_base_attributes):
            errors.append(
                f"Unsafe generated mapping entry for {name}; "
                "the public policy defines its own restricted expression"
            )
    else:
        print("PASS: generated mapping contains no base_typeattr aliases")

    for name, expression in sorted(base_definitions.items()):
        try:
            members = resolve_attribute(name)
            for excluded_expression in find_not_operands(expression):
                excluded = evaluate(excluded_expression)
                overlap = sorted(members & excluded)
                if overlap:
                    errors.append(
                        f"{name}: restricted set overlaps its NOT operand: "
                        + " ".join(overlap[:20])
                    )

            if name == "base_typeattr_479_30_0":
                forbidden = members & {"dumpstate", "init"}
                if forbidden:
                    errors.append(
                        f"{name}: dumpstate/init unexpectedly included: "
                        + " ".join(sorted(forbidden))
                    )

            if name == "base_typeattr_524_30_0" and "dsms_data_file" in members:
                errors.append(
                    f"{name}: dsms_data_file unexpectedly included"
                )

        except ValueError as error:
            errors.append(f"{name}: could not evaluate expression: {error}")

    if errors:
        print("\nFAIL: %d SELinux mapping issue(s) detected" % len(errors))
        for error in errors[:100]:
            print("ERROR: " + error)
        if len(errors) > 100:
            print("... %d additional issue(s) omitted" % (len(errors) - 100))
        return 1

    print("PASS: all explicit base_typeattr expressions resolve safely")
    print("PASS: no restricted base attribute includes its excluded types")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
