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

# ---- Data Package validation and the Darwin Core Archive files ----

edit_json <- function(path, fn) {
  pkg <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  jsonlite::write_json(fn(pkg), path, auto_unbox = TRUE, pretty = TRUE, null = "null")
}

test_that("an exported package passes the validator, and the export reports it", {
  ex <- export_project()
  out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp")))
  expect_true(out$valid)
  chk <- pam_validate_datapackage(file.path(ex$root, "pamdp"))
  expect_true(chk$valid)
  expect_length(chk$problems, 0L)
  expect_true(pam_validate_datapackage(out$files$datapackage)$valid)         # the file works too
  expect_output(print(chk), "valid")
  off <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "off"), validate = FALSE))
  expect_true(is.na(off$valid))
  expect_error(pam_export_pamdp(ex$cfg, validate = NA), "validate")
})

test_that("the validator finds problems in the descriptor", {
  ex <- export_project()
  dir <- file.path(ex$root, "pamdp")
  suppressMessages(pam_export_pamdp(ex$cfg, out_dir = dir))
  json <- file.path(dir, "datapackage.json")
  original <- readLines(json)
  reset <- function() writeLines(original, json)
  problems <- function() pam_validate_datapackage(dir)$problems

  edit_json(json, function(p) { p$name <- "Bad Name"; p })
  expect_match(problems(), "package `name`", all = FALSE)
  reset()
  edit_json(json, function(p) { p$resources[[2]]$path <- "../media.csv"; p })
  expect_match(problems(), "relative path", all = FALSE)
  reset()
  edit_json(json, function(p) { p$resources[[2]]$path <- "gone.csv"; p })
  expect_match(problems(), "does not exist", all = FALSE)
  reset()
  edit_json(json, function(p) { p$resources[[1]]$schema$primaryKey <- "nope"; p })
  expect_match(problems(), "primaryKey", all = FALSE)
  reset()
  edit_json(json, function(p) { p$resources[[2]]$schema$foreignKeys[[1]]$reference$resource <- "ghost"; p })
  expect_match(problems(), "unknown resource", all = FALSE)
  reset()
  edit_json(json, function(p) { p$resources[[2]]$schema$foreignKeys[[1]]$reference$fields <- "nope"; p })
  expect_match(problems(), "does not exist in 'deployments'", all = FALSE)
  reset()
  edit_json(json, function(p) { p$resources[[1]]$schema$fields[[1]]$type <- "colour"; p })
  expect_match(problems(), "unknown type", all = FALSE)
  reset()
  edit_json(json, function(p) { p$resources <- list(); p })
  expect_match(problems(), "no `resources`", all = FALSE)
  reset()
  edit_json(json, function(p) { p$licenses <- list(list(title = "x")); p })
  expect_match(problems(), "license needs", all = FALSE)
  reset()
  writeLines("{ not json", json)
  expect_match(problems(), "not valid JSON", all = FALSE)
  reset()
  expect_true(pam_validate_datapackage(dir)$valid)                          # back to normal

  expect_error(pam_validate_datapackage(file.path(ex$root, "nowhere")), "No datapackage.json")
  expect_error(pam_validate_datapackage(NA), "path")
  expect_error(pam_validate_datapackage(dir, check_data = NA), "check_data")
})

test_that("the validator finds problems in the CSV files", {
  ex <- export_project()
  dir <- file.path(ex$root, "pamdp")
  suppressMessages(pam_export_pamdp(ex$cfg, out_dir = dir))
  fix <- function(tn) {
    p <- file.path(dir, paste0(tn, ".csv"))
    list(read = function() data.table::fread(p, colClasses = "character", na.strings = ""),
         write = function(d) data.table::fwrite(d, p, na = ""), orig = data.table::fread(p, colClasses = "character", na.strings = ""))
  }
  problems <- function() pam_validate_datapackage(dir)$problems

  d <- fix("deployments"); x <- data.table::copy(d$orig)
  x[2, deploymentID := x$deploymentID[1]]; d$write(x)
  expect_match(problems(), "deploymentID is not unique", all = FALSE)
  expect_match(problems(), "primary key is not unique", all = FALSE)
  d$write(d$orig)

  x <- data.table::copy(d$orig); x[1, latitude := "north"]; d$write(x)
  expect_match(problems(), "not a valid number", all = FALSE)
  d$write(d$orig)

  x <- data.table::copy(d$orig); x[1, deploymentStart := "5 April 2026"]; d$write(x)
  expect_match(problems(), "not a valid datetime", all = FALSE)
  d$write(d$orig)

  x <- data.table::copy(d$orig); x[1, longitude := NA_character_]; d$write(x)
  expect_match(problems(), "1 rows have no longitude", all = FALSE)
  d$write(d$orig)

  o <- fix("observations"); x <- data.table::copy(o$orig)
  x[1, observationLevel := "galaxy"]; o$write(x)
  expect_match(problems(), "outside the allowed values", all = FALSE)
  x <- data.table::copy(o$orig); x[1, deploymentID := "999"]; o$write(x)
  expect_match(problems(), "not in deployments", all = FALSE)
  x <- data.table::copy(o$orig); x[1, eventStart := "soon"]; o$write(x)
  expect_match(problems(), "not a valid number", all = FALSE)
  x <- data.table::copy(o$orig); x[1, count := "1.5"]; o$write(x)
  expect_match(problems(), "not a valid integer", all = FALSE)
  o$write(o$orig)

  m <- fix("media"); x <- data.table::copy(m$orig)
  data.table::setcolorder(x, rev(names(x))); m$write(x)
  expect_match(problems(), "header", all = FALSE)
  m$write(m$orig)
  expect_true(pam_validate_datapackage(dir)$valid)
  # the descriptor can be checked without reading the data
  m$write(x)
  expect_true(pam_validate_datapackage(dir, check_data = FALSE)$valid)
  m$write(m$orig)
})

test_that("a validation problem in the export is a warning, and the files are kept", {
  ex <- export_project()
  testthat::local_mocked_bindings(
    pam_validate_datapackage = function(...) structure(list(valid = FALSE, problems = "media: something is off"),
                                                       class = "pam_datapackage_check"))
  expect_warning(out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp"))),
                 "something is off")
  expect_false(out$valid)
  expect_true(file.exists(out$files$datapackage))
})

people <- data.frame(title = c("Asha Nair", "Ravi"), email = c("asha@example.org", NA),
                     organization = c("Valparai Trust", NA),
                     path = c("https://orcid.org/0000-0001-2345-6789", NA), stringsAsFactors = FALSE)

test_that("archive = TRUE writes a meta.xml that matches occurrence.csv", {
  skip_if_not_installed("xml2")
  ex <- export_project()
  out <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "dwca"),
                                                archive = TRUE, contributors = people,
                                                license = "CC-BY-4.0"))
  expect_equal(basename(c(out$file, out$meta, out$eml)), c("occurrence.csv", "meta.xml", "eml.xml"))
  expect_true(all(file.exists(c(out$file, out$meta, out$eml))))
  header <- names(data.table::fread(out$file, nrows = 0))
  doc <- xml2::read_xml(out$meta)
  xml2::xml_ns_strip(doc)
  core <- xml2::xml_find_first(doc, "//core")
  expect_equal(xml2::xml_attr(core, "rowType"), "http://rs.tdwg.org/dwc/terms/Occurrence")
  expect_equal(xml2::xml_attr(core, "ignoreHeaderLines"), "1")
  expect_equal(xml2::xml_attr(core, "linesTerminatedBy"), "\\n")
  expect_equal(xml2::xml_text(xml2::xml_find_first(doc, "//core/files/location")), "occurrence.csv")
  expect_equal(xml2::xml_attr(xml2::xml_find_first(doc, "//core/id"), "index"), "0")
  expect_equal(header[1], "occurrenceID")                        # GBIF needs it mapped as a field as well as the id`n  expect_equal(term[idx == 0L], "http://rs.tdwg.org/dwc/terms/occurrenceID")
  fields <- xml2::xml_find_all(doc, "//core/field")
  idx <- as.integer(xml2::xml_attr(fields, "index"))
  term <- xml2::xml_attr(fields, "term")
  expect_equal(idx, seq_along(header) - 1L)                      # every column, the id column too, in order
  expect_equal(basename(term), header)                           # the term names the column
  expect_true(all(startsWith(term, "http://")))
  expect_equal(term[header == "license"], "http://purl.org/dc/terms/license")
  # lines end with \n so the declaration is true on every system
  raw <- readBin(out$file, "raw", file.size(out$file))
  expect_false(as.raw(13) %in% raw)
})

test_that("eml.xml holds the metadata from the project and the arguments", {
  skip_if_not_installed("xml2")
  ex <- export_project()
  out <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "dwca"),
                                                archive = TRUE, contributors = people,
                                                license = "CC-BY-4.0", title = "Valparai & pilot <2026>"))
  doc <- xml2::read_xml(out$eml)
  xml2::xml_ns_strip(doc)
  txt <- function(xp) xml2::xml_text(xml2::xml_find_all(doc, xp))
  expect_equal(txt("//dataset/title"), "Valparai & pilot <2026>")             # escaped and read back
  expect_equal(txt("//dataset/creator/individualName/surName"), c("Nair", "Ravi"))
  expect_equal(txt("//dataset/creator/individualName/givenName"), "Asha")
  expect_equal(txt("//dataset/creator/organizationName"), "Valparai Trust")
  expect_equal(txt("//dataset/creator/userId"), "0000-0001-2345-6789")
  expect_equal(xml2::xml_attr(xml2::xml_find_first(doc, "//creator/userId"), "directory"), "https://orcid.org/")
  expect_equal(txt("//dataset/contact/electronicMailAddress"), "asha@example.org")
  expect_equal(txt("//dataset/metadataProvider/individualName/surName"), "Nair")
  expect_match(txt("//dataset/intellectualRights//citetitle"), "CC-BY-4.0")
  expect_match(xml2::xml_attr(xml2::xml_find_first(doc, "//intellectualRights//ulink"), "url"),
               "creativecommons.org/licenses/by/4.0")
  # the description comes from the data
  expect_match(txt("//dataset/abstract/para"), "2 recording locations between 2026-04-0[0-9] and 2026-04-")
  expect_match(txt("//dataset/abstract/para"), "occurrences, classified by BirdNET")
  dep <- data.table::fread(ex$cfg$paths$deployment_sheet)
  expect_equal(as.numeric(txt("//boundingCoordinates/northBoundingCoordinate")), max(dep$latitude))
  expect_equal(as.numeric(txt("//boundingCoordinates/southBoundingCoordinate")), min(dep$latitude))
  expect_equal(as.numeric(txt("//boundingCoordinates/westBoundingCoordinate")), min(dep$longitude))
  expect_equal(as.numeric(txt("//boundingCoordinates/eastBoundingCoordinate")), max(dep$longitude))
  expect_match(txt("//temporalCoverage//beginDate/calendarDate"), "^2026-04-")
  # the elements are in the order EML requires
  kids <- xml2::xml_name(xml2::xml_children(xml2::xml_find_first(doc, "//dataset")))
  expect_equal(unique(kids), c("title", "creator", "metadataProvider", "pubDate", "language",
                               "abstract", "intellectualRights", "coverage", "contact"))
  expect_equal(xml2::xml_attr(doc, "scope"), "system")
})

test_that("the archive does not invent a license, a description or people", {
  skip_if_not_installed("xml2")
  ex <- export_project()
  expect_error(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "a"), archive = TRUE),
               "contributors")
  expect_false(dir.exists(file.path(ex$root, "a")))                         # nothing half-written
  expect_error(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "a"), archive = NA), "archive")
  out <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "b"), archive = TRUE,
                                                contributors = list(list(title = "Asha Nair"))))
  doc <- xml2::read_xml(out$eml); xml2::xml_ns_strip(doc)
  expect_length(xml2::xml_find_all(doc, "//intellectualRights"), 0L)       # no license, none written
  expect_length(xml2::xml_find_all(doc, "//electronicMailAddress"), 0L)
  # a single name is a surname; an organization alone is allowed
  org <- suppressMessages(pam_export_darwincore(
    ex$cfg, out_dir = file.path(ex$root, "c"), archive = TRUE,
    contributors = data.frame(organization = "Valparai Trust", email = "info@example.org")))
  d2 <- xml2::read_xml(org$eml); xml2::xml_ns_strip(d2)
  expect_equal(xml2::xml_text(xml2::xml_find_all(d2, "//creator/organizationName")), "Valparai Trust")
  expect_length(xml2::xml_find_all(d2, "//creator/individualName"), 0L)
  # without archive = TRUE the export is as before: no XML files
  plain <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "d")))
  expect_null(plain$meta); expect_null(plain$eml)
  expect_false(file.exists(file.path(ex$root, "d", "meta.xml")))
})

test_that("every occurrence column has a Darwin Core term, and text is escaped for XML", {
  expect_equal(unname(pamline:::pam_dwc_terms(c("occurrenceID", "license"))),
               c("http://rs.tdwg.org/dwc/terms/occurrenceID", "http://purl.org/dc/terms/license"))
  expect_error(pamline:::pam_dwc_terms("mystery"), "mystery")
  expect_equal(pamline:::pam_xml_escape("a & b < c > \"d\""), "a &amp; b &lt; c &gt; &quot;d&quot;")
})
