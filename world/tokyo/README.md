# Tokyo (Takeshiba)

A real part of Tokyo: PLATEAU's sample data around Takeshiba, by Hamamatsuchō
station. One 3rd-level mesh tile (53393681), about 1.1 x 0.9 km. Licence and
attribution: see `CREDITS.md`.

## Making the models again

The models in `model/` were made from the CityGML files of the PLATEAU data
catalogue (<https://api.plateauview.mlit.go.jp/datacatalog/citygml/13999>,
mesh 53393681; the code lists come from its `metadataZipUrls`). Each layer comes
in several files of different detail; the most detailed one is used:

```sh
python3 tools/citygml_to_gltf.py --origin 35.6541667,139.76875 \
  --codelists $D/codelists --ground $D/udx/dem/53393681_dem_6697_lod2.gml \
  --terrain-grid 3 --sea-level 0.5 --seabed -3 \
  --texture-dir textures --max-texture 2048 world/tokyo/model \
  $D/udx/dem/53393681_dem_6697_lod2.gml $D/udx/tran/53393681_tran_6697_32.gml \
  $D/udx/bldg/53393681_bldg_6697_203040.gml $D/udx/frn/53393681_frn_6697_31.gml \
  $D/udx/veg/53393681_veg_6697.gml $D/udx/brid/53393681_brid_6697_21.gml \
  $D/udx/rwy/53393681_rwy_6697_31.gml
```

The origin is the centre of the tile. New textures must then be set to VRAM
compressed with mipmaps in their `.import` files (`compress/mode=2`,
`mipmaps/generate=true`), as the existing ones are.

`tools/make_tokyo.gd` made `tokyo.tscn` once; since then the scene is the source.
