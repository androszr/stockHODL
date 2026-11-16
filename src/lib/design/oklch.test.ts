import { describe, expect, it } from 'vitest';

import { oklchToDisplayP3, oklchToSRGB, type OKLCH, type RGB } from './oklch';

function expectClose(actual: RGB, expected: RGB, tolerance = 0.002) {
  expect(Math.abs(actual.red - expected.red)).toBeLessThan(tolerance);
  expect(Math.abs(actual.green - expected.green)).toBeLessThan(tolerance);
  expect(Math.abs(actual.blue - expected.blue)).toBeLessThan(tolerance);
}

describe('oklch', () => {
  it('white and black land exactly where they must', () => {
    expectClose(oklchToSRGB([1, 0, 0]), { red: 1, green: 1, blue: 1 });
    expectClose(oklchToSRGB([0, 0, 0]), { red: 0, green: 0, blue: 0 });
  });

  it('zero chroma is grey at every hue and lightness', () => {
    for (const lightness of [0.16, 0.42, 0.79, 0.97]) {
      for (const hue of [0, 60, 152, 260, 359]) {
        const rgb = oklchToSRGB([lightness, 0, hue]);
        expect(Math.abs(rgb.red - rgb.green)).toBeLessThan(0.0005);
        expect(Math.abs(rgb.green - rgb.blue)).toBeLessThan(0.0005);
      }
    }
  });

  it('the sRGB primaries round-trip from their published OKLCH values', () => {
    expectClose(oklchToSRGB([0.62796, 0.25768, 29.234]), { red: 1, green: 0, blue: 0 });
    expectClose(oklchToSRGB([0.86644, 0.29483, 142.495]), { red: 0, green: 1, blue: 0 });
    expectClose(oklchToSRGB([0.45201, 0.31321, 264.052]), { red: 0, green: 0, blue: 1 });
  });

  it('an achromatic colour has identical sRGB and Display P3 components', () => {
    const grey: OKLCH = [0.42, 0, 0];
    expectClose(oklchToSRGB(grey), oklchToDisplayP3(grey), 0.0005);
  });
});
