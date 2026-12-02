# Check the deployment sheet against the config and the audio file names

A checkpoint to run before Stage 1. It reads `deployments.csv` (never
changing it) and reports what should be changed so the sheet, the config
and the audio file names agree: header names and order, extra or missing
columns, the grid naming convention, date and time formats, coordinates,
duplicate ids, and differences between your config and the template.

## Usage

``` r
pam_check_deployment_sheet(
  cfg,
  path = cfg$paths$deployment_sheet,
  audio_dir = cfg$paths$audio_standardized,
  files = NULL,
  max_files = 50000L,
  fix = FALSE,
  out = NULL,
  strict = FALSE
)
```

## Arguments

- cfg:

  A `pam_config` object.

- path:

  Deployment sheet. Defaults to `cfg$paths$deployment_sheet`.

- audio_dir:

  Folder with the standardized audio, used to compare the grids in the
  sheet with the grids in the file names. Defaults to
  `cfg$paths$audio_standardized`; skipped when it does not exist.

- files:

  Optional character vector of audio files (skips the folder listing).

- max_files:

  Most audio files whose names are compared (a sample of the first
  `max_files` if there are more).

- fix:

  If TRUE, write a corrected copy of the sheet (see Details).

- out:

  Path of the corrected copy. Defaults to `<sheet>_fixed.csv` next to
  the original.

- strict:

  If TRUE, abort when the report contains an ERROR.

## Value

A `pam_deployment_report`: a list with `issues` (data.table `severity`,
`check`, `column`, `rows`, `found`, `expected`, `fix`), `header_found`,
`header_expected`, `suggested_columns`, `suggested_pattern`, `fixed`
(paths written, or NULL) and `ok` (no ERROR). `rows` are row numbers as
seen in a spreadsheet (the header is row 1).

## Details

Grids are read exactly as written, so any convention works (`G0059`,
`TAMIN001`, `SITE-A12`, `59`). The one place the convention is written
down is `filenames$pattern`, whose `(?<grid>...)` group must match every
grid of the sheet; when it does not, the report suggests a pattern built
from your grid names and file names. The standardized file names are
`<grid>_YYYYMMDD_HHMMSS`, so the suggestion has that shape.

`fix = TRUE` writes the corrected copy and `<name>_changes.csv` (every
changed cell: row, column, old, new). Safe repairs only: columns renamed
and reordered to `deployments$columns` (extra columns kept at the end),
spaces trimmed, blank rows dropped, and dates and times rewritten to the
configured format when the format is unambiguous for the whole column.
Grids are never rewritten. Ambiguous dates, missing recovery times,
overlaps, duplicate ids and grid/pattern mismatches stay in the report
for you to decide.

## Examples

``` r
ex <- pam_example_project()
rep <- pam_check_deployment_sheet(ex$cfg)
#> Error in pam_check_deployment_sheet(ex$cfg): could not find function "pam_check_deployment_sheet"
rep$ok
#> Error in rep$ok: object of type 'special' is not subsettable
rep$issues
#> Error in rep$issues: object of type 'special' is not subsettable
```
