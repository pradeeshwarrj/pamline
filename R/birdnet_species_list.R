#' Weeks of the year to ask BirdNET's location model about (internal)
#'
#' BirdNET's location model uses 48 weeks a year, four for each month. Months
#' are turned into their four weeks. Pure function.
#'
#' @param months Months, 1 to 12, or NULL.
#' @param weeks Weeks, 1 to 48, or NULL.
#' @return NULL (the whole year) or a sorted integer vector of weeks.
#' @keywords internal
#' @noRd
pam_species_weeks <- function(months = NULL, weeks = NULL) {
  if (!is.null(months) && !is.null(weeks)) {
    rlang::abort("Give `months` or `weeks`, not both.")
  }
  whole <- function(x, what, lo, hi) {
    if (!is.numeric(x) || anyNA(x) || any(x != round(x)) || any(x < lo | x > hi)) {
      rlang::abort(sprintf("`%s` must be whole numbers from %d to %d.", what, lo, hi))
    }
    as.integer(x)
  }
  if (!is.null(months)) {
    months <- unique(whole(months, "months", 1L, 12L))
    return(sort(unique(as.integer(outer(1:4, (months - 1L) * 4L, "+")))))
  }
  if (!is.null(weeks)) return(sort(unique(whole(weeks, "weeks", 1L, 48L))))
  NULL
}

#' Places to ask BirdNET's location model about (internal)
#'
#' Rounds to 0.01 degrees (about 1 km), drops places without usable
#' coordinates and repeated places. Pure function.
#'
#' @param latitude,longitude Numeric vectors of the same length.
#' @return A data.frame with `latitude` and `longitude`; the number of rows left
#'   out because their coordinates were missing or out of range is in the
#'   attribute `dropped`.
#' @keywords internal
#' @noRd
pam_species_points <- function(latitude, longitude) {
  if (!is.numeric(latitude) && !all(is.na(latitude))) rlang::abort("`latitude` must be numbers.")
  if (!is.numeric(longitude) && !all(is.na(longitude))) rlang::abort("`longitude` must be numbers.")
  if (length(latitude) != length(longitude)) {
    rlang::abort("`latitude` and `longitude` must have the same length.")
  }
  ok <- !is.na(latitude) & !is.na(longitude) &
    latitude >= -90 & latitude <= 90 & longitude >= -180 & longitude <= 180
  pts <- unique(data.frame(latitude = round(as.numeric(latitude[ok]), 2),
                           longitude = round(as.numeric(longitude[ok]), 2)))
  rownames(pts) <- NULL
  attr(pts, "dropped") <- sum(!ok)
  pts
}

#' Split BirdNET species labels into scientific and common names (internal)
#'
#' @param x Labels such as `"Gracula religiosa_Common Hill Myna"`.
#' @return A data.frame with `scientific_name` and `common_name`.
#' @keywords internal
#' @noRd
pam_species_split_label <- function(x) {
  x <- as.character(x)
  data.frame(scientific_name = sub("_.*$", "", x),
             common_name = ifelse(grepl("_", x, fixed = TRUE), sub("^[^_]*_", "", x), NA_character_),
             stringsAsFactors = FALSE)
}

#' Read the table the Python script wrote (internal)
#'
#' @param file CSV with `species`, `probability`, `n_points`.
#' @return A data.table sorted by decreasing probability.
#' @keywords internal
#' @noRd
pam_species_parse <- function(file) {
  tab <- data.table::fread(file, encoding = "UTF-8")
  if (!all(c("species", "probability", "n_points") %in% names(tab))) {
    rlang::abort("The species table has no `species`, `probability` and `n_points` columns.")
  }
  nm <- pam_species_split_label(tab$species)
  out <- data.table::data.table(scientific_name = nm$scientific_name, common_name = nm$common_name,
                                species = tab$species, probability = tab$probability,
                                n_points = as.integer(tab$n_points))
  out[order(-out$probability, out$scientific_name)]
}

#' Read a species list file (internal)
#'
#' Either a CSV with a `scientific_name` column (what [pam_species_list()] writes
#' with `write = TRUE`) or a text file with one name per line. Blank lines and
#' lines starting with `#` are ignored, and quotes around names are removed.
#' Names can be scientific names, common names or BirdNET labels.
#'
#' @param path Path of the file.
#' @return A character vector of names (never empty).
#' @keywords internal
#' @noRd
pam_read_species_list_file <- function(path) {
  lines <- readLines(path, warn = FALSE, encoding = "UTF-8")
  lines <- sub(paste0("^", intToUtf8(0xFEFF)), "", lines)
  lines <- trimws(lines)
  lines <- lines[nzchar(lines) & !startsWith(lines, "#")]
  names_out <- character()
  if (length(lines)) {
    head <- tolower(trimws(gsub("\"", "", strsplit(lines[1L], ",", fixed = TRUE)[[1L]])))
    if ("scientific_name" %in% head) {
      # sep is given: a one-column file with spaces in the names would be split at the spaces
      tab <- data.table::fread(text = paste(lines, collapse = "\n"), sep = ",", header = TRUE,
                               encoding = "UTF-8")
      names_out <- as.character(tab[["scientific_name"]])
    } else {
      names_out <- gsub("^\"|\"$", "", lines)
    }
  }
  names_out <- unique(trimws(names_out[!is.na(names_out)]))
  names_out <- names_out[nzchar(names_out)]
  if (!length(names_out)) {
    rlang::abort(c(sprintf("The species list file has no species: %s", path),
                   i = "An empty list would remove every detection. Delete the setting instead."))
  }
  names_out
}

#' Species expected at a place and time of year
#'
#' Makes a species list for a study area with BirdNET's location model, the
#' same model the BirdNET Analyzer uses for its species list: for a latitude,
#' longitude and week it gives the chance that each species of the BirdNET v2.4
#' list occurs there. Species at or above `threshold` are listed. The list can
#' be used to keep only the species that can occur in the study area when the
#' detections are cleaned (see `processing: species_list_file` in the config and
#' [pam_process_detections()]).
#'
#' @param cfg A `pam_config` object, or NULL. Without `latitude` and `longitude`,
#'   the places are the coordinates of all deployments in the deployment sheet
#'   (see [pam_read_deployments()]). It also gives the model folder and the
#'   Python environment (`birdnet: model_dir`, `birdnet: python_env`) and the
#'   place for `write = TRUE`.
#' @param latitude,longitude Decimal degrees; vectors for several places. They
#'   are rounded to 0.01 degrees and repeated places are used once.
#' @param months Months of the year, 1 to 12 (for example `3:5`), or NULL.
#' @param weeks Weeks of the year, 1 to 48 (four per month), or NULL. Give
#'   `months` or `weeks`, not both. NULL for both means the whole year.
#' @param threshold The smallest chance, 0 to 1, for a species to be listed.
#'   The default 0.03 is the BirdNET Analyzer's default. A lower value lists more
#'   species.
#' @param model_dir Folder where the BirdNET package keeps its models. The
#'   location model (about 46 MB) is downloaded there the first time. Defaults
#'   to `birdnet: model_dir` of `cfg`, else a folder in pamline's user data
#'   directory.
#' @param lang Language of the common names. Default `"en_us"`.
#' @param write If TRUE (needs `cfg`), write `species_list.csv` and
#'   `species_list.json` (the places, weeks, threshold and model version) to the
#'   metadata folder.
#' @param python_env Folder of the Python environment with BirdNET. Defaults to
#'   `birdnet: python_env` of `cfg`, else pamline's inference environment (see
#'   [pam_birdnet_setup()]).
#' @return A data.table with `scientific_name`, `common_name`, `species` (the
#'   BirdNET label), `probability` (the highest chance over all places and
#'   weeks) and `n_points` (in how many places the species reached the
#'   threshold), sorted by decreasing probability. The attributes `points`,
#'   `weeks` and `threshold` record how it was made.
#' @details A location model estimates where species occur; it is not a
#'   checklist. Check the list against what you know of the study area. The model
#'   knows the species of BirdNET v2.4. A custom classifier or BirdNET+ V3.0 can
#'   use other names, so check that your species are on the list. Sounds that are
#'   not species (for example human voice or engine) are never on it.
#'
#'   **Compared with the BirdNET Analyzer.** The location model file that the
#'   BirdNET Python package downloads is the full-precision (32-bit) copy of the
#'   model; the BirdNET Analyzer ships a half-precision (16-bit) copy of the same
#'   model. The chances differ slightly (by 0.0002 on average, and by up to 0.02 for
#'   a single species, in a test at one place), so species whose chance is within
#'   about 0.005 of the `threshold` can be on one list and not on the other, and
#'   species with similar chances can swap places in the order. In that test (11.10
#'   N, 76.78 E, whole year, threshold 0.03) the Analyzer listed 272 species and
#'   `pam_species_list()` listed the same 272 and 5 more, whose chances were
#'   0.0304 to 0.0316. At other places or thresholds a borderline species can
#'   also be missing from the `pam_species_list()` list but on the Analyzer's.
#'
#'   Needs the BirdNET Python environment (see [pam_birdnet_setup()]) and, the
#'   first time, an internet connection.
#' @references Kahl, S., Wood, C. M., Eibl, M. and Klinck, H. (2021). BirdNET: A deep
#'   learning solution for avian diversity monitoring. *Ecological Informatics*, 61,
#'   101236. \doi{10.1016/j.ecoinf.2021.101236}
#' @examples
#' \dontrun{
#' # needs the BirdNET Python environment (pam_birdnet_setup("inference"))
#' # species for one place, in March to May
#' sp <- pam_species_list(latitude = 10.4, longitude = 77.0, months = 3:5)
#' head(sp)
#'
#' # species for all deployments of a project, the whole year
#' cfg <- pam_config_read("config/config.yml")
#' sp <- pam_species_list(cfg, write = TRUE)   # writes metadata/species_list.csv
#' # then set  processing: species_list_file: "metadata/species_list.csv"
#' }
#' @export
pam_species_list <- function(cfg = NULL, latitude = NULL, longitude = NULL,
                             months = NULL, weeks = NULL, threshold = 0.03,
                             model_dir = NULL, lang = "en_us", write = FALSE,
                             python_env = NULL) {
  if (!is.numeric(threshold) || length(threshold) != 1L || is.na(threshold) ||
      threshold < 0 || threshold > 1) {
    rlang::abort("`threshold` must be a single number from 0 to 1.")
  }
  if (isTRUE(write) && is.null(cfg)) rlang::abort("`write = TRUE` needs `cfg`, to know where to write.")
  wk <- pam_species_weeks(months, weeks)

  from_sheet <- is.null(latitude) && is.null(longitude)
  if (from_sheet) {
    if (is.null(cfg)) rlang::abort("Give `latitude` and `longitude`, or `cfg` to use the deployment sheet.")
    dep <- pam_read_deployments(cfg)
    pts <- pam_species_points(dep$latitude, dep$longitude)
  } else {
    if (is.null(latitude) || is.null(longitude)) rlang::abort("Give both `latitude` and `longitude`.")
    pts <- pam_species_points(latitude, longitude)
  }
  dropped <- attr(pts, "dropped")
  if (dropped > 0L) {
    cli::cli_alert_warning("{dropped} place{?s} without usable coordinates left out")
  }
  if (!nrow(pts)) {
    rlang::abort(c("There are no usable places (latitude -90 to 90, longitude -180 to 180).",
                   i = if (from_sheet) "Check the latitude and longitude columns of the deployment sheet."))
  }

  root <- if (!is.null(cfg)) pam_project_root(cfg) else NULL
  env_dir <- if (!is.null(python_env)) python_env
             else if (!is.null(cfg$birdnet$python_env)) pam_resolve_path(cfg$birdnet$python_env, root)
             else pam_birdnet_env_dir("inference")
  if (is.null(model_dir)) {
    model_dir <- if (!is.null(cfg$birdnet$model_dir)) pam_resolve_path(cfg$birdnet$model_dir, root)
                 else file.path(tools::R_user_dir("pamline", which = "data"), "models")
  }
  py <- pam_birdnet_python_path(env_dir)
  script <- pam_birdnet_species_script()
  if (!file.exists(py)) {
    rlang::abort(c("The BirdNET Python environment was not found.",
                   i = "Run pam_birdnet_setup('inference') first, then try again."))
  }
  if (!nzchar(script) || !file.exists(script)) {
    rlang::abort("pam_birdnet_species.py was not found in the pamline installation.")
  }

  have_model <- file.exists(file.path(model_dir, "geo-models", "v2.4", "tf", "model-fp32.tflite"))
  if (!have_model) {
    cli::cli_alert_info("BirdNET's location model (about 46 MB) is downloaded once into {model_dir}")
    if (rlang::is_interactive()) {
      answer <- utils::askYesNo("Download it now?", default = TRUE)
      if (!isTRUE(answer)) {
        rlang::inform("Nothing was downloaded.")
        return(invisible(NULL))
      }
    }
  }
  dir.create(model_dir, recursive = TRUE, showWarnings = FALSE)

  pts_file <- tempfile(fileext = ".csv"); out_file <- tempfile(fileext = ".csv")
  log_file <- tempfile(fileext = ".log")
  on.exit(unlink(c(pts_file, out_file, log_file)), add = TRUE)
  data.table::fwrite(pts, pts_file)
  args <- c(script, "--points-file", pts_file, "--weeks", paste(wk, collapse = ","),
            "--threshold", pam_fmt_num(threshold), "--lang", lang, "--app-data", model_dir,
            "--out", out_file)
  status <- pam_run_command(py, args, log_file)
  out <- if (file.exists(log_file)) readLines(log_file, warn = FALSE) else character()
  if (!identical(status, 0L) || !file.exists(out_file)) {
    problem <- grep("^error:", out, value = TRUE)
    rlang::abort(c("BirdNET's location model could not be run.",
                   i = if (length(problem)) paste(problem, collapse = "\n")
                       else paste(utils::tail(out, 12L), collapse = "\n")))
  }

  res <- pam_species_parse(out_file)
  data.table::setattr(res, "points", pts)
  data.table::setattr(res, "weeks", wk)
  data.table::setattr(res, "threshold", threshold)
  data.table::setattr(res, "lang", lang)
  when <- if (is.null(wk)) "whole year" else paste0(length(wk), " weeks")
  cli::cli_alert_success("{nrow(res)} species at {nrow(pts)} place{?s} ({when}, threshold {threshold})")

  if (isTRUE(write)) {
    meta <- cfg$paths$metadata
    dir.create(meta, recursive = TRUE, showWarnings = FALSE)
    data.table::fwrite(res, file.path(meta, "species_list.csv"))
    jsonlite::write_json(
      list(points = pts, weeks = if (is.null(wk)) "year" else wk, threshold = threshold,
           lang = lang, model = "BirdNET geo model v2.4",
           created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
           n_species = nrow(res), pamline = as.character(utils::packageVersion("pamline"))),
      file.path(meta, "species_list.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
    cli::cli_alert_success("wrote {file.path(meta, 'species_list.csv')}")
    pam_log("INFO", sprintf("species list: %d species at %d places", nrow(res), nrow(pts)),
            "species_list", cfg$paths$logs)
  }
  res
}

#' Path of the Python script for the location model (internal)
#'
#' @return Path to `pam_birdnet_species.py` (empty string if not found).
#' @keywords internal
#' @noRd
pam_birdnet_species_script <- function() {
  system.file("python", "pam_birdnet_species.py", package = "pamline")
}
