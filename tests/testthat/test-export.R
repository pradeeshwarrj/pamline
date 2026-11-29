# pamDP and Darwin Core export.

# an example project with Stages 1 and 4 done
export_project <- function() {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE), envir = parent.frame())
  suppressMessages(pam_scan_audio(ex$cfg))
  ex$proc <- suppressMessages(pam_process_detections(ex$cfg))
  ex
}

# review verdicts for chosen events (by `sample_id`), as the review app would write them
write_verdicts <- function(ex, new, verdicts) {
  val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
  res <- data.frame(sample_id = new$sample_id, verdict = verdicts, true_species = NA_character_,
                    note = "", reviewer = "Asha", reviewed_at = "2026-11-29 11:00:00",
                    stringsAsFactors = FALSE)
  utils::write.csv(res, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
}

spec_names <- function(tn) vapply(pamline:::pam_pamdp_spec()[[tn]], function(f) f$name, "")

test_that("pam_iso8601 writes the UTC offset with a colon and keeps NA", {
  # 18:30 UTC is midnight in India (UTC+05:30)
  x <- as.POSIXct(c("2026-04-05 18:30:00", NA), tz = "UTC")
  expect_equal(pamline:::pam_iso8601(x, "Asia/Kolkata"), c("2026-04-06T00:00:00+05:30", NA))
  expect_equal(pamline:::pam_iso8601(as.POSIXct("2026-04-05 18:30:00", tz = "Asia/Kolkata"), "Asia/Kolkata"),
               "2026-04-05T18:30:00+05:30")
  expect_equal(pamline:::pam_iso8601(as.POSIXct("2026-04-05 18:30:00", tz = "America/Bogota"), "America/Bogota"),
               "2026-04-05T18:30:00-05:00")
  expect_equal(pamline:::pam_iso8601(as.POSIXct("2026-04-05 00:00:00", tz = "UTC"), "UTC"),
               "2026-04-05T00:00:00+00:00")
  expect_true(is.na(pamline:::pam_iso8601(as.POSIXct(NA), "UTC")))
})

test_that("pam_export_pamdp writes the three tables and datapackage.json in specification order", {
  ex <- export_project()
  out_dir <- file.path(ex$root, "pamdp")
  out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = out_dir))
  expect_true(all(file.exists(unlist(out$files))))
  expect_equal(basename(unlist(out$files)), c("deployments.csv", "media.csv", "observations.csv", "datapackage.json"))
  for (tn in c("deployments", "media", "observations")) {
    expect_equal(names(data.table::fread(out$files[[tn]], nrows = 0)), spec_names(tn))
  }
  dep <- data.table::fread(out$files$deployments, colClasses = "character")
  med <- data.table::fread(out$files$media, colClasses = "character")
  obs <- data.table::fread(out$files$observations, colClasses = "character")
  expect_equal(nrow(dep), 2L)
  expect_equal(nrow(med), 6L)
  expect_equal(nrow(obs), nrow(ex$proc$clean))          # no review results yet: all machine
  expect_equal(out$rows[["observations"]], nrow(obs))
  expect_false(anyDuplicated(dep$deploymentID) > 0)
  expect_false(anyDuplicated(med$mediaID) > 0)
  expect_false(anyDuplicated(obs$observationID) > 0)
  expect_true(all(med$deploymentID %in% dep$deploymentID))
  expect_true(all(obs$mediaID %in% med$mediaID))
  expect_true(all(obs$classificationMethod == "machine"))
  expect_true(all(obs$observationLevel == "interval" & obs$observationType == "animal"))
  # times carry the project's UTC offset
  expect_equal(dep$deploymentStart[dep$deploymentID == "1"], "2026-04-05T18:00:00+05:30")
  expect_equal(med$timestamp[1], "2026-04-05T18:30:00+05:30")
  expect_equal(med$fileMediatype[1], "audio/wav")
  expect_equal(med$filePath[1], "G0059/G0059_20260405_183000.wav")
  expect_true(all(med$filePublic == "" | is.na(med$filePublic)))
  expect_equal(dep$locationID[dep$deploymentID == "1"], "G0059")
  expect_equal(dep$deploymentGroups[dep$deploymentID == "1"], "grid:G0059")
})

test_that("review verdicts become human classifications and incorrect events are dropped", {
  ex <- export_project()
  new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 100))
  hi <- new[confidence >= 0.6]
  hi <- hi[!duplicated(paste(rel, scientific_name))][1:3]
  expect_equal(nrow(hi), 3L)
  write_verdicts(ex, hi, c("correct", "incorrect", "unsure"))
  out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp")))
  obs <- data.table::fread(out$files$observations, colClasses = "character")
  expect_equal(nrow(obs), nrow(ex$proc$clean) - 1L)
  hu <- obs[classificationMethod == "human"]
  expect_equal(nrow(hu), 1L)
  expect_equal(hu$classifiedBy, "Asha")
  expect_equal(hu$scientificName, hi$scientific_name[1])
  expect_equal(hu$mediaID, basename(hi$rel[1]))
  expect_match(hu$classificationTimestamp, "^2026-11-29T[0-9:]{8}[+-][0-9]{2}:[0-9]{2}$")
  # the incorrect event is gone, the unsure one stays as a machine classification
  expect_false(any(obs$scientificName == hi$scientific_name[2] & obs$mediaID == basename(hi$rel[2])))
  unsure <- obs[scientificName == hi$scientific_name[3] & mediaID == basename(hi$rel[3])]
  expect_equal(unsure$classificationMethod, "machine")

  off <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp_off"),
                                           use_validation = FALSE))
  obs_off <- data.table::fread(off$files$observations, colClasses = "character")
  expect_equal(nrow(obs_off), nrow(ex$proc$clean))
  expect_true(all(obs_off$classificationMethod == "machine"))
})

test_that("qc_only, media_url and file_public change the media table", {
  ex <- export_project()
  mp <- file.path(ex$cfg$paths$metadata, "audio_master.csv")
  master <- data.table::fread(mp)
  master[1, qc_pass := FALSE]
  data.table::fwrite(master, mp)
  all_files <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "a")))
  expect_equal(all_files$rows[["media"]], 6L)
  qc <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "b"), qc_only = TRUE))
  expect_equal(qc$rows[["media"]], 5L)
  expect_lt(qc$rows[["observations"]], all_files$rows[["observations"]])

  web <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "c"),
                                           media_url = "https://example.org/audio/", file_public = TRUE))
  med <- data.table::fread(web$files$media, colClasses = "character")
  expect_equal(med$filePath[1], "https://example.org/audio/G0059/G0059_20260405_183000.wav")
  expect_true(all(med$filePublic == "TRUE"))
})

test_that("the export stops with a clear message when a stage is missing or the data is not valid", {
  ex <- pam_example_project()
  withr::defer(unlink(ex$root, recursive = TRUE))
  suppressMessages(pam_scan_audio(ex$cfg))
  expect_error(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "x")), "Stage 4")
  suppressMessages(pam_process_detections(ex$cfg))

  # two files with the same name: mediaID would not be unique
  mp <- file.path(ex$cfg$paths$metadata, "audio_master.csv")
  master <- data.table::fread(mp)
  master[2, file_name := master$file_name[1]]
  data.table::fwrite(master, mp)
  expect_error(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "x")), "share a file name")

  expect_error(pam_export_pamdp(ex$cfg, out_dir = NA_character_), "out_dir")
  expect_error(pam_export_darwincore(ex$cfg, out_dir = ""), "out_dir")
})

test_that("a deployment without an end time is reported", {
  ex <- export_project()
  dep_path <- ex$cfg$paths$deployment_sheet
  lines <- readLines(dep_path)
  lines[3] <- "2,SW012,110,Tea plantation,Ravi,10.35,76.98,01-04-2026,06:00,,"
  writeLines(lines, dep_path)
  # no recovery date: the end time cannot be built
  expect_error(suppressWarnings(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "x"))),
               "deploymentEnd")
})

test_that("pam_check_pamdp finds the problems the specification rules out", {
  ex <- export_project()
  good <- pamline:::pam_pamdp_tables(ex$cfg, "run01")
  expect_length(pamline:::pam_check_pamdp(good), 0L)

  bad <- lapply(good[c("deployments", "media", "observations")], data.table::copy)
  bad$deployments[2, deploymentID := bad$deployments$deploymentID[1]]      # not unique
  bad$deployments[1, latitude := 95]
  bad$media[1, deploymentID := "nope"]
  bad$observations[1, `:=`(classificationMethod = "robot", eventEnd = -1, classificationProbability = 2)]
  msg <- pamline:::pam_check_pamdp(bad)
  expect_true(any(grepl("deploymentID is not unique", msg)))
  expect_true(any(grepl("latitude outside", msg)))
  expect_true(any(grepl("media: deploymentID not found", msg)))
  expect_true(any(grepl("classificationMethod has values outside", msg)))
  expect_true(any(grepl("eventEnd is before eventStart", msg)))
  expect_true(any(grepl("classificationProbability outside", msg)))
  missing_end <- lapply(good[c("deployments", "media", "observations")], data.table::copy)
  missing_end$deployments[1, deploymentEnd := NA_character_]
  expect_true(any(grepl("no deploymentEnd", pamline:::pam_check_pamdp(missing_end))))
})

test_that("datapackage.json describes the CSV files it ships with", {
  ex <- export_project()
  out <- suppressMessages(pam_export_pamdp(
    ex$cfg, out_dir = file.path(ex$root, "pamdp"), title = "Valparai pilot", description = "Test data",
    license = "CC-BY-4.0",
    contributors = data.frame(title = "Asha", role = "author", stringsAsFactors = FALSE)))
  pkg <- jsonlite::fromJSON(out$files$datapackage, simplifyVector = FALSE)
  expect_equal(pkg$name, "valparai-pilot")
  expect_equal(pkg$title, "Valparai pilot")
  expect_equal(pkg$licenses[[1]]$name, "CC-BY-4.0")
  expect_equal(pkg$contributors[[1]]$title, "Asha")
  expect_equal(pkg$x_pamline$run_id, "run01")
  expect_equal(vapply(pkg$resources, function(r) r$name, ""), c("deployments", "media", "observations"))
  for (r in pkg$resources) {
    expect_true(file.exists(file.path(dirname(out$files$datapackage), r$path)))
    json_fields <- vapply(r$schema$fields, function(f) f$name, "")
    expect_equal(json_fields, names(data.table::fread(file.path(dirname(out$files$datapackage), r$path), nrows = 0)))
  }
  obs <- pkg$resources[[3]]$schema
  expect_equal(obs$primaryKey, "observationID")
  expect_equal(vapply(obs$foreignKeys, function(k) k$reference$resource, ""), c("deployments", "media"))
  lvl <- Filter(function(f) f$name == "observationLevel", obs$fields)[[1]]
  expect_equal(unlist(lvl$constraints$enum), c("media", "event", "interval"))
  expect_true(isTRUE(lvl$constraints$required))

  # nothing is assumed when no license or contributors are given
  plain <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "plain")))
  p2 <- jsonlite::fromJSON(plain$files$datapackage, simplifyVector = FALSE)
  expect_null(p2$licenses)
  expect_null(p2$contributors)
})

test_that("export settings can come from the config", {
  ex <- export_project()
  ex$cfg$export <- list(license = "CC0-1.0", file_public = TRUE, media_url = "https://example.org/a", title = "From config")
  out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp")))
  pkg <- jsonlite::fromJSON(out$files$datapackage, simplifyVector = FALSE)
  expect_equal(pkg$licenses[[1]]$name, "CC0-1.0")
  expect_equal(pkg$title, "From config")
  med <- data.table::fread(out$files$media, colClasses = "character")
  expect_true(all(startsWith(med$filePath, "https://example.org/a/")))
})

test_that("pam_export_darwincore writes one occurrence per observation with Darwin Core terms", {
  ex <- export_project()
  new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 100))
  hi <- new[confidence >= 0.6]
  hi <- hi[!duplicated(paste(rel, scientific_name))][1:2]
  write_verdicts(ex, hi, c("correct", "incorrect"))
  pam <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp")))
  dwc <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "dwc")))
  expect_equal(basename(dwc$file), "occurrence.csv")
  occ <- data.table::fread(dwc$file, colClasses = "character")
  expect_equal(nrow(occ), pam$rows[["observations"]])
  expect_equal(dwc$rows, nrow(occ))
  expect_true(all(c("occurrenceID", "basisOfRecord", "scientificName", "eventDate",
                    "decimalLatitude", "decimalLongitude", "geodeticDatum") %in% names(occ)))
  obs <- data.table::fread(pam$files$observations, colClasses = "character")
  expect_equal(occ$occurrenceID, obs$observationID)
  expect_equal(sum(occ$basisOfRecord == "HumanObservation"), 1L)
  expect_equal(occ[basisOfRecord == "HumanObservation", identificationVerificationStatus], "verified by expert")
  expect_true(all(occ[basisOfRecord == "MachineObservation", identificationVerificationStatus] == "unverified"))
  expect_true(all(occ$geodeticDatum == "WGS84"))
  expect_true(all(grepl("^2026-04-0[0-9]T[0-9:]{8}\\+05:30$", occ$eventDate)))
  expect_true(all(occ[basisOfRecord == "MachineObservation", grepl("^classifier score 0\\.", identificationRemarks)]))
  # no license and no public media: those terms are left out, not invented
  expect_false("license" %in% names(occ))
  expect_false("associatedMedia" %in% names(occ))

  web <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "dwc2"),
                                                media_url = "https://example.org/audio", license = "CC-BY-4.0"))
  occ2 <- data.table::fread(web$file, colClasses = "character")
  expect_true(all(startsWith(occ2$associatedMedia, "https://example.org/audio/")))
  expect_true(all(occ2$license == "CC-BY-4.0"))
})
