# The fast index functions must give the numbers of soundecology / seewave.

skip_if_not_installed("soundecology")
skip_if_not_installed("seewave")
skip_if_not_installed("tuneR")

sr <- 24000
test_signal <- function(seconds = 12, seed = 5) {
  withr::with_seed(seed, {
    n <- sr * seconds
    tt <- seq_len(n) / sr
    round(2500 * sin(2 * pi * 3000 * tt) * (1 + sin(2 * pi * 0.3 * tt)) +
            600 * sin(2 * pi * 150 * tt) + stats::rnorm(n, 0, 500))
  })
}
quiet <- function(expr) {
  out <- NULL
  utils::capture.output(out <- suppressMessages(suppressWarnings(expr)))
  out
}

test_that("ACI, ADI, AEve, Bio and NDSI equal soundecology on the same signal", {
  x <- test_signal()
  w <- tuneR::Wave(left = x, samp.rate = sr, bit = 16)
  scores <- pam_adi_aeve(pam_band_scores(pam_spectrogram(x, sr / 10, db = TRUE)))
  spec512 <- pam_spectrogram(x, 512L)

  expect_equal(pam_aci(pam_spectrogram(x, 512L, "hamming"), sr, length(x)),
               quiet(soundecology::acoustic_complexity(w))$AciTotAll_left, tolerance = 1e-10)
  expect_equal(scores$adi, quiet(soundecology::acoustic_diversity(w))$adi_left, tolerance = 1e-10)
  expect_equal(scores$aeve, quiet(soundecology::acoustic_evenness(w))$aei_left, tolerance = 1e-10)
  expect_equal(pam_bio(20 * log10(spec512), sr, 2000, 11000),
               quiet(soundecology::bioacoustic_index(w, min_freq = 2000, max_freq = 11000))$left_area,
               tolerance = 1e-10)
  expect_equal(pam_ndsi(x, sr), quiet(soundecology::ndsi(w))$ndsi_left, tolerance = 1e-10)
})

test_that("M and H equal seewave on the same signal", {
  x <- test_signal()
  w <- tuneR::Wave(left = x, samp.rate = sr, bit = 16)
  fe <- pam_filter_envelope(x, sr, 0)
  mh <- pam_entropy_median(pam_spectrogram(x, 512L), fe$envelope, 16)
  # seewave pads the Hilbert transform to a power of two; the envelope differs in the last digits
  expect_equal(mh$M, seewave::M(w, f = sr), tolerance = 1e-3)
  expect_equal(mh$H, seewave::H(w, f = sr), tolerance = 1e-5)
})

test_that("the whole-window high-pass matches the STFT high-pass it replaces", {
  x <- test_signal()                                  # 288000 samples: a multiple of the 256 hop
  fast <- pam_filter_envelope(x, sr, 500, envelope = FALSE)$signal
  old <- as.numeric(seewave::ffilter(x, f = sr, from = 500, output = "matrix")) * 1024
  expect_length(fast, length(x))
  inner <- 4000:(length(x) - 4000)                    # ffilter's first and last frames are not fully overlapped
  expect_lt(sqrt(mean((fast[inner] - old[inner])^2)) / sqrt(mean(old[inner]^2)), 0.01)
  for (f in c(100, 300, 440)) expect_lt(max(abs(pam_highpass_gain(f * 1024 / sr, 500, sr))), 0.01)
  for (f in c(540, 1000, 6000)) expect_gt(min(pam_highpass_gain(f * 1024 / sr, 500, sr)), 0.99)
  expect_equal(pam_highpass_gain(480 * 1024 / sr, 500, sr), 0.5, tolerance = 0.1)

  w <- function(s) tuneR::Wave(left = s, samp.rate = sr, bit = 16)
  idx <- function(s) {
    sc <- pam_adi_aeve(pam_band_scores(pam_spectrogram(s, sr / 10, db = TRUE)))
    c(sc$adi, sc$aeve, pam_aci(pam_spectrogram(s, 512L, "hamming"), sr, length(s)))
  }
  expect_equal(idx(fast), idx(old), tolerance = 0.01)
})

test_that("filtering keeps amplitude and length, and 0 Hz means no filtering", {
  n <- sr * 2; tt <- seq_len(n) / sr
  x <- 1000 * sin(2 * pi * 1000 * tt) + 1000 * sin(2 * pi * 100 * tt)
  fe <- pam_filter_envelope(x, sr, 500)
  expect_length(fe$signal, n + 0L)
  expect_equal(max(abs(fe$signal[5000:(n - 5000)])), 1000, tolerance = 0.01)   # the 100 Hz tone is gone
  expect_equal(median(fe$envelope), 1000, tolerance = 0.01)
  expect_identical(pam_filter_envelope(x, sr, 0, envelope = FALSE)$signal, x)
  expect_identical(pam_filter_envelope(x, sr, NA, envelope = FALSE)$signal, x)
  # a Wave reports its rate as an integer; indexing arithmetic must not overflow
  expect_equal(pam_filter_envelope(x, as.integer(sr), 500)$signal, fe$signal)
})

test_that("indices return NA instead of failing on signals that are too short", {
  expect_true(is.na(pam_ndsi(numeric(100), sr)))
  expect_true(is.na(pam_aci(pam_spectrogram(test_signal(3), 512L, "hamming"), sr, 3 * sr)))
})

test_that("pam_soundscape_one fills all seven indices, H included", {
  skip_if_not_installed("av")
  f <- withr::local_tempfile(fileext = ".wav")
  tuneR::writeWave(tuneR::Wave(left = as.integer(test_signal(12)), samp.rate = sr, bit = 16), f)
  cfg <- list(paths = list(logs = withr::local_tempdir()),
              soundscape = list(window_mins = 1, sub_window_sec = 12, low_stop_hz = 500,
                                acoustic_indices = list(ACI = list(), ADI = list(), AEve = list(),
                                                        Bio = list(), H = list(), M = list(),
                                                        NDSI = list())))
  res <- pam_soundscape_one(f, cfg = cfg)
  idx <- as.data.frame(res)[, c("aci", "adi", "aeve", "bio", "h", "m", "ndsi")]
  expect_false(anyNA(idx))
  expect_true(all(idx$h > 0 & idx$h < 1))
  expect_true(idx$m > 0 && idx$m < 1)                 # a fraction of full scale
})
