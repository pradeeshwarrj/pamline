# How well do the reviewers agree?

Compares the verdicts on clips that more than one reviewer judged. Kappa
is the agreement beyond what chance alone would give: 1 is perfect, 0 is
no better than chance. For every pair of reviewers it is Cohen's kappa;
with three or more reviewers, Fleiss' kappa over the clips that all of
them judged is given as well.

## Usage

``` r
pam_reviewer_agreement(cfg, run_id = cfg$birdnet$run_id)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run.

## Value

A list:

- `pairs`: per pair of reviewers, `n` clips both judged, `agreement`
  (share with the same verdict) and `kappa`.

- `overall`: `method`, `n_reviewers`, `n`, `agreement` (for Fleiss'
  kappa the mean share of agreeing pairs) and `kappa`; NULL when no clip
  was judged by all reviewers.

- `disagreements`: the clips with different verdicts, one column per
  reviewer, and whether they are `settled`.

- `progress`: per reviewer, clips `assigned` and `done`.

## Details

Kappa depends on how common each verdict is: when nearly all clips are
correct it can be low although the reviewers agree on almost all of
them, so read it with `agreement`. It is NA when every verdict is the
same, because chance agreement is then complete. With few shared clips
it is unsteady; raise `overlap` in
[`pam_validation_assign()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_assign.md).

## References

Cohen, J. (1960). A coefficient of agreement for nominal scales.
*Educational and Psychological Measurement* 20, 37-46.
[doi:10.1177/001316446002000104](https://doi.org/10.1177/001316446002000104)

Fleiss, J. L. (1971). Measuring nominal scale agreement among many
raters. *Psychological Bulletin* 76, 378-382.
[doi:10.1037/h0031619](https://doi.org/10.1037/h0031619)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi"), overlap = 1))
val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
# normally the review app writes these files; here the verdicts are made up
made_up <- list(Asha = c("correct", "correct", "incorrect", "correct"),
                Ravi = c("correct", "incorrect", "incorrect", "correct"))
for (r in names(made_up)) {
  utils::write.csv(data.frame(sample_id = new$sample_id, verdict = rep_len(made_up[[r]], nrow(new)),
                              true_species = "", note = "", reviewer = r,
                              reviewed_at = "2026-05-01 10:00:00"),
                   file.path(val_dir, paste0("validation_results_", r, ".csv")), row.names = FALSE)
}
pam_reviewer_agreement(ex$cfg)$pairs
#>    reviewer_1 reviewer_2     n agreement kappa
#>        <char>     <char> <int>     <num> <num>
#> 1:       Asha       Ravi     8      0.75   0.5
```
