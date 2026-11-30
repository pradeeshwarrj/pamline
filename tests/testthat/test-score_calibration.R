# Stage 5c: logistic-regression calibration of scores against reviewed verdicts.

# reviewed samples drawn from a known logistic curve on the logit scale
sim_val <- function(n, b0, b1, species = "Sp A", lo = 0.3, hi = 0.99, seed = 1) {
  withr::with_seed(seed, {
    conf <- stats::runif(n, lo, hi)
    p <- stats::plogis(b0 + b1 * stats::qlogis(conf))
    data.table::data.table(scientific_name = species, confidence = conf,
                           verdict = ifelse(stats::runif(n) < p, "correct", "incorrect"))
  })
}
true_threshold <- function(b0, b1, target) {
  stats::plogis((stats::qlogis(target) - b0) / b1)
}

test_that("the fitted threshold recovers the true one and its interval covers it", {
  val <- sim_val(800, b0 = -1, b1 = 1.5)
  fit <- pamline:::pam_fit_calibration(val, "logit", min_judged = 30, min_per_class = 5)
  expect_equal(fit$models$status, c("ok", "ok"))
  expect_equal(fit$models$scientific_name, c("Sp A", "ALL"))
  sol <- pamline:::pam_calib_solve(fit$fits[["Sp A"]], target = 0.9, "logit")
  truth <- true_threshold(-1, 1.5, 0.9)
  expect_lt(abs(sol$threshold - truth), 0.03)
  expect_true(sol$ci_low <= truth && truth <= sol$ci_high)
  expect_true(sol$ci_low < sol$threshold && sol$threshold < sol$ci_high)
  expect_false(sol$extrapolated)
})

test_that("a higher target gives a higher threshold", {
  fit <- pamline:::pam_fit_calibration(sim_val(800, -1, 1.5), "logit", 30, 5)$fits[["Sp A"]]
  t80 <- pamline:::pam_calib_solve(fit, 0.8)$threshold
  t90 <- pamline:::pam_calib_solve(fit, 0.9)$threshold
  expect_lt(t80, t90)
})

test_that("the raw scale also works", {
  val <- sim_val(1200, b0 = -2, b1 = 6)   # roughly linear in the score on (0.3, 0.99)
  val[, verdict := ifelse(stats::plogis(-2 + 6 * confidence) > stats::runif(.N), "correct", "incorrect")]
  fit <- pamline:::pam_fit_calibration(val, "raw", 30, 5)$fits[["Sp A"]]
  expect_equal(fit$status, "ok")
  sol <- pamline:::pam_calib_solve(fit, 0.9, "raw")
  expect_lt(abs(sol$threshold - (stats::qlogis(0.9) + 2) / 6), 0.06)
})

test_that("unsure verdicts are ignored", {
  val <- sim_val(300, -1, 1.5)
  more <- data.table::copy(val)[1:50][, verdict := "unsure"]
  a <- pamline:::pam_fit_calibration(val, "logit", 30, 5)$models
  b <- pamline:::pam_fit_calibration(rbind(val, more), "logit", 30, 5)$models
  expect_equal(a, b)
})

test_that("species without a usable model get a status, not odd numbers", {
  few <- sim_val(10, -1, 1.5)
  expect_equal(pamline:::pam_fit_calibration(few, "logit", 30, 5)$models$status[1], "too_few")

  one <- sim_val(60, 6, 0.1)              # almost everything correct
  one[, verdict := "correct"]
  expect_equal(pamline:::pam_fit_calibration(one, "logit", 30, 5)$models$status[1], "one_outcome")

  flat <- data.table::data.table(scientific_name = "Sp A", confidence = rep(0.6, 60),
                                 verdict = rep(c("correct", "incorrect"), 30))
  expect_equal(pamline:::pam_fit_calibration(flat, "logit", 30, 5)$models$status[1],
               "no_score_range")

  neg <- sim_val(600, 1, -1.5)            # higher score, less often correct
  fit_neg <- pamline:::pam_fit_calibration(neg, "logit", 30, 5)$fits[["Sp A"]]
  expect_equal(fit_neg$status, "no_slope")
  expect_true(is.na(pamline:::pam_calib_solve(fit_neg, 0.9)$threshold))

  sep <- sim_val(80, 0, 1)
  sep[, verdict := ifelse(confidence > 0.6, "correct", "incorrect")]
  fit_sep <- pamline:::pam_fit_calibration(sep, "logit", 30, 5)$fits[["Sp A"]]
  expect_equal(fit_sep$status, "separation")
  expect_true(is.na(pamline:::pam_calib_solve(fit_sep, 0.9)$threshold))
})

test_that("an unreachable target and a target met everywhere are reported", {
  weak <- pamline:::pam_fit_calibration(sim_val(2000, -3, 0.3), "logit", 30, 5)$fits[["Sp A"]]
  sol <- pamline:::pam_calib_solve(weak, 0.9)
  expect_true(is.na(sol$threshold))
  expect_match(sol$note, "not reached")

  easy <- sim_val(800, 3, 1)             # about 90% correct even at the lowest score
  fit <- pamline:::pam_fit_calibration(easy, "logit", 30, 5)$fits[["Sp A"]]
  sol2 <- pamline:::pam_calib_solve(fit, 0.8)
  expect_equal(sol2$threshold, min(easy$confidence), tolerance = 1e-6)
  expect_match(sol2$note, "already met")
})

# pam_calibrate() with a made-up validation file and pool
mock_cfg <- function(...) {
  list(paths = list(logs = withr::local_tempdir(.local_envir = parent.frame()),
                    detections = withr::local_tempdir(.local_envir = parent.frame())),
       birdnet = list(run_id = "r1"), processing = list(min_confidence = 0.5), ...)
}
mock_inputs <- function() {
  a <- sim_val(600, -1, 1.5, "Sp A", seed = 11)
  b <- sim_val(12, -1, 1.5, "Sp B", seed = 12)       # too few judged samples
  d <- sim_val(80, 0, 1, "Sp D", seed = 13)          # perfectly separated
  d[, verdict := ifelse(confidence > 0.6, "correct", "incorrect")]
  e <- sim_val(10, 0, 1, "Sp E", seed = 14)[, verdict := "correct"]     # all correct
  f <- sim_val(8, 0, 1, "Sp F", seed = 15)[, verdict := "incorrect"]    # all incorrect
  val <- rbind(a, b, d, e, f)
  pool <- data.table::rbindlist(lapply(paste("Sp", LETTERS[1:6]), function(sp) {
    data.table::data.table(scientific_name = sp,
                           confidence = withr::with_seed(5, stats::runif(400, 0.3, 0.99)))
  }))
  list(val = val, pool = pool)
}

test_that("species without a model get the default threshold unless the pooled fallback is asked for", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cfg <- mock_cfg()
  cal <- suppressMessages(pam_calibrate(cfg, target = 0.9))
  th <- cal$thresholds
  expect_equal(th$scientific_name, paste("Sp", LETTERS[1:6]))
  expect_equal(th[scientific_name == "Sp A", method], "logistic")
  expect_equal(th[scientific_name != "Sp A", method], rep("default", 5))
  expect_equal(th[scientific_name != "Sp A", threshold], rep(0.5, 5))
  expect_true(all(th$threshold >= 0 & th$threshold <= 1 & !is.na(th$threshold)))
  expect_lt(abs(th[scientific_name == "Sp A", threshold] - true_threshold(-1, 1.5, 0.9)), 0.04)
  # the expected precision of the kept events is at least the probability at the threshold
  ok <- th[!is.na(precision_est)]
  expect_true(nrow(ok) >= 1L)
  expect_true(all(ok$precision_est >= ok$p_at_threshold - 1e-9))
  expect_true(all(th$n_events_kept <= 400))
  expect_true(all(c("ALL", "Sp A") %in% cal$curve$scientific_name))
  expect_equal(cal$target, 0.9)
  expect_match(th[scientific_name == "Sp B", reason], "too_few")
  expect_match(th[scientific_name == "Sp B", reason], "default threshold used")
})

test_that("the reason says when a species' own reviews were all correct or all incorrect", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  th <- suppressMessages(pam_calibrate(mock_cfg()))$thresholds
  expect_match(th[scientific_name == "Sp E", reason], "all 10 reviewed samples were correct")
  expect_match(th[scientific_name == "Sp F", reason], "all 8 reviewed samples were incorrect")
  expect_false(grepl("all [0-9]+ reviewed", th[scientific_name == "Sp B", reason]))   # only 12 mixed samples
  expect_false(grepl("all [0-9]+ reviewed", th[scientific_name == "Sp C", reason]))   # never reviewed
})

test_that("pooled_fallback = TRUE uses the pooled model, but only when its slope is significant", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cfg <- mock_cfg()
  pooled <- suppressMessages(pam_calibrate(cfg, target = 0.9, pooled_fallback = TRUE))
  th <- pooled$thresholds
  expect_lt(pooled$models[scientific_name == "ALL", slope_p], 0.05)
  expect_equal(th[scientific_name %in% c("Sp B", "Sp C"), method], c("pooled", "pooled"))
  expect_match(th[scientific_name == "Sp B", reason], "pooled model")
  expect_true(th[scientific_name == "Sp B", threshold] > 0.3)

  # a weak, uncertain rise of the correct share with the score: the pooled model is not trusted
  weak <- rbind(sim_val(50, 1.5, 0.25, "Sp A", seed = 3), sim_val(10, 1.5, 0.25, "Sp B", seed = 4))
  weak_pool <- data.table::rbindlist(lapply(c("Sp A", "Sp B"), function(sp) {
    data.table::data.table(scientific_name = sp, confidence = stats::runif(100, 0.3, 0.99))
  }))
  testthat::local_mocked_bindings(pam_validation_import = function(...) weak,
                                  pam_validation_pool = function(...) weak_pool)
  w <- suppressMessages(pam_calibrate(cfg, target = 0.9, pooled_fallback = TRUE))
  expect_gte(w$models[scientific_name == "ALL", slope_p], 0.05)
  expect_equal(w$thresholds[scientific_name == "Sp B", method], "default")
  expect_match(w$thresholds[scientific_name == "Sp B", reason], "pooled model not trusted")
})

test_that("pam_calibrate writes only on request and checks its arguments", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cfg <- mock_cfg()
  out_dir <- file.path(cfg$paths$detections, "r1", "validation")
  suppressMessages(pam_calibrate(cfg))
  expect_false(dir.exists(out_dir))
  suppressMessages(pam_calibrate(cfg, write = TRUE))
  expect_true(all(file.exists(file.path(out_dir, c("calibration_models.csv",
                                                   "calibration_thresholds.csv")))))
  expect_error(pam_calibrate(cfg, target = 1), "strictly between")
  expect_error(pam_calibrate(cfg, target = c(0.5, 0.6)), "strictly between")
  expect_error(pam_calibrate(cfg, score_scale = "foo"))
})

test_that("pam_species_thresholds(method = 'logistic') keeps the Stage 4 layout and honours manual values", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cfg <- mock_cfg()
  thr <- suppressMessages(pam_species_thresholds(
    cfg, method = "logistic", manual = data.frame(scientific_name = "Sp A", threshold = 0.77)))
  expect_named(thr, c("scientific_name", "threshold", "method", "precision_est", "coverage",
                      "n_judged", "n_events_kept", "reason"))
  expect_equal(thr[scientific_name == "Sp A", threshold], 0.77)
  expect_equal(thr[scientific_name == "Sp A", method], "manual")
  expect_true(all(thr[scientific_name != "Sp A", method] %in% c("logistic", "pooled", "default")))
})

test_that("the example project works end to end and the CSV feeds Stage 4", {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE))
  res <- suppressMessages(pam_scan_audio(ex$cfg))
  new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
  val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
  results <- data.frame(sample_id = new$sample_id,
                        verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
                        true_species = NA_character_, note = "", reviewer = "test",
                        reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
  utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
  thr <- suppressMessages(pam_species_thresholds(ex$cfg, method = "logistic", write = TRUE))
  path <- file.path(val_dir, "species_thresholds.csv")
  expect_true(file.exists(path))
  ex$cfg$processing$species_thresholds_file <- path
  out <- suppressMessages(pam_process_detections(ex$cfg))
  chk <- merge(out$clean, thr[, .(scientific_name, threshold)], by = "scientific_name")
  expect_true(all(chk$confidence >= chk$threshold))
})

test_that("pam_plot_calibration draws fitted species and rejects other input", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cal <- suppressMessages(pam_calibrate(mock_cfg()))
  expect_s3_class(pam_plot_calibration(cal), "ggplot")
  expect_s3_class(pam_plot_calibration(cal, species = "ALL"), "ggplot")
  expect_error(pam_plot_calibration(cal, species = "Sp B"), "fitted calibration model")
  expect_error(pam_plot_calibration(list()), "pam_calibrate")
})

test_that("the config checks the calibration block", {
  ok <- list(calibration = list(target_precision = 0.9, min_judged = 30,
                                min_per_class = 5, score_scale = "logit"))
  expect_silent(pam_config_validate(ok))
  expect_error(pam_config_validate(list(calibration = list(target_precision = 1))), "target_precision")
  expect_error(pam_config_validate(list(calibration = list(min_judged = 0))), "min_judged")
  expect_error(pam_config_validate(list(calibration = list(score_scale = "foo"))), "score_scale")
})

# ---- Stage 5c extras: AUC, status, counts, significant slope, probabilities, plot files ----

test_that("the AUC is the chance that a correct detection scores above an incorrect one", {
  expect_equal(pamline:::pam_calib_auc(c(1, 2, 3, 4), c(0, 0, 1, 1)), 1)
  expect_equal(pamline:::pam_calib_auc(c(4, 3, 2, 1), c(0, 0, 1, 1)), 0)
  expect_equal(pamline:::pam_calib_auc(c(1, 1, 1, 1), c(0, 0, 1, 1)), 0.5)        # ties count half
  expect_equal(pamline:::pam_calib_auc(c(1, 3, 2, 4), c(0, 1, 0, 1)), 1)
  expect_equal(pamline:::pam_calib_auc(c(1, 2, 3), c(1, 1, 1)), NA_real_)
  # it agrees with the definition by all pairs
  d <- sim_val(60, -1, 1.5, seed = 8)
  y <- as.integer(d$verdict == "correct"); x <- d$confidence
  pairs <- outer(x[y == 1], x[y == 0], ">") + 0.5 * outer(x[y == 1], x[y == 0], "==")
  expect_equal(pamline:::pam_calib_auc(x, y), mean(pairs))
})

test_that("a strong curve has a high AUC and the models table carries it", {
  fit <- pamline:::pam_fit_calibration(sim_val(800, -1, 1.5), "logit", 30, 5)
  expect_true("auc" %in% names(fit$models))
  expect_gt(fit$models[scientific_name == "Sp A", auc], 0.6)
  expect_lte(fit$models[scientific_name == "Sp A", auc], 1)
  # not computed when no model could be considered
  few <- pamline:::pam_fit_calibration(sim_val(10, -1, 1.5), "logit", 30, 5)
  expect_true(is.na(few$models$auc[1]))
})

test_that("an own model needs a significant slope; the pooled model is not held to it", {
  weak <- rbind(sim_val(50, 1.5, 0.25, "Sp A", seed = 3))
  loose <- pamline:::pam_fit_calibration(weak, "logit", 30, 5, own_max_p = Inf)
  expect_equal(loose$models[scientific_name == "Sp A", status], "ok")
  expect_gt(loose$models[scientific_name == "Sp A", slope_p], 0.05)
  strict <- pamline:::pam_fit_calibration(weak, "logit", 30, 5, own_max_p = 0.05)
  expect_equal(strict$models[scientific_name == "Sp A", status], "weak_slope")
  expect_equal(strict$models[scientific_name == "ALL", status], "ok")          # pooled unchanged
  expect_true(is.na(pamline:::pam_calib_solve(strict$fits[["Sp A"]], 0.9)$threshold))
  # a clear relationship passes
  good <- pamline:::pam_fit_calibration(sim_val(800, -1, 1.5), "logit", 30, 5, own_max_p = 0.05)
  expect_equal(good$models[scientific_name == "Sp A", status], "ok")
})

test_that("pam_calibrate reports status, counts and AUC per species, and applies own_max_p", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cfg <- mock_cfg()
  th <- suppressMessages(pam_calibrate(cfg))$thresholds
  expect_true(all(c("model_status", "n_correct", "n_incorrect", "auc") %in% names(th)))
  expect_equal(th[scientific_name == "Sp A", model_status], "ok")
  expect_equal(th[scientific_name == "Sp B", model_status], "too_few")
  expect_equal(th[scientific_name == "Sp C", model_status], "none")             # never reviewed
  expect_equal(th[scientific_name == "Sp D", model_status], "separation")
  expect_equal(th[scientific_name == "Sp E", model_status], "too_few")                # only 10 judged
  a <- th[scientific_name == "Sp A"]
  expect_equal(a$n_correct + a$n_incorrect, a$n_judged)
  expect_equal(th[scientific_name == "Sp E", c(n_correct, n_incorrect)], c(10L, 0L))
  expect_equal(th[scientific_name == "Sp C", c(n_correct, n_incorrect)], c(0L, 0L))
  expect_gt(a$auc, 0.6)
  expect_true(is.na(th[scientific_name == "Sp C", auc]))

  # with weak data and the default rule, the species falls back; with Inf it keeps its model
  weak <- sim_val(50, 1.5, 0.25, "Sp A", seed = 3)
  weak_pool <- data.table::data.table(scientific_name = "Sp A",
                                      confidence = withr::with_seed(5, stats::runif(100, 0.3, 0.99)))
  testthat::local_mocked_bindings(pam_validation_import = function(...) weak,
                                  pam_validation_pool = function(...) weak_pool)
  strict <- suppressMessages(pam_calibrate(cfg))$thresholds
  expect_equal(strict$model_status, "weak_slope")
  expect_equal(strict$method, "default")
  expect_match(strict$reason, "weak_slope")
  loose <- suppressMessages(pam_calibrate(cfg, own_max_p = Inf))$thresholds
  expect_equal(loose$model_status, "ok")
  expect_equal(loose$method, "logistic")
  expect_error(pam_calibrate(cfg, own_max_p = 0), "own_max_p")
  expect_error(pam_calibrate(cfg, own_max_p = "a"), "own_max_p")
  # the config sets the default
  cfg2 <- mock_cfg(calibration = list(own_max_p = 1))
  expect_equal(suppressMessages(pam_calibrate(cfg2))$thresholds$method, "logistic")
})

test_that("pam_calibrated_probability uses each species' own model, the pooled one, or none", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cal <- suppressMessages(pam_calibrate(mock_cfg(), pooled_fallback = TRUE))
  det <- data.frame(scientific_name = c("Sp A", "Sp A", "Sp A", "Sp B", "Sp Z"),
                    confidence = c(0.4, 0.7, 0.95, 0.8, 0.8))
  out <- pam_calibrated_probability(cal, det)
  expect_equal(nrow(out), 5L)
  expect_true(all(c("p_correct", "p_model") %in% names(out)))
  expect_equal(out$p_model[1:3], rep("logistic", 3))
  expect_true(all(diff(out$p_correct[1:3]) > 0))                                # rises with the score
  m <- cal$models[scientific_name == "Sp A"]
  expect_equal(out$p_correct[2], stats::plogis(m$intercept + m$slope * stats::qlogis(0.7)))
  expect_equal(out$p_model[4], "pooled")                                         # Sp B: no own model
  mp <- cal$models[scientific_name == "ALL"]
  expect_equal(out$p_correct[4], stats::plogis(mp$intercept + mp$slope * stats::qlogis(0.8)))
  expect_equal(out$p_model[5], "none")                                           # unknown species: no model
  # without the pooled fallback they have no model, so no probability
  cal0 <- suppressMessages(pam_calibrate(mock_cfg()))
  out0 <- pam_calibrated_probability(cal0, det)
  expect_true(all(is.na(out0$p_correct[4:5])))
  expect_equal(out0$p_model[4:5], c("none", "none"))
  # below the lowest reviewed score there is no extrapolation
  low <- pam_calibrated_probability(cal0, data.frame(scientific_name = "Sp A", confidence = 0.05))
  expect_true(is.na(low$p_correct))
  expect_equal(nrow(pam_calibrated_probability(cal0, det[0, ])), 0L)
  expect_error(pam_calibrated_probability(list(), det), "pam_calibrate")
  expect_error(pam_calibrated_probability(cal0, data.frame(a = 1)), "scientific_name")
})

test_that("write = TRUE saves one plot per fitted model; plots = FALSE and write = FALSE do not", {
  inp <- mock_inputs()
  testthat::local_mocked_bindings(pam_validation_import = function(...) inp$val,
                                  pam_validation_pool = function(...) inp$pool)
  cfg <- mock_cfg()
  plot_dir <- file.path(cfg$paths$detections, "r1", "validation", "calibration_plots")
  suppressMessages(pam_calibrate(cfg))
  expect_false(dir.exists(plot_dir))
  suppressMessages(pam_calibrate(cfg, write = TRUE, plots = FALSE))
  expect_false(dir.exists(plot_dir))
  suppressMessages(pam_calibrate(cfg, write = TRUE))
  expect_setequal(list.files(plot_dir), c("ALL.png", "Sp_A.png"))
  expect_gt(file.size(file.path(plot_dir, "Sp_A.png")), 1000)
})

test_that("the config checks own_max_p", {
  expect_silent(pam_config_validate(list(calibration = list(own_max_p = 0.05))))
  expect_error(pam_config_validate(list(calibration = list(own_max_p = 0))), "own_max_p")
  expect_error(pam_config_validate(list(calibration = list(own_max_p = 2))), "own_max_p")
})
