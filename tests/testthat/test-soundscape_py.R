# The scikit-maad (Python) soundscape engine: settings, arguments, batch runner,
# engine switch, and (when the soundscape environment exists) the real script.

arg_after <- function(args, flag) args[match(flag, args) + 1L]

test_that("settings come from the soundscape section, with per-index overrides", {
  p <- pam_soundscape_params(list(soundscape = list(
    window_mins = 10, low_stop_hz = 400, sub_window_sec = 30,
    acoustic_indices = list(ACI = NULL, Bio = list(flim = c(1500, 9000)),
                            NDSI = list(anthro_range = c(500, 1500), bio_range = c(1500, 9500))))))
  expect_equal(p$win_sec, 600)
  expect_equal(p$low_stop_hz, 400)
  expect_equal(p$sub_win_sec, 30)
  expect_equal(p$indices, c("ACI", "Bio", "NDSI"))
  expect_equal(p$bio_flim, c(1500, 9000))
  expect_equal(p$anthro, c(500, 1500))
  expect_equal(p$bio, c(1500, 9500))

  d <- pam_soundscape_params(list())
  expect_equal(d$indices, pam_soundscape_index_names())
  expect_equal(d$win_sec, 600)
  expect_equal(d$low_stop_hz, 500)
})

test_that("the config keeps exactly the indices the user lists, also those without settings", {
  dir <- withr::local_tempdir()
  f <- file.path(dir, "config.yml")
  writeLines(c("paths:", "  project_root: \".\"", "soundscape:", "  acoustic_indices:",
               "    ACI:", "    ADI:", "      fmax: 24000", "    AEve:", "    M:"), f)
  cfg <- pam_config_read(f)
  expect_equal(names(cfg$soundscape$acoustic_indices), c("ACI", "ADI", "AEve", "M"))
  expect_equal(pam_soundscape_params(cfg)$indices, c("ACI", "ADI", "AEve", "M"))
  expect_equal(cfg$soundscape$window_mins, 10)               # other soundscape defaults still apply
})

test_that("script arguments carry the settings", {
  p <- pam_soundscape_params(list(soundscape = list(window_mins = 10,
    acoustic_indices = list(ACI = NULL, Foo = NULL, NDSI = NULL))))
  a <- pam_soundscape_py_args(p, "f.txt", "o.csv", "s.csv", n_workers = 6L, script = "x.py")
  expect_equal(a[1], "x.py")
  expect_equal(arg_after(a, "--files"), "f.txt")
  expect_equal(arg_after(a, "--window-sec"), "600")
  expect_equal(arg_after(a, "--low-stop-hz"), "500")
  expect_equal(arg_after(a, "--indices"), "ACI,NDSI")        # unknown names are left out
  expect_equal(arg_after(a, "--anthro"), "1000,2000")
  expect_equal(arg_after(a, "--n-workers"), "6")
  p$win_sec <- NA_real_
  expect_equal(arg_after(pam_soundscape_py_args(p, "f", "o", "s", script = "x.py"), "--window-sec"), "0")
  expect_equal(pam_soundscape_py_args(p, script = "x.py", check = TRUE), c("x.py", "--check"))
})

test_that("a missing environment gives a clear message, not an error", {
  chk <- pam_soundscape_py_check(file.path(tempdir(), "no", "python.exe"))
  expect_false(chk$ok)
  expect_match(chk$message, "pam_birdnet_setup\\('soundscape'\\)")
})

test_that("the batch runner maps rows and failures back to the files", {
  fake_runner <- function(out_lines, status_lines, exit = 0L) {
    function(bin, args, log_file, live = FALSE) {
      writeLines(out_lines, arg_after(args, "--out"))
      writeLines(status_lines, arg_after(args, "--status"))
      writeLines("PAMSOUNDSCAPE files=2 ok=1", log_file)
      exit
    }
  }
  out <- c("input,file_id,window_index,window_start_sec,window_end_sec,aci,ndsi",
           "/x/a.wav,a,1,0.0,600.0,1.5,0.9", "/x/a.wav,a,2,600.0,900.0,1.4,")
  st <- c("input,ok,message", "/x/a.wav,True,", "/x/b.wav,False,LibsndfileError: cannot open")
  p <- pam_soundscape_params(list())
  local_mocked_bindings(pam_run_command = fake_runner(out, st))
  res <- pam_soundscape_run_batch_py(c("/x/a.wav", "/x/b.wav"), p, "python", script = "x.py")
  expect_length(res, 2L)
  expect_s3_class(res[[1]], "data.table")
  expect_equal(names(res[[1]]), c("file_id", "window_index", "window_start_sec", "window_end_sec", "aci", "ndsi"))
  expect_equal(res[[1]]$window_index, 1:2)
  expect_true(is.na(res[[1]]$ndsi[2]))
  expect_match(res[[2]]$error, "cannot open")
})

test_that("a failing Python process leaves every file of the batch pending", {
  local_mocked_bindings(pam_run_command = function(bin, args, log_file, live = FALSE) {
    writeLines("Traceback: ImportError: No module named maad", log_file)
    2L
  })
  res <- pam_soundscape_run_batch_py(c("/x/a.wav", "/x/b.wav"), pam_soundscape_params(list()),
                                     "python", script = "x.py")
  expect_true(all(vapply(res, function(r) grepl("No module named maad", r$error), logical(1))))
})

maad_cfg <- function(tmp, engine = "maad") {
  list(paths = list(soundscape = tmp, logs = file.path(tmp, "logs")),
       soundscape = list(workers = 3, engine = engine, batch_size = 1, run_id = "r1"))
}

test_that("engine maad runs the Python batches and keeps the checkpoint", {
  tmp <- withr::local_tempdir()
  seen <- list()
  local_mocked_bindings(
    pam_soundscape_py_check = function(python, script = NULL) list(ok = TRUE, versions = "scikit-maad=1.5.2", message = ""),
    pam_soundscape_run_batch_py = function(files, p, python, script = NULL, n_workers = 1L) {
      seen[[length(seen) + 1L]] <<- list(files = files, n_workers = n_workers)
      lapply(files, function(f) data.table::data.table(
        file_id = tools::file_path_sans_ext(basename(f)), window_index = 1L,
        window_start_sec = 0, window_end_sec = 600, aci = 2))
    })
  res <- suppressMessages(pam_soundscape_batch(c("/x/a.flac", "/x/b.flac"), maad_cfg(tmp)))
  expect_equal(sort(res$file_id), c("a", "b"))
  expect_length(seen, 2L)                                   # batch_size = 1
  expect_equal(seen[[1]]$n_workers, 2L)                     # never more workers than files
  expect_equal(readLines(file.path(tmp, "r1", "done.txt")), c("a.flac", "b.flac"))
})

test_that("engine maad stops early with the reason when Python is not ready", {
  tmp <- withr::local_tempdir()
  local_mocked_bindings(pam_soundscape_py_check = function(python, script = NULL) {
    list(ok = FALSE, versions = NA_character_, message = "Python environment not found")
  })
  expect_error(suppressMessages(pam_soundscape_batch("/x/a.flac", maad_cfg(tmp))),
               "Python environment not found")
})

test_that("an unknown engine is rejected by the batch and by the config check", {
  tmp <- withr::local_tempdir()
  expect_error(suppressMessages(pam_soundscape_batch("/x/a.flac", maad_cfg(tmp, "matlab"))), "engine")
  expect_error(pam_config_validate(list(soundscape = list(engine = "matlab"))), "soundscape\\$engine")
  expect_silent(pam_config_validate(list(soundscape = list(engine = "maad"))))
})

# a WAV of `seconds` seconds of noise at 24 kHz
write_noise_wav <- function(seconds, dir) {
  skip_if_not_installed("tuneR")
  n <- 24000 * seconds
  f <- file.path(dir, sprintf("G0001_20260101_%06d.wav", seconds))
  tuneR::writeWave(tuneR::Wave(left = as.integer(withr::with_seed(3, round(stats::rnorm(n, 0, 3000)))),
                               samp.rate = 24000, bit = 16), f)
  f
}

test_that("a last window shorter than 5 s is dropped, a short file keeps its only window", {
  dir <- withr::local_tempdir()
  cfg <- list(paths = list(logs = withr::local_tempdir()),
              soundscape = list(window_sec = 10, sub_window_sec = 10, low_stop_hz = 0,
                                acoustic_indices = list(ADI = list())))
  ends <- function(seconds) pam_soundscape_one(write_noise_wav(seconds, dir), cfg = cfg)$window_end_sec
  expect_equal(ends(22), c(10, 20))          # 2 s left over: dropped
  expect_equal(ends(26), c(10, 20, 26))      # 6 s left over: kept
  expect_equal(ends(3), 3)                   # the whole file is shorter than 5 s: kept
})

test_that("the Python engine drops short last windows and rejects a corrupt header", {
  py <- Sys.getenv("PAMLINE_SOUNDSCAPE_PYTHON",
                   pam_birdnet_python_path(pam_birdnet_env_dir("soundscape")))
  skip_if_not(file.exists(py), "soundscape Python environment not installed")
  skip_if_not(pam_soundscape_py_check(py)$ok, "soundscape Python environment incomplete")
  dir <- withr::local_tempdir()
  p <- pam_soundscape_params(list(soundscape = list(window_sec = 10, sub_window_sec = 10,
                                                    low_stop_hz = 0,
                                                    acoustic_indices = list(ADI = list()))))
  good <- write_noise_wav(22, dir)

  # a FLAC whose header claims 2^36 - 1 samples (as the broken file in the pilot data)
  skip_if_not_installed("av")
  flac <- file.path(dir, "G0001_20260101_corrupt.flac")
  av::av_audio_convert(good, flac, verbose = FALSE)
  bytes <- readBin(flac, "raw", file.size(flac))
  expect_equal(rawToChar(bytes[1:4]), "fLaC")
  bytes[22] <- as.raw(bitwOr(as.integer(bytes[22]), 0x0F))   # low 36 bits of the 64-bit field
  bytes[23:26] <- as.raw(0xFF)
  writeBin(bytes, flac)

  res <- pam_soundscape_run_batch_py(c(good, flac), p, py)
  expect_equal(res[[1]]$window_end_sec, c(10, 20))
  expect_match(res[[2]]$error, "implausible length")
})

test_that("the Python engine gives the R engine's numbers on real audio", {
  py <- Sys.getenv("PAMLINE_SOUNDSCAPE_PYTHON",
                   pam_birdnet_python_path(pam_birdnet_env_dir("soundscape")))
  skip_if_not(file.exists(py), "soundscape Python environment not installed")
  skip_if_not(pam_soundscape_py_check(py)$ok, "soundscape Python environment incomplete")
  skip_if_not_installed("tuneR")

  sr <- 48000
  n <- sr * 70
  tt <- seq_len(n) / sr
  x <- withr::with_seed(9, round(2500 * sin(2 * pi * 3000 * tt) * (1 + sin(2 * pi * 0.3 * tt)) +
                                   800 * sin(2 * pi * 15000 * tt) + 600 * sin(2 * pi * 150 * tt) +
                                   stats::rnorm(n, 0, 400)))
  f <- file.path(withr::local_tempdir(), "G0001_20260101_060000.wav")
  tuneR::writeWave(tuneR::Wave(left = as.integer(x), samp.rate = sr, bit = 16), f)
  cfg <- list(paths = list(logs = withr::local_tempdir()),
              soundscape = list(window_mins = 0.5, sub_window_sec = 15, low_stop_hz = 500))

  r <- pam_soundscape_one(f, cfg = cfg)
  py_res <- pam_soundscape_run_batch_py(f, pam_soundscape_params(cfg), py)[[1]]
  expect_s3_class(py_res, "data.table")
  expect_equal(py_res$window_end_sec, r$window_end_sec)
  for (k in c("aci", "adi", "aeve", "bio", "h", "m", "ndsi")) {
    expect_equal(py_res[[k]], r[[k]], tolerance = 1e-8, info = k)
  }
})
