# Stage 5c, shared (hierarchical) calibration

cs_clips <- function(n_sp = 8, per = 40, sd0 = 1.2, sd1 = 0, sd_site = 0, seed = 1, n_site = 4) {
  withr::local_seed(seed)
  sp <- sprintf("Species %02d", seq_len(n_sp))
  b0 <- stats::rnorm(n_sp, 0, sd0); b1 <- 1.2 + stats::rnorm(n_sp, 0, sd1)
  d <- data.table::CJ(i = seq_len(n_sp), j = seq_len(per))
  d[, `:=`(scientific_name = sp[i], confidence = stats::runif(.N, 0.1, 0.99),
           site = sample.int(n_site, .N, replace = TRUE))]
  site_eff <- matrix(stats::rnorm(n_sp * n_site, 0, sd_site), n_sp)
  d[, eta := b0[i] + b1[i] * stats::qlogis(confidence) + site_eff[cbind(i, site)]]
  d[, verdict := ifelse(stats::runif(.N) < stats::plogis(eta), "correct", "incorrect")]
  d[, rel := sprintf("S%d/r%03d.wav", site, sample.int(60, .N, replace = TRUE))]
  d[, detection_datetime := sprintf("2026-%02d-10 06:00:00", 3 + j %% 3)]
  d[]
}

cs_sites <- function(d) unique(d[, .(rel, site_id = paste0("G", site))])

cs_select <- function(d, select = "one_se_logloss", sites = NULL, models = c("m0", "m1", "m2", "m3")) {
  pam_shared_select(pam_shared_data(d, "logit", "recording", sites), models, select, 5L)
}

test_that("folds keep groups whole and balanced", {
  g <- rep(letters, times = 1:26)
  f <- pam_group_folds(g, 5)
  expect_true(all(tapply(f, g, function(x) length(unique(x))) == 1L))
  expect_lte(diff(range(table(f))), 5)
  expect_error(pam_group_folds(c("a", "a", "b"), 3), "at least 3 different groups")
})

test_that("nights run from noon to noon at a site", {
  v <- data.table::data.table(scientific_name = "A", confidence = 0.5, verdict = "correct",
                              rel = c("G1/a.wav", "G1/b.wav", "G1/c.wav", "G2/a.wav"),
                              detection_datetime = c("2026-04-10 22:00:00", "2026-04-11 03:00:00",
                                                     "2026-04-11 14:00:00", "2026-04-10 22:00:00"))
  g <- pam_shared_data(v, "logit", "night")$group
  expect_equal(g[1], g[2]); expect_false(g[2] == g[3]); expect_false(g[1] == g[4])
})

test_that("the simple model is chosen when species do not differ, a species model when they do", {
  skip_if_not_installed("lme4")
  same <- cs_select(cs_clips(sd0 = 0))
  expect_equal(same$model, "m0")
  differ <- cs_select(cs_clips(sd0 = 1.8))
  expect_true(differ$model %in% c("m1", "m2"))
  expect_equal(differ$selection[model == "m3", status], "needs two or more sites")
  expect_equal(sum(differ$selection$chosen), 1L)
  expect_true(all(c("log_loss", "brier", "auc", "calib_slope") %in% names(differ$selection)))
})

test_that("site differences are found, and only from two sites on", {
  skip_if_not_installed("lme4")
  d <- cs_clips(sd0 = 1, sd1 = 0.5, sd_site = 2, per = 80, seed = 4)
  s <- cs_select(d, "best_auc", cs_sites(d))
  expect_equal(s$model, "m3")
})

test_that("species curves are recovered and few clips lean on the others", {
  skip_if_not_installed("lme4")
  d <- cs_clips(n_sp = 12, per = 120, sd0 = 1.5, seed = 7)
  truth <- unique(d[, .(scientific_name, b0 = eta - 1.2 * stats::qlogis(confidence))][, b0 := round(b0, 8)])
  few <- d[!(scientific_name == "Species 03" & j > 8)]
  dat <- pam_shared_data(few, "logit", "recording")
  s <- pam_shared_select(dat, "m1", "one_se_logloss", 5L)
  fits <- pam_shared_fits(s, truth$scientific_name, dat)
  est <- vapply(fits, `[[`, numeric(1), "intercept")
  expect_gt(stats::cor(est, truth$b0), 0.95)
  expect_equal(unname(vapply(fits, `[[`, numeric(1), "slope")[1]), 1.2, tolerance = 0.2)
  se <- vapply(fits, function(f) sqrt(f$vcov[1, 1]), numeric(1))
  expect_equal(names(which.max(se)), "Species 03")
  # the curve of a species is what the model itself predicts
  nd <- dat[scientific_name == "Species 05"][1:5]; nd[, x := x_raw - s$centre]
  f5 <- fits[["Species 05"]]
  expect_equal(stats::plogis(f5$intercept + f5$slope * nd$x_raw), pam_shared_predict(s$fit, nd), tolerance = 1e-6)
})

cs_project <- function(root, d, ...) {
  val_dir <- file.path(root, "det", "t", "validation"); dir.create(val_dir, recursive = TRUE)
  cfg <- list(paths = list(detections = file.path(root, "det"), logs = file.path(root, "logs"),
                           metadata = file.path(root, "meta"), audio_standardized = file.path(root, "audio")),
              birdnet = list(run_id = "t"), processing = list(min_confidence = 0.5),
              validation = list(bands = list(0.1, 0.5, 1), seed = 1), calibration = list(...))
  d <- data.table::copy(d)[, sample_id := .I]
  data.table::fwrite(d[, .(sample_id, scientific_name, confidence, rel, detection_datetime)], file.path(val_dir, "validation_samples.csv"))
  data.table::fwrite(d[, .(sample_id, verdict, true_species = "", note = "", reviewer = "x", reviewed_at = "")],
                     file.path(val_dir, "validation_results.csv"))
  if ("site" %in% names(d)) {
    dir.create(cfg$paths$metadata)
    m <- unique(d[, .(file_path = file.path(cfg$paths$audio_standardized, rel), grid = paste0("G", site),
                      deployment_id = "d1", qc_pass = TRUE, in_deployment = TRUE)])
    data.table::fwrite(m, file.path(cfg$paths$metadata, "audio_master.csv"))
  }
  cfg
}

cs_calibrate <- function(cfg, d, ...) {
  testthat::local_mocked_bindings(pam_validation_pool = function(cfg, run_id, ...) {
    data.table::copy(d)[, .(scientific_name, confidence, rel)]
  })
  suppressMessages(pam_calibrate(cfg, "t", ...))
}

test_that("pam_calibrate: a species with 8 clips gets a probability only from the shared engine", {
  skip_if_not_installed("lme4")
  d <- cs_clips(sd0 = 1.8)[!(scientific_name == "Species 02" & j > 8)][!(scientific_name == "Species 04" & j > 3)]
  cfg <- cs_project(withr::local_tempdir(), d)
  own <- cs_calibrate(cfg, d)
  expect_equal(own$engine, "per_species")
  expect_null(own$selection)
  hier <- cs_calibrate(cfg, d, engine = "hierarchical", write = TRUE, plots = FALSE)
  det <- data.table::data.table(scientific_name = c("Species 02", "Species 04"), confidence = 0.8)
  expect_true(all(is.na(pam_calibrated_probability(own, det)$p_correct)))
  p <- pam_calibrated_probability(hier, det)
  expect_equal(p$p_model, c("shared", "none"))           # 3 clips are too few for any curve
  expect_true(p$p_correct[1] > 0 && p$p_correct[1] < 1)
  expect_equal(hier$thresholds[scientific_name == "Species 04", method], "default")
  expect_true(all(c("species", "month", "site") %in% names(hier$quality)))
  files <- file.path(cfg$paths$detections, "t", "validation",
                     c("calibration_selection.csv", "calibration_quality_month.csv"))
  expect_true(all(file.exists(files)))
  cs_calibrate(cfg, d, write = TRUE, plots = FALSE)
  expect_false(any(file.exists(files)))                   # nothing left over from the other engine
})

test_that("site effects move the probability of a detection at that site", {
  skip_if_not_installed("lme4")
  d <- cs_clips(sd0 = 1, sd1 = 0.5, sd_site = 2, per = 80, seed = 4)
  cfg <- cs_project(withr::local_tempdir(), d, engine = "hierarchical", select = "best_auc")
  cal <- cs_calibrate(cfg, d)
  expect_true(cal$selection[model == "m3", chosen])
  at <- function(...) pam_calibrated_probability(cal, data.table::data.table(scientific_name = "Species 01", confidence = 0.6, ...))$p_correct
  by_site <- at(site_id = paste0("G", 1:4))
  expect_gt(diff(range(by_site)), 0.1)
  expect_equal(at(rel = d[site == 2, rel][1]), by_site[2])
  expect_equal(at(), at(site_id = "unknown"))
})

test_that("too little data or a missing package falls back to the models per species", {
  d <- cs_clips(n_sp = 2, per = 10)
  cfg <- cs_project(withr::local_tempdir(), d)
  expect_equal(cs_calibrate(cfg, d, engine = "hierarchical")$engine, "per_species")
  log <- paste(unlist(lapply(list.files(cfg$paths$logs, full.names = TRUE), readLines)), collapse = "\n")
  expect_match(log, "shared calibration not used")
})

test_that("the check by month points at the month where the model is off", {
  h <- data.table::data.table(month = rep(c("2026-03", "2026-04", "2026-05"), c(50, 50, 4)),
                              y = c(rep(0:1, 25), rep(0, 45), rep(1, 5), 1, 1, 1, 1), p = 0.5)
  k <- pam_calib_check(h, "month")
  expect_equal(k$fits, c(TRUE, FALSE, NA))
})

test_that("threshold bootstrap: an interval around the threshold, wider with fewer recordings", {
  d <- cs_clips(n_sp = 1, per = 300, sd0 = 0, seed = 3)
  run <- function(d) {
    cfg <- cs_project(withr::local_tempdir(), d)
    testthat::local_mocked_bindings(pam_validation_pool = function(cfg, run_id, ...) d[, .(scientific_name, confidence, rel)])
    suppressMessages(pam_threshold_bootstrap(cfg, "t", n_boot = 100))
  }
  b <- run(d)
  expect_true(b$boot_low < b$threshold && b$threshold < b$boot_high)
  expect_equal(b$threshold_safe, b$boot_high)
  expect_gt(b$share_solved, 0.9)
  # every clip five times in the same recording: no new information
  copies <- d[rep(seq_len(60), each = 5)][, rel := paste0("S1/", rep(seq_len(60), each = 5), ".wav")]
  b2 <- run(copies)
  expect_gt(b2$boot_high - b2$boot_low, b$boot_high - b$boot_low)
})
