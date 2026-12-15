# Write an annotation table to a Raven, Audacity or CSV file

Writes the canonical annotation table in a format other tools can open.
The files are UTF-8 without byte-order mark. Audio is never touched.

## Usage

``` r
pam_label_write(
  tbl,
  path,
  format = c("raven", "audacity", "csv"),
  by_file = FALSE
)
```

## Arguments

- tbl:

  An annotation table, see
  [`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md).

- path:

  Output file. A folder for `format = "audacity"`, and for the other
  formats when `by_file = TRUE`.

- format:

  `"raven"`, `"audacity"` or `"csv"`.

- by_file:

  If `TRUE`, write one file per recording into the folder `path`
  (`<recording>.selections.txt` or `<recording>.csv`).

## Value

The paths written, invisibly.

## Details

- `"raven"`: a tab-separated selection table with the columns
  `Selection`, `View`, `Channel`, `Begin Time (s)`, `End Time (s)`,
  `Low Freq (Hz)`, `High Freq (Hz)`, `Begin File` and `File Offset (s)`,
  followed by the annotation fields (`remarks` holds `notes`). It reads
  back with
  [`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)
  without loss. Missing frequencies are written empty.

- `"audacity"`: one label track per recording, with a backslash line for
  the frequency range of each label that has one. Always writes into the
  folder `path`, as `<recording>.labels.txt`. The backslash-line syntax
  is **unverified** against every Audacity version.

- `"csv"`: a comma-separated copy of the table.

This is a standalone tool for building training data for a custom
BirdNET classifier. It is not a workflow stage and no workflow function
calls it. Use
[`pam_label_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_app.md)
or
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)
to get annotations,
[`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md)
to cut them into one folder of clips per label,
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)
to check that folder, and
[`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)
or
[`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)
to train.

## See also

[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)

## Examples

``` r
tbl <- pam_label_table(data.frame(
  file = c("rec1.wav", "rec1.wav", "rec2.wav"),
  start_s = c(1, 5, 2), end_s = c(2, 6, 3.5),
  low_hz = 2000, high_hz = 6000,
  common_name = c("Great Tit", "Blackbird", "Great Tit")
))
out <- file.path(tempdir(), "selections.txt")
pam_label_write(tbl, out, format = "raven")
nrow(pam_label_read(out))
#> [1] 3
pam_label_write(tbl, file.path(tempdir(), "labels"), format = "audacity")
```
