# Detections by date and hour

Counts the cleaned detections of each species in every hour of every
date and divides them by the time that was recorded in that hour. The
table is what
[`pam_plot_heatmap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md)
draws. It is the date-by-hour counterpart of
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)
(which pools either the dates or the hours).

## Usage

``` r
pam_activity_grid(
  cfg,
  run_id = cfg$birdnet$run_id,
  species = NULL,
  thresholds = NULL,
  min_confidence = NULL,
  min_date = NULL,
  max_date = NULL,
  hours = NULL,
  by_site = FALSE,
  min_effort_hours = 0
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run (sub-folder of paths\$detections).

- species:

  Optional species to keep: scientific names, common names or species
  labels, in any capitalization. `NULL` keeps all.

- thresholds:

  Optional per-species thresholds (a data frame, or the path of a CSV
  file, with `scientific_name` and `threshold`), for example from
  [`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md).
  They are applied on top of Stage 4 and can only remove more events.

- min_confidence:

  Optional single number between 0 and 1: events with a lower confidence
  are left out, for every species. It can be combined with `thresholds`;
  both only remove events.

- min_date, max_date:

  Optional first and last date to include, as dates or text such as
  `"2026-04-01"`. They limit the events **and** the recording effort, so
  the rates stay correct.

- hours:

  Optional whole numbers from 0 to 23: only these clock hours are used,
  for events and effort alike (for example `4:7` for the dawn hours).

- by_site:

  If `FALSE` (the default), sites are pooled: the rate is all detections
  divided by all recorded hours. If `TRUE`, one row per site.

- min_effort_hours:

  Periods with less recorded time than this get no rate (`NA`) and
  `sufficient = FALSE`. Default 0 keeps every period with any recording.

## Value

A data.table with one row per recorded date and hour (and per site when
`by_site = TRUE`) and species: `date`, `hour`, `species`,
`scientific_name`, `n_detections`, `effort_hours`, `detections_per_hour`
(`NA` when the recorded time is below `min_effort_hours`), `sufficient`
and, for pooled tables, `n_sites_surveyed`. An hour that was recorded
with no detection has `n_detections = 0`. An hour that was not recorded
has no row.

## Details

Hours are local clock hours of the project time zone; a recording is
split over the hours it covers, as in
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md).
The rate is detected events (Stage 4 merges overlapping BirdNET windows)
per recorded hour, so it is an activity index and not a count of
animals. Species selection and thresholds work as in
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md).

## See also

[`pam_plot_heatmap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md),
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))
grid <- suppressMessages(pam_activity_grid(ex$cfg))
head(as.data.frame(grid)[, c("date", "hour", "species", "n_detections", "effort_hours")], 4)
#>         date hour                                species n_detections
#> 1 2026-04-05   18      Gracula indica_Southern Hill Myna            0
#> 2 2026-04-06    6      Gracula indica_Southern Hill Myna            1
#> 3 2026-04-05   18 Ocyceros griseus_Malabar Gray Hornbill            2
#> 4 2026-04-06    6 Ocyceros griseus_Malabar Gray Hornbill            2
#>   effort_hours
#> 1  0.001666667
#> 2  0.001666667
#> 3  0.001666667
#> 4  0.001666667
# only the evening hours of the first two days
eve <- suppressMessages(pam_activity_grid(ex$cfg, hours = 18:19,
                                          min_date = "2026-04-05", max_date = "2026-04-06"))
unique(eve$hour)
#> [1] 18
```
