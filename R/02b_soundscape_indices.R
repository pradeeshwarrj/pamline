# Faster building blocks for the soundscape indices (Stage 2b).
#
# Profiling one 60 s window showed that the time goes into three places:
# the STFT high-pass of seewave::ffilter(), the Hilbert envelope inside
# seewave::M(), and 60 separate oce::pwelch() calls inside soundecology::ndsi().
# The functions below do the same work with a few whole-window FFTs.

#' Amplitude gain of the old STFT high-pass, as a function of frequency (internal)
#'
#' `seewave::ffilter(from = ...)` zeroes the bins below `from` of a 1024-point
#' Hanning STFT. For a steady sound that acts like a filter whose edge is smeared
#' over about four bins (about 90 Hz at 24 kHz) by the window. This returns that
#' response, so one whole-window FFT can reproduce it (the STFT version needs
#' about 11,000 small FFTs per minute of audio).
#'
#' @param u Frequencies in STFT bins (`Hz * wl / sr`).
#' @param from Cut-off in Hz.
#' @param sr Sampling rate in Hz.
#' @param wl STFT window length of the reference filter.
#' @return Gain between 0 and 1 for each `u`.
#' @keywords internal
#' @noRd
pam_highpass_gain <- function(u, from, sr, wl = 1024L) {
  sr <- as.numeric(sr)
  win <- seewave::ftwindow(wl, "hanning")
  zoom <- 32L                                       # kernel resolution: 1/32 bin
  kern <- Mod(stats::fft(c(win, numeric(wl * (zoom - 1L)))))^2
  stopped <- seq.int(-(ceiling(wl * from / sr) - 2L), ceiling(wl * from / sr) - 2L)
  grid <- seq(0, ceiling(wl * from / sr) + 4L, by = 1 / zoom)
  lost <- Reduce(`+`, lapply(stopped, function(k) kern[round(abs(grid - k) * zoom) + 1L]))
  gain <- pmax(0, 1 - lost / (wl * sum(win^2)))
  stats::approx(grid, gain, xout = u, yleft = 0, yright = 1)$y
}

#' High-pass filter a signal and get its amplitude envelope (internal)
#'
#' One forward FFT serves both results: the filtered signal (inverse FFT of the
#' spectrum times `pam_highpass_gain()`) and its Hilbert envelope (inverse FFT of
#' the one-sided spectrum). Replaces `seewave::ffilter()` followed by
#' `seewave::env()`, and unlike `ffilter()` keeps the signal's amplitude and length.
#'
#' @param x Numeric signal.
#' @param sr Sampling rate in Hz.
#' @param low_stop_hz Frequencies below this are removed. 0 or NA: no filtering.
#' @param envelope If FALSE, skip the envelope.
#' @return A list: `signal` (filtered, same length as `x`) and `envelope`
#'   (`NULL` when `envelope = FALSE`).
#' @keywords internal
#' @noRd
pam_filter_envelope <- function(x, sr, low_stop_hz = 0, envelope = TRUE) {
  n <- length(x)
  sr <- as.numeric(sr)                              # an integer rate would overflow in `index * sr`
  filt <- !is.na(low_stop_hz) && low_stop_hz > 0
  if (!filt && !envelope) return(list(signal = x, envelope = NULL))
  spec <- stats::fft(x)
  if (filt) {
    k <- seq_len(n) - 1L
    freq <- pmin(k, n - k) * sr / n                 # the negative half mirrors the positive one
    low <- freq < low_stop_hz + 5 * sr / 1024
    gain <- rep(1, n)
    gain[low] <- pam_highpass_gain(freq[low] * 1024 / sr, low_stop_hz, sr)
    spec <- spec * gain
  }
  signal <- if (filt) Re(stats::fft(spec, inverse = TRUE)) / n else x
  env <- NULL
  if (envelope) {
    h <- numeric(n)                                 # weights of the one-sided (analytic) spectrum
    if (n %% 2L == 0L) {
      h[c(1L, n / 2L + 1L)] <- 1
      h[2L:(n / 2L)] <- 2
    } else {
      h[1L] <- 1
      h[2L:((n + 1L) / 2L)] <- 2
    }
    env <- Mod(stats::fft(spec * h, inverse = TRUE)) / n
  }
  list(signal = signal, envelope = env)
}

#' Acoustic entropy H and median amplitude envelope M (internal)
#'
#' `M` is the median of the envelope scaled by the bit depth (as `seewave::M()`).
#' `H` is spectral entropy of the mean spectrum times temporal entropy of the
#' envelope (as `seewave::H()`).
#'
#' @param spec Linear Hanning-512 spectrogram from `pam_spectrogram()`.
#' @param env Amplitude envelope from `pam_filter_envelope()`.
#' @param bit Bit depth of the recording.
#' @return A list: `M` and `H`.
#' @keywords internal
#' @noRd
pam_entropy_median <- function(spec, env, bit) {
  mean_spec <- rowMeans(spec)
  mean_spec <- mean_spec / max(mean_spec)
  mean_spec[mean_spec == 0] <- 1e-06
  list(M = stats::median(env) * 2^(1 - bit),
       H = seewave::sh(mean_spec) * seewave::th(env))
}

#' Normalized Difference Soundscape Index of a mono signal (internal)
#'
#' Same result as `soundecology::ndsi()` (left channel): one Welch spectrum per
#' second (Hamming window, 50% overlap, linear detrend), averaged over the
#' signal, then trapezoid areas of the anthrophony and biophony bands. All
#' segments are transformed together with one `mvfft()` instead of one
#' `oce::pwelch()` call per second.
#'
#' @param x Numeric signal.
#' @param sr Sampling rate in Hz.
#' @param anthro,bio Band limits in Hz, `c(min, max)`.
#' @param fft_w Window length of the Welch spectra (soundecology default 1024).
#' @return The index, or NA when the signal is too short or the bands are invalid.
#' @keywords internal
#' @noRd
pam_ndsi <- function(x, sr, anthro = c(1000, 2000), bio = c(2000, 11000), fft_w = 1024) {
  n_sec <- floor(length(x) / sr)
  # shortcut: soundecology shrinks the window for very short seconds; not needed at >= 2 kHz
  if (n_sec < 1L || sr < 2 * fft_w) return(NA_real_)
  if (bio[2] > sr / 2 || anthro[2] > bio[1] || anthro[2] < anthro[1] || bio[2] < bio[1]) {
    return(NA_real_)
  }

  win <- 0.54 - 0.46 * cos(2 * pi * (0:(fft_w - 1)) / (fft_w - 1))   # oce "hamming", unnormalized
  step <- floor(fft_w - floor(fft_w / 2) + 1)                         # oce::pwelch step (513 for 1024)
  starts <- seq.int(1L, sr - fft_w + 1L, by = step)
  offsets <- (seq_len(n_sec) - 1L) * sr
  idx <- outer(seq_len(fft_w), as.vector(outer(starts - 1L, offsets, "+")), "+")
  seg <- matrix(x[idx], nrow = fft_w) * win

  t <- seq_len(fft_w) - (fft_w + 1) / 2                               # linear detrend, as spec.pgram
  seg <- seg - rep(colMeans(seg), each = fft_w) -
    outer(t, colSums(seg * t) / (fft_w * (fft_w^2 - 1) / 12))
  power <- Mod(stats::mvfft(seg))[2:(fft_w / 2 + 1), , drop = FALSE]^2 / (fft_w * sr)
  spec <- rowMeans(power) / mean(win^2)

  rows <- length(spec)
  per_hz <- rows / (sr / 2)
  trapz <- function(y) if (length(y) < 2L) 0 else sum(y) - (y[1L] + y[length(y)]) / 2
  hz_interval <- anthro[2] - anthro[1]
  n_bio <- round((bio[2] - bio[1]) / hz_interval)
  anthro_row <- round(anthro * per_hz)
  anthro_bin <- trapz(spec[anthro_row[1]:anthro_row[2]])
  step_rows <- per_hz * ((bio[2] - bio[1]) / n_bio)
  lo <- round(bio[1] * per_hz)
  hi <- lo + step_rows
  bio_bins <- numeric(n_bio)
  for (i in seq_len(n_bio)) {
    hi <- min(hi, rows)
    bio_bins[i] <- trapz(spec[lo:hi])
    lo <- lo + step_rows
    hi <- hi + step_rows
  }
  bins <- c(anthro_bin, bio_bins)
  bins <- bins / sqrt(sum(bins^2))
  (sum(bins[-1L]) - bins[1L]) / (sum(bins[-1L]) + bins[1L])
}

#' Amplitude spectrogram without overlap (internal)
#'
#' Same numbers as `seewave::spectro(..., ovlp = 0)$amp` (amplitude divided by
#' its overall maximum, optionally in dB), but all frames are transformed with
#' one `mvfft()` instead of one `fft()` call per frame.
#'
#' @param x Numeric signal.
#' @param wl Window length (even).
#' @param wn Window name for `seewave::ftwindow()`.
#' @param db If TRUE, return 20 * log10 of the normalized amplitude ("max0" dB).
#' @return Matrix with `wl / 2` rows (frequency) and one column per frame.
#' @keywords internal
#' @noRd
pam_spectrogram <- function(x, wl, wn = "hanning", db = FALSE) {
  starts <- seq.int(1L, length(x) + 1L - wl, by = wl)
  idx <- outer(seq_len(wl), starts - 1L, "+")
  z <- 2 * Mod(stats::mvfft(matrix(x[idx], nrow = wl) * seewave::ftwindow(wl, wn)))[
    seq_len(wl %/% 2L), , drop = FALSE] / wl
  z <- z / max(z)
  if (db) 20 * log10(z) else z
}

#' Acoustic Complexity Index (internal)
#'
#' Same result as `soundecology::acoustic_complexity()` (left channel, total):
#' for every frequency row and every `j` seconds, the summed absolute change of
#' amplitude between neighbouring frames divided by the summed amplitude.
#'
#' @param spec Linear amplitude spectrogram (Hamming, 512) from `pam_spectrogram()`.
#' @param sr Sampling rate in Hz.
#' @param n Number of samples of the signal.
#' @param j Cluster length in seconds.
#' @return The index, or NA when the signal is shorter than `j` seconds.
#' @keywords internal
#' @noRd
pam_aci <- function(spec, sr, n, j = 5) {
  duration <- n / sr
  freq_khz <- (seq_len(nrow(spec)) - 1L) * sr / (2 * nrow(spec)) / 1000
  rows <- which.min(abs(freq_khz - 0)):which.min(abs(freq_khz - sr / 2 / 1000))
  spec <- spec[rows, , drop = FALSE]
  no_j <- floor(duration / j)
  per_j <- floor(j / (duration / ncol(spec)))
  if (no_j < 1L || per_j < 2L || no_j * per_j > ncol(spec)) return(NA_real_)
  change <- abs(spec[, -1L, drop = FALSE] - spec[, -ncol(spec), drop = FALSE])
  total <- 0
  for (k in seq_len(no_j)) {
    first <- k * per_j - per_j + 1L
    last <- k * per_j
    total <- total + sum(rowSums(change[, first:(last - 1L), drop = FALSE]) /
                           rowSums(spec[, first:last, drop = FALSE]))
  }
  total
}

#' Share of cells above the dB threshold in each frequency band (internal)
#'
#' @param specdb Spectrogram in dB (`pam_spectrogram(db = TRUE)` with 10 Hz rows).
#' @param max_freq,db_threshold,freq_step As in `soundecology::acoustic_diversity()`.
#' @return Numeric vector, one score per band.
#' @keywords internal
#' @noRd
pam_band_scores <- function(specdb, max_freq = 10000, db_threshold = -50, freq_step = 1000) {
  freq_per_row <- 10
  freq <- seq(0, max_freq - freq_step, by = freq_step)
  vapply(freq, function(f) {
    sub <- specdb[round(f / freq_per_row):round((f + freq_step) / freq_per_row), ]
    length(sub[sub > db_threshold]) / length(sub)
  }, numeric(1))
}

#' Acoustic Diversity Index (Shannon) and Acoustic Evenness Index (Gini) (internal)
#'
#' Same results as `soundecology::acoustic_diversity()` and
#' `soundecology::acoustic_evenness()` (left channel), both rounded to 6 decimals.
#'
#' @param scores Output of `pam_band_scores()`.
#' @return A list: `adi` and `aeve`.
#' @keywords internal
#' @noRd
pam_adi_aeve <- function(scores) {
  p <- scores / sum(scores)
  n <- length(scores)
  x <- sort(scores)
  list(adi = round(-sum(p * log(p), na.rm = TRUE), 6),
       aeve = round((2 * sum(x * seq_len(n)) / sum(x) - (n + 1L)) / n, 6))
}

#' Bioacoustic Index (internal)
#'
#' Same result as `soundecology::bioacoustic_index()` (left channel): area under
#' the mean spectrum (in dB, above its minimum) between two frequencies.
#'
#' @param specdb Spectrogram in dB from `pam_spectrogram(db = TRUE)` (Hanning, 512).
#' @param sr Sampling rate in Hz.
#' @param min_freq,max_freq Band limits in Hz.
#' @return The index.
#' @keywords internal
#' @noRd
pam_bio <- function(specdb, sr, min_freq = 2000, max_freq = 8000) {
  mean_db <- 10 * log10(rowMeans(10^(specdb / 10)))
  rows_width <- length(mean_db) / (sr / 2)
  seg <- mean_db[(min_freq * rows_width):(max_freq * rows_width)]
  sum((seg - min(seg)) * rows_width)
}
