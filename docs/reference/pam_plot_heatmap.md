# Heatmap of detections by date and hour

Draws the result of
[`pam_activity_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md):
the date on the horizontal axis, the hour of the day on the vertical
axis, one panel per species, and the color showing the detections per
recorded hour. Hours that were **recorded without a detection** get the
lightest color, and hours that were **not recorded** stay gray, so a
quiet day and a day without recordings do not look alike.

## Usage

``` r
pam_plot_heatmap(
  grid,
  species = NULL,
  value = c("rate", "count"),
  relative = FALSE,
  site = NULL
)
```

## Arguments

- grid:

  A table from
  [`pam_activity_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md).

- species:

  Optional species (scientific or common name as in the table) to plot;
  `NULL` plots all.

- value:

  `"rate"` (default) colors by detections per recorded hour; `"count"`
  colors by the number of detections, which also depends on how long
  each hour was recorded.

- relative:

  If `TRUE`, each species' rate is divided by its own highest rate (1 =
  its peak), so species can be compared by timing. Only for
  `value = "rate"`.

- site:

  For a grid made with `by_site = TRUE`: the site to plot.

## Value

A ggplot object.

## Details

The layout and the color scale follow `birdnet_heatmap()` in the
birdnetTools package (Sunny Tseng,
<https://birdnet-team.github.io/birdnetTools/>). pamline adds the
recording effort, the gray for hours without recordings and the species
panels.

## See also

[`pam_activity_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md),
[`pam_plot_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))
grid <- suppressMessages(pam_activity_grid(ex$cfg))
p <- pam_plot_heatmap(grid)
class(p)
#> [1] "ggplot2::ggplot" "ggplot"          "ggplot2::gg"     "S7_object"      
#> [5] "gg"             
```
