#!/usr/bin/env python3
"""Refuse a fixed font size, a numeric corner radius, or a raw text style.

Convention #2's spirit, for layout: `src/styles/tokens.css` is the one source
of colours AND radii (`Tokens.Radius.*`, generated), and
`QuietDesign.TypeRole` is the one set of text sizes, every one a system text
style that grows with the phone's text-size setting. Three rules, each
reported as `file:line` with a reason, exit 1 on any hit:

1. `.system(size: <number>` — a fixed point size never scales with Dynamic
   Type. (`TickerLogo`'s `size * 0.3` and `TradeMarkGlyph.size` are named
   expressions, not numeric literals, and are not matched.)
2. `cornerRadius: <number>` or `.cornerRadius(<number>` — a radius is
   `Tokens.Radius.*`. Allowlisted BY FILE NAME, never by directory:
   `Design/TrendLights.swift` (a 2pt indicator bar is geometry) and, for the
   `.cornerRadius(` Swift Charts mark modifier only, `Charts/ValueChart.swift`.
3. In the finished screens (`TYPE_ROLE_DIRS`), every `.font(` must be
   `.font(QuietDesign.TypeRole.` — a raw text style there is drift back to two
   type systems. A later screen joins the list when it is migrated.

Comment-only lines are ignored. Plain stdlib; pass `--root <dir>` to run it
against a doctored tree (that is how its bite is tested).
"""

import argparse
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_ROOT = os.path.join(REPO_ROOT, 'ios', 'StockHODL')

TYPE_ROLE_DIRS = (
    'Instrument/',
    'Analytics/',
    'Dividends/',
    'DayReport/',
    'Performance/',
    'Profile/SettingsView.swift',
)

# Allowlist BY FILE NAME (relative to the root), one file wide.
LITERAL_RADIUS_FILES = ('Design/TrendLights.swift',)
MARK_MODIFIER_FILES = ('Charts/ValueChart.swift',)

FIXED_SIZE = re.compile(r'\.system\(\s*size:\s*[0-9]')
RADIUS_ARGUMENT = re.compile(r'cornerRadius:\s*[0-9]')
RADIUS_MODIFIER = re.compile(r'\.cornerRadius\(\s*[0-9]')
FONT_CALL = re.compile(r'\.font\(')
ROLE_FONT_CALL = re.compile(r'\.font\(\s*QuietDesign\.TypeRole\.')


def swift_files(root: str):
    for folder, _, names in os.walk(root):
        for name in sorted(names):
            if name.endswith('.swift'):
                path = os.path.join(folder, name)
                yield path, os.path.relpath(path, root).replace(os.sep, '/')


def in_role_dirs(rel: str) -> bool:
    return any(rel == entry or (entry.endswith('/') and rel.startswith(entry)) for entry in TYPE_ROLE_DIRS)


def check(root: str) -> tuple[list[str], dict[str, int]]:
    hits: list[str] = []
    counts = {'fixed font sizes': 0, 'numeric corner radii': 0, 'raw fonts on finished screens': 0}

    for path, rel in swift_files(root):
        with open(path, encoding='utf-8') as handle:
            lines = handle.read().splitlines()
        for number, line in enumerate(lines, start=1):
            if line.lstrip().startswith('//'):
                continue
            where = f'{rel}:{number}'

            if FIXED_SIZE.search(line):
                counts['fixed font sizes'] += 1
                hits.append(f'{where}: a fixed point size never scales with Dynamic Type; use a QuietDesign.TypeRole')

            if rel not in LITERAL_RADIUS_FILES:
                modifier_ok = rel in MARK_MODIFIER_FILES
                if RADIUS_ARGUMENT.search(line) or (RADIUS_MODIFIER.search(line) and not modifier_ok):
                    counts['numeric corner radii'] += 1
                    hits.append(f'{where}: a corner radius is Tokens.Radius.*, never a number')

            if in_role_dirs(rel) and FONT_CALL.search(line) and not ROLE_FONT_CALL.search(line):
                counts['raw fonts on finished screens'] += 1
                hits.append(f'{where}: use .font(QuietDesign.TypeRole.<role>) on this screen, not a raw text style')

    return hits, counts


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--root', default=DEFAULT_ROOT, help='the Swift source root to scan')
    args = parser.parse_args()

    if not os.path.isdir(args.root):
        print(f'::error::design-literals: no such directory: {args.root}')
        return 1

    hits, counts = check(args.root)
    for hit in hits:
        print(f'::error::design-literals: {hit}')
    if hits:
        return 1

    print(', '.join(f'{count} {label}' for label, count in counts.items()))
    return 0


if __name__ == '__main__':
    sys.exit(main())
