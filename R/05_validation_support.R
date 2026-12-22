#' What still needs review
#'
#' Compares the reviewed clips with what a trustworthy precision needs, and
#' says how many more clips to review, for which species and confidence band.
#' `pam_validation_draw(cfg, strategy = "gaps")` draws exactly those clips.
#'
#' A species x band needs `min_judged` clips judged "correct" or "incorrect"
#' (or all of its events, when it has fewer). On top of that, the 95% interval
#' of the species' weighted precision should be no wider than `max_ci_width`;
#' the extra clips for that are shared among its bands by pool size, because the
#' large bands decide the estimate. Clips drawn but not reviewed yet
#' count first, so `n_extra` is what is missing after you finish them.
#'
#' The number of clips for the interval is a forecast from the precision seen
#' so far. Look again after each round.
#'
#' @param val Reviewed samples from [pam_validation_import()], or NULL when
#'   nothing has been reviewed.
#' @param pool Pool of all events from [pam_validation_pool()].
#' @param bands Confidence band edges used when sampling.
#' @param samples All drawn events (`validation_samples.csv`), so that clips
#'   waiting for a verdict are counted. Defaults to the reviewed ones.
#' @param min_judged Judged clips wanted per species and band.
#' @param max_ci_width Widest acceptable 95% interval of a species' precision,
#'   for example 0.3 for plus or minus 0.15. NULL switches this rule off.
#' @return A list:
#'   * `cells`: per species x band, `n_pool`, `n_drawn`, `n_judged`,
#'     `n_waiting` (drawn, no verdict yet) and `n_extra` (clips still to draw).
#'   * `species`: per species, the weighted `precision_est` with `ci_low`,
#'     `ci_high` and `ci_width`, the sums of the counts, and `status`:
#'     `"enough"`, `"review the waiting clips"`, `"draw more"` or
#'     `"all events reviewed"` (nothing is left to draw).
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' pool <- suppressMessages(pam_validation_pool(ex$cfg))
#' # nothing reviewed yet: every species needs clips
#' support <- pam_review_support(NULL, pool, bands = unlist(ex$cfg$validation$bands))
#' as.data.frame(support$species)[, c("scientific_name", "n_pool", "n_judged", "n_extra", "status")]
#' @export
pam_review_support <- function(val, pool, bands, samples = val, min_judged = 10L,
                               max_ci_width = 0.3) {
  key <- c("scientific_name", "band_idx")
  in_bands <- function(x) {
    x <- data.table::copy(data.table::as.data.table(x))
    x <- x[confidence >= min(bands) & confidence <= max(bands)]
    x[, band_idx := pam_band_index(confidence, bands)][]
  }
  empty <- data.table::data.table(scientific_name = character(), confidence = numeric(),
                                  verdict = character(), sample_id = integer())
  if (is.null(val)) val <- empty
  if (is.null(samples)) samples <- empty
  p <- in_bands(pool); v <- in_bands(val); s <- in_bands(samples)
  cells <- p[, .(n_pool = .N), by = key]
  cells[, `:=`(n_drawn = 0L, n_judged = 0L, n_reviewed = 0L)]
  cells[s[, .N, by = key], n_drawn := i.N, on = key]
  # a clip without agreement is settled, not replaced, so it still counts as waiting
  cells[v[, .(j = sum(verdict %in% c("correct", "incorrect")), n = sum(verdict != "disagreement")), by = key],
        `:=`(n_judged = i.j, n_reviewed = i.n), on = key]
  cells[, n_waiting := pmax(0L, n_drawn - n_reviewed)]
  cells[, n_left := pmax(0L, n_pool - n_drawn)]
  cells[, want := pmax(0, as.numeric(min_judged) - n_judged)]

  # species whose interval is too wide: more clips, shared by band size
  judged <- v[verdict %in% c("correct", "incorrect")]
  judged <- pam_judged_design(judged)
  judged[, cell := band_idx]
  judged[cells, n_pool := i.n_pool, on = key]
  judged <- judged[!is.na(n_pool)]
  species <- cells[, pam_weighted_precision(judged[scientific_name == .BY[[1L]]]),
                   by = scientific_name]
  species[, n_judged := NULL]
  species[, ci_width := ci_high - ci_low]
  if (!is.null(max_ci_width)) {
    for (sp in species[!is.na(ci_width) & ci_width > max_ci_width, scientific_name]) {
      row <- species[scientific_name == sp]
      more <- pam_clips_for_width(row$precision_est, row$n_eff, row$ci_width, max_ci_width)
      cells[scientific_name == sp, want := pmax(want, ceiling(more * n_pool / sum(n_pool)))]
    }
  }
  cells[, n_extra := as.integer(pmin(n_left, pmax(0, want - n_waiting)))]
  sums <- cells[, .(n_pool = sum(n_pool), n_drawn = sum(n_drawn), n_judged = sum(n_judged),
                    n_waiting = sum(n_waiting), n_extra = sum(n_extra),
                    short = any(want > 0), n_left = sum(n_left)), by = scientific_name]
  species <- merge(species, sums, by = "scientific_name")
  species[, status := data.table::fcase(
    n_extra > 0L, "draw more",
    short & n_waiting > 0L, "review the waiting clips",
    short, "all events reviewed",
    default = "enough")]
  species[, c("short", "n_left") := NULL]
  data.table::setcolorder(species, c("scientific_name", "status", "n_pool", "n_drawn", "n_judged",
                                     "n_waiting", "n_extra"))
  data.table::setorder(species, -n_extra, scientific_name)
  cells[, band := pam_band_label(band_idx, bands)]
  data.table::setorder(cells, scientific_name, band_idx)
  if ("common_name" %in% names(p)) {
    nm <- unique(p[, .(scientific_name, common_name)], by = "scientific_name")
    cells[nm, common_name := i.common_name, on = "scientific_name"]
    species[nm, common_name := i.common_name, on = "scientific_name"]
  }
  keep <- c("scientific_name", "common_name", "band", "n_pool", "n_drawn", "n_judged",
            "n_waiting", "n_extra")
  list(cells = cells[, intersect(keep, names(cells)), with = FALSE], species = species[])
}

#' Extra clips until an interval is narrow enough (internal)
#'
#' @param p Precision so far.
#' @param n_eff Effective number of judged clips.
#' @param width Present width of the 95% interval.
#' @param target Wanted width.
#' @return Number of extra clips (0 when none are needed).
#' @keywords internal
#' @noRd
pam_clips_for_width <- function(p, n_eff, width, target) {
  if (is.na(width) || width <= target) return(0)
  n <- 1:5000
  ci <- pam_wilson_ci(p * n, n)
  need <- n[which(ci$high - ci$low <= target)[1L]]
  if (is.na(need)) need <- max(n)
  # an interval wider than its own clip count explains (clips sharing recordings)
  # stays wider by the same factor
  now <- pam_wilson_ci(p * n_eff, n_eff)
  factor <- max(1, width / (now$high - now$low))^2
  max(1, ceiling(need * factor - n_eff))
}
