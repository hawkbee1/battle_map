import 'dart:io';

import 'package:battle_map/battle_map.dart';
import 'package:battle_map/map_import.dart';
import 'package:battle_pathfinding/battle_pathfinding.dart';

import 'place_starts.dart';

const _usage = '''
Prints the cheapest push cost in AP of a relic from each HQ of a two-team map
to each relic and to the second HQ, by the host's pricing: what place_starts
balanced, checked again after a correction by hand.

Usage: dart run battle_map:check_starts <plan> <source>
  <plan>    the plan folder (apps/battle_team/plan), for the game data
  <source>  the source map, with its starting points in map.yaml''';

void main(List<String> arguments) {
  if (arguments case [final plan, final source]) {
    exitCode = _check(plan, source);
  } else {
    stderr.writeln(_usage);
    exitCode = 64;
  }
}

int _check(String plan, String source) {
  final data = readGameData(plan);
  final MapData map;
  try {
    map = readSourceMap(source);
  } on MapFormatException catch (error) {
    stderr.writeln(error);
    return 65;
  }
  final hqs = map.spec.teams[2];
  if (hqs == null) {
    stderr.writeln('$source/$mapFile has no starting points for 2 teams');
    return 65;
  }
  final placer = StartPlacer(
    map: map,
    terrain: data.terrain,
    push: data.combat.push,
  );
  final fields = [for (final hq in hqs) placer.pushCostsFrom(hq)];
  String costs(CellRef to) => [
    for (final field in fields)
      switch (field[to.y * map.width + to.x]) {
        double.infinity => 'none',
        final cost => cost.round().toString(),
      },
  ].join(' / ');
  for (final (i, relic) in map.spec.relics.indexed) {
    stdout.writeln('relics[$i]: ${costs(relic)}');
  }
  stdout.writeln('teams.2[1]: ${costs(hqs[1])}');
  return 0;
}
