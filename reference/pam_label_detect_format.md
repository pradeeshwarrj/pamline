# Detect the format of an annotation file

Looks at the first lines of a text file and decides which annotation
format it is. Detection is by content, not by file name:

- `"raven"`:

  a tab-separated table whose header has `Begin Time (s)` and
  `End Time (s)` (a Raven selection table).

- `"audacity"`:

  tab-separated lines of start, end and label, with optional lines that
  start with a backslash (an Audacity label track).

- `"textgrid"`:

  a Praat TextGrid (`File type = "ooTextFile"`).

- `"csv_generic"`:

  any other delimited table with a header, which needs a column mapping,
  see
  [`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md).

## Usage

``` r
pam_label_detect_format(path)
```

## Arguments

- path:

  Path to the annotation file.

## Value

A list with `format` (one of the four names above) and `reason` (a short
sentence saying why).

## Details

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
f <- tempfile(fileext = ".txt")
writeLines(c("1.0\t2.5\tGreat Tit", "3.0\t4.0\tBlackbird"), f)
pam_label_detect_format(f)
#> $format
#> [1] "audacity"
#> 
#> $reason
#> [1] "tab-separated lines of start, end and label (no header)"
#> 
```
