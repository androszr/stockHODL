/**
 * Design-token codegen: `src/styles/tokens.css` → `Tokens.swift` (plan C0).
 *
 * Non-negotiable #2 says `tokens.css` is the ONLY file in this repo allowed a
 * color literal. A native client is a second renderer of the same design
 * system, and hand-copying thirty OKLCH triples into Swift would break that
 * rule on day one and then drift quietly forever. So the Swift is generated
 * from the CSS, committed, and checked by the same CI job that guards the API
 * contracts.
 *
 * The `--radius-*` lengths (px) in `:root` are emitted too, as `Tokens.Radius`;
 * a length does not theme, so one in the light block is refused.
 *
 * What is emitted is the OKLCH triple, NOT an RGB approximation. The
 * conversion happens at runtime in `ios/StockHODL/Design/OKLCH.swift`, for two
 * reasons: the generator stays a dumb extractor with no color science in it,
 * and the phone renders into Display P3 exactly as the OKLCH source intends,
 * instead of being handed a pre-flattened sRGB value that would visibly
 * desaturate the gain green.
 *
 * One exception to "no color science in the generator": the launch screen runs
 * no code, so `UILaunchScreen` can only name a `.colorset` in an asset catalog,
 * and that holds RGB. The generator therefore also writes
 * `ios/StockHODL/Assets.xcassets/LaunchBackground.colorset/Contents.json` from
 * `--surface-0` (Display P3, matching `Color+Tokens.swift`). It is still
 * generated, never authored — do not edit it by hand;
 * `src/lib/design/launch-colorset.test.ts` fails if it drifts from the CSS.
 *
 * Run: `pnpm tokens:gen` (optionally `--source <css> --out <swift>` for a
 * fixture; under `node --import tsx`, to read the TS converter)
 */

import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

import { oklchToDisplayP3 } from '../src/lib/design/oklch.ts';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const SOURCE = join(ROOT, 'src/styles/tokens.css');
const OUT_DIR = join(ROOT, 'ios/StockHODLShared/Generated');
const OUT_FILE = join(OUT_DIR, 'Tokens.swift');
const LAUNCH_DIR = join(ROOT, 'ios/StockHODL/Assets.xcassets/LaunchBackground.colorset');
const LAUNCH_FILE = join(LAUNCH_DIR, 'Contents.json');

/**
 * Only Layer 1 is a source of values. Layer 2 (`@theme inline`) maps them onto
 * Tailwind utility names and holds nothing but `var()` indirection and a font
 * stack — reading it would produce tokens whose value is the string
 * "var(--surface-0)".
 */
function block(css, selector) {
  const start = css.indexOf(selector);
  if (start === -1) throw new Error(`No \`${selector}\` block in tokens.css`);
  const open = css.indexOf('{', start);
  const close = css.indexOf('\n}', open);
  if (open === -1 || close === -1) throw new Error(`Unterminated \`${selector}\` block`);
  return css.slice(open + 1, close);
}

/**
 * `--surface-0: oklch(0.16 0.011 260);` → colors `['surface-0', [0.16, 0.011, 260]]`
 * `--radius-tile: 12px;` → lengths `['radius-tile', 12]`
 *
 * A length does not theme, so it is accepted in `:root` only (`allowLengths`).
 */
function parseTokens(body, selector, allowLengths) {
  const tokens = new Map();
  const lengths = new Map();
  const declaration = /--([a-z0-9-]+)\s*:\s*([^;]+);/gi;

  for (const [, name, rawValue] of body.matchAll(declaration)) {
    const value = rawValue.trim();
    const length = value.match(/^(\d+(?:\.\d+)?)px$/);
    if (length) {
      if (!allowLengths) {
        throw new Error(
          `\`--${name}\` in \`${selector}\` is a length (\`${value}\`); a length does not theme. ` +
            'Declare it in :root only.',
        );
      }
      lengths.set(name, Number(length[1]));
      continue;
    }
    const oklch = value.match(
      /^oklch\(\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\)$/i,
    );
    if (!oklch) {
      // Loud rather than skipped: a token in a format this script does not
      // understand is a token the phone would silently not have.
      throw new Error(
        `\`--${name}\` in \`${selector}\` is \`${value}\`, which is neither a plain oklch() triple nor a px length. ` +
          'Teach this script the new format, or the iOS client loses the token.',
      );
    }
    tokens.set(name, oklch.slice(1, 4).map(Number));
  }

  if (tokens.size === 0) throw new Error(`No tokens found in \`${selector}\``);
  return { colors: tokens, lengths };
}

/** `surface-0` → `surface0`, `text-primary` → `textPrimary`. */
function swiftName(cssName) {
  return cssName.replace(/-([a-z0-9])/g, (_, char) => char.toUpperCase());
}

function literal([l, c, h]) {
  return `OKLCH(l: ${l}, c: ${c}, h: ${h})`;
}

function colorEntry(triple, dark) {
  const { red, green, blue } = oklchToDisplayP3(triple);
  const entry = {
    ...(dark ? { appearances: [{ appearance: 'luminosity', value: 'dark' }] } : {}),
    color: {
      'color-space': 'display-p3',
      components: {
        alpha: '1.000',
        blue: blue.toFixed(4),
        green: green.toFixed(4),
        red: red.toFixed(4),
      },
    },
    idiom: 'universal',
  };
  return entry;
}

/** `--source <css>` and `--out <swift>` let a test run this over a fixture. */
function argument(flag) {
  const index = process.argv.indexOf(flag);
  return index === -1 ? undefined : process.argv[index + 1];
}

function main() {
  const source = argument('--source');
  const outFile = argument('--out') ?? OUT_FILE;
  const css = readFileSync(source ?? SOURCE, 'utf8');

  const { colors: dark, lengths: radii } = parseTokens(block(css, ':root {'), ':root', true);
  const { colors: light } = parseTokens(
    block(css, ":root[data-theme='light']"),
    ":root[data-theme='light']",
    false,
  );

  const missing = [...dark.keys()].filter((name) => !light.has(name));
  if (missing.length) {
    // A token defined only in dark would render as dark-on-white in light
    // mode. The CSS cascade hides this (light inherits from :root); Swift has
    // no cascade, so the generator has to be the one to notice.
    throw new Error(
      `Defined for dark but not for light: ${missing.join(', ')}. ` +
        'Add the light value to tokens.css, or the iOS client has no light variant.',
    );
  }

  const extra = [...light.keys()].filter((name) => !dark.has(name));
  if (extra.length) throw new Error(`Defined for light but not for dark: ${extra.join(', ')}`);

  const lines = [
    '//',
    '// GENERATED FILE — DO NOT EDIT.',
    '//',
    '// Source of truth: src/styles/tokens.css.',
    '// Regenerate:      pnpm tokens:gen',
    '//',
    '// Non-negotiable #2: tokens.css is the only file allowed a color literal.',
    '// This file is the iOS half of that rule — generated, never authored. CI',
    '// regenerates it and fails on `git diff --exit-code`.',
    '//',
    '// Values are OKLCH, exactly as the CSS states them. The conversion to a',
    '// renderable color lives in Design/OKLCH.swift. The `--radius-*` lengths',
    '// are emitted too, as `Tokens.Radius` (CGFloat).',
    '//',
    '',
    'import Foundation',
    '',
    '/// A design token: the same hue in both schemes, never one value with a',
    '/// runtime `if`. Which one applies is the renderer\'s decision, not the',
    '/// token\'s.',
    'struct DesignToken: Equatable, Sendable {',
    '    let dark: OKLCH',
    '    let light: OKLCH',
    '',
    '    func value(for scheme: TokenScheme) -> OKLCH {',
    '        switch scheme {',
    '        case .dark: return dark',
    '        case .light: return light',
    '        }',
    '    }',
    '}',
    '',
    '/// Deliberately not `SwiftUI.ColorScheme`: this file stays free of UI',
    '/// framework imports so the token table can be unit-tested anywhere.',
    'enum TokenScheme: Sendable {',
    '    case dark',
    '    case light',
    '}',
    '',
    'enum Tokens {',
  ];

  for (const [name, darkValue] of dark) {
    lines.push(
      `    static let ${swiftName(name)} = DesignToken(`,
      `        dark: ${literal(darkValue)},`,
      `        light: ${literal(light.get(name))}`,
      '    )',
    );
  }

  lines.push(
    '',
    '    /// Every token, for the gamut test in StockHODLTests. A token that is',
    '    /// added to the CSS and not to this list would go unchecked.',
    '    static let all: [(name: String, token: DesignToken)] = [',
    ...[...dark.keys()].map((name) => `        ("${name}", ${swiftName(name)}),`),
    '    ]',
  );

  const stray = [...radii.keys()].filter((name) => !name.startsWith('radius-'));
  if (stray.length) {
    throw new Error(
      `Length token(s) \`--${stray.join(', --')}\` are not \`--radius-*\`; this script only emits radii.`,
    );
  }
  const radiusTokens = [...radii].filter(([name]) => name.startsWith('radius-'));
  if (radiusTokens.length) {
    lines.push(
      '',
      '    /// Corner radii from the `--radius-*` lengths. Not a `DesignToken`: a',
      '    /// length does not theme, and these stay out of `all` (colours only).',
      '    enum Radius {',
      ...radiusTokens.map(
        ([name, value]) =>
          `        static let ${swiftName(name.slice('radius-'.length))}: CGFloat = ${value}`,
      ),
      '    }',
    );
  }

  lines.push('}', '');

  mkdirSync(dirname(outFile), { recursive: true });
  writeFileSync(outFile, lines.join('\n'));

  console.log(`Wrote ${dark.size} tokens to ${outFile.replace(`${ROOT}/`, '')}`);
  // A fixture run (--source) writes the Swift file only; the launch colorset
  // belongs to the real tree.
  if (source) return;

  const launch = {
    colors: [
      colorEntry(light.get('surface-0'), false),
      colorEntry(dark.get('surface-0'), true),
    ],
    info: { author: 'xcode', version: 1 },
  };
  mkdirSync(LAUNCH_DIR, { recursive: true });
  writeFileSync(LAUNCH_FILE, `${JSON.stringify(launch, null, 2).replace(/": /g, '" : ')}\n`);
  console.log(`Wrote the launch background to ${LAUNCH_FILE.replace(`${ROOT}/`, '')}`);
}

main();
