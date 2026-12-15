# Read an annotation file into the canonical table

Reads a Raven selection table, an Audacity label track or a generic
delimited table, and returns the canonical annotation table of
[`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md).
Rows are never dropped: problems are flagged in the import report
instead. Files with a byte-order mark, CRLF line ends, empty lines,
empty or repeated column names are all accepted.

## Usage

``` r
pam_label_read(
  path,
  format = NULL,
  file = NULL,
  columns = NULL,
  audio_dir = NULL
)
```

## Arguments

- path:

  Path to the annotation file.

- format:

  `NULL` (detect it, see
  [`pam_label_detect_format()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_detect_format.md))
  or one of `"raven"`, `"audacity"`, `"csv"` (generic), `"textgrid"`.

- file:

  Recording name to use when the file has no file column. Default:
  derived from the name of the annotation file.

- columns:

  Named character vector (or list) mapping canonical column names to
  column names in the file, e.g.
  `c(start_s = "Start", end_s = "End", common_name = "Species")`. Takes
  priority over automatic matching.

- audio_dir:

  Optional folder with the recordings, to match file names.

## Value

A canonical annotation table. The attribute `"import_report"` is a list
with `path`, `format`, `rows_read`, `n_flagged` (rows with a problem),
`flags` (data.table with `row` and `problem`) and `unmatched_files`
(file names with no recording in `audio_dir`).

## Details

**Raven** (tab-separated, header with `Begin Time (s)`): `Begin File`
and `File Offset (s)` are used when present, so a table that covers
several recordings is split correctly (start is the file offset, end is
the offset plus the selection length). Without a file column the
recording is taken from `file`, or from the name of the table with a
`_selections`, `.selections` or `.Table.1.selections` ending removed. A
column called `common_name`, `species`, `annotation` or `label` (first
one found) becomes `common_name`; `confidence` or `score` becomes
`confidence`; `remarks`, `notes` or `comments` becomes `notes`. Columns
that are not recognized are kept after the canonical columns.

**Audacity** label tracks have lines of start, end and label. A line
that begins with a backslash and carries two numbers gives the low and
high frequency of the label before it (a spectral selection). Labels
without such a line get `NA` frequencies and are flagged. The
backslash-line syntax follows Audacity's documented label export and is
**unverified** against files from every Audacity version.

**Generic** tables (comma, semicolon or tab separated) are read through
`columns`, or through column names that match the canonical names or the
usual aliases (`start`, `end`, `species`, ...). TextGrid files are
detected but not read yet.

Annotations are matched to recordings by file name when `audio_dir` is
given: case-insensitive, extension optional, folders searched
recursively. A matched row gets the audio path relative to `audio_dir`.
A row with no matching recording is kept and flagged.

This is a standalone tool for building training data for a custom
BirdNET classifier. It is not a workflow stage and no workflow function
calls it. Use
[`pam_label_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_app.md)
or `pam_label_read()` to get annotations,
[`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md)
to cut them into one folder of clips per label,
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)
to check that folder, and
[`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)
or
[`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)
to train.

## See also

[`pam_label_write()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_write.md),
[`pam_label_check()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_check.md)

## Examples

``` r
f <- file.path(tempdir(), "rec1_selections.txt")
writeLines(c(
  paste(c("Selection", "View", "Channel", "Begin Time (s)", "End Time (s)",
          "Low Freq (Hz)", "High Freq (Hz)", "common_name", "confidence", "remarks"),
        collapse = "\t"),
  "1\tSpectrogram 1\t1\t1.5\t2.4\t2000\t6000\tGreat Tit\t0.9\tclear",
  "2\tSpectrogram 1\t1\t7.0\t8.1\t1500\t4000\tBlackbird\t0.8\t"
), f)
tbl <- pam_label_read(f)
tbl[, c("file", "start_s", "end_s", "common_name", "notes")]
#>      file start_s end_s common_name  notes
#>    <char>   <num> <num>      <char> <char>
#> 1:   rec1     1.5   2.4   Great Tit  clear
#> 2:   rec1     7.0   8.1   Blackbird   <NA>
attr(tbl, "import_report")$rows_read
#> [1] 2
```
