# Calibrated probability that each detection is correct

Applies the fitted calibration to detections, using for each species the
model that
[`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)
used for its threshold: the species' own model, or the pooled model when
the species fell back to it. Species that got only the default threshold
have no model, so their probability is `NA`; so are scores below the
lowest reviewed score of the model (the curve is not extrapolated
downwards).

## Usage

``` r
pam_calibrated_probability(cal, detections)
```

## Arguments

- cal:

  The list returned by
  [`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md).

- detections:

  A data frame with `scientific_name` and `confidence` (for example a
  table from
  [`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)).
  When the shared model has site effects, the site comes from a
  `site_id` or `rel` column; without either, an average site is assumed.

## Value

`detections` as a data.table with two added columns: `p_correct` (the
fitted probability, `NA` where there is no model) and `p_model`
("logistic", "shared", "pooled" or "none").

## Details

The probability is the model's estimate for a single detection with that
score, so it is a calibrated score, not a guarantee. It is only as good
as the review sample behind the model (see `auc` and `n_judged` in
`cal$thresholds`).

## See also

[`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)

## Examples

``` r
ex <- pam_example_project()
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
results <- data.frame(sample_id = new$sample_id,
                      verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
                      true_species = NA_character_, note = "", reviewer = "example",
                      reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
cal <- suppressMessages(pam_calibrate(ex$cfg, min_judged = 3, min_per_class = 1,
                                      own_max_p = Inf))
p <- pam_calibrated_probability(cal, new)
head(as.data.frame(p)[, c("scientific_name", "confidence", "p_correct")], 3)
#>          scientific_name confidence p_correct
#> 1 Psittacula columboides       0.81        NA
#> 2 Psittacula columboides       0.66        NA
#> 3 Psittacula columboides       0.58        NA
```
