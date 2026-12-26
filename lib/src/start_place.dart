import 'dart:math' as math;
import 'dart:typed_data';

import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:battle_rules/battle_rules.dart';

/// The construction that makes a cell a road for the host
/// (`terrain.yaml` `road_segment`).
const _roadConstruction = 'road_segment';

/// {@template start_rules}
/// What a starting point asks of its place, in metres, so that the same
/// rules suit maps of any cell size. The defaults placed the 3 × 2 km maps
/// in cells of 2 m.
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

/// {@template start_ground}
/// The ground of a map as starting points see it, the one test of a place
/// that the start-point placer and the battle host share (stack decision 5,
/// authoring; HQ-01, decision 271): a place is open ground with no object
/// on a square around it, gently sloped, and pushed relics cross the ground
/// by the push costs of `battle_pathfinding`.
/// {@endtemplate}
final class StartGround {
  /// {@macro start_ground}
  ///
  /// [map] is the map's navigation model, [terrain] the `terrain.yaml`
  /// data and [push] the `combat.yaml` push rules.
  factory({
    required NavigationMap map,
    required TerrainData terrain,
    required PushRules push,
    StartRules rules = const StartRules(),
  }) {
    final cells = map.width * map.depth;
    final held = Uint8List(cells);
    void hold(CellRef cell) {
      if (cell.surface == groundSurface) held[cell.y * map.width + cell.x] = 1;
    }

    map.objects.keys.forEach(hold);
    map.constructions.keys.forEach(hold);
    for (final link in map.links) {
      hold(link.from);
      hold(link.to);
    }
    final open = Uint8List(cells);
    for (var i = 0; i < cells; i++) {
      if (rules.openTerrains.contains(map.ground[i].terrain)) open[i] = 1;
    }
    final mover = Mover.relic(push);
    final search = GroundSearch(
      map: map,
      cost: MovementCost(terrain).call,
      mover: PathMover(apPerM: mover.apPerM, modes: mover.modes),
      rules: const PathRules(roadConstruction: _roadConstruction),
    );
    return StartGround._(map, rules, held, open, search);
  }

  new _(this.map, this.rules, this._held, this._open, this._search);

  /// The map's navigation model.
  final NavigationMap map;

  /// What a place must be.
  final StartRules rules;

  /// 1 where an object, a construction or a link's end holds the ground.
  final Uint8List _held;

  /// 1 where the terrain is one of the rules' open terrains.
  final Uint8List _open;

  final GroundSearch _search;

  /// The cells around a place's centre that its square of [metres] covers.
  int radiusOf(double metres) =>
      math.max(0, (metres / 2 / map.cellSizeM - 0.5).ceil());

  /// Whether the square of [radius] cells around ([x], [y]) is on the map,
  /// open ground with no object, rising at most [slope] of its width.
  bool fits(int x, int y, int radius, double slope) {
    if (x < radius ||
        y < radius ||
        x >= map.width - radius ||
        y >= map.depth - radius) {
      return false;
    }
    var low = double.infinity;
    var high = -double.infinity;
    for (var dy = -radius; dy <= radius; dy++) {
      for (var dx = -radius; dx <= radius; dx++) {
        final i = (y + dy) * map.width + x + dx;
        if (_held[i] == 1 || _open[i] == 0) return false;
        final height = map.ground[i].height;
        low = math.min(low, height);
        high = math.max(high, height);
      }
    }
    return high - low <= slope * (2 * radius + 1) * map.cellSizeM;
  }

  /// The cheapest push cost in AP of a relic from [from] to each cell of
  /// the map, row by row; infinity where it cannot get.
  Float64List pushCostsFrom(CellRef from) => _search.costsFrom(from);

  /// The parts of the ground a pushed relic crosses, by cell (`y × width +
  /// x`): cells with different labels have no push between them.
  Int32List get parts => _search.parts;

  /// Whether an HQ may start at [cell]: its square is open ground with no
  /// object, at most the last of the gentle slopes, and a pushed relic
  /// crosses the ground between it and each of [relics].
  bool hqFits(CellRef cell, Iterable<CellRef> relics) {
    if (!fits(
      cell.x,
      cell.y,
      radiusOf(rules.hqSquareM),
      rules.gentleSlopes.last,
    )) {
      return false;
    }
    final labels = parts;
    final part = labels[cell.y * map.width + cell.x];
    return relics.every(
      (relic) => labels[relic.y * map.width + relic.x] == part,
    );
  }
}
