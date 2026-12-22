# One verdict per clip from several reviewers

Combines the verdicts of a shared review. A clip seen by one reviewer
keeps that verdict. A clip seen by more than one gets the verdict they
agree on; without agreement it becomes `"disagreement"` and is left out
of precision and calibration until someone settles it with
`pam_validate(cfg, adjudicate = TRUE)`. A settled verdict always wins.

## Usage

``` r
pam_validation_consensus(
  cfg,
  run_id = cfg$birdnet$run_id,
  rule = pam_or(cfg$validation$consensus, "all_agree")
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run.

- rule:

  `"all_agree"`: every reviewer of the clip gave the same verdict
  ("unsure" is a verdict like the others). `"majority"`: more than half
  did. Defaults to `validation$consensus`, else "all_agree".

## Value

A data.table, one row per reviewed clip: `sample_id`, `verdict`
("correct", "incorrect", "unsure" or "disagreement"), `true_species`
(when the reviewers named the same one), `note`, `reviewer` (all names),
`reviewed_at` (the latest), `n_reviewers` and `adjudicated`.

## Details

[`pam_validation_import()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_import.md)
uses this by itself when a review is shared.

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 6))
who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi"), overlap = 0.5))
val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
# normally the review app writes these files; here the verdicts are made up
for (r in c("Asha", "Ravi")) {
  mine <- who$sample_id[who$reviewer == r]
  verdicts <- data.frame(sample_id = mine, verdict = "correct", true_species = "", note = "",
                         reviewer = r, reviewed_at = "2026-05-01 10:00:00")
  if (r == "Ravi") verdicts$verdict[1] <- "incorrect"
  utils::write.csv(verdicts, file.path(val_dir, paste0("validation_results_", r, ".csv")),
                   row.names = FALSE)
}
as.data.frame(pam_validation_consensus(ex$cfg))[, c("sample_id", "verdict", "reviewer")]
#>   sample_id      verdict   reviewer
#> 1         1 disagreement Asha, Ravi
#> 2         2      correct       Ravi
#> 3         3      correct Asha, Ravi
#> 4         4      correct       Asha
#> 5         5      correct Asha, Ravi
#> 6         6      correct       Asha
```
