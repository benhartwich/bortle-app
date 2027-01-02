// "Heute gut zu sehen": what somebody without a telescope, with binoculars or with a small
// telescope can find this evening from where they are. The moon and the planets by their
// computed position, and a fixed list of showpieces – objects known to be rewarding to the
// eye, not the ones that only a long exposure shows. Everything is worked out on the phone.

import '../astro.dart';
import '../catalog.dart';
import '../l10n.dart';
import 'sky_bodies.dart';
import 'sky_math.dart';

/// What it takes to see something.
enum Aid {
  eye,
  binoculars,
  telescope;

  String get label => switch (this) {
    eye => tr('Mit bloßem Auge', 'With the naked eye'),
    binoculars => tr('Mit dem Fernglas', 'With binoculars'),
    telescope => tr('Mit dem Fernrohr', 'With a telescope'),
  };
}

/// An object worth looking at, by its identifier in the catalogue.
class Showpiece {
  const Showpiece(this.id, this.aid, this.de, this.en, {this.type});

  final String id;
  final Aid aid;
  final String de;
  final String en;

  /// What the eye sees where the catalogue names what a camera finds: the Pleiades are in
  /// there as the reflection nebula around them.
  final String? type;

  /// "M 42 · Emissionsnebel".
  String describe(SkyObject o) => describeObject(o, type: type);

  String get label => tr(de, en);
}

/// The identifier people know it by, and what it is.
String describeObject(SkyObject o, {String? type}) {
  final kind = type == null ? o : SkyObject(name: o.name, ids: o.ids, type: type, ra: o.ra, dec: o.dec);
  return '${o.label.split(' · ').first} · ${kind.typeName}';
}

/// [describeObject], in the words of the showpiece where it is one.
String describeKnown(SkyObject o) =>
    showpieces.where((s) => o.ids.contains(s.id)).firstOrNull?.describe(o) ?? describeObject(o);

const showpieces = [
  Showpiece('M45', Aid.eye, 'Plejaden', 'Pleiades', type: 'open_cluster'),
  Showpiece('M42', Aid.binoculars, 'Orionnebel', 'Orion Nebula'),
  Showpiece('M31', Aid.binoculars, 'Andromedagalaxie', 'Andromeda Galaxy'),
  Showpiece('M44', Aid.binoculars, 'Krippe', 'Beehive Cluster'),
  Showpiece('C14', Aid.binoculars, 'Doppelsternhaufen im Perseus', 'Double Cluster in Perseus'),
  Showpiece('M34', Aid.binoculars, 'Sternhaufen M 34', 'Star cluster M 34'),
  Showpiece('M35', Aid.binoculars, 'Sternhaufen M 35', 'Star cluster M 35'),
  Showpiece('M37', Aid.binoculars, 'Sternhaufen M 37', 'Star cluster M 37'),
  Showpiece('M41', Aid.binoculars, 'Sternhaufen M 41', 'Star cluster M 41'),
  Showpiece('M47', Aid.binoculars, 'Sternhaufen M 47', 'Star cluster M 47'),
  Showpiece('M39', Aid.binoculars, 'Sternhaufen M 39', 'Star cluster M 39'),
  Showpiece('M11', Aid.binoculars, 'Wildentenhaufen', 'Wild Duck Cluster'),
  Showpiece('M6', Aid.binoculars, 'Schmetterlingshaufen', 'Butterfly Cluster'),
  Showpiece('M7', Aid.binoculars, 'Ptolemäus-Haufen', "Ptolemy's Cluster"),
  Showpiece('M8', Aid.binoculars, 'Lagunennebel', 'Lagoon Nebula'),
  Showpiece('M13', Aid.binoculars, 'Herkuleshaufen', 'Hercules Cluster'),
  Showpiece('M22', Aid.binoculars, 'Kugelsternhaufen M 22', 'Globular cluster M 22'),
  Showpiece('M5', Aid.binoculars, 'Kugelsternhaufen M 5', 'Globular cluster M 5'),
  Showpiece('M3', Aid.binoculars, 'Kugelsternhaufen M 3', 'Globular cluster M 3'),
  Showpiece('M15', Aid.binoculars, 'Kugelsternhaufen M 15', 'Globular cluster M 15'),
  Showpiece('NGC104', Aid.binoculars, 'Kugelsternhaufen 47 Tucanae', 'Globular cluster 47 Tucanae'),
  Showpiece('NGC5139', Aid.binoculars, 'Omega Centauri', 'Omega Centauri'),
  Showpiece('NGC3372', Aid.binoculars, 'Carinanebel', 'Carina Nebula'),
  Showpiece('M57', Aid.telescope, 'Ringnebel', 'Ring Nebula'),
  Showpiece('M27', Aid.telescope, 'Hantelnebel', 'Dumbbell Nebula'),
  Showpiece('M92', Aid.telescope, 'Kugelsternhaufen M 92', 'Globular cluster M 92'),
  Showpiece('M81', Aid.telescope, 'Galaxienpaar M 81 und M 82', 'Galaxies M 81 and M 82'),
  Showpiece('M51', Aid.telescope, 'Strudelgalaxie', 'Whirlpool Galaxy'),
  Showpiece('M104', Aid.telescope, 'Sombrerogalaxie', 'Sombrero Galaxy'),
];

/// Showpieces whose name in the language shown begins with [text] – the catalogue has only
/// the English ones, and who starts out types "Orionnebel".
List<Showpiece> searchShowpieces(String text) {
  final t = text.trim().toLowerCase();
  if (t.length < 2) return const [];
  return [
    for (final s in showpieces)
      if (s.de.toLowerCase().startsWith(t) || s.en.toLowerCase().startsWith(t)) s,
  ];
}

/// When something stands highest within an evening, and where.
class BestTime {
  const BestTime(this.time, this.az, this.alt);

  final DateTime time;
  final double az;
  final double alt;
}

/// The stretch of dark sky an evening's list looks at: from dusk (the sun 8° down) or from
/// now if that is later, for five hours or until dawn. Null when it stays light.
class Evening {
  Evening._(this.lat, this.lon, this.times);

  static Evening? from(DateTime now, double lat, double lon) {
    for (final day in [eveningOf(now), eveningOf(now).add(const Duration(days: 1))]) {
      final night = Night.at(DateTime(day.year, day.month, day.day), lat, lon);
      final dark = [
        for (final s in night.samples)
          if (s.sun < -8 && !s.time.isBefore(now.toUtc().subtract(const Duration(minutes: 5)))) s.time,
      ];
      if (dark.isEmpty) continue;
      final end = dark.first.add(const Duration(hours: 5));
      return Evening._(lat, lon, [
        for (final (i, t) in dark.indexed)
          if (i % 3 == 0 && !t.isAfter(end)) t,
      ]);
    }
    return null;
  }

  final double lat;
  final double lon;

  /// Every quarter of an hour.
  final List<DateTime> times;

  late final _frames = [for (final t in times) SkyFrame.at(lat, lon, t)];

  /// When a position (fixed, or moving with the time) is highest this evening.
  BestTime best((double, double, bool) Function(DateTime) position) {
    BestTime? best;
    for (final f in _frames) {
      final (ra, dec, jNow) = position(f.time);
      final (az, alt) = f.horizontal(ra, dec, jNow: jNow);
      if (best == null || alt > best.alt) best = BestTime(f.time, az, alt);
    }
    return best!;
  }

  BestTime bestOfBody(SkyBody body) => best((t) {
    final p = bodyPosition(body, t, lat, lon);
    return (p.ra, p.dec, p.jNow);
  });

  BestTime bestOf(double ra, double dec) => best((_) => (ra, dec, false));
}

/// One line of the list.
class TonightPick {
  const TonightPick({required this.name, required this.aid, required this.best, this.detail, this.body, this.object});

  final String name;
  final Aid aid;
  final BestTime best;
  final String? detail;

  /// One of the two: the moon or a planet, or an object of the catalogue.
  final SkyBody? body;
  final SkyObject? object;
}

/// What is worth looking for this evening: the moon and the planets first, then the
/// showpieces that climb high enough, the highest first.
List<TonightPick> goodTonight(Evening evening, Catalog catalog) {
  final bodies = <(double, TonightPick)>[];
  for (final body in SkyBody.values) {
    final best = evening.bestOfBody(body);
    if (best.alt < 8) continue;
    final lit = (moonIllumination(best.time) * 100).round();
    bodies.add((
      bodyPosition(body, best.time, evening.lat, evening.lon).magnitude,
      TonightPick(
        name: body.label,
        aid: Aid.eye,
        best: best,
        body: body,
        detail: body == SkyBody.moon ? tr('zu $lit % beleuchtet', '$lit % lit') : body.kind,
      ),
    ));
  }
  bodies.sort((a, b) => a.$1.compareTo(b.$1));

  final objects = <TonightPick>[];
  for (final s in showpieces) {
    final o = catalog.byId(s.id);
    if (o == null) continue;
    final best = evening.bestOf(o.ra, o.dec);
    // faint things low down drown in the haze
    if (best.alt < 25) continue;
    objects.add(TonightPick(name: s.label, aid: s.aid, best: best, object: o, detail: s.describe(o)));
  }
  objects.sort((a, b) => b.best.alt.compareTo(a.best.alt));
  return [for (final (_, p) in bodies) p, ...objects];
}

/// Whether the moon is bright and up while these are looked for: then the faint ones pale.
bool brightMoon(Evening evening) =>
    evening.bestOfBody(SkyBody.moon).alt > 5 && moonIllumination(evening.times.first) > 0.5;
