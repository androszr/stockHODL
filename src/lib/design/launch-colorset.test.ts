import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import { describe, expect, it } from 'vitest';

import { oklchToDisplayP3, type OKLCH } from './oklch';

const ROOT = join(__dirname, '../../..');
const css = readFileSync(join(ROOT, 'src/styles/tokens.css'), 'utf8');
const colorset = JSON.parse(
  readFileSync(
    join(ROOT, 'ios/StockHODL/Assets.xcassets/LaunchBackground.colorset/Contents.json'),
    'utf8',
  ),
) as {
  colors: {
    appearances?: { appearance: string; value: string }[];
    color: { 'color-space': string; components: Record<string, string> };
  }[];
};

function surface0(selector: string): OKLCH {
  const start = css.indexOf(selector);
  const body = css.slice(css.indexOf('{', start), css.indexOf('\n}', start));
  const match = body.match(/--surface-0:\s*oklch\(\s*([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*\)/);
  if (!match) throw new Error(`no --surface-0 in ${selector}`);
  return [Number(match[1]), Number(match[2]), Number(match[3])];
}

const dark = colorset.colors.find((entry) =>
  entry.appearances?.some((a) => a.appearance === 'luminosity' && a.value === 'dark'),
);
const light = colorset.colors.find((entry) => !entry.appearances);

function expectMatches(entry: NonNullable<typeof dark>, source: OKLCH) {
  const expected = oklchToDisplayP3(source);
  const { components } = entry.color;
  expect(Math.abs(Number(components.red) - expected.red)).toBeLessThanOrEqual(0.0005);
  expect(Math.abs(Number(components.green) - expected.green)).toBeLessThanOrEqual(0.0005);
  expect(Math.abs(Number(components.blue) - expected.blue)).toBeLessThanOrEqual(0.0005);
}

describe('LaunchBackground.colorset', () => {
  it('has a default (light) entry and a luminosity: dark entry', () => {
    expect(colorset.colors).toHaveLength(2);
    expect(light).toBeDefined();
    expect(dark).toBeDefined();
  });

  it('is display-p3, like Color+Tokens.swift', () => {
    for (const entry of colorset.colors) expect(entry.color['color-space']).toBe('display-p3');
  });

  it('carries --surface-0 for the dark scheme (re-run `pnpm tokens:gen` if this fails)', () => {
    expectMatches(dark!, surface0(':root {'));
  });

  it('carries --surface-0 for the light scheme (re-run `pnpm tokens:gen` if this fails)', () => {
    expectMatches(light!, surface0(":root[data-theme='light']"));
  });
});
