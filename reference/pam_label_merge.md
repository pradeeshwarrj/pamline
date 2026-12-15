# Merge annotation tables

Combines an existing annotation table with new annotations.

## Usage

``` r
pam_label_merge(existing, new, mode = c("merge", "replace"))
```

## Arguments

- existing:

  An annotation table, see
  [`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md).

- new:

  An annotation table with new or revised annotations.

- mode:

  `"merge"` (default) or `"replace"`, see Details.

## Value

A canonical annotation table.

## Details

With `mode = "merge"` rows are matched by `id`: a new row with an id
that is already present replaces that row, and other new rows are added.
With `mode = "replace"` every recording that appears in `new` is taken
from `new` alone (its old rows are dropped), and recordings that are not
in `new` are kept. Merging never touches audio files.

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

## Examples

``` r
old <- pam_label_table(data.frame(file = "a.wav", start_s = 1, end_s = 2,
                                  common_name = "Great Tit"))
new <- pam_label_table(data.frame(file = c("a.wav", "a.wav"),
                                  start_s = c(1, 5), end_s = c(2, 6),
                                  common_name = c("Great Tit", "Blackbird")))
nrow(pam_label_merge(old, new))
#> [1] 2
nrow(pam_label_merge(old, new, mode = "replace"))
#> [1] 2
```
