# Bring back the verdicts of review packs

Reads the `verdicts_....csv` files that reviewers send back and adds
them to each reviewer's own verdict file. The files of other reviewers
are never touched. A part of the clips is fine; import the next file
when it comes. When a clip was judged twice, the later verdict counts.

## Usage

``` r
pam_reviewer_import(cfg, files, run_id = cfg$birdnet$run_id)
```

## Arguments

- cfg:

  A `pam_config` object.

- files:

  Paths of one or more verdict files.

- run_id:

  Detection run.

## Value

A data.table per reviewer: `n_new` (clips without a verdict before),
`n_changed`, `n_done` and `n_assigned`.

## Details

A file is refused when its pack was not made in this run, when it holds
clips or verdicts that do not belong to the pack, or when the samples
were drawn again since. Nothing is written unless all files are fine.

## Examples

``` r
# \donttest{
if (pam_ffmpeg_available() && requireNamespace("zip", quietly = TRUE)) {
  ex <- pam_example_project()
  res <- suppressMessages(pam_scan_audio(ex$cfg))
  new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 4))
  who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi")))
  out <- suppressMessages(pam_validation_export(ex$cfg))
  packs <- suppressMessages(pam_reviewer_pack(ex$cfg))
  # the reviewer's file; normally written by the review page or app
  asha <- who$sample_id[who$reviewer == "Asha"]
  back <- file.path(tempdir(), "verdicts_asha.csv")
  utils::write.csv(data.frame(pack_id = packs$pack_id[packs$reviewer == "Asha"], sample_id = asha,
                              verdict = "correct", true_species = "", note = "", reviewer = "Asha",
                              reviewed_at = "2026-05-01 10:00:00"), back, row.names = FALSE)
  suppressMessages(pam_reviewer_import(ex$cfg, back))
}
# }
```
