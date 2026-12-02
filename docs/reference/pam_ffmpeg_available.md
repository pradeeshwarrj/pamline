# Is a working FFmpeg available?

A TRUE/FALSE version of
[`pam_check_ffmpeg()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_ffmpeg.md):
TRUE only when FFmpeg is found, runs, and can run the given filter
chain. Something named `ffmpeg` on the PATH is not enough, so this is
the test to use before calling the FFmpeg-based functions (filtering,
clips, spectrograms).

## Usage

``` r
pam_ffmpeg_available(
  ffmpeg = "ffmpeg",
  filter = pam_highpass_filter_string(250, 8)
)
```

## Arguments

- ffmpeg:

  Executable name or full path.

- filter:

  Filter string to test; defaults to the 250 Hz, order-8 high-pass that
  Stage 2 uses. `NULL` only checks that FFmpeg runs.

## Value

`TRUE` or `FALSE`.

## Examples

``` r
pam_ffmpeg_available()
#> Error in pam_ffmpeg_available(): could not find function "pam_ffmpeg_available"
```
