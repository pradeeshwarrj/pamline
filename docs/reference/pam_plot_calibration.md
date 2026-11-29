# Plot the calibration curves

Shows, for each species, the reviewed detections (correct = 1, incorrect
= 0) against the detector's score, the fitted probability of being
correct with its interval, the target probability, and the chosen
threshold.

## Usage

``` r
pam_plot_calibration(cal, species = NULL)
```

## Arguments

- cal:

  The list returned by
  [`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md).

- species:

  Optional species (scientific names, or "ALL" for the pooled model).
  Defaults to every species with a fitted model, up to 12.

## Value

A ggplot object.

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
cal <- suppressMessages(pam_calibrate(ex$cfg, min_judged = 3, min_per_class = 1))
if (nrow(cal$curve)) pam_plot_calibration(cal, species = "ALL")
```
