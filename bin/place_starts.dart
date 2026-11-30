import 'dart:io';

import 'package:battle_map/battle_map.dart';
import 'package:battle_map/map_import.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';
import 'package:battle_rules/battle_rules.dart';

const _usage = '''
Places the starting points of a two-team map where pushed relics play fair:
the HQs nearest the import file's teams.2 points, a relic in the middle at
the same push cost from both, and two pairs whose push costs mirror each
other. Prints how it chose them, then the teams and relics keys to put in
the import file. check_starts checks them again after a correction by hand.

Usage: dart run battle_map:place_starts <plan> <import.yaml> <source>
  <plan>         the plan folder (apps/battle_team/plan), for the game data
  <import.yaml>  the import file, whose teams.2 says where the HQs go
  <source>       the source map import_map wrote''';

void main(List<String> arguments) {
  if (arguments case [final plan, final importPath, final source]) {
    exitCode = _place(plan, importPath, source);
  } else {
    stderr.writeln(_usage);
    exitCode = 64;
  }
}

int _place(String plan, String importPath, String source) {
  final data = readGameData(plan);
  final List<CellRef> wanted;
  final MapData map;
  try {
    wanted =
        ImportSpec.parse(File(importPath).readAsStringSync()).teams[2] ??
        (throw const MapFormatException(
          file: 'import.yaml',
          key: 'teams',
          problem: 'has no starting points for 2 teams',
        ));
    map = readSourceMap(source);
  } on MapFormatException catch (error) {
    stderr.writeln(error);
    return 65;
  }
  final StartPlacement placement;
  try {
    placement = StartPlacer(
      map: map,
      terrain: data.terrain,
      push: data.combat.push,
    ).place(wanted[0], wanted[1]);
  } on NoStartPlaceException catch (error) {
    stderr.writeln(error);
    return 1;
  }
  placement.report.forEach(stdout.writeln);
  stdout.write(placement.toYaml());
  return 0;
}

/// The game data of the plan folder [plan].
GameData readGameData(String plan) {
  String read(String path) => File('$plan/$path').readAsStringSync();
  return GameData.parse(
    units: read('data/units.yaml'),
    combat: read('data/combat.yaml'),
    terrain: read('data/terrain.yaml'),
    battle: read('data/battle.yaml'),
    economy: read('milestones/economy.yaml'),
    medals: read('data/medals.yaml'),
  );
}

/// The source map in the folder [source].
MapData readSourceMap(String source) => MapData.fromSource(
  mapYaml: File('$source/$mapFile').readAsStringSync(),
  heightsPng: File('$source/heights.png').readAsBytesSync(),
  terrainPng: File('$source/terrain.png').readAsBytesSync(),
  objectsYaml: File('$source/$objectsFile').readAsStringSync(),
);
