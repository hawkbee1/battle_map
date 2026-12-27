import 'dart:typed_data';

import 'package:battle_map/battle_map.dart';
import 'package:battle_map/map_import.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:test/test.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/import_fixtures.dart';

String terrainAt(MapData map, int x, int y) =>
    map.spec.terrainIndex[map.terrain[y * map.width + x]];

List<MapFeature> ofType(MapData map, String type) => [
  for (final feature in map.features.features)
    if (feature.type == type) feature,
];

Set<(int, int)> cellsOf(Iterable<MapFeature> features) => {
  for (final feature in features)
    for (final cell in feature.cells) (cell.x, cell.y),
};

/// A river down column 5, three cells wide with a `width` tag.
OsmElement river({String? width}) =>
    way({'waterway': 'river', 'width': ?width}, [(5.5, -1), (5.5, 9)]);

void main() {
  group('importMap', () {
    test('takes the heights in whole metres from zero, one per cell', () {
      final map = importTest(
        const [],
        elevation: bil(
          metres: 12.4,
          set: {1: -5, 2: -99999, 3: 70000, 4: 12.5},
        ),
      ).map;

      expect((map.width, map.depth), (10, 8));
      expect(map.heights.sublist(0, 6), [12, 0, 0, 0xFFFF, 13, 12]);
    });

    test('takes the heights in steps of height_step_m, each the mean of the '
        'height_mean_cells around it, cells with no data left out', () {
      final spec = ImportSpec.parse(
        testImportYaml.replaceFirst(
          'tile_size: 4\n',
          'tile_size: 4\nheight_step_m: 0.1\nheight_mean_cells: 3\n',
        ),
      );
      final map = importMap(
        spec: spec,
        elevationBil: bil(
          metres: 10,
          // (0, 0) higher, (2, 2) and the south-east corner with no data.
          set: {
            0: 14,
            22: -99999,
            for (final index in [68, 69, 78, 79]) index: -99999,
          },
        ),
        osm: const OsmExtract(elements: [], timestamp: '2026-11-20T00:00:00Z'),
        water: const {'river', 'lake'},
        elevationFetched: '2026-11-20',
      ).map;

      expect(map.spec.heightStepM, 0.1);
      // (14 + 3 × 10) / 4 at the corner; (14 + 7 × 10) / 8 beside it.
      expect(map.heights[0], 110);
      expect(map.heights[11], 105);
      expect(map.heights[22], 100);
      expect(map.heightM(0), closeTo(11, 1e-9));
      // Only cells with no data around: from zero.
      expect(map.heights[79], 0);
    });

    test('a shrunk map: real positions divided by shrink, real road widths, '
        'heights divided by height_shrink', () {
      const lambert = Lambert93();
      // A point [east] and [south] metres of real ground from the corner.
      LonLat real(double east, double south) => lambert.unproject(
        shrunkSpec.originX + east,
        shrunkSpec.originY - south,
      );
      final heights = ByteData(60 * 8 * 4);
      for (var index = 0; index < 60 * 8; index++) {
        heights.setFloat32(index * 4, 412.3, Endian.little);
      }
      final map = importMap(
        spec: shrunkSpec,
        elevationBil: heights.buffer.asUint8List(),
        osm: OsmExtract(
          elements: [
            OsmElement(
              type: OsmType.node,
              id: 1,
              tags: const {'natural': 'tree'},
              paths: [
                [real(1010, 50)],
              ],
            ),
            // A track of 6 m, north to south 500 m of ground east.
            OsmElement(
              type: OsmType.way,
              id: 2,
              tags: const {'highway': 'track', 'width': '6'},
              paths: [
                [real(510, -20), real(510, 180)],
              ],
            ),
          ],
          timestamp: '2026-12-27T00:00:00Z',
        ),
        water: const {'river', 'lake'},
        elevationFetched: '2026-12-27',
      ).map;

      expect(cellsOf(ofType(map, 'tree')), {(50, 2)});
      expect(
        [
          for (var x = 0; x < 60; x++)
            if (terrainAt(map, x, 4) == 'road') x,
        ],
        [24, 25, 26],
      );
      expect(map.heights.toSet(), {1374});
      expect(map.heights.first * map.spec.heightStepM, closeTo(137.4, 1e-9));
    });

    test('a file with shrink and height_shrink of 1 imports as one without '
        'them, byte for byte', () {
      final elements = [
        river(),
        way({'highway': 'primary', 'bridge': 'yes'}, [(2.5, 3.5), (8.5, 3.5)]),
        area({'landuse': 'forest'}, 0, 0, 3, 3),
        node({'natural': 'tree'}, 7.5, 1.5),
      ];
      SourceMapFiles sourceOf(ImportSpec spec) => importMap(
        spec: spec,
        elevationBil: bil(metres: 12.4, set: {3: 20}),
        osm: OsmExtract(elements: elements, timestamp: '2026-12-27T00:00:00Z'),
        water: const {'river', 'lake'},
        elevationFetched: '2026-12-27',
      ).map.toSource();
      final plain = sourceOf(testSpec);
      final ones = sourceOf(
        ImportSpec.parse(
          testImportYaml.replaceFirst(
            'tile_size: 4\n',
            'tile_size: 4\nshrink: 1\nheight_shrink: 1\n',
          ),
        ),
      );

      expect(ones.mapYaml, plain.mapYaml);
      expect(ones.heightsPng, plain.heightsPng);
      expect(ones.terrainPng, plain.terrainPng);
      expect(ones.objectsYaml, plain.objectsYaml);
    });

    test('refuses an elevation file of the wrong size', () {
      expect(
        () => importTest(const [], elevation: Uint8List(12)),
        throwsA(
          isA<MapFormatException>()
              .having((error) => error.file, 'file', elevationFile)
              .having(
                (error) => error.problem,
                'problem',
                'holds 12 bytes, not 10 × 8 32-bit heights',
              ),
        ),
      );
    });

    test('paints areas in rule order; an element takes its first rule', () {
      final result = importTest([
        area({'landuse': 'forest'}, 0, 0, 4, 4),
        area({'landuse': 'residential'}, 2, 2, 4, 4),
        // Forest before water in the rules: this one is forest.
        area({'landuse': 'forest', 'natural': 'water'}, 8, 0, 2, 2),
        // A line is no area.
        way({'landuse': 'forest'}, [(6, 6), (9, 6), (9, 7)]),
      ]);
      final map = result.map;

      expect(terrainAt(map, 0, 0), 'forest_floor');
      expect(terrainAt(map, 3, 3), 'town_street');
      expect(terrainAt(map, 5, 5), 'town_street');
      expect(terrainAt(map, 8, 0), 'forest_floor');
      expect(terrainAt(map, 7, 6), 'grass');
      expect(
        result.report,
        contains('areas[0] landuse=forest → forest_floor: 2 areas, 20 cells'),
      );
    });

    test('paints lines at their width; land never covers water', () {
      final map = importTest([
        area({'natural': 'water'}, 0, 4, 3, 3),
        river(width: '30 m'),
        way({'highway': 'track'}, [(0.5, 5.5), (9.5, 5.5)]),
      ]).map;

      expect(
        [for (var x = 0; x < 10; x++) terrainAt(map, x, 0)],
        [
          ...List.filled(4, 'grass'),
          'river',
          'river',
          'river',
          ...List.filled(3, 'grass'),
        ],
      );
      expect(terrainAt(map, 1, 5), 'lake');
      expect(terrainAt(map, 5, 5), 'river');
      expect(terrainAt(map, 3, 5), 'road');
      expect(terrainAt(map, 8, 5), 'road');
      expect(ofType(map, 'reinforced_bridge'), isEmpty);
    });

    test('bridges the water a bridge way crosses, from land to land', () {
      final result = importTest([
        river(),
        way({'highway': 'primary', 'bridge': 'yes'}, [(2.5, 3.5), (8.5, 3.5)]),
        // No bridge type for tracks.
        way({'highway': 'track', 'bridge': 'yes'}, [(2.5, 5.5), (8.5, 5.5)]),
        // Not a bridge.
        way({'highway': 'primary', 'bridge': 'no'}, [(2.5, 1.5), (8.5, 1.5)]),
      ]);
      final bridges = ofType(result.map, 'reinforced_bridge');

      expect(bridges, hasLength(1));
      expect(bridges.single.kind, FeatureKind.construction);
      expect(bridges.single.cells, [const CellRef(5, 3)]);
      expect(terrainAt(result.map, 5, 1), 'river');
      expect(
        result.report,
        contains(
          'lines[1] highway=primary → reinforced_bridge: 1 bridges, '
          '0 crossings left without one',
        ),
      );
    });

    test('a bridge way that ends over water goes on along the road joined '
        'at its end', () {
      final map = importTest([
        river(width: '30'),
        way({'highway': 'primary'}, [(0.5, 3.5), (3.5, 3.5)]),
        way({'highway': 'primary', 'bridge': 'yes'}, [(3.5, 3.5), (5.5, 3.5)]),
        way({'highway': 'track'}, [(9.5, 3.5), (5.5, 3.5)]),
        // Starts over water, after a road.
        way({'highway': 'primary'}, [(0.5, 5.5), (5.5, 5.5)]),
        way({'highway': 'primary', 'bridge': 'yes'}, [(5.5, 5.5), (9.5, 5.5)]),
      ]).map;

      expect(ofType(map, 'reinforced_bridge').map((b) => b.cells), [
        for (final row in [3, 5])
          [CellRef(4, row), CellRef(5, row), CellRef(6, row)],
      ]);
    });

    test('a bridge way goes on along the ways joined one after another '
        'until one leaves the water', () {
      final result = importTest([
        river(width: '30'),
        // West: a way over the water, then the road to land.
        way({'highway': 'primary'}, [(5.2, 3.5), (4.5, 3.5)]),
        way({'highway': 'primary'}, [(0.5, 3.5), (4.5, 3.5)]),
        way({'highway': 'primary', 'bridge': 'yes'}, [(5.2, 3.5), (5.8, 3.5)]),
        // East: the same, the other way round.
        way({'highway': 'primary'}, [(6.5, 3.5), (5.8, 3.5)]),
        way({'highway': 'primary'}, [(9.5, 3.5), (6.5, 3.5)]),
      ]);

      expect(ofType(result.map, 'reinforced_bridge').map((b) => b.cells), [
        [const CellRef(4, 3), const CellRef(5, 3), const CellRef(6, 3)],
      ]);
    });

    test('a bridge holds each water cell of its way once', () {
      final map = importTest([
        river(width: '30'),
        // Down and back up the river's middle column on the way across.
        way(
          {'highway': 'primary', 'bridge': 'yes'},
          [(2.5, 3.5), (5.5, 3.5), (5.5, 4.5), (5.5, 3.5), (8.5, 3.5)],
        ),
      ]).map;

      expect(ofType(map, 'reinforced_bridge').single.cells, const [
        CellRef(4, 3),
        CellRef(5, 3),
        CellRef(5, 4),
        CellRef(6, 3),
      ]);
    });

    test('leaves out the crossings with no land at an end, or across '
        'another bridge, and reports them', () {
      final result = importTest([
        river(width: '30'),
        area({'natural': 'water'}, 0, 6, 2, 2),
        way({'highway': 'primary', 'bridge': 'yes'}, [(2.5, 3.5), (8.5, 3.5)]),
        // The same crossing: one bridge.
        way({'highway': 'primary', 'bridge': 'yes'}, [(8.5, 3.5), (2.5, 3.5)]),
        // Ends over water.
        way({'highway': 'primary', 'bridge': 'yes'}, [(2.5, 1.5), (5.5, 1.5)]),
        // Starts over water.
        way({'highway': 'primary', 'bridge': 'yes'}, [(5.5, 0.5), (8.5, 0.5)]),
        // Comes from off the map.
        way({'highway': 'primary', 'bridge': 'yes'}, [(-2.5, 6.5), (3.5, 6.5)]),
        // Down the river onto the bridge of row 3.
        way(
          {'highway': 'primary', 'bridge': 'yes'},
          [(2.5, 2.5), (4.5, 2.5), (4.5, 3.5), (8.5, 3.5)],
        ),
      ]);

      expect(ofType(result.map, 'reinforced_bridge'), hasLength(1));
      expect(
        result.report,
        containsAllInOrder([
          endsWith(
            'reinforced_bridge: 1 bridges, 4 crossings left without one',
          ),
          matches(r'way \d+: water at \(4, 1\): no land at an end'),
          matches(r'way \d+: water at \(5, 0\): no land at an end'),
          matches(r'way \d+: water at \(0, 6\): no land at an end'),
          matches(r'way \d+: water at \(4, 2\): crosses a bridge'),
        ]),
      );
    });

    test('places objects at points, along lines and in areas, each on '
        'free land', () {
      final result = importTest([
        river(),
        way({'highway': 'track'}, [(0.5, 2.5), (9.5, 2.5)]),
        // Two cells, one of them on the road.
        area({'building': 'yes'}, 7, 1, 1, 2),
        // Too small to hold a cell's centre: on the cell of its middle.
        area({'building': 'house'}, 8.1, 5.1, 0.3, 0.3),
        // On water: nothing left.
        area({'building': 'yes'}, 5.1, 6.1, 0.3, 0.3),
        node({'natural': 'tree'}, 1.5, 1.5),
        // On a starting point.
        node({'natural': 'tree'}, 0.5, 0.5),
        // Along a line, one tree on each free cell.
        way({'barrier': 'hedge'}, [(3.5, 4.5), (7.5, 4.5)]),
        area({'landuse': 'forest'}, 0, 5, 2, 2),
        // An area rule on a line: nothing.
        way({'barrier': 'wall'}, [(0.5, 3.5), (2.5, 3.5)]),
      ]);
      final map = result.map;

      expect(ofType(map, 'building').map((b) => b.cells), [
        [const CellRef(7, 1)],
        [const CellRef(8, 5)],
      ]);
      expect(ofType(map, 'building').first.kind, FeatureKind.object);
      expect(cellsOf(ofType(map, 'tree')), {
        (1, 1),
        (3, 4),
        (4, 4),
        (6, 4),
        (7, 4),
        (0, 5),
        (1, 5),
        (0, 6),
        (1, 6),
      });
      expect(ofType(map, 'tree'), hasLength(9));
      expect(ofType(map, 'wall'), isEmpty);
      expect(
        result.report,
        contains('objects[0] building=* → building: 3 elements, 2 objects'),
      );
    });

    test('with block_cells, an each-cell rule puts one object on each '
        'block of the cells it takes', () {
      final spec = ImportSpec.parse(
        testImportYaml
            .replaceFirst(
              'shape: line, each_cell: true',
              'shape: line, each_cell: true, block_cells: 2',
            )
            .replaceFirst(
              'shape: area, each_cell: true',
              'shape: area, each_cell: true, block_cells: 2',
            ),
      );
      final map = importMap(
        spec: spec,
        elevationBil: bil(metres: 10),
        osm: OsmExtract(
          elements: [
            way({'barrier': 'hedge'}, [(0.5, 4.5), (4.5, 4.5)]),
            area({'landuse': 'forest'}, 6, 2, 2, 2),
          ],
          timestamp: '2026-11-20T00:00:00Z',
        ),
        water: const {'river', 'lake'},
        elevationFetched: '2026-11-20',
      ).map;

      expect(ofType(map, 'tree').map((tree) => tree.cells), [
        [const CellRef(0, 4), const CellRef(1, 4)],
        [const CellRef(2, 4), const CellRef(3, 4)],
        [const CellRef(4, 4)],
        [
          const CellRef(6, 2),
          const CellRef(7, 2),
          const CellRef(6, 3),
          const CellRef(7, 3),
        ],
      ]);
    });

    test('builds up a town in blocks: its free cells and its buildings '
        'regrouped by squares, each square by the cells that touch', () {
      final result = importTest([
        // Town on columns 0 to 4, rows 2 to 5, but for a road on row 4.
        area({'landuse': 'residential'}, 0, 2, 5, 4),
        way({'highway': 'track'}, [(0, 4.5), (5, 4.5)]),
        // A building of two cells, one on the town and one off it.
        area({'building': 'yes'}, 4, 2, 2, 1),
        // A building off the town: left as it is.
        area({'building': 'yes'}, 8, 0, 1, 1),
        // A tree in the town keeps its cell.
        node({'natural': 'tree'}, 1.5, 3.5),
      ]);
      final map = result.map;
      final buildings = ofType(map, 'building');

      expect(buildings.map((b) => b.cells), [
        // What the town left of the two-cell building.
        [const CellRef(5, 2)],
        [const CellRef(8, 0)],
        // Squares of 2 × 2 cells: (0, 2) to (1, 3) without the tree.
        [const CellRef(0, 2), const CellRef(1, 2), const CellRef(0, 3)],
        [
          const CellRef(2, 2),
          const CellRef(3, 2),
          const CellRef(2, 3),
          const CellRef(3, 3),
        ],
        [const CellRef(4, 2), const CellRef(4, 3)],
        [const CellRef(0, 5), const CellRef(1, 5)],
        [const CellRef(2, 5), const CellRef(3, 5)],
        [const CellRef(4, 5)],
      ]);
      expect(cellsOf(ofType(map, 'tree')), {(1, 3)});
      expect(
        result.report,
        contains(
          'blocks[0] town_street → building: 13 cells built up, '
          '1 objects regrouped, 6 objects',
        ),
      );
    });

    test('a line rule with keep_free leaves its cells to no object and no '
        'block: a way through a wood and a town', () {
      final spec = ImportSpec.parse(
        testImportYaml.replaceFirst(
          'terrain: road, width_m: 10}',
          'terrain: grass, width_m: 10, keep_free: true}',
        ),
      );
      final result = importMap(
        spec: spec,
        elevationBil: bil(metres: 10),
        osm: OsmExtract(
          elements: [
            // A wood on columns 0 to 3, a town on columns 5 to 9, rows 1
            // to 3; the way along row 2 through both.
            area({'landuse': 'forest'}, 0, 1, 4, 3),
            area({'landuse': 'residential'}, 5, 1, 5, 3),
            way({'highway': 'track'}, [(0, 2.5), (10, 2.5)]),
            // A building on the way: left out.
            area({'building': 'yes'}, 6, 2, 1, 1),
          ],
          timestamp: '2026-12-27T00:00:00Z',
        ),
        water: const {'river', 'lake'},
        elevationFetched: '2026-12-27',
      );
      final map = result.map;

      expect([
        for (var x = 0; x < 10; x++) terrainAt(map, x, 2),
      ], List.filled(10, 'grass'));
      expect(cellsOf(ofType(map, 'tree')), {
        for (final y in [1, 3])
          for (var x = 0; x < 4; x++) (x, y),
      });
      expect(cellsOf(ofType(map, 'building')), {
        for (final y in [1, 3])
          for (var x = 5; x < 10; x++) (x, y),
      });
      expect(
        result.report,
        contains(
          'lines[2] highway=track → grass, kept free: 1 lines, 10 cells',
        ),
      );
    });

    test('a block splits where its cells do not touch inside its square', () {
      final result = importTest([
        area({'landuse': 'residential'}, 6, 2, 2, 2),
        // A tree on each of the other diagonal: two blocks of one cell.
        node({'natural': 'tree'}, 7.5, 2.5),
        node({'natural': 'tree'}, 6.5, 3.5),
      ]);

      expect(ofType(result.map, 'building').map((b) => b.cells), [
        [const CellRef(6, 2)],
        [const CellRef(7, 3)],
      ]);
    });

    test('keeps the starting points, writes the attribution, and passes the '
        'builder', () {
      final result = importTest([
        river(),
        way({'highway': 'primary', 'bridge': 'yes'}, [(2.5, 3.5), (8.5, 3.5)]),
        area({'landuse': 'forest'}, 0, 0, 3, 3),
      ]);
      final spec = result.map.spec;

      expect(spec.name, 'test_area');
      expect(spec.teams, testSpec.teams);
      expect(spec.relics, testSpec.relics);
      expect(spec.attribution, [
        contains('© OpenStreetMap contributors, ODbL 1.0'),
        contains('IGN, RGE ALTI®, Licence Ouverte 2.0'),
      ]);
      expect(spec.attribution.first, endsWith('data of 2026-11-05T21:12:51Z.'));
      expect(spec.attribution.last, endsWith('fetched 2026-11-05.'));
      expect(
        result.report.last,
        'terrain cells: grass 57, forest_floor 9, road 6, town_street 0, '
        'river 8, lake 0',
      );
      expect(checkMap(result.map, parsePlanData()), [
        // The test area has no island sky for its fifth relic.
        isA<MapProblem>().having((p) => p.object, 'object', 'relics[4]'),
      ]);
    });
  });
}
