# How steady are the thresholds?

Refits each species' own calibration model many times on whole
recordings drawn with replacement, and reports the spread of the
thresholds. Clips from one recording resemble each other, so this
interval is more honest than the one from the model alone, which treats
every clip as independent.

## Usage

``` r
pam_threshold_bootstrap(
  cfg,
  run_id = cfg$birdnet$run_id,
  n_boot = 500L,
  conf = 0.95,
  seed = pam_or(cfg$validation$seed, 1L),
  ...
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run.

- n_boot:

  Number of refits.

- conf:

  Confidence level.

- seed:

  Random seed.

- ...:

  Passed to
  [`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)
  (for example `target`, `min_judged`).

## Value

A data.table, one row per species with a model of its own: `threshold`,
`boot_low`, `boot_high`, `threshold_safe`, `n_recordings` and
`share_solved`, the share of refits that gave a threshold. Below 0.9 the
threshold is not steady, and the interval is NA below 0.5.

## Details

`threshold_safe` is the upper end of the interval. Use it instead of the
threshold when wrong detections are costly and losing some good ones is
not.

## See also

[`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 12))
val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
# normally the review app writes this file; here the verdicts are made up
results <- data.frame(sample_id = new$sample_id,
                      verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
                      true_species = "", note = "", reviewer = "example",
                      reviewed_at = format(Sys.time()))
utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
# the example is far too small for a real answer
suppressMessages(pam_threshold_bootstrap(ex$cfg, n_boot = 20, min_judged = 3, min_per_class = 1,
                                         own_max_p = Inf))
#> Null data.table (0 rows and 0 cols)
```
