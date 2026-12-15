#' Duration of an audio file in seconds (internal)
#'
#' WAV files are read from the header, other formats (flac, mp3, ogg, m4a)
#' through av. The label tools use this instead of the scanner's helpers, so
#' they work for every format BirdNET training accepts.
#'
#' @param path Audio file.
#' @return Duration in seconds, `NA` (with attribute `reason`) if the file
#'   cannot be read.
#' @keywords internal
#' @noRd
pam_label_audio_duration <- function(path) {
  fail <- function(msg) structure(NA_real_, reason = msg)
  if (!file.exists(path)) return(fail("file not found"))
  tryCatch({
    if (grepl("\\.wav$", path, ignore.case = TRUE)) {
      h <- tuneR::readWave(path, header = TRUE)
      as.numeric(h$samples) / h$sample.rate
    } else {
      d <- av::av_media_info(path)$duration
      if (is.null(d) || !is.finite(d)) fail("duration unknown") else as.numeric(d)
    }
  }, error = function(e) fail(conditionMessage(e)))
}

#' Resample a sample matrix with av (internal)
#'
#' Writes the exact segment to a temporary wav file and lets av resample it.
#'
#' @param x Integer-valued matrix, one column per channel.
#' @param rate Sample rate of `x`.
#' @param new_rate Target sample rate.
#' @return A list with `x` (matrix) and `rate`.
#' @keywords internal
#' @noRd
pam_label_resample <- function(x, rate, new_rate) {
  tmp <- tempfile(fileext = ".wav")
  out <- tempfile(fileext = ".wav")
  on.exit(unlink(c(tmp, out)), add = TRUE)
  pam_label_write_wav(x, rate, tmp)
  suppressMessages(av::av_audio_convert(tmp, out, format = "wav", channels = ncol(x),
                                        sample_rate = new_rate, verbose = FALSE))
  w <- tuneR::readWave(out)
  y <- if (w@stereo) cbind(w@left, w@right) else matrix(w@left, ncol = 1L)
  list(x = y, rate = new_rate)
}

#' Write a 16-bit wav file from a sample matrix (internal)
#' @keywords internal
#' @noRd
pam_label_write_wav <- function(x, rate, path) {
  x <- round(pmax(pmin(x, 32767), -32768))
  if (ncol(x) >= 2L) {
    w <- tuneR::Wave(left = x[, 1L], right = x[, 2L], samp.rate = rate, bit = 16)
  } else {
    w <- tuneR::Wave(left = x[, 1L], samp.rate = rate, bit = 16)
  }
  tuneR::writeWave(w, path)
  invisible(path)
}

#' Read an exact segment of an audio file (internal)
#'
#' Reads `[start_s, end_s]` of a wav, flac, mp3, ogg or m4a file and returns
#' exactly `round((end_s - start_s) * rate)` samples: a segment that runs past
#' the end of the file is padded with silence. WAV is read sample-exactly.
#' Other formats are decoded with av from a little before `start_s` and
#' trimmed afterwards, because seeking in compressed audio is only accurate to
#' tens of milliseconds, so the cut position of those is approximate.
#'
#' @param path Audio file.
#' @param start_s,end_s Segment in seconds.
#' @param mono If TRUE, channels are averaged.
#' @param sample_rate Target sample rate, or NULL to keep the native one.
#' @return A list: `x` (integer-valued matrix, 16-bit scale) and `rate`.
#' @keywords internal
#' @noRd
pam_label_read_segment <- function(path, start_s, end_s, mono = TRUE, sample_rate = NULL) {
  is_wav <- grepl("\\.wav$", path, ignore.case = TRUE)
  if (is_wav) {
    h <- tuneR::readWave(path, header = TRUE)
    rate <- h$sample.rate
    n <- as.integer(round((end_s - start_s) * rate))
    s0 <- as.integer(round(start_s * rate)) + 1L
    s1 <- min(s0 + n - 1L, as.integer(h$samples))
    if (s0 > s1) {
      x <- matrix(0, nrow = 0L, ncol = h$channels)
    } else {
      w <- tuneR::readWave(path, from = s0, to = s1, units = "samples")
      x <- if (w@stereo) cbind(w@left, w@right) else matrix(w@left, ncol = 1L)
      if (w@bit == 8) x <- (x - 128) * 256
      if (w@bit == 24) x <- x / 256
      if (w@bit == 32) x <- if (isTRUE(w@pcm)) x / 65536 else x * 32767
      if (w@bit == 64) x <- x * 32767
    }
  } else {
    margin <- 0.5
    st <- max(0, start_s - margin)
    b <- suppressMessages(av::read_audio_bin(path, start_time = st, end_time = end_s + margin))
    rate <- attr(b, "sample_rate")
    ch <- attr(b, "channels")
    all <- matrix(as.integer(b), ncol = ch, byrow = TRUE)
    n <- as.integer(round((end_s - start_s) * rate))
    s0 <- as.integer(round((start_s - st) * rate)) + 1L
    s1 <- min(s0 + n - 1L, nrow(all))
    x <- if (s0 > s1) matrix(0, nrow = 0L, ncol = ch) else all[s0:s1, , drop = FALSE]
  }
  if (nrow(x) < n) x <- rbind(x, matrix(0, nrow = n - nrow(x), ncol = ncol(x)))
  if (mono && ncol(x) > 1L) x <- matrix(rowMeans(x), ncol = 1L)
  if (ncol(x) > 2L) x <- x[, 1:2, drop = FALSE]
  if (!is.null(sample_rate) && !identical(as.numeric(sample_rate), as.numeric(rate))) {
    r <- pam_label_resample(x, rate, sample_rate)
    n2 <- as.integer(round((end_s - start_s) * sample_rate))
    x <- r$x
    if (nrow(x) > n2) x <- x[seq_len(n2), , drop = FALSE]
    if (nrow(x) < n2) x <- rbind(x, matrix(0, nrow = n2 - nrow(x), ncol = ncol(x)))
    rate <- sample_rate
  }
  list(x = x, rate = rate)
}

#' Write a segment as 16-bit wav or flac (internal)
#' @keywords internal
#' @noRd
pam_label_write_segment <- function(seg, path, format = c("wav", "flac")) {
  format <- match.arg(format)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  if (format == "wav") {
    pam_label_write_wav(seg$x, seg$rate, path)
  } else {
    tmp <- tempfile(fileext = ".wav")
    on.exit(unlink(tmp), add = TRUE)
    pam_label_write_wav(seg$x, seg$rate, tmp)
    suppressMessages(av::av_audio_convert(tmp, path, format = "flac", verbose = FALSE))
  }
  invisible(path)
}
