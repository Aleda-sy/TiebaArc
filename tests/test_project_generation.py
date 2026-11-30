import pathlib
import re
import subprocess
import sys
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[1]


class ProjectGenerationTests(unittest.TestCase):
    def test_generator_includes_swift_test_sources(self):
        result = subprocess.run(
            [sys.executable, str(ROOT / "scripts/gen_project.py")],
            cwd=ROOT,
            check=True,
            capture_output=True,
            text=True,
        )

        self.assertIn('os.path.join(ROOT, "tests")',
                      (ROOT / "scripts/gen_project.py").read_text())
        self.assertRegex(result.stdout, re.compile(r"测试 \d+ 个"))
        project = (ROOT / "TiebaArc.xcodeproj/project.pbxproj").read_text()
        self.assertIn("P40PhotoShareTests.swift", project)
        self.assertIn("P58ForumHistoryAndSortTests.swift", project)
        self.assertIn("NetworkSmokeTests.swift", project)

    def test_ci_builds_with_current_xcode_without_running_offline_tests(self):
        dev_workflow = (ROOT / ".github/workflows/dev-build.yml").read_text()
        release_workflow = (ROOT / ".github/workflows/release-build.yml").read_text()
        test_script = (ROOT / "scripts/test_offline.sh").read_text()
        build_script = (ROOT / "scripts/build_ipa.sh").read_text()

        for workflow in (dev_workflow, release_workflow):
            self.assertIn("runs-on: xcode-27", workflow)
            self.assertIn("python3 scripts/gen_project.py", workflow)
            self.assertNotIn("./scripts/test_offline.sh", workflow)
        self.assertIn("./scripts/build_ipa.sh", dev_workflow)
        self.assertIn("./scripts/build_ipa.sh", release_workflow)
        self.assertIn("simctl list devices available --json", test_script)
        self.assertIn('"iPhone" in d.get("name", "")', test_script)
        self.assertNotIn("iPhone 17", test_script)
        self.assertNotIn("-sdk ", build_script)
        self.assertNotIn("iphoneos26", build_script)
        self.assertNotIn("iOS 26.5", build_script)
        self.assertIn("generic/platform=iOS", build_script)


if __name__ == "__main__":
    unittest.main()
