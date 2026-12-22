# Preview of a round, what still needs review, and the "gaps" round

sp_bands <- c(0.3, 0.5, 0.7, 1.0)

sp_pool <- function(seed = 3) {
  withr::local_seed(seed)
  mk <- function(sp, com, n) data.table::data.table(
    rel = sprintf("G_0001/r%02d.wav", sample.int(20, n, TRUE)), filename = "x.wav",
    grid = "G0001", recorder = "SW01", scientific_name = sp, common_name = com,
    species = paste(sp, com, sep = "_"), confidence = stats::runif(n, 0.3, 1),
    mean_confidence = 0.5, n_windows = 1L, start_time = seq_len(n) * 4, end_time = seq_len(n) * 4 + 3,
    recording_date = as.Date("2026-04-10"),
    detection_datetime = as.POSIXct("2026-04-10 08:00:00", tz = "Asia/Kolkata") + seq_len(n) * 4)
  p <- rbind(mk("Myophonus horsfieldii", "Malabar Whistling-Thrush", 400),
             mk("Eumyias albicaudatus", "Nilgiri Flycatcher", 60),
             mk("Ocyceros griseus", "Malabar Grey Hornbill", 6))
  p[, event_id := paste(rel, scientific_name, start_time, sep = "|")]
  p[, on_list := NA][]
}

sp_cfg <- function(root) {
  list(paths = list(detections = file.path(root, "det"), logs = file.path(root, "logs"), project_root = root),
       birdnet = list(run_id = "t"), processing = list(),
       validation = list(bands = as.list(sp_bands), n_per_cell = 5, rare_max_events = 10, rare_n = 50,
                         clip_pad_s = 3, seed = 1, min_judged_per_cell = 10, max_ci_width = 0.3))
}

sp_review <- function(cfg, share = 0.8, rows = NULL) {
  d <- file.path(cfg$paths$detections, "t", "validation")
  s <- data.table::fread(file.path(d, "validation_samples.csv"))
  if (!is.null(rows)) s <- s[rows]
  r <- s[, .(sample_id, verdict = ifelse(seq_len(.N) %% 10 < share * 10, "correct", "incorrect"),
             true_species = "", note = "", reviewer = "Asha", reviewed_at = "2026-05-01 10:00:00")]
  data.table::fwrite(r, file.path(d, "validation_results.csv"))
}

test_that("the preview counts exactly what the draw then adds, and writes nothing", {
  pool <- sp_pool()
  for (st in c("stratified", "random", "rare")) {
    root <- withr::local_tempdir(); cfg <- sp_cfg(root)
    pre <- pam_validation_preview(cfg, "t", st, n = 30, pool = pool)
    expect_length(list.files(root, recursive = TRUE), 0L)
    new <- suppressMessages(pam_validation_draw(cfg, "t", st, n = 30, pool = pool))
    expect_equal(pre$n_new, nrow(new), info = st)
    expect_equal(sum(pre$cells$n_new), nrow(new), info = st)
    expect_equal(pre$n_species, data.table::uniqueN(new$scientific_name), info = st)
    expect_equal(sum(pre$cells$n_pool), nrow(pool), info = st)
    expect_false(anyNA(pre$cells$common_name), info = st)
    expect_equal(pre$n_left, nrow(pool) - nrow(new), info = st)
    again <- pam_validation_preview(cfg, "t", st, n = 30, pool = pool)
    expect_equal(again$n_drawn, nrow(new), info = st)
    expect_equal(again$n_waiting, nrow(new), info = st)
    expect_equal(again$n_total, again$n_drawn + again$n_new, info = st)
  }
  one <- pam_validation_preview(cfg, "t", "stratified", species = "Nilgiri Flycatcher", pool = pool)
  expect_equal(one$n_species, 1L)
  expect_equal(one$n_new, 15L)
})

test_that("with nothing reviewed every species needs clips, but never more than it has", {
  pool <- sp_pool()
  s <- pam_review_support(NULL, pool, sp_bands)
  expect_true(all(s$species$status == "draw more"))
  expect_true(all(s$cells$n_extra == pmin(10L, s$cells$n_pool)))
  expect_equal(s$species[scientific_name == "Ocyceros griseus", n_extra], 6L)
})

test_that("waiting clips count before new ones, and enough is enough", {
  pool <- sp_pool(); cfg <- sp_cfg(withr::local_tempdir())
  suppressMessages(pam_validation_draw(cfg, "t", "stratified", n_per_cell = 10, pool = pool))
  smp <- data.table::fread(file.path(cfg$paths$detections, "t", "validation", "validation_samples.csv"))
  s <- pam_review_support(NULL, pool, sp_bands, samples = smp)
  expect_true(all(s$species$n_extra == 0L))
  expect_true(all(s$species$status == "review the waiting clips"))
  val <- data.table::copy(smp)[, verdict := "correct"]
  done <- pam_review_support(val, pool, sp_bands, samples = smp)
  expect_equal(done$species[scientific_name == "Myophonus horsfieldii", status], "enough")
  expect_equal(done$species[scientific_name == "Ocyceros griseus", status], "all events reviewed")
  # unsure is not a judgement
  unsure <- pam_review_support(data.table::copy(smp)[, verdict := "unsure"], pool, sp_bands, samples = smp)
  expect_equal(unsure$species[scientific_name == "Myophonus horsfieldii", n_extra], 30L)
})

test_that("a wide interval asks for more clips where most events are", {
  pool <- sp_pool()
  smp <- pam_validation_sample(pool, "stratified", bands = sp_bands, n_per_cell = 10)
  smp[, `:=`(sample_id = .I, verdict = rep_len(c("correct", "incorrect"), .N))]
  narrow <- pam_review_support(smp, pool, sp_bands, max_ci_width = 0.1)
  off <- pam_review_support(smp, pool, sp_bands, max_ci_width = NULL)
  expect_gt(narrow$species[scientific_name == "Myophonus horsfieldii", n_extra], 100L)
  expect_equal(off$species[scientific_name == "Myophonus horsfieldii", n_extra], 0L)
  cl <- narrow$cells[scientific_name == "Myophonus horsfieldii"]
  expect_equal(order(cl$n_extra), order(cl$n_pool))
  expect_equal(pam_clips_for_width(0.8, 50, 0.2, 0.3), 0)
})

test_that("a gaps round draws the missing clips and closes the gap", {
  pool <- sp_pool(); cfg <- sp_cfg(withr::local_tempdir())
  suppressMessages(pam_validation_draw(cfg, "t", "stratified", n_per_cell = 3, pool = pool))
  sp_review(cfg)
  m <- suppressMessages(pam_validation_report(cfg, "t", pool = pool))
  want <- sum(m$support$cells$n_extra)
  expect_gt(want, 0L)
  expect_equal(pam_validation_preview(cfg, "t", "gaps", pool = pool)$n_new, want)
  new <- suppressMessages(pam_validation_draw(cfg, "t", "gaps", pool = pool))
  expect_equal(nrow(new), want)
  expect_true(all(new$strategy == "gaps"))
  smp <- data.table::fread(file.path(cfg$paths$detections, "t", "validation", "validation_samples.csv"))
  expect_equal(anyDuplicated(smp$event_id), 0L)
  after <- pam_validation_preview(cfg, "t", "gaps", pool = pool)
  expect_equal(after$n_new, 0L)
  expect_true(file.exists(file.path(cfg$paths$detections, "t", "validation", "still_to_review.csv")))
  expect_error(pam_validation_sample(pool, "gaps", bands = sp_bands), "gaps")
})
