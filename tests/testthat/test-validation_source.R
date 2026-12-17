src_bands <- c(0.3, 0.4, 0.5, 0.7, 1.0)

# a pool of three Western Ghats species; the Malabar Whistling-Thrush and the Malabar Parakeet are on the list, the Nilgiri Flycatcher is not
src_pool <- function(listed = c("Myophonus horsfieldii", "Psittacula columboides")) {
  withr::local_seed(7)
  mk <- function(sp, com, n) {
    st <- sort(runif(n, 0, 15))
    data.table::data.table(
      rel = "G_0001/test.wav", filename = "test.wav", grid = "G0001", recorder = "SW01",
      scientific_name = sp, common_name = com, species = paste(sp, com, sep = "_"),
      confidence = runif(n, 0.3, 1), mean_confidence = 0.5, n_windows = 1L,
      start_time = round(st, 1), end_time = round(st, 1) + 3,
      recording_date = as.Date("2026-04-10"),
      detection_datetime = as.POSIXct("2026-04-10 08:00:00", tz = "Asia/Kolkata") + st)
  }
  p <- data.table::rbindlist(list(mk("Myophonus horsfieldii", "Malabar Whistling-Thrush", 80), mk("Eumyias albicaudatus", "Nilgiri Flycatcher", 80),
                                  mk("Psittacula columboides", "Malabar Parakeet", 30)))
  p[, event_id := paste(rel, scientific_name, sprintf("%.1f", start_time), sep = "|")]
  p <- unique(p, by = "event_id")
  p[, on_list := if (is.null(listed)) NA else scientific_name %in% listed]
  data.table::setattr(p, "species_list", listed)
  p[]
}

src_cfg <- function(root, source = "auto") {
  list(paths = list(detections = file.path(root, "det"), logs = file.path(root, "logs"),
                    project_root = root),
       birdnet = list(run_id = "t"),
       processing = list(),
       validation = list(bands = list(0.3, 0.4, 0.5, 0.7, 1.0), n_per_cell = 4,
                         rare_max_events = 40, rare_n = 50, clip_pad_s = 3, seed = 1,
                         source = source))
}

read_samples <- function(cfg) {
  data.table::fread(file.path(cfg$paths$detections, "t", "validation", "validation_samples.csv"))
}

test_that("species_list source never returns off-list species, for every strategy", {
  pool <- src_pool()
  for (st in c("stratified", "random", "rare")) {
    cfg <- src_cfg(withr::local_tempdir())
    new <- suppressMessages(pam_validation_draw(cfg, "t", st, n = 30, pool = pool,
                                                source = "species_list"))
    expect_gt(nrow(new), 0L)
    expect_false(any(new$scientific_name == "Eumyias albicaudatus"), info = st)
    expect_true(all(new$on_list), info = st)
    expect_true(all(new$source == "species_list"), info = st)
  }
})

test_that("pool source is unchanged and records its source", {
  cfg <- src_cfg(withr::local_tempdir()); pool <- src_pool()
  new <- suppressMessages(pam_validation_draw(cfg, "t", "stratified", pool = pool, source = "pool"))
  expect_true("Eumyias albicaudatus" %in% new$scientific_name)
  expect_true(all(new$source == "pool"))
  expect_equal(sort(unique(new$on_list)), c(FALSE, TRUE))
  # the same events as a pool without the on_list column
  cfg2 <- src_cfg(withr::local_tempdir())
  new2 <- suppressMessages(pam_validation_draw(cfg2, "t", "stratified",
                                               pool = pool[, !"on_list"], source = "pool"))
  expect_equal(sort(new2$event_id), sort(new$event_id))
  expect_true(all(is.na(new2$on_list)))
})

test_that("auto picks the list when there is one and the pool when not", {
  cfg <- src_cfg(withr::local_tempdir())
  a <- suppressMessages(pam_validation_draw(cfg, "t", "random", n = 40, pool = src_pool()))
  expect_true(all(a$source == "species_list"))
  expect_false("Eumyias albicaudatus" %in% a$scientific_name)
  cfg2 <- src_cfg(withr::local_tempdir())
  b <- suppressMessages(pam_validation_draw(cfg2, "t", "random", n = 190, pool = src_pool(NULL)))
  expect_true(all(b$source == "pool"))
  expect_true("Eumyias albicaudatus" %in% b$scientific_name)
  expect_true(all(is.na(b$on_list)))
})

test_that("species_list without a list is a clear error", {
  cfg <- src_cfg(withr::local_tempdir())
  expect_error(suppressMessages(pam_validation_draw(cfg, "t", pool = src_pool(NULL),
                                                    source = "species_list")),
               "No species list is set")
  expect_error(pam_validation_draw(cfg, "t", pool = src_pool(), source = "nonsense"), "should be one of")
})

test_that("excluded events carry over mixed-source rounds", {
  cfg <- src_cfg(withr::local_tempdir()); pool <- src_pool()
  suppressMessages(pam_validation_draw(cfg, "t", "random", n = 40, pool = pool, source = "pool"))
  suppressMessages(pam_validation_draw(cfg, "t", "random", n = 40, pool = pool, source = "species_list"))
  suppressMessages(pam_validation_draw(cfg, "t", "random", n = 40, pool = pool, source = "pool"))
  s <- read_samples(cfg)
  expect_equal(anyDuplicated(s$event_id), 0L)
  expect_equal(s$source, rep(c("pool", "species_list", "pool"), each = 40))
  expect_equal(s$round, rep(1:3, each = 40))
})

test_that("an old samples file without source and on_list still takes new rounds", {
  cfg <- src_cfg(withr::local_tempdir()); pool <- src_pool()
  suppressMessages(pam_validation_draw(cfg, "t", "random", n = 10, pool = pool, source = "pool"))
  f <- file.path(cfg$paths$detections, "t", "validation", "validation_samples.csv")
  old <- data.table::fread(f)[, !c("source", "on_list")]
  data.table::fwrite(old, f)
  new <- suppressMessages(pam_validation_draw(cfg, "t", "random", n = 10, pool = pool,
                                              source = "species_list"))
  s <- read_samples(cfg)
  expect_equal(nrow(s), 20L)
  expect_true(all(is.na(s$source[1:10]) | s$source[1:10] == ""))
  expect_true(all(s$source[11:20] == "species_list"))
  expect_equal(anyDuplicated(s$event_id), 0L)
})

test_that("the list report counts events and flags names that match nothing", {
  cfg <- src_cfg(withr::local_tempdir())
  pool <- src_pool(c("Myophonus horsfieldii", "Malabar Gray Hornbill", "Rufous Babbler"))
  new <- suppressMessages(pam_validation_draw(cfg, "t", "random", n = 5, pool = pool))
  r <- attr(new, "list_report")
  expect_equal(r$n_on, pool[on_list == TRUE, .N])
  expect_equal(r$n_off, pool[on_list == FALSE, .N])
  expect_equal(r$species_on, 1L)
  expect_equal(r$species_off, 2L)
  expect_setequal(r$no_detections, c("Malabar Gray Hornbill", "Rufous Babbler"))
  log_file <- list.files(cfg$paths$logs, full.names = TRUE)
  expect_true(any(grepl("more than half", unlist(lapply(log_file, readLines)))))

  cfg2 <- src_cfg(withr::local_tempdir())
  ok <- suppressMessages(pam_validation_draw(cfg2, "t", "random", n = 5, pool = src_pool()))
  expect_length(attr(ok, "list_report")$no_detections, 0L)
  expect_false(length(list.files(cfg2$paths$logs)) > 0L &&
                 any(grepl("more than half", unlist(lapply(
                   list.files(cfg2$paths$logs, full.names = TRUE), readLines)))))
  # no list: no report
  cfg3 <- src_cfg(withr::local_tempdir())
  none <- suppressMessages(pam_validation_draw(cfg3, "t", "random", n = 5, pool = src_pool(NULL)))
  expect_null(attr(none, "list_report"))
})

test_that("metrics: per-source summary, on_list in cells, n_pool independent of source", {
  pool <- src_pool()
  val <- data.table::data.table(
    scientific_name = c("Myophonus horsfieldii", "Myophonus horsfieldii", "Eumyias albicaudatus", "Eumyias albicaudatus", "Psittacula columboides"),
    confidence = c(0.8, 0.8, 0.35, 0.35, 0.6),
    source = c("species_list", "species_list", "pool", "pool", "pool"),
    on_list = c(TRUE, TRUE, FALSE, FALSE, TRUE),
    verdict = c("correct", "incorrect", "correct", "correct", "unsure"),
    true_species = "")
  m <- pam_validation_metrics(val, pool, src_bands)
  bs <- m$by_source
  expect_equal(bs[source == "species_list", n_reviewed], 2L)
  expect_equal(bs[source == "species_list", precision], 0.5)
  expect_equal(bs[source == "pool" & on_list == FALSE, precision], 1)
  expect_equal(bs[source == "species_list", n_pool], pool[on_list == TRUE & confidence >= 0.3, .N])
  expect_equal(bs[source == "pool" & on_list == FALSE, n_pool], pool[confidence >= 0.3, .N])
  expect_true(is.na(bs[source == "pool" & on_list == TRUE, precision]))
  expect_equal(m$cells[scientific_name == "Eumyias albicaudatus", unique(on_list)], FALSE)
  expect_true(all(m$cells[scientific_name %in% c("Myophonus horsfieldii", "Psittacula columboides"), on_list]))

  # sizes and precision do not depend on the sources of the samples
  val2 <- data.table::copy(val)[, source := "pool"]
  m2 <- pam_validation_metrics(val2, pool, src_bands)
  expect_equal(m2$cells$n_pool, m$cells$n_pool)
  expect_equal(m2$cells$precision, m$cells$precision)

  # samples from before the source was recorded, and a pool without on_list
  m3 <- pam_validation_metrics(val[, !c("source", "on_list")], pool[, !"on_list"], src_bands)
  expect_equal(nrow(m3$by_source), 1L)
  expect_true(is.na(m3$by_source$source))
  expect_true(all(is.na(m3$cells$on_list)))
  expect_equal(m3$cells$n_pool, m$cells$n_pool)
})

# the pool and Stage 4 on the example project

ex_ready <- function(env = parent.frame()) {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE), envir = env)
  suppressMessages(pam_scan_audio(ex$cfg))
  ex
}

test_that("pool on_list matches scientific names, common names and BirdNET labels", {
  ex <- ex_ready()
  base <- suppressMessages(pam_validation_pool(ex$cfg))
  expect_true(all(is.na(base$on_list)))
  sp <- unique(base$scientific_name)
  skip_if(length(sp) < 2L, "the example has fewer than two species")
  one <- base[scientific_name == sp[1L]][1L]
  for (nm in c(one$scientific_name, one$common_name, one$species, tolower(one$common_name))) {
    p <- suppressMessages(pam_validation_pool(ex$cfg, species_list = nm))
    expect_true(all(p[scientific_name == sp[1L], on_list]), info = nm)
    expect_false(any(p[scientific_name != sp[1L], on_list]), info = nm)
    expect_equal(nrow(p), nrow(base))                  # the pool is not filtered
  }
})

test_that("the whitelist adds to the list in on_list", {
  ex <- ex_ready()
  base <- suppressMessages(pam_validation_pool(ex$cfg))
  sp <- unique(base$scientific_name)
  skip_if(length(sp) < 2L, "the example has fewer than two species")
  cfg <- ex$cfg
  cfg$processing$species_whitelist <- as.list(sp[1:2])
  p <- suppressMessages(pam_validation_pool(cfg, species_list = sp[1L]))
  expect_true(all(p[scientific_name %in% sp[1:2], on_list]))
})

test_that("validation and Stage 4 resolve the same list, in the documented order", {
  ex <- ex_ready(); cfg <- ex$cfg
  base <- suppressMessages(pam_validation_pool(cfg))
  sp <- unique(base$scientific_name)
  skip_if(length(sp) < 2L, "the example has fewer than two species")
  dir.create(cfg$paths$metadata, showWarnings = FALSE, recursive = TRUE)
  f1 <- file.path(cfg$paths$metadata, "list_processing.csv")
  f2 <- file.path(cfg$paths$metadata, "list_validation.txt")
  data.table::fwrite(data.table::data.table(scientific_name = sp[1L]), f1)
  writeLines(sp[2L], f2)

  cfg$processing$species_list_file <- "metadata/list_processing.csv"
  expect_equal(pamline:::pam_resolve_species_list(cfg), sp[1L])
  expect_equal(pamline:::pam_resolve_species_list(cfg, sections = "processing"), sp[1L])
  proc <- suppressMessages(pam_process_detections(cfg))
  expect_setequal(proc$clean$scientific_name, sp[1L])
  p <- suppressMessages(pam_validation_pool(cfg))
  expect_setequal(p[on_list == TRUE, unique(scientific_name)], sp[1L])

  cfg$validation$species_list_file <- "metadata/list_validation.txt"
  expect_equal(pamline:::pam_resolve_species_list(cfg), sp[2L])
  p2 <- suppressMessages(pam_validation_pool(cfg))
  expect_setequal(p2[on_list == TRUE, unique(scientific_name)], sp[2L])
  expect_equal(pamline:::pam_resolve_species_list(cfg, species_list = sp[3L]), sp[3L])
  expect_equal(pamline:::pam_resolve_species_list(cfg, species_list = f2), sp[2L])

  cfg$validation$species_list_file <- "metadata/nope.csv"
  expect_error(pamline:::pam_resolve_species_list(cfg), "File not found")
  # with auto, a list in the processing section alone restricts the draw
  cfg$validation$species_list_file <- NULL
  new <- suppressMessages(pam_validation_draw(cfg, strategy = "random", n = 200))
  expect_true(all(new$source == "species_list"))
  expect_setequal(unique(new$scientific_name), sp[1L])
})
