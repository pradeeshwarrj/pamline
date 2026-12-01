# Helpers ---------------------------------------------------------------------
dep_project <- function(sheet = NULL, grids = c("G0059", "G0110"), config_extra = NULL) {
  ex <- pam_example_project()
  if (!is.null(sheet)) writeLines(sheet, ex$deployments)
  if (!is.null(config_extra)) {
    cat(config_extra, file = ex$config, append = TRUE, sep = "\n")
    ex$cfg <- pam_config_read(ex$config)
  }
  ex
}

hdr <- "deployment_id,recorder,grid,habitat,deployer,latitude,longitude,deploy_date,deploy_time,retrieve_date,retrieve_time"
row1 <- "1,SW010,G0059,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00"
row2 <- "2,SW012,G0110,Tea plantation,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00"

checks <- function(rep, level = NULL) {
  x <- rep$issues
  if (!is.null(level)) x <- x[x$severity %in% level, ]
  x$check
}

# Clean sheet -------------------------------------------------------------------
test_that("the example sheet passes with nothing to change", {
  ex <- dep_project()
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_s3_class(rep, "pam_deployment_report")
  expect_true(rep$ok)
  expect_equal(nrow(rep$issues), 0L)
  expect_output(print(rep), "nothing to change")
})

test_that("a missing sheet is an error, and strict aborts", {
  ex <- dep_project()
  unlink(ex$deployments)
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_false(rep$ok)
  expect_equal(checks(rep), "sheet_missing")
  expect_error(pam_check_deployment_sheet(ex$cfg, strict = TRUE), "not found")
})

# Headers -----------------------------------------------------------------------
test_that("misordered headers are an error with a suggested columns line", {
  ex <- dep_project(c(
    "deployment_id,grid,recorder,habitat,deployer,latitude,longitude,deploy_date,deploy_time,retrieve_date,retrieve_time",
    "1,G0059,SW010,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_false(rep$ok)
  expect_true("header_order" %in% checks(rep, "ERROR"))
  expect_equal(rep$suggested_columns[2:3], c("grid", "recorder"))
})

test_that("missing and extra columns are reported; aliases are recognised", {
  ex <- dep_project(c(
    "deployment_id,recorder,Grid No.,habitat,deployer,Lat,longitude,deploy_date,deploy_time,retrieve_date,retrieve_time,elevation",
    "1,SW010,G0059,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00,900"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true(rep$ok)
  expect_true("header_extra" %in% checks(rep, "INFO"))
  expect_equal(sum(checks(rep, "WARN") == "header_alias"), 0L)   # same positions: names are not used

  ex2 <- dep_project(c(
    "deployment_id,recorder,habitat,deployer,latitude,longitude,deploy_date,deploy_time,retrieve_date,retrieve_time",
    "1,SW010,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00"))
  rep2 <- pam_check_deployment_sheet(ex2$cfg)
  expect_false(rep2$ok)
  expect_true(all(c("header_missing", "header_count") %in% checks(rep2, "ERROR")))
})

test_that("alias headers in the wrong place are flagged as renames and order errors", {
  ex <- dep_project(c(
    "deployment_id,recorder,habitat,Grid No.,deployer,Lat,longitude,deploy_date,deploy_time,retrieve_date,retrieve_time",
    "1,SW010,Rainforest,G0059,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true(all(c("header_alias", "header_order") %in% checks(rep)))
})

test_that("a header row mistaken for data (or the reverse) is warned about", {
  ex <- dep_project(config_extra = c("deployments:", "  has_header: false"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true("has_header" %in% checks(rep, "WARN"))
})

# Grids -------------------------------------------------------------------------
test_that("grids are read as written, whatever the convention", {
  ex <- dep_project(c(hdr,
    "1,SW010,TAMIN001,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00",
    "2,SW012,SITE-A12,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00"))
  dep <- pam_read_deployments(ex$cfg)
  expect_equal(dep$grid, c("TAMIN001", "SITE-A12"))
})

test_that("legacy grid_prefix pads bare numbers and leaves other grids alone", {
  expect_equal(pam_normalise_grid(c("59", " 110 ", "G0001", "TAMIN001", NA), "G"),
               c("G0059", "G0110", "G0001", "TAMIN001", NA))
  expect_equal(pam_normalise_grid(c("59", " G0001 "), NULL), c("59", "G0001"))
  ex <- dep_project(c(hdr,
    "1,SW010,59,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00",
    "2,SW012,110,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00"),
    config_extra = c("deployments:", "  grid_prefix: \"G\""))
  expect_equal(pam_read_deployments(ex$cfg)$grid, c("G0059", "G0110"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true("grid_legacy_prefix" %in% checks(rep, "INFO"))
  expect_true(rep$ok)
})

test_that("a grid the filename pattern cannot match is an error with a working suggestion", {
  ex <- dep_project(c(hdr,
    "1,SW010,TAMIN001,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00"))
  # standardized files named after the new convention
  for (g in "TAMIN001") {
    dir.create(file.path(ex$audio_dir, g), showWarnings = FALSE)
    file.copy(ex$files[1], file.path(ex$audio_dir, g, sprintf("%s_20260405_183000.wav", g)))
  }
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_false(rep$ok)
  expect_true(all(c("grid_vs_pattern", "audio_names_vs_pattern") %in% checks(rep, "ERROR")))
  expect_false(is.null(rep$suggested_pattern))
  # the suggestion matches the file name and the grid
  expect_true(grepl(rep$suggested_pattern, "TAMIN001_20260405_183000.wav", perl = TRUE))
  # and using it clears the grid errors
  cfg2 <- ex$cfg
  cfg2$filenames$pattern <- rep$suggested_pattern
  rep2 <- pam_check_deployment_sheet(cfg2)
  expect_false(any(c("grid_vs_pattern", "audio_names_vs_pattern") %in% checks(rep2)))
})

test_that("a suggested pattern is also built when there is no audio yet", {
  ex <- dep_project(c(hdr,
    "1,SW010,SITE-A12,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00"))
  unlink(ex$audio_dir, recursive = TRUE)
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true("grid_vs_pattern" %in% checks(rep, "ERROR"))
  expect_true(grepl(rep$suggested_pattern, "SITE-A12_20260405_183000.wav", perl = TRUE))
})

test_that("bare numbers in the sheet against prefixed file names are flagged", {
  ex <- dep_project(c(hdr,
    "1,SW010,59,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00",
    "2,SW012,110,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00"),
    config_extra = c("deployments:", "  grid_prefix: null"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true("grid_numeric_vs_prefixed" %in% checks(rep, "ERROR"))
  expect_true("grid_vs_pattern" %in% checks(rep, "ERROR"))
})

test_that("with the default grid_prefix, bare numbers are padded and only noted", {
  ex <- dep_project(c(hdr,
    "1,SW010,59,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00",
    "2,SW012,110,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00"))
  expect_equal(ex$cfg$deployments$grid_prefix, "G")
  expect_equal(pam_read_deployments(ex$cfg)$grid, c("G0059", "G0110"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true(rep$ok)
  expect_equal(checks(rep), "grid_legacy_prefix")
})

test_that("case variants, mixed conventions, illegal characters and underscores are flagged", {
  ex <- dep_project(c(hdr,
    "1,SW010,G0059,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00",
    "2,SW012,g0059,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00",
    "3,SW013,TAM/1,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00",
    "4,SW014,A_1,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true(all(c("grid_case_variants", "grid_mixed_conventions", "grid_underscore") %in% checks(rep, "WARN")))
  expect_true("grid_bad_characters" %in% checks(rep, "ERROR"))
})

test_that("a grid with audio but no deployment, and the reverse, is reported", {
  ex <- dep_project(c(hdr,
    "1,SW010,G0059,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00",
    "2,SW012,G0999,Tea,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true(all(c("grid_audio_without_deployment", "grid_deployment_without_audio") %in% checks(rep, "WARN")))
})

# Dates, times, values ---------------------------------------------------------------
test_that("an unambiguous different date format is detected; an ambiguous one is not guessed", {
  ex <- dep_project(c(hdr,
    "1,SW010,G0059,Rainforest,Asha,10.32,76.95,2026-04-05,18:00,2026-04-08,16:00",
    "2,SW012,G0110,Tea,Ravi,10.35,76.98,2026-04-01,06:00,2026-04-10,18:00"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true("date_format" %in% checks(rep, "WARN"))

  ex2 <- dep_project(c(hdr,
    "1,SW010,G0059,Rainforest,Asha,10.32,76.95,04/05/2026,18:00,05/05/2026,16:00"),
    config_extra = c("deployments:", "  date_format: \"%Y-%m-%d\""))
  rep2 <- pam_check_deployment_sheet(ex2$cfg)
  expect_true("date_ambiguous" %in% checks(rep2, "WARN"))
})

test_that("dates that fit no format and bad times are errors", {
  ex <- dep_project(c(hdr,
    "1,SW010,G0059,Rainforest,Asha,10.32,76.95,5th April,25:99,08-04-2026,16:00"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true(all(c("date_unparseable", "time_format") %in% checks(rep, "ERROR")))
})

test_that("coordinates, duplicate ids and overlapping deployments are reported", {
  ex <- dep_project(c(hdr,
    "1,SW010,G0059,Rainforest,Asha,95.3,76.95,05-04-2026,18:00,08-04-2026,16:00",
    "1,SW012,G0059,Tea,Ravi,abc,76.98,06-04-2026,06:00,10-04-2026,18:00"))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true(all(c("deployment_id_duplicate", "coordinates_not_numeric") %in% checks(rep, "ERROR")))
  expect_true("coordinates_swapped" %in% checks(rep, "WARN") ||
                "coordinates_out_of_range" %in% checks(rep, "ERROR"))
  expect_true("deployment_window" %in% checks(rep, "ERROR"))
})

test_that("blank recovery times and blank rows are noted", {
  ex <- dep_project(c(hdr,
    "1,SW010,G0059,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,",
    ",,,,,,,,,,",
    row2))
  rep <- pam_check_deployment_sheet(ex$cfg)
  expect_true("recovery_time_blank" %in% checks(rep, "WARN"))
  expect_true("blank_rows" %in% checks(rep, "INFO"))
})

# fix = TRUE --------------------------------------------------------------------------
test_that("fix writes a corrected copy that reads cleanly, and never touches the original", {
  ex <- dep_project(c(
    "deploy_date,deployment_id,recorder,grid,habitat,deployer,latitude,longitude,deploy_time,retrieve_date,retrieve_time,elevation",
    "2026-04-05,1,SW010,G0059,Rainforest,Asha,10.32,76.95,18:00:30,2026-04-08,16.00,900",
    ",,,,,,,,,,,",
    "2026-04-01,2,SW012,G0110,Tea,Ravi,10.35,76.98,06:00,2026-04-10,18:00,950"))
  before <- readLines(ex$deployments)
  rep <- pam_check_deployment_sheet(ex$cfg, fix = TRUE)
  expect_equal(readLines(ex$deployments), before)
  expect_true(file.exists(rep$fixed$file))
  expect_true(file.exists(rep$fixed$changes))
  fixed <- data.table::fread(rep$fixed$file, colClasses = "character")
  expect_equal(names(fixed)[1:11], ex$cfg$deployments$columns |> unlist())
  expect_equal(names(fixed)[12], "elevation")
  expect_equal(nrow(fixed), 2L)
  expect_equal(fixed$deploy_date, c("05-04-2026", "01-04-2026"))
  expect_equal(fixed$deploy_time[1], "18:00")
  expect_equal(fixed$retrieve_time[1], "16:00")
  expect_equal(fixed$grid, c("G0059", "G0110"))

  cfg2 <- ex$cfg
  cfg2$paths$deployment_sheet <- rep$fixed$file
  rep2 <- pam_check_deployment_sheet(cfg2)
  expect_true(rep2$ok)
  dep <- pam_read_deployments(cfg2)
  expect_equal(nrow(pam_check_deployments(dep)), 0L)
  expect_false(anyNA(dep$deploy_start))
})

test_that("fix does not rewrite grids or guess ambiguous dates", {
  ex <- dep_project(c(hdr,
    "1,SW010,59,Rainforest,Asha,10.32,76.95,04/05/2026,18:00,05/05/2026,16:00"),
    config_extra = c("deployments:", "  date_format: \"%Y-%m-%d\""))
  rep <- pam_check_deployment_sheet(ex$cfg, fix = TRUE, out = file.path(tempdir(), "fixed_ambiguous.csv"))
  fixed <- data.table::fread(rep$fixed$file, colClasses = "character")
  expect_equal(fixed$grid, "59")
  expect_equal(fixed$deploy_date, "04-05-2026")   # separators only; day/month left alone
})

# Integration -------------------------------------------------------------------------
test_that("pam_scan_audio writes the checkpoint and strict_check stops on errors", {
  ex <- dep_project()
  res <- suppressMessages(pam_scan_audio(ex$cfg))
  expect_true(file.exists(file.path(ex$cfg$paths$outputs, "deployment_check.csv")))
  expect_equal(nrow(res$deployments), 2L)

  bad <- dep_project(c(hdr,
    "1,SW010,TAMIN001,Rainforest,Asha,10.32,76.95,05-04-2026,18:00,08-04-2026,16:00"),
    config_extra = c("deployments:", "  strict_check: true"))
  expect_error(suppressMessages(pam_scan_audio(bad$cfg)), "strict_check")
})

test_that("the grid sub-pattern is found even with nested groups and classes", {
  expect_equal(pam_dep_grid_subpattern("^(?<grid>G\\d{4})_(?<date>\\d{8})$"), "G\\d{4}")
  expect_equal(pam_dep_grid_subpattern("^(?<grid>(A|B)[)]\\d+)_x"), "(A|B)[)]\\d+")
  expect_true(is.na(pam_dep_grid_subpattern("^(?<site>x)")))
  expect_equal(pam_dep_grid_regex(c("TAMIN001", "TAMIN012")), "[A-Za-z]{5}\\d{3}")
  expect_equal(pam_dep_grid_regex(c("G59", "G110")), "[A-Za-z]\\d{2,3}")
  expect_equal(pam_dep_grid_regex(c("G59", "SITE-A12")), "[A-Za-z0-9-]+")
})
