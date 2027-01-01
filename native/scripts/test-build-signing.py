#!/usr/bin/env python3
"""Check signing selection without building, signing, installing or touching launchctl."""
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).with_name("build-app.sh")
ORIGINAL = "Apple Development: Michael Cann (4BAC88BW64)"
PERSONAL = "Apple Development: Example Person (PERSONAL01)"


class SigningSelectionTests(unittest.TestCase):
    def run_script(self, identities, *args):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            security = root / "security"
            security.write_text('#!/bin/bash\nprintf "%s\\n" "$TEST_SIGNING_LIST"\n')
            security.chmod(0o755)
            swift = root / "swift"
            swift.write_text('#!/bin/bash\necho BUILD_REACHED\nexit 73\n')
            swift.chmod(0o755)
            env = dict(os.environ, PATH=f'{root}:{os.environ["PATH"]}',
                       TEST_SIGNING_LIST="\n".join(f'  {i}) {"A" * 40} "{name}"' for i, name in enumerate(identities, 1)))
            return subprocess.run(["bash", str(SCRIPT), *args], env=env, capture_output=True, text=True)

    def test_default_still_requires_original_identity(self):
        self.assertEqual(self.run_script([PERSONAL]).returncode, 1)
        self.assertEqual(self.run_script([ORIGINAL]).returncode, 73)

    def test_personal_uses_single_identity(self):
        result = self.run_script([PERSONAL], "--personal")
        self.assertEqual(result.returncode, 73, result.stderr)
        self.assertIn(PERSONAL, result.stdout)

    def test_personal_missing_certificate_stops_before_build(self):
        result = self.run_script([], "--personal")
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("BUILD_REACHED", result.stdout)
        named = self.run_script([], "--personal", PERSONAL)
        self.assertIn("isn't available", named.stderr)

    def test_multiple_identities_need_explicit_selection(self):
        result = self.run_script([ORIGINAL, PERSONAL], "--personal")
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("BUILD_REACHED", result.stdout)
        self.assertEqual(self.run_script([ORIGINAL, PERSONAL], "--personal", PERSONAL).returncode, 73)

    def test_unknown_or_ad_hoc_identity_is_rejected(self):
        self.assertEqual(self.run_script([PERSONAL], "--personal", "Unknown").returncode, 1)
        self.assertEqual(self.run_script([PERSONAL], "--personal", "-").returncode, 1)


class ModelInstallTests(unittest.TestCase):
    def test_repairs_partial_model_and_preserves_original(self):
        # Exercise only the model installer, with a tiny local source and no network.
        script = SCRIPT.read_text().split('model="$data_dir/models/$MODEL_NAME"', 1)[1]
        script = script.split('mkdir -p "$HOME/Applications"', 1)[0]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            model = root / "models" / "test.bin"
            model.parent.mkdir()
            model.write_bytes(b"partial")
            source = root / "source.bin"
            source.write_bytes(b"complete")
            env = dict(os.environ, data_dir=directory, model=str(model), BENCHMARK_MODEL=str(source),
                       MODEL_SHA256=hashlib.sha256(source.read_bytes()).hexdigest())
            def install():
                return subprocess.run(["bash", "-euc", "say() { :; }; die() { exit 1; }; " + script],
                                      env=env, capture_output=True, text=True)
            source.write_bytes(b"bad")
            self.assertNotEqual(install().returncode, 0)
            self.assertEqual(model.read_bytes(), b"partial")
            source.write_bytes(b"complete")
            result = install()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(model.read_bytes(), b"complete")
            self.assertEqual([p.read_bytes() for p in model.parent.glob("test.bin.invalid.*")], [b"partial"])
            source.write_bytes(b"bad")
            self.assertEqual(install().returncode, 0)


if __name__ == "__main__":
    unittest.main()
