# Activity density: a smooth curve of activity over the 24 hours

Smooths the hourly activity of each species into a curve with a circular
kernel, so the pattern is shown as a smooth density over the day instead
of as bars. The smoothing wraps around midnight and is corrected for the
time that was recorded in each hour.

## Usage

``` r
pam_activity_density(
  activity,
  bw = 1,
  min_events = 10,
  step = 0.1,
  all_species = FALSE
)
```

## Arguments

- activity:

  A pooled table from `pam_activity(by = "hour")`.

- bw:

  Smoothing, as the standard deviation of the kernel in hours (default
  1, from 0.1 to 12). Larger values give a smoother curve.

- min_events:

  Species with fewer detections than this are flagged
  `reliable = FALSE`: a smooth curve from a handful of events says
  little.

- step:

  Spacing of the hours at which the curve is evaluated, such that 24 /
  `step` is a whole number (default 0.1).

- all_species:

  If `TRUE`, also return a curve for all species together, named "All
  species".

## Value

A data.table with one row per species and point of the curve: `species`,
`scientific_name`, `hour` (0 up to, not including, 24), `rate` (smoothed
detections per recorded hour), `density` (the rate scaled to an area of
1, so species can be compared by timing), `n_detections` (all detections
of the species) and `reliable`. `rate` and `density` are `NA` in hours
with (almost) no recording nearby, instead of an extrapolation; the area
is then 1 over the hours that were recorded. Species without detections
are left out. The smoothing `bw` and the concentration `kappa` are
stored in the attributes.

## Details

For hour of day `s`, the smoothed detections `N(s)` and the smoothed
recording effort `E(s)` are the sums of the hourly detections and
recorded hours, each weighted by a von Mises kernel centered on the
middle of the hour. The curve is `N(s) / E(s)`, detections per recorded
hour, which keeps the correction for recording effort that
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)
applies. The density is that curve divided by its area. This is the
circular kernel density approach used for daily activity patterns
(Ridout and Linkie 2009), with the effort correction added. Detections
are first counted per whole hour, so features much narrower than an hour
cannot be seen.

## References

Ridout, M. S. and Linkie, M. (2009). Estimating overlap of daily
activity patterns from camera trap data. *Journal of Agricultural,
Biological, and Environmental Statistics* 14: 322-337.
[doi:10.1198/jabes.2009.08038](https://doi.org/10.1198/jabes.2009.08038)

## See also

[`pam_plot_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md),
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))
act <- suppressMessages(pam_activity(ex$cfg, by = "hour"))
dens <- pam_activity_density(act, all_species = TRUE)
head(as.data.frame(dens)[, c("species", "hour", "rate", "density")], 3)
#>       species hour rate density
#> 1 All species  0.0   NA      NA
#> 2 All species  0.1   NA      NA
#> 3 All species  0.2   NA      NA
```
