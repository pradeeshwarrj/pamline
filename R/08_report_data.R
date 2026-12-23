# Stage 8: Data behind the report
# Tables that describe the run itself (methods, data quality, cleaning), one
# row per species, the reliability tables, and the key findings in words.

utils::globalVariables(c("item", "level", "check", "median_score", "first_seen", "last_seen",
                         "days_detected", "days_recorded", "share", "i.common_name", "i.n_judged",
                         "i.precision_est", "i.ci_low", "i.ci_high", "i.threshold", "i.status",
                         "i.days_recorded", "review_status", "kept", "removed", "density",
                         "reliable", "n_files", "i.true_common"))

#' Sections of the report, in order (internal)
#' @keywords internal
#' @noRd
pam_report_sections <- function() {
  c("findings", "effort", "species", "sites", "activity", "reliability", "occupancy",
    "soundscape", "methods")
}

#' Number as text for a sentence (internal)
#' @keywords internal
#' @noRd
pam_rep_num <- function(x, digits = 0L) {
  trimws(formatC(round(x, digits), format = "f", digits = digits, big.mark = ","))
}

#' Recording time in words (internal)
#' @keywords internal
#' @noRd
pam_rep_hours <- function(h) {
  if (h < 1) paste(pam_rep_num(h * 60, if (h < 1 / 6) 1L else 0L), "minutes") else
    paste(pam_rep_num(h, if (h < 10) 1L else 0L), "hours")
}

#' "1 site", "2 sites" (internal)
#' @keywords internal
#' @noRd
pam_rep_n <- function(n, one, many = paste0(one, "s")) paste(pam_rep_num(n), if (n == 1) one else many)

#' Read a table of the run if it exists (internal)
#' @keywords internal
#' @noRd
pam_rep_read <- function(...) {
  path <- file.path(...)
  if (!length(path) || !file.exists(path)) return(NULL)
  x <- tryCatch(suppressWarnings(data.table::fread(path)), error = function(e) NULL)
  if (is.null(x) || !nrow(x)) NULL else x
}

#' Precision per threshold, also from earlier versions (internal)
#'
#' `precision_by_threshold.csv` written before pamline 1.4.0 has no interval and
#' no number of judged clips. The clips are counted from the table per
#' confidence band; the interval stays empty.
#' @param x `precision_by_threshold.csv`, or NULL.
#' @param cells `precision_by_cell.csv`, or NULL.
#' @return `x` with the columns `n_judged`, `ci_low` and `ci_high`.
#' @keywords internal
#' @noRd
pam_rep_by_threshold <- function(x, cells = NULL) {
  if (is.null(x) || !all(c("scientific_name", "min_confidence", "precision_est") %in% names(x))) return(NULL)
  for (cn in setdiff(c("ci_low", "ci_high"), names(x))) data.table::set(x, j = cn, value = NA_real_)
  if (!"n_judged" %in% names(x)) {
    data.table::set(x, j = "n_judged", value = NA_integer_)
    if (!is.null(cells) && all(c("scientific_name", "n_judged") %in% names(cells))) {
      n <- cells[, .(n = sum(n_judged, na.rm = TRUE)), by = scientific_name]
      n <- rbind(n, data.table::data.table(scientific_name = "ALL", n = sum(n$n)))
      # the cells cover every band, so their sum belongs to the lowest threshold only
      low <- which(x$min_confidence == min(x$min_confidence))
      data.table::set(x, low, "n_judged", as.integer(n$n[match(x$scientific_name[low], n$scientific_name)]))
    }
  }
  x[]
}

#' Common name of each species (internal)
#' @param species Labels such as "Myophonus horsfieldii_Malabar Whistling-Thrush".
#' @keywords internal
#' @noRd
pam_rep_common <- function(species) ifelse(grepl("_", species), sub("^[^_]*_", "", species), species)

#' Steps from raw detections to kept events (internal)
#' @param steps `processing_steps.csv`.
#' @return A data.table `step`, `removed`, `kept`; steps that removed nothing
#'   are left out.
#' @keywords internal
#' @noRd
pam_report_funnel <- function(steps) {
  if (is.null(steps) || !all(c("rule", "n_before", "n_removed") %in% names(steps))) return(NULL)
  merged <- grepl("^merged", steps$rule)
  rows <- steps[!merged & n_removed > 0]
  out <- data.table::data.table(step = "Raw detections", removed = 0, kept = steps$n_before[1L])
  if (nrow(rows)) {
    out <- rbind(out, data.table::data.table(
      step = paste0(toupper(substr(rows$rule, 1, 1)), substring(rows$rule, 2)),
      removed = rows$n_removed, kept = rows$n_before - rows$n_removed))
  }
  if (any(merged)) {
    m <- steps[merged][1L]
    out <- rbind(out, data.table::data.table(step = "Merged into events", removed = 0,
                                             kept = m$n_before - m$n_removed))
  }
  out[]
}

#' Data quality checks (internal)
#' @param cfg A `pam_config` object.
#' @param master The master table.
#' @param effort Table from [pam_daily_effort()].
#' @return A data.table `check`, `value`, `level` ("ok", "note" or "problem").
#' @keywords internal
#' @noRd
pam_report_quality <- function(cfg, master, effort) {
  if (is.null(master)) return(NULL)
  has <- function(cn) cn %in% names(master)
  count <- function(cn, value = TRUE) if (has(cn)) sum(master[[cn]] %in% value) else NA_integer_
  row <- function(check, n, text = pam_rep_n(n, "file"), bad = "note") {
    if (is.na(n)) return(NULL)
    data.table::data.table(check = check, value = text, level = if (n > 0) bad else "ok")
  }
  used <- if (has("qc_pass") && has("in_deployment")) sum(master$qc_pass %in% TRUE & master$in_deployment %in% TRUE) else NA
  out <- list(
    data.table::data.table(check = "Files scanned", level = "ok",
                           value = sprintf("%s%s", pam_rep_num(nrow(master)),
                                           if (is.na(used)) "" else sprintf(" (%s used)", pam_rep_num(used)))),
    row("Unreadable", count("readable", FALSE), bad = "problem"),
    row("Truncated", count("truncated"), bad = "problem"),
    row("Shorter than the usual length", count("short")),
    row("Duplicates", count("duplicate"), bad = "problem"),
    row("File name not understood", count("valid_name", FALSE), bad = "problem"),
    row("Outside every deployment", count("in_deployment", FALSE), bad = "problem"),
    if (has("gap_before")) row("Gaps between recordings", count("gap_before"), pam_rep_n(count("gap_before"), "gap")))
  check_file <- file.path(pam_or(cfg$paths$outputs, ""), "deployment_check.csv")
  if (file.exists(check_file)) {
    d <- pam_rep_read(check_file)
    err <- if (is.null(d)) 0L else sum(tolower(d$severity) == "error")
    wrn <- if (is.null(d)) 0L else sum(tolower(d$severity) == "warning")
    out <- c(out, list(data.table::data.table(
      check = "Deployment sheet",
      value = if (err + wrn == 0L) "no problems found" else
        paste(pam_rep_n(err, "error"), "and", pam_rep_n(wrn, "warning")),
      level = if (err) "problem" else if (wrn) "note" else "ok")))
  }
  if (!is.null(effort) && nrow(effort) && "sufficient" %in% names(effort)) {
    n <- sum(!effort$sufficient)
    out <- c(out, list(row("Site-days with too little recording", n, pam_rep_n(n, "day"))))
  }
  data.table::rbindlist(out, use.names = TRUE)[]
}

#' One row per species with everything known about it (internal)
#' @param det Cleaned detections with `site_id` and `detection_date`.
#' @param by_threshold `precision_by_threshold.csv`, or NULL.
#' @param thresholds Table with `scientific_name` and `threshold`, or NULL.
#' @param support Table `still_to_review.csv`, or NULL.
#' @return A data.table, most detected species first.
#' @keywords internal
#' @noRd
pam_report_species <- function(det, by_threshold = NULL, thresholds = NULL, support = NULL) {
  if (is.null(det) || !nrow(det)) return(NULL)
  d <- data.table::copy(det)
  if (!"scientific_name" %in% names(d)) d[, scientific_name := sub("_.*$", "", species)]
  if (!"common_name" %in% names(d)) d[, common_name := pam_rep_common(species)]
  if (!"site_id" %in% names(d)) d[, site_id := as.character(grid)]
  day <- if ("detection_date" %in% names(d)) as.Date(d$detection_date) else if ("detection_datetime" %in% names(d)) {
    as.Date(substr(as.character(d$detection_datetime), 1L, 10L))
  } else rep(as.Date(NA), nrow(d))
  d[, day := day]
  if (!"confidence" %in% names(d)) d[, confidence := NA_real_]
  out <- d[, .(common_name = common_name[1L], events = .N, sites = data.table::uniqueN(site_id),
               first_seen = min(day), last_seen = max(day),
               median_score = stats::median(as.numeric(confidence))), by = scientific_name]
  out[, `:=`(n_judged = NA_integer_, precision_est = NA_real_, ci_low = NA_real_, ci_high = NA_real_,
             threshold = NA_real_, review_status = NA_character_)]
  if (!is.null(by_threshold) && all(c("scientific_name", "min_confidence", "n_judged", "precision_est") %in%
                                    names(by_threshold))) {
    p <- by_threshold[min_confidence == min(min_confidence)]
    for (cn in c("ci_low", "ci_high")) if (!cn %in% names(p)) p[, (cn) := NA_real_]
    out[p, `:=`(n_judged = as.integer(i.n_judged), precision_est = i.precision_est, ci_low = i.ci_low,
                ci_high = i.ci_high), on = "scientific_name"]
    if (!all(is.na(p$n_judged))) out[is.na(n_judged), n_judged := 0L]
  }
  if (!is.null(thresholds) && all(c("scientific_name", "threshold") %in% names(thresholds))) {
    out[unique(thresholds, by = "scientific_name"), threshold := as.numeric(i.threshold), on = "scientific_name"]
  }
  if (!is.null(support) && all(c("scientific_name", "status") %in% names(support))) {
    out[support, review_status := i.status, on = "scientific_name"]
  }
  data.table::setorder(out, -events, scientific_name)
  out[]
}

#' Share of recorded days with a detection, per species and site (internal)
#' @keywords internal
#' @noRd
pam_report_presence <- function(det, effort) {
  if (is.null(det) || !nrow(det) || is.null(effort) || !nrow(effort) ||
      !all(c("site_id", "detection_date", "scientific_name") %in% names(det))) return(NULL)
  days <- effort[, .(days_recorded = data.table::uniqueN(occasion_date)), by = site_id]
  out <- det[!is.na(site_id), .(days_detected = data.table::uniqueN(as.Date(detection_date))),
             by = .(scientific_name, site_id)]
  out[days, days_recorded := i.days_recorded, on = "site_id"]
  out[, share := pmin(1, days_detected / days_recorded)]
  out[!is.na(share)][]
}

#' How the run was made (internal)
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @return A data.table `section`, `item`, `value`.
#' @keywords internal
#' @noRd
pam_report_methods <- function(cfg, run_id) {
  bc <- cfg$birdnet; pc <- cfg$processing; vc <- cfg$validation
  text <- function(x) if (is.null(x) || !length(x) || all(is.na(x))) NA_character_ else paste(unlist(x), collapse = ", ")
  # the settings saved with the run say what was really used; the config may have changed since
  saved <- sort(list.files(file.path(cfg$paths$detections, run_id), "^run_settings_.*\\.yml$", full.names = TRUE))
  run <- if (length(saved)) tryCatch(yaml::read_yaml(saved[length(saved)]), error = function(e) NULL)
  s <- pam_or(run$settings, list())
  model <- if (identical(s$model_kind, "custom") || (is.null(s$model_kind) && identical(pam_or(bc$model, "custom"), "custom"))) {
    name <- text(pam_or(s$classifier_name, bc$classifier_name))
    # the stock BirdNET 2.4 files, used as a "custom" model from their own folder (pamline Desktop does this)
    if (identical(name, "audio-model") && grepl("birdnet[-_]v2[.]4", text(bc$model_dir), ignore.case = TRUE)) {
      "BirdNET 2.4"
    } else paste("custom classifier", name)
  } else sub("^birdnet_v", "BirdNET ", text(pam_or(s$classifier_name, bc$model)))
  list_file <- text(pc$species_list_file)
  rows <- list(
    c("Detection", "Model", model),
    c("Detection", "Model precision", text(pam_or(s$precision, bc$precision))),
    c("Detection", "Run with", if (is.null(run)) NA else
      paste0("birdnet ", text(run$birdnet_version), if (!is.null(s$library)) paste0(" (", s$library, ")"))),
    c("Detection", "Started", text(run$started)),
    c("Detection", "Lowest confidence stored", text(pam_or(s$min_confidence, bc$min_confidence))),
    c("Detection", "Overlap of windows (s)", text(pam_or(s$overlap_s, bc$overlap_s))),
    c("Detection", "Sensitivity", text(pam_or(s$sigmoid_sensitivity, bc$sigmoid_sensitivity))),
    c("Detection", "Audio used", text(bc$input)),
    c("Detection", "High-pass filter (Hz)", if (identical(bc$input, "filtered")) text(cfg$filter$highpass_hz) else NA),
    c("Cleaning", "Lowest confidence kept", text(pc$min_confidence)),
    c("Cleaning", "Thresholds per species", if (is.na(text(pc$species_thresholds_file))) "none" else basename(text(pc$species_thresholds_file))),
    c("Cleaning", "Species list", if (is.na(list_file)) "none" else basename(list_file)),
    c("Cleaning", "Windows merged into one event when closer than (s)", text(pc$merge_gap_s)),
    c("Validation", "Confidence bands", text(vc$bands)),
    c("Occupancy", "Detection threshold", text(cfg$occupancy$detection_threshold)),
    c("Occupancy", "Least recording per site and day (h)", text(cfg$occupancy$min_effort_hours)),
    c("Project", "Run", run_id),
    c("Project", "Time zone", text(cfg$filenames$timezone)),
    c("Project", "Software", paste0("pamline ", utils::packageVersion("pamline"), ", ", R.version.string)))
  out <- data.table::rbindlist(lapply(rows, function(r) {
    data.table::data.table(section = r[1L], item = r[2L], value = as.character(r[3L]))
  }))
  out[!is.na(value) & nzchar(value)][]
}

#' Clock time of sunrise and sunset (internal)
#'
#' Standard sunrise equation (sun's centre 0.833 degrees below the horizon);
#' good to a few minutes outside the polar regions.
#' @param lat,lon Position in degrees.
#' @param date Date.
#' @param tz Time zone of the clock.
#' @return `c(rise, set)` in hours, or NULL when the sun does not rise or set.
#' @keywords internal
#' @noRd
pam_sun_times <- function(lat, lon, date, tz) {
  if (anyNA(c(lat, lon)) || is.na(date)) return(NULL)
  rad <- pi / 180
  j <- round(as.numeric(date) + 2440587.5 - 2451545 + 0.5) - lon / 360    # mean solar noon, days since J2000
  m <- (357.5291 + 0.98560028 * j) %% 360
  ec <- 1.9148 * sin(m * rad) + 0.02 * sin(2 * m * rad) + 0.0003 * sin(3 * m * rad)
  l <- (m + ec + 282.9372) %% 360                       # ecliptic longitude
  noon <- 2451545 + j + 0.0053 * sin(m * rad) - 0.0069 * sin(2 * l * rad)
  dec <- asin(sin(l * rad) * sin(23.4397 * rad))
  h <- (sin(-0.833 * rad) - sin(lat * rad) * sin(dec)) / (cos(lat * rad) * cos(dec))
  if (abs(h) > 1) return(NULL)
  t <- as.POSIXct((noon + c(-1, 1) * acos(h) / rad / 360 - 2440587.5) * 86400, origin = "1970-01-01", tz = "UTC")
  as.numeric(format(t, "%H", tz = tz)) + as.numeric(format(t, "%M", tz = tz)) / 60
}

#' Everything the report needs besides the tables of the stages (internal)
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @param data List built by `pam_report_data()` so far.
#' @param species Optional species to restrict the species tables to.
#' @return A named list.
#' @keywords internal
#' @noRd
pam_report_details <- function(cfg, run_id, data, species = NULL) {
  vdir <- file.path(cfg$paths$detections, run_id, "validation")
  rd <- function(f) pam_rep_read(vdir, f)
  master <- pam_rep_read(cfg$paths$metadata, "audio_master.csv")
  tz <- pam_or(cfg$filenames$timezone, "Asia/Kolkata")
  det <- if (is.null(data$detections)) NULL else data.table::copy(data$detections)
  if (!is.null(det)) {
    if (!"scientific_name" %in% names(det)) det[, scientific_name := sub("_.*$", "", species)]
    if (!"common_name" %in% names(det)) det[, common_name := pam_rep_common(species)]
    sites <- if ("rel" %in% names(det) && length(cfg$paths$audio_standardized)) {
      tryCatch(pam_site_lookup(cfg), error = function(e) NULL)
    }
    if (!is.null(sites)) det[sites, site_id := i.site_id, on = "rel"] else det[, site_id := as.character(grid)]
    if (!is.null(species)) {
      found <- pam_select_species(det, species)
      if (length(found$missing)) {
        rlang::abort(c("Species not found among the kept detections of this run:",
                       stats::setNames(found$missing, rep("x", length(found$missing)))))
      }
      det <- det[det$species %in% found$species]
    }
  }
  keep <- function(x, col = "scientific_name", also = "ALL") {
    if (is.null(x) || is.null(species) || is.null(det) || !col %in% names(x)) return(x)
    x[x[[col]] %in% c(also, unique(det$scientific_name), unique(det$species))]
  }
  by_threshold <- pam_rep_by_threshold(rd("precision_by_threshold.csv"), rd("precision_by_cell.csv"))
  calib_thr <- rd("calibration_thresholds.csv")
  thr <- if (!is.null(data$thresholds)) data$thresholds else calib_thr
  support <- rd("still_to_review.csv")
  reviewed <- tryCatch(pam_validation_import(cfg, run_id), error = function(e) NULL)
  effort <- data$effort

  sun <- NULL
  if (!is.null(master) && !is.null(effort) && nrow(effort) && all(c("latitude", "longitude") %in% names(master))) {
    sun <- tryCatch(pam_sun_times(mean(master$latitude, na.rm = TRUE), mean(master$longitude, na.rm = TRUE),
                                  stats::median(effort$occasion_date), tz), error = function(e) NULL)
  }
  where <- NULL
  if (!is.null(master) && "grid" %in% names(master) && !is.null(effort) && nrow(effort)) {
    m <- data.table::copy(master); pam_site_id(m)
    cols <- intersect(c("latitude", "longitude"), names(m))
    where <- m[site_id %in% effort$site_id, c(list(grid = grid[1L]), lapply(.SD, function(x) x[!is.na(x)][1L])),
               by = site_id, .SDcols = cols]
  }
  confusion <- keep(rd("confusion_incorrect.csv"), "predicted")
  soundscape <- tryCatch(pam_rep_read(pam_soundscape_out_dir(cfg), "soundscape_hourly.csv"), error = function(e) NULL)
  list(
    project = list(
      name = basename(normalizePath(pam_or(cfg$paths$project_root, "."), mustWork = FALSE)), run_id = run_id, timezone = tz,
      hours = if (is.null(effort)) NA_real_ else sum(effort$effort_hours),
      n_sites = if (is.null(effort)) NA_integer_ else data.table::uniqueN(effort$site_id),
      n_grids = if (is.null(where)) NA_integer_ else data.table::uniqueN(where$grid),
      first = if (is.null(effort) || !nrow(effort)) as.Date(NA) else min(effort$occasion_date),
      last = if (is.null(effort) || !nrow(effort)) as.Date(NA) else max(effort$occasion_date),
      sun = sun, species = species),
    site_info = where,
    funnel = pam_report_funnel(pam_rep_read(cfg$paths$detections, run_id, "processed", "processing_steps.csv")),
    quality = pam_report_quality(cfg, master, effort),
    species_summary = pam_report_species(det, by_threshold, thr, support),
    presence = pam_report_presence(det, effort),
    by_threshold = keep(by_threshold),
    still_to_review = keep(support),
    confusion = confusion,
    review = if (is.null(reviewed)) NULL else as.list(table(factor(
      reviewed$verdict, c("correct", "incorrect", "unsure", "disagreement")))),
    reviewed = reviewed,
    agreement = rd("reviewer_agreement.csv"),
    calibration = keep(rd("calibration_models.csv")),
    calibration_thresholds = keep(calib_thr),
    calibration_selection = rd("calibration_selection.csv"),
    calibration_sites = rd("calibration_quality_site.csv"),
    soundscape = soundscape,
    methods = pam_report_methods(cfg, run_id))
}

#' Hours of the day when a species is most active (internal)
#' @param density Table of [pam_activity_density()].
#' @param name Scientific name.
#' @return Hour (0 to 23.9), or NA when too few detections.
#' @keywords internal
#' @noRd
pam_report_peak <- function(density, name) {
  if (is.null(density)) return(NA_real_)
  d <- density[scientific_name == name & reliable %in% TRUE & !is.na(density)]
  if (!nrow(d)) return(NA_real_)
  d$hour[which.max(d$density)]
}

#' Key findings in words
#'
#' Sentences made only from the numbers of the run. They say what was counted
#' and how sure it is; they do not explain why.
#'
#' @param data List from [pam_report_data()].
#' @return A character vector with one finding per element; `**` marks the
#'   words to show in bold.
#' @keywords internal
pam_report_findings <- function(data) {
  out <- character()
  add <- function(acc, fmt, ...) c(acc, sprintf(fmt, ...))
  num <- pam_rep_num
  p <- data$project; sp <- data$species_summary
  subset <- !is.null(p$species)
  if (!is.null(p) && isTRUE(p$n_sites > 0)) {
    out <- add(out, "**%s** were recorded at %s between %s and %s.", pam_rep_hours(p$hours),
               pam_rep_n(p$n_sites, "site"), pam_rep_date(p$first), pam_rep_date(p$last))
  }
  est <- data$richness_estimates
  if (!is.null(sp) && nrow(sp)) {
    line <- sprintf("**%s** kept%s.", if (nrow(sp) == 1) "1 species was" else paste(num(nrow(sp)), "species were"),
                    if (subset) " in this selection" else sprintf(", in %s", pam_rep_n(sum(sp$events), "event")))
    line <- sub("species (was|were)\\*\\* kept", "species** \\1 kept", line)
    if (!subset && !is.null(est) && nrow(est) && isTRUE(est$n_sites >= 5) && is.finite(est$chao2)) {
      line <- paste0(line, sprintf(" The Chao2 estimate is **%s**, so about %s%% of the species expected at these sites were found.",
                                   num(est$chao2), num(100 * est$completeness)))
    }
    out <- c(out, line)
    top <- sp[seq_len(min(3L, nrow(sp)))]
    line <- sprintf("**%s** was detected most often (%s at %s)", top$common_name[1L],
                    pam_rep_n(top$events[1L], "event"), pam_rep_n(top$sites[1L], "site"))
    if (nrow(top) > 1L) {
      line <- paste0(line, ", followed by ", paste(sprintf("%s (%s)", top$common_name[-1L], num(top$events[-1L])), collapse = " and "))
    }
    out <- c(out, paste0(line, "."))
    peaks <- vapply(top$scientific_name, function(s) pam_report_peak(data$activity_density, s), numeric(1))
    if (any(!is.na(peaks))) {
      k <- which(!is.na(peaks))
      out <- c(out, paste0("Detections per recorded hour peaked at about ",
                           pam_rep_list(sprintf("%s for **%s**", pam_rep_clock(peaks[k]), top$common_name[k])), "."))
    }
  }
  r <- data$richness_sites
  if (!subset && !is.null(r) && nrow(r) >= 3L && max(r$richness) > min(r$richness)) {
    hi <- r[which.max(richness)]; lo <- r[which.min(richness)]
    out <- add(out, "Most species were found at **%s** (%s, %s h recorded) and fewest at **%s** (%s, %s h).",
               hi$site_id, num(hi$richness), num(hi$effort_hours), lo$site_id, num(lo$richness), num(lo$effort_hours))
  }
  v <- data$review
  if (!is.null(v)) {
    judged <- v$correct + v$incorrect
    line <- sprintf("%s reviewed: %s correct, %s incorrect, %s unsure%s.",
                    if (sum(unlist(v)) == 1) "1 clip was" else paste(num(sum(unlist(v))), "clips were"),
                    num(v$correct), num(v$incorrect), num(v$unsure),
                    if (v$disagreement) sprintf(", %s without agreement", num(v$disagreement)) else "")
    all_sp <- if (!is.null(data$by_threshold)) data$by_threshold[scientific_name == "ALL"]
    if (judged > 0 && !is.null(all_sp) && nrow(all_sp) && all(c("ci_low", "ci_high") %in% names(all_sp))) {
      a <- all_sp[which.min(min_confidence)]
      if (is.finite(a$precision_est)) {
        extra <- c(if (is.finite(a$ci_low) && is.finite(a$ci_high)) sprintf("95%% interval %s to %s%%", num(100 * a$ci_low), num(100 * a$ci_high)),
                   if (isTRUE(a$coverage < 0.95)) sprintf("the reviewed clips stand for %s%% of them", num(100 * a$coverage)))
        line <- paste0(line, sprintf(" Weighted by how the clips were drawn, an estimated **%s%%** of the detections with a score of %s or more are correct%s.",
                                     num(100 * a$precision_est), format(a$min_confidence),
                                     if (length(extra)) sprintf(" (%s)", paste(extra, collapse = "; ")) else ""))
      }
    }
    out <- c(out, line)
  }
  if (!is.null(sp) && nrow(sp) && !all(is.na(sp$n_judged))) {
    none <- sp[n_judged == 0L]
    if (nrow(none)) {
      out <- add(out, "**%s of the %s species kept %s no reviewed detection**%s %s (%s).", num(nrow(none)), num(nrow(sp)),
                 if (nrow(none) == 1) "has" else "have", if (nrow(none) == 1) ":" else ", among them",
                 none$common_name[1L], pam_rep_n(none$events[1L], "event"))
    }
  }
  cal <- data$calibration
  if (!is.null(cal)) cal <- cal[scientific_name != "ALL"]
  if (!is.null(cal) && nrow(cal)) {
    ok <- sum(cal$status == "ok")
    out <- add(out, "A calibration curve could be fitted for **%s of %s** reviewed species.", num(ok), num(nrow(cal)))
  }
  occ <- data$occupancy
  if (!is.null(occ) && "naive_occupancy" %in% names(occ) && any(!is.na(occ$naive_occupancy)) && !subset) {
    top <- occ[naive_occupancy == max(naive_occupancy, na.rm = TRUE)]
    who <- paste0("**", pam_rep_common(top$species), "**")
    if (length(who) > 3L) who <- c(who[1:2], paste(length(who) - 2L, "other species"))
    out <- add(out, "%s %s detected at the largest share of sites (naive occupancy %s). This does not correct for missed detections.",
               pam_rep_list(who), if (length(who) == 1L) "was" else "were", num(top$naive_occupancy[1L], 2L))
  }
  out
}

#' @keywords internal
#' @noRd
pam_rep_list <- function(x) {
  if (length(x) < 2L) x else paste(paste(x[-length(x)], collapse = ", "), "and", x[length(x)])
}

#' @keywords internal
#' @noRd
pam_rep_date <- function(x, year = TRUE) {
  if (!length(x)) return(character())
  # month names are written out here so the report does not depend on the computer's language
  x <- as.POSIXlt(x)
  out <- paste(x$mday, month.abb[x$mon + 1L], if (year) x$year + 1900 else "")
  ifelse(is.na(x), "", trimws(out))
}

#' @keywords internal
#' @noRd
pam_rep_clock <- function(h) sprintf("%02d:00", as.integer(round(h)) %% 24L)
