# Make a review pack for each reviewer

For reviewers on another computer. A pack is one zip file with only what
a review needs: the reviewer's clips and spectrograms, and the list of
species names. The recordings, the detections and the project stay with
you.

## Usage

``` r
pam_reviewer_pack(
  cfg,
  run_id = cfg$birdnet$run_id,
  reviewers = NULL,
  out_dir = NULL,
  only_open = TRUE,
  include_site = FALSE,
  lang = NULL
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run.

- reviewers:

  Reviewers to make packs for. Defaults to everybody who has clips
  assigned (see
  [`pam_validation_assign()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_assign.md)).

- out_dir:

  Folder for the zip files. Defaults to `review_packs` in the validation
  folder of the run.

- only_open:

  Leave out the clips the reviewer has already judged.

- include_site:

  Show the grid name to the reviewer.

- lang:

  Language of the browser page (see
  [`pam_validate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate.md)).

## Value

Invisibly, a data.table: `reviewer`, `n_clips`, `file`, `size_mb` and
`pack_id`.

## Details

The reviewer extracts the zip and either opens `review.html` in a
browser (nothing to install, no internet needed) or runs
`pam_validate(pack = "<the zip>")`. Both give one small file,
`verdicts_....csv`, which comes back to you for
[`pam_reviewer_import()`](https://pradeeshwarrj.github.io/pamline/reference/pam_reviewer_import.md).
pamline sends nothing anywhere; pass the files on as you like.

## What a pack does not hold

To keep the review blind, the confidence scores, the confidence bands
and the names and verdicts of other reviewers are left out, and clips
that several people review are not marked. Site names are left out
unless `include_site = TRUE`; coordinates are never included, and the
information that recorders write inside the audio files is removed. The
clips themselves are real recordings, so share them as carefully as your
other audio.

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
  packs[, c("reviewer", "n_clips")]
}
# }
```
