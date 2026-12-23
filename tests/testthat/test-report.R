test_that("pam_report_data: missing all CSV files returns all-NULL list with warnings", {
  cfg <- list(
    paths = list(
      metadata   = withr::local_tempdir(),
      detections = withr::local_tempdir(),
      validation = withr::local_tempdir(),
      occupancy  = withr::local_tempdir(),
      logs       = withr::local_tempdir()
    )
  )
  run_id <- "test_run"
  # No CSV files created — every read should warn and return NULL
  result <- suppressWarnings(pamline:::pam_report_data(cfg, run_id))
  expect_type(result, "list")
  expect_null(result$effort)
  expect_null(result$detections)
  expect_null(result$precision)
  expect_null(result$recall)
  expect_null(result$occupancy)
})

test_that("pam_report_data: reads audio_master.csv when present", {
  meta_dir <- withr::local_tempdir()
  cfg <- list(
    paths = list(
      metadata   = meta_dir,
      detections = withr::local_tempdir(),
      validation = withr::local_tempdir(),
      occupancy  = withr::local_tempdir(),
      logs       = withr::local_tempdir()
    )
  )
  # Minimal audio_master.csv — must include start_time for pam_daily_effort
  write.csv(
    data.frame(
      file_path      = "a.wav",
      site_id        = "S1",
      duration_s     = 300,
      recording_date = "2024-01-01",
      start_time     = "2024-01-01 08:00:00",
      qc_pass        = TRUE,
      in_deployment  = TRUE,
      stringsAsFactors = FALSE
    ),
    file.path(meta_dir, "audio_master.csv"),
    row.names = FALSE
  )
  result <- suppressWarnings(pamline:::pam_report_data(cfg, "run1"))
  expect_false(is.null(result$effort))
})

test_that("pam_report_excel: requires openxlsx and creates xlsx with at least one sheet", {
  skip_if_not_installed("openxlsx")
  out <- tempfile(fileext = ".xlsx")
  data <- list(
    effort     = data.frame(site = "S1", days = 5),
    detections = data.frame(species = "Turdus merula", n = 10),
    precision  = NULL,
    recall     = NULL,
    occupancy  = NULL
  )
  result <- pamline:::pam_report_excel(data, out)
  expect_equal(result, out)
  expect_true(file.exists(out))
  wb <- openxlsx::loadWorkbook(out)
  expect_gte(length(openxlsx::sheets(wb)), 1L)
})

test_that("pam_report_excel: NULL-only data still creates a workbook file", {
  skip_if_not_installed("openxlsx")
  out <- tempfile(fileext = ".xlsx")
  data <- list(effort = NULL, detections = NULL, precision = NULL,
               recall = NULL, occupancy = NULL)
  # May warn about empty workbook, but should not error
  suppressWarnings(pamline:::pam_report_excel(data, out))
  expect_true(file.exists(out))
})

test_that("pam_report_excel: errors clearly when openxlsx is missing", {
  skip_if(requireNamespace("openxlsx", quietly = TRUE),
          "openxlsx is installed — cannot test missing-package path")
  expect_error(pamline:::pam_report_excel(list(), tempfile(fileext = ".xlsx")),
               "openxlsx")
})

# ── pam_report_data: individual path coverage ────────────────────────────────

test_that("pam_report_data: detections_clean.csv populates detections and species_counts", {
  det_dir  <- withr::local_tempdir()
  run_id   <- "run1"
  proc_dir <- file.path(det_dir, run_id, "processed")
  dir.create(proc_dir, recursive = TRUE)

  write.csv(
    data.frame(
      species          = c("Turdus merula_Common Blackbird",
                           "Turdus merula_Common Blackbird",
                           "Parus major_Great Tit"),
      scientific_name  = c("Turdus merula", "Turdus merula", "Parus major"),
      common_name      = c("Common Blackbird", "Common Blackbird", "Great Tit"),
      confidence       = c(0.90, 0.85, 0.75),
      grid             = c("GRID1", "GRID1", "GRID2"),
      stringsAsFactors = FALSE
    ),
    file.path(proc_dir, "detections_clean.csv"),
    row.names = FALSE
  )

  cfg <- list(
    paths = list(
      metadata   = withr::local_tempdir(),
      detections = det_dir,
      validation = withr::local_tempdir(),
      occupancy  = withr::local_tempdir(),
      logs       = withr::local_tempdir()
    )
  )

  result <- suppressWarnings(pamline:::pam_report_data(cfg, run_id))

  expect_false(is.null(result$detections))
  expect_equal(nrow(result$detections), 3L)
  expect_false(is.null(result$species_counts))
  # Two distinct species: Turdus merula (2 events), Parus major (1), sorted descending
  expect_equal(nrow(result$species_counts), 2L)
  expect_equal(result$species_counts$events[1], 2L)
})

test_that("pam_report_data: detection_datetime column populates hourly_pattern", {
  det_dir  <- withr::local_tempdir()
  run_id   <- "run1"
  proc_dir <- file.path(det_dir, run_id, "processed")
  dir.create(proc_dir, recursive = TRUE)

  write.csv(
    data.frame(
      species            = c("Turdus merula_Common Blackbird",
                             "Turdus merula_Common Blackbird"),
      scientific_name    = c("Turdus merula", "Turdus merula"),
      common_name        = c("Common Blackbird", "Common Blackbird"),
      confidence         = c(0.9, 0.8),
      grid               = c("GRID1", "GRID1"),
      detection_datetime = c("2024-01-01 06:10:00", "2024-01-01 06:45:00"),
      stringsAsFactors   = FALSE
    ),
    file.path(proc_dir, "detections_clean.csv"),
    row.names = FALSE
  )

  cfg <- list(
    paths = list(
      metadata   = withr::local_tempdir(),
      detections = det_dir,
      validation = withr::local_tempdir(),
      occupancy  = withr::local_tempdir(),
      logs       = withr::local_tempdir()
    )
  )

  result <- suppressWarnings(pamline:::pam_report_data(cfg, run_id))

  expect_false(is.null(result$hourly_pattern))
  expect_true("hour" %in% names(result$hourly_pattern))
  expect_equal(result$hourly_pattern$hour[1], 6L)
  expect_equal(result$hourly_pattern$n[1], 2L)
})

test_that("pam_report_data: precision_by_cell.csv populates precision when present", {
  det_dir <- withr::local_tempdir()
  run_id  <- "run1"
  val_dir <- file.path(det_dir, run_id, "validation")
  dir.create(val_dir, recursive = TRUE)

  write.csv(
    data.frame(
      species          = "Turdus merula",
      precision        = 0.90,
      stringsAsFactors = FALSE
    ),
    file.path(val_dir, "precision_by_cell.csv"),
    row.names = FALSE
  )

  cfg <- list(
    paths = list(
      metadata   = withr::local_tempdir(),
      detections = det_dir,
      validation = withr::local_tempdir(),
      occupancy  = withr::local_tempdir(),
      logs       = withr::local_tempdir()
    )
  )

  result <- suppressWarnings(pamline:::pam_report_data(cfg, run_id))

  expect_false(is.null(result$precision))
  expect_equal(result$precision$species[1], "Turdus merula")
})

test_that("pam_report_data: recall_by_species_threshold.csv populates recall when present", {
  det_dir <- withr::local_tempdir()
  run_id  <- "run1"
  val_dir <- file.path(det_dir, run_id, "validation")
  dir.create(val_dir, recursive = TRUE)

  write.csv(
    data.frame(
      species          = "Turdus merula",
      recall           = 0.80,
      threshold        = 0.5,
      stringsAsFactors = FALSE
    ),
    file.path(val_dir, "recall_by_species_threshold.csv"),
    row.names = FALSE
  )

  cfg <- list(
    paths = list(
      metadata   = withr::local_tempdir(),
      detections = det_dir,
      validation = withr::local_tempdir(),
      occupancy  = withr::local_tempdir(),
      logs       = withr::local_tempdir()
    )
  )

  result <- suppressWarnings(pamline:::pam_report_data(cfg, run_id))

  expect_false(is.null(result$recall))
  expect_equal(result$recall$species[1], "Turdus merula")
})

test_that("pam_report_data: occupancy_summary.csv populates occupancy when present", {
  occ_dir <- withr::local_tempdir()
  run_id  <- "run1"
  run_occ <- file.path(occ_dir, run_id)
  dir.create(run_occ, recursive = TRUE)

  write.csv(
    data.frame(
      species          = "Turdus merula",
      psi_mean         = 0.72,
      psi_se           = 0.06,
      stringsAsFactors = FALSE
    ),
    file.path(run_occ, "occupancy_summary.csv"),
    row.names = FALSE
  )

  cfg <- list(
    paths = list(
      metadata   = withr::local_tempdir(),
      detections = withr::local_tempdir(),
      validation = withr::local_tempdir(),
      occupancy  = occ_dir,
      logs       = withr::local_tempdir()
    )
  )

  result <- suppressWarnings(pamline:::pam_report_data(cfg, run_id))

  expect_false(is.null(result$occupancy))
  expect_equal(result$occupancy$species[1], "Turdus merula")
})

# ── pam_report_data: effort branch (audio_master.csv present) ─────────────────

test_that("pam_report_data: audio_master.csv present populates effort", {
  meta_dir <- withr::local_tempdir()
  det_dir  <- withr::local_tempdir()
  run_id   <- "run_effort"

  # Write a minimal audio_master with valid entries
  master <- data.table::data.table(
    file_path     = file.path(meta_dir, "rec.wav"),
    grid          = "GRID1",
    deployment_id = "D01",
    start_time    = "2024-03-01T06:00:00Z",
    duration_s    = 7200,
    qc_pass       = TRUE,
    in_deployment = TRUE
  )
  data.table::fwrite(master, file.path(meta_dir, "audio_master.csv"))

  cfg <- list(
    filenames  = list(timezone = "UTC"),
    occupancy  = list(min_effort_hours = 2),
    paths = list(
      metadata   = meta_dir,
      detections = det_dir,
      validation = withr::local_tempdir(),
      occupancy  = withr::local_tempdir(),
      logs       = withr::local_tempdir()
    )
  )

  result <- suppressWarnings(pamline:::pam_report_data(cfg, run_id))
  expect_false(is.null(result$effort))
  expect_s3_class(result$effort, "data.table")
  expect_true("effort_hours" %in% names(result$effort))
})

# ── pam_report_excel: writes xlsx with expected sheets ───────────────────────

test_that("pam_report_excel: writes xlsx and returns path", {
  skip_if_not_installed("openxlsx")
  out <- tempfile(fileext = ".xlsx")
  data <- list(
    effort = data.table::data.table(
      site_id = "S1", occasion_date = as.Date("2024-01-01"),
      effort_hours = 4, sufficient = TRUE
    ),
    species_counts = data.table::data.table(
      species = "Turdus merula_Common Blackbird", events = 5L, sites = 1L
    ),
    hourly_pattern = data.table::data.table(hour = 6L, n = 3L),
    precision      = NULL,
    recall         = NULL,
    occupancy      = NULL
  )
  result <- pamline:::pam_report_excel(data, out)
  expect_equal(result, out)
  expect_true(file.exists(out))
  wb <- openxlsx::loadWorkbook(out)
  expect_true("Effort" %in% openxlsx::sheets(wb))
  expect_true("Detections" %in% openxlsx::sheets(wb))
  expect_true("Hourly_Pattern" %in% openxlsx::sheets(wb))
  unlink(out)
})

test_that("pam_report_excel: aborts informatively when openxlsx missing", {
  # Simulate openxlsx being absent by mocking requireNamespace
  with_mocked_bindings(
    requireNamespace = function(pkg, ...) FALSE,
    .package = "base",
    expect_error(
      pamline:::pam_report_excel(list(), tempfile(fileext = ".xlsx")),
      "openxlsx"
    )
  )
})

test_that("pam_report_excel: NULL sections add none of the named section sheets", {
  skip_if_not_installed("openxlsx")
  out <- tempfile(fileext = ".xlsx")
  data <- list(
    effort = NULL, species_counts = NULL, hourly_pattern = NULL,
    precision = NULL, recall = NULL, occupancy = NULL
  )
  # openxlsx warns "Workbook does not contain any worksheets" when saving
  # an empty workbook and auto-adds a blank sheet — suppress that known noise.
  suppressWarnings(result <- pamline:::pam_report_excel(data, out))
  wb     <- openxlsx::loadWorkbook(out)
  sheets <- openxlsx::sheets(wb)
  # None of the *content* sheets should have been created
  expect_false("Effort"         %in% sheets)
  expect_false("Detections"     %in% sheets)
  expect_false("Hourly_Pattern" %in% sheets)
  expect_false("Precision"      %in% sheets)
  expect_false("Recall"         %in% sheets)
  expect_false("Occupancy"      %in% sheets)
  unlink(out)
})

# ── pam_report_excel: all sections ────────────────────────────────────────────

test_that("pam_report_excel: writes Precision, Recall and Occupancy sheets when present", {
  skip_if_not_installed("openxlsx")
  out <- withr::local_tempfile(fileext = ".xlsx")
  data <- list(
    effort = NULL, species_counts = NULL, hourly_pattern = NULL,
    precision = data.table::data.table(species = "A", precision = 0.9),
    recall    = data.table::data.table(species = "A", recall = 0.8),
    occupancy = data.table::data.table(species = "A", naive_occupancy = 0.5)
  )
  pamline:::pam_report_excel(data, out)
  sheets <- openxlsx::sheets(openxlsx::loadWorkbook(out))
  expect_true(all(c("Precision", "Recall", "Occupancy") %in% sheets))
  expect_false("Effort" %in% sheets)
})

test_that("pam_report_excel: zero-row tables do not create sheets", {
  skip_if_not_installed("openxlsx")
  out <- withr::local_tempfile(fileext = ".xlsx")
  data <- list(effort = data.table::data.table(site_id = character()),
               species_counts = NULL, hourly_pattern = NULL,
               precision = NULL, recall = NULL, occupancy = NULL)
  suppressWarnings(pamline:::pam_report_excel(data, out))
  expect_false("Effort" %in% openxlsx::sheets(openxlsx::loadWorkbook(out)))
})

# ── pam_report orchestration ──────────────────────────────────────────────────

make_report_cfg <- function(tmp) {
  list(
    paths = list(metadata = file.path(tmp, "meta"), detections = file.path(tmp, "det"),
                 occupancy = file.path(tmp, "occ"), logs = file.path(tmp, "logs"),
                 reports = file.path(tmp, "reports")),
    birdnet = list(run_id = "run1"),
    report = list(formats = "excel", title = "T", author = "A")
  )
}

skip_if_no_report_template <- function() {
  skip_if_not_installed("rmarkdown")
  skip_if(!nzchar(system.file("rmd", "pam_report.Rmd", package = "pamline")),
          "report template not available")
}

test_that("pam_report: excel format writes workbook, skips when present, rewrites on force", {
  skip_if_no_report_template()
  skip_if_not_installed("openxlsx")
  tmp <- withr::local_tempdir()
  cfg <- make_report_cfg(tmp)
  gen <- suppressWarnings(suppressMessages(pam_report(cfg)))
  expect_equal(basename(gen), "report_run1.xlsx")
  expect_true(file.exists(gen))

  gen2 <- suppressWarnings(suppressMessages(pam_report(cfg)))
  expect_length(gen2, 0L)

  gen3 <- suppressWarnings(suppressMessages(pam_report(cfg, force = TRUE)))
  expect_equal(gen3, gen)
})

test_that("pam_report: creates output_dir and defaults title/author when unset", {
  skip_if_no_report_template()
  skip_if_not_installed("openxlsx")
  tmp <- withr::local_tempdir()
  cfg <- make_report_cfg(tmp)
  cfg$report$title <- NULL
  cfg$report$author <- NULL
  out_dir <- file.path(tmp, "new", "dir")
  gen <- suppressWarnings(suppressMessages(pam_report(cfg, output_dir = out_dir)))
  expect_true(dir.exists(out_dir))
  expect_length(gen, 1L)
})

test_that("pam_report: html and pdf use rmarkdown::render and are listed when produced", {
  skip_if_no_report_template()
  tmp <- withr::local_tempdir()
  cfg <- make_report_cfg(tmp)
  cfg$report$formats <- c("html", "pdf")
  testthat::local_mocked_bindings(
    render = function(input, output_format, output_file, output_dir, ...) {
      file.create(file.path(output_dir, output_file))
      invisible(NULL)
    },
    .package = "rmarkdown"
  )
  gen <- suppressMessages(pam_report(cfg))
  expect_equal(basename(gen), c("report_run1.html", "report_run1.pdf"))
  # second call: both exist and are skipped
  expect_length(suppressMessages(pam_report(cfg)), 0L)
})

test_that("pam_report: render failures are logged and do not abort other formats", {
  skip_if_no_report_template()
  skip_if_not_installed("openxlsx")
  tmp <- withr::local_tempdir()
  cfg <- make_report_cfg(tmp)
  cfg$report$formats <- c("html", "pdf", "excel")
  testthat::local_mocked_bindings(
    render = function(...) stop("no latex"),
    .package = "rmarkdown"
  )
  expect_warning(gen <- suppressMessages(pam_report(cfg)), "HTML and PDF report not written")
  expect_equal(basename(gen), "report_run1.xlsx")
  log_txt <- paste(readLines(file.path(tmp, "logs", "08_report.log")), collapse = "\n")
  expect_match(log_txt, "HTML rendering failed")
  expect_match(log_txt, "PDF rendering failed")
})

test_that("pam_report: excel failure is logged and not listed", {
  skip_if_no_report_template()
  tmp <- withr::local_tempdir()
  cfg <- make_report_cfg(tmp)
  testthat::local_mocked_bindings(
    pam_report_excel = function(...) stop("disk full"),
    .package = "pamline"
  )
  gen <- suppressWarnings(suppressMessages(pam_report(cfg)))
  expect_length(gen, 0L)
  log_txt <- paste(readLines(file.path(tmp, "logs", "08_report.log")), collapse = "\n")
  expect_match(log_txt, "Excel writing failed")
})


# ---- ecological sections: activity, richness, thresholds ---------------------------------------

make_report_example <- function(env = parent.frame()) {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE), envir = env)
  suppressMessages(pam_scan_audio(ex$cfg))
  proc <- suppressMessages(pam_process_detections(ex$cfg))
  list(ex = ex, proc = proc)
}

test_that("pam_report_data adds activity and richness tables when stages 1 and 4 are done", {
  r <- make_report_example()
  data <- suppressMessages(pam_report_data(r$ex$cfg, "run01"))
  expect_named(data$activity_hour, c("period", "species", "scientific_name", "n_detections",
                                     "effort_hours", "detections_per_hour", "relative_activity"))
  expect_equal(sort(unique(data$activity_hour$period)), c(6L, 18L))
  expect_equal(sum(data$activity_hour$n_detections), nrow(r$proc$clean))
  expect_false(is.null(data$activity_week))
  expect_equal(sum(data$activity_week$n_detections), nrow(r$proc$clean))
  # the smooth activity curves, with one for all species together
  expect_false(is.null(data$activity_density))
  expect_true("All species" %in% data$activity_density$species)
  expect_equal(unique(data$activity_density[species == "All species", n_detections]), nrow(r$proc$clean))
  expect_true(all(setdiff(unique(data$activity_density$species), "All species") %in%
                    data$activity_hour$species))
  expect_equal(sum(data$activity_density[species == "All species", density], na.rm = TRUE) * 0.1, 1,
               tolerance = 1e-9)
  expect_equal(sort(data$richness_sites$site_id), c("G0059", "G0110"))
  expect_equal(data$richness_estimates$n_sites, 2L)
  expect_equal(data$richness_accumulation$n_sites, 1:2)
  expect_null(data$thresholds)
})

test_that("pam_report_data leaves the ecological sections empty when inputs are missing", {
  cfg <- list(paths = list(metadata = withr::local_tempdir(), detections = withr::local_tempdir(),
                           validation = withr::local_tempdir(), occupancy = withr::local_tempdir(),
                           logs = withr::local_tempdir()))
  result <- suppressWarnings(pamline:::pam_report_data(cfg, "none"))
  for (field in c("activity_hour", "activity_density", "activity_week", "richness_sites", "richness_estimates",
                  "richness_accumulation", "thresholds")) {
    expect_true(field %in% names(result))
    expect_null(result[[field]])
  }
})

test_that("a failure in an ecological section is logged and does not stop the report data", {
  r <- make_report_example()
  testthat::local_mocked_bindings(
    pam_richness = function(...) stop("richness broke"),
    .package = "pamline"
  )
  data <- suppressMessages(pam_report_data(r$ex$cfg, "run01"))
  expect_null(data$richness_sites)
  expect_false(is.null(data$activity_hour))
  log_txt <- paste(readLines(file.path(r$ex$cfg$paths$logs, "08_report.log")), collapse = "\n")
  expect_match(log_txt, "Richness not added to the report: richness broke")
})

test_that("a failure in the activity density is logged and leaves the hourly table in place", {
  r <- make_report_example()
  testthat::local_mocked_bindings(
    pam_activity_density = function(...) stop("density broke"),
    .package = "pamline"
  )
  data <- suppressMessages(pam_report_data(r$ex$cfg, "run01"))
  expect_null(data$activity_density)
  expect_false(is.null(data$activity_hour))
  expect_false(is.null(data$richness_sites))
  log_txt <- paste(readLines(file.path(r$ex$cfg$paths$logs, "08_report.log")), collapse = "\n")
  expect_match(log_txt, "Activity density not added to the report: density broke")
})

test_that("saved species thresholds are picked up by the report data", {
  r <- make_report_example()
  dir <- file.path(r$ex$cfg$paths$detections, "run01", "validation")
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(data.frame(scientific_name = c("A a", "B b"), threshold = c(0.4, 0.7),
                              method = "plateau"), file.path(dir, "species_thresholds.csv"),
                   row.names = FALSE)
  data <- suppressMessages(pam_report_data(r$ex$cfg, "run01"))
  expect_equal(data$thresholds$threshold, c(0.4, 0.7))
})

test_that("the Excel report has a sheet for each ecological table that exists", {
  skip_if_not_installed("openxlsx")
  r <- make_report_example()
  dir <- file.path(r$ex$cfg$paths$detections, "run01", "validation")
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(data.frame(scientific_name = "A a", threshold = 0.4),
                   file.path(dir, "species_thresholds.csv"), row.names = FALSE)
  data <- suppressMessages(pam_report_data(r$ex$cfg, "run01"))
  path <- withr::local_tempfile(fileext = ".xlsx")
  pamline:::pam_report_excel(data, path)
  sheets <- openxlsx::getSheetNames(path)
  expect_true(all(c("Richness_Sites", "Richness_Estimates", "Species_Accumulation",
                    "Activity_Hour", "Activity_Density", "Activity_Week", "Species_Thresholds") %in% sheets))
  without <- data
  without$richness_sites <- NULL
  without$activity_density <- NULL
  without$thresholds <- data.table::data.table()
  path2 <- withr::local_tempfile(fileext = ".xlsx")
  pamline:::pam_report_excel(without, path2)
  sheets2 <- openxlsx::getSheetNames(path2)
  expect_false("Richness_Sites" %in% sheets2)
  expect_false("Species_Thresholds" %in% sheets2)
  expect_false("Activity_Density" %in% sheets2)
  expect_true("Activity_Hour" %in% sheets2)
})

test_that("the HTML report renders the richness and activity sections", {
  skip_on_cran()
  skip_if_not_installed("rmarkdown")
  skip_if_not(rmarkdown::pandoc_available(), "pandoc is not available")
  skip_if(!nzchar(system.file("rmd", "pam_report.Rmd", package = "pamline")),
          "report template not available")
  r <- make_report_example()
  files <- suppressWarnings(suppressMessages(pam_report(r$ex$cfg, formats = "html")))
  expect_length(files, 1L)
  expect_true(file.exists(files))
  # pandoc wraps long headings and captions over several lines, so ignore line breaks
  html <- gsub("\\s+", " ", paste(readLines(files, warn = FALSE), collapse = " "))
  expect_match(html, "Sites and species richness", fixed = TRUE)
  expect_match(html, "When species are active", fixed = TRUE)
  expect_match(html, "Chao2 estimate", fixed = TRUE)
  expect_match(html, "circular kernel density", fixed = TRUE)
  # a clip of each species, and nothing loaded from elsewhere
  expect_equal(lengths(regmatches(html, gregexpr("<figure class=\"pf\">", html, fixed = TRUE))), 3L)
  expect_match(html, "How reliable the detections are: no clips have been reviewed", fixed = TRUE)
  expect_false(grepl("(src|href)=\"https?://", html))
})

# ---- 1.4.0: the run itself, findings, sections, species -----------------------------------------

report_validated <- function(env = parent.frame()) {
  r <- make_report_example(env)
  cfg <- r$ex$cfg
  new <- suppressMessages(pam_validation_draw(cfg, strategy = "random", n = 8))
  dir <- file.path(cfg$paths$detections, "run01", "validation")
  verdict <- ifelse(new$scientific_name == "Gracula indica", "incorrect", "correct")
  utils::write.csv(data.frame(sample_id = new$sample_id, verdict = verdict, true_species = "", note = "",
                              reviewer = "Asha", reviewed_at = "2026-06-01"),
                   file.path(dir, "validation_results.csv"), row.names = FALSE)
  suppressWarnings(suppressMessages(pam_validation_report(cfg)))
  suppressMessages(pam_build_occupancy(cfg))
  list(cfg = cfg, new = new, verdict = verdict, proc = r$proc)
}

test_that("the report data describe the run: methods, quality, cleaning, species", {
  r <- report_validated()
  d <- suppressMessages(pam_report_data(r$cfg, "run01"))
  expect_equal(d$funnel$kept[1L], r$proc$steps$n_before[1L])
  expect_equal(utils::tail(d$funnel$kept, 1L), nrow(r$proc$clean))
  expect_equal(sum(d$funnel$removed), nrow(r$proc$removed))
  expect_true(all(d$quality$level %in% c("ok", "note", "problem")))
  expect_equal(d$quality[check == "Files scanned", value], "6 (6 used)")
  s <- d$species_summary
  expect_equal(sum(s$events), nrow(r$proc$clean))
  expect_false(is.unsorted(-s$events))
  expect_equal(s[scientific_name == "Psittacula columboides", sites], 2L)
  expect_true(all(d$presence$share > 0 & d$presence$share <= 1))
  expect_equal(unlist(d$review[c("correct", "incorrect")], use.names = FALSE),
               c(sum(r$verdict == "correct"), sum(r$verdict == "incorrect")))
  expect_true(all(c("Model", "Software", "Lowest confidence kept") %in% d$methods$item))
})

test_that("the settings saved with the run win over the config", {
  r <- make_report_example()
  yaml::write_yaml(list(started = "2026-05-01 10:00:00", birdnet_version = "1.7.0",
                        settings = list(model_kind = "stock", classifier_name = "birdnet_v2.4", library = "litert",
                                        min_confidence = 0.15)),
                   file.path(r$ex$cfg$paths$detections, "run01", "run_settings_20260501_100000.yml"))
  m <- pam_report_methods(r$ex$cfg, "run01")
  expect_equal(m[item == "Model", value], "BirdNET 2.4")
  expect_equal(m[item == "Run with", value], "birdnet 1.7.0 (litert)")
  expect_equal(m[item == "Lowest confidence stored", value], "0.15")
})

test_that("key findings repeat the numbers of the tables", {
  r <- report_validated()
  d <- suppressMessages(pam_report_data(r$cfg, "run01"))
  f <- d$findings
  expect_match(f, "**Malabar Parakeet** was detected most often (5 events at 2 sites)", fixed = TRUE, all = FALSE)
  expect_match(f, "**3 species** were kept, in 10 events.", fixed = TRUE, all = FALSE)
  expect_false(any(grepl("Chao2", f)))                     # two sites are too few for an estimate
  expect_match(f, sprintf("%d correct", sum(r$verdict == "correct")), all = FALSE)
  expect_false(any(grepl("NA|NaN|Inf|NULL", f)))
  expect_length(pam_report_findings(list()), 0L)
})

test_that("many tied species and a single unreviewed species read well", {
  occ <- data.table::data.table(species = paste0("S ", letters[1:5], "_Bird ", 1:5), naive_occupancy = 1,
                                n_sites = 4L, n_sites_detected = 4L)
  f <- pam_report_findings(list(occupancy = occ))
  expect_match(f, "**Bird 1**, **Bird 2** and 3 other species were detected", fixed = TRUE)
  s <- data.table::data.table(scientific_name = c("A a", "B b"), common_name = c("One", "Two"), events = c(9L, 1L),
                              sites = 1L, n_judged = c(5L, 0L))
  expect_match(pam_report_findings(list(species_summary = s)),
               "**1 of the 2 species kept has no reviewed detection**: Two (1 event).", fixed = TRUE, all = FALSE)
})

test_that("a choice of species restricts the species tables, not the run", {
  r <- report_validated()
  all <- suppressMessages(pam_report_data(r$cfg, "run01"))
  one <- suppressMessages(pam_report_data(r$cfg, "run01", species = "Malabar Parakeet"))
  expect_equal(one$species_summary$scientific_name, "Psittacula columboides")
  expect_equal(unique(sub("_.*", "", one$occupancy$species)), "Psittacula columboides")
  expect_equal(setdiff(one$by_threshold$scientific_name, "ALL"), "Psittacula columboides")
  expect_equal(one$effort, all$effort)
  expect_equal(one$richness_sites, all$richness_sites)
  expect_error(suppressMessages(pam_report_data(r$cfg, "run01", species = "Nilgiri Flycatcher")), "Species not found")
})

test_that("sections and top_n are checked, and missing sections say why", {
  r <- make_report_example()
  expect_error(pam_report(r$ex$cfg, sections = "weather"), "Unknown report section: weather")
  expect_error(pam_report(r$ex$cfg, top_n = 0), "top_n")
  d <- suppressMessages(pam_report_data(r$ex$cfg, "run01"))
  plan <- pam_report_plan(d, c("species", "reliability", "soundscape"))
  expect_equal(plan$show, "species")
  expect_named(plan$missing, c("reliability", "soundscape"))
})

test_that("every figure draws, and gives NULL without data", {
  withr::local_pdf(NULL)
  r <- report_validated()
  d <- suppressMessages(pam_report_data(r$cfg, "run01"))
  d$soundscape <- data.table::CJ(grid = c("G1", "G2"), hour = 0:23)[, ACI_mean := hour]
  figs <- list(pam_fig_effort, pam_fig_funnel, pam_fig_species, pam_fig_presence, pam_fig_richness, pam_fig_accumulation,
               pam_fig_map, pam_fig_activity, pam_fig_weeks, pam_fig_precision, pam_fig_thresholds, pam_fig_calibration,
               pam_fig_occupancy, pam_fig_soundscape)
  drawn <- 0L
  for (f in figs) {
    p <- f(d)
    if (!is.null(p)) { expect_no_error(suppressWarnings(ggplot2::ggplotGrob(p))); drawn <- drawn + 1L }
    expect_null(f(list()))
  }
  expect_gte(drawn, 9L)
  many <- data.table::CJ(grid = paste0("G", 1:6), hour = 0:23)[, ACI_mean := hour]
  expect_no_error(ggplot2::ggplotGrob(pam_fig_soundscape(list(soundscape = many))))
})

test_that("the calibration figure follows the saved curve", {
  sp <- data.table::data.table(scientific_name = "A a", common_name = "One", events = 5L)
  cal <- data.table::data.table(scientific_name = c("A a", "ALL"), n_judged = 40L, intercept = 0.5, slope = 1.5,
                                score_min = 0.2, score_max = 0.9, status = "ok")
  p <- pam_fig_calibration(list(calibration = cal, species_summary = sp))
  x <- p$data
  expect_true(all(x$x >= 0.2 & x$x <= 0.9))
  expect_equal(x$y, stats::plogis(0.5 + 1.5 * stats::qlogis(x$x)))
  expect_equal(levels(x$name), "One (n = 40)")
})

test_that("a clip judged incorrect is never shown", {
  r <- report_validated()
  d <- suppressMessages(pam_report_data(r$cfg, "run01"))
  d$reviewed <- data.table::copy(d$detections)[, .(rel, scientific_name, start_time)][
    , verdict := ifelse(scientific_name == "Gracula indica", "incorrect", "correct")]
  k <- pam_report_clips(r$cfg, d)
  names <- vapply(k, `[[`, "", "scientific_name")
  expect_setequal(names, c("Psittacula columboides", "Ocyceros griseus"))
  expect_true(all(vapply(k, `[[`, NA, "checked")))
  expect_true(all(startsWith(vapply(k, `[[`, "", "image"), "data:image/png;base64,")))
})

test_that("tables escape text and keep sort keys", {
  out <- paste(utils::capture.output(pam_rep_table(data.frame(a = c("<b>", "z"), n = c(1200, NA)), c("A", "N"))), collapse = "")
  expect_match(out, "&lt;b&gt;", fixed = TRUE)
  expect_match(out, "data-k=\"1200\">1,200<", fixed = TRUE)
  expect_match(out, "data-k=\"\"></td>", fixed = TRUE)
  expect_equal(pam_rep_bold("**x** & y"), "<b>x</b> &amp; y")
})

test_that("sunrise and sunset agree with published times", {
  # Greenwich, 21 June 2026: 04:43 and 21:21 British Summer Time
  expect_equal(pam_sun_times(51.48, 0, as.Date("2026-06-21"), "Europe/London"), c(4 + 43 / 60, 21 + 21 / 60), tolerance = 0.005)
  expect_null(pam_sun_times(80, 20, as.Date("2026-06-21"), "UTC"))
  expect_null(pam_sun_times(NaN, 0, as.Date("2026-06-21"), "UTC"))
})

test_that("the full report renders with validation and the chosen sections", {
  skip_on_cran()
  skip_if_not_installed("rmarkdown")
  skip_if_not(rmarkdown::pandoc_available(), "pandoc is not available")
  r <- report_validated()
  read <- function(f) gsub("\\s+", " ", paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = " "))
  html <- read(suppressWarnings(suppressMessages(pam_report(r$cfg, formats = "html"))))
  expect_match(html, "id=\"reliability\"", fixed = TRUE)
  expect_match(html, "Correct detections per species", fixed = TRUE)
  small <- read(suppressWarnings(suppressMessages(pam_report(r$cfg, formats = "html", force = TRUE, clips = FALSE,
                                                             sections = c("species", "methods")))))
  expect_match(small, "id=\"species\"", fixed = TRUE)
  expect_false(grepl("id=\"reliability\"|<figure class=\"pf\"", small))
})

# precision tables as pamline 1.3.1 wrote them: no interval, no number of judged clips
old_precision_tables <- function(cfg) {
  dir <- file.path(cfg$paths$detections, "run01", "validation")
  f <- file.path(dir, "precision_by_threshold.csv")
  new <- data.table::fread(f)
  data.table::fwrite(new[, .(scientific_name, min_confidence, n_events, coverage, precision_est)], f)
  unlink(file.path(dir, "still_to_review.csv"))
  new
}

test_that("precision tables of earlier versions are read with the clips counted from the bands", {
  r <- report_validated()
  new <- old_precision_tables(r$cfg)
  d <- suppressMessages(pam_report_data(r$cfg, "run01"))
  low <- function(x) x[min_confidence == min(min_confidence)][order(scientific_name), .(scientific_name, n_judged)]
  expect_equal(low(d$by_threshold), low(new), ignore_attr = TRUE)
  expect_true(all(is.na(d$by_threshold$ci_low)))
  expect_match(d$findings, "of the detections with a score of", all = FALSE)
  expect_false(any(grepl("NA|interval", d$findings)))

  unlink(file.path(r$cfg$paths$detections, "run01", "validation", "precision_by_cell.csv"))
  d <- suppressMessages(pam_report_data(r$cfg, "run01"))
  expect_true(all(is.na(d$species_summary$n_judged)))      # unknown, not zero
  expect_null(pam_rep_by_threshold(NULL))
})

test_that("the HTML report is written with precision tables of earlier versions", {
  skip_on_cran()
  skip_if_not_installed("rmarkdown")
  skip_if_not(rmarkdown::pandoc_available(), "pandoc is not available")
  r <- report_validated()
  old_precision_tables(r$cfg)
  make <- function() {
    f <- suppressWarnings(suppressMessages(pam_report(r$cfg, formats = "html", force = TRUE, clips = FALSE)))
    expect_length(f, 1L)
    gsub("\\s+", " ", paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = " "))
  }
  html <- make()
  expect_true(grepl("estimated correct \\([0-9]+ clips judged\\)", html))
  expect_true(grepl("Compute the precision again", html, fixed = TRUE))
  unlink(file.path(r$cfg$paths$detections, "run01", "validation", "precision_by_cell.csv"))
  html <- make()
  expect_true(grepl("estimated correct<", html, fixed = TRUE))
  expect_false(grepl("NA clips|not reviewed", html))
})

test_that("the workbook has a cover, one row per species and the methods", {
  skip_if_not_installed("openxlsx")
  r <- report_validated()
  d <- suppressMessages(pam_report_data(r$cfg, "run01"))
  path <- withr::local_tempfile(fileext = ".xlsx")
  pam_report_excel(d, path)
  sheets <- openxlsx::getSheetNames(path)
  expect_equal(sheets[1L], "Cover")
  expect_true(all(c("Key_Findings", "Methods", "Data_Quality", "Cleaning_Funnel", "Species_Summary", "Still_To_Review") %in% sheets))
  expect_equal(nrow(openxlsx::read.xlsx(path, "Species_Summary")), nrow(d$species_summary))
  expect_false(any(grepl("**", openxlsx::read.xlsx(path, "Key_Findings")$finding, fixed = TRUE)))
})

test_that("the report names BirdNET 2.4 when its stock files are used as a custom model", {
  cfg <- list(paths = list(detections = tempfile()), processing = list(), validation = list(),
              birdnet = list(model = "custom", classifier_name = "audio-model",
                             model_dir = "C:/models/birdnet-v2.4"))
  model <- function(cfg) pam_report_methods(cfg, "run01")[item == "Model", value]
  expect_equal(model(cfg), "BirdNET 2.4")
  cfg$birdnet$model_dir <- "C:/models/ghats"
  expect_equal(model(cfg), "custom classifier audio-model")
})
