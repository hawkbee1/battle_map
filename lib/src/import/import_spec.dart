import 'package:battle_map/src/map_format.dart';
import 'package:battle_map/src/yaml_reader.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';

/// The name of an import file.
const importFile = 'import.yaml';

/// The version of the import file this package reads.
const importFormatVersion = 1;

/// The elevation sources the importer reads (stack decision 5): IGN RGE
/// ALTI for France, in Lambert-93.
const elevationSources = {'ign_rge_alti'};

/// {@template tag_filter}
/// Which OpenStreetMap elements a rule takes: each key of [tags] must be
/// on the element with one of its values; a null set takes any value
/// (`'*'` in the file).
/// {@endtemplate}
final class TagFilter {
  /// {@macro tag_filter}
  const new(this.tags);

  /// The keys, and the values each key may have; null for any value.
  final Map<String, Set<String>?> tags;

  /// Whether the element tagged [elementTags] passes.
  bool matches(Map<String, String> elementTags) => tags.entries.every((tag) {
    final value = elementTags[tag.key];
    return value != null && (tag.value?.contains(value) ?? true);
  });

  @override
  String toString() => [
    for (final MapEntry(:key, :value) in tags.entries)
      '$key=${value?.join('|') ?? '*'}',
  ].join(',');
}

/// {@template area_rule}
/// Paints the cells inside the areas that pass [filter] with [terrain].
/// {@endtemplate}
final class AreaRule {
  /// {@macro area_rule}
  const new({required this.filter, required this.terrain});

  /// The areas it paints.
  final TagFilter filter;

  /// Their terrain type.
  final String terrain;
}

/// {@template line_rule}
/// Paints the cells along the lines that pass [filter] with [terrain],
/// [widthM] wide unless the line has a `width` tag. With a [bridge] type,
/// the parts of those lines tagged `bridge` that cross water become
/// bridges of that type. With [keepFree], no object and no block of
/// buildings stands on the cells it paints: a road left out of a map
/// stays a way through woods and towns.
/// {@endtemplate}
final class LineRule {
  /// {@macro line_rule}
  const new({
    required this.filter,
    required this.terrain,
    required this.widthM,
    this.bridge,
    this.keepFree = false,
  });

  /// The lines it paints.
  final TagFilter filter;

  /// Their terrain type.
  final String terrain;

  /// Their width, in metres, when they have no `width` tag.
  final double widthM;

  /// The object type of their bridges over water; null for none.
  final String? bridge;

  /// Whether the cells it paints stay free of objects and blocks.
  final bool keepFree;
}

/// Where an object rule puts objects.
enum ObjectShape {
  /// On the cell of a node, or of the middle of a way.
  point,

  /// On the cells along a way.
  line,

  /// On the cells inside an area; on the cell of its middle when it covers
  /// none.
  area,
}

/// {@template object_rule}
/// Puts objects of [type] on the elements that pass [filter], at their
/// [shape]: one object on all its cells, or one on each cell with
/// [eachCell], or with [blockCells] above 1 one on each block: the cells
/// of one square of [blockCells] × [blockCells] that touch side by side,
/// so that small cells still get one tree a few metres across. Never on
/// water, on a cell of a terrain in [notOn], on a cell another object
/// holds, on a starting point, or on a cell a line rule keeps free.
/// {@endtemplate}
final class ObjectRule {
  /// {@macro object_rule}
  const new({
    required this.filter,
    required this.type,
    required this.shape,
    this.eachCell = false,
    this.blockCells = 1,
    this.notOn = const {},
  });

  /// The elements it takes.
  final TagFilter filter;

  /// The object type, a key of `terrain.yaml` `objects`.
  final String type;

  /// Point, line or area.
  final ObjectShape shape;

  /// One object on each cell, or on each block of [blockCells], rather
  /// than one on all of them.
  final bool eachCell;

  /// With [eachCell], the side of a block's square, in cells: 1 for one
  /// object a cell.
  final int blockCells;

  /// The terrain types it leaves free.
  final Set<String> notOn;
}

/// {@template block_rule}
/// Builds up the cells of [terrain], after the objects: the cells no object
/// or starting point holds, and no line rule keeps free, become objects of
/// [type], and those already of [type] on it are regrouped with them, by
/// blocks: the cells of one square of [blockCells] × [blockCells] that
/// touch side by side make one object.
/// A town drawn as streets and yards becomes blocks of buildings, fewer and
/// bigger than one per cell.
/// {@endtemplate}
final class BlockRule {
  /// {@macro block_rule}
  const new({
    required this.terrain,
    required this.type,
    required this.blockCells,
  });

  /// The terrain built up.
  final String terrain;

  /// The object type of the blocks, a key of `terrain.yaml` `objects`.
  final String type;

  /// The side of a block's square, in cells.
  final int blockCells;
}

/// {@template import_spec}
/// An import file (stack decision 5, authoring step 1): the area to take
/// from real data, the map it becomes, the rules that turn OpenStreetMap
/// elements into terrain and objects, and the starting points placed by
/// hand (authoring step 3).
///
/// The map covers [width] × [depth] cells of [cellSizeM] from its
/// north-west corner ([originX], [originY]) in Lambert-93 metres; its
/// heights come from [elevation], in steps of [heightStepM], each the mean
/// of the [heightMeanCells] × [heightMeanCells] cells around it. A map
/// [shrink] times smaller than the real ground (decision 272) covers
/// [shrink] times the area, each cell [realCellM] of real ground, and its
/// heights are the real ones divided by [heightShrink]; roads and rivers
/// keep their real width in the map's metres. Each cell
/// starts as [ground]; [areas], then [lines], are painted in order, a later
/// rule over an earlier one, but land never over water. An element takes
/// the first rule it passes in each list. The [objects] are placed next, in
/// order, and the [blocks] build up their terrains last.
/// {@endtemplate}
final class ImportSpec {
  /// {@macro import_spec}
  const new({
    required this.name,
    required this.elevation,
    required this.originX,
    required this.originY,
    required this.width,
    required this.depth,
    required this.cellSizeM,
    required this.tileSize,
    required this.terrainIndex,
    required this.ground,
    required this.areas,
    required this.lines,
    required this.objects,
    required this.teams,
    required this.relics,
    this.heightStepM = 1,
    this.heightMeanCells = 1,
    this.shrink = 1,
    this.heightShrink = 1,
    this.blocks = const [],
  });

  /// Reads an import file. Throws a [MapFormatException] naming the key.
  factory parse(String text, {String file = importFile}) {
    final root = YamlReader.parse(file, text);
    final version = root.child('version');
    if (version.integer != importFormatVersion) {
      version.fail('must be $importFormatVersion');
    }
    final elevation = root.child('elevation');
    if (!elevationSources.contains(elevation.string)) {
      elevation.fail('must be one of ${elevationSources.join(', ')}');
    }
    final terrainIndex = [
      for (final item in root.child('terrain_index').items) item.string,
    ];
    String terrain(YamlReader node) => terrainIndex.contains(node.string)
        ? node.string
        : node.fail('is not in terrain_index');
    List<YamlReader> list(String key) =>
        root.has(key) ? root.child(key).items : const [];
    final origin = root.child('origin').items;
    if (origin.length != 2) root.child('origin').fail('must be [x, y]');
    return ImportSpec(
      name: root.child('name').string,
      elevation: elevation.string,
      originX: origin[0].number,
      originY: origin[1].number,
      width: root.child('width').positive,
      depth: root.child('depth').positive,
      cellSizeM: root.child('cell_size_m').number,
      heightStepM: root.has('height_step_m')
          ? root.child('height_step_m').positiveNumber
          : 1,
      heightMeanCells: switch (root.has('height_mean_cells')) {
        false => 1,
        true when root.child('height_mean_cells').positive.isOdd =>
          root.child('height_mean_cells').positive,
        true => root.child('height_mean_cells').fail('must be odd'),
      },
      shrink: root.has('shrink') ? root.child('shrink').positiveNumber : 1,
      heightShrink: root.has('height_shrink')
          ? root.child('height_shrink').positiveNumber
          : 1,
      tileSize: root.has('tile_size') ? root.child('tile_size').positive : 256,
      terrainIndex: terrainIndex,
      ground: terrain(root.child('ground')),
      areas: [
        for (final node in list('areas'))
          AreaRule(
            filter: _filter(node.child('tags')),
            terrain: terrain(node.child('terrain')),
          ),
      ],
      lines: [
        for (final node in list('lines'))
          LineRule(
            filter: _filter(node.child('tags')),
            terrain: terrain(node.child('terrain')),
            widthM: node.child('width_m').number,
            bridge: node.has('bridge') ? node.child('bridge').string : null,
            keepFree: node.has('keep_free') && node.child('keep_free').boolean,
          ),
      ],
      objects: [
        for (final node in list('objects'))
          ObjectRule(
            filter: _filter(node.child('tags')),
            type: node.child('type').string,
            shape: switch (node.child('shape').string) {
              'point' => ObjectShape.point,
              'line' => ObjectShape.line,
              'area' => ObjectShape.area,
              _ => node.child('shape').fail('must be point, line or area'),
            },
            eachCell: node.has('each_cell') && node.child('each_cell').boolean,
            blockCells: switch (node.has('block_cells')) {
              false => 1,
              true
                  when node.has('each_cell') &&
                      node.child('each_cell').boolean =>
                node.child('block_cells').positive,
              true => node.child('block_cells').fail('needs each_cell'),
            },
            notOn: node.has('not_on')
                ? {for (final item in node.child('not_on').items) terrain(item)}
                : const {},
          ),
      ],
      blocks: [
        for (final node in list('blocks'))
          BlockRule(
            terrain: terrain(node.child('terrain')),
            type: node.child('type').string,
            blockCells: node.child('block_cells').positive,
          ),
      ],
      teams: {
        for (final (count, starts) in root.child('teams').entries)
          int.tryParse(count) ?? starts.fail('team counts are whole numbers'): [
            for (final start in starts.items) start.cell,
          ],
      },
      relics: [for (final relic in root.child('relics').items) relic.cell],
    );
  }

  /// The map's name.
  final String name;

  /// Where its heights come from: one of [elevationSources].
  final String elevation;

  /// The easting of its west edge, in Lambert-93 metres.
  final double originX;

  /// The northing of its north edge, in Lambert-93 metres.
  final double originY;

  /// Its columns, west to east.
  final int width;

  /// Its rows, north to south.
  final int depth;

  /// The side of a cell, in metres.
  final double cellSizeM;

  /// The metres of one step of the height image: 1 unless the file gives
  /// `height_step_m`.
  final double heightStepM;

  /// The side, in cells, of the square around a cell whose heights it
  /// takes the mean of: 1 unless the file gives `height_mean_cells`, odd.
  /// The IGN WMS gives heights finer than its grid by repeating them, so
  /// small cells get steps between flat pairs: the mean smooths them out.
  final int heightMeanCells;

  /// How many times smaller than the real ground the map is: 1 unless the
  /// file gives `shrink`. Positions and areas shrink; widths do not.
  final double shrink;

  /// How many times lower than the real heights the map's are: 1 unless
  /// the file gives `height_shrink`.
  final double heightShrink;

  /// The real ground one cell covers along a side, in metres.
  double get realCellM => cellSizeM * shrink;

  /// The side of a tile, in cells.
  final int tileSize;

  /// The terrain type of each index of the terrain image.
  final List<String> terrainIndex;

  /// The terrain of the cells no rule paints.
  final String ground;

  /// The area rules, in painting order.
  final List<AreaRule> areas;

  /// The line rules, in painting order, after the areas.
  final List<LineRule> lines;

  /// The object rules, in placing order.
  final List<ObjectRule> objects;

  /// The block rules, in order, after the objects.
  final List<BlockRule> blocks;

  /// The HQ starting points, one per team, by team count.
  final Map<int, List<CellRef>> teams;

  /// The relics' starting cells.
  final List<CellRef> relics;

  /// The OpenStreetMap keys the rules read.
  Set<String> get keys => {
    for (final filter in [
      ...areas.map((rule) => rule.filter),
      ...lines.map((rule) => rule.filter),
      ...objects.map((rule) => rule.filter),
    ])
      ...filter.tags.keys,
  };

  static TagFilter _filter(YamlReader node) => TagFilter({
    for (final (key, values) in node.entries)
      key: values.value == '*' ? null : values.strings.toSet(),
  });
}
