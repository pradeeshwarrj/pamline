test_that("pam_period gives the hour, day, Monday-based week or first of the month", {
  d <- as.Date(c("2026-04-10", "2026-04-12", "2026-04-13", "2026-04-30"))   # Fri, Sun, Mon, Thu
  expect_equal(pamline:::pam_period(d, c(5L, 6L, 7L, 8L), "hour"), c(5L, 6L, 7L, 8L))
  expect_equal(pamline:::pam_period(d, 0L, "day"), d)
  expect_equal(pamline:::pam_period(d, 0L, "week"),
               as.Date(c("2026-04-06", "2026-04-06", "2026-04-13", "2026-04-27")))
  expect_equal(pamline:::pam_period(d, 0L, "month"), rep(as.Date("2026-04-01"), 4))
  expect_error(pamline:::pam_period(d, 0L, "year"), "must be one of")
})

hourly_master <- function() {
  data.table::data.table(
    site_id = "S1",
    start_time = as.POSIXct(c("2026-04-10 06:50:00", "2026-04-10 23:50:00", "2026-04-10 08:00:00"),
                            tz = "Asia/Kolkata"),
    duration_s = c(1800, 1200, 3600), qc_pass = TRUE, in_deployment = TRUE)
}

test_that("effort is split over the clock hours a recording covers, also across midnight", {
  eff <- pamline:::pam_hourly_effort(hourly_master(), tz = "Asia/Kolkata")
  at <- function(day, h) eff[date == as.Date(day) & hour == h, effort_hours]
  expect_equal(at("2026-04-10", 6L), 10 / 60)     # 06:50-07:00
  expect_equal(at("2026-04-10", 7L), 20 / 60)     # 07:00-07:20
  expect_equal(at("2026-04-10", 23L), 10 / 60)    # 23:50-24:00
  expect_equal(at("2026-04-11", 0L), 10 / 60)     # 00:00-00:10 next day
  expect_equal(at("2026-04-10", 8L), 1)           # a recording that exactly fills hour 8
  expect_equal(nrow(eff[date == as.Date("2026-04-10") & hour == 9L]), 0L)
  expect_equal(sum(eff$effort_hours), sum(hourly_master()$duration_s) / 3600)
})

test_that("effort in the same hour from several recordings or sites is summed per site", {
  m <- data.table::data.table(
    site_id = c("S1", "S1", "S2"),
    start_time = as.POSIXct(c("2026-04-10 06:00:00", "2026-04-10 06:30:00", "2026-04-10 06:15:00"),
                            tz = "Asia/Kolkata"),
    duration_s = 900, qc_pass = TRUE, in_deployment = TRUE)
  eff <- pamline:::pam_hourly_effort(m, tz = "Asia/Kolkata")
  expect_equal(eff[site_id == "S1", effort_hours], 0.5)
  expect_equal(eff[site_id == "S2", effort_hours], 0.25)
})

test_that("recordings that fail QC, lie outside a deployment or have no length add no effort", {
  m <- hourly_master()
  m[1, qc_pass := FALSE]
  m[2, in_deployment := FALSE]
  eff <- pamline:::pam_hourly_effort(m, tz = "Asia/Kolkata")
  expect_equal(sum(eff$effort_hours), 1)
  none <- pamline:::pam_hourly_effort(m[0], tz = "Asia/Kolkata")
  expect_equal(nrow(none), 0L)
  expect_named(none, c("site_id", "date", "hour", "effort_hours"))
})

make_activity_example <- function(env = parent.frame()) {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE), envir = env)
  suppressMessages(pam_scan_audio(ex$cfg))
  proc <- suppressMessages(pam_process_detections(ex$cfg))
  list(ex = ex, proc = proc)
}

test_that("hourly activity pools the sites and counts every cleaned event once", {
  r <- make_activity_example()
  act <- suppressMessages(pam_activity(r$ex$cfg, by = "hour"))
  expect_named(act, c("period", "species", "scientific_name", "n_detections", "n_sites_surveyed",
                      "effort_hours", "n_sites_detected", "sufficient", "detections_per_hour",
                      "relative_activity"), ignore.order = TRUE)
  expect_equal(attr(act, "by"), "hour")
  expect_equal(sort(unique(act$period)), c(6L, 18L))    # G0110 records at 06h, G0059 at 18h
  expect_equal(sum(act$n_detections), nrow(r$proc$clean))
  expect_true(all(abs(act$effort_hours - 6 / 3600) < 1e-9))   # three 2-second files per site
  expect_true(all(act$n_sites_surveyed == 1L))
  expect_equal(nrow(act), 2L * data.table::uniqueN(act$species))
  expect_false(anyDuplicated(act[, .(period, species)]) > 0L)
  expect_equal(act$detections_per_hour, act$n_detections / act$effort_hours)
  expect_true(all(act$relative_activity <= 1, na.rm = TRUE))
  peak <- suppressWarnings(act[, .(top = max(relative_activity, na.rm = TRUE)), by = species])
  expect_true(all(peak$top %in% c(1, -Inf)))
})

test_that("day, week and month activity group the same events differently", {
  r <- make_activity_example()
  n <- nrow(r$proc$clean)
  day <- suppressMessages(pam_activity(r$ex$cfg, by = "day"))
  expect_equal(sort(unique(day$period)), as.Date(c("2026-04-05", "2026-04-06")))
  week <- suppressMessages(pam_activity(r$ex$cfg, by = "week"))
  expect_equal(sort(unique(week$period)), as.Date(c("2026-03-30", "2026-04-06")))   # Mondays
  month <- suppressMessages(pam_activity(r$ex$cfg, by = "month"))
  expect_equal(unique(month$period), as.Date("2026-04-01"))
  expect_true(all(month$n_sites_surveyed == 2L))
  expect_true(all(abs(month$effort_hours - 12 / 3600) < 1e-9))
  for (tab in list(day, week, month)) expect_equal(sum(tab$n_detections), n)
})

test_that("by_site keeps one row per site and period and drops the site counts", {
  r <- make_activity_example()
  act <- suppressMessages(pam_activity(r$ex$cfg, by = "day", by_site = TRUE))
  expect_true("site_id" %in% names(act))
  expect_false(any(c("n_sites_surveyed", "n_sites_detected") %in% names(act)))
  expect_equal(sort(unique(act$site_id)), c("G0059", "G0110"))
  expect_equal(nrow(act), 2L * data.table::uniqueN(act$species))
  expect_equal(sum(act$n_detections), nrow(r$proc$clean))
})

test_that("species selection, thresholds and minimum effort behave as documented", {
  r <- make_activity_example()
  all_act <- suppressMessages(pam_activity(r$ex$cfg, by = "hour"))
  one <- all_act$scientific_name[1]
  sel <- suppressMessages(pam_activity(r$ex$cfg, by = "hour", species = toupper(one)))
  expect_equal(unique(sel$scientific_name), one)
  expect_equal(sum(sel$n_detections), sum(all_act[scientific_name == one]$n_detections))
  expect_error(pam_activity(r$ex$cfg, species = "no such species"), "No detections")

  thr <- data.frame(scientific_name = unique(all_act$scientific_name), threshold = 1)
  strict <- suppressMessages(pam_activity(r$ex$cfg, by = "hour", thresholds = thr))
  expect_equal(sum(strict$n_detections), sum(r$proc$clean$confidence >= 1))
  expect_equal(nrow(strict), nrow(all_act))

  short <- suppressMessages(pam_activity(r$ex$cfg, by = "hour", min_effort_hours = 1))
  expect_false(any(short$sufficient))
  expect_true(all(is.na(short$detections_per_hour)))
  expect_equal(sum(short$n_detections), sum(all_act$n_detections))
})

test_that("pam_activity validates its arguments and writes only on request", {
  r <- make_activity_example()
  expect_error(pam_activity(r$ex$cfg, by = "year"), "should be one of")
  expect_error(pam_activity(r$ex$cfg, by_site = NA), "by_site")
  expect_error(pam_activity(r$ex$cfg, min_effort_hours = -1), "min_effort_hours")
  path <- file.path(r$ex$cfg$paths$outputs, "run01", "activity_hour.csv")
  suppressMessages(pam_activity(r$ex$cfg, by = "hour"))
  expect_false(file.exists(path))
  act <- suppressMessages(pam_activity(r$ex$cfg, by = "hour", write = TRUE))
  expect_true(file.exists(path))
  expect_equal(nrow(data.table::fread(path)), nrow(act))
})

test_that("pam_plot_activity draws pooled tables and refuses other input", {
  r <- make_activity_example()
  act <- suppressMessages(pam_activity(r$ex$cfg, by = "hour"))
  expect_s3_class(pam_plot_activity(act), "ggplot")
  expect_s3_class(pam_plot_activity(act, relative = TRUE), "ggplot")
  expect_s3_class(pam_plot_activity(act, species = act$scientific_name[1]), "ggplot")
  expect_no_error(suppressWarnings(ggplot2::ggplot_build(pam_plot_activity(act))))
  day <- suppressMessages(pam_activity(r$ex$cfg, by = "day"))
  expect_s3_class(pam_plot_activity(day), "ggplot")
  expect_false("value" %in% names(act))                  # the table is not changed
  expect_error(pam_plot_activity(act, species = "none"), "None of the requested")
  expect_error(pam_plot_activity(data.frame(a = 1)), "pam_activity")
  site <- suppressMessages(pam_activity(r$ex$cfg, by = "day", by_site = TRUE))
  expect_error(pam_plot_activity(site), "pooled")
})

test_that("the date-by-hour grid has one row per recorded date, hour and species, with zeros filled in", {
  r <- make_activity_example()
  g <- suppressMessages(pam_activity_grid(r$ex$cfg))
  expect_named(g, c("date", "hour", "species", "scientific_name", "effort_hours", "n_sites_surveyed",
                    "n_detections", "sufficient", "detections_per_hour"), ignore.order = TRUE)
  expect_s3_class(g$date, "Date")
  n_species <- data.table::uniqueN(g$species)
  # G0059 recorded on 5 April at 18h, G0110 on 6 April at 06h; nothing else was recorded
  expect_equal(nrow(g), 2L * n_species)
  expect_equal(sort(unique(paste(g$date, g$hour))), c("2026-04-05 18", "2026-04-06 6"))
  expect_false(any(g$date == as.Date("2026-04-05") & g$hour == 6L))      # not recorded: no row
  expect_false(anyDuplicated(g[, .(date, hour, species)]) > 0L)
  expect_true(all(abs(g$effort_hours - 6 / 3600) < 1e-9))
  expect_equal(g$detections_per_hour, g$n_detections / g$effort_hours)
  expect_equal(sum(g$n_detections), nrow(r$proc$clean))
  expect_true(any(g$n_detections == 0L))                                   # recorded, nothing detected
  expect_true(all(g$sufficient))
  expect_false(attr(g, "by_site"))
})

test_that("the grid agrees with pam_activity() when summed over hours or over dates", {
  r <- make_activity_example()
  g <- suppressMessages(pam_activity_grid(r$ex$cfg))
  day <- suppressMessages(pam_activity(r$ex$cfg, by = "day"))
  by_day <- g[, .(n = sum(n_detections), eff = sum(effort_hours)), by = .(period = date, scientific_name)]
  chk <- merge(by_day, day[, .(period, scientific_name, n_detections, effort_hours)],
               by = c("period", "scientific_name"))
  expect_equal(nrow(chk), nrow(day))
  expect_equal(chk$n, chk$n_detections)
  expect_equal(chk$eff, chk$effort_hours)
  hr <- suppressMessages(pam_activity(r$ex$cfg, by = "hour"))
  by_hour <- g[, .(n = sum(n_detections), eff = sum(effort_hours)), by = .(period = hour, scientific_name)]
  chk2 <- merge(by_hour, hr[, .(period, scientific_name, n_detections, effort_hours)],
                by = c("period", "scientific_name"))
  expect_equal(nrow(chk2), nrow(hr))
  expect_equal(chk2$n, chk2$n_detections)
  expect_equal(chk2$eff, chk2$effort_hours)
})

test_that("date and hour limits cut the events and the recording effort together", {
  r <- make_activity_example()
  cfg <- r$ex$cfg
  late <- suppressMessages(pam_activity_grid(cfg, min_date = "2026-04-06"))
  expect_equal(unique(late$date), as.Date("2026-04-06"))
  expect_true(all(abs(late$effort_hours - 6 / 3600) < 1e-9))
  early <- suppressMessages(pam_activity_grid(cfg, max_date = as.Date("2026-04-05")))
  expect_equal(unique(early$date), as.Date("2026-04-05"))
  expect_equal(sum(late$n_detections) + sum(early$n_detections), nrow(r$proc$clean))
  evening <- suppressMessages(pam_activity_grid(cfg, hours = 17:19))
  expect_equal(unique(evening$hour), 18L)
  expect_equal(sum(evening$n_detections), sum(early$n_detections))
  # nothing was recorded at 18h from 6 April on, so the two limits together leave no effort
  expect_error(pam_activity_grid(cfg, hours = 18, min_date = "2026-04-06"), "No usable recordings")
  expect_error(pam_activity_grid(cfg, hours = 3:4), "No usable recordings")
  expect_error(pam_activity_grid(cfg, max_date = "2026-04-01"), "No usable recordings")
})

test_that("min_confidence, thresholds and species selection remove events only", {
  r <- make_activity_example()
  cfg <- r$ex$cfg
  all_g <- suppressMessages(pam_activity_grid(cfg))
  strict <- suppressMessages(pam_activity_grid(cfg, min_confidence = 1))
  expect_equal(nrow(strict), nrow(all_g))
  expect_equal(sum(strict$n_detections), sum(r$proc$clean$confidence >= 1))
  mid <- suppressMessages(pam_activity_grid(cfg, min_confidence = 0.8))
  expect_equal(sum(mid$n_detections), sum(r$proc$clean$confidence >= 0.8))
  thr <- data.frame(scientific_name = unique(all_g$scientific_name), threshold = 1)
  expect_equal(sum(suppressMessages(pam_activity_grid(cfg, thresholds = thr))$n_detections),
               sum(r$proc$clean$confidence >= 1))
  one <- all_g$scientific_name[1]
  sel <- suppressMessages(pam_activity_grid(cfg, species = toupper(one)))
  expect_equal(unique(sel$scientific_name), one)
  expect_equal(sum(sel$n_detections), sum(all_g[scientific_name == one]$n_detections))
  expect_error(pam_activity_grid(cfg, species = "no such species"), "No detections")
})

test_that("by_site keeps the sites apart and min_effort_hours blanks the rates", {
  r <- make_activity_example()
  cfg <- r$ex$cfg
  s <- suppressMessages(pam_activity_grid(cfg, by_site = TRUE))
  expect_true("site_id" %in% names(s))
  expect_false("n_sites_surveyed" %in% names(s))
  expect_equal(sort(unique(s$site_id)), c("G0059", "G0110"))
  expect_equal(nrow(s), 2L * data.table::uniqueN(s$species))
  expect_equal(sum(s$n_detections), nrow(r$proc$clean))
  expect_true(attr(s, "by_site"))
  short <- suppressMessages(pam_activity_grid(cfg, min_effort_hours = 1))
  expect_false(any(short$sufficient))
  expect_true(all(is.na(short$detections_per_hour)))
  expect_equal(sum(short$n_detections), nrow(r$proc$clean))
})

test_that("pam_activity_grid validates its arguments", {
  r <- make_activity_example()
  cfg <- r$ex$cfg
  expect_error(pam_activity_grid(cfg, min_date = "not a date"), "min_date")
  expect_error(pam_activity_grid(cfg, max_date = c("2026-04-05", "2026-04-06")), "max_date")
  expect_error(pam_activity_grid(cfg, min_date = "2026-04-06", max_date = "2026-04-05"), "after")
  expect_error(pam_activity_grid(cfg, hours = 24), "0 to 23")
  expect_error(pam_activity_grid(cfg, hours = -1), "0 to 23")
  expect_error(pam_activity_grid(cfg, hours = 6.5), "whole numbers")
  expect_error(pam_activity_grid(cfg, hours = "six"), "whole numbers")
  expect_error(pam_activity_grid(cfg, min_confidence = 1.5), "min_confidence")
  expect_error(pam_activity_grid(cfg, min_confidence = c(0.1, 0.2)), "min_confidence")
  expect_error(pam_activity_grid(cfg, min_confidence = "high"), "min_confidence")
  expect_error(pam_activity_grid(cfg, by_site = NA), "by_site")
  expect_error(pam_activity_grid(cfg, min_effort_hours = -1), "min_effort_hours")
})

test_that("pam_plot_heatmap draws the grid and refuses other input", {
  r <- make_activity_example()
  g <- suppressMessages(pam_activity_grid(r$ex$cfg))
  p <- pam_plot_heatmap(g)
  expect_s3_class(p, "ggplot")
  expect_no_error(suppressWarnings(ggplot2::ggplot_build(p)))
  expect_true(inherits(p$layers[[1]]$geom, "GeomTile"))
  expect_false("fill_value" %in% names(g))                     # the table is not changed
  expect_s3_class(pam_plot_heatmap(g, value = "count"), "ggplot")
  expect_s3_class(pam_plot_heatmap(g, species = g$scientific_name[1]), "ggplot")
  rel <- pam_plot_heatmap(g, relative = TRUE)
  peaks <- suppressWarnings(rel$data[, .(top = max(fill_value, na.rm = TRUE)), by = species])
  expect_true(all(peaks$top %in% c(1, -Inf)))
  expect_error(pam_plot_heatmap(g, species = "none"), "None of the requested")
  expect_error(pam_plot_heatmap(g, value = "count", relative = TRUE), "rates")
  expect_error(pam_plot_heatmap(g, relative = NA), "relative")
  expect_error(pam_plot_heatmap(data.frame(a = 1)), "pam_activity_grid")
  expect_error(pam_plot_heatmap(g, value = "total"), "should be one of")
})

test_that("a grid with one row per site needs a site to plot", {
  r <- make_activity_example()
  s <- suppressMessages(pam_activity_grid(r$ex$cfg, by_site = TRUE))
  expect_error(pam_plot_heatmap(s), "site")
  expect_error(pam_plot_heatmap(s, site = "G9999"), "not in")
  p <- pam_plot_heatmap(s, site = "G0059")
  expect_s3_class(p, "ggplot")
  expect_equal(unique(p$data$date), as.Date("2026-04-05"))
})

# ---- activity density ----------------------------------------------------------------------------

# a pooled hour table as pam_activity(by = "hour") returns it, built by hand
hour_table <- function(n, effort = rep(1, 24), species = "Sp A") {
  out <- data.table::data.table(
    period = 0:23, species = species, scientific_name = species,
    n_detections = as.integer(n), effort_hours = effort,
    detections_per_hour = ifelse(effort > 0, n / effort, NA_real_), relative_activity = NA_real_)
  attr(out, "by") <- "hour"
  attr(out, "by_site") <- FALSE
  out
}
at_hour <- function(n_hour, n) { v <- numeric(24); v[n_hour + 1L] <- n; v }

test_that("the density is a smooth curve with area 1 that peaks where the detections are", {
  d <- pam_activity_density(hour_table(at_hour(6, 30)))
  expect_named(d, c("species", "scientific_name", "hour", "rate", "density", "n_detections", "reliable"))
  expect_equal(d$hour, seq(0, 23.9, by = 0.1))
  expect_false(anyNA(d$density))
  expect_equal(sum(d$density) * 0.1, 1, tolerance = 1e-9)
  expect_equal(d$hour[which.max(d$density)], 6.5, tolerance = 0.11)   # middle of hour 6
  expect_equal(unique(d$n_detections), 30L)
  expect_true(all(d$reliable))
  expect_equal(attr(d, "bw"), 1)
  expect_equal(attr(d, "kappa"), (24 / (2 * pi))^2)
  # a finer grid gives the same curve
  fine <- pam_activity_density(hour_table(at_hour(6, 30)), step = 0.05)
  expect_equal(sum(fine$density) * 0.05, 1, tolerance = 1e-9)
  expect_equal(max(fine$density), max(d$density), tolerance = 0.01)
})

test_that("the curve wraps around midnight", {
  d <- pam_activity_density(hour_table(at_hour(23, 15) + at_hour(0, 15)))
  peak <- d$hour[which.max(d$density)]
  expect_lt(min(peak, 24 - peak), 0.2)                        # the peak sits at midnight
  edge <- d[hour %in% c(0, 23.9), density]
  expect_lt(abs(diff(edge)), 0.05 * max(d$density))           # no break across midnight
  near_midnight <- mean(d[hour >= 22 | hour <= 2, density])
  midday <- mean(d[hour >= 11 & hour <= 13, density])
  expect_gt(near_midnight, 10 * midday)
})

test_that("recording effort is divided out of the curve", {
  n <- at_hour(6, 10) + at_hour(18, 10)
  equal <- pam_activity_density(hour_table(n, effort = rep(1, 24)))
  expect_equal(max(equal[hour < 12, density]), max(equal[hour >= 12, density]), tolerance = 1e-6)
  uneven <- pam_activity_density(hour_table(n, effort = ifelse(0:23 == 18, 4, 1)))
  # the same counts but four times the recording at 18h: the evening rate is lower
  expect_gt(max(uneven[hour < 12, rate]), 2 * max(uneven[hour >= 12, rate]))
  expect_gt(max(uneven[hour < 12, density]), max(uneven[hour >= 12, density]))
})

test_that("hours with no recording nearby are blank, and the area is 1 over the recorded hours", {
  eff <- ifelse(0:23 %in% 6:8, 1, 0)
  d <- pam_activity_density(hour_table(at_hour(7, 12), effort = eff))
  expect_true(all(is.na(d[hour >= 17 & hour <= 19, density])))
  expect_false(anyNA(d[hour >= 6.5 & hour <= 8.5, density]))
  expect_equal(sum(d$density, na.rm = TRUE) * 0.1, 1, tolerance = 1e-9)
})

test_that("bw sets the smoothness", {
  one <- hour_table(at_hour(6, 30))
  narrow <- pam_activity_density(one, bw = 0.5)
  wide <- pam_activity_density(one, bw = 2)
  expect_gt(max(narrow$density), max(wide$density))
  expect_equal(attr(wide, "kappa"), (24 / (2 * pi * 2))^2)
  expect_equal(sum(narrow$density) * 0.1, 1, tolerance = 1e-9)
  expect_equal(sum(wide$density) * 0.1, 1, tolerance = 1e-9)
})

test_that("few detections are flagged, species without detections are left out and all species can be added", {
  a <- hour_table(at_hour(6, 5), species = "Sp A")
  b <- hour_table(at_hour(18, 20), species = "Sp B")
  none <- hour_table(numeric(24), species = "Sp C")
  tab <- data.table::rbindlist(list(a, b, none))
  attr(tab, "by") <- "hour"
  d <- pam_activity_density(tab)
  expect_equal(sort(unique(d$species)), c("Sp A", "Sp B"))             # Sp C has no detections
  expect_false(unique(d[species == "Sp A", reliable]))
  expect_true(unique(d[species == "Sp B", reliable]))
  expect_true(unique(pam_activity_density(tab, min_events = 5)[species == "Sp A", reliable]))
  all_sp <- pam_activity_density(tab, all_species = TRUE)
  expect_equal(sort(unique(all_sp$species)), c("All species", "Sp A", "Sp B"))
  expect_equal(unique(all_sp[species == "All species", n_detections]), 25L)
  both <- all_sp[species == "All species"]
  expect_equal(sum(both$density) * 0.1, 1, tolerance = 1e-9)
  expect_gt(both[hour == 18.5, density], both[hour == 6.5, density])     # 20 evening vs 5 morning
})

test_that("pam_activity_density validates its arguments", {
  ok <- hour_table(at_hour(6, 30))
  expect_error(pam_activity_density(ok, bw = 0.01), "bw")
  expect_error(pam_activity_density(ok, bw = 13), "bw")
  expect_error(pam_activity_density(ok, bw = "a"), "bw")
  expect_error(pam_activity_density(ok, bw = c(1, 2)), "bw")
  expect_error(pam_activity_density(ok, step = 0.7), "step")
  expect_error(pam_activity_density(ok, step = 2), "step")
  expect_error(pam_activity_density(ok, min_events = -1), "min_events")
  expect_error(pam_activity_density(ok, all_species = NA), "all_species")
  expect_error(pam_activity_density(data.frame(a = 1)), "pam_activity")
  day <- data.table::copy(ok); attr(day, "by") <- "day"
  expect_error(pam_activity_density(day), "pam_activity")
  site <- data.table::copy(ok)[, site_id := "G1"]
  expect_error(pam_activity_density(site), "pooled")
  expect_error(pam_activity_density(hour_table(at_hour(6, 3), effort = rep(0, 24))), "no recording effort")
})

test_that("pam_activity_density works on the table from the example project", {
  r <- make_activity_example()
  act <- suppressMessages(pam_activity(r$ex$cfg, by = "hour"))
  d <- pam_activity_density(act, all_species = TRUE)
  expect_equal(sum(act$n_detections), unique(d[species == "All species", n_detections]))
  for (sp in unique(d$species)) {
    expect_equal(sum(d[species == sp, density], na.rm = TRUE) * 0.1, 1, tolerance = 1e-9)
  }
  expect_true(anyNA(d$density))                      # only 6h and 18h were recorded
  expect_false(any(d[species != "All species", reliable]))   # a handful of events per species
  expect_true(unique(d[species == "All species", reliable]))      # 10 events together
})

test_that("pam_plot_activity draws a density curve by default and bars on request", {
  r <- make_activity_example()
  act <- suppressMessages(pam_activity(r$ex$cfg, by = "hour"))
  p <- pam_plot_activity(act)
  expect_s3_class(p, "ggplot")
  expect_no_error(suppressWarnings(ggplot2::ggplot_build(p)))
  geoms <- vapply(p$layers, function(l) class(l$geom)[1], "")
  expect_true(all(c("GeomRibbon", "GeomLine") %in% geoms))
  expect_false("GeomCol" %in% geoms)
  expect_true(all(c("density", "panel", "reliable") %in% names(p$data)))
  expect_equal(range(p$data$hour), c(0, 24))                              # closed at midnight
  expect_match(p$data$panel[1], "\\(n = [0-9]+\\)")
  expect_false(any(p$data$reliable))                                       # few events: dashed

  bars <- pam_plot_activity(act, kind = "bars")
  expect_true("GeomCol" %in% vapply(bars$layers, function(l) class(l$geom)[1], ""))
  expect_error(pam_plot_activity(act, kind = "dots"), "should be one of")

  rel <- pam_plot_activity(act, relative = TRUE)
  peaks <- suppressWarnings(rel$data[hour < 24, .(top = max(density, na.rm = TRUE)), by = species])
  expect_true(all(peaks$top %in% c(1, -Inf)))
  wide <- pam_plot_activity(act, bw = 3)
  expect_s3_class(wide, "ggplot")
  expect_error(pam_plot_activity(act, bw = 0), "bw")
  expect_error(pam_plot_activity(act, species = "none"), "None of the requested")
})

test_that("days, weeks and months are still drawn as lines", {
  r <- make_activity_example()
  for (by in c("day", "week", "month")) {
    p <- pam_plot_activity(suppressMessages(pam_activity(r$ex$cfg, by = by)))
    geoms <- vapply(p$layers, function(l) class(l$geom)[1], "")
    expect_true("GeomLine" %in% geoms)
    expect_false("GeomRibbon" %in% geoms)
  }
})
