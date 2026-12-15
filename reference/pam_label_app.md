# Annotate recordings on a spectrogram

Opens an app for labeling recordings by drawing boxes on a spectrogram:
add recordings (drag and drop, **Browse files** or **Browse folder**),
page through the spectrogram, draw a box around a sound in *Draw* mode,
choose *Select* mode to pick a box, and fill in the species and the
other fields. Everything is saved as you go, so you can close the app
and come back. Annotations from Raven, Audacity or CSV files can be
imported, annotations can be exported again, and **Export clips for
training** cuts the recordings into one folder per label for BirdNET
training (see
[`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md)).

## Usage

``` r
pam_label_app(
  files = NULL,
  folder = NULL,
  annotations = NULL,
  out_dir = NULL,
  cfg = NULL,
  lang = NULL
)
```

## Arguments

- files:

  Optional recordings to load at the start (paths).

- folder:

  Optional folder whose recordings (wav, flac, mp3, ogg, m4a;
  sub-folders are not searched) are loaded at the start.

- annotations:

  Optional annotation file(s) or an annotation table to import at the
  start (see
  [`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)).

- out_dir:

  Project folder. If `NULL` it is `<project_root>/label_project` when
  `cfg` gives a project root; otherwise it is chosen in the app.

- cfg:

  Optional parsed configuration (see
  [`pam_config_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)).

- lang:

  Interface language code (default: from the system, falling back to
  English).

## Value

A Shiny app object; running it opens the app.

## Details

Recordings chosen with Browse are read in place. Recordings dropped into
the app are copied into `<out_dir>/_uploads`. Original recordings are
never changed. The project folder holds `annotations.csv` (the boxes)
and `session.yml` (the recordings and the display settings); give the
same `out_dir` next time to continue where you stopped. Marking a
recording as fully annotated lets it supply background (noise) clips and
tiles.

The spectrogram shows one stretch of the recording at a time (30 seconds
at first). Zoom and scroll in time and frequency with the buttons, the
two scroll bars, the mouse wheel (wheel: pan time, Ctrl+wheel: zoom
time, Alt+wheel: zoom frequency) or the *Zoom* mode, where you drag a
rectangle to zoom to it. In *Select* mode, click a box to select it
(Shift or Ctrl adds to the selection), drag inside it to move it and
drag its edges or corners to resize it; the editor applies filled-in
fields to all selected boxes. Undo and redo keep your last 100 changes.
Press the *Shortcuts* button to see the keyboard shortcuts. The strip
below the spectrogram shows the whole recording, with the boxes and the
part that is in view.

This is a standalone tool for building training data for a custom
BirdNET classifier. It is not a workflow stage and no workflow function
calls it. Use `pam_label_app()` or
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

[`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md),
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md),
[`pam_label_write()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_write.md),
[`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)

## Examples

``` r
if (interactive()) {
  pam_label_app(out_dir = file.path(tempdir(), "label_project"))
}
```
