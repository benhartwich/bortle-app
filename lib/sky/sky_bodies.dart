// The moon and the five planets the eye can see, for the sky map. Positions are worked out
// on the phone: the planets from JPL's "Keplerian elements for approximate positions of the
// major planets" (table 1, valid 1800–2050), the moon from lib/astro.dart, moved from the
// earth's centre to the place the phone is in. Good to a few hundredths of a degree for
// the planets and two tenths for the moon, checked against Skyfield in
// test/sky_bodies_test.dart – for finding them, not for pointing a telescope.

import 'dart:math' as math;

import '../astro.dart';
import '../l10n.dart';

const _deg = math.pi / 180;

enum SkyBody {
  moon,
  mercury,
  venus,
  mars,
  jupiter,
  saturn;

  String get label => switch (this) {
    moon => tr('Mond', 'Moon'),
    mercury => tr('Merkur', 'Mercury'),
    venus => 'Venus',
    mars => 'Mars',
    jupiter => 'Jupiter',
    saturn => 'Saturn',
  };

  String get kind => this == moon ? tr('Erdtrabant', "The earth's moon") : tr('Planet', 'Planet');

  /// The body a name means, in either language ("Mond", "moon", "Jupiter"); null otherwise.
  static SkyBody? named(String text) {
    final t = text.trim().toLowerCase();
    return switch (t) {
      'mond' || 'moon' => moon,
      'merkur' || 'mercury' => mercury,
      'venus' => venus,
      'mars' => mars,
      'jupiter' => jupiter,
      'saturn' => saturn,
      _ => null,
    };
  }

  /// The bodies whose name begins with [text], for the search.
  static List<SkyBody> search(String text) {
    final t = text.trim().toLowerCase();
    if (t.length < 2) return const [];
    return [
      for (final b in values)
        if (b.label.toLowerCase().startsWith(t) || b.name.startsWith(t)) b,
    ];
  }
}

/// Where a body stands: degrees, J2000 – or of date with [jNow], as the moon is.
class BodyPosition {
  const BodyPosition(this.ra, this.dec, {required this.magnitude, this.jNow = false});

  final double ra;
  final double dec;
  final bool jNow;

  /// Roughly, for how large to draw it and what to name first; Saturn without its rings'
  /// tilt. Not shown as a number.
  final double magnitude;
}

// a (au), e, I, L, long. of perihelion, long. of the node – each with its rate per century.
const _elements = <String, List<double>>{
  'mercury': [
    0.38709927, 0.20563593, 7.00497902, 252.25032350, 77.45779628, 48.33076593, //
    0.00000037, 0.00001906, -0.00594749, 149472.67411175, 0.16047689, -0.12534081,
  ],
  'venus': [
    0.72333566, 0.00677672, 3.39467605, 181.97909950, 131.60246718, 76.67984255, //
    0.00000390, -0.00004107, -0.00078890, 58517.81538729, 0.00268329, -0.27769418,
  ],
  'earth': [
    1.00000261, 0.01671123, -0.00001531, 100.46457166, 102.93768193, 0.0, //
    0.00000562, -0.00004392, -0.01294668, 35999.37244981, 0.32327364, 0.0,
  ],
  'mars': [
    1.52371034, 0.09339410, 1.84969142, -4.55343205, -23.94362959, 49.55953891, //
    0.00001847, 0.00007882, -0.00813131, 19140.30268499, 0.44441088, -0.29257343,
  ],
  'jupiter': [
    5.20288700, 0.04838624, 1.30439695, 34.39644051, 14.72847983, 100.47390909, //
    -0.00011607, -0.00013253, -0.00183714, 3034.74612775, 0.21252668, 0.20469106,
  ],
  'saturn': [
    9.53667594, 0.05386179, 2.48599187, 49.95424423, 92.59887831, 113.66242448, //
    -0.00125060, -0.00050991, 0.00193609, 1222.49362201, -0.41897216, -0.28867794,
  ],
};

typedef _V = (double, double, double);

/// Heliocentric position in au, J2000 ecliptic.
_V _heliocentric(String planet, double jd) {
  final e = _elements[planet]!;
  final c = (jd - 2451545.0) / 36525;
  double at(int i) => e[i] + e[i + 6] * c;
  final a = at(0), ecc = at(1), inc = at(2) * _deg, peri = at(4), node = at(5) * _deg;
  final argument = peri * _deg - node;
  var m = (at(3) - peri) % 360;
  if (m > 180) m -= 360;
  final mean = m * _deg;
  var ea = mean + ecc * math.sin(mean);
  for (var i = 0; i < 8; i++) {
    ea -= (ea - ecc * math.sin(ea) - mean) / (1 - ecc * math.cos(ea));
  }
  final x = a * (math.cos(ea) - ecc);
  final y = a * math.sqrt(1 - ecc * ecc) * math.sin(ea);
  final cw = math.cos(argument), sw = math.sin(argument);
  final cn = math.cos(node), sn = math.sin(node);
  final ci = math.cos(inc), si = math.sin(inc);
  return (
    (cw * cn - sw * sn * ci) * x + (-sw * cn - cw * sn * ci) * y,
    (cw * sn + sw * cn * ci) * x + (-sw * sn + cw * cn * ci) * y,
    sw * si * x + cw * si * y,
  );
}

double _length(_V v) => math.sqrt(v.$1 * v.$1 + v.$2 * v.$2 + v.$3 * v.$3);

_V _minus(_V a, _V b) => (a.$1 - b.$1, a.$2 - b.$2, a.$3 - b.$3);

double _wrap(double degrees) => (degrees % 360 + 360) % 360;

BodyPosition _planet(SkyBody body, DateTime t) {
  final jd = julian(t);
  final earth = _heliocentric('earth', jd);
  var sun = _heliocentric(body.name, jd);
  var seen = _minus(sun, earth);
  // the light left it a while ago: minutes for Mercury, over an hour for Saturn
  sun = _heliocentric(body.name, jd - _length(seen) * 0.0057755183);
  seen = _minus(sun, earth);

  const tilt = 23.43928 * _deg; // the ecliptic of J2000
  final x = seen.$1;
  final y = seen.$2 * math.cos(tilt) - seen.$3 * math.sin(tilt);
  final z = seen.$2 * math.sin(tilt) + seen.$3 * math.cos(tilt);
  final distance = _length(seen);

  final r = _length(sun), re = _length(earth);
  final i =
      math.acos(((r * r + distance * distance - re * re) / (2 * r * distance)).clamp(-1.0, 1.0)) / _deg; // phase angle
  final base = switch (body) {
    SkyBody.mercury => -0.42 + 0.0380 * i - 0.000273 * i * i + 0.000002 * i * i * i,
    SkyBody.venus => -4.40 + 0.0009 * i + 0.000239 * i * i - 0.00000065 * i * i * i,
    SkyBody.mars => -1.52 + 0.016 * i,
    SkyBody.jupiter => -9.40 + 0.005 * i,
    _ => -9.2, // Saturn with its rings half open
  };
  return BodyPosition(
    _wrap(math.atan2(y, x) / _deg),
    math.asin(z / distance) / _deg,
    magnitude: base + 5 * math.log(r * distance) / math.ln10,
  );
}

/// The moon as seen from a place on the ground: up to a degree beside where it stands for
/// the earth's centre – two full moons, so it would sit visibly wrong among the stars.
BodyPosition _moon(DateTime t, double lat, double lon) {
  final m = moonPosition(t);
  final km = m.distanceKm!;
  final ra = m.ra * _deg, dec = m.dec * _deg;
  final sidereal = (gmst(t) + lon) * _deg, phi = lat * _deg;
  const earth = 6378.14;
  final x = km * math.cos(dec) * math.cos(ra) - earth * math.cos(phi) * math.cos(sidereal);
  final y = km * math.cos(dec) * math.sin(ra) - earth * math.cos(phi) * math.sin(sidereal);
  final z = km * math.sin(dec) - earth * math.sin(phi);
  return BodyPosition(
    _wrap(math.atan2(y, x) / _deg),
    math.asin(z / math.sqrt(x * x + y * y + z * z)) / _deg,
    magnitude: -12,
    jNow: true,
  );
}

/// Where [body] stands at [t] for a place ([lat], [lon] in degrees).
BodyPosition bodyPosition(SkyBody body, DateTime t, double lat, double lon) =>
    body == SkyBody.moon ? _moon(t, lat, lon) : _planet(body, t);
