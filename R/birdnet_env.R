#' Folder holding pamline's private BirdNET Python environments
#'
#' Environments live outside the project (in the user's R data directory) so
#' they are shared by all projects and never touch the system Python.
#'
#' @param component One of "inference", "training" or "soundscape".
#' @return A path (the environment may not exist yet).
#' @keywords internal
#' @noRd
pam_birdnet_env_dir <- function(component = c("inference", "training", "soundscape")) {
  component <- match.arg(component)
  normalizePath(file.path(tools::R_user_dir("pamline", which = "data"), "venvs",
                          paste0("birdnet-", component)),
                winslash = "/", mustWork = FALSE)
}

#' Path of the Python executable inside a virtual environment
#'
#' @param envdir Environment folder.
#' @return Path to python(.exe); may not exist.
#' @keywords internal
#' @noRd
pam_birdnet_python_path <- function(envdir) {
  if (.Platform$OS.type == "windows") {
    file.path(envdir, "Scripts", "python.exe")
  } else {
    file.path(envdir, "bin", "python")
  }
}

#' Default pip requirements for each BirdNET component
#'
#' The inference component uses the `birdnet` Python package (the same API
#' that `birdnetR` wraps, version 1.7; the `tf` extra brings in TensorFlow, the
#' default TFLite interpreter, and `birdnet$library = "litert"` can run the same
#' models on ai-edge-litert instead). The training
#' component uses BirdNET-Analyzer 3.0 with its `train` extra (Optuna, for
#' autotune); pamline's training options follow that version. The soundscape component uses
#' scikit-maad (and soundfile, to read WAV and FLAC) for the soundscape indices
#' of Stage 2b. They are kept in separate environments because the TensorFlow
#' pins may conflict with the scientific Python packages.
#'
#' @return A named list of character vectors.
#' @keywords internal
#' @noRd
pam_birdnet_default_requirements <- function() {
  list(inference = c("birdnet[tf]>=1.7,<1.8"),
       training = c("birdnet-analyzer[train]>=3.0,<3.1", "birdnet>=1.6,<1.8"),
       soundscape = c("scikit-maad>=1.5,<2", "soundfile"))
}

#' Python probe script run inside an environment (internal)
#'
#' Prints `PAMPROBE key=value` lines. Run as a separate process so the R
#' session never loads TensorFlow.
#'
#' @return Character vector of script lines.
#' @keywords internal
#' @noRd
pam_birdnet_probe_script <- function() {
  c(
    "import os, platform",
    "os.environ.setdefault('TF_CPP_MIN_LOG_LEVEL', '3')",
    "def emit(k, v):",
    "    print('PAMPROBE %s=%s' % (k, str(v).replace(chr(10), ' ')))",
    "emit('python', platform.python_version())",
    "from importlib import metadata",
    "found = {}",
    "for dist in ('tensorflow', 'ai-edge-litert', 'onnxruntime', 'birdnet', 'birdnet-analyzer', 'scikit-maad', 'soundfile'):",
    "    try:",
    "        found[dist] = metadata.version(dist)",
    "    except Exception:",
    "        found[dist] = 'missing'",
    "    emit('pkg_' + dist, found[dist])",
    "if found['tensorflow'] != 'missing':",
    "    try:",
    "        import tensorflow as tf",
    "        emit('tf_gpus', len(tf.config.list_physical_devices('GPU')))",
    "    except Exception as e:",
    "        emit('tf_import', 'error: ' + type(e).__name__)",
    "emit('cpu_count', os.cpu_count())"
  )
}

#' Parse `PAMPROBE key=value` lines into a named list (internal)
#'
#' Ignores every other line (TensorFlow prints a lot of log noise).
#'
#' @param lines Character vector of process output.
#' @return Named list of strings; empty if no probe lines.
#' @keywords internal
#' @noRd
pam_birdnet_parse_probe <- function(lines) {
  lines <- as.character(lines)
  hit <- lines[startsWith(lines, "PAMPROBE ")]
  if (!length(hit)) return(list())
  kv <- sub("^PAMPROBE ", "", hit)
  eq <- regexpr("=", kv, fixed = TRUE)
  ok <- eq > 0L
  keys <- substr(kv[ok], 1L, eq[ok] - 1L)
  vals <- substr(kv[ok], eq[ok] + 1L, nchar(kv[ok]))
  stats::setNames(as.list(vals), keys)
}

#' Run the probe script with one environment's Python (internal)
#'
#' @param python Path to a Python executable.
#' @return Named list from `pam_birdnet_parse_probe()`, or an empty list when
#'   the executable is missing or the process fails.
#' @keywords internal
#' @noRd
pam_birdnet_probe <- function(python) {
  if (!nzchar(python) || !file.exists(python)) return(list())
  script <- tempfile(fileext = ".py")
  on.exit(unlink(script), add = TRUE)
  writeLines(pam_birdnet_probe_script(), script)
  out <- tryCatch(
    suppressWarnings(system2(python, c("-I", shQuote(script)), stdout = TRUE, stderr = TRUE)),
    error = function(e) character())
  pam_birdnet_parse_probe(out)
}

#' Total physical memory in GB (internal; NA if it cannot be determined)
#'
#' @return Numeric scalar.
#' @keywords internal
#' @noRd
pam_system_ram_gb <- function() {
  tryCatch({
    if (.Platform$OS.type == "windows") {
      out <- suppressWarnings(system2(
        "powershell",
        c("-NoProfile", "-Command",
          shQuote("(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory")),
        stdout = TRUE, stderr = FALSE))
      round(as.numeric(trimws(out[1L])) / 1024^3, 1)
    } else if (file.exists("/proc/meminfo")) {
      line <- grep("^MemTotal:", readLines("/proc/meminfo", n = 3L), value = TRUE)
      round(as.numeric(gsub("[^0-9]", "", line)) / 1024^2, 1)
    } else NA_real_
  }, error = function(e) NA_real_, warning = function(w) NA_real_)
}

#' GPU name reported by nvidia-smi (internal; NA if none)
#'
#' @return Character scalar.
#' @keywords internal
#' @noRd
pam_nvidia_gpu_name <- function() {
  exe <- Sys.which("nvidia-smi")
  if (!nzchar(exe)) return(NA_character_)
  out <- tryCatch(
    suppressWarnings(system2(exe, c("--query-gpu=name", "--format=csv,noheader"),
                             stdout = TRUE, stderr = FALSE)),
    error = function(e) character())
  if (!length(out)) NA_character_ else trimws(out[1L])
}

#' Build one row of the doctor report (internal)
#'
#' @param check Short name of the check.
#' @param status One of "ok", "warn", "fail", "info".
#' @param detail Human-readable detail.
#' @return A one-row data.frame.
#' @keywords internal
#' @noRd
pam_doctor_row <- function(check, status, detail) {
  stopifnot(status %in% c("ok", "warn", "fail", "info"))
  data.frame(check = check, status = status, detail = detail, stringsAsFactors = FALSE)
}

#' Check the machine and Python environments needed for BirdNET
#'
#' Inspects the R session, the machine (CPU cores, RAM, GPU) and the two
#' pamline BirdNET Python environments, and reports what is missing and what
#' to do about it. Nothing is installed or changed. TensorFlow is probed in a
#' separate process, so this never loads Python into your R session.
#'
#' @param envs Named list with the folders of the "inference", "training" and
#'   "soundscape" environments. Defaults to pamline's private environments. A
#'   missing soundscape environment is only a warning: it is needed just for
#'   `soundscape$engine: maad`.
#' @param quiet If TRUE, return the table without printing it.
#' @param cfg Optional `pam_config` object. When given, the doctor also checks that
#'   the configured BirdNET model is in place and points to
#'   `pam_birdnet_download()` when it is not.
#' @return Invisibly, a data.frame with columns `check`, `status`
#'   (`ok`/`warn`/`fail`/`info`) and `detail`. Class `pam_birdnet_doctor`.
#' @details Assumptions: on native Windows, TensorFlow has no GPU support, so
#'   pamline runs BirdNET on CPU there; a detected NVIDIA GPU is reported as
#'   information only. An inference environment with `birdnet` older than 1.7
#'   is flagged; recreate it with `pam_birdnet_setup("inference", recreate = TRUE)`.
#'   Run `pam_birdnet_setup()` to create missing environments.
#' @examples
#' \dontrun{
#' pam_birdnet_doctor()
#' }
#' @export
pam_birdnet_doctor <- function(envs = list(inference = pam_birdnet_env_dir("inference"),
                                           training = pam_birdnet_env_dir("training"),
                                           soundscape = pam_birdnet_env_dir("soundscape")),
                               quiet = FALSE, cfg = NULL) {
  acc <- new.env(parent = emptyenv())   # local accumulator (no `<<-`)
  acc$rows <- list()
  add <- function(...) acc$rows[[length(acc$rows) + 1L]] <- pam_doctor_row(...)

  # R side
  has_ret <- requireNamespace("reticulate", quietly = TRUE)
  if (has_ret) {
    v <- utils::packageVersion("reticulate")
    add("reticulate", if (v >= "1.41") "ok" else "warn",
        sprintf("version %s%s", v, if (v >= "1.41") "" else " (>= 1.41 recommended: can download Python via uv)"))
  } else {
    add("reticulate", "fail", "not installed: install.packages('reticulate')")
  }
  add("ffmpeg", if (nzchar(Sys.which("ffmpeg"))) "ok" else "warn",
      if (nzchar(Sys.which("ffmpeg"))) Sys.which("ffmpeg") else "not on PATH (needed for Stages 0 and 2)")

  # machine
  add("cpu_cores", "info", sprintf("%s physical / %s logical",
                                   parallel::detectCores(logical = FALSE),
                                   parallel::detectCores(logical = TRUE)))
  ram <- pam_system_ram_gb()
  add("ram_gb", if (is.na(ram)) "info" else if (ram >= 16) "ok" else "warn",
      if (is.na(ram)) "could not be determined" else sprintf("%.1f GB", ram))
  gpu <- pam_nvidia_gpu_name()
  if (is.na(gpu)) {
    add("gpu", "info", "no NVIDIA GPU detected (CPU mode)")
  } else if (.Platform$OS.type == "windows") {
    add("gpu", "info", sprintf("%s detected, but TensorFlow has no native Windows GPU support: BirdNET will run on CPU", gpu))
  } else {
    add("gpu", "info", sprintf("%s detected; see the tf_gpus check for whether TensorFlow can use it", gpu))
  }

  # Python environments
  need <- list(inference = c("tensorflow", "birdnet"),
               training = c("tensorflow", "birdnet-analyzer"),
               soundscape = c("scikit-maad", "soundfile"))
  for (comp in names(envs)) {
    py <- pam_birdnet_python_path(envs[[comp]])
    if (!file.exists(py)) {
      # the soundscape environment is optional: only soundscape$engine "maad" needs it
      add(paste0("env_", comp), if (comp == "soundscape") "warn" else "fail",
          sprintf("not found at %s: run pam_birdnet_setup('%s')", envs[[comp]], comp))
      next
    }
    pr <- pam_birdnet_probe(py)
    if (!length(pr)) {
      add(paste0("env_", comp), "fail", sprintf("Python at %s did not run; recreate with pam_birdnet_setup('%s', recreate = TRUE)", py, comp))
      next
    }
    add(paste0("env_", comp), "ok", sprintf("Python %s at %s", pr$python, py))
    for (pkg in need[[comp]]) {
      ver <- pr[[paste0("pkg_", pkg)]]
      missing <- is.null(ver) || identical(ver, "missing")
      old_analyzer <- !missing && pkg == "birdnet-analyzer" && !startsWith(ver, "3.")
      old_birdnet <- !missing && comp == "inference" && pkg == "birdnet" &&
        tryCatch(utils::compareVersion(ver, "1.7") < 0, error = function(e) FALSE)
      add(paste0(comp, ":", pkg), if (missing || old_analyzer || old_birdnet) "fail" else "ok",
          if (missing) "not installed" else if (old_analyzer) {
            sprintf("%s; pamline trains with 3.0: run pam_birdnet_setup('training', recreate = TRUE)", ver)
          } else if (old_birdnet) {
            sprintf("%s; pamline needs birdnet 1.7 or newer: run pam_birdnet_setup('inference', recreate = TRUE)", ver)
          } else ver)
    }
    if (comp == "inference") {
      for (pkg in c("ai-edge-litert", "onnxruntime")) {
        ver <- pr[[paste0("pkg_", pkg)]]
        if (!is.null(ver) && !identical(ver, "missing")) add(paste0(comp, ":", pkg), "info", ver)
      }
    }
    if (!is.null(pr$tf_import)) add(paste0(comp, ":tensorflow_import"), "fail", pr$tf_import)
    if (!is.null(pr$tf_gpus)) {
      add(paste0(comp, ":tf_gpus"), "info",
          sprintf("TensorFlow sees %s GPU(s)", pr$tf_gpus))
    }
  }

  # the configured model
  if (!is.null(cfg)) {
    s <- tryCatch(pam_detect_settings(cfg), error = function(e) e)
    if (inherits(s, "error")) {
      add("model", "fail", paste(gsub("\\s*\n\\s*", " ", conditionMessage(s)),
                                 "See pam_birdnet_download()."))
    } else if (identical(s$model_kind, "stock")) {
      ver <- s$model_version
      id <- sprintf("birdnet_v%s", ver)
      onnx <- identical(s$library, "onnx")
      dir_tf <- file.path(s$model_dir, "acoustic-models", paste0("v", ver), if (onnx) "onnx" else "tf")
      # the 3.0 files carry a content tag in their name: model-fp32-<tag>.tflite (or .onnx)
      f <- list.files(dir_tf, pattern = sprintf("^model-%s(-[0-9a-f]+)?\\.%s$", s$precision,
                                                if (onnx) "onnx" else "tflite"),
                      full.names = TRUE)
      add("model", if (length(f)) "ok" else "warn",
          if (length(f)) sprintf("BirdNET v%s (%s, %s) at %s", ver, s$precision, s$library, f[1L]) else
            sprintf("BirdNET v%s (%s, %s) not downloaded yet: run pam_birdnet_download(\"%s\", cfg = cfg)",
                    ver, s$precision, s$library, id))
    } else {
      add("model", "ok", sprintf("%s (%s)", s$classifier_name, s$model_dir))
    }
  }

  out <- do.call(rbind, acc$rows)
  class(out) <- c("pam_birdnet_doctor", class(out))
  if (!quiet) print(out)
  invisible(out)
}

#' @export
print.pam_birdnet_doctor <- function(x, ...) {
  for (i in seq_len(nrow(x))) {
    line <- sprintf("%-26s %s", x$check[i], x$detail[i])
    switch(x$status[i],
           ok = cli::cli_alert_success("{line}"),
           warn = cli::cli_alert_warning("{line}"),
           fail = cli::cli_alert_danger("{line}"),
           cli::cli_alert_info("{line}"))
  }
  n_fail <- sum(x$status == "fail")
  if (n_fail) cli::cli_alert_danger("{n_fail} problem{?s} found")
  invisible(x)
}

#' Locate the `uv` executable (internal)
#'
#' `uv` creates virtual environments and downloads the requested Python
#' version itself, so no system Python is needed.
#'
#' @return Path to uv, or NA_character_ if not found.
#' @keywords internal
#' @noRd
pam_find_uv <- function() {
  on_path <- Sys.which("uv")
  if (nzchar(on_path)) return(unname(as.character(on_path)))
  home <- Sys.getenv("USERPROFILE", unset = Sys.getenv("HOME"))
  candidates <- c(
    file.path(home, ".local", "bin", if (.Platform$OS.type == "windows") "uv.exe" else "uv"),
    file.path(Sys.getenv("LOCALAPPDATA"), "Microsoft", "WinGet", "Links", "uv.exe"))
  winget_pkgs <- Sys.glob(file.path(Sys.getenv("LOCALAPPDATA"), "Microsoft", "WinGet",
                                    "Packages", "astral-sh.uv_*", "uv.exe"))
  candidates <- c(candidates, winget_pkgs)
  hit <- candidates[file.exists(candidates)]
  if (length(hit)) normalizePath(hit[1L], winslash = "/") else NA_character_
}

#' Create a private Python environment for BirdNET
#'
#' Builds a virtual environment (never touching the system Python) with a
#' pinned Python version. Uses `uv` when it is installed (it downloads the
#' requested Python itself); otherwise falls back to `reticulate`, which needs
#' a matching Python already installed.
#'
#' @param component "inference" (the `birdnet` package, used by Stage 3) or
#'   "training" (BirdNET-Analyzer, used only by the standalone training tools,
#'   which are not part of the workflow) or "soundscape" (scikit-maad, used by
#'   Stage 2b when `soundscape$engine` is `"maad"`).
#' @param python_version Python version for the environment. Default "3.11",
#'   chosen as widely supported by TensorFlow; change it if a package install
#'   reports an unsupported version.
#' @param packages pip requirements. Defaults to
#'   `pam_birdnet_default_requirements()[[component]]`.
#' @param envdir Environment folder. Defaults to pamline's private location.
#' @param recreate If TRUE, delete and rebuild an existing environment.
#' @param dry_run If TRUE, only return the plan without creating anything.
#' @param uv Path to the uv executable. Found automatically when uv is on PATH
#'   or in a standard install location; set it if you installed uv elsewhere.
#' @return Invisibly, a list: `envdir`, `python`, `python_version`, `packages`.
#' @details Installing TensorFlow downloads roughly a gigabyte, so this can
#'   take several minutes. In an interactive session you are asked to confirm
#'   before anything is downloaded; use `dry_run = TRUE` to see the plan first.
#'   Afterwards run `pam_birdnet_doctor()`.
#' @examples
#' \dontrun{
#' pam_birdnet_setup("inference", dry_run = TRUE)
#' pam_birdnet_setup("inference")
#' pam_birdnet_setup("soundscape")   # only for soundscape$engine: maad
#' pam_birdnet_setup("training")
#' }
#' @export
pam_birdnet_setup <- function(component = c("inference", "training", "soundscape"),
                              python_version = "3.11",
                              packages = NULL,
                              envdir = pam_birdnet_env_dir(component),
                              recreate = FALSE,
                              dry_run = FALSE,
                              uv = pam_find_uv()) {
  component <- match.arg(component)
  if (is.null(packages)) packages <- pam_birdnet_default_requirements()[[component]]
  plan <- list(envdir = envdir, python = pam_birdnet_python_path(envdir),
               python_version = python_version, packages = packages)
  if (dry_run) return(invisible(plan))

  if (dir.exists(envdir)) {
    if (!recreate) {
      rlang::inform(sprintf("Environment already exists at %s (use recreate = TRUE to rebuild)", envdir))
      return(invisible(plan))
    }
    unlink(envdir, recursive = TRUE)
  }
  if (rlang::is_interactive()) {
    answer <- utils::askYesNo(
      sprintf(paste("This will create a Python environment at %s and download about 1 GB",
                    "of packages (TensorFlow and BirdNET). Continue?"), envdir),
      default = FALSE)
    if (!isTRUE(answer)) {
      rlang::inform("Nothing was installed.")
      return(invisible(plan))
    }
  }
  dir.create(dirname(envdir), recursive = TRUE, showWarnings = FALSE)
  cli::cli_alert_info("Creating {component} environment (Python {python_version}) at {envdir}")

  if (!is.null(uv) && !is.na(uv) && file.exists(uv)) {
    # preferred: uv downloads Python if needed and installs quickly
    run_uv <- function(args, what) {
      status <- system2(uv, args)
      if (!identical(as.integer(status), 0L)) {
        rlang::abort(c(sprintf("uv failed while %s (exit status %s).", what, status),
                       i = "Read the uv output above; a different python_version may be needed."))
      }
    }
    run_uv(c("venv", "--python", python_version, shQuote(envdir)), "creating the environment")
    run_uv(c("pip", "install", "--python", shQuote(plan$python), shQuote(packages)),
           "installing packages")
  } else {
    # fallback: reticulate, which needs a matching Python already installed
    if (!requireNamespace("reticulate", quietly = TRUE)) {
      rlang::abort("Install uv (see below) or the 'reticulate' package.")
    }
    tryCatch(
      reticulate::virtualenv_create(envname = envdir, version = python_version,
                                    packages = packages),
      error = function(e) {
        rlang::abort(c(sprintf("Could not create the %s environment.", component),
                       x = conditionMessage(e),
                       i = "Easiest fix: install uv (Windows: winget install --id astral-sh.uv), restart R, and run this again."))
      })
  }
  if (!file.exists(plan$python)) {
    rlang::abort(sprintf("Environment was created but %s is missing", plan$python))
  }
  cli::cli_alert_success("Done. Run pam_birdnet_doctor() to verify.")
  invisible(plan)
}

#' BirdNET models that pamline can download
#'
#' Lists the models `pam_birdnet_download()` can fetch. BirdNET v2.4 and the
#' official BirdNET 3.0 (11,725 classes: 11,709 animal species and 16 non-animal
#' sound classes; Apache-2.0) are stock models of the Python `birdnet` package,
#' which downloads them itself. `birdnet_v3.0_preview` is the old BirdNET+ V3.0
#' preview 3.1 (global, 11K species), downloaded from Zenodo record 20703646 and
#' run as a custom classifier. It is deprecated and will be removed in the next
#' release; its labels differ from the final 3.0.
#'
#' @return A data.frame with columns `model`, `precision`, `size_mb` (approximate
#'   download), `url` (NA when the Python package downloads it), `md5` (NA when
#'   unknown), `classifier_name` (the name to use in the config; `NA` for the stock
#'   models) and `needs_python` (needs the environment of `pam_birdnet_setup()`).
#' @examples
#' pam_birdnet_models()
#' @export
pam_birdnet_models <- function() {
  zen <- "https://zenodo.org/records/20703646/files/"
  v3 <- "BirdNET+_V3.0-preview3.1_Global_11K_"
  data.frame(
    model = c("birdnet_v3.0", "birdnet_v3.0",
              "birdnet_v3.0_preview", "birdnet_v3.0_preview", "birdnet_v3.0_preview",
              "birdnet_v2.4", "birdnet_v2.4", "birdnet_v2.4"),
    precision = c("fp32", "fp16", "fp16_pruned", "fp16", "fp32", "int8", "fp16", "fp32"),
    size_mb = c(350, 170, 70.5, 270.5, 540.5, 46, 53, 77),
    url = c(NA_character_, NA_character_,
            paste0(zen, v3, "FP16_pruned.tflite?download=1"),
            paste0(zen, v3, "FP16.tflite?download=1"),
            paste0(zen, v3, "FP32.tflite?download=1"),
            NA_character_, NA_character_, NA_character_),
    md5 = c(NA_character_, NA_character_,
            "8bf01e90e2ddf043fc3c161bb0fbbb9e",
            "f44dcd9b86294f0a0300098f348cf1b2",
            "d7fe09a7d7ffd786e470e655c55b95f6",
            NA_character_, NA_character_, NA_character_),
    classifier_name = c(NA_character_, NA_character_,
                        paste0(v3, "FP16_pruned"), paste0(v3, "FP16"), paste0(v3, "FP32"),
                        NA_character_, NA_character_, NA_character_),
    needs_python = c(TRUE, TRUE, FALSE, FALSE, FALSE, TRUE, TRUE, TRUE),
    stringsAsFactors = FALSE)
}

#' Label languages of the official BirdNET 3.0 model (internal)
#'
#' Same list as `birdnet.VALID_MODEL_LANGUAGES_V3_0` in the Python package
#' (1.7); the 2.4 model has a different list.
#'
#' @return Character vector of language codes.
#' @keywords internal
#' @noRd
pam_birdnet_v3_languages <- function() {
  c("bg", "ca", "cs", "cy", "da", "de", "en_us", "es", "es_ec", "es_es", "es_mx",
    "fa", "fi", "fr", "hr", "ja", "lt", "nl", "no", "pl", "pt", "pt_pt", "ru",
    "sk", "sr", "sv", "tr", "uk", "zh")
}

#' Labels file of the BirdNET+ V3.0 preview (internal)
#'
#' @return A list with the Zenodo `url` and `md5` of the labels CSV.
#' @keywords internal
#' @noRd
pam_birdnet_v3_labels <- function() {
  list(url = paste0("https://zenodo.org/records/20703646/files/",
                    "BirdNET+_V3.0-preview3.1_Global_11K_Labels.csv?download=1"),
       md5 = "21ccf9e984a955bfc2d5c52faab6a6ea")
}

#' Download one file and check its checksum (internal)
#'
#' Downloads to a temporary file next to `dest` and moves it into place only when
#' the checksum matches, so a failed or corrupt download never leaves a file that
#' looks complete.
#'
#' @param url Source address (`file://` works too).
#' @param dest Final path.
#' @param md5 Expected md5 sum, or NA to skip the check.
#' @return `dest`, invisibly. Aborts when the download fails or the sum differs.
#' @keywords internal
#' @noRd
pam_download_file <- function(url, dest, md5 = NA_character_, quiet = TRUE) {
  dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
  part <- paste0(dest, ".part")
  on.exit(unlink(part), add = TRUE)
  old <- options(timeout = max(3600, getOption("timeout")))
  on.exit(options(old), add = TRUE)
  status <- tryCatch(
    utils::download.file(url, part, mode = "wb", quiet = quiet),
    error = function(e) {
      rlang::abort(c(sprintf("Download failed: %s", basename(dest)),
                     x = conditionMessage(e), i = url))
    })
  if (!identical(as.integer(status), 0L) || !file.exists(part)) {
    rlang::abort(c(sprintf("Download failed: %s", basename(dest)), i = url))
  }
  if (!is.na(md5)) {
    got <- unname(tools::md5sum(part))
    if (!identical(tolower(got), tolower(md5))) {
      rlang::abort(c(sprintf("Checksum mismatch for %s (the file was not kept).", basename(dest)),
                     x = sprintf("expected %s, got %s", md5, got),
                     i = "Download it again; if it keeps failing the source file may have changed."))
    }
  }
  if (file.exists(dest)) unlink(dest)
  if (!file.rename(part, dest)) {
    file.copy(part, dest)
  }
  invisible(dest)
}

#' Convert the BirdNET+ V3.0 labels CSV to a labels text file (internal)
#'
#' The CSV (`;` separated, columns `idx`, `id`, `sci_name`, `com_name`, ...) is
#' written as one `Scientific name_Common name` line per class, in model output
#' order, which is the labels format of the `birdnet` package.
#'
#' @param csv_file Path of the labels CSV.
#' @param txt_file Labels file to write.
#' @return `txt_file`, invisibly.
#' @keywords internal
#' @noRd
pam_birdnet_labels_csv_to_txt <- function(csv_file, txt_file) {
  lab <- data.table::fread(csv_file, sep = ";", encoding = "UTF-8", data.table = FALSE)
  need <- c("sci_name", "com_name")
  if (!all(need %in% names(lab))) {
    rlang::abort(sprintf("Labels CSV has columns %s; expected %s",
                         paste(names(lab), collapse = ", "), paste(need, collapse = ", ")))
  }
  if ("idx" %in% names(lab)) lab <- lab[order(lab$idx), , drop = FALSE]
  con <- file(txt_file, open = "wb")
  on.exit(close(con), add = TRUE)
  writeBin(charToRaw(enc2utf8(paste0(paste0(lab$sci_name, "_", lab$com_name), "\n", collapse = ""))), con)
  invisible(txt_file)
}

#' Download a BirdNET model
#'
#' Fetches a BirdNET model into a folder of your choice so Stage 3 can use it.
#' Three models are offered (see `pam_birdnet_models()`):
#' \itemize{
#'   \item `"birdnet_v3.0"`: the official BirdNET 3.0 (11,725 classes, Apache-2.0).
#'     The Python `birdnet` package downloads it into `<dest>`, so it needs the
#'     environment of `pam_birdnet_setup("inference")`. Use it with
#'     `birdnet$model: birdnet_v3.0` and the same `birdnet$model_dir`.
#'   \item `"birdnet_v2.4"`: the stock BirdNET v2.4 model, downloaded the same way
#'     (Zenodo record 15050749). Use it with `birdnet$model: birdnet_v2.4`.
#'   \item `"birdnet_v3.0_preview"` (deprecated): BirdNET+ V3.0 preview 3.1, global,
#'     11K species. The model and its labels are downloaded from Zenodo (record
#'     20703646), the checksum is verified, and the labels CSV is converted to the
#'     `<name>_Labels.txt` file Stage 3 expects. Use it as a custom classifier:
#'     `birdnet$model: custom`, `birdnet$model_dir` and `birdnet$classifier_name`
#'     (the name this function returns). It will be removed in the next release,
#'     and its labels differ from the final 3.0.
#' }
#' Nothing is written outside `dest`.
#'
#' @param model `"birdnet_v3.0"`, `"birdnet_v2.4"` or `"birdnet_v3.0_preview"`.
#' @param precision Model precision. v3.0: `"fp32"` (about 350 MB, default) or
#'   `"fp16"` (about 170 MB). v2.4: `"fp32"` (default), `"fp16"` or `"int8"`.
#'   v3.0 preview: `"fp16_pruned"` (70 MB, default), `"fp16"` or `"fp32"`.
#' @param dest Folder to download into (created if needed). Defaults to
#'   `cfg$birdnet$model_dir`; there is no other default.
#' @param cfg Optional `pam_config` object, used only for `dest`.
#' @param overwrite If TRUE, replace files that already exist (preview only).
#' @param dry_run If TRUE, only show what would be downloaded.
#' @param labels_lang Label language of the stock models (default `"en_us"`; the
#'   v3.0 list differs from the v2.4 list).
#' @param library Interpreter the model will run on: `"onnx"` (the default for
#'   `"birdnet_v3.0"`, which then downloads the ONNX file), `"tflite"` or
#'   `"litert"` (the TFLite file; the default and only choice for 2.4). Defaults to
#'   `cfg$birdnet$library` when `cfg` sets it.
#' @return Invisibly, a list: `model`, `precision`, `dest`, `files`,
#'   `classifier_name` (preview only; `NA` otherwise) and `config` (the `birdnet`
#'   settings to use). In an interactive session you are asked to confirm before
#'   anything is downloaded.
#' @details Species lists, thresholds and validations made with the 2.4 model or
#'   with the preview do not carry over to the official 3.0: it has other classes
#'   in another order, and its scores are not on the 2.4 scale, so redo the
#'   confidence calibration (Stage 5c) when you change models. `pam_species_list()`
#'   still uses the BirdNET 2.4 location model. The preview files are hosted by the
#'   BirdNET team on Zenodo and may change; a changed file fails the checksum and
#'   is not installed.
#' @examples
#' pam_birdnet_models()
#' \dontrun{
#' # plan only
#' pam_birdnet_download("birdnet_v3.0", dest = "D:/my_project/models", dry_run = TRUE)
#'
#' cfg <- pam_config_read("D:/my_project/config/config.yml")
#' pam_birdnet_download("birdnet_v3.0", cfg = cfg)
#' pam_birdnet_download("birdnet_v2.4", cfg = cfg)
#' }
#' @export
pam_birdnet_download <- function(model = c("birdnet_v3.0", "birdnet_v2.4", "birdnet_v3.0_preview"),
                                 precision = NULL, dest = NULL, cfg = NULL,
                                 overwrite = FALSE, dry_run = FALSE,
                                 labels_lang = "en_us", library = NULL) {
  model <- match.arg(model)
  preview <- identical(model, "birdnet_v3.0_preview")
  stock_version <- c(birdnet_v3.0 = "3.0", birdnet_v2.4 = "2.4")[model]
  cat_models <- pam_birdnet_models()
  cat_models <- cat_models[cat_models$model == model, , drop = FALSE]
  if (is.null(precision)) {
    precision <- if (identical(model, "birdnet_v2.4")) "fp32" else cat_models$precision[1L]
  }
  if (length(precision) != 1L || !precision %in% cat_models$precision) {
    rlang::abort(sprintf("precision for %s must be one of: %s", model,
                         paste(cat_models$precision, collapse = ", ")))
  }
  row <- cat_models[cat_models$precision == precision, , drop = FALSE]
  if (identical(model, "birdnet_v3.0") && !labels_lang %in% pam_birdnet_v3_languages()) {
    rlang::abort(sprintf("labels_lang \"%s\" is not offered for BirdNET 3.0; use one of: %s",
                         labels_lang, paste(pam_birdnet_v3_languages(), collapse = ", ")))
  }

  if (is.null(library) && !is.null(cfg$birdnet$library)) library <- cfg$birdnet$library
  if (!is.null(library) && (length(library) != 1L || !library %in% c("tflite", "litert", "onnx"))) {
    rlang::abort("library must be \"tflite\", \"litert\" or \"onnx\"")
  }
  if (identical(library, "onnx") && !identical(model, "birdnet_v3.0")) {
    rlang::abort("library \"onnx\" is only for the official BirdNET 3.0 (model \"birdnet_v3.0\").")
  }
  # the official 3.0 model runs on ONNX unless the config asks for a TFLite interpreter
  if (identical(model, "birdnet_v3.0") && is.null(library)) library <- "onnx"
  backend_dir <- if (identical(library, "onnx")) "onnx" else "tf"

  if (is.null(dest) && !is.null(cfg) && !is.null(cfg$birdnet$model_dir)) {
    dest <- cfg$birdnet$model_dir
    if (!fs::is_absolute_path(dest)) dest <- as.character(fs::path(pam_project_root(cfg), dest))
  }
  if (is.null(dest) || length(dest) != 1L || is.na(dest) || !nzchar(dest)) {
    rlang::abort(c("`dest` is needed: the folder to download the model into.",
                   i = "For example: pam_birdnet_download(\"birdnet_v3.0\", dest = \"D:/my_project/models\"), or pass `cfg`."))
  }
  if (preview) {
    rlang::warn(c("\"birdnet_v3.0_preview\" is deprecated and will be removed in the next pamline release.",
                  i = "Use the official model: pam_birdnet_download(\"birdnet_v3.0\"). Its labels differ from the preview's, so species lists, thresholds and validations made with the preview do not carry over."),
                class = "pamline_deprecated")
  }

  size_mb <- row$size_mb + if (preview) 1 else 0
  plan <- list(model = model, precision = precision, dest = dest,
               files = if (preview) c(paste0(row$classifier_name, ".tflite"),
                                      paste0(row$classifier_name, "_Labels.txt")) else
                 sprintf("acoustic-models/v%s/%s (downloaded by the birdnet package)", stock_version, backend_dir),
               classifier_name = if (preview) row$classifier_name else NA_character_,
               config = if (preview) {
                 list(model = "custom", model_dir = dest, classifier_name = row$classifier_name)
               } else {
                 list(model = model, model_dir = dest, precision = precision, lang = labels_lang)
               })
  cli::cli_alert_info("{model} ({precision}): about {round(size_mb)} MB into {dest}")
  if (dry_run) {
    for (f in plan$files) cli::cli_alert_info("would download: {f}")
    return(invisible(plan))
  }
  if (rlang::is_interactive()) {
    answer <- utils::askYesNo(sprintf("Download %s (about %d MB) into %s?", model,
                                      round(size_mb), dest), default = FALSE)
    if (!isTRUE(answer)) {
      rlang::inform("Nothing was downloaded.")
      return(invisible(plan))
    }
  }
  dir.create(dest, recursive = TRUE, showWarnings = FALSE)

  if (preview) {
    model_file <- file.path(dest, plan$files[1L])
    labels_file <- file.path(dest, plan$files[2L])
    have <- file.exists(model_file) &&
      identical(tolower(unname(tools::md5sum(model_file))), row$md5)
    if (file.exists(model_file) && !have && !overwrite) {
      rlang::abort(c(sprintf("%s exists but its checksum differs.", plan$files[1L]),
                     i = "Use overwrite = TRUE to replace it."))
    }
    if (have && !overwrite) {
      cli::cli_alert_success("already downloaded: {plan$files[1L]}")
    } else {
      cli::cli_alert_info("downloading {plan$files[1L]}")
      pam_download_file(row$url, model_file, row$md5, quiet = !rlang::is_interactive())
    }
    if (file.exists(labels_file) && !overwrite) {
      cli::cli_alert_success("already present: {plan$files[2L]}")
    } else {
      lab <- pam_birdnet_v3_labels()
      csv <- tempfile(fileext = ".csv")
      on.exit(unlink(csv), add = TRUE)
      pam_download_file(lab$url, csv, lab$md5, quiet = TRUE)
      pam_birdnet_labels_csv_to_txt(csv, labels_file)
      cli::cli_alert_success("wrote {plan$files[2L]}")
    }
  } else {
    py <- pam_birdnet_python_path(pam_birdnet_env_dir("inference"))
    script <- pam_birdnet_py_script()
    if (!file.exists(py)) {
      rlang::abort(c("The BirdNET Python environment was not found.",
                     i = "Run pam_birdnet_setup('inference') first, then try again."))
    }
    if (!nzchar(script) || !file.exists(script)) {
      rlang::abort("pam_birdnet_predict.py was not found in the pamline installation.")
    }
    log_file <- tempfile(fileext = ".log")
    on.exit(unlink(log_file), add = TRUE)
    status <- pam_run_command(py, c(script, "--stock", "--download", "--version", stock_version,
                                    "--precision", precision, "--lang", labels_lang,
                                    "--library", pam_or(library, "tflite"),
                                    "--app-data", dest), log_file)
    out <- if (file.exists(log_file)) readLines(log_file, warn = FALSE) else character()
    hit <- grep("^PAMDOWNLOAD ", out, value = TRUE)
    if (!identical(status, 0L) || !length(hit)) {
      rlang::abort(c(sprintf("BirdNET v%s could not be downloaded.", stock_version),
                     i = paste(utils::tail(out, 12L), collapse = "\n")))
    }
    plan$files <- sub("^PAMDOWNLOAD model=", "", hit[1L])
    cli::cli_alert_success("downloaded {plan$files}")
  }

  cli::cli_alert_info("Set in config.yml (birdnet section):")
  for (k in names(plan$config)) cat(sprintf("  %s: \"%s\"\n", k, plan$config[[k]]))
  invisible(plan)
}
