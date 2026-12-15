# Build a canonical annotation table

Coerces a data frame (or nothing) into the canonical annotation table
used throughout the label tools: missing columns are filled with `NA`,
column types are fixed, columns are put in canonical order and every row
gets a stable `id`. Columns that are not part of the canonical set are
kept after the canonical ones. Values that cannot be converted to
numbers become `NA` (the file readers,
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md),
report them instead).

## Usage

``` r
pam_label_table(x = NULL)
```

## Arguments

- x:

  A data frame or data.table, or `NULL` for an empty table.

## Value

A
[data.table::data.table](https://rdrr.io/pkg/data.table/man/data.table.html)
with the columns of
[`pam_label_columns()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_columns.md)
followed by any extra columns.

## Details

Ids that are already present are kept. New ids are a hash of the file,
times, frequencies and species names, so re-importing the same
annotations gives the same ids and
[`pam_label_merge()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_merge.md)
can recognize them.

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

[`pam_label_check()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_check.md),
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)

## Examples

``` r
tbl <- pam_label_table(data.frame(
  file = "rec1.wav", start_s = c(1, 5), end_s = c(2.5, 6),
  low_hz = 2000, high_hz = 6000, common_name = "Common Chaffinch"
))
tbl[, c("file", "start_s", "end_s", "common_name", "id")]
#>        file start_s end_s      common_name               id
#>      <char>   <num> <num>           <char>           <char>
#> 1: rec1.wav       1   2.5 Common Chaffinch 1a40cc0a6251d4ef
#> 2: rec1.wav       5   6.0 Common Chaffinch 0356f8566d18ff3a
pam_label_table()
#> Empty data.table (0 rows and 16 cols): file,start_s,end_s,low_hz,high_hz,common_name...
```
