# Export detections for false-positive occupancy models

Ordinary occupancy models take every detection as true. When a
classifier makes mistakes, models that separate certain from uncertain
detections, such as
[`unmarked::occuFP()`](https://ecoverseR.github.io/unmarked/reference/occuFP.html),
can estimate occupancy and the false-positive rate together. This writes
what they need: for each species, a site by occasion table with 0 (no
detection), 1 (detections, none confirmed) and 2 (at least one detection
that a reviewer judged correct), and the events, verdicts and
annotations behind it as plain tables for other models.

## Usage

``` r
pam_export_occupancy_fp(
  cfg,
  run_id = cfg$birdnet$run_id,
  out_dir = file.path(cfg$paths$outputs, "occupancy_fp"),
  species = pam_or(cfg$occupancy$species, "all"),
  pool = NULL
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run.

- out_dir:

  Folder to write to (created if needed).

- species:

  "all" or names (scientific, common or "Scientific_Common"). Defaults
  to `occupancy$species`. Species with fewer than
  `occupancy$min_detections` counted events are left out.

- pool:

  Optional pool from
  [`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md)
  (computed if NULL).

## Value

Invisibly, a list: `y` (named list of integer matrices, sites in rows),
`type` (the occasions per data type, for
[`unmarked::unmarkedFrameOccuFP()`](https://ecoverseR.github.io/unmarked/reference/unmarkedFrameOccuFP.html)),
`summary` (per species the occasions of each kind), the tables
`occasions`, `sites`, `detections`, `verdicts`, `results` and
`annotations`, and `files`.

## Details

Occasions, sites, minimum effort, species and the rule for what counts
as a detection come from the `occupancy` section, as for
[`pam_build_occupancy()`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md).
The events are those of
[`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md),
because these are the ones that were reviewed. The model is not fitted
here.

## Which verdicts to collect

The model assumes that a true detection is confirmed with the same
chance on every occasion. Reviewing only the highest scores breaks that.
By-day rounds (`pam_validation_draw(cfg, strategy = "occasion")`) draw
whole days at random and review all their events, which is the design to
use; the `design` column of `verdicts.csv` tells the rounds apart.
Occasions with detections that were all judged incorrect stay 1 in the
tables, because the model estimates the false-positive rate from such
occasions; `occasion_results.csv` names them.

## Files

- `y_<species>.csv`: `site_id`, then one column per occasion with 0, 1,
  2 or NA (not surveyed).

- `occasions.csv`: `occasion_id`, `site_id`, `date`, `date_end`,
  `effort_hours`, `sufficient`.

- `sites.csv`: the site covariates.

- `detections.csv`: `event_id`, `occasion_id`, names, `confidence`,
  `p_correct` (empty when the run is not calibrated) and `counted`
  (FALSE for reviewed events that do not count as a detection).

- `verdicts.csv`: `event_id`, `verdict`, `true_species`, `reviewer`,
  `design` (how the event was drawn) and `inclusion_prob`.

- `occasion_results.csv`: per species and occasion with detections, the
  counts and `result`: "confirmed", "rejected", "partly reviewed",
  "unsure" or "not reviewed".

- `annotations.csv`: when segments of the recall stage were annotated,
  per segment and species `present` (1, 0, or empty for "possible").

- `schema.json`: name (`pamline-occupancy-fp`), version, settings and
  files.

## References

Chambert, T., Miller, D. A. W. and Nichols, J. D. (2015). Modeling false
positive detections in species occurrence data under different study
designs. *Ecology* 96, 332-339.
[doi:10.1890/14-1507.1](https://doi.org/10.1890/14-1507.1)

Miller, D. A., Nichols, J. D., McClintock, B. T., Grant, E. H. C.,
Bailey, L. L. and Weir, L. A. (2011). Improving occupancy estimation
when two types of observational error occur: non-detection and species
misidentification. *Ecology* 92, 1422-1428.
[doi:10.1890/10-1396.1](https://doi.org/10.1890/10-1396.1)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "occasion"))
# normally the review app writes this file; here the verdicts are made up
results <- data.frame(sample_id = new$sample_id,
                      verdict = rep_len(c("correct", "incorrect"), nrow(new)),
                      true_species = "", note = "", reviewer = "example",
                      reviewed_at = format(Sys.time()))
val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)

fp <- suppressMessages(pam_export_occupancy_fp(ex$cfg, out_dir = tempfile("fp_")))
as.data.frame(fp$summary)
#>          scientific_name n_sites n_occasions n_none n_uncertain n_confirmed
#> 1         Gracula indica       2           2      1           1           0
#> 2       Ocyceros griseus       2           2      0           0           2
#> 3 Psittacula columboides       2           2      0           1           1
#>   n_rejected
#> 1          1
#> 2          0
#> 3          1
fp$y[[1]]
#>       2026-04-05 2026-04-06
#> G0059          0         NA
#> G0110         NA          1
if (FALSE) { # \dontrun{
# with enough sites and occasions, unmarked fits the model (type 3 data)
umf <- unmarked::unmarkedFrameOccuFP(y = fp$y[[1]], type = fp$type)
fit <- unmarked::occuFP(detformula = ~ 1, FPformula = ~ 1, Bformula = ~ 1,
                        stateformula = ~ 1, data = umf)
} # }
```
