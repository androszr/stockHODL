/**
 * OKLCH → gamma-encoded RGB. A pure port of `ios/StockHODLShared/Design/OKLCH.swift`
 * (Björn Ottosson's matrices, unchanged), isomorphic: no env, no DB.
 *
 * Its one consumer is `scripts/gen-swift-tokens.mjs`, which pre-converts
 * `--surface-0` for the launch-screen colorset (the one place a colour must be
 * RGB because a launch screen runs no code). Keep it in step with the Swift.
 */

export type OKLCH = readonly [l: number, c: number, h: number];
export type RGB = { red: number; green: number; blue: number };

function lms([l, c, h]: OKLCH): [number, number, number] {
  const radians = (h * Math.PI) / 180;
  const a = c * Math.cos(radians);
  const b = c * Math.sin(radians);

  const lRoot = l + 0.3963377774 * a + 0.2158037573 * b;
  const mRoot = l - 0.1055613458 * a - 0.0638541728 * b;
  const sRoot = l - 0.0894841775 * a - 1.291485548 * b;

  return [lRoot ** 3, mRoot ** 3, sRoot ** 3];
}

/** Linear-light sRGB; may fall outside 0…1 (that is what out of gamut means). */
export function oklchToLinearSRGB(color: OKLCH): RGB {
  const [l, m, s] = lms(color);
  return {
    red: 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    green: -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    blue: -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
  };
}

/** Linear-light Display P3, by way of CIE XYZ (D65). */
export function oklchToLinearDisplayP3(color: OKLCH): RGB {
  const [l, m, s] = lms(color);

  const x = 1.2268798733741557 * l - 0.5578149965554813 * m + 0.2813910501772158 * s;
  const y = -0.0405757626243137 * l + 1.1122868293970594 * m - 0.071711066661517 * s;
  const z = -0.0763729497467214 * l - 0.4214933239627914 * m + 1.5869240244272418 * s;

  return {
    red: 2.4934969119414254 * x - 0.9313836179191239 * y - 0.402710784450717 * z,
    green: -0.8294889695615747 * x + 1.7626640603183463 * y + 0.0236246858419436 * z,
    blue: 0.0358458302437845 * x - 0.0761723892680418 * y + 0.9568845240076871 * z,
  };
}

/** The sRGB transfer function plus a per-channel clamp, as a browser does. */
function encode(linear: number): number {
  const clamped = Math.min(Math.max(linear, 0), 1);
  if (clamped <= 0.0031308) return clamped * 12.92;
  return 1.055 * clamped ** (1 / 2.4) - 0.055;
}

function encodeAll({ red, green, blue }: RGB): RGB {
  return { red: encode(red), green: encode(green), blue: encode(blue) };
}

export function oklchToSRGB(color: OKLCH): RGB {
  return encodeAll(oklchToLinearSRGB(color));
}

/** Display P3 uses the sRGB transfer function; only the primaries differ. */
export function oklchToDisplayP3(color: OKLCH): RGB {
  return encodeAll(oklchToLinearDisplayP3(color));
}
