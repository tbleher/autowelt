# Credits

Third-party work used in this project.

| What | Author | Source | Licence | Changes |
|---|---|---|---|---|
| Engine loops (`car/engine/rover/`), from "car engine revving up to 7000 rpm (Rover 216 GSi)" | Tomlija (Matt), recorded by Nata | <https://freesound.org/people/Tomlija/sounds/106553/> | CC BY 3.0 | Taken from Freesound's Ogg preview; cut by `tools/make_engine_loops.py` into loops at fixed engine speeds: resampled to a steady speed, cross-faded into loops, made equally loud |
| Car models (`car/model/`), from Car Kit 3.1 | Kenney | <https://kenney.nl/assets/car-kit> | CC0 1.0 | Recoloured palettes: red, blue and silver paint, dark windows, brighter tail lights; flashing blue lights added in the game |
| Race track parts (`world/race_track/parts/`), from Racing Kit 1.2 | Kenney | <https://kenney.nl/assets/racing-kit> | CC0 1.0 | Converted by `tools/make_track_parts.py`: real-world size, new origins, lower kerbs, corrected colours, greener grass |
| Town parts (`world/town/parts/`), from City Kit Roads 2.2, Suburban 2.0 and Commercial 2.1 | Kenney | <https://kenney.nl/assets/city-kit-roads>, <https://kenney.nl/assets/city-kit-suburban>, <https://kenney.nl/assets/city-kit-commercial> | CC0 1.0 | Converted by `tools/make_town_parts.py`: real-world size, lower kerbs and fences, new palettes for roofs, walls and plants |
| City parts (`world/megacity/kit/`), Downtown City MegaKit (free Standard version) | Quaternius | <https://quaternius.com/packs/downtowncitymegakit.html> | CC0 1.0 | glTF files only; textures reduced from 2048 to 1024 pixels; vertex colours (a wear mask for the kit's own shaders) removed. In the game the window glass is left out and the rooms behind the windows get the kit's room pictures |
| Tokyo level (`world/tokyo/model/`): PLATEAU 3D city model, Tokyo sample data (Takeshiba model, 2023), mesh 53393681: buildings, roads, terrain, bridges, railway, street furniture, trees | Ministry of Land, Infrastructure, Transport and Tourism (MLIT), Japan, Project PLATEAU | <https://www.mlit.go.jp/plateau/>, data catalogue <https://api.plateauview.mlit.go.jp/datacatalog/citygml/13999> | [Public Data License 1.0](https://www.digital.go.jp/resources/open_data/public_data_license_v1.0) (compatible with CC BY 4.0) | Processed by the car-3d-world project with `tools/citygml_to_gltf.py`: converted from CityGML to glTF in local metres, only the most detailed level of each object, roads laid onto the terrain and subdivided, terrain resampled to a 3 m grid with the sea lowered, textures converted to JPEG/PNG and reduced to at most 2048 pixels. Water and "other constructions" left out |
| Animals (`nature/animals/models/`), Ultimate Animated Animal Pack, downloaded from [Poly Pizza](https://poly.pizza) | Quaternius | <https://quaternius.com/packs/ultimateanimatedanimals.html> | CC0 1.0 | Unused animations removed and materials made matt by `tools/make_animals.py` |
| Cow and bull (`cow_*`), in `nature/animals/sounds/` | Lucyin | <https://commons.wikimedia.org/wiki/File:Boerlaedje_vatches.ogg> | **CC BY-SA 4.0** | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Fox (`fox_*`), in `nature/animals/sounds/` | Jugrü | <https://commons.wikimedia.org/wiki/File:Bellender_Fuchs.ogg> | **CC BY-SA 3.0** | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Stag (`stag_*`), in `nature/animals/sounds/` | Jugrü | <https://commons.wikimedia.org/wiki/File:Hirsch_roehrt.ogg> | **CC BY-SA 3.0** | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Horse (`horse_a`), in `nature/animals/sounds/` | Hü. | <https://commons.wikimedia.org/wiki/File:Wiehern.ogg> | Public domain | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Horse (`horse_b`, `horse_c`), in `nature/animals/sounds/` | Lemasson A, Remeuf K, Trabalon M, Cuir F, Hausberger M (2015), PLOS ONE | <https://doi.org/10.1371/journal.pone.0118468>, sounds S2 and S3 | CC BY 4.0 | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Donkey (`donkey_*`), in `nature/animals/sounds/` | felix.blume | <https://freesound.org/people/felix.blume/sounds/157763/> | CC0 1.0 | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Wolf (`wolf_*`), in `nature/animals/sounds/` | U.S. Fish and Wildlife Service | <https://commons.wikimedia.org/wiki/File:Wolf_howls.ogg> | Public domain | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Dog (`dog_*`), in `nature/animals/sounds/` | Brandon Morris, submitted by HaelDB | <https://opengameart.org/content/dog-barking-mono> | CC0 1.0 | Cut, made equally loud and converted by `tools/make_animal_sounds.py` |
| Grass and rock textures (`world/textures/`), Ground037 and Rock023 | ambientCG | <https://ambientcg.com> | CC0 1.0 | Channel-packed by the Terrain3D demo; dirt texture is a recoloured Ground037 |
| Sand, gravel, mud, forest floor, snow, cobblestone, asphalt textures (`world/textures/`): Ground054, Gravel022, Ground050, Ground023, Snow010A, PavingStones070, Asphalt031 | ambientCG | <https://ambientcg.com> | CC0 1.0 | Channel-packed for Terrain3D |
| Terrain3D 1.1.0 (`addons/terrain_3d/`) | Cory Petkovsek, Roope Palmroos and contributors | <https://github.com/TokisanGames/Terrain3D> | MIT, see `addons/terrain_3d/LICENSE.txt` | None |

Files under CC BY-SA may be shared and changed, but changed versions of these
files must keep the same licence. This applies to the sound files only, not to
the rest of the game.
