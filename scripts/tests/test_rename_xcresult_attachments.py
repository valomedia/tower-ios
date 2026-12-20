"""Check that exported screenshots have readable, unique checkpoint names."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "rename-xcresult-attachments.py"
UUID = "01234567-89ab-cdef-0123-456789abcdef"


class RenameScreenshotsTests(unittest.TestCase):
    def test_renames_checkpoint_and_preserves_failure_screenshot(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            (directory / "checkpoint.png").write_bytes(b"checkpoint")
            (directory / "failure.png").write_bytes(b"failure")
            (directory / "export.log").write_text(
                f'File: checkpoint.png, suggested name: "signup-01-required-fields_0_{UUID}.png"\n'
                f'File: failure.png, suggested name: "Failure - testSignup_1_{UUID}.png"\n',
                encoding="utf-8",
            )
            result = subprocess.run([sys.executable, str(SCRIPT), str(directory)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual((directory / "signup-01-required-fields.png").read_bytes(), b"checkpoint")
            self.assertEqual((directory / "failure.png").read_bytes(), b"failure")

    def test_rejects_missing_checkpoints(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            (directory / "failure.png").write_bytes(b"failure")
            (directory / "export.log").write_text(
                f'File: failure.png, suggested name: "Failure - testSignup_0_{UUID}.png"\n',
                encoding="utf-8",
            )
            result = subprocess.run([sys.executable, str(SCRIPT), str(directory)], capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("No named checkpoint screenshots", result.stderr)

    def test_rejects_duplicate_checkpoint_names(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            (directory / "first.png").write_bytes(b"first")
            (directory / "second.png").write_bytes(b"second")
            (directory / "export.log").write_text(
                f'File: first.png, suggested name: "retry-01-backend-unavailable_0_{UUID}.png"\n'
                f'File: second.png, suggested name: "retry-01-backend-unavailable_1_{UUID}.png"\n',
                encoding="utf-8",
            )
            result = subprocess.run([sys.executable, str(SCRIPT), str(directory)], capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Duplicate screenshot name", result.stderr)


if __name__ == "__main__":
    unittest.main()
