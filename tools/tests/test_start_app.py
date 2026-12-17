# Copyright 2026 Bold Minds
"""Unit tests for tools/start_app.py: each case of start_app_cases.json in a fresh folder, `chores`.

A case's app is its groups' files, each the standard's file with the names filled in, its files of its own as they
were, and its fixtures as start_app_files/ holds them, written out in full: compose.yaml, and the files that take the
module's name. No file is left with a placeholder.
"""

import contextlib
import functools
import io
import json
import re
import shlex
import shutil
import subprocess  # ruff: ignore[suspicious-subprocess-import]: runs git, never a shell
import tempfile
import unittest
from pathlib import Path

from tools import start_app

HERE = Path(__file__).parent
STANDARD = HERE.parent.parent / "standard"
CASES = json.loads((HERE / "start_app_cases.json").read_text(encoding="utf-8"))
GROUPS = CASES["groups"]
FIXTURES = HERE / "start_app_files"
GIT = shutil.which("git") or "git"
PLACEHOLDER = re.compile(r"__[A-Z]+__")


def run(root: Path, command: str) -> tuple[int, str]:
    """Run main() on the folder with the command line's flags; gives the exit code and the print, less the folder."""
    printed = io.StringIO()
    with contextlib.redirect_stdout(printed):
        code = start_app.main([str(root), *shlex.split(command)])
    return code, printed.getvalue().replace(str(root), "<root>")


def there(root: Path) -> dict[str, str]:
    """Read every file in the folder, the hidden ones too, but not git's own."""
    files = (path for path in root.rglob("*") if path.is_file() and ".git" not in path.relative_to(root).parts[:1])
    return {path.relative_to(root).as_posix(): path.read_text(encoding="utf-8") for path in files}


def executables(root: Path) -> list[str]:
    """Name each file in the folder that runs, but not git's own."""
    files = (path for path in root.rglob("*") if path.is_file() and ".git" not in path.relative_to(root).parts[:1])
    return sorted(path.relative_to(root).as_posix() for path in files if path.stat().st_mode & 0o111)


def standard(source: str, names: dict[str, str]) -> str:
    """Give a file of the standard with each name in its placeholder's place."""
    text = (STANDARD / source).read_text(encoding="utf-8")
    return functools.reduce(lambda held, pair: held.replace(*pair), names.items(), text)


class TestMain(unittest.TestCase):
    """main() puts the standard into the app and prints a line for each file, or one line that says why not."""

    def fresh(self, case: dict) -> Path:
        """Make the app's folder, its git as the case runs it, and its files of its own."""
        root = Path(self.enterContext(tempfile.TemporaryDirectory())) / "chores"
        root.mkdir()
        for git in case["git"]:
            subprocess.run([GIT, "-C", str(root), *git], check=True)  # ruff: ignore[subprocess-without-shell-equals-true]
        for name, text in case["before"].items():
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            (root / name).write_text(text, encoding="utf-8")
        return root

    def test_main_succeeds(self) -> None:
        """Each file of the standard is added with its names, or kept as it was; compose.yaml gets each service."""
        for name, case in CASES["succeeds"].items():
            with self.subTest(name):
                # Arrange
                root = self.fresh(case)
                earlier = [run(root, command) for command in case["runs"]]

                # Act
                result = run(root, case["run"])

                # Assert
                made = {
                    path: standard(source, case["fill"] | GROUPS[group]["fill"])
                    for group in case["groups"]
                    for path, source in GROUPS[group]["files"].items()
                }
                fixtures = {
                    path: (FIXTURES / name).read_text(encoding="utf-8") for path, name in case["fixtures"].items()
                }
                after = made | case["before"] | fixtures
                self.assertEqual([code for code, _ in earlier], [0] * len(case["runs"]))
                self.assertEqual(result, (0, "".join(f"{line}\n" for line in case["prints"])))
                self.assertEqual(there(root), after)
                self.assertEqual(PLACEHOLDER.findall("".join(there(root).values())), [])
                self.assertEqual(executables(root), CASES["executable"])

    def test_main_fails(self) -> None:
        """One line says what is wrong, and no file is written."""
        for name, case in CASES["fails"].items():
            with self.subTest(name):
                # Arrange
                root = self.fresh(case)

                # Act
                result = run(root, case["run"])

                # Assert
                self.assertEqual((result, there(root)), ((1, f"{case['prints']}\n"), case["before"]))

    def test_main_fails_with_a_folder_it_cannot_write(self) -> None:
        """One line names the file it couldn't write."""
        # Arrange
        root = self.fresh({"git": [["init", "-q"]], "before": {}})
        root.chmod(0o500)
        self.addCleanup(root.chmod, 0o700)

        # Act
        result = run(root, "--program chores-program")

        # Assert
        self.assertEqual((result, there(root)), ((1, "start-app: <root>/.dockerignore: Permission denied\n"), {}))


if __name__ == "__main__":
    unittest.main()
