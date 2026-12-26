import 'dart:math' as math;

import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:battle_rules/battle_rules.dart';

/// A side of the map: north is row 0, west is column 0.
enum MapSide {
  /// Column 0.
  west,

  /// The last column.
  east,

  /// Row 0.
  north,

  /// The last row.
  south,
}

/// {@template start_area}
/// Where a team's HQ may start (HQ-01, decision 271), in cells of the map.
/// {@endtemplate}
sealed class StartArea {
  /// {@macro start_area}
  const new();

  /// Whether [cell] is in the area.
  bool contains(CellRef cell);

  /// A cell of the area drawn with [random], every cell as likely.
  CellRef draw(SeededRandom random);
}

/// {@template start_band}
/// A band along one [side] of the map: the side's whole length, [depth]
/// cells deep.
/// {@endtemplate}
final class StartBand extends StartArea {
  /// {@macro start_band}
  const new({
    required this.side,
    required this.left,
    required this.top,
    required this.width,
    required this.depth,
  });

  /// The side it runs along.
  final MapSide side;

  /// Its westmost column.
  final int left;

  /// Its northmost row.
  final int top;

  /// Its columns.
  final int width;

  /// Its rows.
  final int depth;

  @override
  bool contains(CellRef cell) =>
      cell.x >= left &&
      cell.x < left + width &&
      cell.y >= top &&
      cell.y < top + depth;

  @override
  CellRef draw(SeededRandom random) => CellRef(
    left + (random.nextDouble() * width).floor(),
    top + (random.nextDouble() * depth).floor(),
  );
}

/// {@template start_circle}
/// A circle of [radius] cells around a team's starting point [centre],
/// within the map's [mapWidth] × [mapDepth] cells.
/// {@endtemplate}
final class StartCircle extends StartArea {
  /// {@macro start_circle}
  const new({
    required this.centre,
    required this.radius,
    required this.mapWidth,
    required this.mapDepth,
  });

  /// The team's starting point.
  final CellRef centre;

  /// Its radius, in cells.
  final double radius;

  /// The map's columns.
  final int mapWidth;

  /// The map's rows.
  final int mapDepth;

  @override
  bool contains(CellRef cell) =>
      cell.x >= 0 &&
      cell.y >= 0 &&
      cell.x < mapWidth &&
      cell.y < mapDepth &&
      math.pow(cell.x - centre.x, 2) + math.pow(cell.y - centre.y, 2) <=
          radius * radius;

  @override
  CellRef draw(SeededRandom random) {
    final reach = radius.floor();
    final left = math.max(0, centre.x - reach);
    final top = math.max(0, centre.y - reach);
    final width = math.min(mapWidth - 1, centre.x + reach) - left + 1;
    final depth = math.min(mapDepth - 1, centre.y + reach) - top + 1;
    // Draws in the square around the circle until the cell is in it: the
    // centre always is, so this ends.
    while (true) {
      final cell = CellRef(
        left + (random.nextDouble() * width).floor(),
        top + (random.nextDouble() * depth).floor(),
      );
      if (contains(cell)) return cell;
    }
  }
}

/// The starting areas of the teams of a map of [width] × [depth] cells
/// whose starting points for that many teams are [starts], one per team in
/// the same order (HQ-01, decision 271, Q-HQ-23).
///
/// Up to 4 teams, each team takes a side of the map: the sides are given
/// so that the starting points are nearest to them in total, the first
/// such way in the order west, east, north, south when two are as near.
/// Its band runs the side's whole length and is [HqStartSettings]
/// `bandDepthFraction` of the map deep across the side; with 3 or 4 teams,
/// neighbouring bands share their corner square. Above 4 teams, each area
/// is a circle around its starting point, `circleRadiusFraction` of the
/// map's shorter side.
List<StartArea> startAreas({
  required int width,
  required int depth,
  required List<CellRef> starts,
  required HqStartSettings settings,
}) {
  if (starts.length > MapSide.values.length) {
    final radius = settings.circleRadiusFraction * math.min(width, depth);
    return [
      for (final start in starts)
        StartCircle(
          centre: start,
          radius: radius,
          mapWidth: width,
          mapDepth: depth,
        ),
    ];
  }
  int deep(int across) =>
      math.max(1, (settings.bandDepthFraction * across).round());
  StartBand band(MapSide side) => switch (side) {
    MapSide.west => StartBand(
      side: side,
      left: 0,
      top: 0,
      width: deep(width),
      depth: depth,
    ),
    MapSide.east => StartBand(
      side: side,
      left: width - deep(width),
      top: 0,
      width: deep(width),
      depth: depth,
    ),
    MapSide.north => StartBand(
      side: side,
      left: 0,
      top: 0,
      width: width,
      depth: deep(depth),
    ),
    MapSide.south => StartBand(
      side: side,
      left: 0,
      top: depth - deep(depth),
      width: width,
      depth: deep(depth),
    ),
  };
  int distance(CellRef start, MapSide side) => switch (side) {
    MapSide.west => start.x,
    MapSide.east => width - 1 - start.x,
    MapSide.north => start.y,
    MapSide.south => depth - 1 - start.y,
  };
  List<MapSide>? best;
  var low = -1;
  void assign(List<MapSide> taken, int total) {
    if (taken.length == starts.length) {
      if (best == null || total < low) (best, low) = ([...taken], total);
      return;
    }
    for (final side in MapSide.values) {
      if (taken.contains(side)) continue;
      assign([...taken, side], total + distance(starts[taken.length], side));
    }
  }

  assign(const [], 0);
  return [for (final side in best!) band(side)];
}
