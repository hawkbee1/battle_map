import 'dart:io';

import 'package:battle_map/battle_map.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:battle_rules/battle_rules.dart';
import 'package:test/test.dart';

import '../helpers/fixtures.dart';

const _settings = HqStartSettings(
  bandDepthFraction: 0.1,
  circleRadiusFraction: 0.1,
  tries: 200,
);

/// The cells of [area] on a map of [width] × [depth] cells.
Set<(int, int)> _cells(StartArea area, int width, int depth) => {
  for (var y = 0; y < depth; y++)
    for (var x = 0; x < width; x++)
      if (area.contains(CellRef(x, y))) (x, y),
};

/// The squares from ([x], [y]) [size] cells wide.
Set<(int, int)> _square(int x, int y, int size) => {
  for (var dy = 0; dy < size; dy++)
    for (var dx = 0; dx < size; dx++) (x + dx, y + dy),
};

void main() {
  group('startAreas', () {
    test('HQ-01 on mesnil_au_grain, two teams take the west and the east '
        '50 m, the whole 500 m north to south (decision 271)', () {
      final spec = MapSpec.parse(
        File('maps/built/mesnil_au_grain/$mapFile').readAsStringSync(),
      );
      final settings = parsePlanData().battle.hqStart;
      final areas = startAreas(
        width: spec.width!,
        depth: spec.depth!,
        starts: spec.teams[2]!,
        settings: settings,
      );
      expect(spec.cellSizeM, equals(2));
      expect(
        areas
            .cast<StartBand>()
            .map((b) => (b.side, b.left, b.top, b.width, b.depth))
            .toList(),
        equals([
          (MapSide.west, 0, 0, 25, 250),
          (MapSide.east, 225, 0, 25, 250),
        ]),
      );
    });

    test('HQ-01 four teams on a square map: the bands meet only in their '
        'corner squares', () {
      final areas = startAreas(
        width: 100,
        depth: 100,
        starts: const [
          CellRef(50, 2),
          CellRef(97, 50),
          CellRef(50, 96),
          CellRef(4, 50),
        ],
        settings: _settings,
      );
      expect(
        areas.cast<StartBand>().map((b) => b.side).toList(),
        equals([MapSide.north, MapSide.east, MapSide.south, MapSide.west]),
      );
      final cells = [for (final area in areas) _cells(area, 100, 100)];
      final (north, east, south, west) = (
        cells[0],
        cells[1],
        cells[2],
        cells[3],
      );
      expect(north.length, equals(100 * 10));
      expect(north.intersection(east), equals(_square(90, 0, 10)));
      expect(east.intersection(south), equals(_square(90, 90, 10)));
      expect(south.intersection(west), equals(_square(0, 90, 10)));
      expect(west.intersection(north), equals(_square(0, 0, 10)));
      expect(north.intersection(south), isEmpty);
      expect(east.intersection(west), isEmpty);
    });

    test('HQ-01 three teams take the three sides nearest their points in '
        'total, not each the nearest in turn', () {
      // The first point is nearest the west, but the third is nearer
      // still: the first takes the north.
      final areas = startAreas(
        width: 200,
        depth: 100,
        starts: const [CellRef(20, 30), CellRef(190, 50), CellRef(5, 60)],
        settings: _settings,
      );
      expect(
        areas.cast<StartBand>().map((b) => b.side).toList(),
        equals([MapSide.north, MapSide.east, MapSide.west]),
      );
    });

    test('HQ-01 points as near two sides take them west before east', () {
      final areas = startAreas(
        width: 101,
        depth: 300,
        starts: const [CellRef(50, 150), CellRef(50, 140)],
        settings: _settings,
      );
      expect(
        areas.cast<StartBand>().map((b) => b.side).toList(),
        equals([MapSide.west, MapSide.east]),
      );
    });

    test('HQ-01 a band is at least one cell deep', () {
      final areas = startAreas(
        width: 4,
        depth: 4,
        starts: const [CellRef(0, 2), CellRef(3, 2)],
        settings: _settings,
      );
      expect(
        areas.cast<StartBand>().map((b) => (b.left, b.width)).toList(),
        equals([(0, 1), (3, 1)]),
      );
    });

    test('HQ-01 above four teams, each area is a circle a tenth of the '
        "shorter side around its team's point", () {
      const starts = [
        CellRef(10, 10),
        CellRef(100, 50),
        CellRef(190, 90),
        CellRef(10, 90),
        CellRef(190, 10),
      ];
      final areas = startAreas(
        width: 200,
        depth: 100,
        starts: starts,
        settings: _settings,
      );
      expect(
        areas.cast<StartCircle>().map((c) => (c.centre, c.radius)).toList(),
        equals([for (final start in starts) (start, 10.0)]),
      );
      final middle = areas[1];
      expect(middle.contains(const CellRef(110, 50)), isTrue);
      expect(middle.contains(const CellRef(108, 56)), isTrue);
      expect(middle.contains(const CellRef(108, 57)), isFalse);
      expect(middle.contains(const CellRef(111, 50)), isFalse);
    });
  });

  group(StartArea, () {
    test('HQ-01 a band draws its cells, each about as often', () {
      const band = StartBand(
        side: MapSide.south,
        left: 0,
        top: 7,
        width: 4,
        depth: 3,
      );
      final random = XorshiftRandom(7);
      final counts = <CellRef, int>{};
      for (var draw = 0; draw < 1200; draw++) {
        final cell = band.draw(random);
        counts[cell] = (counts[cell] ?? 0) + 1;
      }
      expect(counts.keys.every(band.contains), isTrue);
      expect(counts, hasLength(12));
      expect(counts.values.every((n) => n > 60), isTrue);
    });

    test('HQ-01 a band holds only its own cells', () {
      const band = StartBand(
        side: MapSide.east,
        left: 90,
        top: 0,
        width: 10,
        depth: 50,
      );
      expect(band.contains(const CellRef(90, 0)), isTrue);
      expect(band.contains(const CellRef(99, 49)), isTrue);
      expect(band.contains(const CellRef(89, 10)), isFalse);
      expect(band.contains(const CellRef(100, 10)), isFalse);
      expect(band.contains(const CellRef(95, -1)), isFalse);
      expect(band.contains(const CellRef(95, 50)), isFalse);
    });

    test("HQ-01 a circle at the map's corner draws only cells of the map "
        'in it', () {
      const circle = StartCircle(
        centre: CellRef(1, 2),
        radius: 5,
        mapWidth: 20,
        mapDepth: 20,
      );
      final random = XorshiftRandom(3);
      final drawn = {
        for (var draw = 0; draw < 500; draw++) circle.draw(random),
      };
      expect(drawn.every(circle.contains), isTrue);
      expect(drawn, contains(const CellRef(0, 0)));
      expect(drawn, contains(const CellRef(6, 2)));
      expect(circle.contains(const CellRef(-1, 2)), isFalse);
      expect(circle.contains(const CellRef(1, -1)), isFalse);
    });

    test('HQ-01 a circle at the far corner stays in the map', () {
      const circle = StartCircle(
        centre: CellRef(19, 18),
        radius: 3,
        mapWidth: 20,
        mapDepth: 20,
      );
      expect(circle.contains(const CellRef(20, 18)), isFalse);
      expect(circle.contains(const CellRef(19, 20)), isFalse);
      final random = XorshiftRandom(5);
      final drawn = {
        for (var draw = 0; draw < 300; draw++) circle.draw(random),
      };
      expect(drawn.every(circle.contains), isTrue);
      expect(drawn, contains(const CellRef(19, 19)));
    });
  });
}
