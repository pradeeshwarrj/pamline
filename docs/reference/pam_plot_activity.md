# Plot activity patterns

Draws the result of
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)
with one panel per species. For the hour of the day the default is a
smooth kernel density curve (see
[`pam_activity_density()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md));
bars are still available with `kind = "bars"`. Days, weeks and months
are drawn as a line.

## Usage

``` r
pam_plot_activity(
  activity,
  species = NULL,
  relative = FALSE,
  kind = c("density", "bars"),
  bw = 1,
  min_events = 10
)
```

## Arguments

- activity:

  A pooled table from `pam_activity(by_site = FALSE)`.

- species:

  Optional species (scientific or common name as in the table) to plot;
  `NULL` plots all.

- relative:

  If `TRUE`, plot each species relative to its own peak (1 = the peak)
  so species can be compared by timing; for days, weeks and months and
  for bars this is `relative_activity`. Otherwise the curve is the
  activity density (area 1), or detections per recorded hour for bars
  and lines.

- kind:

  For hour tables: `"density"` (default) for the smooth curve or
  `"bars"` for one bar per hour. Ignored for days, weeks and months.

- bw:

  Smoothing of the density curve in hours (see
  [`pam_activity_density()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md)).

- min_events:

  Density curves of species with fewer detections than this are dashed,
  because they say little.

## Value

A ggplot object.

## See also

[`pam_activity_density()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md),
[`pam_plot_heatmap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))
act <- suppressMessages(pam_activity(ex$cfg, by = "hour"))
p <- pam_plot_activity(act)
class(p)
#> [1] "ggplot2::ggplot" "ggplot"          "ggplot2::gg"     "S7_object"      
#> [5] "gg"             
```
