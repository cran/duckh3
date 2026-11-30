## -----------------------------------------------------------------------------
#| include: false

# Only run the code when NOT_CRAN is "true" (needs to download the h3
# extension). Quarto ignores `!expr` in the YAML header, so set it here.
knitr::opts_chunk$set(
  eval = identical(tolower(Sys.getenv("NOT_CRAN")), "true")
)

# Limit threads to avoid a CRAN NOTE
Sys.setenv(OMP_THREAD_LIMIT = 2)

# Quarto spawns a new R subprocess during R CMD build and may not pick up
# R_LIBS set by the build process; propagate it manually.
local({
  r_libs <- Sys.getenv("R_LIBS")
  if (nzchar(r_libs)) {
    paths <- unlist(strsplit(r_libs, .Platform$path.sep))
    .libPaths(unique(c(paths, .libPaths())))
  }
})


## -----------------------------------------------------------------------------
#| label: setup
#| message: false
#| warning: false

library(duckh3)
library(duckspatial)
library(dplyr)
library(sf)


## -----------------------------------------------------------------------------
#| label: default-conn
#| message: false

ddbh3_default_conn(threads = 1)


## -----------------------------------------------------------------------------
#| label: user-conn
#| message: false

conn <- ddbh3_create_conn(threads = 1)


## -----------------------------------------------------------------------------
#| label: load-points

points_tbl <- read.csv(
  system.file("extdata/example_pts.csv", package = "duckh3"),
  row.names = 1
)

head(points_tbl)


## -----------------------------------------------------------------------------
#| label: lonlat-to-h3

points_h3 <- ddbh3_lonlat_to_h3(points_tbl, resolution = 5)
points_h3


## -----------------------------------------------------------------------------
#| label: collect

points_h3 |>
  collect() |>
  head()


## -----------------------------------------------------------------------------
#| label: bigint

points_bigint <- ddbh3_lonlat_to_h3(
  points_tbl,
  resolution = 5,
  new_column = "h3bigint",
  h3_format  = "bigint"
)

points_bigint |>
  ddbh3_bigint_to_strings(h3 = "h3bigint") |>
  select(id, h3bigint, h3string) |>
  collect() |>
  mutate(h3bigint = as.character(h3bigint))


## -----------------------------------------------------------------------------
#| label: vectorized

cells <- c("85283473fffffff", "8928308280fffff", "not-an-index")

ddbh3_is_h3(cells)

ddbh3_get_resolution(cells[1:2])


## -----------------------------------------------------------------------------
#| label: to-spatial

hex_ddbs <- ddbh3_h3_to_spatial(points_h3)
class(hex_ddbs)


## -----------------------------------------------------------------------------
#| label: to-sf

hex_sf <- ddbh3_h3_to_spatial(points_h3, mode = "sf")
hex_sf


## -----------------------------------------------------------------------------
#| label: name

DBI::dbWriteTable(conn, "points", points_tbl)

ddbh3_lonlat_to_h3(
  "points",
  resolution = 7,
  conn       = conn,
  name       = "points_h3"
)

DBI::dbListTables(conn)


## -----------------------------------------------------------------------------
#| label: macros

points_lazy <- dplyr::copy_to(
  duckspatial::ddbs_default_conn(),
  points_tbl,
  name = "points_lazy",
  overwrite = TRUE
)

points_lazy |>
  mutate(
    h3       = ddbh3_lonlat_to_h3(lon, lat, 6),
    h3parent = ddbh3_get_parent(h3, 2),
    area_km2 = ddbh3_get_area(h3) / 1e6
  ) |>
  select(id, h3, h3parent, area_km2)


## -----------------------------------------------------------------------------
#| label: parent

points_h3 |>
  ddbh3_get_parent(resolution = 1) |>
  count(h3parent, sort = TRUE)


## -----------------------------------------------------------------------------
#| label: children

points_h3 |>
  head(1) |>
  ddbh3_get_children(resolution = 6) |>
  select(id, h3string, h3children)


## -----------------------------------------------------------------------------
#| label: grid-disk
#| fig-height: 5

disk <- points_h3 |>
  head(1) |>
  ddbh3_grid_disk(k = 3) |>
  ddbh3_grid_distance(h3start = "h3string", h3end = "h3neighbors") |>
  ddbh3_h3_to_spatial(h3 = "h3neighbors", mode = "sf")

plot(
  disk["grid_distance"],
  pal    = hcl.colors(4, "Teal", rev = TRUE),
  border = "white",
  main   = "Grid distance from the origin cell"
)


## -----------------------------------------------------------------------------
#| label: area

points_h3 |>
  ddbh3_get_area(unit = "km^2") |>
  summarise(
    min_area  = min(h3area, na.rm = TRUE),
    mean_area = mean(h3area, na.rm = TRUE),
    max_area  = max(h3area, na.rm = TRUE)
  )

ddbh3_get_hexagon_area_avg(resolution = 5, unit = "km^2")


## -----------------------------------------------------------------------------
#| label: polyfill
#| message: false
#| fig-height: 5

nc <- st_read(system.file("shape/nc.shp", package = "sf"), quiet = TRUE) |>
  st_transform(4326)

nc_subset <- nc[nc$NAME %in% c("Wake", "Durham", "Orange", "Chatham"), ]

nc_hex <- ddbh3_polygons_to_spatial(nc_subset, resolution = 7, mode = "sf")

plot(st_geometry(nc_hex), col = "#0A7EA4", border = "white", lwd = 0.3)
plot(st_geometry(nc_subset), border = "#FF6B35", lwd = 2, add = TRUE)


## -----------------------------------------------------------------------------
#| label: cleanup
#| include: false

duckdb::dbDisconnect(conn)

