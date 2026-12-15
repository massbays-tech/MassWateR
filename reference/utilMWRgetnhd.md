# Query NHD data from an ArcGIS REST service

Query NHD data from an ArcGIS REST service

## Usage

``` r
utilMWRgetnhd(id, bbox, dLevel, quiet = TRUE, timeout = 120, max_tries = 3)
```

## Arguments

- id:

  numeric for the layer ID to query, one or more of 6 (flowlines), 9
  (areas large scale), or 12 (waterbodies large scale)

- bbox:

  list for the bounding box defined with elements xmin, ymin, xmax, ymax
  in EPSG:4326 coordinates

- dLevel:

  character string for the desired visibility level, one of "high",
  "medium", or "low", see details

- quiet:

  logical, if FALSE progress messages are printed to the console

- timeout:

  numeric for the number of seconds to wait for each request before it
  fails

- max_tries:

  numeric for the most attempts made for each request that fails with a
  temporary server error

## Value

An sf geometry object containing the queried NHD features if `id` is one
layer, or a list of these named by layer ID if `id` has more than one
layer.

## Details

Function returns NHD spatial features from the ArcGIS REST service at
<https://hydro.nationalmap.gov/arcgis/rest/services/nhd/MapServer>. The
function allows querying specific layers (flowlines, areas, waterbodies)
within a defined bounding box and SQL filtering.

The `dLevel` argument defines the level of detail in the retrieved data.
For `id = 6`, the visibilityFilter attribute is used to determine the
detail level. If dLevel is "low", features with visibilityFilter \>=
1,000,000 are returned; if "medium", features with visibilityFilter \>=
500,000; and if "high", features \>= 250,000 are returned. For
`id = 12`, the SHAPE_Area attribute is used. If dLevel is "low",
features with SHAPE_Area \>= 300,000 are returned; if "medium", features
with SHAPE_Area \>= 85,000; and if "high", features with SHAPE_Area \>=
10,000 are returned. No additional filtering based on detail level is
applied if `id = 9`.

Requests for more than one layer are sent at the same time. A request
that fails with a temporary server error (status 429, 500, 502, 503, or
504) is tried again after a short wait, up to `max_tries` attempts. A
request that takes longer than `timeout` seconds fails without trying
again, because a slow query is likely to be slow again. See
[`utilMWRnhdresp`](https://massbays-tech.github.io/MassWateR/reference/utilMWRnhdresp.md)
for details.

Results are kept in memory for the rest of the R session so that later
requests for the same area do not query the service again. A cached
result is used if it has the same layer, the same or a higher detail
level, and its bounding box covers the requested bounding box. The
cached features are then filtered to the requested detail level and
clipped to the requested bounding box. For example, after a request with
`dLevel = "high"`, requests for `"medium"` or `"low"` in the same area
use the cached result. The ten most recently used results are kept.
Requests that fail are not cached. Use
`options(MassWateR.cache = FALSE)` to turn off the cache.

## Examples

``` r
# Define bounding box (EPSG:4326)
bbox <- data.frame(
   x = c(-71.65734, -71.39113),
   y = c(42.26945, 42.46594)
 )
bbox <- sf::st_as_sf(bbox, coords = c("x", "y"), crs = 4326)
bbox <- sf::st_bbox(bbox)

if (FALSE) { # \dontrun{
flowlines <- utilMWRgetnhd(
  id = 6,
  bbox = bbox,
  dLevel = 'low'
)

area <- utilMWRgetnhd(
  id = 9,
  bbox = bbox,
  dLevel = 'low'
)

waterbody <- utilMWRgetnhd(
  id = 12,
  bbox = bbox,
  dLevel = 'low'
)

# all three layers at once, returned as a list named by layer ID
all <- utilMWRgetnhd(
  id = c(6, 9, 12),
  bbox = bbox,
  dLevel = 'low'
)
} # }
```
