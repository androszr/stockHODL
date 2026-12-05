import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { afterEach, beforeEach, describe, expect, it } from 'vitest';

/**
 * `scripts/gen-swift-tokens.mjs` over fixture CSS, through its `--source` /
 * `--out` arguments — the real tokens.css and Tokens.swift are never touched.
 */

const ROOT = process.cwd();
const RADII = [
  '--radius-small: 6px;',
  '--radius-control: 10px;',
  '--radius-tile: 12px;',
  '--radius-group: 16px;',
].join('\n  ');

let dir: string;

beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), 'tokens-gen-'));
});
afterEach(() => {
  rmSync(dir, { recursive: true, force: true });
});

function css(dark: string, light: string): string {
  return `:root {\n  ${dark}\n}\n\n:root[data-theme='light'] {\n  ${light}\n}\n`;
}

function generate(source: string): { out: string } {
  const src = join(dir, 'tokens.css');
  const out = join(dir, 'Tokens.swift');
  writeFileSync(src, source);
  execFileSync(
    'node',
    ['--import', 'tsx', 'scripts/gen-swift-tokens.mjs', '--source', src, '--out', out],
    { cwd: ROOT, stdio: 'pipe' },
  );
  return { out: readFileSync(out, 'utf8') };
}

function failure(source: string): string {
  try {
    generate(source);
  } catch (error) {
    const err = error as { stderr?: Buffer };
    return String(err.stderr ?? error);
  }
  throw new Error('the generator accepted a fixture it should refuse');
}

describe('gen-swift-tokens radii', () => {
  it('emits the four --radius-* lengths as CGFloat statics, outside Tokens.all', () => {
    const { out } = generate(
      css(`--surface-0: oklch(0.2 0.01 260);\n  ${RADII}`, '--surface-0: oklch(0.97 0.004 258);'),
    );
    expect(out).toContain('enum Radius {');
    expect(out.match(/static let \w+: CGFloat = /g)).toHaveLength(4);
    expect(out).toContain('static let small: CGFloat = 6');
    expect(out).toContain('static let group: CGFloat = 16');
    const all = out.slice(out.indexOf('static let all'), out.indexOf('/// Corner radii'));
    expect(all).toContain('("surface-0", surface0)');
    expect(all).not.toMatch(/radius|small|group/i);
  });

  it('refuses a length in the light block, naming the token', () => {
    const message = failure(
      css(
        `--surface-0: oklch(0.2 0.01 260);\n  ${RADII}`,
        '--surface-0: oklch(0.97 0.004 258);\n  --radius-tile: 14px;',
      ),
    );
    expect(message).toContain('--radius-tile');
    expect(message).toContain('does not theme');
  });

  it('still refuses a value that is neither oklch() nor px', () => {
    const message = failure(
      css('--surface-0: #123456;', '--surface-0: oklch(0.97 0.004 258);'),
    );
    expect(message).toContain('--surface-0');
    expect(message).toContain('neither');
  });

  it('still refuses a dark-only colour', () => {
    const message = failure(
      css(
        '--surface-0: oklch(0.2 0.01 260);\n  --surface-1: oklch(0.25 0.02 260);',
        '--surface-0: oklch(0.97 0.004 258);',
      ),
    );
    expect(message).toContain('Defined for dark but not for light: surface-1');
  });
});
