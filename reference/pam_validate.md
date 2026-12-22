# Open the validation app

Shows the exported spectrogram and audio of each sampled event in random
order and records "correct", "incorrect" (plus the true species) or
"unsure". Every save is written immediately to `validation_results.csv`,
so you can stop at any time and continue later.

## Usage

``` r
pam_validate(
  cfg = NULL,
  run_id = cfg$birdnet$run_id,
  reviewer = pam_or(cfg$validation$reviewer, ""),
  show_confidence = isTRUE(cfg$validation$show_confidence),
  lang = NULL,
  adjudicate = FALSE,
  pack = NULL
)
```

## Arguments

- cfg:

  A `pam_config` object. Not needed with `pack`.

- run_id:

  Detection run.

- reviewer:

  Name pre-filled in the app; in a shared review, the person who is
  reviewing.

- show_confidence:

  Show the model's confidence while reviewing. Hidden by default
  (`validation$show_confidence`) to avoid biasing the reviewer.

- lang:

  Interface language code (for example `"en"`); `NULL` chooses it as
  [`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)
  does. Translations live in `inst/i18n/<code>.yml`.

- adjudicate:

  Settle the clips that reviewers disagree on.

- pack:

  Path of a review pack made by
  [`pam_reviewer_pack()`](https://pradeeshwarrj.github.io/pamline/reference/pam_reviewer_pack.md).

## Value

Nothing; runs until the app is closed.

## Several reviewers

In a shared review (see
[`pam_validation_assign()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_assign.md))
give `reviewer`: the app then shows only that person's clips and saves
to their own file. Start it with `adjudicate = TRUE` to settle the clips
the reviewers disagree on; it shows what each of them said. A reviewer
on another computer opens the review pack they were sent with
`pam_validate(pack = "review_....zip")` and sends back the
`verdicts_....csv` file from the extracted folder.

## Examples

``` r
if (interactive() && pam_ffmpeg_available()) {
  ex <- pam_example_project()
  res <- suppressMessages(pam_scan_audio(ex$cfg))
  proc <- suppressMessages(pam_process_detections(ex$cfg))
  new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 5))
  out <- suppressMessages(pam_validation_export(ex$cfg))   # clips and spectrograms to review
  pam_validate(ex$cfg)
}
```
