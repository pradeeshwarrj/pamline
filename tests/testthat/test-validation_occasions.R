# By-day rounds: whole site-days are drawn, and all their events are reviewed

od_bands <- c(0.3, 0.5, 0.7, 1.0)

# two sites and two months; precision differs between the sites on purpose
od_pool <- function(seed = 1, n = 3000L) {
  withr::local_seed(seed)
  site <- sample(c("G0001", "G0002"), n, replace = TRUE, prob = c(0.8, 0.2))
  day <- as.Date("2026-04-01") + sample.int(60L, n, replace = TRUE) - 1L
  p <- data.table::data.table(
    rel = sprintf("%s/%s.wav", site, format(day, "%Y%m%d")), start_time = seq_len(n) * 3,
    scientific_name = sample(c("Myophonus horsfieldii", "Eumyias albicaudatus"), n, TRUE, c(0.8, 0.2)),
    confidence = stats::runif(n, 0.3, 1), on_list = NA,
    detection_datetime = as.POSIXct(paste(day, "06:00:00"), tz = "Asia/Kolkata"))
  p[, `:=`(common_name = NA_character_, species = scientific_name,
           truth = stats::runif(n) < ifelse(site == "G0001", 0.9, 0.3))]
  p[, event_id := paste(rel, scientific_name, start_time, sep = "|")]
  p[]
}
od_sites <- function(pool) unique(pool[, .(rel, site_id = substr(rel, 1, 5))])
od_opts <- function(n = 5, ...) {
  utils::modifyList(list(unit = "day", threshold = 0.5, strata = c("site", "month"), n = n, segment_s = 60), list(...))
}
od_draw <- function(pool, n = 5, seed = 1, round_id = 1L, drawn = NULL, exclude = character(), species = NULL, ...) {
  pam_occasion_draw(pool, od_sites(pool), od_opts(n, ...), od_bands, "pool", species, seed, round_id, drawn, exclude)
}

test_that("a drawn day brings all of its events at or above the threshold, and no others", {
  pool <- od_pool()
  d <- od_draw(pool)
  expect_equal(d$strata$n_new, rep(5L, 4))                       # 2 sites x 2 months
  expect_equal(nrow(d$occasions), 20L)
  id <- pam_occasion_of(pool, od_sites(pool))$occ_id
  want <- pool$event_id[pool$confidence >= 0.5 & id %in% d$occasions$occasion_id]
  expect_setequal(d$new$event_id, want)
  expect_identical(od_draw(pool)$new$event_id, d$new$event_id)    # same seed, same round
})

test_that("the strata and the drawn days do not depend on the scores", {
  pool <- od_pool()
  other <- data.table::copy(pool)[confidence >= 0.5, confidence := 1.5 - confidence]
  expect_identical(od_draw(pool)$occasions$occasion_id, od_draw(other)$occasions$occasion_id)
})

test_that("days are never drawn twice, and the probability adds up over rounds", {
  pool <- od_pool()
  a <- od_draw(pool, n = 5)
  b <- od_draw(pool, n = 7, seed = 2, round_id = 2L, drawn = a$occasions, exclude = a$new$event_id)
  occ <- rbind(a$occasions, b$occasions)
  expect_equal(anyDuplicated(occ$occasion_id), 0L)
  s <- pam_occasion_mark(rbind(a$new, b$new), occ, od_sites(pool))
  size <- b$strata$n_eligible[match(pam_occasion_of(s, od_sites(pool))$occ_stratum, b$strata$stratum)]
  expect_equal(s$occasion_prob, 12 / size)
  expect_false(anyNA(s$occasion_id))
  expect_equal(s$n_detections_occasion, as.integer(table(s$occasion_id)[s$occasion_id]))
  # all days drawn: every event is certain to be in the sample
  all <- od_draw(pool, n = 100)
  w <- pam_validation_weights(pam_occasion_mark(all$new, all$occasions, od_sites(pool)), pool, od_bands)
  expect_true(all(w$weight == 1))
})

test_that("weights stay right when by-day and other rounds are mixed", {
  # the poorer site has fewer days, so each of its days is more likely to be drawn
  pool <- od_pool(seed = 99)
  pool <- pool[substr(rel, 1, 5) == "G0001" | as.integer(substr(rel, 13, 14)) <= 6]
  one <- function(i) {
    d <- od_draw(pool, n = 4, seed = i)
    st <- pam_validation_sample(pool, "stratified", bands = od_bands, n_per_cell = 40, seed = i,
                                exclude_ids = d$new$event_id)
    s <- pam_occasion_mark(data.table::rbindlist(list(d$new, st), fill = TRUE), d$occasions, od_sites(pool))
    w <- pam_validation_weights(s, pool, od_bands)
    j <- pam_judged_design(w[confidence >= 0.5][, verdict := ifelse(truth, "correct", "incorrect")])
    j[, cell := paste(scientific_name, band)]
    plain <- data.table::copy(j)[, w := 1]
    c(sum(w$weight), pam_weighted_precision(j, 0)$precision_est, pam_weighted_precision(plain, 0)$precision_est)
  }
  r <- vapply(1:60, one, numeric(3))
  truth <- mean(pool[confidence >= 0.5]$truth)
  expect_equal(mean(r[1, ]), nrow(pool), tolerance = 0.03)        # weights stand for the whole pool
  expect_lt(abs(mean(r[2, ]) - truth), 0.015)
  expect_gt(abs(mean(r[3, ]) - truth), 0.03)                      # ignoring the design is biased here
})

test_that("a round for some species covers only them", {
  pool <- od_pool()
  d <- od_draw(pool, species = "Eumyias albicaudatus")
  expect_equal(unique(d$new$scientific_name), "Eumyias albicaudatus")
  mixed <- rbind(d$new, pool[scientific_name == "Myophonus horsfieldii" & confidence >= 0.5][1:5], fill = TRUE)
  s <- pam_occasion_mark(mixed, d$occasions, od_sites(pool))
  expect_true(all(s[scientific_name == "Myophonus horsfieldii"]$occasion_prob == 0))
  expect_true(all(s[scientific_name == "Eumyias albicaudatus"]$occasion_prob > 0))
})

test_that("other units and strata work, and bad settings are refused", {
  pool <- od_pool()
  expect_true(all(od_draw(pool, unit = "recording")$occasions$occasion_id %in% pool$rel))
  seg <- od_draw(pool, unit = "segment", strata = character())
  expect_equal(unique(seg$occasions$stratum), "all")
  expect_equal(nrow(seg$occasions), 5L)
  expect_error(od_draw(pool, threshold = 1.1), "occasion_threshold")
  cfg <- list(validation = list(occasion_unit = "week"))
  expect_error(pam_occasion_settings(cfg), "occasion_unit")
  expect_error(pam_occasion_settings(list(validation = list(occasion_strata = "score"))), "occasion_strata")
  expect_error(pam_occasion_settings(list(), n_occasions = 0), "1 or more")
  expect_equal(pam_occasion_settings(list(validation = list(occasion_strata = list())))$strata, character())
})

test_that("preview tells what draw will do, and the sample file records the design", {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE))
  suppressMessages(pam_scan_audio(ex$cfg))
  expect_null(pam_validation_preview(ex$cfg)$occasions)
  plan <- pam_validation_preview(ex$cfg, strategy = "occasion", n_occasions = 1)
  path <- pam_occasions_path(ex$cfg, "run01")
  expect_false(file.exists(path))
  new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "occasion", n_occasions = 1))
  expect_gt(nrow(new), 0)
  expect_equal(nrow(new), plan$n_new)
  occ <- pam_read_occasions(path)
  expect_equal(nrow(occ), sum(plan$occasions$n_new))
  # a stratified round afterwards updates every row
  suppressMessages(pam_validation_draw(ex$cfg, n_per_cell = 1))
  s <- data.table::fread(file.path(dirname(path), "validation_samples.csv"))
  expect_true(all(s$inclusion_prob > 0 & s$inclusion_prob <= 1))
  expect_true(all(c("occasion_id", "occasion_prob", "n_detections_occasion") %in% names(s)))
  expect_true(all(s[round == 1]$occasion_id %in% occ$occasion_id))
})
