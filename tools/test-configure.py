#!/usr/bin/env python3
"""Exercise the configure entry point and its ordering before core builds."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent.parent


class ConfigureTests(unittest.TestCase):
  def test_missing_core_tools_are_reported_together(self):
    with tempfile.TemporaryDirectory() as directory:
      for name in ("make", "cat"):
        Path(directory, name).symlink_to(shutil.which(name))
      result = subprocess.run(
        ["/bin/sh", str(ROOT / "configure")], capture_output=True, text=True,
        env={"PATH": directory},
      )
    self.assertNotEqual(result.returncode, 0)
    for command in ("bash", "cc", "ar"):
      self.assertIn("missing core build tool: " + command, result.stderr)
    self.assertNotIn("missing core build tool: python3", result.stderr)
    self.assertIn("sudo dnf install", result.stderr)

  def test_multiword_compiler_fails_before_build(self):
    result = subprocess.run(
      ["/bin/sh", str(ROOT / "configure")], capture_output=True, text=True,
      env=dict(os.environ, CC="cc -Wall"),
    )
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("must be one executable path without whitespace: cc -Wall", result.stderr)

  def test_existing_executable_with_whitespace_is_rejected(self):
    with tempfile.TemporaryDirectory() as directory:
      compiler = Path(directory) / "cc tool"
      compiler.symlink_to(shutil.which("true"))
      result = subprocess.run(
        ["/bin/sh", str(ROOT / "configure")], capture_output=True, text=True,
        env=dict(os.environ, CC=str(compiler)),
      )
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("without whitespace", result.stderr)

  def test_core_does_not_require_package_tools_or_unused_defaults(self):
    with tempfile.TemporaryDirectory() as directory:
      for name in ("make", "bash", "selected-cc", "selected-ar"):
        Path(directory, name).symlink_to(shutil.which("true"))
      result = subprocess.run(
        ["/bin/sh", str(ROOT / "configure")], capture_output=True, text=True,
        env={"PATH": directory, "CC": "selected-cc", "AR": "selected-ar"},
      )
      packages = subprocess.run(
        ["/bin/sh", str(ROOT / "configure"), "--packages"],
        capture_output=True, text=True,
        env={"PATH": directory, "CC": "selected-cc", "AR": "selected-ar"},
      )
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertNotEqual(packages.returncode, 0)
    self.assertIn("missing core build tool: python3", packages.stderr)

  def test_failed_preflight_precedes_bootstrap_and_clean_in_parallel_make(self):
    for target in ("build", "build-safe", "packages"):
      with self.subTest(target=target):
        result = subprocess.run(
          [shutil.which("make"), "-j4", target, "CC=x2c-missing-cc",
           "AR=x2c-missing-ar"], cwd=ROOT, capture_output=True, text=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing core build tool: x2c-missing-cc", result.stderr)
        self.assertIn("missing core build tool: x2c-missing-ar", result.stderr)
        self.assertNotIn("-C bootstrap", result.stdout)
        self.assertNotIn("-C builds", result.stdout)


class ConfigureHookTests(unittest.TestCase):
  def setUp(self):
    temporary = tempfile.TemporaryDirectory(prefix="x2c-configure-hooks-")
    self.addCleanup(temporary.cleanup)
    self.directory = Path(temporary.name)
    self.root = self.directory / "checkout"
    (self.root / "etc").mkdir(parents=True)
    for name in ("Makefile", "configure", "etc/make-command.mk",
                 "etc/help.mk", "etc/branch.mk", "etc/build-config.mk",
                 "etc/build-mode"):
      shutil.copy2(ROOT / name, self.root / name)
    self.env = dict(os.environ, GIT_CONFIG_NOSYSTEM="1",
                    GIT_CONFIG_GLOBAL=str(self.directory / "global-config"))

  def command(self, arguments, root=None):
    result = subprocess.run(arguments, cwd=root or self.root, env=self.env,
                            capture_output=True, text=True)
    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
    return result

  def ordinary_commands(self):
    # Keep the real prerequisite edges, but avoid compiling or installing.
    # configure still runs its actual recipe in this temporary repository.
    (self.root / "probe.mk").write_text(
      "bootstrap-ready build build-safe commands install uninstall dist:\n\t@:\n")
    for target in ("configure", "build", "build-safe", "install", "uninstall", "dist"):
      with self.subTest(target=target):
        before = (self.root / ".git/config").read_bytes()
        self.command(["make", "-f", "Makefile", "-f", "probe.mk", target])
        self.assertEqual((self.root / ".git/config").read_bytes(), before)

  def test_ordinary_commands_leave_unset_hooks_path_and_default_hook(self):
    self.command(["git", "init", "-q"])
    self.ordinary_commands()
    hook = self.root / ".git/hooks/pre-push"
    hook.write_text("#!/bin/sh\nexit 0\n")
    hook.chmod(0o755)
    self.ordinary_commands()
    self.assertEqual(
      self.command(["git", "rev-parse", "--git-path", "hooks/pre-push"])
          .stdout.strip(), ".git/hooks/pre-push")
    self.assertEqual(hook.read_text(), "#!/bin/sh\nexit 0\n")

  def test_ordinary_commands_preserve_configured_hooks_paths(self):
    self.command(["git", "init", "-q"])
    for scope, hooks in (("--local", "tools/hooks"),
                         ("--local", "custom-hooks"), ("--local", ""),
                         ("--global", "global-hooks")):
      with self.subTest(scope=scope, hooks=hooks):
        self.command(["git", "config", scope, "core.hooksPath", hooks])
        self.ordinary_commands()
        configured = self.command(["git", "config", scope, "--get",
                                   "core.hooksPath"]).stdout.rstrip("\n")
        effective = self.command(["git", "config", "--get",
                                  "core.hooksPath"]).stdout.rstrip("\n")
        self.command(["git", "config", scope, "--unset", "core.hooksPath"])
        self.assertEqual(configured, hooks)
        self.assertEqual(effective, hooks)

  def test_configure_preserves_shared_worktree_hooks_path(self):
    self.command(["git", "init", "-q"])
    self.command(["git", "add", "."])
    self.command(["git", "-c", "user.name=Fixture", "-c",
                  "user.email=fixture@example.invalid", "commit", "-qm",
                  "fixture"])
    self.command(["git", "config", "core.hooksPath", "custom-hooks"])
    worktree = self.directory / "linked-worktree"
    self.command(["git", "worktree", "add", "-q", "--detach", str(worktree)])
    self.command(["make", "configure"], root=worktree)
    self.assertEqual(
      self.command(["git", "config", "--get",
                    "core.hooksPath"]).stdout.strip(), "custom-hooks")

  def test_source_archive_configure_needs_no_git_repository(self):
    self.command(["make", "configure"])
    self.assertFalse((self.root / ".git").exists())
    self.assertFalse((self.directory / "global-config").exists())


if __name__ == "__main__":
  unittest.main()
