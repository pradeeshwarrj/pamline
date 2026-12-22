# Precision by species and confidence band, and by confidence threshold

Precision by species and confidence band, and by confidence threshold

## Usage

``` r
pam_validation_metrics(val, pool, bands, n_boot = 1000L, seed = 1L)
```

## Arguments

- val:

  Reviewed samples from
  [`pam_validation_import()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_import.md).

- pool:

  Pool of all events from
  [`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md);
  its cell sizes weight the threshold estimates, because sampling is
  stratified. Its `on_list` column, when present, marks the species on
  the species list.

- bands:

  Confidence band edges used when sampling.

- n_boot:

  Bootstrap replicates for the weighted intervals.

- seed:

  Random seed of the bootstrap.

## Value

A list:

- `cells`: per species x band: `n_pool`, `n_reviewed`, `n_correct`,
  `n_incorrect`, `n_unsure`, `n_judged`, `precision` and its 95% Wilson
  interval (unsure verdicts are excluded from precision), and `on_list`
  (whether the species is on the species list; NA when there is none).

- `thresholds`: for each species (and "ALL") and each band edge, the
  estimated precision of all events at or above that confidence,
  weighted by band size, plus `coverage` (share of those events that sit
  in bands with at least one judged sample), a 95% interval (`ci_low`,
  `ci_high`), and what it rests on: `n_judged` clips from `n_recordings`
  recordings, worth `n_eff` equally weighted clips.

- `confusion`: counts of predicted species vs the true species entered
  for incorrect verdicts.

- `by_source`: per sampling `source` ("pool" or "species_list"; NA for
  samples drawn before the source was recorded) and `on_list`: `n_pool`
  (events the source could draw from), `n_reviewed`, `n_correct`,
  `n_incorrect`, `n_unsure`, `n_judged`, `precision` and its Wilson
  interval. These are the raw shares among the reviewed events.
  `precision_weighted`, `weighted_low` and `weighted_high` weight them
  by pool size, which is the estimate to report.

## Details

Recall, false negatives and F1 cannot be estimated from reviewing
detections alone: they need a set of recordings in which every call has
been annotated independently of the detector.

## Weighted precision

A stratified round reviews as many clips of a rare species as of a
common one, so the plain share of correct clips describes the sample,
not your detections. The weighted estimates give each species x band the
weight of its pool size (see
[`pam_validation_weights()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_weights.md)).
Their interval is the wider of a bootstrap over whole recordings and a
Wilson interval on the effective sample size; it does not cover strata
without a judged clip, so read it with `coverage`.

## References

Horvitz, D. G. and Thompson, D. J. (1952). A generalization of sampling
without replacement from a finite universe. *Journal of the American
Statistical Association* 47, 663-685.
[doi:10.1080/01621459.1952.10483446](https://doi.org/10.1080/01621459.1952.10483446)

Kish, L. (1965). *Survey Sampling*. New York: John Wiley & Sons.

Wilson, E. B. (1927). Probable inference, the law of succession, and
statistical inference. *Journal of the American Statistical Association*
22, 209-212. [doi:10.2307/2276774](https://doi.org/10.2307/2276774)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
# normally the review app writes this file; here the verdicts are made up
results <- data.frame(sample_id = new$sample_id,
                      verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
                      true_species = NA_character_, note = "", reviewer = "example",
                      reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
val <- pam_validation_import(ex$cfg)
pool <- suppressMessages(pam_validation_pool(ex$cfg))
metrics <- pam_validation_metrics(val, pool, bands = unlist(ex$cfg$validation$bands))
as.data.frame(metrics$cells)[, c("scientific_name", "band", "n_pool", "n_reviewed", "precision")]
#>          scientific_name      band n_pool n_reviewed precision
#> 1         Gracula indica 0.30-0.40      1          0        NA
#> 2         Gracula indica 0.70-1.00      1          0        NA
#> 3       Ocyceros griseus 0.50-0.70      2          1       1.0
#> 4       Ocyceros griseus 0.70-1.00      2          2       1.0
#> 5 Psittacula columboides 0.40-0.50      1          1       0.0
#> 6 Psittacula columboides 0.50-0.70      2          2       0.5
#> 7 Psittacula columboides 0.70-1.00      3          2       1.0
```
