test_that("months become the four weeks of each month; weeks are checked", {
  expect_null(pamline:::pam_species_weeks())
  expect_equal(pamline:::pam_species_weeks(months = 1), 1:4)
  expect_equal(pamline:::pam_species_weeks(months = c(12, 3)), c(9:12, 45:48))
  expect_equal(pamline:::pam_species_weeks(weeks = c(5, 1, 5)), c(1L, 5L))
  expect_error(pamline:::pam_species_weeks(months = 13), "1 to 12")
  expect_error(pamline:::pam_species_weeks(weeks = 49), "1 to 48")
  expect_error(pamline:::pam_species_weeks(weeks = 1.5), "whole numbers")
  expect_error(pamline:::pam_species_weeks(months = 1, weeks = 1), "not both")
})

test_that("places are rounded, repeated places are used once, bad ones are counted and left out", {
  p <- pamline:::pam_species_points(c(10.401, 10.404, 7, NA, 95), c(77.0, 77.004, 93.8, 5, 10))
  expect_equal(nrow(p), 2L)
  expect_equal(p$latitude, c(10.4, 7))
  expect_equal(p$longitude, c(77, 93.8))
  expect_equal(attr(p, "dropped"), 2L)
  expect_equal(attr(pamline:::pam_species_points(1, 2), "dropped"), 0L)
  expect_error(pamline:::pam_species_points(1:2, 1), "same length")
  expect_equal(nrow(pamline:::pam_species_points(NA_real_, NA_real_)), 0L)
})

test_that("labels split into scientific and common names", {
  x <- pamline:::pam_species_split_label(c("Gracula religiosa_Common Hill Myna", "Engine_Engine", "Plain"))
  expect_equal(x$scientific_name, c("Gracula religiosa", "Engine", "Plain"))
  expect_equal(x$common_name, c("Common Hill Myna", "Engine", NA))
})

test_that("the script's table is read and sorted by probability", {
  f <- withr::local_tempfile(fileext = ".csv")
  writeLines(c("species,probability,n_points",
               "Myophonus horsfieldii_Malabar Whistling-Thrush,0.2,1", "Psittacula columboides_Malabar Parakeet,0.9,2", "Culicicapa ceylonensis_Gray-headed Canary-flycatcher,0.2,1"), f)
  r <- pamline:::pam_species_parse(f)
  expect_equal(r$scientific_name, c("Psittacula columboides", "Culicicapa ceylonensis", "Myophonus horsfieldii"))
  expect_equal(r$common_name[1], "Malabar Parakeet")
  expect_equal(r$n_points, c(2L, 1L, 1L))
  writeLines(c("a,b", "1,2"), f)
  expect_error(pamline:::pam_species_parse(f), "no `species`")
})

test_that("a species list file can be a CSV or a text file with comments and quotes", {
  f <- withr::local_tempfile(fileext = ".csv")
  writeLines(c("scientific_name,common_name,probability", "Myophonus horsfieldii,Malabar Whistling-Thrush,0.5", "\"Psittacula columboides\",Malabar Parakeet,0.4", "Myophonus horsfieldii,Malabar Whistling-Thrush,0.5"), f)
  expect_equal(pamline:::pam_read_species_list_file(f), c("Myophonus horsfieldii", "Psittacula columboides"))
  g <- withr::local_tempfile(fileext = ".txt")
  writeLines(c(paste0(intToUtf8(0xFEFF), "# species for my study area"), "", "Myophonus horsfieldii", "  \"Psittacula columboides\"  ", "Ocyceros griseus_Malabar Gray Hornbill"), g, useBytes = FALSE)
  expect_equal(pamline:::pam_read_species_list_file(g), c("Myophonus horsfieldii", "Psittacula columboides", "Ocyceros griseus_Malabar Gray Hornbill"))
  # one column only, names with spaces (the separator must not be guessed from the spaces)
  one <- withr::local_tempfile(fileext = ".csv")
  data.table::fwrite(data.table::data.table(scientific_name = c("Psittacula columboides", "Gracula indica")), one)
  expect_no_warning(got <- pamline:::pam_read_species_list_file(one))
  expect_equal(got, c("Psittacula columboides", "Gracula indica"))
  h <- withr::local_tempfile(fileext = ".txt")
  writeLines(c("# nothing", ""), h)
  expect_error(pamline:::pam_read_species_list_file(h), "no species")
})

make_det_sl <- function() {
  t0 <- as.POSIXct("2026-04-05 06:00:00", tz = "Asia/Kolkata")
  det <- data.table::data.table(
    rel = "G_1/a.wav", filename = "a.wav", grid = "G0001",
    scientific_name = c("Myophonus horsfieldii", "Psittacula columboides", "Ocyceros griseus", "Dendrocitta leucogastra"),
    common_name = c("Malabar Whistling-Thrush", "Malabar Parakeet", "Malabar Gray Hornbill", "White-bellied Treepie"),
    species = c("Myophonus horsfieldii_Malabar Whistling-Thrush", "Psittacula columboides_Malabar Parakeet", "Ocyceros griseus_Malabar Gray Hornbill", "Dendrocitta leucogastra_White-bellied Treepie"),
    confidence = 0.9, start_time = c(0, 10, 20, 30), end_time = c(3, 13, 23, 33),
    file_duration_s = 3600, recording_start = t0, in_deployment = TRUE)
  det[, detection_datetime := recording_start + start_time]
  det[]
}
pc_sl <- list(min_confidence = 0.5, species_whitelist = list(), species_blacklist = list(),
              date_range = list(), drop_outside_deployment = TRUE, max_overrun_s = 3, merge_gap_s = 0)

test_that("a species list keeps only its species and the rest are removed with the reason", {
  res <- pam_clean_detections(make_det_sl(), pc_sl, species_list = c("myophonus horsfieldii", "Ocyceros griseus_Malabar Gray Hornbill"))
  expect_setequal(res$clean$scientific_name, c("Myophonus horsfieldii", "Ocyceros griseus"))
  expect_setequal(res$removed$scientific_name, c("Psittacula columboides", "Dendrocitta leucogastra"))
  expect_true(all(res$removed$reason == "species not on whitelist"))
})

test_that("the species list and the whitelist add up; common names match too", {
  pc2 <- pc_sl; pc2$species_whitelist <- list("Psittacula columboides")
  res <- pam_clean_detections(make_det_sl(), pc2, species_list = c("Myophonus horsfieldii", "White-bellied Treepie"))
  expect_setequal(res$clean$scientific_name, c("Myophonus horsfieldii", "Psittacula columboides", "Dendrocitta leucogastra"))
  # no list and no whitelist: nothing is removed for the species
  res0 <- pam_clean_detections(make_det_sl(), pc_sl)
  expect_equal(nrow(res0$clean), 4L)
})

test_that("Process reads the species list file from the config and stops when it is missing", {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE))
  suppressMessages(pam_scan_audio(ex$cfg))
  all <- suppressMessages(pam_process_detections(ex$cfg))
  skip_if(length(unique(all$clean$scientific_name)) < 1L, "the example has no cleaned events")
  keep <- unique(all$clean$scientific_name)[1L]

  cfg <- ex$cfg
  f <- file.path(cfg$paths$metadata, "species_list.csv")
  dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  data.table::fwrite(data.table::data.table(scientific_name = keep, probability = 0.5), f)
  cfg$processing$species_list_file <- "metadata/species_list.csv"       # relative to the project root
  res <- suppressMessages(pam_process_detections(cfg))
  expect_equal(unique(res$clean$scientific_name), keep)
  if (length(unique(all$clean$scientific_name)) > 1L) {
    expect_true("species not on whitelist" %in% res$removed$reason)
  }

  cfg$processing$species_list_file <- "metadata/nope.csv"
  expect_error(suppressMessages(pam_process_detections(cfg)), "File not found")
  writeLines("# empty", f)
  cfg$processing$species_list_file <- "metadata/species_list.csv"
  expect_error(suppressMessages(pam_process_detections(cfg)), "no species")
})

# pam_species_list(): the Python call is replaced by a stand-in

fake_species_env <- function(env = parent.frame()) {
  d <- withr::local_tempdir(.local_envir = env)
  py <- pam_birdnet_python_path(file.path(d, "env"))
  dir.create(dirname(py), recursive = TRUE); file.create(py)
  models <- file.path(d, "models")
  dir.create(file.path(models, "geo-models", "v2.4", "tf"), recursive = TRUE)
  file.create(file.path(models, "geo-models", "v2.4", "tf", "model-fp32.tflite"))
  list(dir = d, env = file.path(d, "env"), models = models)
}

fake_script_run <- function(seen) {
  function(bin, args, log_file, live = FALSE) {
    seen$args <- args
    arg <- function(flag) args[which(args == flag) + 1L]
    seen$points <- data.table::fread(arg("--points-file"))
    writeLines(c("species,probability,n_points",
                 "Myophonus horsfieldii_Malabar Whistling-Thrush,0.8,2", "Psittacula columboides_Malabar Parakeet,0.1,1"), arg("--out"))
    writeLines("PAMSPECIES points=2 weeks=year species=2 seconds=1.0", log_file)
    0L
  }
}

test_that("pam_species_list runs the script for typed places and returns the table", {
  e <- fake_species_env()
  seen <- new.env()
  local_mocked_bindings(pam_run_command = fake_script_run(seen))
  res <- suppressMessages(pam_species_list(latitude = c(10.4, 7), longitude = c(77, 93.8),
                                           months = 3:4, threshold = 0.05,
                                           model_dir = e$models, python_env = e$env))
  expect_equal(res$scientific_name, c("Myophonus horsfieldii", "Psittacula columboides"))
  expect_equal(attr(res, "weeks"), c(9:16))
  expect_equal(attr(res, "threshold"), 0.05)
  expect_equal(nrow(seen$points), 2L)
  expect_equal(seen$args[which(seen$args == "--weeks") + 1L], "9,10,11,12,13,14,15,16")
  expect_equal(seen$args[which(seen$args == "--threshold") + 1L], "0.05")
  expect_equal(seen$args[which(seen$args == "--app-data") + 1L], e$models)
})

test_that("pam_species_list takes the places from the deployment sheet and writes the files", {
  e <- fake_species_env()
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE))
  seen <- new.env()
  local_mocked_bindings(pam_run_command = fake_script_run(seen))
  res <- suppressMessages(pam_species_list(ex$cfg, write = TRUE, model_dir = e$models, python_env = e$env))
  dep <- pam_read_deployments(ex$cfg)
  expect_equal(nrow(seen$points), nrow(unique(round(dep[, .(latitude, longitude)], 2))))
  expect_true(file.exists(file.path(ex$cfg$paths$metadata, "species_list.csv")))
  meta <- jsonlite::read_json(file.path(ex$cfg$paths$metadata, "species_list.json"))
  expect_equal(meta$weeks, "year")
  expect_equal(meta$n_species, 2L)
  # the file works as a species list for Process
  expect_equal(pamline:::pam_read_species_list_file(file.path(ex$cfg$paths$metadata, "species_list.csv")),
               c("Myophonus horsfieldii", "Psittacula columboides"))
})

test_that("pam_species_list checks its arguments and the environment before running anything", {
  local_mocked_bindings(pam_run_command = function(...) stop("must not be called"))
  e <- fake_species_env()
  expect_error(pam_species_list(), "latitude")
  expect_error(pam_species_list(latitude = 10), "both")
  expect_error(pam_species_list(latitude = 10, longitude = 77, threshold = 2), "from 0 to 1")
  expect_error(pam_species_list(latitude = 10, longitude = 77, write = TRUE), "needs `cfg`")
  expect_error(pam_species_list(latitude = 95, longitude = 77, python_env = e$env, model_dir = e$models),
               "no usable places")
  expect_error(pam_species_list(latitude = 10, longitude = 77, python_env = file.path(e$dir, "none"),
                                model_dir = e$models), "Python environment was not found")
})

test_that("a failing script is reported with its error line", {
  e <- fake_species_env()
  local_mocked_bindings(pam_run_command = function(bin, args, log_file, live = FALSE) {
    writeLines(c("noise", "error: ValueError: line 2: latitude 95.0 is out of range"), log_file); 2L })
  expect_error(pam_species_list(latitude = 10, longitude = 77, python_env = e$env, model_dir = e$models),
               "out of range")
})
