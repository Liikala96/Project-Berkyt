import importlib.util
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SELINUX_DIR = Path(__file__).resolve().parent
GENERATOR_PATH = SELINUX_DIR / "gen_compat_mapping.py"
AUDIT_PATH = SELINUX_DIR / "fix_legacy_mapping.py"

spec = importlib.util.spec_from_file_location("gen_compat_mapping", GENERATOR_PATH)
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)


class GeneratorTests(unittest.TestCase):
    def
test_synthetic_base_attribute_is_not_auto_mapped(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = root / "31.0.cil"
            pub = root / "plat_pub_versioned.cil"
            platform = root / "plat_sepolicy.cil"
            output = root / "30.0.cil"

            base.write_text("", encoding="utf-8")
            pub.write_text(
                "(typeattribute base_typeattr_7_30_0)\n"
                "(typeattributeset base_typeattr_7_30_0 "
                "((and (file_type) ((not (exec_type))))))\n"
                "(typeattribute public_attr_30_0)\n",
                encoding="utf-8",
            )
            platform.write_text(
                "(typeattribute base_typeattr_7)\n"
                "(typeattribute public_attr)\n",
                encoding="utf-8",
            )

            stats = generator.generate_mapping(
                base, output, "31.0", "30.0", pub, [platform]
            )
            result = output.read_text(encoding="utf-8")

            self.assertNotIn(
                "(typeattributeset base_typeattr_7_30_0 (base_typeattr_7))",
                result,
            )
            self.assertIn(
                "(typeattributeset public_attr_30_0 (public_attr))",
                result,
            )
            self.assertEqual(stats["skipped_internal"], 1)
            self.assertEqual(stats["added"], 1)
             def 
        test_hyphenated_identifier_is_auto_mapped(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = root / "31.0.cil"
            pub = root / "plat_pub_versioned.cil"
            platform = root / "plat_sepolicy.cil"
            output = root / "30.0.cil"

            base.write_text("", encoding="utf-8")
            pub.write_text(
                "(typeattribute sec-ril_30_0)\n",
                encoding="utf-8",
            )
            platform.write_text(
                "(typeattribute sec-ril)\n",
                encoding="utf-8",
            )

            stats = generator.generate_mapping(
                base, output, "31.0", "30.0", pub, [platform]
            )
            result = output.read_text(encoding="utf-8")

            self.assertIn(
                "(typeattributeset sec-ril_30_0 (sec-ril))",
                result,
            )
            self.assertEqual(stats["added"], 1)
            self.assertEqual(stats["unmapped"], [])
            def 
        test_hyphenated_identifier_does_not_match_partial_name(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            base = root / "31.0.cil"
            pub = root / "plat_pub_versioned.cil"
            platform = root / "plat_sepolicy.cil"
            output = root / "30.0.cil"

            base.write_text("", encoding="utf-8")
            pub.write_text(
                "(typeattribute DMM-daemon_30_0)\n",
                encoding="utf-8",
            )
            platform.write_text(
                "(typeattribute daemon)\n",
                encoding="utf-8",
            )

            stats = generator.generate_mapping(
                base, output, "31.0", "30.0", pub, [platform]
            )
            result = output.read_text(encoding="utf-8")

            self.assertNotIn(
                "(typeattributeset DMM-daemon_30_0 (daemon))",
                result,
            )
            self.assertEqual(stats["added"], 0)
            self.assertIn("DMM-daemon_30_0", stats["unmapped"])


class AuditTests(unittest.TestCase):
    def run_audit(self, root, with_bad_alias):
        pub = root / "pub.cil"
        mapping = root / "mapping.cil"
        platform = root / "platform.cil"
        vendor = root / "vendor.cil"

        pub.write_text(
            "(typeattribute base_typeattr_1_30_0)\n"
            "(typeattributeset base_typeattr_1_30_0 "
            "((and (coredomain) ((not (init_30_0))))))\n"
            "(typeattribute init_30_0)\n",
            encoding="utf-8",
        )
        mapping.write_text(
            "(typeattributeset init_30_0 (init))\n"
            + (
                "(typeattributeset base_typeattr_1_30_0 "
                "(base_typeattr_1))\n"
                if with_bad_alias else ""
            ),
            encoding="utf-8",
        )
        platform.write_text(
            "(type init)\n"
            "(type allowed_domain)\n"
            "(typeattribute coredomain)\n"
            "(typeattributeset coredomain (init allowed_domain))\n"
            "(typeattribute base_typeattr_1)\n"
            "(typeattributeset base_typeattr_1 (init allowed_domain))\n",
            encoding="utf-8",
        )
        vendor.write_text("(type vendor_file)\n", encoding="utf-8")

        return subprocess.run(
            [
                sys.executable,
                str(AUDIT_PATH),
                str(pub),
                str(mapping),
                str(platform),
                str(vendor),
            ],
            capture_output=True,
            text=True,
            check=False,
        )

    def test_audit_accepts_restricted_expression_without_alias(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = self.run_audit(Path(tmp), False)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_audit_rejects_base_attribute_alias(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = self.run_audit(Path(tmp), True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Unsafe generated mapping entry", result.stdout)


if __name__ == "__main__":
    unittest.main()
