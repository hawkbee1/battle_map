import 'dart:math' as math;
import 'dart:typed_data';

import 'package:battle_map/src/map_data.dart';
import 'package:battle_map/src/map_loader.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:battle_rules/battle_rules.dart';

/// The construction that makes a cell a road for the host
/// (`terrain.yaml` `road_segment`).
const _roadConstruction = 'road_segment';

/// {@template no_start_place}
/// The map has no place for a starting point: [point] names it, for
/// example `relics[2]`.
/// {@endtemplate}
final class NoStartPlaceException implements Exception {
  /// {@macro no_start_place}
  const new(this.point);

  /// The starting point, as the import file names it.
  final String point;

  @override
  String toString() => '$point: no place fits';
}

/// {@template start_rules}
/// What the start-point placer asks of a place, in metres, so that the
/// same rules suit maps of any cell size. The defaults placed the 3 × 2 km
/// maps in cells of 2 m.
/// {@endtemplate}
final class StartRules {
  /// {@macro start_rules}
  const new({
    this.openTerrains = const {'grass', 'road'},
    this.hqSquareM = 26,
    this.relicSquareM = 6,
    this.gentleSlopes = const [0.08, 0.15],
    this.steepSlope = 0.3,
    this.apartM = 100,
    this.edgeM = 50,
    this.pointEdgeM = 40,
    this.pairReachM = 400,
    this.maxPairReachM = 4000,
    this.middleWithinM = 600,
    this.steepCostM = 100,
  });

  /// The terrains a place is on: a relic or the HQ is not pushed through
  /// forest or town streets.
  final Set<String> openTerrains;

  /// The open square with no object that an HQ, 20 m wide, needs.
  final double hqSquareM;

  /// The open square with no object that a relic needs: a road's width.
  final double relicSquareM;

  /// The rises over a place's square, as a share of its width, tried in
  /// turn: the first that gives any place is kept.
  final List<double> gentleSlopes;

  /// The rise the middle relic may also take, at [steepCostM].
  final double steepSlope;

  /// Two points are at least this far apart, along x or along y.
  final double apartM;

  /// How far relics keep from the map's edges.
  final double edgeM;

  /// How far the points relics are placed near keep from the map's edges.
  final double pointEdgeM;

  /// How far from its point a pair's relic is first looked for; doubled
  /// until a pair is found.
  final double pairReachM;

  /// Past this reach, a pair of relics has no places.
  final double maxPairReachM;

  /// The middle relic stays within this distance of the middle when any
  /// place there fits.
  final double middleWithinM;

  /// What a middle relic on a steep place costs, as metres off its point.
  final double steepCostM;
}

/// {@template start_placement}
/// Starting points for two teams: the two [hqs], west then east as asked,
/// and the five [relics] in the order of the map file, with the [report]
/// of how they were chosen.
/// {@endtemplate}
final class StartPlacement {
  /// {@macro start_placement}
  const new({required this.hqs, required this.relics, required this.report});

  /// The HQs of teams 1 and 2.
  final List<CellRef> hqs;

  /// Relics 0 and 1 on the first HQ's side, 2 in the middle, 3 and 4 on
  /// the second HQ's side.
  final List<CellRef> relics;

  /// One line per step.
  final List<String> report;

  /// The `teams` and `relics` keys of an import file.
  String toYaml() {
    String cells(List<CellRef> list) =>
        '[${list.map((c) => '[${c.x}, ${c.y}]').join(', ')}]';
    return 'teams:\n  2: ${cells(hqs)}\nrelics: ${cells(relics)}\n';
  }
}

/// {@template start_placer}
/// Places the starting points of a two-team map where pushed relics play
/// fair (stack decision 5, authoring), by the push costs of
/// `battle_pathfinding`:
///
/// - each point on open, gently sloped ground with free room around it;
/// - the first HQ in the largest part of the ground a pushed relic crosses,
///   the second where a relic pushed from the first reaches;
/// - relic 2 at the same push cost from both HQs; relics 0 and 3, and 1
///   and 4, in pairs whose push costs from the two HQs mirror each other;
///   each near its point between the HQs.
/// {@endtemplate}
final class StartPlacer {
  /// {@macro start_placer}
  ///
  /// [push] is the `combat.yaml` push rules and [terrain] the
  /// `terrain.yaml` data.
  factory({
    required MapData map,
    required TerrainData terrain,
    required PushRules push,
    StartRules rules = const StartRules(),
  }) {
    final mover = Mover.relic(push);
    final search = GroundSearch(
      map: HostMapLoader(terrain).make(map).navigation,
      cost: MovementCost(terrain).call,
      mover: PathMover(apPerM: mover.apPerM, modes: mover.modes),
      rules: const PathRules(roadConstruction: _roadConstruction),
    );
    return StartPlacer._(map, rules, search);
  }

  new _(this.map, this.rules, this._search);

  /// The map to place on.
  final MapData map;

  /// What a place must be.
  final StartRules rules;

  final GroundSearch _search;

  /// The cheapest push cost in AP of a relic from [from] to each cell of
  /// the map, row by row; infinity where it cannot get.
  Float64List pushCostsFrom(CellRef from) => _search.costsFrom(from);

  /// Places the HQs nearest [first] and [second], and the relics between
  /// them. Throws a [NoStartPlaceException] when the map has no place for one.
  StartPlacement place(CellRef first, CellRef second) =>
      _Placing(this).place(first, second);
}

/// One run of [StartPlacer.place]: the points chosen so far, and the
/// report.
final class _Placing {
  new(this.placer)
    : map = placer.map,
      rules = placer.rules,
      width = placer.map.width,
      depth = placer.map.depth,
      cellM = placer.map.spec.cellSizeM {
    final cells = width * depth;
    held = Uint8List(cells);
    for (final feature in map.features.features) {
      for (final cell in feature.cells) {
        if (cell.surface == groundSurface) held[cell.y * width + cell.x] = 1;
      }
    }
    final names = map.spec.terrainIndex;
    open = Uint8List(cells);
    for (var i = 0; i < cells; i++) {
      if (rules.openTerrains.contains(names[map.terrain[i]])) open[i] = 1;
    }
  }

  final StartPlacer placer;
  final MapData map;
  final StartRules rules;
  final int width;
  final int depth;
  final double cellM;
  late final Uint8List held;
  late final Uint8List open;
  final chosen = <CellRef>[];
  final report = <String>[];

  late final int apart = _cells(rules.apartM);
  late final int edge = _cells(rules.edgeM);
  late final int pointEdge = _cells(rules.pointEdgeM);

  int _cells(double metres) => math.max(1, (metres / cellM).round());

  /// The cells around a place's centre that its square of [metres] covers.
  int _radius(double metres) => math.max(0, (metres / 2 / cellM - 0.5).ceil());

  StartPlacement place(CellRef wantA, CellRef wantB) {
    final search = placer._search;
    final hqRadius = _radius(rules.hqSquareM);
    final hqStep = _cells(4);

    final parts = search.parts;
    final sizes = <int, int>{};
    for (final part in parts) {
      sizes[part] = (sizes[part] ?? 0) + 1;
    }
    final largest = sizes.keys.reduce((p, q) => sizes[q]! > sizes[p]! ? q : p);
    report.add(
      'the largest part of the ground for pushed relics: '
      '${_percent(sizes[largest]!)} of the cells',
    );

    var hqA = _best(
      'teams.2[0]',
      _places(hqRadius, hqStep, (i) => parts[i] == largest),
      (c) => _dist(c, wantA),
    );
    _say('teams.2[0]', wantA, hqA);
    var fieldA = search.costsFrom(hqA);
    report.add(
      '  ${_percent(fieldA.where((c) => c != double.infinity).length)} '
      'of the cells reached from it',
    );
    final hqPlaces = _places(
      hqRadius,
      hqStep,
      (i) => fieldA[i] != double.infinity,
    );
    var hqB = _best('teams.2[1]', hqPlaces, (c) => _dist(c, wantB));
    if (_dist(hqB, hqA) < 0.5 * _dist(wantA, wantB)) {
      // The pushable ground does not reach the second HQ's side: the two
      // places farthest apart instead.
      report.add('  (${hqB.x}, ${hqB.y}) is too near the first HQ');
      chosen.remove(hqB);
      hqB = _best('teams.2[1]', hqPlaces, (c) => -_dist(c, hqA));
      chosen.remove(hqA);
      final b = hqB;
      hqA = _best('teams.2[0]', hqPlaces, (c) => -_dist(c, b));
      _say('teams.2[0]', wantA, hqA, ', moved to the far end');
      fieldA = search.costsFrom(hqA);
    }
    _say('teams.2[1]', wantB, hqB);
    final fieldB = search.costsFrom(hqB);
    double a(CellRef c) => fieldA[c.y * width + c.x];
    double b(CellRef c) => fieldB[c.y * width + c.x];
    final total = a(hqB);
    report.add('  push AP between the HQs: ${total.round()}');
    String costs(CellRef c) => ', push AP ${a(c).round()} / ${b(c).round()}';

    // Relic points between the HQs: the middle, and two pairs 22 % of the
    // HQs' distance on either side of it, 30 % to either side.
    final length = _dist(hqA, hqB);
    final (ux, uy) = ((hqB.x - hqA.x) / length, (hqB.y - hqA.y) / length);
    final (mx, my) = ((hqA.x + hqB.x) / 2, (hqA.y + hqB.y) / 2);
    CellRef at(double along, double across) => CellRef(
      (mx + (along * ux - across * uy) * length).round().clamp(
        pointEdge,
        width - 1 - pointEdge,
      ),
      (my + (along * uy + across * ux) * length).round().clamp(
        pointEdge,
        depth - 1 - pointEdge,
      ),
    );
    // A cell off its point is worth a cell of the path between the HQs.
    final perCell = total / length;
    bool inner(CellRef c) =>
        c.x >= edge && c.y >= edge && c.x < width - edge && c.y < depth - edge;
    bool reached(int i) => fieldA[i] != double.infinity;
    final relicRadius = _radius(rules.relicSquareM);
    final relicStep = _cells(rules.relicSquareM);
    final candidates = _places(relicRadius, relicStep, reached).where(inner);
    // Pairs are looked for on a coarser grid: every third candidate.
    bool coarse(int v) => (v - relicRadius) % (3 * relicStep) == 0;
    final pairCandidates = [
      for (final c in candidates)
        if (coarse(c.x) && coarse(c.y)) c,
    ];

    final relics = List<CellRef?>.filled(5, null);
    for (final (i, across) in const [-0.3, 0.3].indexed) {
      final wantNear = at(-0.22, across);
      final wantFar = at(0.22, across);
      var reach = _cells(rules.pairReachM);
      (CellRef, CellRef)? pair;
      while (pair == null) {
        if (reach > _cells(rules.maxPairReachM)) {
          throw NoStartPlaceException('relics[$i]');
        }
        final nearOnes = [
          for (final c in pairCandidates)
            if (_dist(c, wantNear) <= reach && _apart(c)) c,
        ];
        final farOnes = [
          for (final c in pairCandidates)
            if (_dist(c, wantFar) <= reach && _apart(c)) c,
        ];
        var low = double.infinity;
        for (final p in nearOnes) {
          final (pa, pb) = (a(p), b(p));
          final off = perCell * _dist(p, wantNear);
          for (final q in farOnes) {
            if (_near(p, q)) continue;
            final score =
                (b(q) - pa).abs() +
                (a(q) - pb).abs() +
                off +
                perCell * _dist(q, wantFar);
            if (score < low) (pair, low) = ((p, q), score);
          }
        }
        if (pair == null) {
          reach *= 2;
          report.add(
            '  relics[$i]: searching within ${(reach * cellM).round()} m',
          );
        }
      }
      final (near, far) = pair;
      chosen.addAll([near, far]);
      relics[i] = near;
      relics[i + 3] = far;
      _say('relics[$i]', wantNear, near, costs(near));
      _say('relics[${i + 3}]', wantFar, far, costs(far));
    }

    // The middle relic: at the same push cost from both HQs, also on
    // steeper places, at a price.
    final want = at(0, 0);
    final gentle = candidates.toSet();
    final steep = _places(
      relicRadius,
      relicStep,
      reached,
      slopes: [rules.steepSlope],
    ).where(inner);
    final within = _cells(rules.middleWithinM);
    final steepCost = perCell * _cells(rules.steepCostM);
    final middle = _best(
      'relics[2]',
      {...gentle, ...steep}.toList(),
      (c) =>
          (a(c) - b(c)).abs() +
          perCell * _dist(c, want) +
          (gentle.contains(c) ? 0 : steepCost) +
          (_dist(c, want) > within ? 1e9 : 0),
    );
    _say('relics[2]', want, middle, costs(middle));
    relics[2] = middle;

    return StartPlacement(
      hqs: List.unmodifiable([hqA, hqB]),
      relics: List.unmodifiable(relics.cast<CellRef>()),
      report: List.unmodifiable(report),
    );
  }

  String _percent(int cells) =>
      '${(100 * cells / (width * depth)).toStringAsFixed(1)} %';

  double _dist(CellRef p, CellRef q) =>
      math.sqrt(math.pow(p.x - q.x, 2) + math.pow(p.y - q.y, 2));

  bool _near(CellRef p, CellRef q) =>
      (p.x - q.x).abs() < apart && (p.y - q.y).abs() < apart;

  bool _apart(CellRef c) => !chosen.any((other) => _near(c, other));

  /// Whether the square of [radius] cells around ([x], [y]) is open ground
  /// with no object, rising at most [slope] of its width.
  bool _fits(int x, int y, int radius, double slope) {
    var low = double.infinity;
    var high = -double.infinity;
    for (var dy = -radius; dy <= radius; dy++) {
      for (var dx = -radius; dx <= radius; dx++) {
        final i = (y + dy) * width + x + dx;
        if (held[i] == 1 || open[i] == 0) return false;
        final height = map.heightM(i);
        low = math.min(low, height);
        high = math.max(high, height);
      }
    }
    return high - low <= slope * (2 * radius + 1) * cellM;
  }

  /// The places that fit, every [step] cells, at the first of [slopes]
  /// that gives any among the cells [keep] keeps.
  List<CellRef> _places(
    int radius,
    int step,
    bool Function(int i) keep, {
    List<double>? slopes,
  }) {
    for (final slope in slopes ?? rules.gentleSlopes) {
      final found = [
        for (var y = radius; y < depth - radius; y += step)
          for (var x = radius; x < width - radius; x += step)
            if (keep(y * width + x) && _fits(x, y, radius, slope))
              CellRef(x, y),
      ];
      if (found.isNotEmpty) return found;
      report.add('  no place at a slope of ${(slope * 100).round()} %');
    }
    return const [];
  }

  /// The place of [from] apart from those chosen with the lowest [score],
  /// now chosen. Throws a [NoStartPlaceException] naming [what] when there
  /// is none.
  CellRef _best(
    String what,
    List<CellRef> from,
    double Function(CellRef c) score,
  ) {
    CellRef? result;
    var low = double.infinity;
    for (final c in from) {
      if (!_apart(c)) continue;
      final s = score(c);
      if (s < low) (result, low) = (c, s);
    }
    if (result == null) throw NoStartPlaceException(what);
    chosen.add(result);
    return result;
  }

  void _say(String what, CellRef want, CellRef cell, [String more = '']) =>
      report.add(
        '$what (${want.x}, ${want.y}) -> (${cell.x}, ${cell.y}), '
        '${(_dist(cell, want) * cellM).round()} m$more',
      );
}
