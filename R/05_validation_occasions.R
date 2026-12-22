# Stage 5: by-day ("occasion") validation rounds. Whole site-days are drawn at
# random, and every event of the species at or above a confidence is reviewed in
# them, so the verdicts can say on which days a species was really there.

utils::globalVariables(c("occ_id", "occ_stratum", "covered", "n_eligible", "n_group",
                         "occasion_prob", "occasion_id", "n_detections_occasion", "design",
                         "event_id", "band", "band_idx", "n_new", "i.n_eligible", "p_round"))

#' Settings of a by-day round (internal)
#'
#' @param cfg A `pam_config` object.
#' @param n_occasions Occasions per stratum (NULL uses the config).
#' @return A list: `unit`, `threshold`, `strata`, `n` and `segment_s`.
#' @keywords internal
#' @noRd
pam_occasion_settings <- function(cfg, n_occasions = NULL) {
  vc <- cfg$validation
  unit <- pam_or(vc$occasion_unit, "day")
  strata <- if ("occasion_strata" %in% names(vc)) as.character(unlist(vc$occasion_strata)) else c("site", "month")
  if (!unit %in% c("day", "recording", "segment")) {
    rlang::abort("validation: occasion_unit must be \"day\", \"recording\" or \"segment\"")
  }
  if (!all(strata %in% c("site", "month"))) {
    rlang::abort("validation: occasion_strata can hold \"site\" and \"month\" only")
  }
  n <- pam_or(n_occasions, pam_or(vc$n_occasions_per_stratum, 10L))
  if (!is.numeric(n) || length(n) != 1L || is.na(n) || n < 1) {
    rlang::abort("The number of occasions per stratum must be 1 or more.")
  }
  list(unit = unit, threshold = pam_or(vc$occasion_threshold, 0.5),
       strata = c("site", "month")[c("site", "month") %in% strata],
       n = as.integer(n), segment_s = pam_or(cfg$recall$segment_s, 60))
}

#' Occasion and stratum of each event (internal)
#'
#' A day is the calendar day in the project time zone, as in the detection
#' histories.
#'
#' @param events Table with `rel`, `start_time` and `detection_datetime`.
#' @param sites Table `rel`, `site_id` from `pam_site_lookup()`.
#' @param unit "day", "recording" or "segment".
#' @param strata Any of "site" and "month"; empty for one stratum.
#' @param segment_s Length of a segment in seconds.
#' @return A data.table with `occ_id` and `occ_stratum`, one row per event; NA
#'   for events of recordings that are not in `sites`.
#' @keywords internal
#' @noRd
pam_occasion_of <- function(events, sites, unit = "day", strata = c("site", "month"), segment_s = 60) {
  site <- as.character(sites$site_id)[match(events$rel, sites$rel)]
  when <- events$detection_datetime
  day <- if (inherits(when, "POSIXct")) format(when, "%Y-%m-%d") else substr(as.character(when), 1L, 10L)
  id <- switch(
    unit,
    day = paste(site, day, sep = "|"),
    recording = as.character(events$rel),
    segment = sprintf("%s|%.0f", events$rel, floor(events$start_time / segment_s) * segment_s))
  parts <- list(site = site, month = substr(day, 1L, 7L))[strata]
  stratum <- if (length(parts)) do.call(paste, c(unname(parts), sep = " ")) else rep("all", nrow(events))
  bad <- is.na(site) | is.na(day)
  id[bad] <- NA_character_; stratum[bad] <- NA_character_
  data.table::data.table(occ_id = id, occ_stratum = stratum)
}

#' Which events a by-day design covers (internal)
#'
#' @param events Table with the species names, `confidence` and `on_list`.
#' @param threshold Lowest confidence that is reviewed.
#' @param source "pool" or "species_list".
#' @param species Names joined by ";", or "" for all species.
#' @return Logical, one per event.
#' @keywords internal
#' @noRd
pam_occasion_scope <- function(events, threshold, source, species) {
  ok <- events$confidence >= threshold
  if (identical(source, "species_list")) ok <- ok & events$on_list %in% TRUE
  if (!is.na(species) && nzchar(species)) {
    ok <- ok & pam_match_species(events, strsplit(species, ";", fixed = TRUE)[[1L]])
  }
  ok
}

#' Path of the table of drawn occasions (internal)
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @return A file path.
#' @keywords internal
#' @noRd
pam_occasions_path <- function(cfg, run_id) {
  file.path(cfg$paths$detections, run_id, "validation", "validation_occasions.csv")
}

#' Read the table of drawn occasions (internal)
#' @param path Path from `pam_occasions_path()`.
#' @return A data.table, or NULL when no by-day round was drawn.
#' @keywords internal
#' @noRd
pam_read_occasions <- function(path) {
  if (!file.exists(path)) return(NULL)
  x <- data.table::fread(path, colClasses = list(character = c(
    "design", "unit", "strata", "source", "species", "stratum", "occasion_id")), na.strings = NULL)
  if (nrow(x)) x else NULL
}

#' Draw a by-day round (internal)
#'
#' @param pool Eligible events (already restricted to the sampling source).
#' @param sites Table from `pam_site_lookup()`.
#' @param opts List from `pam_occasion_settings()`.
#' @param bands Confidence band edges.
#' @param source,species,seed,round_id Of the round.
#' @param drawn Table of occasions drawn earlier, or NULL.
#' @param exclude_ids `event_id`s that are already in the sample file.
#' @return A list: `new` (events to review), `occasions` (the rows to add to the
#'   table of drawn occasions) and `strata` (per stratum `n_eligible`, `n_drawn`
#'   before this round and `n_new`).
#' @keywords internal
#' @noRd
pam_occasion_draw <- function(pool, sites, opts, bands, source, species, seed, round_id,
                              drawn = NULL, exclude_ids = character()) {
  if (is.null(sites)) rlang::abort("By-day rounds need the audio master table. Run pam_scan_audio() first.")
  species_key <- paste(sort(as.character(unlist(species))), collapse = ";")
  design_key <- paste(opts$unit, opts$threshold, paste(opts$strata, collapse = "+"), source,
                      species_key, if (opts$unit == "segment") opts$segment_s, sep = "/")
  p <- data.table::copy(pool)
  p <- p[confidence >= min(bands) & confidence <= max(bands)]
  p[, band_idx := pam_band_index(confidence, bands)]
  p[, band := pam_band_label(band_idx, bands)]
  p[, n_stratum := .N, by = .(scientific_name, band)]
  p[, c("occ_id", "occ_stratum") := pam_occasion_of(p, sites, opts$unit, opts$strata, opts$segment_s)]
  keep <- pam_occasion_scope(p, opts$threshold, source, species_key) & !is.na(p$occ_id)
  p <- p[keep]
  if (!nrow(p)) {
    rlang::abort(sprintf(
      "No events at or above validation: occasion_threshold (%.2f) for the chosen species, so there is no day to draw.",
      opts$threshold))
  }
  # the strata are places and months, never scores
  occ <- unique(p[, .(occ_id, occ_stratum)])
  data.table::setorder(occ, occ_stratum, occ_id)
  before <- if (is.null(drawn)) character() else drawn$occasion_id[drawn$design == design_key]
  occ[, `:=`(n_eligible = .N, n_drawn = sum(occ_id %in% before)), by = occ_stratum]
  left <- occ[!occ_id %in% before]
  picked <- withr::with_seed(seed, left[, .SD[sample.int(.N, min(.N, opts$n))], by = occ_stratum])
  strata <- unique(occ[, .(stratum = occ_stratum, n_eligible, n_drawn)])
  strata[, n_new := 0L]
  if (nrow(picked)) strata[picked[, .N, by = occ_stratum], n_new := i.N, on = c(stratum = "occ_stratum")]
  new <- p[occ_id %in% picked$occ_id & !event_id %in% exclude_ids]
  new[, c("occ_id", "occ_stratum") := NULL]
  rows <- data.table::data.table(
    round = rep(round_id, nrow(picked)), design = design_key, unit = opts$unit, threshold = opts$threshold,
    strata = paste(opts$strata, collapse = "+"), segment_s = opts$segment_s, source = source,
    species = species_key, stratum = picked$occ_stratum, n_eligible = picked$n_eligible,
    occasion_id = picked$occ_id)
  list(new = new[], occasions = rows, strata = strata[])
}

#' Mark the sampled events that by-day rounds cover (internal)
#'
#' Occasions of one design are drawn without replacement, so an occasion is in
#' the sample with probability (drawn so far) / (eligible) of its stratum.
#' Different designs (another threshold, unit or choice of species) are
#' independent draws.
#'
#' @param samples All drawn events.
#' @param occasions Table of drawn occasions, or NULL.
#' @param sites Table from `pam_site_lookup()`.
#' @return `samples` with `occasion_id` (NA for events outside the drawn
#'   occasions), `n_detections_occasion` (sampled events of that occasion) and
#'   `occasion_prob` (probability that by-day rounds covered the event).
#' @keywords internal
#' @noRd
pam_occasion_mark <- function(samples, occasions, sites) {
  s <- data.table::copy(samples)
  if (is.null(occasions) || !nrow(occasions) || is.null(sites)) return(s)
  s[, `:=`(occasion_id = NA_character_, occasion_prob = 0)]
  for (key in unique(occasions$design)) {
    g <- occasions[design == key]
    g1 <- g[1L]
    strata <- strsplit(g1$strata, "+", fixed = TRUE)[[1L]]
    where <- pam_occasion_of(s, sites, g1$unit, strata, g1$segment_s)
    size <- g[, .(p_round = min(1, .N / n_eligible[.N])), by = stratum]   # the latest count of eligible occasions
    p <- size$p_round[match(where$occ_stratum, size$stratum)]
    in_scope <- pam_occasion_scope(s, g1$threshold, g1$source, g1$species) & !is.na(where$occ_id)
    p[is.na(p) | !in_scope] <- 0
    s[, occasion_prob := 1 - (1 - occasion_prob) * (1 - p)]
    hit <- in_scope & where$occ_id %in% g$occasion_id & is.na(s$occasion_id)
    data.table::set(s, which(hit), "occasion_id", where$occ_id[hit])
  }
  s[, n_detections_occasion := data.table::fifelse(is.na(occasion_id), NA_integer_, .N), by = occasion_id]
  s[]
}
