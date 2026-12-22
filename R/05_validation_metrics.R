#' Wilson score confidence interval for a proportion
#'
#' @param x Number of successes (vector).
#' @param n Number of trials (vector, same length).
#' @param conf Confidence level.
#' @return A data.table with `low` and `high` (NA where `n` is 0).
#' @export
#' @examples
#' pam_wilson_ci(c(18, 5), c(25, 5))
pam_wilson_ci <- function(x, n, conf = 0.95) {
  z <- stats::qnorm(1 - (1 - conf) / 2)
  p <- ifelse(n > 0, x / n, NA_real_)
  denom <- 1 + z^2 / n
  centre <- (p + z^2 / (2 * n)) / denom
  half <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / denom
  data.table::data.table(low = pmax(0, centre - half), high = pmin(1, centre + half))
}

#' Join the reviewed verdicts to the sample table
#'
#' When the review is shared among several people (see
#' [pam_validation_assign()]), their verdicts are combined by
#' [pam_validation_consensus()]; clips they disagree on have the verdict
#' "disagreement" and do not count towards precision or calibration.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @return A data.table: one row per reviewed sample, with `verdict`
#'   ("correct", "incorrect", "unsure"), `true_species`, `note`, `reviewer`,
#'   `reviewed_at` added to the sample columns.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' # normally the review app writes this file; here the verdicts are made up
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
#'                       true_species = NA_character_, note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#' val <- pam_validation_import(ex$cfg)
#' as.data.frame(val)[, c("sample_id", "species", "confidence", "verdict")]
#' @export
pam_validation_import <- function(cfg, run_id = cfg$birdnet$run_id) {
  val_dir <- file.path(cfg$paths$detections, run_id, "validation")
  samples_path <- file.path(val_dir, "validation_samples.csv")
  results_path <- file.path(val_dir, "validation_results.csv")
  p <- pam_review_paths(cfg, run_id)
  team <- !is.null(pam_read_assignments(p))
  if (!file.exists(samples_path) || !(if (team) pam_has_verdicts(p) else file.exists(results_path))) {
    rlang::abort("Sample or results file missing. Draw samples and review them first.")
  }
  samples <- data.table::fread(samples_path)
  results <- if (team) pam_validation_consensus(cfg, run_id) else data.table::fread(
    results_path, colClasses = list(character = c("verdict", "true_species", "note",
                                                  "reviewer", "reviewed_at")))
  results <- unique(results, by = "sample_id", fromLast = TRUE)
  if ("source" %in% names(samples)) {
    samples[, source := as.character(source)][source == "", source := NA_character_]
  }
  val <- merge(samples, results, by = "sample_id")
  val[, verdict := tolower(trimws(verdict))]
  val[]
}

#' How likely each sampled event was to be drawn
#'
#' Every sampling strategy draws at random inside a stratum (one species in one
#' confidence band), but strata are sampled at very different rates: 25 events
#' of a common species may stand for 5,000, and 25 of a rare one for 30. This
#' gives each sampled event the share of its stratum that has been drawn over
#' all rounds, and the number of pool events it stands for.
#'
#' The rounds are taken together, so stratified, random and rare rounds can be
#' mixed, and sample files made before pamline 1.4.0 work as they are.
#'
#' By-day rounds (`strategy = "occasion"`) draw days, not events. An event can
#' then enter the sample in two ways, with its day (`occasion_prob`) or on its
#' own, and its probability is `occasion_prob + (1 - occasion_prob) * r`, where
#' `r` is the share of the events of its species and band outside the drawn days
#' that other rounds took.
#'
#' @param samples Drawn events (`validation_samples.csv`), or the reviewed
#'   samples from [pam_validation_import()].
#' @param pool Pool of all events from [pam_validation_pool()].
#' @param bands Confidence band edges used when sampling.
#' @return `samples` with these columns added:
#'   * `n_pool`: events of the species and band in the pool now.
#'   * `n_drawn`: events of the species and band in `samples`.
#'   * `inclusion_prob`: `n_drawn / n_pool`, at most 1; with by-day rounds, the
#'     combined probability above.
#'   * `weight`: `1 / inclusion_prob`, the pool events one sample stands for.
#'   * `design_known`: FALSE when the weight cannot be trusted, because the
#'     event is no longer in the pool, lies outside `bands`, or its stratum has
#'     changed size since it was drawn. Draw a new round if there are many.
#' @references
#' Horvitz, D. G. and Thompson, D. J. (1952). A generalization of sampling
#' without replacement from a finite universe. *Journal of the American
#' Statistical Association* 47, 663-685. \doi{10.1080/01621459.1952.10483446}
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' pool <- suppressMessages(pam_validation_pool(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8, pool = pool))
#' w <- pam_validation_weights(new, pool, bands = unlist(ex$cfg$validation$bands))
#' as.data.frame(w)[, c("species", "band", "n_pool", "n_drawn", "inclusion_prob", "weight")]
#' @export
pam_validation_weights <- function(samples, pool, bands) {
  s <- data.table::copy(data.table::as.data.table(samples))
  extra <- intersect(c("n_pool", "n_drawn", "inclusion_prob", "weight", "design_known"), names(s))
  if (length(extra)) s[, (extra) := NULL]
  in_bands <- function(x) !is.na(x) & x >= min(bands) & x <= max(bands)
  p <- pool[in_bands(confidence), .(scientific_name, band_idx = pam_band_index(confidence, bands))]
  sizes <- p[, .(n_pool = .N), by = .(scientific_name, band_idx)]
  s[, band_idx := data.table::fifelse(in_bands(confidence), pam_band_index(confidence, bands), NA_integer_)]
  s[sizes, n_pool := i.n_pool, on = c("scientific_name", "band_idx")]
  s[, n_drawn := .N, by = .(scientific_name, band_idx)]
  s[is.na(n_pool), n_drawn := NA_integer_]
  by_day <- all(c("occasion_id", "occasion_prob") %in% names(s))
  s[, in_day := if (by_day) !is.na(occasion_id) & nzchar(as.character(occasion_id)) else FALSE]
  s[, p_day := if (by_day) data.table::fcoalesce(as.numeric(occasion_prob), 0) else 0]
  s[, n_in := sum(in_day), by = .(scientific_name, band_idx)]
  s[, inclusion_prob := data.table::fifelse(n_pool > n_in, pmin(1, (n_drawn - n_in) / (n_pool - n_in)), 0)]
  s[, inclusion_prob := p_day + (1 - p_day) * inclusion_prob]
  s[, c("in_day", "p_day", "n_in") := NULL]
  s[, weight := 1 / inclusion_prob]
  s[, design_known := !is.na(n_pool)]
  if (all(c("event_id") %in% names(s)) && "event_id" %in% names(pool)) {
    s[!event_id %in% pool$event_id, design_known := FALSE]
  }
  if ("n_stratum" %in% names(s)) {
    s[!is.na(n_stratum) & !is.na(n_pool) & n_stratum != n_pool, design_known := FALSE]
  }
  s[, band_idx := NULL]
  s[]
}

#' Weighted precision with an interval, from judged events (internal)
#'
#' The estimate weights every species x band stratum by its pool size. The
#' interval is the wider of two: a bootstrap that resamples whole recordings
#' (clips of one recording are not independent), and a Wilson interval on the
#' effective number of judged clips, which stays honest when few clips were
#' judged or all of them were correct (a bootstrap then has no width).
#'
#' @param j Judged events: `cell` (stratum id), `n_pool` (its size), `ok`
#'   (TRUE for correct), `rec` (recording, or the drawn day) and, when the events
#'   of a stratum were not all equally likely to be drawn, `w` (their weight).
#' @param n_boot Bootstrap replicates; 0 uses the Wilson interval alone.
#' @param seed Random seed.
#' @return A one-row data.table: `precision_est`, `ci_low`, `ci_high`,
#'   `n_judged`, `n_recordings` and `n_eff`.
#' @keywords internal
#' @noRd
pam_weighted_precision <- function(j, n_boot = 1000L, seed = 1L) {
  if (!nrow(j)) {
    return(data.table::data.table(
      precision_est = NA_real_, ci_low = NA_real_, ci_high = NA_real_,
      n_judged = 0L, n_recordings = 0L, n_eff = NA_real_))
  }
  cell <- match(j$cell, unique(j$cell))
  size <- j$n_pool[!duplicated(cell)]
  ok <- as.numeric(j$ok)
  w <- if (is.null(j$w)) rep(1, nrow(j)) else j$w
  n_c <- rowsum(w, cell)[, 1L]^2 / rowsum(w^2, cell)[, 1L]   # clips worth, after unequal weights
  est <- sum(size * rowsum(w * ok, cell)[, 1L] / rowsum(w, cell)[, 1L]) / sum(size)
  n_eff <- sum(size)^2 / sum(size^2 / n_c)       # Kish
  ci <- pam_wilson_ci(est * n_eff, n_eff)
  low <- ci$low; high <- ci$high
  rec <- match(j$rec, unique(j$rec)); n_rec <- max(rec)
  if (n_boot > 0L && n_rec > 1L && est > 0 && est < 1) {
    times <- withr::with_seed(seed, stats::rmultinom(n_boot, n_rec, rep(1, n_rec)))
    per_row <- times[rec, , drop = FALSE] * w
    n_b <- rowsum(per_row, cell); k_b <- rowsum(per_row * ok, cell)
    share <- k_b / n_b; share[n_b == 0] <- 0      # a stratum missed by a replicate is left out
    boot <- colSums(size * share) / colSums(size * (n_b > 0))
    q <- stats::quantile(boot, c(0.025, 0.975), names = FALSE, na.rm = TRUE)
    low <- min(low, q[1L]); high <- max(high, q[2L])
  }
  data.table::data.table(precision_est = est, ci_low = low, ci_high = high,
                         n_judged = nrow(j), n_recordings = n_rec, n_eff = n_eff)
}

#' Add weights and clusters to judged events (internal)
#'
#' @param j Judged events with `verdict`, and `inclusion_prob` and `occasion_id`
#'   when the sample file has them.
#' @return `j` with `ok`, `w` and `rec`. Without by-day rounds every event of a
#'   species and band was equally likely to be drawn, so `w` is 1.
#' @keywords internal
#' @noRd
pam_judged_design <- function(j) {
  j[, ok := verdict == "correct"]
  j[, rec := if ("rel" %in% names(j)) as.character(rel) else as.character(.I)]
  day <- if ("occasion_id" %in% names(j)) as.character(j$occasion_id) else rep(NA_character_, nrow(j))
  day[!nzchar(day)] <- NA_character_
  p <- if ("inclusion_prob" %in% names(j)) as.numeric(j$inclusion_prob) else rep(NA_real_, nrow(j))
  if (any(!is.na(day)) && !anyNA(p) && all(p > 0)) {
    j[, w := 1 / p]
    j[, rec := data.table::fcoalesce(day, rec)]              # days were drawn, so days are resampled
  } else j[, w := 1]
  j[]
}

#' Precision by species and confidence band, and by confidence threshold
#'
#' @param val Reviewed samples from `pam_validation_import()`.
#' @param pool Pool of all events from `pam_validation_pool()`; its cell sizes
#'   weight the threshold estimates, because sampling is stratified. Its
#'   `on_list` column, when present, marks the species on the species list.
#' @param bands Confidence band edges used when sampling.
#' @param n_boot Bootstrap replicates for the weighted intervals.
#' @param seed Random seed of the bootstrap.
#' @return A list:
#'   * `cells`: per species x band: `n_pool`, `n_reviewed`, `n_correct`,
#'     `n_incorrect`, `n_unsure`, `n_judged`, `precision` and its 95% Wilson
#'     interval (unsure verdicts are excluded from precision), and `on_list`
#'     (whether the species is on the species list; NA when there is none).
#'   * `thresholds`: for each species (and "ALL") and each band edge, the
#'     estimated precision of all events at or above that confidence, weighted
#'     by band size, plus `coverage` (share of those events that sit in bands
#'     with at least one judged sample), a 95% interval (`ci_low`, `ci_high`),
#'     and what it rests on: `n_judged` clips from `n_recordings` recordings,
#'     worth `n_eff` equally weighted clips.
#'   * `confusion`: counts of predicted species vs the true species entered for
#'     incorrect verdicts.
#'   * `by_source`: per sampling `source` ("pool" or "species_list"; NA for
#'     samples drawn before the source was recorded) and `on_list`: `n_pool`
#'     (events the source could draw from), `n_reviewed`, `n_correct`,
#'     `n_incorrect`, `n_unsure`, `n_judged`, `precision` and its Wilson
#'     interval. These are the raw shares among the reviewed events.
#'     `precision_weighted`, `weighted_low` and `weighted_high` weight them by
#'     pool size, which is the estimate to report.
#' @section Weighted precision:
#' A stratified round reviews as many clips of a rare species as of a common
#' one, so the plain share of correct clips describes the sample, not your
#' detections. The weighted estimates give each species x band the weight of
#' its pool size (see [pam_validation_weights()]). Their interval is the wider
#' of a bootstrap over whole recordings and a Wilson interval on the effective
#' sample size; it does not cover strata without a judged clip, so read it with
#' `coverage`.
#' @details Recall, false negatives and F1 cannot be estimated from reviewing
#'   detections alone: they need a set of recordings in which every call has
#'   been annotated independently of the detector.
#' @references
#' Horvitz, D. G. and Thompson, D. J. (1952). A generalization of sampling
#' without replacement from a finite universe. *Journal of the American
#' Statistical Association* 47, 663-685. \doi{10.1080/01621459.1952.10483446}
#'
#' Kish, L. (1965). *Survey Sampling*. New York: John Wiley & Sons.
#'
#' Wilson, E. B. (1927). Probable inference, the law of succession, and
#' statistical inference. *Journal of the American Statistical Association* 22,
#' 209-212. \doi{10.2307/2276774}
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' # normally the review app writes this file; here the verdicts are made up
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
#'                       true_species = NA_character_, note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#' val <- pam_validation_import(ex$cfg)
#' pool <- suppressMessages(pam_validation_pool(ex$cfg))
#' metrics <- pam_validation_metrics(val, pool, bands = unlist(ex$cfg$validation$bands))
#' as.data.frame(metrics$cells)[, c("scientific_name", "band", "n_pool", "n_reviewed", "precision")]
#' @export
pam_validation_metrics <- function(val, pool, bands, n_boot = 1000L, seed = 1L) {
  v <- data.table::copy(val)
  v <- v[confidence >= min(bands) & confidence <= max(bands)]   # outside the bands: not part of the design
  v[, band_idx := pam_band_index(confidence, bands)]
  rev <- v[, .(n_reviewed = .N, n_correct = sum(verdict == "correct"),
               n_incorrect = sum(verdict == "incorrect"), n_unsure = sum(verdict == "unsure")),
           by = .(scientific_name, band_idx)]
  p <- data.table::copy(pool)
  p <- p[confidence >= min(bands) & confidence <= max(bands)]
  p[, band_idx := pam_band_index(confidence, bands)]
  if (!"on_list" %in% names(p)) p[, on_list := NA]
  sizes <- p[, .(n_pool = .N), by = .(scientific_name, band_idx, on_list)]
  cells <- merge(sizes, rev, by = c("scientific_name", "band_idx"), all.x = TRUE)
  for (cn in c("n_reviewed", "n_correct", "n_incorrect", "n_unsure")) {
    data.table::set(cells, which(is.na(cells[[cn]])), cn, 0L)
  }
  cells[, n_judged := n_correct + n_incorrect]
  ci <- pam_wilson_ci(cells$n_correct, cells$n_judged)
  cells[, `:=`(band = pam_band_label(band_idx, bands),
               precision = ifelse(n_judged > 0, n_correct / n_judged, NA_real_),
               ci_low = ci$low, ci_high = ci$high)]
  data.table::setorder(cells, scientific_name, band_idx)

  # judged events with their stratum and recording, for the weighted estimates
  judged <- v[verdict %in% c("correct", "incorrect")]
  judged <- pam_judged_design(judged)
  judged[cells, n_pool := i.n_pool, on = c("scientific_name", "band_idx")]
  judged <- judged[!is.na(n_pool)]
  judged[, cell := paste(scientific_name, band_idx, sep = "|")]

  summarise_cells <- function(s, lo, j) {
    tot <- sum(s$n_pool)
    cbind(
      data.table::data.table(
        min_confidence = lo, n_events = tot,
        coverage = if (tot > 0) sum(s$n_pool[s$n_judged > 0]) / tot else NA_real_),
      pam_weighted_precision(j, n_boot, seed))
  }
  thr <- data.table::rbindlist(lapply(seq_len(length(bands) - 1L), function(i) {
    lo <- bands[i]
    sub <- cells[band_idx >= i]
    j_sub <- judged[band_idx >= i]
    by_sp <- sub[, summarise_cells(.SD, lo, j_sub[scientific_name == .BY[[1L]]]), by = scientific_name]
    all_sp <- summarise_cells(sub, lo, j_sub)[, scientific_name := "ALL"]
    data.table::rbindlist(list(all_sp, by_sp), use.names = TRUE)
  }))
  data.table::setcolorder(thr, "scientific_name")

  confusion <- v[verdict == "incorrect",
                 .(predicted = scientific_name,
                   true_species = data.table::fifelse(is.na(true_species) | true_species == "",
                                                      "(not given)", true_species))][
                                                        , .N, by = .(predicted, true_species)][order(-N)]

  if (!"source" %in% names(v)) v[, source := NA_character_]
  if (!"on_list" %in% names(v)) v[, on_list := NA]
  n_pool_all <- nrow(p); n_pool_on <- sum(p$on_list %in% TRUE)
  by_source <- v[, .(n_reviewed = .N, n_correct = sum(verdict == "correct"),
                     n_incorrect = sum(verdict == "incorrect"),
                     n_unsure = sum(verdict == "unsure")), by = .(source, on_list)]
  if (nrow(by_source)) {
    by_source[, n_pool := data.table::fifelse(source %in% "species_list", n_pool_on, n_pool_all)]
    by_source[, n_judged := n_correct + n_incorrect]
    ci_s <- pam_wilson_ci(by_source$n_correct, by_source$n_judged)
    by_source[, `:=`(precision = ifelse(n_judged > 0, n_correct / n_judged, NA_real_),
                     ci_low = ci_s$low, ci_high = ci_s$high)]
    if (!"source" %in% names(judged)) judged[, source := NA_character_]
    if (!"on_list" %in% names(judged)) judged[, on_list := NA]
    wtd <- data.table::rbindlist(lapply(seq_len(nrow(by_source)), function(i) {
      same <- function(x, y) (is.na(x) & is.na(y)) | x %in% y
      pam_weighted_precision(judged[same(judged$source, by_source$source[i]) &
                                      same(judged$on_list, by_source$on_list[i])], n_boot, seed)
    }))
    by_source[, `:=`(precision_weighted = wtd$precision_est,
                     weighted_low = wtd$ci_low, weighted_high = wtd$ci_high)]
    data.table::setcolorder(by_source, c("source", "on_list", "n_pool"))
    data.table::setorder(by_source, source, on_list, na.last = TRUE)
  } else {
    by_source <- data.table::data.table(
      source = character(), on_list = logical(), n_pool = integer(), n_reviewed = integer(),
      n_correct = integer(), n_incorrect = integer(), n_unsure = integer(),
      n_judged = integer(), precision = numeric(), ci_low = numeric(), ci_high = numeric(),
      precision_weighted = numeric(), weighted_low = numeric(), weighted_high = numeric())
  }
  list(cells = cells[], thresholds = thr[], confusion = confusion[], by_source = by_source[])
}

#' Validation report: precision tables written to disk
#'
#' Imports the reviewed verdicts, computes `pam_validation_metrics()` and
#' writes `precision_by_cell.csv`, `precision_by_threshold.csv`,
#' `precision_by_source.csv`, `confusion_incorrect.csv` and
#' `still_to_review.csv` (the `species` table of [pam_review_support()]) to `<detections>/<run_id>/validation/`.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @param pool Optional pool from `pam_validation_pool()`.
#' @return The metrics list (see `pam_validation_metrics()`), with the
#'   [pam_review_support()] list added as `support` and, for a shared review,
#'   the [pam_reviewer_agreement()] list as `agreement` (its `pairs` are
#'   written to `reviewer_agreement.csv`).
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' # normally the review app writes this file; here the verdicts are made up
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
#'                       true_species = NA_character_, note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#' metrics <- suppressMessages(pam_validation_report(ex$cfg))
#' list.files(val_dir, pattern = "^precision")
#' @export
pam_validation_report <- function(cfg, run_id = cfg$birdnet$run_id, pool = NULL) {
  val <- pam_validation_import(cfg, run_id)
  if (is.null(pool)) pool <- pam_validation_pool(cfg, run_id)
  bands <- unlist(cfg$validation$bands)
  m <- pam_validation_metrics(val, pool, bands, seed = pam_or(cfg$validation$seed, 1L))
  n_off <- sum(!pam_validation_weights(val, pool, bands)$design_known)
  if (n_off) {
    pam_log("WARN", sprintf(
      "%d of %d reviewed samples were drawn from a different set of detections than the current one, so their weights are approximate; draw a new round if the detections changed a lot",
      n_off, nrow(val)), "05_report", cfg$paths$logs)
  }
  out_dir <- file.path(cfg$paths$detections, run_id, "validation")
  data.table::fwrite(m$cells, file.path(out_dir, "precision_by_cell.csv"))
  data.table::fwrite(m$thresholds, file.path(out_dir, "precision_by_threshold.csv"))
  data.table::fwrite(m$by_source, file.path(out_dir, "precision_by_source.csv"))
  data.table::fwrite(m$confusion, file.path(out_dir, "confusion_incorrect.csv"))
  vc <- cfg$validation
  # with a species list in force, only the species on it are drawn, so only they can be missing clips
  reviewable <- if (!identical(vc$source, "pool") && any(pool$on_list %in% TRUE)) pool[on_list %in% TRUE] else pool
  samples <- data.table::fread(file.path(out_dir, "validation_samples.csv"))
  m$support <- pam_review_support(val, reviewable, bands, samples = samples,
                                  min_judged = pam_or(vc$min_judged_per_cell, 10L),
                                  max_ci_width = pam_or(vc$max_ci_width, 0.3))
  data.table::fwrite(m$support$species, file.path(out_dir, "still_to_review.csv"))
  if (!is.null(pam_read_assignments(pam_review_paths(cfg, run_id)))) {
    m$agreement <- pam_reviewer_agreement(cfg, run_id)
    data.table::fwrite(m$agreement$pairs, file.path(out_dir, "reviewer_agreement.csv"))
    n_open <- sum(val$verdict == "disagreement")
    if (n_open) {
      pam_log("INFO", sprintf("%d clips without agreement are left out; settle them with pam_validate(cfg, adjudicate = TRUE)",
                              n_open), "05_report", cfg$paths$logs)
    }
  }
  pam_log("INFO", sprintf("%d reviewed samples (%d unsure); tables written to %s",
                          nrow(val), sum(val$verdict == "unsure"), out_dir),
          "05_report", cfg$paths$logs)
  m
}
