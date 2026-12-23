# Stage 8: Figures of the report
# Each function takes the list from pam_report_data() and returns a ggplot, or
# NULL when there is nothing to draw.

utils::globalVariables(c("fill_value", "name", "hours_label", "group", "x", "y", "shown", "week",
                         "removed_label", "low", "high", "n_label", "site_label", "value", "index",
                         "hour_start", "hour_end", "rate", "strip"))

#' Colours of the report (internal)
#'
#' The three groups can be told apart with the common forms of colour
#' blindness; the strips run from light to dark in one hue.
#' @keywords internal
#' @noRd
pam_rep_colours <- function() {
  list(ink = "#2b2a25", muted = "#6b6658", line = "#d9d1bf", paper = "#f3eee3",
       main = "#237a4b", low = "#dfe6d2", high = "#174f31", removed = "#b5513a", night = "#2b77ad",
       groups = c("#2b77ad", "#c07a1e", "#237a4b", "#a84a8a"))
}

#' Theme shared by all figures of the report (internal)
#' @param grid Direction of the grid lines: "x", "y" or "none".
#' @keywords internal
#' @noRd
pam_rep_theme <- function(grid = "y") {
  k <- pam_rep_colours()
  line <- ggplot2::element_line(colour = k$line, linewidth = 0.3)
  none <- ggplot2::element_blank()
  ggplot2::theme_minimal(base_size = 11) +
    ggplot2::theme(
      text = ggplot2::element_text(colour = k$ink),
      axis.text = ggplot2::element_text(colour = k$muted),
      axis.title = ggplot2::element_text(colour = k$muted, size = 9.5),
      panel.grid.major.x = if (grid == "x") line else none,
      panel.grid.major.y = if (grid == "y") line else none,
      panel.grid.minor = none,
      plot.background = ggplot2::element_rect(fill = "transparent", colour = NA),
      panel.background = ggplot2::element_rect(fill = "transparent", colour = NA),
      legend.position = "top", legend.justification = "left",
      legend.title = ggplot2::element_text(size = 9.5, colour = k$muted),
      legend.text = ggplot2::element_text(size = 9.5, colour = k$muted),
      strip.text = ggplot2::element_text(hjust = 0, face = "bold", colour = k$ink),
      panel.spacing.x = ggplot2::unit(16, "pt"),
      plot.margin = ggplot2::margin(4, 16, 4, 2))
}

#' @keywords internal
#' @noRd
pam_rep_strip_scale <- function(name, ...) {
  k <- pam_rep_colours()
  ggplot2::scale_fill_gradient(name = name, low = k$low, high = k$high, na.value = "transparent", ...,
                               guide = ggplot2::guide_colourbar(barheight = 0.5, barwidth = 8, title.vjust = 1))
}

#' Species labels that stay unique (internal)
#' @keywords internal
#' @noRd
pam_rep_labels <- function(common, scientific) {
  twice <- common %in% common[duplicated(common)]
  ifelse(twice | !nzchar(common), scientific, common)
}

#' Most detected species of the report (internal)
#' @keywords internal
#' @noRd
pam_rep_top <- function(data, n) {
  sp <- data$species_summary
  if (is.null(sp) || !nrow(sp)) return(NULL)
  sp <- utils::head(sp, n)
  sp[, name := pam_rep_labels(common_name, scientific_name)]
  sp[]
}

#' Recorded hours per site over time (internal)
#' @keywords internal
#' @noRd
pam_fig_effort <- function(data) {
  e <- data$effort
  if (is.null(e) || !nrow(e)) return(NULL)
  e <- data.table::copy(e)
  # with a long survey a day is too narrow to see, so days are added up to weeks
  span <- as.integer(max(e$occasion_date) - min(e$occasion_date)) + 1L
  step <- if (span > 92L) 7L else 1L
  e[, x := min(occasion_date) + step * (as.integer(occasion_date - min(occasion_date)) %/% step)]
  e <- e[, .(fill_value = sum(effort_hours)), by = .(site_id, x)]
  e[, site_label := factor(site_id, levels = rev(sort(unique(site_id))))]
  ggplot2::ggplot(e, ggplot2::aes(x = x + (step - 1) / 2, y = site_label, fill = fill_value)) +
    ggplot2::geom_tile(width = step * 0.92, height = 0.82) +
    pam_rep_strip_scale(if (step == 7L) "Hours per week" else "Hours per day", limits = c(0, NA)) +
    ggplot2::scale_x_date(expand = ggplot2::expansion(add = 0.6), labels = function(d) pam_rep_date(d, year = FALSE)) +
    ggplot2::labs(x = NULL, y = NULL) + pam_rep_theme("none")
}

#' From raw detections to kept events (internal)
#' @keywords internal
#' @noRd
pam_fig_funnel <- function(data) {
  f <- data$funnel
  if (is.null(f) || !nrow(f)) return(NULL)
  f <- data.table::copy(f); k <- pam_rep_colours()
  f[, step := factor(step, levels = rev(step))]
  f[, removed_label := ifelse(removed > 0, sprintf("%s  (-%s)", pam_rep_num(kept), pam_rep_num(removed)), pam_rep_num(kept))]
  ggplot2::ggplot(f, ggplot2::aes(y = step)) +
    ggplot2::geom_col(ggplot2::aes(x = kept + removed), fill = k$removed, alpha = 0.55, width = 0.5) +
    ggplot2::geom_col(ggplot2::aes(x = kept), fill = k$main, width = 0.5) +
    ggplot2::geom_text(ggplot2::aes(x = kept + removed, label = removed_label), hjust = -0.08, size = 3.1, colour = k$ink) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.85)), breaks = NULL) +
    ggplot2::scale_y_discrete(labels = function(s) vapply(s, function(z) paste(strwrap(z, 26), collapse = "\n"), "")) +
    ggplot2::labs(x = NULL, y = NULL) + pam_rep_theme("none")
}

#' Most detected species (internal)
#' @keywords internal
#' @noRd
pam_fig_species <- function(data, top_n = 12L) {
  sp <- pam_rep_top(data, top_n)
  if (is.null(sp)) return(NULL)
  k <- pam_rep_colours()
  sp[, name := factor(name, levels = rev(name))]
  ggplot2::ggplot(sp, ggplot2::aes(x = events, y = name)) +
    ggplot2::geom_col(fill = k$main, width = 0.6) +
    ggplot2::geom_text(ggplot2::aes(label = pam_rep_num(events)), hjust = -0.15, size = 3.1, colour = k$ink) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.18)), breaks = NULL) +
    ggplot2::labs(x = NULL, y = NULL) + pam_rep_theme("none")
}

#' Where each species was found (internal)
#' @keywords internal
#' @noRd
pam_fig_presence <- function(data, top_n = 12L) {
  sp <- pam_rep_top(data, top_n); p <- data$presence
  if (is.null(sp) || is.null(p) || data.table::uniqueN(p$site_id) < 2L) return(NULL)
  all <- data.table::CJ(scientific_name = sp$scientific_name, site_id = sort(unique(data$effort$site_id)))
  all[p, share := i.share, on = c("scientific_name", "site_id")]
  all[sp, name := i.name, on = "scientific_name"]
  all[, name := factor(name, levels = rev(sp$name))]
  ggplot2::ggplot(all, ggplot2::aes(x = site_id, y = name, fill = share)) +
    ggplot2::geom_tile(fill = "#e9e3d4", width = 0.88, height = 0.82) +
    ggplot2::geom_tile(width = 0.88, height = 0.82) +
    pam_rep_strip_scale("Share of days", limits = c(0, 1), breaks = c(0, 0.5, 1), labels = c("0", "half", "all")) +
    ggplot2::labs(x = NULL, y = NULL) + pam_rep_theme("none") +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 90, vjust = 0.5, hjust = 1, size = 7.5),
                   legend.margin = ggplot2::margin(r = 14))
}

#' Groups for colour: the grids, when there are two to four (internal)
#' @keywords internal
#' @noRd
pam_rep_groups <- function(data, site_id) {
  w <- data$site_info
  if (is.null(w)) return(NULL)
  g <- as.character(w$grid[match(site_id, w$site_id)])
  n <- length(unique(g))
  # one site per grid is no grouping, only a colour per bar
  if (anyNA(g) || n < 2L || n > 4L || n == length(unique(site_id))) NULL else factor(g)
}

#' Richness per site (internal)
#' @keywords internal
#' @noRd
pam_fig_richness <- function(data) {
  r <- data$richness_sites
  if (is.null(r) || !nrow(r)) return(NULL)
  r <- data.table::copy(r); k <- pam_rep_colours()
  g <- pam_rep_groups(data, r$site_id)
  r[, group := if (is.null(g)) "all" else g]
  r[, name := factor(sprintf("%s  (%s h)", site_id, pam_rep_num(effort_hours, 0L)), levels = rev(sprintf("%s  (%s h)", site_id, pam_rep_num(effort_hours, 0L))))]
  p <- ggplot2::ggplot(r, ggplot2::aes(x = richness, y = name, fill = group)) +
    ggplot2::geom_col(width = 0.6) +
    ggplot2::geom_text(ggplot2::aes(label = richness), hjust = -0.25, size = 3.1, colour = k$ink) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = c(0, 0.12)), breaks = NULL) +
    ggplot2::labs(x = NULL, y = NULL) + pam_rep_theme("none")
  if (is.null(g)) p + ggplot2::scale_fill_manual(values = c(all = k$main), guide = "none") else
    p + ggplot2::scale_fill_manual(name = "Grid", values = k$groups)
}

#' Species accumulation (internal)
#' @keywords internal
#' @noRd
pam_fig_accumulation <- function(data) {
  a <- data$richness_accumulation; est <- data$richness_estimates
  if (is.null(a) || nrow(a) < 3L) return(NULL)
  k <- pam_rep_colours()
  p <- ggplot2::ggplot(a, ggplot2::aes(x = n_sites, y = richness)) +
    ggplot2::geom_line(colour = k$main, linewidth = 0.9) +
    ggplot2::geom_point(colour = k$main, size = 2.2) +
    ggplot2::scale_x_continuous(breaks = function(l) unique(round(pretty(l)))) +
    ggplot2::labs(x = "Number of sites", y = "Expected number of species") + pam_rep_theme("y")
  top <- max(a$richness)
  if (!is.null(est) && nrow(est) && est$n_sites[1L] >= 5 && is.finite(est$chao2[1L])) {
    top <- max(top, est$chao2[1L])
    p <- p + ggplot2::geom_hline(yintercept = est$chao2[1L], linetype = "dashed", colour = k$muted) +
      ggplot2::annotate("text", x = min(a$n_sites), y = est$chao2[1L], vjust = -0.6, hjust = 0, size = 3.1,
                        colour = k$muted, label = paste("Chao2 estimate:", pam_rep_num(est$chao2[1L])))
  }
  p + ggplot2::coord_cartesian(ylim = c(0, top * 1.12))
}

#' Map of the sites, only when they are far enough apart to see (internal)
#' @keywords internal
#' @noRd
pam_fig_map <- function(data) {
  w <- data$site_info; r <- data$richness_sites
  if (is.null(w) || is.null(r) || !all(c("latitude", "longitude") %in% names(w))) return(NULL)
  w <- merge(w[!is.na(latitude) & !is.na(longitude)], r[, .(site_id, richness)], by = "site_id")
  if (nrow(w) < 3L) return(NULL)
  span <- max(diff(range(w$latitude)), diff(range(w$longitude)))
  # number of places that stay apart when the map is drawn (dots cover about 3% of its width)
  spots <- unique(w[, .(round(latitude / (span * 0.03 + 1e-9)), round(longitude / (span * 0.03 + 1e-9)))])
  if (span < 0.002 || nrow(spots) < max(3L, 0.6 * nrow(w))) return(NULL)
  k <- pam_rep_colours()
  ggplot2::ggplot(w, ggplot2::aes(x = longitude, y = latitude)) +
    ggplot2::geom_point(ggplot2::aes(size = richness), colour = k$main, alpha = 0.75) +
    ggplot2::geom_text(ggplot2::aes(label = site_id), size = 2.9, vjust = -1.3, colour = k$ink, check_overlap = TRUE) +
    ggplot2::scale_size_area(name = "Species", max_size = 7) +
    ggplot2::scale_x_continuous(expand = ggplot2::expansion(mult = 0.12)) +
    ggplot2::scale_y_continuous(expand = ggplot2::expansion(mult = 0.12)) +
    ggplot2::coord_quickmap() + ggplot2::labs(x = "Longitude", y = "Latitude") + pam_rep_theme("y")
}

#' Activity over the day (internal)
#' @keywords internal
#' @noRd
pam_fig_activity <- function(data, n = 6L) {
  d <- data$activity_density; sp <- pam_rep_top(data, 50L)
  if (is.null(d) || is.null(sp)) return(NULL)
  keep <- utils::head(sp[scientific_name %in% d[!is.na(density), scientific_name]], n)
  if (!nrow(keep)) return(NULL)
  k <- pam_rep_colours()
  d <- d[scientific_name %in% keep$scientific_name]
  lab <- sprintf("%s (%s)", keep$name, pam_rep_num(keep$events))
  d[, name := factor(lab[match(scientific_name, keep$scientific_name)], levels = lab)]
  d[, shown := !is.na(density)]
  d[, strip := data.table::rleid(shown), by = scientific_name]
  p <- ggplot2::ggplot(d, ggplot2::aes(x = hour, y = density, group = strip))
  sun <- data$project$sun
  if (!is.null(sun)) {
    night <- data.frame(hour_start = c(0, sun[2L]), hour_end = c(sun[1L], 24))
    p <- p + ggplot2::geom_rect(data = night, ggplot2::aes(xmin = hour_start, xmax = hour_end), ymin = -Inf, ymax = Inf,
                                fill = k$night, alpha = 0.10, inherit.aes = FALSE)
  }
  p + ggplot2::geom_area(data = d[shown == TRUE], fill = k$main, alpha = 0.18, position = "identity") +
    ggplot2::geom_line(data = d[shown == TRUE], ggplot2::aes(linetype = ifelse(reliable, "10 detections or more", "fewer than 10 detections")),
                       colour = k$main, linewidth = 0.8) +
    ggplot2::scale_linetype_manual(name = NULL, values = c("10 detections or more" = "solid", "fewer than 10 detections" = "22"),
                                   guide = if (all(d$reliable)) "none" else "legend") +
    ggplot2::facet_wrap(~name, ncol = if (nrow(keep) > 4L) 3L else 2L) +
    ggplot2::scale_x_continuous(breaks = seq(0, 24, 6), limits = c(0, 24), expand = c(0, 0)) +
    ggplot2::scale_y_continuous(breaks = NULL, expand = ggplot2::expansion(mult = c(0, 0.08))) +
    ggplot2::labs(x = "Hour of the day", y = "Activity") + pam_rep_theme("none")
}

#' Activity by week (internal)
#' @keywords internal
#' @noRd
pam_fig_weeks <- function(data, top_n = 12L) {
  a <- data$activity_week; sp <- pam_rep_top(data, top_n)
  if (is.null(a) || is.null(sp) || data.table::uniqueN(a$period) < 3L) return(NULL)
  a <- a[scientific_name %in% sp$scientific_name & !is.na(detections_per_hour)]
  if (!nrow(a)) return(NULL)
  a[, name := factor(sp$name[match(scientific_name, sp$scientific_name)], levels = rev(sp$name))]
  # each species against its own best week, so quiet species can be read too
  a[, share := if (max(detections_per_hour) > 0) detections_per_hour / max(detections_per_hour) else 0, by = scientific_name]
  a[, week := as.Date(period)]
  ggplot2::ggplot(a, ggplot2::aes(x = week, y = name, fill = share)) +
    ggplot2::geom_tile(width = 6.4, height = 0.82) +
    pam_rep_strip_scale("Share of the species' best week", limits = c(0, 1), breaks = c(0, 0.5, 1)) +
    ggplot2::scale_x_date(labels = function(d) pam_rep_date(d, year = FALSE)) +
    ggplot2::labs(x = NULL, y = NULL) + pam_rep_theme("none")
}

#' Estimated share of correct detections per species (internal)
#' @keywords internal
#' @noRd
pam_fig_precision <- function(data, top_n = 12L) {
  sp <- data$species_summary
  if (is.null(sp) || !any(sp$n_judged > 0, na.rm = TRUE)) return(NULL)
  sp <- utils::head(sp[n_judged > 0 & !is.na(precision_est)], top_n)
  if (!nrow(sp)) return(NULL)
  k <- pam_rep_colours()
  sp[, name := sprintf("%s  (n = %d)", pam_rep_labels(common_name, scientific_name), n_judged)]
  sp[, name := factor(name, levels = rev(name))]
  ggplot2::ggplot(sp, ggplot2::aes(x = precision_est, y = name)) +
    ggplot2::geom_linerange(ggplot2::aes(xmin = ci_low, xmax = ci_high), colour = k$main, alpha = 0.45, linewidth = 1.6, na.rm = TRUE) +
    ggplot2::geom_point(colour = k$main, size = 2.8) +
    ggplot2::scale_x_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.25), labels = function(v) paste0(100 * v, "%")) +
    ggplot2::labs(x = paste0("Estimated share correct", if (!all(is.na(sp$ci_low))) ", with 95% interval"), y = NULL) + pam_rep_theme("x")
}

#' Precision and recall against the confidence threshold (internal)
#' @keywords internal
#' @noRd
pam_fig_thresholds <- function(data) {
  parts <- list()
  p <- data$by_threshold
  if (!is.null(p) && all(c("ci_low", "ci_high") %in% names(p))) {
    parts$p <- p[scientific_name == "ALL" & !is.na(precision_est),
                 .(x = min_confidence, y = precision_est, low = ci_low, high = ci_high, group = "Correct among the detections (precision)")]
  }
  r <- data$recall
  if (!is.null(r) && all(c("recall", "recall_low", "recall_high", "threshold") %in% names(r))) {
    parts$r <- r[scientific_name == "ALL" & !is.na(recall),
                 .(x = threshold, y = recall, low = recall_low, high = recall_high, group = "Found among the birds heard (recall)")]
  }
  d <- data.table::rbindlist(parts)
  if (!nrow(d) || data.table::uniqueN(d$x) < 2L) return(NULL)
  k <- pam_rep_colours()
  ggplot2::ggplot(d, ggplot2::aes(x = x, y = y)) +
    ggplot2::geom_ribbon(ggplot2::aes(ymin = low, ymax = high), fill = k$main, alpha = 0.15, na.rm = TRUE) +
    ggplot2::geom_line(colour = k$main, linewidth = 0.9) + ggplot2::geom_point(colour = k$main, size = 2.2) +
    ggplot2::facet_wrap(~group) +
    ggplot2::scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.25), labels = function(v) paste0(100 * v, "%")) +
    ggplot2::labs(x = "Lowest confidence kept", y = NULL) + pam_rep_theme("y")
}

#' Calibration curves (internal)
#' @keywords internal
#' @noRd
pam_fig_calibration <- function(data, n = 6L, score_scale = "logit") {
  m <- data$calibration; sp <- data$species_summary
  if (is.null(m) || is.null(sp)) return(NULL)
  m <- m[status == "ok" & scientific_name != "ALL" & scientific_name %in% sp$scientific_name]
  m <- utils::head(m[order(match(scientific_name, sp$scientific_name))], n)
  if (!nrow(m)) return(NULL)
  k <- pam_rep_colours()
  common <- pam_rep_labels(sp$common_name, sp$scientific_name)
  lab <- sprintf("%s (n = %d)", common[match(m$scientific_name, sp$scientific_name)], m$n_judged)
  score <- seq(0.05, 0.99, length.out = 60L)
  d <- data.table::rbindlist(lapply(seq_len(nrow(m)), function(i) {
    data.table::data.table(name = lab[i], x = score,
                           y = stats::plogis(m$intercept[i] + m$slope[i] * pam_calib_x(score, score_scale)))[
                             x >= m$score_min[i] & x <= m$score_max[i]]
  }))
  d[, name := factor(name, levels = lab)]
  t <- data$calibration_thresholds
  p <- ggplot2::ggplot(d, ggplot2::aes(x = x, y = y))
  if (!is.null(t)) {
    t <- t[scientific_name %in% m$scientific_name & !is.na(threshold)]
    t[, name := factor(lab[match(scientific_name, m$scientific_name)], levels = lab)]
    if (nrow(t)) p <- p + ggplot2::geom_vline(data = t, ggplot2::aes(xintercept = threshold), linetype = "dashed", colour = k$muted)
  }
  p + ggplot2::geom_line(colour = k$main, linewidth = 0.9) + ggplot2::facet_wrap(~name, ncol = 3L) +
    ggplot2::scale_y_continuous(limits = c(0, 1), breaks = c(0, 0.5, 1), labels = function(v) paste0(100 * v, "%")) +
    ggplot2::scale_x_continuous(limits = c(0, 1), breaks = c(0, 0.5, 1)) +
    ggplot2::labs(x = "Confidence", y = "Chance of being correct") + pam_rep_theme("y")
}

#' Naive occupancy (internal)
#' @keywords internal
#' @noRd
pam_fig_occupancy <- function(data, top_n = 12L) {
  o <- data$occupancy
  if (is.null(o) || !all(c("naive_occupancy", "n_sites", "n_sites_detected") %in% names(o)) || !nrow(o)) return(NULL)
  k <- pam_rep_colours()
  o <- utils::head(o[order(-naive_occupancy, species)], top_n)
  o[, name := pam_rep_labels(pam_rep_common(species), species)]
  o[, name := factor(name, levels = rev(name))]
  ggplot2::ggplot(o, ggplot2::aes(x = naive_occupancy, y = name)) +
    ggplot2::geom_col(fill = k$main, width = 0.6) +
    ggplot2::geom_text(ggplot2::aes(label = sprintf("%d of %d", n_sites_detected, n_sites)), hjust = -0.12, size = 3.1, colour = k$ink) +
    ggplot2::scale_x_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.25), labels = function(v) paste0(100 * v, "%"),
                                expand = ggplot2::expansion(mult = c(0, 0.12))) +
    ggplot2::labs(x = "Sites with a detection", y = NULL) + pam_rep_theme("x")
}

#' Acoustic indices over the day (internal)
#' @keywords internal
#' @noRd
pam_fig_soundscape <- function(data) {
  s <- data$soundscape
  if (is.null(s) || !all(c("grid", "hour") %in% names(s))) return(NULL)
  cols <- grep("_mean$", names(s), value = TRUE)
  if (!length(cols)) return(NULL)
  k <- pam_rep_colours()
  d <- data.table::melt(s, id.vars = c("grid", "hour"), measure.vars = cols, variable.name = "index")
  d <- d[is.finite(value)]
  if (!nrow(d)) return(NULL)
  d[, index := toupper(sub("_mean$", "", index))]
  n <- data.table::uniqueN(d$grid)
  p <- if (n <= 4L) {
    p <- ggplot2::ggplot(d, ggplot2::aes(x = hour, y = value, colour = factor(grid), group = grid)) +
      ggplot2::geom_line(linewidth = 0.8) + ggplot2::geom_point(size = 0.9)
    if (n == 1L) p + ggplot2::scale_colour_manual(values = k$main, guide = "none") else
      p + ggplot2::scale_colour_manual(name = "Grid", values = k$groups)
  } else {
    # too many grids for colours: every grid in grey, their median on top
    mid <- d[, .(value = stats::median(value)), by = .(index, hour)]
    ggplot2::ggplot(d, ggplot2::aes(x = hour, y = value)) +
      ggplot2::geom_line(ggplot2::aes(group = grid), colour = k$muted, alpha = 0.25, linewidth = 0.4) +
      ggplot2::geom_line(data = mid, colour = k$main, linewidth = 1)
  }
  p + ggplot2::facet_wrap(~index, scales = "free_y", ncol = 3L) +
    ggplot2::scale_x_continuous(breaks = seq(0, 24, 6)) +
    ggplot2::labs(x = "Hour of the day", y = NULL) + pam_rep_theme("y")
}
