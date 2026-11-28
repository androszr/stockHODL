import { readFileSync } from 'node:fs';
import { join } from 'node:path';

import { describe, expect, it } from 'vitest';

/**
 * `LaunchScreenTests` (Swift) reads the plist merged into the test host, which
 * is a Debug build — so it never sees `Info.plist`, the one Release and
 * TestFlight ship. Without this, a launch-screen edit made to one twin only
 * would pass every test and ship a plain flash instead of the bull mark.
 */
const ROOT = join(__dirname, '../../..');

function launchScreenDict(file: string): string {
  const plist = readFileSync(join(ROOT, 'ios/Config', file), 'utf8');
  const match = plist.match(/<key>UILaunchScreen<\/key>\s*(<dict>[\s\S]*?<\/dict>)/);
  if (!match) throw new Error(`no UILaunchScreen in ${file}`);
  return match[1].replace(/\s+/g, '');
}

describe('UILaunchScreen in the two app Info plists', () => {
  it('names the launch background and mark in the shipping plist', () => {
    const release = launchScreenDict('Info.plist');
    expect(release).toContain('<key>UIColorName</key><string>LaunchBackground</string>');
    expect(release).toContain('<key>UIImageName</key><string>LaunchMark</string>');
  });

  it('is identical in Info.plist and Info-Debug.plist', () => {
    expect(launchScreenDict('Info-Debug.plist')).toBe(launchScreenDict('Info.plist'));
  });
});
