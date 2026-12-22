# Export for false-positive occupancy models

fp_project <- function(env = parent.frame(), strategy = "occasion") {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE), envir = env)
  suppressMessages(pam_scan_audio(ex$cfg))
  ex$cfg$occupancy$min_detections <- 1
  ex$cfg$occupancy$min_effort_hours <- 0
  ex
}
fp_review <- function(ex, verdict) {
  new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "occasion"))
  v <- data.table::data.table(sample_id = new$sample_id, verdict = verdict(new), true_species = "", note = "",
                              reviewer = "Asha", reviewed_at = "2026-06-01")
  data.table::fwrite(v, file.path(ex$cfg$paths$detections, "run01", "validation", "validation_results.csv"))
  new
}

test_that("the roll-up names each kind of result", {
  ev <- data.table::data.table(
    scientific_name = "Myophonus horsfieldii", occasion_id = c("a", "a", "b", "b", "c", "c", "d", "e"),
    confidence = 0.8, verdict = c("correct", "incorrect", "incorrect", "incorrect", "incorrect", NA, "unsure", NA))
  r <- pam_fp_results(ev)
  expect_equal(r$result, c("confirmed", "rejected", "partly reviewed", "unsure", "not reviewed"))
  expect_equal(r$n_detections, c(2L, 2L, 2L, 1L, 1L))
})

test_that("confirmed occasions are 2, other detections 1, and the tables agree with the histories", {
  ex <- fp_project()
  fp_review(ex, function(s) ifelse(s$scientific_name == s$scientific_name[1], "correct", "incorrect"))
  out <- file.path(ex$root, "fp")
  fp <- suppressMessages(pam_export_occupancy_fp(ex$cfg, out_dir = out))
  suppressMessages(pam_process_detections(ex$cfg))
  occ <- suppressMessages(pam_build_occupancy(ex$cfg, run_id = "run01", force = TRUE))
  for (sp in names(fp$y)) {
    h <- occ$histories[[grep(paste0("^", sp), names(occ$histories))]]
    m <- as.matrix(h[, -1]); rownames(m) <- h$site_id
    expect_equal((fp$y[[sp]] > 0) * 1L, m[rownames(fp$y[[sp]]), colnames(fp$y[[sp]]), drop = FALSE], ignore_attr = TRUE)
  }
  expect_equal(sum(fp$summary$n_confirmed > 0), 1L)
  expect_equal(fp$type, c(0L, 0L, ncol(fp$y[[1]])))
  expect_true(all(file.exists(fp$files)))
  schema <- jsonlite::read_json(file.path(out, "schema.json"))
  expect_equal(schema$name, "pamline-occupancy-fp")
  expect_setequal(unlist(schema$files), setdiff(basename(fp$files), "schema.json"))
  # round trip of a wide table
  back <- data.table::fread(file.path(out, schema$species[[1]]), header = TRUE)
  expect_equal(as.matrix(back[, -1]), fp$y[[1]], ignore_attr = TRUE)
  expect_true(all(fp$verdicts$design == "occasion"))
  expect_true(all(fp$verdicts$inclusion_prob > 0))
  expect_true(all(fp$verdicts$event_id %in% fp$detections$event_id))
  expect_true(all(fp$detections$occasion_id %in% fp$occasions$occasion_id))
})

test_that("it works before any review, for chosen species, and refuses nonsense", {
  ex <- fp_project()
  sp <- pam_validation_pool(ex$cfg)$scientific_name[1]
  fp <- suppressMessages(pam_export_occupancy_fp(ex$cfg, out_dir = file.path(ex$root, "fp"), species = sp))
  expect_equal(names(fp$y), sp)
  expect_equal(fp$summary$n_confirmed, 0L)
  expect_equal(nrow(fp$verdicts), 0L)
  expect_error(suppressMessages(pam_export_occupancy_fp(ex$cfg, out_dir = tempfile(), species = "Not a bird")), "No detections")
  expect_error(pam_export_occupancy_fp(ex$cfg, out_dir = ""), "single folder")
  expect_error(pam_export_occupancy_fp(ex$cfg, out_dir = tempfile(), species = "none"), "No species")
  ex$cfg$occupancy$min_detections <- 1e6
  expect_error(suppressMessages(pam_export_occupancy_fp(ex$cfg, out_dir = tempfile())), "min_detections")
})

test_that("annotated segments join by site and day", {
  ex <- fp_project()
  seg <- suppressMessages(pam_recall_draw(ex$cfg, n = 3, run_id = NULL))
  expect_true(all(seg$inclusion_prob > 0 & seg$inclusion_prob <= 1))
  sp <- pam_validation_pool(ex$cfg)$scientific_name[1]
  truth <- data.table::data.table(segment_id = seg$segment_id, present = c(paste0(sp, "_x"), "", "")[seq_len(nrow(seg))],
                                  possible = c("", paste0(sp, "_x"), "")[seq_len(nrow(seg))])
  data.table::fwrite(truth, file.path(pam_gt_dir(ex$cfg), "recall_annotations.csv"))
  fp <- suppressMessages(pam_export_occupancy_fp(ex$cfg, out_dir = file.path(ex$root, "fp"), species = sp))
  expect_equal(fp$annotations$present, c(1L, NA, 0L)[seq_len(nrow(seg))])
  expect_true(all(fp$annotations$occasion_id %in% fp$occasions$occasion_id))
})

test_that("histories can count calibrated probability instead of confidence", {
  ev <- data.table::data.table(scientific_name = rep(c("Myophonus horsfieldii", "Eumyias albicaudatus"), each = 3),
                               confidence = rep(c(0.4, 0.6, 0.9), 2))
  cal <- list(score_scale = "raw",
              thresholds = data.table::data.table(scientific_name = c("Myophonus horsfieldii", "Eumyias albicaudatus"),
                                                  method = c("logistic", "default")),
              models = data.table::data.table(scientific_name = "Myophonus horsfieldii", intercept = -8, slope = 10,
                                              status = "ok", score_min = 0.3))
  p <- pam_occupancy_counted(ev, rep(0.5, 6), list(detection = "p_correct", p_min = 0.5), cal)
  expect_equal(p$counted, c(FALSE, FALSE, TRUE, FALSE, TRUE, TRUE))
  expect_equal(p$by_p, rep(c(TRUE, FALSE), each = 3))
  thr <- pam_occupancy_counted(ev, rep(0.5, 6), list(detection = "threshold"))
  expect_equal(thr$counted, ev$confidence >= 0.5)
  ex <- fp_project()
  suppressMessages(pam_process_detections(ex$cfg))
  ex$cfg$occupancy$detection <- "p_correct"
  expect_error(suppressMessages(pam_build_occupancy(ex$cfg, run_id = "run01", force = TRUE)), "reviewed validation sample")
  fp_review(ex, function(s) rep("correct", nrow(s)))              # too few clips: every species keeps its threshold
  occ <- suppressMessages(pam_build_occupancy(ex$cfg, run_id = "run01", force = TRUE))
  expect_true(all(grepl("^confidence", occ$summary$detection_rule)))
})

test_that("unmarked fits the exported layout and recovers the false-positive rate", {
  skip_if_not_installed("unmarked")
  skip_on_cran()
  withr::local_seed(4)
  z <- stats::rbinom(150, 1, 0.5)
  y <- t(vapply(z, function(k) {
    if (k) stats::rbinom(8, 1, 0.6) * (1 + stats::rbinom(8, 1, 0.5)) else stats::rbinom(8, 1, 0.15)
  }, numeric(8)))
  umf <- unmarked::unmarkedFrameOccuFP(y = y, type = c(0L, 0L, 8L))
  fit <- unmarked::occuFP(~1, ~1, ~1, ~1, data = umf)
  est <- unmarked::coef(fit)
  expect_equal(unname(stats::plogis(est[grep("^fp", names(est))])), 0.15, tolerance = 0.3)
})
