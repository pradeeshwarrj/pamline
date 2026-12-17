#' Load assembled detections with file durations (internal)
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @return The table from `pam_assemble_detections()` plus `file_duration_s`.
#' @keywords internal
#' @noRd
pam_load_detections <- function(cfg, run_id = cfg$birdnet$run_id) {
  det <- pam_assemble_detections(cfg, run_id = run_id)
  m <- data.table::fread(file.path(cfg$paths$metadata, "audio_master.csv"),
                         select = c("file_path", "duration_s"))
  m[, rel := as.character(fs::path_rel(file_path, start = cfg$paths$audio_standardized))]
  merge(det, m[, .(rel, file_duration_s = duration_s)], by = "rel",
        all.x = TRUE, sort = FALSE)
}

#' Write a CSV atomically (internal)
#'
#' @param dt A data.table.
#' @param path Destination path. Written to `<path>.part` and then renamed, so
#'   an interruption never leaves a half-written file.
#' @return `path`, invisibly.
#' @keywords internal
#' @noRd
pam_write_csv_atomic <- function(dt, path) {
  tmp <- paste0(path, ".part")
  data.table::fwrite(dt, tmp)
  if (file.exists(path)) unlink(path)
  file.rename(tmp, path)
  invisible(path)
}

#' Confidence band index (internal)
#'
#' @param conf Numeric confidences.
#' @param bands Increasing band edges, e.g. c(0.3, 0.4, 0.5, 0.7, 1).
#' @return Integer band index (1 .. length(bands) - 1); values outside the
#'   edges are placed in the nearest band.
#' @keywords internal
#' @noRd
pam_band_index <- function(conf, bands) {
  findInterval(conf, bands, rightmost.closed = TRUE, all.inside = TRUE)
}

#' Confidence band label (internal)
#'
#' @param idx Band index from `pam_band_index()`.
#' @param bands Band edges.
#' @return Labels such as "0.30-0.40".
#' @keywords internal
#' @noRd
pam_band_label <- function(idx, bands) {
  sprintf("%.2f-%.2f", bands[idx], bands[idx + 1L])
}

#' Build the pool of candidate events for validation
#'
#' Takes the run's assembled detections through the Stage 4 rules (deployment
#' window, species lists, merging of windows into events) but with the
#' confidence cutoff set to the lowest stored confidence and no species
#' thresholds or seasons, so that events below your intended cutoff can also be
#' reviewed.
#'
#' The pool holds the events of every species; a species list does not remove
#' any of them here. It only sets `on_list`, so that [pam_validation_draw()] can
#' sample from the listed species alone and the metrics can report both groups.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run (sub-folder of paths$detections).
#' @param species_list Optional species names (scientific, common or
#'   "Scientific_Common"), or the path of a species list file. Defaults to
#'   `validation: species_list_file`, then `processing: species_list_file`.
#'   A species on `processing: species_whitelist` also counts as on the list.
#' @return A data.table of events with `event_id` (rel|species|start) and
#'   `on_list` (TRUE or FALSE; NA for every event when no list is set).
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' pool <- suppressMessages(pam_validation_pool(ex$cfg))
#' as.data.frame(pool)[, c("species", "confidence", "n_windows", "start_time")]
#'
#' # with a list of the species expected in the Western Ghats study area
#' wg <- c("Malabar Whistling-Thrush", "Nilgiri Flycatcher", "Malabar Parakeet")
#' pool <- suppressMessages(pam_validation_pool(ex$cfg, species_list = wg))
#' table(pool$on_list)
#' @export
pam_validation_pool <- function(cfg, run_id = cfg$birdnet$run_id, species_list = NULL) {
  det <- pam_load_detections(cfg, run_id)
  pc <- cfg$processing
  pc$min_confidence <- cfg$birdnet$min_confidence
  pool <- pam_clean_detections(det, pc, thresholds = NULL, seasons = NULL)$clean
  pool[, event_id := paste(rel, scientific_name, sprintf("%.1f", start_time), sep = "|")]
  sl <- pam_resolve_species_list(cfg, species_list)
  if (is.null(sl)) {
    pool[, on_list := NA]
  } else {
    pool[, on_list := pam_match_species(pool, unique(c(unlist(pc$species_whitelist), sl)))]
  }
  data.table::setattr(pool, "species_list", sl)
  pool[]
}

#' Draw a validation sample from a pool of events
#'
#' Pure function (no file access). Strategies:
#' * `"stratified"`: up to `n_per_cell` events per species x confidence band;
#'   restrict to some species with `species`.
#' * `"random"`: `n` events drawn at random from the whole pool (or from
#'   `species`).
#' * `"rare"`: species with at most `rare_max_events` events in the pool;
#'   up to `rare_n` events of each.
#'
#' @param pool Events from `pam_validation_pool()`.
#' @param strategy One of "stratified", "random", "rare".
#' @param bands Increasing confidence band edges.
#' @param n_per_cell,n,rare_max_events,rare_n See above.
#' @param species Optional names (scientific, common or "Scientific_Common").
#' @param seed Random seed.
#' @param exclude_ids `event_id`s already sampled; never drawn again.
#' @return A data.table: the sampled rows with `band_idx` and `band`.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' pool <- suppressMessages(pam_validation_pool(ex$cfg))
#' bands <- unlist(ex$cfg$validation$bands)
#' # at most one event per species and confidence band
#' smp <- pam_validation_sample(pool, "stratified", bands = bands, n_per_cell = 1)
#' as.data.frame(smp)[, c("species", "confidence", "band")]
#'
#' # five events at random from the whole pool
#' rnd <- pam_validation_sample(pool, "random", bands = bands, n = 5, seed = 42)
#' nrow(rnd)
#' @export
pam_validation_sample <- function(pool, strategy = c("stratified", "random", "rare"),
                                  bands, n_per_cell = 25L, n = 100L, species = NULL,
                                  rare_max_events = 30L, rare_n = 50L, seed = 1L,
                                  exclude_ids = character()) {
  strategy <- match.arg(strategy)
  p <- data.table::copy(pool)
  # only events inside the band range are eligible; findInterval(all.inside = TRUE)
  # would otherwise push events below the first edge into the first band
  p <- p[confidence >= min(bands) & confidence <= max(bands)]
  p[, band_idx := pam_band_index(confidence, bands)]
  p[, band := pam_band_label(band_idx, bands)]
  totals <- p[, .N, by = scientific_name]
  if (!is.null(species)) {
    wanted <- pam_match_species(p, species)   # evaluated outside `[` so the argument
    p <- p[wanted]                            # is not shadowed by the `species` column
  }
  p <- p[!event_id %in% exclude_ids]
  picked <- withr::with_seed(seed, switch(
    strategy,
    stratified = p[, .SD[sample.int(.N, min(.N, as.integer(n_per_cell)))],
                   by = .(scientific_name, band)],
    random = p[sample.int(.N, min(.N, as.integer(n)))],
    rare = {
      rare <- totals[N <= rare_max_events, scientific_name]
      p[scientific_name %in% rare][
        , .SD[sample.int(.N, min(.N, as.integer(rare_n)))], by = scientific_name]
    }))
  picked[]
}

#' Summarise a species list against a pool (internal)
#'
#' @param pool Pool from `pam_validation_pool()` (with `on_list`).
#' @param sl Names on the list.
#' @return A list: `n_on`, `n_off` (events), `species_on`, `species_off`,
#'   `no_detections` (listed names that match no event) and `n_list`.
#' @keywords internal
#' @noRd
pam_species_list_report <- function(pool, sl) {
  hit <- vapply(sl, function(nm) any(pam_match_species(pool, nm)), logical(1))
  on <- pool$on_list %in% TRUE
  list(n_list = length(sl), n_on = sum(on), n_off = sum(!on),
       species_on = data.table::uniqueN(pool$scientific_name[on]),
       species_off = data.table::uniqueN(pool$scientific_name[!on]),
       no_detections = unname(sl[!hit]))
}

#' Draw a validation round and add it to the sample file
#'
#' Each call adds a new round to `<detections>/<run_id>/validation/
#' validation_samples.csv`. Events drawn in earlier rounds are never drawn
#' again, so you can start small and add more later.
#'
#' @section Which events are eligible:
#' `source = "pool"` samples from every species in the pool. `source =
#' "species_list"` samples only from the species on the species list, so the
#' review effort goes to the species that can occur in your study area; listed
#' species with no detections are only reported. `source = "auto"` (the
#' default) uses the species list when one is set (`validation:
#' species_list_file`, else `processing: species_list_file`) and the whole pool
#' otherwise. The sample file records the source that was used and whether each
#' event's species is on the list (`on_list`). The review app does not show
#' either.
#'
#' @param cfg A `pam_config` object (uses the `validation` section).
#' @param run_id Detection run.
#' @param strategy "stratified", "random" or "rare" (see `pam_validation_sample()`).
#' @param n Events for the "random" strategy.
#' @param species Optional species restriction.
#' @param n_per_cell Events per species x band for "stratified". Defaults to
#'   `validation$n_per_cell`.
#' @param pool Optional pool from `pam_validation_pool()` (computed if NULL).
#' @param source "auto", "pool" or "species_list" (see above). Defaults to
#'   `validation$source`, else "auto".
#' @param species_list Optional species names or species list file, used before
#'   the config files. Only used when the pool is computed here.
#' @return Invisibly, the newly added rows. When a species list is in force the
#'   attribute `"list_report"` holds the events and species on and off the list
#'   and the listed names that matched no event.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 5))
#' as.data.frame(new)[, c("sample_id", "species", "confidence", "clip_file")]
#' # the sample file is written to the run folder
#' file.exists(file.path(ex$cfg$paths$detections, "run01", "validation", "validation_samples.csv"))
#'
#' # sample only the species expected in the Western Ghats study area
#' wg <- c("Malabar Whistling-Thrush", "Nilgiri Flycatcher", "Malabar Parakeet")
#' more <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 5,
#'                                              source = "auto", species_list = wg))
#' unique(more$source)
#' attr(more, "list_report")$no_detections
#' @export
pam_validation_draw <- function(cfg, run_id = cfg$birdnet$run_id,
                                strategy = c("stratified", "random", "rare"),
                                n = 100L, species = NULL,
                                n_per_cell = cfg$validation$n_per_cell, pool = NULL,
                                source = pam_or(cfg$validation$source, "auto"),
                                species_list = NULL) {
  strategy <- match.arg(strategy)
  source <- match.arg(source, c("auto", "pool", "species_list"))
  vc <- cfg$validation
  log_dir <- cfg$paths$logs
  val_dir <- file.path(cfg$paths$detections, run_id, "validation")
  dir.create(val_dir, recursive = TRUE, showWarnings = FALSE)
  samples_path <- file.path(val_dir, "validation_samples.csv")
  existing <- if (file.exists(samples_path)) {
    chr <- intersect(c("recording_date", "detection_datetime", "band", "clip_file",
                       "spec_file", "source"),
                     names(data.table::fread(samples_path, nrows = 0L)))
    ex <- data.table::fread(samples_path, colClasses = list(character = chr))
    if ("source" %in% names(ex)) ex[source == "", source := NA_character_]   # rounds from before the source was recorded
    ex
  } else NULL

  if (is.null(pool)) pool <- pam_validation_pool(cfg, run_id, species_list = species_list)
  if (!nrow(pool)) rlang::abort("No events available to sample")
  if (!"on_list" %in% names(pool)) {
    pool <- data.table::copy(pool)
    pool[, on_list := NA]
  }
  sl <- attr(pool, "species_list")
  has_list <- !all(is.na(pool$on_list))
  if (identical(source, "species_list") && !has_list) {
    rlang::abort(c("No species list is set, so source = \"species_list\" cannot be used.",
                   i = "Set validation: species_list_file (or processing: species_list_file), or pass species_list."))
  }
  used <- if (identical(source, "auto")) (if (has_list) "species_list" else "pool") else source

  if (has_list) {
    lrep <- pam_species_list_report(pool, if (is.null(sl)) character() else sl)
    msg <- sprintf("species list: %d events of %d species on the list, %d events of %d species off it",
                   lrep$n_on, lrep$species_on, lrep$n_off, lrep$species_off)
    if (length(sl)) {
      msg <- paste0(msg, sprintf("; %d of %d listed names have no detections",
                                 length(lrep$no_detections), lrep$n_list))
    }
    pam_log("INFO", msg, "05_validation", log_dir)
    if (length(sl) && length(lrep$no_detections) > lrep$n_list / 2) {
      pam_log("WARN", sprintf(
        "more than half of the %d names on the species list match no detection (e.g. %s); check that the names are scientific names, common names or BirdNET labels",
        lrep$n_list, paste(utils::head(lrep$no_detections, 3L), collapse = ", ")),
        "05_validation", log_dir)
    }
  } else lrep <- NULL
  pam_log("INFO", sprintf("sampling source: %s", used), "05_validation", log_dir)

  eligible <- if (identical(used, "species_list")) pool[on_list %in% TRUE] else pool
  if (!nrow(eligible)) {
    rlang::abort("No events of the species on the species list are available to sample")
  }
  round_id <- if (is.null(existing)) 1L else max(existing$round) + 1L

  new <- pam_validation_sample(
    eligible, strategy, bands = unlist(vc$bands), n_per_cell = n_per_cell, n = n,
    species = species, rare_max_events = vc$rare_max_events, rare_n = vc$rare_n,
    seed = vc$seed + round_id,
    exclude_ids = if (is.null(existing)) character() else existing$event_id)
  if (!nrow(new)) {
    pam_log("INFO", "no new events to sample (all already drawn)", "05_validation", log_dir)
    data.table::setattr(new, "list_report", lrep)
    return(invisible(new))
  }

  first_id <- if (is.null(existing)) 0L else max(existing$sample_id)
  pad <- vc$clip_pad_s
  new[, `:=`(sample_id = first_id + seq_len(.N), round = round_id, strategy = strategy,
             source = used,
             clip_start_s = pmax(0, start_time - pad))]
  new[, `:=`(clip_dur_s = end_time + pad - clip_start_s,
             event_offset_s = start_time - clip_start_s,
             event_end_offset_s = end_time - clip_start_s,
             clip_file = sprintf("s%06d.wav", sample_id),
             spec_file = sprintf("s%06d.png", sample_id),
             detection_datetime = format(detection_datetime, "%Y-%m-%d %H:%M:%OS1"),
             recording_date = as.character(recording_date))]
  keep <- c("sample_id", "round", "strategy", "source", "on_list", "event_id", "rel",
            "filename", "species",
            "scientific_name", "common_name", "confidence", "mean_confidence",
            "n_windows", "band", "start_time", "end_time", "grid", "recorder",
            "recording_date", "detection_datetime", "clip_file", "spec_file",
            "clip_start_s", "clip_dur_s", "event_offset_s", "event_end_offset_s")
  new <- new[, keep, with = FALSE]

  all_rows <- data.table::rbindlist(list(existing, new), use.names = TRUE, fill = TRUE)
  pam_write_csv_atomic(all_rows, samples_path)
  pam_log("INFO", sprintf("round %d (%s, source %s): %d new events, %d in total",
                          round_id, strategy, used, nrow(new), nrow(all_rows)),
          "05_validation", log_dir)
  data.table::setattr(new, "list_report", lrep)
  invisible(new)
}
