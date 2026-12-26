import 'package:battle_map/battle_map.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:battle_rules/battle_rules.dart';
import 'package:test/test.dart';

import '../helpers/fixtures.dart';

const _width = 40;
const _depth = 20;
const _middle = CellRef(20, 10);

void main() {
  late GameData data;

  setUpAll(() => data = parsePlanData());

  /// A map of 40 × 20 cells of 2 m: the terrain of each cell and its
  /// height in metres, grass and flat by default.
  StartGround ground({
    String Function(int x, int y)? terrain,
    double Function(int x, int y)? height,
    Map<CellRef, Set<String>> objects = const {},
    Map<CellRef, Set<String>> constructions = const {},
    Map<String, Map<(int, int), NavCell>> islands = const {},
    List<SurfaceLink> links = const [],
  }) => StartGround(
    map: NavigationMap(
      cellSizeM: 2,
      width: _width,
      depth: _depth,
      ground: [
        for (var y = 0; y < _depth; y++)
          for (var x = 0; x < _width; x++)
            NavCell(
              height: height?.call(x, y) ?? 0,
              terrain: terrain?.call(x, y) ?? 'grass',
            ),
      ],
      waterTerrains: waterTerrainsOf(data.terrain),
      islands: islands,
      objects: objects,
      constructions: constructions,
      links: links,
    ),
    terrain: data.terrain,
    push: data.combat.push,
  );

  /// Whether an HQ's square fits around [cell] at a slope of 15 %.
  bool hqSquare(StartGround on, CellRef cell) =>
      on.fits(cell.x, cell.y, on.radiusOf(on.rules.hqSquareM), 0.15);

  group('StartGround', () {
    test('an HQ needs a square of 13 cells of 2 m, a relic of 3', () {
      final flat = ground();

      expect(flat.radiusOf(flat.rules.hqSquareM), 6);
      expect(flat.radiusOf(flat.rules.relicSquareM), 1);
    });

    test('fits a square on open, flat ground within the map', () {
      final flat = ground();

      expect(hqSquare(flat, _middle), isTrue);
      expect(hqSquare(flat, const CellRef(6, 6)), isTrue);
      expect(hqSquare(flat, const CellRef(33, 13)), isTrue);
    });

    test('does not fit a square that leaves the map', () {
      final flat = ground();

      for (final cell in const [
        CellRef(5, 10),
        CellRef(34, 10),
        CellRef(20, 5),
        CellRef(20, 14),
      ]) {
        expect(hqSquare(flat, cell), isFalse, reason: '$cell');
      }
    });

    test('does not fit a square with an object, a construction or a '
        "link's end on its ground", () {
      final cell = CellRef(_middle.x + 6, _middle.y - 6);

      expect(
        hqSquare(
          ground(
            objects: {
              cell: {'tree'},
            },
          ),
          _middle,
        ),
        isFalse,
      );
      expect(
        hqSquare(
          ground(
            constructions: {
              cell: {'road_segment'},
            },
          ),
          _middle,
        ),
        isFalse,
      );
      expect(
        hqSquare(
          ground(
            islands: {
              'sky': {(30, 10): const NavCell(height: 10, terrain: 'grass')},
            },
            links: [
              SurfaceLink(
                kind: LinkKind.ladder,
                from: cell,
                to: const CellRef(30, 10, surface: 'sky'),
              ),
            ],
          ),
          _middle,
        ),
        isFalse,
      );
    });

    test('an object on a floating island does not hold the ground below', () {
      final above = ground(
        islands: {
          'sky': {
            (_middle.x, _middle.y): const NavCell(height: 10, terrain: 'grass'),
          },
        },
        objects: {
          CellRef(_middle.x, _middle.y, surface: 'sky'): {'tree'},
        },
      );

      expect(hqSquare(above, _middle), isTrue);
    });

    test('does not fit a square on terrain that is not open', () {
      final wooded = ground(
        terrain: (x, y) => x == 25 ? 'forest_floor' : 'grass',
      );

      expect(hqSquare(wooded, _middle), isFalse);
      expect(hqSquare(wooded, const CellRef(10, 10)), isTrue);
    });

    test('fits a square rising at most the slope over its width', () {
      // 10 %: 0.2 m a cell of 2 m.
      final rising = ground(height: (x, y) => 0.2 * x);
      const radius = 6;

      expect(rising.fits(_middle.x, _middle.y, radius, 0.15), isTrue);
      expect(rising.fits(_middle.x, _middle.y, radius, 0.08), isFalse);
    });

    test('prices a push from a cell, infinity across water', () {
      final cut = ground(terrain: (x, y) => x == 20 ? 'lake' : 'grass');
      final costs = cut.pushCostsFrom(const CellRef(10, 10));

      expect(costs[10 * _width + 10], 0);
      expect(costs[10 * _width + 15], greaterThan(0));
      expect(costs[10 * _width + 30], double.infinity);
      expect(cut.parts[10 * _width + 10], isNot(cut.parts[10 * _width + 30]));
    });
  });

  group('StartGround.hqFits', () {
    test('HQ-01: an HQ fits where its square does and a pushed relic '
        'crosses to every relic', () {
      final flat = ground();

      expect(
        flat.hqFits(_middle, const [CellRef(2, 2), CellRef(37, 17)]),
        isTrue,
      );
    });

    test('takes the last of the gentle slopes', () {
      // 12 %: steeper than the first gentle slope, within the last.
      final rising = ground(height: (x, y) => 0.24 * x);

      expect(rising.hqFits(_middle, const []), isTrue);
    });

    test('an HQ does not fit where water cuts a relic off', () {
      final cut = ground(terrain: (x, y) => x == 30 ? 'lake' : 'grass');

      expect(cut.hqFits(const CellRef(12, 10), const [CellRef(2, 2)]), isTrue);
      expect(
        cut.hqFits(const CellRef(12, 10), const [
          CellRef(2, 2),
          CellRef(35, 10),
        ]),
        isFalse,
      );
    });

    test('an HQ does not fit where its square does not', () {
      final wooded = ground(
        terrain: (x, y) => x > 15 ? 'forest_floor' : 'grass',
      );

      expect(wooded.hqFits(_middle, const []), isFalse);
    });
  });
}
