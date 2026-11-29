# Batch Process Audio Files for Soundscape Indices

Batch Process Audio Files for Soundscape Indices

## Usage

``` r
pam_soundscape_batch(file_list, cfg, test_n = NULL)
```

## Arguments

- file_list:

  Character vector. File paths to audio files (WAV or FLAC).

- cfg:

  List. Parsed configuration structure.

- test_n:

  Integer. Optional. Process only this many files (for tests).

## Value

A `data.table` containing raw soundscape index values.

## Details

Two engines compute the same indices (`soundscape$engine`):

- `"r"` (default):

  [`pam_soundscape_one`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_one.md)
  in R, in `soundscape$workers` parallel R processes.

- `"maad"`:

  A Python script using scikit-maad, run in pamline's soundscape
  environment (create it once with `pam_birdnet_setup("soundscape")`),
  with `soundscape$workers` worker processes. It gives the R engine's
  numbers (within rounding) and is faster on long recordings.

Progress is saved after every `soundscape$batch_size` files (default
50), so an interrupted run resumes where it stopped.
