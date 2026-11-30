# Activity and phenology patterns: detections per recorded hour, by hour of day,
# day, week or month, from the cleaned detections and the recording effort.

utils::globalVariables(c("period", "n_sites_surveyed", "relative_activity", "date",
                         "occasion_date", "hour", "n_detections", "effort_hours", "fill_value",
                         "detections_per_hour", "site_id", "confidence", "density", "panel",
                         "n_detections", "reliable", "scientific_name"))

#' Recording effort per site, date and hour of day (internal)
#'
#' Splits every recording over the clock hours it covers, so a recording from
#' 06:50 to 07:20 counts 10 minutes in hour 6 and 20 minutes in hour 7, and a
#' recording that crosses midnight counts in both days. Times are local clock
#' times; the one-hour shift at a daylight-saving change is ignored.
#'
#' @param master Master table of usable recordings with `site_id`,
#'   `start_time` (POSIXct), `duration_s`, `qc_pass` and `in_deployment`.
#' @param tz Time zone for the clock hours.
#' @return A data.table: `site_id`, `date` (Date), `hour` (0-23) and
#'   `effort_hours`.
#' @keywords internal
#' @noRd
pam_hourly_effort <- function(master, tz = "Asia/Kolkata") {
  empty <- data.table::data.table(
    site_id = character(), date = as.Date(character()), hour = integer(),
    effort_hours = numeric())
  dt <- master[qc_pass == TRUE & in_deployment == TRUE & !is.na(start_time) &
                 !is.na(duration_s) & duration_s > 0.001]
  if (nrow(dt) == 0L) return(empty)

  start <- dt$start_time
  attr(start, "tzone") <- tz
  day_number <- as.integer(as.Date(format(start, "%Y-%m-%d")))
  second_of_day <- as.integer(format(start, "%H")) * 3600 +
    as.integer(format(start, "%M")) * 60 + as.integer(format(start, "%S"))
  t_start <- day_number * 86400 + second_of_day      # seconds on a local clock scale
  t_end <- t_start + dt$duration_s
  first_slot <- floor(t_start / 3600)
  last_slot <- floor((t_end - 1e-6) / 3600)
  n_slots <- as.integer(last_slot - first_slot + 1)

  row <- rep(seq_len(nrow(dt)), times = n_slots)
  slot <- first_slot[row] + sequence(n_slots) - 1
  overlap_s <- pmin(t_end[row], (slot + 1) * 3600) - pmax(t_start[row], slot * 3600)
  out <- data.table::data.table(
    site_id = dt$site_id[row],
    date = as.Date(slot %/% 24, origin = "1970-01-01"),
    hour = as.integer(slot %% 24),
    effort_hours = overlap_s / 3600)
  out[, .(effort_hours = sum(effort_hours)), by = .(site_id, date, hour)]
}

#' Period that a date and hour belong to (internal)
#'
#' @param date A Date vector.
#' @param hour Hour of day (0-23), used for `by = "hour"`.
#' @param by One of "hour", "day", "week" (starting on Monday) or "month".
#' @return Integer hours for "hour", otherwise the Date on which the period
#'   starts.
#' @keywords internal
#' @noRd
pam_period <- function(date, hour, by) {
  switch(by,
         hour = as.integer(hour),
         day = date,
         week = date - (as.integer(format(date, "%u")) - 1L),
         month = as.Date(format(date, "%Y-%m-01")),
         rlang::abort("`by` must be one of hour, day, week or month."))
}

#' Activity patterns: detections per recorded hour
#'
#' Counts the cleaned detections of each species in every hour of the day, day,
#' week or month, and divides them by the time that was recorded in that period.
#' Because the division uses recording effort, periods and sites that were
#' recorded for different lengths of time can be compared. Use it for daily
#' (diel) activity patterns and for seasonal patterns such as migration or
#' breeding timing.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run (sub-folder of paths$detections).
#' @param by The period: `"hour"` (hour of the day, pooled over all dates),
#'   `"day"`, `"week"` (weeks start on Monday) or `"month"`.
#' @param by_site If `FALSE` (the default), sites are pooled: the rate is all
#'   detections divided by all recorded hours. If `TRUE`, one row per site.
#' @param species Optional species to keep: scientific names, common names or
#'   species labels, in any capitalization. `NULL` keeps all.
#' @param thresholds Optional per-species thresholds (a data frame, or the path
#'   of a CSV file, with `scientific_name` and `threshold`), for example from
#'   `pam_species_thresholds()`. They are applied on top of Stage 4 and can only
#'   remove more events.
#' @param min_effort_hours Periods with less recorded time than this get no
#'   rate (`NA`) and `sufficient = FALSE`. Default 0 keeps every period with any
#'   recording.
#' @param write If `TRUE`, also save the table as
#'   `<outputs>/<run_id>/activity_<by>.csv`. Nothing is written by default.
#' @return A data.table with one row per period and species (and per site when
#'   `by_site = TRUE`): `period` (hour 0-23, or the first day of the period),
#'   `species`, `scientific_name`, `n_detections`, `effort_hours`,
#'   `detections_per_hour`, `relative_activity` (the rate divided by the
#'   species' highest rate, so 1 marks its peak), `sufficient` and, for pooled
#'   tables, `n_sites_surveyed` and `n_sites_detected`. Periods with recordings
#'   but no detection get 0. Periods with no recording have no row. The choices
#'   are stored in the attributes `by` and `by_site`.
#' @details
#' ## What the rate means
#' `detections_per_hour` is the number of detected events (Stage 4 merges
#' overlapping BirdNET windows into events) per hour of recording. It is an
#' activity index: it depends on how often and how loudly animals call, not only
#' on how many are present, and on the confidence thresholds used. Compare it
#' between periods and sites for the same species, and avoid comparing raw
#' rates between species.
#'
#' ## Time of day
#' Hours are local clock hours of the project time zone. A recording is split
#' over the hours it covers, so effort is exact for recordings that start part
#' way through an hour or cross midnight.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' act <- suppressMessages(pam_activity(ex$cfg, by = "hour"))
#' as.data.frame(act)[, c("period", "species", "n_detections", "detections_per_hour")]
#' # one row per site and day
#' day <- suppressMessages(pam_activity(ex$cfg, by = "day", by_site = TRUE))
#' head(as.data.frame(day)[, c("site_id", "period", "species", "n_detections")], 4)
#' @seealso [pam_plot_activity()], [pam_detection_table()]
#' @export
pam_activity <- function(cfg, run_id = cfg$birdnet$run_id,
                         by = c("hour", "day", "week", "month"), by_site = FALSE,
                         species = NULL, thresholds = NULL, min_effort_hours = 0,
                         write = FALSE) {
  by <- match.arg(by)
  by_unit <- by                       # plain name for use inside data.table calls
  stage <- "07_activity"; log_dir <- cfg$paths$logs
  if (!is.logical(by_site) || length(by_site) != 1L || is.na(by_site)) {
    rlang::abort("`by_site` must be TRUE or FALSE.")
  }
  if (!is.numeric(min_effort_hours) || length(min_effort_hours) != 1L ||
      is.na(min_effort_hours) || min_effort_hours < 0) {
    rlang::abort("`min_effort_hours` must be a single number of 0 or more.")
  }
  thresholds <- pam_read_thresholds(thresholds, "thresholds")

  sm <- pam_site_master(cfg)
  ev <- pam_prepare_events(cfg, run_id, sm$master, thresholds = thresholds, species = species)
  det <- ev$det
  species_tab <- ev$species_tab
  if (nrow(species_tab) == 0L) {
    rlang::abort("No detections to summarise (check the species selection and Stage 4).")
  }

  keys <- if (by_site) c("site_id", "period") else "period"
  effort <- pam_hourly_effort(sm$master, sm$tz)
  effort[, period := pam_period(date, hour, by_unit)]
  eff <- effort[, .(effort_hours = sum(effort_hours),
                    n_sites_surveyed = data.table::uniqueN(site_id)), by = keys]
  if (nrow(eff) == 0L) rlang::abort("No usable recordings found in the master table.")

  by_cols <- c(keys, "species", "scientific_name")
  det <- det[!is.na(hour)]
  if (nrow(det)) {
    det[, period := pam_period(occasion_date, hour, by_unit)]
    counts <- det[, .(n_detections = .N, n_sites_detected = data.table::uniqueN(site_id)),
                  by = by_cols]
    known <- eff[, keys, with = FALSE]
    n_orphan <- nrow(counts[!known, on = keys])
    if (n_orphan > 0L) {
      pam_log("WARN", sprintf("%d period-species rows have detections but no recording effort; dropped",
                              n_orphan), stage, log_dir)
    }
    counts <- counts[known, on = keys, nomatch = NULL]
  } else {
    counts <- eff[0L, keys, with = FALSE]
    counts[, `:=`(species = character(), scientific_name = character(),
                  n_detections = integer(), n_sites_detected = integer())]
  }

  n_eff <- nrow(eff); n_sp <- nrow(species_tab)
  skeleton <- cbind(eff[rep(seq_len(n_eff), times = n_sp)],
                    species_tab[rep(seq_len(n_sp), each = n_eff)])
  out <- merge(skeleton, counts, by = by_cols, all.x = TRUE, sort = FALSE)
  out[is.na(n_detections), `:=`(n_detections = 0L, n_sites_detected = 0L)]

  out[, sufficient := effort_hours >= min_effort_hours]
  out[, detections_per_hour := data.table::fifelse(sufficient & effort_hours > 0,
                                                   n_detections / effort_hours, NA_real_)]
  group_cols <- c("species", if (by_site) "site_id")
  out[, relative_activity := {
    peak <- suppressWarnings(max(detections_per_hour, na.rm = TRUE))
    if (is.finite(peak) && peak > 0) detections_per_hour / peak else NA_real_
  }, by = group_cols]
  if (by_site) out[, c("n_sites_surveyed", "n_sites_detected") := NULL]

  first <- c(if (by_site) "site_id", "period", "species", "scientific_name")
  data.table::setcolorder(out, first)
  data.table::setorderv(out, c(if (by_site) "site_id", "species", "period"))
  attr(out, "by") <- by
  attr(out, "by_site") <- by_site

  pam_log("INFO", sprintf("Activity by %s: %d rows, %d species, %d periods", by, nrow(out),
                          data.table::uniqueN(out$species), data.table::uniqueN(out$period)),
          stage, log_dir)

  if (isTRUE(write)) {
    path <- file.path(cfg$paths$outputs, run_id, sprintf("activity_%s.csv", by))
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
    pam_write_csv_atomic(out, path)
    pam_log("INFO", sprintf("Activity table written to %s", path), stage, log_dir)
  }
  out[]
}

#' Von Mises kernel on the 24-hour clock (internal)
#'
#' A smoothing kernel for time of day: it wraps around, so 23:30 and 00:30 are
#' neighbors. The scaled Bessel function keeps it stable for small bandwidths.
#'
#' @param d Differences in hours (any numeric array).
#' @param kappa Concentration; larger means less smoothing.
#' @return The kernel values, per hour (they integrate to 1 over 24 hours).
#' @keywords internal
#' @noRd
pam_vonmises_kernel <- function(d, kappa) {
  exp(kappa * (cos(2 * pi * d / 24) - 1)) / (24 * besselI(kappa, 0, expon.scaled = TRUE))
}

#' Check that a table is a pooled hour-of-day table from `pam_activity()` (internal)
#' @keywords internal
#' @noRd
pam_check_hour_table <- function(activity) {
  if (!is.data.frame(activity) || !identical(attr(activity, "by"), "hour")) {
    rlang::abort("`activity` must be a table from pam_activity(by = \"hour\").")
  }
  if ("site_id" %in% names(activity)) {
    rlang::abort("Use a pooled table: run pam_activity() with by_site = FALSE.")
  }
  invisible(TRUE)
}

#' Activity density: a smooth curve of activity over the 24 hours
#'
#' Smooths the hourly activity of each species into a curve with a circular
#' kernel, so the pattern is shown as a smooth density over the day instead of
#' as bars. The smoothing wraps around midnight and is corrected for the time
#' that was recorded in each hour.
#'
#' @param activity A pooled table from `pam_activity(by = "hour")`.
#' @param bw Smoothing, as the standard deviation of the kernel in hours
#'   (default 1, from 0.1 to 12). Larger values give a smoother curve.
#' @param min_events Species with fewer detections than this are flagged
#'   `reliable = FALSE`: a smooth curve from a handful of events says little.
#' @param step Spacing of the hours at which the curve is evaluated, such that
#'   24 / `step` is a whole number (default 0.1).
#' @param all_species If `TRUE`, also return a curve for all species together,
#'   named "All species".
#' @return A data.table with one row per species and point of the curve:
#'   `species`, `scientific_name`, `hour` (0 up to, not including, 24), `rate`
#'   (smoothed detections per recorded hour), `density` (the rate scaled to an
#'   area of 1, so species can be compared by timing), `n_detections` (all
#'   detections of the species) and `reliable`. `rate` and `density` are `NA`
#'   in hours with (almost) no recording nearby, instead of an extrapolation;
#'   the area is then 1 over the hours that were recorded. Species without
#'   detections are left out. The smoothing `bw` and the concentration `kappa`
#'   are stored in the attributes.
#' @details
#' For hour of day `s`, the smoothed detections `N(s)` and the smoothed recording
#' effort `E(s)` are the sums of the hourly detections and recorded hours, each
#' weighted by a von Mises kernel centered on the middle of the hour. The curve
#' is `N(s) / E(s)`, detections per recorded hour, which keeps the correction
#' for recording effort that [pam_activity()] applies. The density is that curve
#' divided by its area. This is the circular kernel density approach used for
#' daily activity patterns (Ridout and Linkie 2009), with the effort correction
#' added. Detections are first counted per whole hour, so features much
#' narrower than an hour cannot be seen.
#' @references
#' Ridout, M. S. and Linkie, M. (2009). Estimating overlap of daily activity
#' patterns from camera trap data. *Journal of Agricultural, Biological, and
#' Environmental Statistics* 14: 322-337. \doi{10.1198/jabes.2009.08038}
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' act <- suppressMessages(pam_activity(ex$cfg, by = "hour"))
#' dens <- pam_activity_density(act, all_species = TRUE)
#' head(as.data.frame(dens)[, c("species", "hour", "rate", "density")], 3)
#' @seealso [pam_plot_activity()], [pam_activity()]
#' @export
pam_activity_density <- function(activity, bw = 1, min_events = 10, step = 0.1,
                                 all_species = FALSE) {
  pam_check_hour_table(activity)
  if (!is.numeric(bw) || length(bw) != 1L || is.na(bw) || bw < 0.1 || bw > 12) {
    rlang::abort("`bw` must be a single number of hours from 0.1 to 12.")
  }
  if (!is.numeric(min_events) || length(min_events) != 1L || is.na(min_events) || min_events < 0) {
    rlang::abort("`min_events` must be a single number of 0 or more.")
  }
  if (!is.numeric(step) || length(step) != 1L || is.na(step) || step <= 0 || step > 1 ||
      abs(24 / step - round(24 / step)) > 1e-9) {
    rlang::abort("`step` must be a number up to 1 that divides 24 evenly, such as 0.1 or 0.25.")
  }
  if (!is.logical(all_species) || length(all_species) != 1L || is.na(all_species)) {
    rlang::abort("`all_species` must be TRUE or FALSE.")
  }
  dt <- data.table::as.data.table(activity)
  hours <- 0:23
  eff <- dt[!is.na(period), .(e = max(effort_hours, na.rm = TRUE)), by = period]
  e24 <- numeric(24)
  e24[eff$period + 1L] <- eff$e
  if (!any(e24 > 0)) rlang::abort("`activity` has no recording effort.")

  counts <- function(d) {
    n24 <- numeric(24)
    s <- d[!is.na(period), .(n = sum(n_detections)), by = period]
    n24[s$period + 1L] <- s$n
    n24
  }
  curves <- lapply(split(dt, by = c("species", "scientific_name"), drop = TRUE), function(d) {
    list(species = d$species[1L], scientific_name = d$scientific_name[1L], n24 = counts(d))
  })
  if (all_species) {
    curves <- c(curves, list(list(species = "All species", scientific_name = "All species",
                                  n24 = counts(dt))))
  }

  kappa <- (24 / (2 * pi * bw))^2
  grid <- seq(0, 24 - step, by = step)
  kern <- pam_vonmises_kernel(outer(grid, hours + 0.5, "-"), kappa)
  e_s <- as.numeric(kern %*% e24)
  covered <- e_s >= 0.05 * max(e_s)

  out <- data.table::rbindlist(lapply(curves, function(cv) {
    total <- sum(cv$n24)
    if (total <= 0) return(NULL)
    rate <- ifelse(covered, as.numeric(kern %*% cv$n24) / e_s, NA_real_)
    area <- sum(rate, na.rm = TRUE) * step
    data.table::data.table(species = cv$species, scientific_name = cv$scientific_name,
                           hour = grid, rate = rate, density = rate / area,
                           n_detections = as.integer(total), reliable = total >= min_events)
  }))
  if (nrow(out) == 0L) {
    out <- data.table::data.table(species = character(), scientific_name = character(),
                                  hour = numeric(), rate = numeric(), density = numeric(),
                                  n_detections = integer(), reliable = logical())
  }
  data.table::setorderv(out, c("species", "hour"))
  attr(out, "bw") <- bw
  attr(out, "kappa") <- kappa
  out[]
}

#' Plot activity patterns
#'
#' Draws the result of [pam_activity()] with one panel per species. For the hour
#' of the day the default is a smooth kernel density curve (see
#' [pam_activity_density()]); bars are still available with `kind = "bars"`.
#' Days, weeks and months are drawn as a line.
#'
#' @param activity A pooled table from `pam_activity(by_site = FALSE)`.
#' @param species Optional species (scientific or common name as in the table)
#'   to plot; `NULL` plots all.
#' @param relative If `TRUE`, plot each species relative to its own peak (1 =
#'   the peak) so species can be compared by timing; for days, weeks and months
#'   and for bars this is `relative_activity`. Otherwise the curve is the activity
#'   density (area 1), or detections per recorded hour for bars and lines.
#' @param kind For hour tables: `"density"` (default) for the smooth curve or
#'   `"bars"` for one bar per hour. Ignored for days, weeks and months.
#' @param bw Smoothing of the density curve in hours (see
#'   [pam_activity_density()]).
#' @param min_events Density curves of species with fewer detections than this
#'   are dashed, because they say little.
#' @return A ggplot object.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' act <- suppressMessages(pam_activity(ex$cfg, by = "hour"))
#' p <- pam_plot_activity(act)
#' class(p)
#' @seealso [pam_activity_density()], [pam_plot_heatmap()]
#' @export
pam_plot_activity <- function(activity, species = NULL, relative = FALSE,
                              kind = c("density", "bars"), bw = 1, min_events = 10) {
  kind <- match.arg(kind)
  by <- attr(activity, "by")
  if (is.null(by)) rlang::abort("`activity` must be a table from pam_activity().")
  if ("site_id" %in% names(activity)) {
    rlang::abort("Plot a pooled table: run pam_activity() with by_site = FALSE.")
  }
  dt <- data.table::copy(data.table::as.data.table(activity))
  if (!is.null(species)) {
    wanted <- species
    dt <- dt[species %in% wanted | scientific_name %in% wanted]
    if (nrow(dt) == 0L) rlang::abort("None of the requested species are in `activity`.")
  }
  rel <- isTRUE(relative)
  x_label <- c(hour = "Hour of day", day = "Day", week = "Week starting",
               month = "Month starting")[[by]]

  if (by == "hour" && kind == "density") {
    attr(dt, "by") <- "hour"
    dens <- pam_activity_density(dt, bw = bw, min_events = min_events)
    if (nrow(dens) == 0L) {
      rlang::abort("No detections to draw a density curve for. Try kind = \"bars\".")
    }
    if (rel) {
      dens[, density := {
        peak <- suppressWarnings(max(density, na.rm = TRUE))
        if (is.finite(peak) && peak > 0) density / peak else NA_real_
      }, by = species]
    }
    closing <- dens[hour == 0][, hour := 24]            # close the curve at midnight
    dens <- data.table::rbindlist(list(dens, closing))
    dens[, panel := sprintf("%s (n = %d)", species, n_detections)]
    return(
      ggplot2::ggplot(dens, ggplot2::aes(x = hour, y = density)) +
        ggplot2::geom_ribbon(ggplot2::aes(ymin = 0, ymax = density), fill = "#6c9bd2",
                             alpha = 0.25, na.rm = TRUE) +
        ggplot2::geom_line(ggplot2::aes(linetype = reliable), colour = "#3a6ea5",
                           linewidth = 0.7, na.rm = TRUE) +
        ggplot2::scale_linetype_manual(values = c(`TRUE` = "solid", `FALSE` = "dashed"),
                                       guide = "none") +
        ggplot2::scale_x_continuous(limits = c(0, 24), breaks = seq(0, 24, by = 3),
                                    expand = c(0, 0)) +
        ggplot2::facet_wrap(~ panel, scales = if (rel) "fixed" else "free_y") +
        ggplot2::labs(x = x_label, y = if (rel) "Relative activity (1 = peak)" else "Activity density",
                      caption = if (any(!dens$reliable))
                        "Dashed: fewer detections than min_events, so the curve says little") +
        ggplot2::theme_minimal()
    )
  }

  dt[, value := if (rel) relative_activity else detections_per_hour]
  p <- ggplot2::ggplot(dt, ggplot2::aes(x = period, y = value))
  if (by == "hour") {
    p <- p + ggplot2::geom_col(fill = "#6c9bd2", na.rm = TRUE) +
      ggplot2::scale_x_continuous(breaks = seq(0, 21, by = 3))
  } else {
    p <- p + ggplot2::geom_line(colour = "#6c9bd2", na.rm = TRUE) +
      ggplot2::geom_point(colour = "#3a6ea5", size = 1.5, na.rm = TRUE)
  }
  p +
    ggplot2::facet_wrap(~ species, scales = if (rel) "fixed" else "free_y") +
    ggplot2::labs(x = x_label, y = if (rel) "Relative activity"
                  else "Detections per recorded hour") +
    ggplot2::theme_minimal()
}

#' Detections by date and hour
#'
#' Counts the cleaned detections of each species in every hour of every date and
#' divides them by the time that was recorded in that hour. The table is what
#' [pam_plot_heatmap()] draws. It is the date-by-hour counterpart of
#' [pam_activity()] (which pools either the dates or the hours).
#'
#' @inheritParams pam_activity
#' @param min_confidence Optional single number between 0 and 1: events with a
#'   lower confidence are left out, for every species. It can be combined with
#'   `thresholds`; both only remove events.
#' @param min_date,max_date Optional first and last date to include, as dates or
#'   text such as `"2026-04-01"`. They limit the events **and** the recording
#'   effort, so the rates stay correct.
#' @param hours Optional whole numbers from 0 to 23: only these clock hours are
#'   used, for events and effort alike (for example `4:7` for the dawn hours).
#' @return A data.table with one row per recorded date and hour (and per site
#'   when `by_site = TRUE`) and species: `date`, `hour`, `species`,
#'   `scientific_name`, `n_detections`, `effort_hours`, `detections_per_hour`
#'   (`NA` when the recorded time is below `min_effort_hours`), `sufficient` and,
#'   for pooled tables, `n_sites_surveyed`. An hour that was recorded with no
#'   detection has `n_detections = 0`. An hour that was not recorded has no row.
#' @details
#' Hours are local clock hours of the project time zone; a recording is split
#' over the hours it covers, as in [pam_activity()]. The rate is detected events
#' (Stage 4 merges overlapping BirdNET windows) per recorded hour, so it is an
#' activity index and not a count of animals. Species selection and thresholds
#' work as in [pam_activity()].
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' grid <- suppressMessages(pam_activity_grid(ex$cfg))
#' head(as.data.frame(grid)[, c("date", "hour", "species", "n_detections", "effort_hours")], 4)
#' # only the evening hours of the first two days
#' eve <- suppressMessages(pam_activity_grid(ex$cfg, hours = 18:19,
#'                                           min_date = "2026-04-05", max_date = "2026-04-06"))
#' unique(eve$hour)
#' @seealso [pam_plot_heatmap()], [pam_activity()]
#' @export
pam_activity_grid <- function(cfg, run_id = cfg$birdnet$run_id, species = NULL,
                              thresholds = NULL, min_confidence = NULL, min_date = NULL,
                              max_date = NULL, hours = NULL, by_site = FALSE,
                              min_effort_hours = 0) {
  stage <- "07_activity"; log_dir <- cfg$paths$logs
  if (!is.logical(by_site) || length(by_site) != 1L || is.na(by_site)) {
    rlang::abort("`by_site` must be TRUE or FALSE.")
  }
  if (!is.numeric(min_effort_hours) || length(min_effort_hours) != 1L ||
      is.na(min_effort_hours) || min_effort_hours < 0) {
    rlang::abort("`min_effort_hours` must be a single number of 0 or more.")
  }
  if (!is.null(min_confidence) &&
      (!is.numeric(min_confidence) || length(min_confidence) != 1L || is.na(min_confidence) ||
       min_confidence < 0 || min_confidence > 1)) {
    rlang::abort("`min_confidence` must be a single number between 0 and 1.")
  }
  as_day <- function(x, what) {
    if (is.null(x)) return(NULL)
    d <- tryCatch(as.Date(x), error = function(e) NA)
    if (length(d) != 1L || is.na(d)) {
      rlang::abort(sprintf("`%s` must be a single date such as \"2026-04-01\".", what))
    }
    d
  }
  min_day <- as_day(min_date, "min_date"); max_day <- as_day(max_date, "max_date")
  if (!is.null(min_day) && !is.null(max_day) && min_day > max_day) {
    rlang::abort("`min_date` is after `max_date`.")
  }
  if (!is.null(hours) &&
      (!is.numeric(hours) || !length(hours) || anyNA(hours) || any(hours != round(hours)) ||
       any(hours < 0 | hours > 23))) {
    rlang::abort("`hours` must be whole numbers from 0 to 23.")
  }
  in_range <- function(date, hour) {
    ok <- rep(TRUE, length(date))
    if (!is.null(min_day)) ok <- ok & date >= min_day
    if (!is.null(max_day)) ok <- ok & date <= max_day
    if (!is.null(hours)) ok <- ok & hour %in% hours
    ok
  }
  thresholds <- pam_read_thresholds(thresholds, "thresholds")

  sm <- pam_site_master(cfg)
  ev <- pam_prepare_events(cfg, run_id, sm$master, thresholds = thresholds, species = species)
  det <- ev$det
  species_tab <- ev$species_tab
  if (nrow(species_tab) == 0L) {
    rlang::abort("No detections to summarise (check the species selection and Stage 4).")
  }
  if (!is.null(min_confidence)) det <- det[confidence >= min_confidence]
  det <- det[!is.na(hour)]
  det <- det[in_range(occasion_date, hour)]

  effort <- pam_hourly_effort(sm$master, sm$tz)
  effort <- effort[in_range(date, hour)]
  if (nrow(effort) == 0L) {
    rlang::abort("No usable recordings found for these dates and hours.")
  }
  keys <- c(if (by_site) "site_id", "date", "hour")
  eff <- effort[, .(effort_hours = sum(effort_hours),
                    n_sites_surveyed = data.table::uniqueN(site_id)), by = keys]

  by_cols <- c(keys, "species", "scientific_name")
  det[, date := occasion_date]
  counts <- det[, .(n_detections = .N), by = by_cols]
  known <- eff[, keys, with = FALSE]
  n_orphan <- nrow(counts[!known, on = keys])
  if (n_orphan > 0L) {
    pam_log("WARN", sprintf("%d date-hour-species rows have detections but no recording effort; dropped",
                            n_orphan), stage, log_dir)
  }
  counts <- counts[known, on = keys, nomatch = NULL]

  n_eff <- nrow(eff); n_sp <- nrow(species_tab)
  skeleton <- cbind(eff[rep(seq_len(n_eff), times = n_sp)],
                    species_tab[rep(seq_len(n_sp), each = n_eff)])
  out <- merge(skeleton, counts, by = by_cols, all.x = TRUE, sort = FALSE)
  out[is.na(n_detections), n_detections := 0L]
  out[, sufficient := effort_hours >= min_effort_hours]
  out[, detections_per_hour := data.table::fifelse(sufficient & effort_hours > 0,
                                                   n_detections / effort_hours, NA_real_)]
  if (by_site) out[, n_sites_surveyed := NULL]

  data.table::setcolorder(out, c(if (by_site) "site_id", "date", "hour", "species", "scientific_name"))
  data.table::setorderv(out, c(if (by_site) "site_id", "species", "date", "hour"))
  attr(out, "by_site") <- by_site
  pam_log("INFO", sprintf("Activity grid: %d rows, %d species, %d dates, %d hours",
                          nrow(out), data.table::uniqueN(out$species), data.table::uniqueN(out$date),
                          data.table::uniqueN(out$hour)), stage, log_dir)
  out[]
}

#' Heatmap of detections by date and hour
#'
#' Draws the result of [pam_activity_grid()]: the date on the horizontal axis, the
#' hour of the day on the vertical axis, one panel per species, and the color
#' showing the detections per recorded hour. Hours that were **recorded without a
#' detection** get the lightest color, and hours that were **not recorded** stay
#' gray, so a quiet day and a day without recordings do not look alike.
#'
#' @param grid A table from [pam_activity_grid()].
#' @param species Optional species (scientific or common name as in the table) to
#'   plot; `NULL` plots all.
#' @param value `"rate"` (default) colors by detections per recorded hour;
#'   `"count"` colors by the number of detections, which also depends on how
#'   long each hour was recorded.
#' @param relative If `TRUE`, each species' rate is divided by its own highest
#'   rate (1 = its peak), so species can be compared by timing. Only for
#'   `value = "rate"`.
#' @param site For a grid made with `by_site = TRUE`: the site to plot.
#' @return A ggplot object.
#' @details The layout and the color scale follow `birdnet_heatmap()` in the
#'   birdnetTools package (Sunny Tseng,
#'   <https://birdnet-team.github.io/birdnetTools/>). pamline adds the recording
#'   effort, the gray for hours without recordings and the species panels.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' grid <- suppressMessages(pam_activity_grid(ex$cfg))
#' p <- pam_plot_heatmap(grid)
#' class(p)
#' @seealso [pam_activity_grid()], [pam_plot_activity()]
#' @export
pam_plot_heatmap <- function(grid, species = NULL, value = c("rate", "count"),
                             relative = FALSE, site = NULL) {
  value <- match.arg(value)
  needed <- c("date", "hour", "species", "n_detections", "effort_hours", "detections_per_hour")
  if (!is.data.frame(grid) || !all(needed %in% names(grid))) {
    rlang::abort("`grid` must be a table from pam_activity_grid().")
  }
  if (!is.logical(relative) || length(relative) != 1L || is.na(relative)) {
    rlang::abort("`relative` must be TRUE or FALSE.")
  }
  if (relative && value == "count") rlang::abort("`relative` applies to rates, not counts.")
  dt <- data.table::copy(data.table::as.data.table(grid))
  if ("site_id" %in% names(dt)) {
    if (is.null(site)) {
      rlang::abort(c("`grid` has one row per site.",
                     i = "Give `site` to plot one site, or build the grid with by_site = FALSE."))
    }
    if (!site %in% dt$site_id) rlang::abort(sprintf("Site '%s' is not in `grid`.", site))
    dt <- dt[site_id == site]
  }
  if (!is.null(species)) {
    wanted <- species
    dt <- dt[species %in% wanted | scientific_name %in% wanted]
    if (nrow(dt) == 0L) rlang::abort("None of the requested species are in `grid`.")
  }
  dt[, fill_value := if (value == "rate") detections_per_hour else as.numeric(n_detections)]
  if (relative) {
    dt[, fill_value := {
      peak <- suppressWarnings(max(fill_value, na.rm = TRUE))
      if (is.finite(peak) && peak > 0) fill_value / peak else NA_real_
    }, by = species]
  }
  fill_label <- if (value == "count") "Detections" else if (relative) "Relative activity\n(1 = peak)" else
    "Detections per\nrecorded hour"
  hour_breaks <- if (diff(range(dt$hour)) > 8) seq(0L, 23L, by = 3L) else sort(unique(dt$hour))

  ggplot2::ggplot(dt, ggplot2::aes(x = date, y = hour, fill = fill_value)) +
    ggplot2::geom_tile(na.rm = TRUE) +
    ggplot2::scale_fill_viridis_c(option = "A", direction = -1, na.value = "grey85") +
    ggplot2::scale_x_date(expand = c(0, 0)) +
    ggplot2::scale_y_continuous(breaks = hour_breaks, expand = c(0, 0)) +
    ggplot2::facet_wrap(~ species) +
    ggplot2::labs(x = "Date", y = "Hour of day", fill = fill_label,
                  caption = "Gray: not recorded") +
    ggplot2::theme_minimal() +
    ggplot2::theme(panel.background = ggplot2::element_rect(fill = "grey85", colour = NA),
                   panel.grid = ggplot2::element_blank())
}
