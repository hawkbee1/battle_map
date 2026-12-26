import 'dart:typed_data';

import 'package:battle_map/battle_map.dart';
import 'package:battle_map/map_import.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:battle_rules/battle_rules.dart';
import 'package:test/test.dart';

import '../../helpers/fixtures.dart';

const _terrains = ['grass', 'road', 'forest_floor', 'lake'];

/// A map of [width] × [depth] cells of 2 m: the terrain of each cell (an
/// index of [_terrains]) and its height in decimetres.
MapData _map({
  int width = 300,
  int depth = 160,
  int Function(int x, int y)? terrain,
  int Function(int x, int y)? height,
  List<MapFeature> features = const [],
}) => MapData(
  spec: const MapSpec(
    name: 'test',
    cellSizeM: 2,
    heightStepM: 0.1,
    terrainIndex: _terrains,
    teams: {},
    relics: [],
  ),
  width: width,
  depth: depth,
  heights: Uint16List.fromList([
    for (var y = 0; y < depth; y++)
      for (var x = 0; x < width; x++) height?.call(x, y) ?? 0,
  ]),
  terrain: Uint8List.fromList([
    for (var y = 0; y < depth; y++)
      for (var x = 0; x < width; x++) terrain?.call(x, y) ?? 0,
  ]),
  features: MapFeatures(features: features),
);

const _west = CellRef(20, 80);
const _east = CellRef(280, 80);

void main() {
  late GameData data;

  setUpAll(() => data = parsePlanData());

  StartPlacer placer(MapData map, [StartRules rules = const StartRules()]) =>
      StartPlacer(
        map: map,
        terrain: data.terrain,
        push: data.combat.push,
        rules: rules,
      );

  group('StartPlacer', () {
    test('places the HQs on their points of open ground, the middle relic at '
        'the same push cost from both and the pairs mirrored', () {
      final starts = placer(_map());
      final placement = starts.place(_west, _east);
      final [west, east] = placement.hqs;
      final a = starts.ground.pushCostsFrom(west);
      final b = starts.ground.pushCostsFrom(east);
      double from(Float64List field, CellRef c) => field[c.y * 300 + c.x];
      final total = from(a, east);
      final relics = placement.relics;

      expect(placement.hqs, [_west, _east]);
      expect(relics, hasLength(5));
      expect(
        (from(a, relics[2]) - from(b, relics[2])).abs(),
        lessThan(0.01 * total),
      );
      for (final (near, far) in [
        (relics[0], relics[3]),
        (relics[1], relics[4]),
      ]) {
        expect(from(a, near), closeTo(from(b, far), 0.02 * total));
        expect(from(b, near), closeTo(from(a, far), 0.02 * total));
        expect(near.x, lessThan(150));
        expect(far.x, greaterThan(150));
      }
      final points = [...placement.hqs, ...relics];
      for (final (i, p) in points.indexed) {
        for (final q in points.skip(i + 1)) {
          expect(
            (p.x - q.x).abs() >= 50 || (p.y - q.y).abs() >= 50,
            isTrue,
            reason: '$p and $q are less than 100 m apart',
          );
        }
      }
      expect(placement.report.first, contains('100.0 % of the cells'));
      expect(
        placement.report,
        contains(
          '  push AP between the HQs: '
          '${total.round()}',
        ),
      );
    });

    test('moves an HQ off a cell an object holds', () {
      final placement = placer(
        _map(
          features: const [
            MapFeature(
              kind: FeatureKind.object,
              type: 'tree',
              cells: [CellRef(20, 80)],
            ),
          ],
        ),
      ).place(_west, _east);

      expect(placement.hqs.first, isNot(_west));
      expect(placement.report[1], startsWith('teams.2[0] (20, 80) -> '));
    });

    test('takes a steeper slope when no place is gentle enough', () {
      // Rising 10 % eastward: 0.2 m a cell of 2 m.
      final placement = placer(_map(height: (x, y) => 2 * x))
          .place(_west, _east);

      expect(placement.hqs, [_west, _east]);
      expect(placement.report, contains('  no place at a slope of 8 %'));
    });

    test('moves the HQs to the far ends of the ground a pushed relic '
        'crosses when water cuts the second side off', () {
      // West of the water, 280 × 600 m.
      final placement = placer(
        _map(depth: 300, terrain: (x, y) => x >= 140 && x < 160 ? 3 : 0),
      ).place(const CellRef(20, 150), const CellRef(280, 150));

      expect(
        placement.report,
        contains(startsWith('teams.2[0] (20, 150) -> ')),
      );
      expect(placement.report, contains(endsWith('moved to the far end')));
      for (final point in [...placement.hqs, ...placement.relics]) {
        expect(point.x, lessThan(140), reason: '$point');
      }
    });

    test('looks farther for a pair of relics when none is near its '
        'points', () {
      final placement = placer(
        _map(),
        const StartRules(pairReachM: 4),
      ).place(_west, _east);

      expect(placement.report, contains(contains('searching within')));
    });

    test('throws when a pair of relics has no places', () {
      expect(
        () => placer(
          _map(),
          const StartRules(pairReachM: 2, maxPairReachM: 2),
        ).place(_west, _east),
        throwsA(
          isA<NoStartPlaceException>().having(
            (e) => e.point,
            'point',
            'relics[0]',
          ),
        ),
      );
    });

    test('throws when no place fits an HQ', () {
      expect(
        () => placer(_map(terrain: (x, y) => 2)).place(_west, _east),
        throwsA(
          isA<NoStartPlaceException>().having(
            (e) => e.toString(),
            'toString',
            'teams.2[0]: no place fits',
          ),
        ),
      );
    });
  });

  group('StartPlacement', () {
    test('writes the teams and relics keys of an import file', () {
      const placement = StartPlacement(
        hqs: [CellRef(1, 2), CellRef(3, 4)],
        relics: [CellRef(5, 6), CellRef(7, 8)],
        report: [],
      );

      expect(
        placement.toYaml(),
        'teams:\n  2: [[1, 2], [3, 4]]\nrelics: [[5, 6], [7, 8]]\n',
      );
    });
  });
}
