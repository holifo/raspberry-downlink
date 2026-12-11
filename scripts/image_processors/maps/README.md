# Map data

`ne_coastline.shp`: the coastline of [Natural Earth](https://www.naturalearthdata.com/) (1:10m
`ne_10m_coastline`, version 5.x as SatDump 1.2.3 ships it), simplified to about 1 km (Douglas-Peucker,
0.01°) so it is a third of the size. Natural Earth is in the public domain. Only the `.shp` geometry is
kept: `aprs_pass.py` reads it directly (polylines, shapefile type 3), for the APRS maps and the amateur
daily map.
