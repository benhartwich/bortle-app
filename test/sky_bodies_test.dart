// The moon and the planets on the phone against Skyfield with DE421: places among the stars
// (J2000) for the planets, altitude and azimuth as seen from the ground for all.

import 'package:bortle_app/sky/sky_bodies.dart';
import 'package:bortle_app/sky/sky_math.dart';
import 'package:flutter_test/flutter_test.dart';

// RA, Dec (J2000, apparent), altitude, azimuth at 48.2° N, 14.2° E, magnitude
final _reference = <DateTime, Map<SkyBody, (double, double, double, double, double)>>{
  DateTime.utc(2027, 1, 2, 18): {
    SkyBody.mercury: (283.5926, -24.6808, -26.128, 261.472, -1.29),
    SkyBody.venus: (233.3694, -15.6932, -50.556, 315.809, -4.56),
    SkyBody.mars: (162.5071, 11.0278, -19.523, 45.808, -0.18),
    SkyBody.jupiter: (148.5270, 13.7486, -9.959, 56.284, -2.42),
    SkyBody.saturn: (8.3325, 0.9302, 40.469, 203.508, 0.74),
    SkyBody.moon: (221.9261, -21.5429, -60.982, 328.687, -12),
  },
  DateTime.utc(2027, 2, 15, 21): {
    SkyBody.mercury: (333.1223, -7.3609, -37.611, 308.561, 3.90),
    SkyBody.venus: (284.8418, -21.1117, -61.802, 19.213, -4.15),
    SkyBody.mars: (155.5384, 14.9750, 42.583, 120.407, -1.25),
    SkyBody.jupiter: (143.7553, 15.4957, 49.302, 133.664, -2.55),
    SkyBody.saturn: (11.2722, 2.3485, -6.879, 281.584, 0.80),
    SkyBody.moon: (74.9523, 27.4801, 52.609, 250.251, -12),
  },
  DateTime.utc(2035, 9, 10, 2): {
    SkyBody.mercury: (188.3367, -7.6600, -44.705, 35.075, 0.62),
    SkyBody.venus: (176.2153, 3.1042, -29.834, 43.189, -3.89),
    SkyBody.mars: (356.7375, -7.8151, 25.842, 220.288, -2.84),
    SkyBody.jupiter: (48.1338, 16.5728, 56.045, 152.748, -2.61),
    SkyBody.saturn: (136.0425, 17.4186, 4.240, 68.666, 0.42),
    SkyBody.moon: (261.4456, -18.1423, -41.179, 289.881, -12),
  },
};

void main() {
  for (final MapEntry(key: t, value: bodies) in _reference.entries) {
    test('moon and planets on $t', () {
      final frame = SkyFrame.at(48.2, 14.2, t);
      for (final MapEntry(key: body, value: r) in bodies.entries) {
        final p = bodyPosition(body, t, 48.2, 14.2);
        final tolerance = body == SkyBody.moon ? 0.2 : 0.1;
        if (body != SkyBody.moon) {
          expect(p.ra, closeTo(r.$1, 0.1), reason: '$body RA');
          expect(p.dec, closeTo(r.$2, 0.06), reason: '$body Dec');
          // Saturn without its rings' tilt, and a hair-thin Mercury, are only roughly right
          expect(p.magnitude, closeTo(r.$5, 0.8), reason: '$body magnitude');
        }
        final (az, alt) = frame.horizontal(p.ra, p.dec, jNow: p.jNow);
        expect(alt, closeTo(r.$3, tolerance), reason: '$body altitude');
        expect(az, closeTo(r.$4, tolerance * 2), reason: '$body azimuth');
      }
    });
  }

  test('a body answers to its name in both languages', () {
    expect(SkyBody.named('Mond'), SkyBody.moon);
    expect(SkyBody.named(' jupiter '), SkyBody.jupiter);
    expect(SkyBody.named('M 42'), isNull);
    expect(SkyBody.search('ma'), [SkyBody.mars]);
    expect(SkyBody.search('m'), isEmpty);
  });
}
