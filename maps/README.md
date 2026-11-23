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
repository.

```sh
dart run battle_map:fetch_map_sources maps/source/<map>/import.yaml <downloads>
dart run battle_map:import_map <plan> maps/source/<map>/import.yaml <downloads> <source>
# Correct <source> by hand (terrain.png in an image editor, objects.yaml), checking it with:
dart run battle_map:preview_map <source> preview.png
dart run battle_map:build_map <plan> <source> maps/built/<map>
```

`import_map` reports what each rule did and each river crossing it left without a
bridge. To correct a built map again, `dart run battle_map:source_map maps/built/<map>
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
endpoint now refuses automated clients, so the import reused the extract fetched on
2026-11-08 for the same area. HQs north and south for two teams; five relics, the
`relics_to_hold` of `battle.yaml`, where they were on the map of 10 m cells. Built from its
import file with no correction by hand.
