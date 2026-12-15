# Plan clip windows from annotations (no audio)

Works out which time windows to cut from each recording, without
touching audio. It is the planning step of
[`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md),
exposed so the result can be inspected or tested.

## Usage

``` r
pam_label_windows(
  tbl,
  durations,
  mode = c("annotation", "tile"),
  clip_s = 3,
  merge_gap_s = 1,
  min_overlap_s = 1,
  overlap_s = 0,
  keep_last = FALSE,
  multi_species = c("each", "skip"),
  noise = c("none", "per_file"),
  noise_per_file = 1,
  noise_margin_s = 1,
  complete_files = NULL,
  seed = 1,
  species = NULL
)
```

## Arguments

- tbl:

  An annotation table, see
  [`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md).

- durations:

  Recording lengths in seconds: a named numeric vector (names are file
  names) or a data frame with `file` and `duration_s`.

- mode:

  `"annotation"` (default) or `"tile"`.

- clip_s:

  Clip length in seconds.

- merge_gap_s:

  Same-species annotations closer than this are grouped.

- min_overlap_s:

  Minimum annotated seconds inside a window.

- overlap_s:

  Overlap between consecutive windows of a long group (or tile
  segments). Must be less than `clip_s`.

- keep_last:

  Tile mode: keep a short final segment (padded).

- multi_species:

  `"each"` (default) or `"skip"`, see Details.

- noise:

  `"none"` (default) or `"per_file"`.

- noise_per_file:

  Noise windows per complete recording.

- noise_margin_s:

  Distance noise windows keep from annotations.

- complete_files:

  Names of fully annotated recordings (matched like annotation file
  names: case-insensitive, extension optional).

- seed:

  Random seed for noise windows.

- species:

  Optional species names (common or scientific): only these get event
  windows. Other annotations still keep noise windows away and count for
  `multi_species = "skip"`.

## Value

A data.table with `file`, `clip_start_s`, `clip_end_s`, `class_species`
(common name, else scientific), `common_name`, `scientific_name`,
`annotation_ids` (`;`-separated), `overlap_s` (annotated seconds inside
the window), `padded` and `kind` (`"event"` or `"noise"`).
`clip_end_s - clip_start_s` is always `clip_s`.

## Details

**Annotation mode** (default). Annotations of the same species that are
less than `merge_gap_s` apart form a group. A group that fits in
`clip_s` gets one window of `clip_s` centered on it; at the start or end
of a recording the window is shifted inward, so it never runs past the
file. A longer group is split into consecutive windows that start every
`clip_s - overlap_s` seconds. A window is kept only if at least
`min_overlap_s` seconds of the species' annotations lie inside it (for
annotations shorter than that, their own length). A recording shorter
than `clip_s` gets one window per species, from 0 to `clip_s`, marked
`padded = TRUE`: the clip cutter fills the missing part with silence.

**Tile mode**. Only recordings listed in `complete_files` (recordings in
which every sound of interest is annotated) are cut, into consecutive
segments of `clip_s`. A final segment shorter than `clip_s` is dropped
unless `keep_last = TRUE` (then it is padded). A segment gets the class
of every species whose annotations overlap it by `min_overlap_s`.
Segments with no species are not returned; use `noise` for background
clips.

**Several species.** Windows are planned per species, so a stretch with
two species gives a window for each (`multi_species = "each"`). With
`"skip"`, any window in which another species is also present is
dropped.

**Noise.** With `noise = "per_file"`, up to `noise_per_file` random
windows per complete recording that stay at least `noise_margin_s` away
from every annotation (of any species) are returned with class
`"noise"`. The choice is reproducible with `seed`.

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

[`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md)

## Examples

``` r
tbl <- pam_label_table(data.frame(
  file = "rec1.wav", start_s = c(10, 11, 40), end_s = c(10.8, 12, 41),
  common_name = c("Great Tit", "Great Tit", "Blackbird")
))
pam_label_windows(tbl, durations = c(rec1.wav = 60))
#>        file clip_start_s clip_end_s class_species common_name scientific_name
#>      <char>        <num>      <num>        <char>      <char>          <char>
#> 1: rec1.wav          9.5       12.5     Great Tit   Great Tit            <NA>
#> 2: rec1.wav         39.0       42.0     Blackbird   Blackbird            <NA>
#>                       annotation_ids overlap_s padded   kind
#>                               <char>     <num> <lgcl> <char>
#> 1: 50c39ffe6b3b5c63;7078ba5f5e74e79f       1.8  FALSE  event
#> 2:                  1080a9561603b20c       1.0  FALSE  event
pam_label_windows(tbl, durations = c(rec1.wav = 60), mode = "tile",
                  complete_files = "rec1.wav")
#>        file clip_start_s clip_end_s class_species common_name scientific_name
#>      <char>        <num>      <num>        <char>      <char>          <char>
#> 1: rec1.wav            9         12     Great Tit   Great Tit            <NA>
#> 2: rec1.wav           39         42     Blackbird   Blackbird            <NA>
#>                       annotation_ids overlap_s padded   kind
#>                               <char>     <num> <lgcl> <char>
#> 1: 50c39ffe6b3b5c63;7078ba5f5e74e79f       1.8  FALSE  event
#> 2:                  1080a9561603b20c       1.0  FALSE  event
```
