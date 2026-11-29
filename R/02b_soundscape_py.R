# Stage 2b with the scikit-maad engine (soundscape$engine: "maad"): the indices
# are computed by inst/python/pam_soundscape_indices.py in pamline's
# "soundscape" Python environment (pam_birdnet_setup("soundscape")).

#' Index names both soundscape engines know (internal)
#' @keywords internal
#' @noRd
pam_soundscape_index_names <- function() c("ACI", "ADI", "AEve", "Bio", "H", "M", "NDSI")

#' Soundscape settings shared by the R and the Python engine (internal)
#'
#' One place that turns the `soundscape` section of the config into numbers, so
#' both engines read the config the same way.
#'
#' @param cfg A `pam_config` object (or a list with a `soundscape` section).
#' @param low_stop_hz,window_sec Optional overrides.
#' @return A list: `low_stop_hz`, `win_sec`, `sub_win_sec`, `idx_settings`
#'   (the configured indices), `indices` (their names), `anthro`, `bio` (NDSI
#'   bands) and `bio_flim` (Bioacoustic Index band), in Hz or seconds.
#' @keywords internal
#' @noRd
pam_soundscape_params <- function(cfg, low_stop_hz = NULL, window_sec = NULL) {
  sc_cfg <- pam_or(cfg$soundscape, cfg$settings$soundscape)
  anthro_range <- pam_or(sc_cfg$anthro_range, c(1000, 2000))
  bio_range <- pam_or(sc_cfg$bio_range, c(2000, 11000))
  idx_settings <- pam_or(sc_cfg$acoustic_indices,
                         stats::setNames(rep(list(list()), 7L), pam_soundscape_index_names()))
  ndsi <- idx_settings$NDSI
  list(
    low_stop_hz = to_scalar_num(pam_or(low_stop_hz, pam_or(sc_cfg$low_stop_hz, 500))),
    win_sec = to_scalar_num(pam_or(window_sec, pam_or(
      if (!is.null(sc_cfg$window_mins)) sc_cfg$window_mins * 60 else NULL,
      pam_or(sc_cfg$window_sec, 600)))),
    sub_win_sec = to_scalar_num(pam_or(sc_cfg$sub_window_sec, 60)),
    idx_settings = idx_settings,
    indices = names(idx_settings),
    anthro = unlist(pam_or(ndsi$anthro_range, pam_or(ndsi$flim_antroPh, anthro_range))),
    bio = unlist(pam_or(ndsi$bio_range, pam_or(ndsi$flim_bioPh, bio_range))),
    bio_flim = unlist(pam_or(idx_settings$Bio$flim, bio_range))
  )
}

#' Path of the soundscape Python script shipped with pamline (internal)
#' @keywords internal
#' @noRd
pam_soundscape_py_script <- function() {
  system.file("python", "pam_soundscape_indices.py", package = "pamline")
}

#' Python executable of the soundscape environment (internal)
#'
#' @param cfg A `pam_config` object; `soundscape$python_env` overrides the
#'   default folder (relative paths are resolved against `paths$project_root`).
#' @return Path to python(.exe); may not exist.
#' @keywords internal
#' @noRd
pam_soundscape_python <- function(cfg) {
  env <- cfg$soundscape$python_env
  dir <- if (is.null(env)) pam_birdnet_env_dir("soundscape") else pam_resolve_path(env, cfg$paths$project_root)
  pam_birdnet_python_path(dir)
}

#' Arguments for the soundscape Python script (internal)
#'
#' Pure function (no I/O).
#'
#' @param p Settings from `pam_soundscape_params()`.
#' @param files_file,out_file,status_file Batch file list and output files.
#' @param n_workers Worker processes inside the Python process.
#' @param script Script path (first element of the result).
#' @param check If TRUE, build the version-check call instead.
#' @return Character vector of arguments.
#' @keywords internal
#' @noRd
pam_soundscape_py_args <- function(p, files_file = NULL, out_file = NULL, status_file = NULL,
                                   n_workers = 1L, script = pam_soundscape_py_script(),
                                   check = FALSE) {
  if (check) return(c(script, "--check"))
  zero_if_na <- function(x) if (is.na(x)) 0 else x
  pair <- function(x) paste(pam_fmt_num(x[1:2]), collapse = ",")
  c(script, "--files", files_file, "--out", out_file, "--status", status_file,
    "--window-sec", pam_fmt_num(zero_if_na(p$win_sec)),
    "--sub-window-sec", pam_fmt_num(p$sub_win_sec),
    "--low-stop-hz", pam_fmt_num(zero_if_na(p$low_stop_hz)),
    "--indices", paste(intersect(p$indices, pam_soundscape_index_names()), collapse = ","),
    "--anthro", pair(p$anthro), "--bio", pair(p$bio), "--bio-flim", pair(p$bio_flim),
    "--n-workers", pam_fmt_num(n_workers))
}

#' Check that the soundscape Python environment can run (internal)
#'
#' @param python Python executable.
#' @param script Script path.
#' @return A list: `ok`, `versions` (one line of package versions) and `message`.
#' @keywords internal
#' @noRd
pam_soundscape_py_check <- function(python, script = pam_soundscape_py_script()) {
  fail <- function(msg) list(ok = FALSE, versions = NA_character_, message = msg)
  if (!file.exists(python)) {
    return(fail(paste0("Python environment not found: ", python,
                       "\nRun pam_birdnet_setup('soundscape'), or set soundscape$engine to \"r\".")))
  }
  if (length(script) != 1L || !nzchar(script) || !file.exists(script)) {
    return(fail("pam_soundscape_indices.py was not found in the pamline installation."))
  }
  log_file <- tempfile(fileext = ".log")
  on.exit(unlink(log_file), add = TRUE)
  status <- pam_run_command(python, pam_soundscape_py_args(NULL, script = script, check = TRUE), log_file)
  out <- if (file.exists(log_file)) readLines(log_file, warn = FALSE) else character()
  hit <- grep("^PAMCHECK ", out, value = TRUE)
  if (identical(status, 0L) && length(hit)) {
    return(list(ok = TRUE, versions = sub("^PAMCHECK ", "", hit[1L]), message = ""))
  }
  fail(paste(utils::tail(out, 12L), collapse = "\n"))
}

#' Compute the soundscape indices of a batch of files in Python (internal)
#'
#' @param files Audio paths.
#' @param p Settings from `pam_soundscape_params()`.
#' @param python Python executable.
#' @param script Script path.
#' @param n_workers Worker processes.
#' @return A list with one element per file, in the order of `files`: a
#'   data.table with the columns of `pam_soundscape_one()`, or
#'   `list(error = message)`. If the Python process fails, every file gets the
#'   error, so the whole batch stays pending.
#' @keywords internal
#' @noRd
pam_soundscape_run_batch_py <- function(files, p, python, script = pam_soundscape_py_script(),
                                        n_workers = 1L) {
  if (!length(files)) return(list())
  tmp <- tempfile("pam_soundscape_")
  dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  files_file <- file.path(tmp, "files.txt")
  out_file <- file.path(tmp, "indices.csv")
  status_file <- file.path(tmp, "status.csv")
  log_file <- file.path(tmp, "run.log")
  writeLines(enc2utf8(files), files_file, useBytes = TRUE)

  status <- pam_run_command(python, pam_soundscape_py_args(p, files_file, out_file, status_file,
                                                           n_workers, script), log_file)
  if (!identical(status, 0L) || !file.exists(out_file) || !file.exists(status_file)) {
    tail_lines <- if (file.exists(log_file)) utils::tail(readLines(log_file, warn = FALSE), 12L) else character()
    msg <- sprintf("soundscape Python batch failed (exit status %s): %s", status,
                   paste(tail_lines, collapse = " | "))
    return(rep(list(list(error = msg)), length(files)))
  }

  rows <- data.table::fread(out_file, encoding = "UTF-8",
                            colClasses = list(character = c("input", "file_id")))
  st <- data.table::fread(status_file, encoding = "UTF-8",
                          colClasses = list(character = c("input", "message")))
  ok <- stats::setNames(tolower(as.character(st$ok)) == "true", st$input)
  msg <- stats::setNames(ifelse(is.na(st$message), "", st$message), st$input)
  lapply(files, function(f) {
    if (!isTRUE(unname(ok[f]))) {
      m <- unname(msg[f])
      return(list(error = if (is.na(m) || !nzchar(m)) "not reported by the Python script" else m))
    }
    d <- rows[rows$input == f]
    if (!nrow(d)) return(list(error = "no windows were computed"))
    d[, input := NULL]
    d[]
  })
}
