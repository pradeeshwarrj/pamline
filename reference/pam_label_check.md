# Check an annotation table

Looks for problems that would give wrong clips or training data and
returns them as a table. Nothing is changed.

## Usage

``` r
pam_label_check(tbl, audio_dir = NULL, durations = NULL, species = NULL)
```

## Arguments

- tbl:

  An annotation table, see
  [`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md).

- audio_dir:

  Optional folder with the recordings (searched recursively). Enables
  the missing-file and unmatched-audio checks.

- durations:

  Optional recording lengths in seconds: a named numeric vector (names
  are file names) or a data frame with columns `file` and `duration_s`.
  Enables the box-beyond-duration check.

- species:

  Optional character vector of accepted species names (common or
  scientific, case-insensitive). Enables the unknown-species check.

## Value

A data.table with columns `row` (row of `tbl`, `NA` for problems that
belong to no row), `severity` (`"ERROR"`, `"WARN"` or `"INFO"`) and
`problem`. Zero rows means no problems were found.

## Details

The checks are: a missing file name or missing times (`ERROR`); start
not before end (`ERROR`); low frequency not below high frequency
(`ERROR`); negative times or frequencies (`ERROR`); a file that is not
in `audio_dir` (`ERROR`); a box that runs past the end of the recording,
from `durations` (`ERROR`); a species that is not in `species` (`WARN`);
and audio files in `audio_dir` that have no annotation at all (`INFO`).
File names are matched to audio case-insensitively and without the
extension.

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
tbl <- pam_label_table(data.frame(
  file = c("a.wav", "a.wav", "b.wav"),
  start_s = c(1, 8, 3), end_s = c(2, 7, 4),
  low_hz = c(1000, 1000, 5000), high_hz = c(4000, 4000, 2000),
  common_name = c("Great Tit", "Great Tit", "Blackbird")
))
pam_label_check(tbl, durations = c(a.wav = 10, b.wav = 3.5),
                species = "Great Tit")
#>      row severity                                     problem
#>    <int>   <char>                                      <char>
#> 1:     2    ERROR                     start is not before end
#> 2:     3    ERROR   low frequency is not below high frequency
#> 3:     3    ERROR box extends beyond the end of the recording
#> 4:     3     WARN            species not in the accepted list
```
