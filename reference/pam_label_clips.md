# Cut labeled clips for BirdNET training

Turns annotation tables and their recordings into a training folder:
each annotated sound is cut to a fixed-length clip and saved in a folder
named after its species, the layout `birdnet-train` and
[`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)
expect. Original recordings are only read.

## Usage

``` r
pam_label_clips(
  annotations,
  audio_dir = NULL,
  out_dir,
  mode = c("annotation", "tile"),
  clip_s = 3,
  merge_gap_s = 1,
  min_overlap_s = 1,
  overlap_s = 0,
  keep_last = FALSE,
  class_name = c("label", "scientific_common", "scientific", "common"),
  species = NULL,
  multi_species = c("each", "skip"),
  noise = c("none", "per_file"),
  noise_per_file = 1,
  noise_margin_s = 1,
  complete_files = NULL,
  test_fraction = 0,
  test_dir = NULL,
  seed = 1,
  format = c("wav", "flac"),
  sample_rate = NULL,
  mono = TRUE,
  on_existing = c("skip", "overwrite", "replace"),
  dry_run = FALSE,
  quiet = FALSE
)
```

## Arguments

- annotations:

  An annotation table (see
  [`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md))
  or the path of an annotation file, read with
  [`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md).

- audio_dir:

  Folder with the recordings (searched recursively; names are matched
  case-insensitively, extension optional). `NULL`: the `file` column
  must hold paths that exist.

- out_dir:

  Output folder (created): one sub-folder per label goes here.

- mode, clip_s, merge_gap_s, min_overlap_s, overlap_s, keep_last,
  multi_species, noise, noise_per_file, noise_margin_s, complete_files,
  seed:

  See
  [`pam_label_windows()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_windows.md).

- class_name:

  How folders are named: `"label"` (default), the label text of the
  table as written; or, built from the two name columns with
  [`pam_label_class_name()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_class_name.md),
  `"scientific_common"`, `"scientific"` or `"common"`.

- species:

  Optional species names (common or scientific): cut only these.

- test_fraction:

  Share of recordings (0 to 0.9) to put in `test_dir`.

- test_dir:

  Folder for the held-out recordings. Default: `out_dir` with `_test`
  added to its name.

- format:

  `"wav"` (default) or `"flac"`.

- sample_rate:

  Output sample rate; `NULL` keeps each recording's own.

- mono:

  Mix to one channel (default).

- on_existing:

  What to do with a clip that already exists: `"skip"` (default, keeps
  it), `"overwrite"`, or `"replace"`, which first deletes the clips that
  the existing manifest lists for the recordings being cut again (and
  nothing else) and then cuts them anew.

- dry_run:

  If `TRUE`, return the plan and write nothing.

- quiet:

  If `TRUE`, no progress messages.

## Value

Invisibly, a list with `clips` (data.table, one row per planned clip
with its `clip` path (`<label>/<file>`, relative to `out_dir`, or to
`test_dir` where `set` is `"test"`), `set`, `class`, `source_file`,
times, `annotation_ids`, `overlap_s`, `padded`, `created` and `status`:
`"created"`, `"existing"` or `"failed"`), `summary` (clips per class and
set), `skipped` (data.table with the annotation `row` and the `reason`),
`train_check` (the result of
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)
on `out_dir`, `NULL` for a dry run), `out_dir` and `test_dir`.

## Details

Windows are planned by
[`pam_label_windows()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_windows.md)
(see there for the window rules, `mode`, noise and several-species
handling). Clips are written straight into one sub-folder per label:
`<out_dir>/<label>/<recording>_<start_ms>_<id8>.<ext>`. The label is the
text of the table's species/label column (common name, or scientific
name where there is only that), exactly as written, only trimmed and
made safe as a folder name on Windows (illegal characters become `_`,
trailing dots and spaces are removed, reserved names such as `CON` get a
trailing `_`, at most 100 characters). Different spellings give
different folders. On Windows and macOS, names that differ only in
capitals are the same folder. Noise windows go to a folder called
`noise`. With `test_fraction > 0`, that share of the recordings (chosen
at random, whole recordings only) goes to `test_dir` instead, in the
same one-folder-per-label layout, so no recording is in both sets; this
needs at least two recordings. A manifest `<out_dir>/clips_manifest.csv`
lists every clip with its source and times. The folder `out_dir` can be
given directly to `birdnet-train` or
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md);
the manifest is a file, not a class folder.

Rows are skipped, and listed in `skipped`, when the file name, the times
or the species name is missing, when the recording cannot be found in
`audio_dir` or read, or when the annotation starts after the end of the
recording.

Clips of WAV recordings are cut sample-exactly. For flac, mp3, ogg and
m4a the audio is decoded with av and trimmed afterwards; seeking in
compressed audio is only accurate to tens of milliseconds, so those
clips can be off by that much. Output is 16-bit; stereo is mixed to mono
unless `mono = FALSE`.

This is a standalone tool for building training data for a custom
BirdNET classifier. It is not a workflow stage and no workflow function
calls it. Use
[`pam_label_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_app.md)
or
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)
to get annotations, `pam_label_clips()` to cut them into one folder of
clips per label,
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)
to check that folder, and
[`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)
or
[`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)
to train.

## See also

[`pam_label_windows()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_windows.md),
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md),
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md),
[`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)

## Examples

``` r
dir <- file.path(tempdir(), "clips_demo")
dir.create(file.path(dir, "audio"), recursive = TRUE, showWarnings = FALSE)
sr <- 16000
tone <- tuneR::Wave(left = round(8000 * sin(2 * pi * 2000 * (1:(sr * 20)) / sr)),
                    samp.rate = sr, bit = 16)
tuneR::writeWave(tone, file.path(dir, "audio", "rec1.wav"))
ann <- pam_label_table(data.frame(
  file = "rec1.wav", start_s = c(5, 12), end_s = c(6, 13),
  common_name = "Great Tit", scientific_name = "Parus major"
))
res <- pam_label_clips(ann, audio_dir = file.path(dir, "audio"),
                       out_dir = file.path(dir, "training"), quiet = TRUE)
res$summary
#>        class    set n_clips
#>       <char> <char>   <int>
#> 1: Great Tit  train       2
list.files(file.path(dir, "training"), recursive = TRUE)
#> [1] "Great Tit/rec1_11000_622f6d3f.wav" "Great Tit/rec1_4000_184e8708.wav" 
#> [3] "clips_manifest.csv"               
```
