# Maps

Battle Team maps made from real data (stack decision 5, authoring). Each map has:

- `source/<map>/import.yaml`: the area, the rules that turn OpenStreetMap elements into
  terrain and objects, and the starting points placed by hand;
- `built/<map>/`: the tiles the builder wrote, as the host reads them
  (`DirectoryMapSource('…/maps/built')`).

## Licences

**The map data in this folder is not under the package's MIT licence.**

| Data | Source | Licence |
|---|---|---|
| Terrain images, objects, bridges (`terrain.png`, `objects.yaml`) | © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors | [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) |
| Heights (`heights.png`) | IGN, RGE ALTI® | [Licence Ouverte 2.0 (Etalab)](https://www.etalab.gouv.fr/licence-ouverte-open-licence) |

The built maps are a database derived from OpenStreetMap: they are offered under the
ODbL 1.0, with their heights under the Licence Ouverte 2.0, which is compatible with it.
Each `map.yaml` carries its `attribution`, with the date of its data: anything that
shows a map to players must show it too.

Not used yet: the Copernicus DEM, for maps outside France, has its own licence
(free use, with the attribution "produced using Copernicus WorldDEM-30 © DLR e.V.
2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the
European Union and ESA; all rights reserved").

## Making a map

Downloaded data is untrusted input: fetch it into an empty folder outside the
repository. The public Overpass endpoint sometimes refuses the fetcher (406, with a link
to running your own instance): fetch again a few minutes later.

```sh
dart run battle_map:fetch_map_sources maps/source/<map>/import.yaml <downloads>
dart run battle_map:import_map <plan> maps/source/<map>/import.yaml <downloads> <source>
# Two teams: place the HQs near the import file's teams.2 points, and the relics, then
# copy the teams and relics it prints into the import file and <source>/map.yaml:
dart run battle_map:place_starts <plan> maps/source/<map>/import.yaml <source>
# Correct <source> by hand (terrain.png in an image editor, objects.yaml), checking it with:
dart run battle_map:preview_map <source> preview.png
dart run battle_map:build_map <plan> <source> maps/built/<map>
```

`import_map` reports what each rule did and each river crossing it left without a
bridge. After a correction by hand to the starting points, `dart run
battle_map:check_starts <plan> <source>` prints each relic's cheapest push cost from
each HQ. To correct a built map again, `dart run battle_map:source_map maps/built/<map>
<source>` writes its source map back. Re-importing gives newer OpenStreetMap data and
drops the corrections below: apply them again.

## saint_lo

Normandy bocage: 10 × 50 km of the Vire valley, from south of Isigny-sur-Mer down
through Saint-Lô (Lambert-93 397–407 km E, 6,867–6,917 km N). OpenStreetMap data of
2026-11-05, heights fetched on 2026-11-05.

Re-imported on 2026-11-20 from the same downloads, with two rules more: trees of woods
and forests never on a road, and towns built up in blocks of buildings (`blocks` in the
import file). OpenStreetMap puts buildings on only about 15 % of a town's residential
land, the rest being gardens, yards and small streets; the designer wants towns as
buildings, so every free town street cell becomes a building, grouped with the
buildings already there in blocks of at most 4 × 4 cells: 270,434 building cells in
50,205 objects, where there were 81,741 cells in 46,519 objects.

Corrections by hand:
- Starting points (in `import.yaml`): HQs at the two ends and spread between them for 3
  to 5 teams; eight relics two by two at the same distance from the middle row, one in
  Saint-Lô; all on open grass or road with free cells around, since relics and the HQ
  are pushed and town streets do not let them through.
- `bridge@(499, 256)` made a `reinforced_bridge`: without it, the north HQ's land (east
  of the Vire, north of row 637) was linked to the rest only by bridges a relic or the
  HQ cannot cross.

## saint_lo_1km

1 × 1 km of the Vire valley's bocage inside `saint_lo` (Lambert-93 403–404 km E,
6,887.5–6,888.5 km N), for playtests: the Vire with two bridges, roads, tree rows and
woods, 81 m of relief. Its cells are **2 m** (500 × 500 cells, four tiles), so that its
roads and river keep their real shape and width (decision 241): roads are as wide as
French roads (6 m tertiary, 5 m minor roads, 3 m tracks), the Vire is its OpenStreetMap
water area, and buildings have their real outline.

What 2 m cells need, in its import file:
- `height_step_m: 0.1`: heights in decimetres, since a whole metre between two cells 2 m
  apart is a 27° slope, steeper than wheeled units climb;
- `height_mean_cells: 3`: each height is the mean of the 3 × 3 cells around it. The IGN
  WMS gives heights finer than its grid by repeating them two by two, and the steps
  between the pairs raised the cell edges too steep for tracked units from 1.7 % to
  4.0 %; with the mean, 1.9 %, as at 10 m;
- `block_cells: 5` on trees, tree rows and walls: one object per square of 10 × 10 m,
  as at 10 m, rather than a tree every 2 m. Every cell of a wood still holds a tree,
  for forest concealment.

Heights fetched on 2026-11-20. OpenStreetMap data of 2026-11-08: the public Overpass
endpoint refused the fetcher that day, so the import reused the extract fetched on
2026-11-08 for the same area. HQs north and south for two teams; five relics, the
`relics_to_hold` of `battle.yaml`, where they were on the map of 10 m cells. Built from its
import file with no correction by hand.

## The 3 × 2 km maps

Five maps of 3 × 2 km in cells of **2 m** (1,500 × 1,000 cells, 24 tiles), with the
import rules of `saint_lo_1km`, each centred on a point the designer chose. OpenStreetMap
data and heights of 2026-11-29. Built from their import files with no correction by hand.

| Map | Centre | Lambert-93 north-west corner | The ground |
|---|---|---|---|
| `arlay` | 46.759876, 5.542403 | 892,514 E, 6,632,986 N | the Seille valley around Arlay, the A39 on its east side: 62 % fields, 18 % town, 15 % woods |
| `charezier` | 46.627685, 5.725707 | 907,002 E, 6,618,780 N | the Ain at the Blye-Charézier dam and the village of Charézier: 72 % fields, 20 % woods, a quarry |
| `la_trinite` | 43.753423, 7.307888 | 1,045,342 E, 6,305,396 N | the Paillon valley at La Trinité and Drap: 47 % town, 24 % woods, steep hills |
| `vescles` | 46.319158, 5.588191 | 897,610 E, 6,584,180 N | the wooded heights above the Lac de Coiselet: 85 % woods |
| `vieux` | 49.123128, -0.460086 | 446,000 E, 6,898,014 N | open fields around Hill 112, above Vieux: 92 % fields |

Starting points: two teams, placed by `place_starts`, not yet checked by hand; run on the
import files as they are, it gives the same points again. Each point is on
grass or road with free, gently sloped ground around it (26 m for an HQ, 6 m for a
relic), since a relic or the HQ is not pushed through forest or town streets, and a pushed
relic reaches it from every other point. HQs are on the west and east sides; the five
relics are one in the middle at the same push cost from both HQs and two pairs whose push
costs from the HQs mirror each other. On `arlay`, `charezier` and `vieux`, by the cheapest
push path, each HQ's cost to the middle relic and to its two nearer ones matches the other
HQ's within 2 %; its costs to the two farther ones differ by up to a third.
What the ground left:
- `arlay`: the Seille cuts off the north-west (12 % of the map) from pushed relics.
- `charezier`: the Ain has no bridge on the map, so its west bank is out of reach of
  pushed relics; the west HQ is on the east bank, 580 m from the map's west side.
- `la_trinite`: town and steep woods leave a quarter of the map to pushed relics, mostly
  roads; the HQs are 1.7 km apart, and the middle relic costs 13,375 and 14,255 AP.
- `vescles`: the forest's tracks do not join up for a pushed relic, which only crosses the
  strip along the west edge and the village in the north-west corner (4 % of the map). The
  HQs are at its two ends, north and south, and the middle relic is far from balanced
  (5,424 and 14,692 AP): no place on the steep road between them fits.

## mesnil_au_grain

500 × 500 m in cells of **2 m** (250 × 250 cells, one tile), with the import rules of
`saint_lo_1km`, centred on 49.034777, -0.632873: the fields around La Lande, Le
Mesnil-au-Grain (Vire), north of Aunay-sur-Odon; Lambert-93 north-west corner
434,198 E, 6,888,014 N. OpenStreetMap data and heights of 2026-12-08, built from its import
file with no correction by hand: 91 % fields, a stream down the west side (drawn 20 m wide
by the river rule), a wood in the north-west, a farm. Starting points: two teams, placed by
`place_starts`, not yet checked by hand. The west HQ is in the valley by the stream, the
east HQ on the plateau, so relics cost more to push from the west: 4,376 AP between the
HQs, 2,576 and 2,547 AP to the middle relic, but the other four favour the east (2,114 /
1,110 to 4,125 / 1,847).

## voiteur

10 × 10 km of the Seille valley around Voiteur (Jura), **shrunk ten times** to 1 × 1 km
(decision 272): 500 × 500 cells of 2 m, four tiles, each cell 20 m of real ground. Centred on
the OpenStreetMap place node of Voiteur, 46.7550716, 5.6115027; Lambert-93 north-west
corner 894,302 E, 6,636,624 N. OpenStreetMap data and heights of 2026-12-27. Built from its
import file with no correction by hand.

What the shrink does, in its import file (`shrink: 10`, `height_shrink: 3`):
- positions, areas and buildings shrink ten times; a house is under one cell, so towns are
  the blocks of buildings of the `blocks` rule;
- roads and rivers keep their real width around their shrunk centre line, so they cover ten
  times their real share. Only the main roads (`primary`, `secondary`) are road: every road
  down to the tracks covered 19 % of the map (the owner, 2026-12-27). The other roads are
  ways of grass at their real width, with no bridge, which no tree, building or block of a
  town covers (`keep_free`): units and pushed relics still go through woods and towns along
  them, at the cost of grass. Rivers are drawn at their real width,
  10 m for the Seille and its tributaries and 4 m for the mill races (`canal`), not the
  20 m of the other maps. None of them has a `width` tag;
- heights are a third of the real ones: 74 to 199 m, from 223 to 598 m of real ground.
  Shrinking makes every slope 10/3 times steeper, so a real slope of 8° is 25° here.
  Between neighbouring cells, 17 % of the edges are steeper than 25° (wheeled units), 9 %
  steeper than 35° (tracked units, pushed relics) and 5 % steeper than 45° (foot), with
  each height the mean of 3 × 3 cells. With no mean, 18 % are steeper than 25°; with 5 × 5,
  16 %. The steepest edge is 82°;
- a bridge goes on along the road's ways, one after another, until the road leaves the
  river's band: 4 reinforced bridges, 5 to 10 cells long, all on the main roads.

The ground: 44 % fields, 16 % ways of grass, 31 % woods, 3 % roads, 3 % river, 2 % town,
1 % cliffs. Pushed relics reach 52 % of the map in one piece: the Seille valley, Voiteur and
the vineyard slopes west of the escarpment. The wooded escarpment and plateau in the
south-east third and the woods off the ways are out of their reach, so the east HQ stands at
the foot of the escarpment, 197 m in from the east side.

Starting points: two teams, placed by `place_starts`, not yet checked by hand. Push costs
from the west and east HQs (`check_starts`), 11,217 AP between the HQs:

| Relic | Cell | West HQ | East HQ |
|---|---|---|---|
| 0 | (136, 127) | 3,330 | 5,410 |
| 1 | (118, 298) | 2,901 | 10,606 |
| 2, the middle | (205, 124) | 5,858 | 4,959 |
| 3 | (208, 181) | 5,609 | 3,276 |
| 4 | (298, 289) | 8,907 | 2,906 |
