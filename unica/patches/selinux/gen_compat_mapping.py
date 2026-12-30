#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Reject unsafe cross-version SELinux mapping generation."""

import shutil
import sys
from pathlib import Path


def main():
    if len(sys.argv) < 6:
        raise SystemExit(
            "Usage: gen_compat_mapping.py <base.cil> <out.cil> "
            "<base_ver> <vendor_ver> <plat_pub_versioned.cil>"
        )

    base, output, base_version, vendor_version, pub = sys.argv[1:6]

    for path in (base, pub):
        if not Path(path).is_file():
            raise SystemExit(f"ERROR: required input file missing: {path}")

    if base_version != vendor_version:
        raise SystemExit(
            "ERROR: refusing cross-version SELinux mapping generation: "
            f"{base_version} -> {vendor_version}. "
            "An exact-version mapping is required."
        )

    source = Path(base)
    destination = Path(output)

    if not source.is_file() or source.stat().st_size == 0:
        raise SystemExit(f"ERROR: source mapping is missing or empty: {base}")

    if not Path(pub).stat().st_size:
        raise SystemExit(f"ERROR: public policy is empty: {pub}")

    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)

    if destination.stat().st_size == 0:
        destination.unlink(missing_ok=True)
        raise SystemExit("ERROR: copied mapping is empty")

    print(
        f"PASS: exact-version mapping accepted "
        f"({base_version}); no cross-version aliases generated"
    )


if __name__ == "__main__":
    main()
