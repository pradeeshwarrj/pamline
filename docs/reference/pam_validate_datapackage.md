# Check a Data Package (datapackage.json and its CSV files)

Checks a data package written by
[`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)
against the rules of the Frictionless Data Package and Table Schema
specifications, without needing an internet connection or any other
software. It checks the descriptor itself (names, paths, field
definitions, primary and foreign keys) and, unless `check_data = FALSE`,
that every CSV file really matches its schema: the header, the value of
each cell for its type, required, unique and allowed values, primary
keys, and that foreign keys point at existing rows.

## Usage

``` r
pam_validate_datapackage(path, check_data = TRUE)
```

## Arguments

- path:

  The `datapackage.json` file, or the folder that contains it.

- check_data:

  If `TRUE` (default), also read the CSV files and check them.

## Value

A list with `valid` (`TRUE` or `FALSE`) and `problems` (a character
vector, empty when the package is valid). It is shown as a short message
when printed.

## Details

This is an independent check written for pamline, not the official
validator. It covers what the exported package uses, such as the field
types `string`, `integer`, `number`, `boolean`, `date` and `datetime`,
and the constraints `required`, `unique` and `enum`. For a check with
the reference software, run `frictionless validate datapackage.json`
(Python, see <https://framework.frictionlessdata.io>) on the same
folder.

## See also

[`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)

## Examples

``` r
ex <- pam_example_project()
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))
out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp")))
pam_validate_datapackage(file.path(ex$root, "pamdp"))$valid
#> [1] TRUE
```
