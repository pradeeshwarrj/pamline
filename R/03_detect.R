#' Check that the config has what pam_detect() needs (internal)
#'
#' Gives one clear message instead of a cryptic error later (an unset path makes
#' `file.path()` return nothing and `dir.create()` fail with "invalid 'path'").
#'
#' @param cfg A `pam_config` object.
#' @param need_master TRUE when the master table must be read from `paths$metadata`.
#' @return `cfg`, invisibly. Aborts listing the missing entries.
#' @keywords internal
#' @noRd
pam_detect_check_cfg <- function(cfg, need_master = TRUE) {
  bc <- cfg$birdnet
  acc <- new.env(parent = emptyenv())   # local accumulator (no `<<-`)
  acc$missing <- character()
  chk <- function(x, name) {
    if (is.null(x) || length(x) != 1L || is.na(x) || !nzchar(as.character(x))) {
      acc$missing <- c(acc$missing, name)
    }
  }
  chk(cfg$paths$detections, "paths$detections")
  chk(cfg$paths$logs, "paths$logs")
  chk(cfg$paths$audio_standardized, "paths$audio_standardized")
  if (need_master) chk(cfg$paths$metadata, "paths$metadata")
  if (identical(bc$input, "filtered")) chk(cfg$paths$filtered, "paths$filtered")
  chk(bc$run_id, "birdnet$run_id")
  chk(bc$chunk_size, "birdnet$chunk_size")
  if (length(acc$missing)) {
    rlang::abort(c("The configuration is incomplete for pam_detect(); these entries are missing:",
                   stats::setNames(acc$missing, rep("x", length(acc$missing))),
                   i = "Reload it with cfg <- pam_load_config('<full path to your config.yml>')."))
  }
  invisible(cfg)
}

#' Resolve and validate BirdNET settings from the config (internal)
#'
#' Resolves the model files and the options passed to the Python runner. It does
#' not start Python; `pam_birdnet_py_check()` verifies the environment.
#'
#' @param cfg A `pam_config` object.
#' @return A plain list of settings.
#' @keywords internal
#' @noRd
pam_detect_settings <- function(cfg) {
  bc <- cfg$birdnet
  root <- cfg$paths$project_root
  resolve <- function(p) {
    if (is.null(p) || is.na(p)) return(NULL)
    if (fs::is_absolute_path(p)) as.character(p) else as.character(fs::path(root, p))
  }
  model <- pam_or(bc$model, "custom")
  stock <- model %in% c("birdnet_v2.4", "birdnet_v3.0")
  stock_version <- if (identical(model, "birdnet_v3.0")) "3.0" else "2.4"
  model_dir <- resolve(bc$model_dir)
  if (stock) {
    # the stock model is downloaded by the birdnet package into model_dir (created
    # here; pam_birdnet_download() fetches it beforehand)
    if (is.null(model_dir)) {
      rlang::abort("birdnet$model_dir is needed: the stock model is stored there.")
    }
    dir.create(model_dir, recursive = TRUE, showWarnings = FALSE)
    name <- model
    model_file <- NA_character_
    labels_file <- NA_character_
  } else {
    if (is.null(model_dir) || !dir.exists(model_dir)) {
      rlang::abort(sprintf("Custom classifier folder not found: %s",
                           paste(model_dir, collapse = "")))
    }
    # accept "Name" or "Name.tflite"
    name <- sub("\\.tflite$", "", bc$classifier_name, ignore.case = TRUE)
    model_file <- file.path(model_dir, paste0(name, ".tflite"))
    labels_file <- if (is.null(bc$labels_file)) {
      file.path(model_dir, paste0(name, "_Labels.txt"))
    } else resolve(bc$labels_file)
    need <- c(model_file, labels_file)
    if (any(!file.exists(need))) {
      rlang::abort(c("Custom classifier files not found:",
                     stats::setNames(need[!file.exists(need)], rep("x", sum(!file.exists(need)))),
                     i = "pam_birdnet_download() can fetch BirdNET models."))
    }
  }
  # the birdnetR engine was removed; only the Python `birdnet` engine remains
  backend <- if (is.null(bc$backend)) "birdnet" else bc$backend
  if (!identical(backend, "birdnet")) {
    rlang::abort(c(sprintf("birdnet$backend \"%s\" is not supported.", paste(backend, collapse = ",")),
                   i = "The birdnetR engine was removed. Delete the `backend` line or set it to \"birdnet\"."))
  }
  py_batch_size <- if (is.null(bc$py_batch_size)) 1L else bc$py_batch_size
  library <- pam_birdnet_resolve_library(model, bc$library, bc$precision)
  if (identical(library, "onnx") && !identical(model, "birdnet_v3.0")) {
    rlang::abort(c("birdnet$library \"onnx\" runs only the official BirdNET 3.0 (birdnet$model: \"birdnet_v3.0\").",
                   i = "Use \"tflite\" or \"litert\" (or delete the line) for BirdNET 2.4 and custom classifiers."))
  }
  if (identical(model, "birdnet_v3.0")) {
    if (identical(pam_or(bc$precision, "fp32"), "int8")) {
      rlang::abort("BirdNET 3.0 has no int8 model: set birdnet$precision to \"fp32\" or \"fp16\".")
    }
    if (!identical(library, "onnx") && py_batch_size != 1L) {
      rlang::warn(sprintf("BirdNET 3.0 on %s runs with py_batch_size = 1; ignoring the configured value.",
                          library))
      py_batch_size <- 1L
    }
  }
  env_dir <- if (is.null(bc$python_env)) pam_birdnet_env_dir("inference") else resolve(bc$python_env)
  w <- pam_birdnet_resolve_workers(bc$workers)
  s <- list(model_kind = if (stock) "stock" else "custom",
            precision = pam_or(bc$precision, "fp32"), lang = pam_or(bc$lang, "en_us"),
            model_dir = model_dir, classifier_name = name,
            model_file = model_file, labels_file = labels_file,
            min_confidence = bc$min_confidence, overlap_s = bc$overlap_s,
            use_bandpass = bc$use_bandpass,
            bandpass_fmin = bc$bandpass_fmin, bandpass_fmax = bc$bandpass_fmax,
            python = pam_birdnet_python_path(env_dir), script = pam_birdnet_py_script(),
            workers = w$workers, worker_notes = w$notes,
            py_batch_size = py_batch_size,
            n_producers = if (is.null(bc$n_producers)) 1L else bc$n_producers,
            sigmoid_sensitivity = if (is.null(bc$sigmoid_sensitivity)) 1 else bc$sigmoid_sensitivity,
            device = if (is.null(bc$device)) "CPU" else bc$device,
            library = library,
            # stock models use their own version; a custom classifier's base (2.4 or 3.0) is read from the file
            model_version = if (!is.null(bc$model_version)) bc$model_version else
              if (stock) stock_version else "auto")
  s$top_k <- bc$top_k                                   # NULL = every species above the threshold
  s
}

#' Fill unknown recording lengths for the ETA (internal)
#'
#' @param duration_s Audio seconds of each pending file, NA where unknown.
#' @return The same vector with NA replaced by the mean of the known values
#'   (NA throughout when none is known).
#' @keywords internal
#' @noRd
pam_detect_fill_durations <- function(duration_s) {
  d <- as.numeric(duration_s)
  d[!is.finite(d) | d < 0] <- NA_real_
  if (anyNA(d) && any(!is.na(d))) d[is.na(d)] <- mean(d, na.rm = TRUE)
  d
}

#' Format seconds as h:mm (internal)
#'
#' @param x Seconds.
#' @return A string such as `"3:07"`, or `"?"` when `x` is not a finite number.
#' @keywords internal
#' @noRd
pam_format_hm <- function(x) {
  if (length(x) != 1L || !is.finite(x) || x < 0) return("?")
  m <- as.integer(ceiling(x / 60))
  sprintf("%d:%02d", m %/% 60L, m %% 60L)
}

#' Progress and honest ETA of Stage 3 (internal)
#'
#' Pure function. The remaining time comes from the audio left and the speed so
#' far in audio seconds per wall-clock second (x real time), so a few long or
#' short recordings do not distort it the way a files-per-hour count does. When
#' the lengths are unknown it falls back to counting files.
#'
#' @param total_s Audio seconds of all pending files (NA if unknown).
#' @param done_s Audio seconds processed so far.
#' @param elapsed_s Wall-clock seconds since the start.
#' @param n_total Pending files.
#' @param n_done Files processed so far (ok or failed).
#' @return A list: `audio_done_h`, `audio_total_h`, `speed` (x real time),
#'   `files_per_h`, `eta_s` (NA when it cannot be told yet) and `text` for the log.
#' @keywords internal
#' @noRd
pam_detect_progress <- function(total_s, done_s, elapsed_s, n_total, n_done) {
  fph <- if (elapsed_s > 0 && n_done > 0) n_done / elapsed_s * 3600 else NA_real_
  by_audio <- is.finite(total_s) && total_s > 0 && is.finite(done_s) && done_s > 0 && elapsed_s > 0
  speed <- if (by_audio) done_s / elapsed_s else NA_real_
  eta_s <- if (by_audio) {
    max(0, total_s - done_s) / speed
  } else if (is.finite(fph) && fph > 0) {
    max(0, n_total - n_done) / fph * 3600
  } else NA_real_
  text <- if (by_audio) {
    sprintf("%.1f of %.1f h audio done | %.0f x real time | %.1f files/h | ETA %s",
            done_s / 3600, total_s / 3600, speed, fph, pam_format_hm(eta_s))
  } else {
    sprintf("%d of %d files done | %.1f files/h | ETA %s", n_done, n_total, fph,
            pam_format_hm(eta_s))
  }
  list(audio_done_h = done_s / 3600, audio_total_h = total_s / 3600, speed = speed,
       files_per_h = fph, eta_s = eta_s, text = text)
}

#' Stage 3: run the custom BirdNET classifier on all QC-passed recordings
#'
#' Reads from the filtered folder (default) or the standardized folder
#' (`birdnet$input`), runs BirdNET in parallel worker processes, and writes
#' raw detections in batches to `<detections>/<run_id>/batches/`.
#'
#' @param cfg A `pam_config` object (uses the `birdnet` section).
#' @param master Optional Stage 1 master table; if NULL it is read from
#'   `metadata/audio_master.csv`.
#' @param sample_n If set, process a random sample of this many files (for
#'   pilots). The same `seed` gives the same sample.
#' @param seed Seed for the pilot sample.
#' @param force If TRUE, delete this run's earlier results and start over.
#' @return Invisibly, a list: `n_pending`, `n_done`, `n_failed`,
#'   `n_detections`, `run_dir`.
#' @references Kahl, S., Wood, C. M., Eibl, M. and Klinck, H. (2021). BirdNET: A deep
#'   learning solution for avian diversity monitoring. *Ecological Informatics*, 61,
#'   101236. \doi{10.1016/j.ecoinf.2021.101236}
#' @details BirdNET runs in pamline's Python inference environment (see
#'   `pam_birdnet_setup()`) using the `birdnet` Python package, which does its
#'   own multiprocessing: `birdnet$workers` worker processes each load the
#'   model (an unset value means half of the physical cores, at most 12). The
#'   log shows the audio hours done, the speed in audio seconds per second
#'   (x real time) and an ETA from the audio still to do. `top_k` limits
#'   the species kept per 3 s segment (NULL = all above `min_confidence`).
#'   Resumable. A file is marked done (`<run_dir>/done.txt`) only after
#'   its batch file is on disk, and files with no detections count as done.
#'   If a crash happens between writing a batch and updating the checkpoint,
#'   those files are re-run, and `pam_assemble_detections()` removes the
#'   duplicates. Per-file outcomes (seconds, errors) go to `file_results.csv`;
#'   settings and the `birdnet` package version go to `run_settings_*.yml`.
#'   Run with `pam_run_stage("03_detect", pam_detect, cfg)`.
#' @examples
#' \dontrun{
#' # needs the BirdNET Python environment (pam_birdnet_setup("inference")) and your model
#' cfg <- pam_config_read("config/config.yml")
#' res <- pam_run_stage("03_detect", pam_detect, cfg)
#' }
#' @export
pam_detect <- function(cfg, master = NULL, sample_n = NULL, seed = 1L, force = FALSE) {
  stage <- "03_detect"; log_dir <- cfg$paths$logs
  bc <- cfg$birdnet
  pam_detect_check_cfg(cfg, need_master = is.null(master))
  s <- pam_detect_settings(cfg)
  workers <- s$workers
  run_dir <- file.path(cfg$paths$detections, bc$run_id)
  batch_dir <- file.path(run_dir, "batches")
  dir.create(batch_dir, recursive = TRUE, showWarnings = FALSE)
  ckpt <- file.path(run_dir, "done.txt")
  results_path <- file.path(run_dir, "file_results.csv")
  if (force) unlink(c(ckpt, results_path, list.files(batch_dir, full.names = TRUE)))

  if (is.null(master)) {
    mp <- file.path(cfg$paths$metadata, "audio_master.csv")
    if (!file.exists(mp)) rlang::abort("audio_master.csv not found. Run Stage 1 first.")
    cols <- c("file_path", "qc_pass", "duration_s")
    cols <- cols[cols %in% names(data.table::fread(mp, nrows = 0L))]   # duration_s: for the ETA
    master <- data.table::fread(mp, select = cols)
  }
  root <- cfg$paths$audio_standardized
  src <- master[qc_pass == TRUE]
  rel <- as.character(fs::path_rel(src$file_path, start = root))
  input_dir <- if (identical(bc$input, "filtered")) cfg$paths$filtered else root
  todo <- data.table::data.table(rel = rel, path = file.path(input_dir, rel),
                                 duration_s = if ("duration_s" %in% names(src)) {
                                   as.numeric(src$duration_s)
                                 } else rep(NA_real_, length(rel)))

  absent <- !file.exists(todo$path)
  if (any(absent)) {
    pam_log("WARN", sprintf("%d files not found in %s input folder (run Stage 2?); skipped",
                            sum(absent), bc$input), stage, log_dir)
    todo <- todo[!absent]
  }
  if (!is.null(sample_n)) {
    n_todo <- nrow(todo)
    todo <- todo[withr::with_seed(seed, sample.int(n_todo, min(as.integer(sample_n), n_todo)))]
  }
  pending <- todo[!rel %in% pam_checkpoint_read(ckpt)]
  if (!nrow(pending)) {
    pam_log("INFO", "nothing pending for this run", stage, log_dir)
    return(invisible(list(n_pending = 0L, n_done = 0L, n_failed = 0L,
                          n_detections = 0L, run_dir = run_dir)))
  }

  # stop worker processes left behind by an earlier interrupted run, so they do not
  # compete for memory and CPU with this one
  orphans <- tryCatch(pam_birdnet_cleanup(quiet = TRUE), error = function(e) NULL)
  if (!is.null(orphans) && any(orphans$killed)) {
    pam_log("WARN", sprintf("stopped %d leftover BirdNET worker process(es) from an earlier interrupted run",
                            sum(orphans$killed)), stage, log_dir)
  }

  chk <- pam_birdnet_py_check(s)       # loads the model once; also checks the labels against it
  if (!chk$ok) {
    rlang::abort(c("BirdNET could not load the model.", i = chk$message))
  }
  ver <- chk$birdnet_version
  for (note in s$worker_notes) pam_log("WARN", note, stage, log_dir)
  pam_log("INFO", sprintf("birdnet %s; %d files pending; input=%s; %d workers; top_k=%s",
                          ver, nrow(pending), bc$input, workers,
                          if (is.null(s$top_k)) "all" else s$top_k), stage, log_dir)
  yaml::write_yaml(
    list(started = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), backend = "birdnet",
         birdnet_version = ver, input_dir = input_dir, n_files = nrow(todo), settings = s),
    file.path(run_dir, sprintf("run_settings_%s.yml", format(Sys.time(), "%Y%m%d_%H%M%S"))))

  batches <- split(seq_len(nrow(pending)), ceiling(seq_len(nrow(pending)) / bc$chunk_size))
  t_start <- Sys.time()
  n_done <- 0L; n_fail <- 0L; n_det <- 0L
  dur <- pam_detect_fill_durations(pending$duration_s)    # seconds of audio per pending file
  audio_done_s <- 0
  cli::cli_progress_bar("Detecting", total = nrow(pending))

  for (b in seq_along(batches)) {
    idx <- batches[[b]]
    items <- lapply(idx, function(i) list(rel = pending$rel[i], path = pending$path[i]))

    res <- tryCatch(
      pam_birdnet_run_batch_py(items, s),        # parallelism happens inside the Python process
      error = function(e) {
        pam_log("ERROR", paste("batch", b, "failed:", conditionMessage(e)), stage, log_dir)
        NULL
      })
    if (is.null(res)) {                    # the files stay pending for the next run
      cli::cli_progress_update(inc = length(idx))
      next
    }

    file_log <- data.table::rbindlist(lapply(res, function(r) {
      data.table::data.table(rel = r$rel, ok = r$ok, n_detections = nrow(r$det),
                             seconds = round(r$seconds, 1), message = r$message)
    }))
    det <- data.table::rbindlist(lapply(res, function(r) {
      if (!isTRUE(r$ok) || !nrow(r$det)) return(NULL)
      d <- data.table::as.data.table(r$det)
      d[, rel := r$rel]
      d
    }), use.names = TRUE, fill = TRUE)

    if (nrow(det)) {
      out_path <- file.path(batch_dir, sprintf("batch_%s_%03d.csv",
                                               format(Sys.time(), "%Y%m%d%H%M%S"), b))
      data.table::fwrite(det, paste0(out_path, ".part"))
      file.rename(paste0(out_path, ".part"), out_path)
    }
    data.table::fwrite(file_log, results_path, append = file.exists(results_path))
    pam_checkpoint_add(file_log[ok == TRUE, rel], ckpt)

    n_done <- n_done + sum(file_log$ok); n_fail <- n_fail + sum(!file_log$ok)
    n_det <- n_det + nrow(det)
    audio_done_s <- audio_done_s + sum(dur[idx])
    elapsed_s <- as.numeric(difftime(Sys.time(), t_start, units = "secs"))
    done_total <- n_done + n_fail
    pr <- pam_detect_progress(sum(dur), audio_done_s, elapsed_s, nrow(pending), done_total)
    pam_log("INFO", sprintf("batch %d/%d: %d ok, %d failed, %d detections | %s",
                            b, length(batches), sum(file_log$ok), sum(!file_log$ok), nrow(det),
                            pr$text), stage, log_dir)
    cli::cli_progress_update(inc = length(idx))
  }
  cli::cli_progress_done()
  pam_log("INFO", sprintf("finished: %d ok, %d failed, %d detections", n_done, n_fail, n_det),
          stage, log_dir)
  invisible(list(n_pending = nrow(pending), n_done = n_done, n_failed = n_fail,
                 n_detections = n_det, run_dir = run_dir))
}

#' Assemble raw detection batches into one detections table
#'
#' Reads all batch files of a run, removes duplicates (from interrupted runs),
#' joins recording metadata from the Stage 1 master table, and writes
#' `<detections>/<run_id>/detections.csv`.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Name of the detection run (a sub-folder of paths$detections).
#'   Defaults to birdnet$run_id.
#' @return A data.table with `filename`, `species`, `scientific_name`,
#'   `common_name`, `confidence`, `start_time` and `end_time` (seconds into the
#'   recording), `site` (= grid), `grid`, `recorder`, `deployment_id`,
#'   `in_deployment`, `recording_date`, `recording_start` and
#'   `detection_datetime` (local time), `rel`.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' det <- suppressMessages(pam_assemble_detections(ex$cfg))
#' nrow(det)   # the batch file had one duplicate row, which is dropped
#' as.data.frame(det)[, c("filename", "species", "confidence", "start_time", "end_time")]
#' @export
pam_assemble_detections <- function(cfg, run_id = cfg$birdnet$run_id) {
  tz <- cfg$filenames$timezone
  run_dir <- file.path(cfg$paths$detections, run_id)
  files <- list.files(file.path(run_dir, "batches"), pattern = "^batch_.*\\.csv$",
                      full.names = TRUE)
  if (!length(files)) rlang::abort(sprintf("No detection batch files in %s", run_dir))

  det <- data.table::rbindlist(lapply(files, data.table::fread), use.names = TRUE, fill = TRUE)
  n_raw <- nrow(det)
  det <- unique(det, by = c("rel", "start_s", "end_s", "scientific_name"))

  m <- data.table::fread(file.path(cfg$paths$metadata, "audio_master.csv"),
                         select = c("file_path", "grid", "recorder", "deployment_id",
                                    "start_time", "in_deployment"))
  m[, rel := as.character(fs::path_rel(file_path, start = cfg$paths$audio_standardized))]
  st <- m$start_time
  if (is.character(st)) st <- as.POSIXct(st, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  attr(st, "tzone") <- tz
  m[, recording_start := st]
  m[, c("file_path", "start_time") := NULL]

  det <- merge(det, m, by = "rel", all.x = TRUE, sort = FALSE)
  det[, `:=`(
    filename = basename(rel),
    species = ifelse(is.na(common_name), scientific_name,
                     paste(scientific_name, common_name, sep = "_")),
    site = grid,
    recording_date = as.Date(format(recording_start, "%Y-%m-%d")),
    detection_datetime = recording_start + start_s)]
  data.table::setnames(det, c("start_s", "end_s"), c("start_time", "end_time"))
  data.table::setorder(det, grid, recording_start, start_time)
  data.table::setcolorder(det, c("filename", "species", "scientific_name", "common_name",
                                 "confidence", "start_time", "end_time", "site", "grid",
                                 "recorder", "deployment_id", "in_deployment",
                                 "recording_date", "recording_start", "detection_datetime",
                                 "rel"))

  out <- data.table::copy(det)
  out[, c("recording_start", "detection_datetime") :=
        .(format(recording_start, "%Y-%m-%d %H:%M:%S"),
          format(detection_datetime, "%Y-%m-%d %H:%M:%OS1"))]
  data.table::fwrite(out, file.path(run_dir, "detections.csv"))
  pam_log("INFO", sprintf("assembled %d detections (%d duplicates removed) from %d batch files",
                          nrow(det), n_raw - nrow(det), length(files)),
          "03_assemble", cfg$paths$logs)
  det[]
}
