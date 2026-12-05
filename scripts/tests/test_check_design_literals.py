"""Bite tests for scripts/check-design-literals.py.

Each case writes doctored Swift files under a temp `--root` and runs the guard
as a subprocess. The one no-argument case reads the real tree and must stay
green.
"""

import os
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SCRIPT = os.path.join(REPO_ROOT, 'scripts', 'check-design-literals.py')


class CheckDesignLiteralsTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = self._tmp.name

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def swift(self, rel: str, text: str) -> None:
        path = os.path.join(self.root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8') as handle:
            handle.write(text + '\n')

    def run_guard(self) -> subprocess.CompletedProcess:
        return subprocess.run(
            [sys.executable, SCRIPT, '--root', self.root], capture_output=True, text=True
        )

    def assertPasses(self) -> None:
        result = self.run_guard()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def assertFails(self, needle: str = '') -> None:
        result = self.run_guard()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn('::error::design-literals:', result.stdout)
        self.assertIn(needle, result.stdout)

    def test_fixed_point_size_fails(self) -> None:
        self.swift('Holdings/Card.swift', 'Text("x").font(.system(size: 9))')
        self.assertFails('Holdings/Card.swift:1')

    def test_numeric_radius_fails(self) -> None:
        self.swift('Holdings/Card.swift', 'RoundedRectangle(cornerRadius: 12)')
        self.assertFails('Tokens.Radius')

    def test_token_radius_passes(self) -> None:
        self.swift('Holdings/Card.swift', 'RoundedRectangle(cornerRadius: Tokens.Radius.tile)')
        self.assertPasses()

    def test_named_size_expression_passes(self) -> None:
        self.swift('Design/Logo.swift', 'Text("x").font(.system(size: size * 0.3))')
        self.assertPasses()

    def test_mark_modifier_allowed_only_in_value_chart(self) -> None:
        self.swift('Charts/ValueChart.swift', 'BarMark().cornerRadius(3)')
        self.assertPasses()
        self.swift('Charts/Other.swift', 'BarMark().cornerRadius(3)')
        self.assertFails('Charts/Other.swift:1')

    def test_trend_lights_radius_allowed(self) -> None:
        self.swift('Design/TrendLights.swift', 'RoundedRectangle(cornerRadius: 1)')
        self.assertPasses()

    def test_raw_font_fails_on_a_finished_screen_only(self) -> None:
        self.swift('Options/OptionsView.swift', 'Text("x").font(.caption)')
        self.assertPasses()
        self.swift('Analytics/AnalyticsView.swift', 'Text("x").font(.caption)')
        self.assertFails('Analytics/AnalyticsView.swift:1')

    def test_raw_font_fails_in_settings_view(self) -> None:
        self.swift('Profile/SettingsView.swift', 'Text("x").font(.caption)')
        self.assertFails('Profile/SettingsView.swift:1')

    def test_type_role_font_passes_on_a_finished_screen(self) -> None:
        self.swift('Analytics/AnalyticsView.swift', 'Text("x").font(QuietDesign.TypeRole.caption)')
        self.assertPasses()

    def test_comment_lines_are_ignored(self) -> None:
        self.swift('Analytics/AnalyticsView.swift', '// .font(.caption) and cornerRadius: 12 are banned')
        self.assertPasses()

    def test_real_tree_passes(self) -> None:
        result = subprocess.run([sys.executable, SCRIPT], capture_output=True, text=True, cwd=REPO_ROOT)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == '__main__':
    unittest.main()
