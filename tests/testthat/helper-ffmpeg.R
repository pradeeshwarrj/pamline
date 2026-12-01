# Skip a test unless a working FFmpeg is available. Something named "ffmpeg" on
# the PATH is not enough: it must run and accept the Stage 2 filter chain.
skip_if_no_ffmpeg <- function() {
  testthat::skip_if_not(pam_ffmpeg_available(), "no working FFmpeg")
}
