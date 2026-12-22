# Export for occupancy models that allow false positives: which detections were
# confirmed by a reviewer, on which site and occasion.

utils::globalVariables(c("counted", "event_id", "occasion_id", "n_detections", "max_confidence",
                         "n_judged", "n_correct", "n_incorrect", "n_unsure", "n_reviewed", "result",
                         "state", "species", "inclusion_prob", "present", "possible", "segment_id",
                         "occasion_date", "bin_start", "bin_end", "p_correct", "i.result", "date_end",
                         "i.verdict", "verdict", "design", "month_start", "month_end", "none_audible"))

#' Result of the review per species and occasion (internal)
#'
#' @param events Events that count as detections: `scientific_name`,
#'   `occasion_id`, `confidence` and `verdict` (NA when not reviewed).
#' @return A data.table with one row per species and occasion with detections:
#'   the counts and `result`: "confirmed" (at least one correct), "rejected"
#'   (every detection reviewed, all incorrect), "partly reviewed" (some judged,
#'   none correct), "unsure" or "not reviewed".
#' @keywords internal
#' @noRd
pam_fp_results <- function(events) {
  out <- events[, .(n_detections = .N, max_confidence = max(confidence),
                    n_reviewed = sum(!is.na(verdict)),
                    n_correct = sum(verdict %in% "correct"), n_incorrect = sum(verdict %in% "incorrect"),
                    n_unsure = sum(verdict %in% c("unsure", "disagreement"))),
                by = .(scientific_name, occasion_id)]
  out[, result := data.table::fcase(
    n_correct > 0L, "confirmed",
    n_incorrect == n_detections, "rejected",
    n_incorrect > 0L, "partly reviewed",
    n_reviewed > 0L, "unsure",
    default = "not reviewed")]
  out[]
}

#' Export detections for false-positive occupancy models
#'
#' Ordinary occupancy models take every detection as true. When a classifier
#' makes mistakes, models that separate certain from uncertain detections, such
#' as `unmarked::occuFP()`, can estimate occupancy and the false-positive rate
#' together. This writes what they need: for each species, a site by occasion
#' table with 0 (no detection), 1 (detections, none confirmed) and 2 (at least
#' one detection that a reviewer judged correct), and the events, verdicts and
#' annotations behind it as plain tables for other models.
#'
#' Occasions, sites, minimum effort, species and the rule for what counts as a
#' detection come from the `occupancy` section, as for [pam_build_occupancy()].
#' The events are those of [pam_validation_pool()], because these are the ones
#' that were reviewed. The model is not fitted here.
#'
#' @section Which verdicts to collect:
#' The model assumes that a true detection is confirmed with the same chance on
#' every occasion. Reviewing only the highest scores breaks that. By-day rounds
#' (`pam_validation_draw(cfg, strategy = "occasion")`) draw whole days at random
#' and review all their events, which is the design to use; the `design` column
#' of `verdicts.csv` tells the rounds apart. Occasions with detections that were
#' all judged incorrect stay 1 in the tables, because the model estimates the
#' false-positive rate from such occasions; `occasion_results.csv` names them.
#'
#' @section Files:
#' * `y_<species>.csv`: `site_id`, then one column per occasion with 0, 1, 2 or
#'   NA (not surveyed).
#' * `occasions.csv`: `occasion_id`, `site_id`, `date`, `date_end`,
#'   `effort_hours`, `sufficient`.
#' * `sites.csv`: the site covariates.
#' * `detections.csv`: `event_id`, `occasion_id`, names, `confidence`,
#'   `p_correct` (empty when the run is not calibrated) and `counted` (FALSE for
#'   reviewed events that do not count as a detection).
#' * `verdicts.csv`: `event_id`, `verdict`, `true_species`, `reviewer`, `design`
#'   (how the event was drawn) and `inclusion_prob`.
#' * `occasion_results.csv`: per species and occasion with detections, the counts
#'   and `result`: "confirmed", "rejected", "partly reviewed", "unsure" or "not
#'   reviewed".
#' * `annotations.csv`: when segments of the recall stage were annotated, per
#'   segment and species `present` (1, 0, or empty for "possible").
#' * `schema.json`: name (`pamline-occupancy-fp`), version, settings and files.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @param out_dir Folder to write to (created if needed).
#' @param species "all" or names (scientific, common or "Scientific_Common").
#'   Defaults to `occupancy$species`. Species with fewer than
#'   `occupancy$min_detections` counted events are left out.
#' @param pool Optional pool from [pam_validation_pool()] (computed if NULL).
#' @return Invisibly, a list: `y` (named list of integer matrices, sites in
#'   rows), `type` (the occasions per data type, for
#'   `unmarked::unmarkedFrameOccuFP()`), `summary` (per species the occasions of
#'   each kind), the tables `occasions`, `sites`, `detections`, `verdicts`,
#'   `results` and `annotations`, and `files`.
#' @references
#' Chambert, T., Miller, D. A. W. and Nichols, J. D. (2015). Modeling false
#' positive detections in species occurrence data under different study
#' designs. *Ecology* 96, 332-339. \doi{10.1890/14-1507.1}
#'
#' Miller, D. A., Nichols, J. D., McClintock, B. T., Grant, E. H. C., Bailey,
#' L. L. and Weir, L. A. (2011). Improving occupancy estimation when two types
#' of observational error occur: non-detection and species misidentification.
#' *Ecology* 92, 1422-1428. \doi{10.1890/10-1396.1}
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "occasion"))
#' # normally the review app writes this file; here the verdicts are made up
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "incorrect"), nrow(new)),
#'                       true_species = "", note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#'
#' fp <- suppressMessages(pam_export_occupancy_fp(ex$cfg, out_dir = tempfile("fp_")))
#' as.data.frame(fp$summary)
#' fp$y[[1]]
#' \dontrun{
#' # with enough sites and occasions, unmarked fits the model (type 3 data)
#' umf <- unmarked::unmarkedFrameOccuFP(y = fp$y[[1]], type = fp$type)
#' fit <- unmarked::occuFP(detformula = ~ 1, FPformula = ~ 1, Bformula = ~ 1,
#'                         stateformula = ~ 1, data = umf)
#' }
#' @export
pam_export_occupancy_fp <- function(cfg, run_id = cfg$birdnet$run_id,
                                    out_dir = file.path(cfg$paths$outputs, "occupancy_fp"),
                                    species = pam_or(cfg$occupancy$species, "all"), pool = NULL) {
  stage <- "09_occupancy_fp"; log_dir <- cfg$paths$logs
  if (is.null(out_dir) || length(out_dir) != 1L || is.na(out_dir) || !nzchar(out_dir)) {
    rlang::abort("`out_dir` must be a single folder path.")
  }
  wanted <- unlist(species, use.names = FALSE)
  if (!length(wanted) || identical(tolower(wanted), "none")) {
    rlang::abort("No species selected. Use \"all\" or at least one species name.")
  }

  # occasions and effort, as in the detection histories
  sm <- pam_site_master(cfg)
  occasion_days <- pam_check_bin_days(pam_or(cfg$occupancy$occasion_length_days, 1L))
  min_effort_h <- pam_resolve_min_effort(cfg)
  bins <- pam_effort_bins(sm$master, bin_days = occasion_days, tz = sm$tz, min_effort_h = min_effort_h)
  if (!nrow(bins)) rlang::abort("No usable recordings, so there are no occasions to export.")
  occasions <- bins[, .(occasion_id = paste(site_id, bin_start, sep = "|"), site_id = as.character(site_id),
                        date = bin_start, date_end = bin_end, effort_hours, sufficient)]
  sites <- pam_site_covariates(sm$master, bins)
  bin_id <- function(site, day) {
    id <- paste(site, pam_bin_start(as.Date(day), attr(bins, "origin"), occasion_days), sep = "|")
    data.table::fifelse(is.na(site) | is.na(day), NA_character_, id)
  }

  # events, with the rules of Stage 4 for seasons
  if (is.null(pool)) pool <- pam_validation_pool(cfg, run_id)
  ev <- data.table::copy(pool)
  seasons <- pam_read_rule_table(cfg$processing$species_season_file, cfg$paths$project_root,
                                 c("scientific_name", "month_start", "month_end"))
  if (!is.null(seasons)) {
    i <- match(ev$scientific_name, seasons$scientific_name)
    a <- seasons$month_start[i]; b <- seasons$month_end[i]
    mon <- as.integer(format(ev$detection_datetime, "%m"))
    ev <- ev[is.na(a) | ifelse(a <= b, mon >= a & mon <= b, mon >= a | mon <= b)]
  }
  if (!identical(tolower(wanted), "all")) {
    known <- c(ev$scientific_name, ev$common_name, ev$species)
    missing <- wanted[!tolower(trimws(wanted)) %in% tolower(known)]
    if (length(missing)) {
      pam_log("WARN", paste("Selected species without detections:", paste(missing, collapse = ", ")), stage, log_dir)
    }
    keep <- pam_match_species(ev, wanted)
    ev <- ev[keep]
  }
  lookup <- pam_site_lookup(cfg)
  ev[, site_id := lookup$site_id[match(rel, lookup$rel)]]
  ev[, occasion_id := bin_id(site_id, format(detection_datetime, "%Y-%m-%d"))]
  ev <- ev[occasion_id %in% occasions$occasion_id]
  if (!nrow(ev)) rlang::abort("No detections of the selected species on the surveyed days.")

  # verdicts
  rp <- pam_review_paths(cfg, run_id)
  samples_path <- file.path(cfg$paths$detections, run_id, "validation", "validation_samples.csv")
  reviewed <- file.exists(samples_path) && pam_has_verdicts(rp)
  verdicts <- if (reviewed) {
    w <- pam_validation_weights(data.table::fread(samples_path), pool, unlist(cfg$validation$bands))
    v <- pam_validation_import(cfg, run_id)[event_id %in% ev$event_id]
    v[, `:=`(design = strategy, inclusion_prob = w$inclusion_prob[match(event_id, w$event_id)])]
    v[, intersect(c("event_id", "scientific_name", "verdict", "true_species", "reviewer", "design",
                    "round", "inclusion_prob"), names(v)), with = FALSE]
  } else {
    pam_log("WARN", "No reviewed validation sample: no detection is confirmed, so a false-positive model cannot be fitted yet",
            stage, log_dir)
    data.table::data.table(event_id = character(), scientific_name = character(), verdict = character(),
                           true_species = character(), reviewer = character(), design = character(),
                           round = integer(), inclusion_prob = numeric())
  }

  # what counts as a detection
  rule <- pam_occupancy_rule(cfg)
  cal <- if (rule$detection == "p_correct") pam_occupancy_calibration(cfg, run_id) else if (reviewed) {
    tryCatch(pam_calibrate(cfg, run_id = run_id), error = function(e) NULL)
  } else NULL
  ev[, p_correct := if (is.null(cal)) NA_real_ else pam_calibrated_probability(cal, ev)$p_correct]
  names_sp <- unique(ev$scientific_name)
  thr <- pam_occupancy_thresholds(cfg, names_sp)
  ev[, counted := pam_occupancy_counted(ev, thr[match(scientific_name, names_sp)], rule, cal)$counted]
  ev[, verdict := verdicts$verdict[match(event_id, verdicts$event_id)]]

  min_det <- pam_or(cfg$occupancy$min_detections, 10)
  n_by_sp <- ev[counted == TRUE, .N, by = scientific_name]
  few <- setdiff(names_sp, n_by_sp[N >= min_det, scientific_name])
  if (length(few)) {
    pam_log("INFO", sprintf("%d species with fewer than %d detections left out", length(few), min_det), stage, log_dir)
  }
  sp_out <- sort(setdiff(names_sp, few))
  if (!length(sp_out)) {
    rlang::abort(sprintf("No selected species has %d detections that count (occupancy: min_detections).", min_det))
  }
  ev <- ev[scientific_name %in% sp_out & (counted | !is.na(verdict))]
  verdicts <- verdicts[scientific_name %in% sp_out]
  results <- pam_fp_results(ev[counted == TRUE])
  data.table::setorder(results, scientific_name, occasion_id)

  y <- lapply(stats::setNames(sp_out, sp_out), function(sp) {
    o <- data.table::copy(occasions)
    r <- results[scientific_name == sp]
    hit <- match(o$occasion_id, r$occasion_id)
    o[, state := data.table::fifelse(is.na(hit), 0L, data.table::fifelse(r$result[hit] %in% "confirmed", 2L, 1L))]
    o[sufficient == FALSE, state := NA_integer_]
    days <- sort(unique(o$date)); ids <- sort(unique(o$site_id))
    m <- matrix(NA_integer_, length(ids), length(days), dimnames = list(ids, format(days)))
    m[cbind(match(o$site_id, ids), match(o$date, days))] <- o$state
    m
  })
  count <- function(m, k) sum(m %in% k)
  summary <- data.table::rbindlist(lapply(sp_out, function(sp) data.table::data.table(
    scientific_name = sp, n_sites = nrow(y[[sp]]), n_occasions = sum(!is.na(y[[sp]])),
    n_none = count(y[[sp]], 0L), n_uncertain = count(y[[sp]], 1L), n_confirmed = count(y[[sp]], 2L),
    n_rejected = sum(results$scientific_name == sp & results$result == "rejected"))))
  unconfirmed <- summary[n_confirmed == 0L, scientific_name]
  if (reviewed && length(unconfirmed)) {
    pam_log("WARN", sprintf("%d species have no confirmed detection, so a false-positive model cannot separate their errors: %s",
                            length(unconfirmed), paste(utils::head(unconfirmed, 10L), collapse = ", ")), stage, log_dir)
  }
  annotations <- pam_fp_annotations(cfg, sp_out, bin_id)

  # write
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  old <- list.files(out_dir, pattern = "^(y_.*|annotations)\\.csv$", full.names = TRUE)
  if (length(old) && file.exists(file.path(out_dir, "schema.json"))) unlink(old)   # tables of an earlier export
  detections <- ev[, intersect(c("event_id", "occasion_id", "scientific_name", "common_name", "confidence",
                                 "p_correct", "counted"), names(ev)), with = FALSE]
  tables <- list(occasions.csv = occasions, sites.csv = sites, detections.csv = detections,
                 verdicts.csv = verdicts, occasion_results.csv = results)
  if (!is.null(annotations)) tables$annotations.csv <- annotations
  y_files <- stats::setNames(sprintf("y_%s.csv", gsub("[^A-Za-z0-9]+", "_", sp_out)), sp_out)
  for (sp in sp_out) {
    tables[[y_files[[sp]]]] <- data.table::data.table(site_id = rownames(y[[sp]]), data.table::as.data.table(y[[sp]]))
  }
  for (nm in names(tables)) data.table::fwrite(tables[[nm]], file.path(out_dir, nm))
  type <- c(0L, 0L, ncol(y[[1L]]))
  schema <- list(
    name = "pamline-occupancy-fp", version = 1L, run_id = run_id, timezone = sm$tz,
    occasion_length_days = occasion_days, min_effort_hours = min_effort_h,
    detection_rule = if (rule$detection == "p_correct") sprintf("p_correct >= %g", rule$p_min) else "confidence threshold",
    states = list(`0` = "no detection", `1` = "detected, not confirmed", `2` = "detected and confirmed by a reviewer"),
    type = type, species = as.list(y_files), files = as.list(names(tables)))
  jsonlite::write_json(schema, file.path(out_dir, "schema.json"), auto_unbox = TRUE, pretty = TRUE)
  pam_log("INFO", sprintf("False-positive occupancy tables of %d species, %d sites and %d occasions written to %s",
                          length(sp_out), nrow(y[[1L]]), ncol(y[[1L]]), out_dir), stage, log_dir)
  invisible(list(y = y, type = type, summary = summary[], occasions = occasions[], sites = sites[],
                 detections = detections[], verdicts = verdicts[], results = results[],
                 annotations = annotations, files = file.path(out_dir, c(names(tables), "schema.json"))))
}

#' Annotated segments per species and occasion (internal)
#'
#' @param cfg A `pam_config` object.
#' @param species Scientific names.
#' @param bin_id Function giving the occasion id from site and day.
#' @return A data.table: `segment_id`, `occasion_id`, `scientific_name`,
#'   `present` (1, 0 or NA for "possible") and `inclusion_prob`; NULL when no
#'   segment was annotated.
#' @keywords internal
#' @noRd
pam_fp_annotations <- function(cfg, species, bin_id) {
  seg_path <- file.path(pam_gt_dir(cfg), "recall_segments.csv")
  res_path <- file.path(pam_gt_dir(cfg), "recall_annotations.csv")
  if (!file.exists(seg_path) || !file.exists(res_path)) return(NULL)
  seg <- data.table::fread(seg_path, colClasses = list(character = "slot_time"))
  truth <- data.table::fread(res_path, colClasses = list(character = c("present", "possible")))
  truth <- unique(truth, by = "segment_id", fromLast = TRUE)
  seg <- seg[segment_id %in% truth$segment_id]
  if (!nrow(seg)) return(NULL)
  lookup <- pam_site_lookup(cfg)
  seg[, occasion_id := bin_id(lookup$site_id[match(rel, lookup$rel)], substr(slot_time, 1L, 10L))]
  if (!"inclusion_prob" %in% names(seg)) seg[, inclusion_prob := NA_real_]   # drawn before pamline 1.4.0
  long <- pam_truth_long(truth)
  out <- data.table::CJ(segment_id = seg$segment_id, scientific_name = species)
  i <- match(out$segment_id, seg$segment_id)
  out[, `:=`(occasion_id = seg$occasion_id[i], inclusion_prob = seg$inclusion_prob[i])]
  status <- long$status[match(paste(out$segment_id, out$scientific_name), paste(long$segment_id, long$scientific_name))]
  out[, present := data.table::fcase(is.na(status), 0L, status == "present", 1L, default = NA_integer_)]
  data.table::setcolorder(out, c("segment_id", "occasion_id", "scientific_name", "present", "inclusion_prob"))
  out[]
}
