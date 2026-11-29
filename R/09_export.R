# Export: pamDP tables (deployments, media, observations + datapackage.json) and a
# Darwin Core occurrence table, built from the results of Stages 1, 4 and 5.
# pamDP is the data layout of the Python pamflow (Betancourt et al. 2026), which is
# adapted from Camtrap DP (Bubnicki et al. 2023). Field names follow that
# published standard; the code and descriptions here are pamline's own.

utils::globalVariables(c("obs_row", "rel", "eventStart", "eventEnd", "ve", "vs",
                         "reviewed_at", "reviewer", "verdict", "mediaID", "deploymentID",
                         "deployment_id", "file_name", "file_path", "qc_pass", "readable",
                         "event_time", "observationID", "scientificName", "n_windows",
                         "detection_datetime", "ext", "..cols", "start_time", "end_time",
                         "recorder", "grid", "deployer", "latitude", "longitude",
                         "deploy_start", "retrieve_end", "duration_s", "sample_rate",
                         "channels", "bits", "scientific_name", "confidence", "vid",
                         "locationID", "filePath", "filePublic", "mediaComments", "x.obs_row",
                         "i.verdict", "i.reviewer", "i.reviewed_at", "i.vid"))

#' Format times as ISO 8601 with a UTC offset (internal)
#'
#' @param x POSIXct vector.
#' @param tz Time zone name used to express the times.
#' @return Character vector such as "2026-04-05T18:30:00+05:30" (`NA` stays `NA`).
#'   R's own `%z` writes the offset without a colon, which is why this helper exists.
#' @keywords internal
#' @noRd
pam_iso8601 <- function(x, tz) {
  x <- as.POSIXct(x)
  out <- rep(NA_character_, length(x))
  ok <- !is.na(x)
  if (any(ok)) {
    stamp <- format(x[ok], "%Y-%m-%dT%H:%M:%S", tz = tz)
    off <- sub("([+-][0-9]{2})([0-9]{2})$", "\\1:\\2", format(x[ok], "%z", tz = tz))
    out[ok] <- paste0(stamp, off)
  }
  out
}

#' The pamDP table definitions (internal)
#'
#' One list describing every field of the three tables. The writers use it for the
#' column order, the checks use it for required fields, uniqueness and allowed
#' values, and `datapackage.json` is generated from it.
#'
#' @return A list with `deployments`, `media` and `observations`, each a list of
#'   fields (`name`, `type`, `required`, `unique`, `enum`, `description`).
#' @keywords internal
#' @noRd
pam_pamdp_spec <- function() {
  f <- function(name, type, description, required = FALSE, unique = FALSE, enum = NULL) {
    list(name = name, type = type, description = description, required = required,
         unique = unique, enum = enum)
  }
  list(
    deployments = list(
      f("deploymentID", "string", "Identifier of the deployment, unique in the dataset.", TRUE, TRUE),
      f("locationID", "string", "Identifier of the place where the recorder stood (pamline: the recording grid)."),
      f("locationName", "string", "Name of the place."),
      f("latitude", "number", "Latitude in decimal degrees (WGS84), from -90 to 90.", TRUE),
      f("longitude", "number", "Longitude in decimal degrees (WGS84), from -180 to 180.", TRUE),
      f("coordinateUncertainty", "integer", "Horizontal uncertainty of the position, in meters."),
      f("deploymentStart", "datetime", "When the recorder was set out (ISO 8601 with UTC offset).", TRUE),
      f("deploymentEnd", "datetime", "When the recorder was collected (ISO 8601 with UTC offset).", TRUE),
      f("setupBy", "string", "Person or organization that set up the recorder."),
      f("recorderID", "string", "Identifier of the recorder used."),
      f("recorderModel", "string", "Manufacturer and model of the recorder."),
      f("recorderHeight", "number", "Height of the recorder above ground, in meters."),
      f("recorderDepth", "number", "Depth of the recorder, in meters."),
      f("recorderTilt", "integer", "Vertical tilt in degrees (-90 down, 0 level, 90 up)."),
      f("recorderHeading", "integer", "Compass heading in degrees clockwise from north (0 to 360)."),
      f("recorderConfiguration", "string", "Recording settings, such as schedule and microphone."),
      f("timestampIssues", "boolean", "Whether timestamps are known to have problems."),
      f("baitUse", "boolean", "Kept for compatibility with Camtrap DP; not used for acoustic data."),
      f("featureType", "string", "Kind of landscape feature at the location."),
      f("habitat", "string", "Short description of the habitat."),
      f("deploymentGroups", "string", "Groups the deployment belongs to, as key:value pairs separated by |."),
      f("deploymentTags", "string", "Tags, separated by |."),
      f("deploymentComments", "string", "Free comments on the deployment.")),
    media = list(
      f("mediaID", "string", "Identifier of the audio file, unique in the dataset.", TRUE, TRUE),
      f("deploymentID", "string", "Deployment the file belongs to.", TRUE),
      f("captureMethod", "string", "How the recording was triggered.", enum = c("recordingSchedule", "continuous", "activityDetection")),
      f("timestamp", "datetime", "When the recording started (ISO 8601 with UTC offset).", TRUE),
      f("filePath", "string", "URL or relative path of the audio file.", TRUE),
      f("filePublic", "boolean", "TRUE if the file can be accessed publicly; blank if it is private."),
      f("fileName", "string", "Name of the audio file."),
      f("fileMediatype", "string", "IANA media type of the file.", TRUE),
      f("sampleRate", "integer", "Sampling rate in Hz.", TRUE),
      f("bitDepth", "integer", "Bits per sample (not stored for every format, so it may be blank)."),
      f("fileLength", "number", "Duration of the recording in seconds.", TRUE),
      f("numChannels", "integer", "Number of audio channels.", TRUE),
      f("favorite", "boolean", "TRUE for files of special interest."),
      f("mediaComments", "string", "Notes on the file, such as quality-control flags.")),
    observations = list(
      f("observationID", "string", "Identifier of the observation, unique in the dataset.", TRUE, TRUE),
      f("deploymentID", "string", "Deployment the observation belongs to.", TRUE),
      f("mediaID", "string", "Audio file in which the sound was found."),
      f("eventID", "string", "Identifier grouping observations into one event."),
      f("eventStart", "number", "Start of the sound, in seconds from the start of the file.", TRUE),
      f("eventEnd", "number", "End of the sound, in seconds from the start of the file.", TRUE),
      f("frequencyLow", "number", "Lower frequency limit in Hz."),
      f("frequencyHigh", "number", "Upper frequency limit in Hz."),
      f("observationLevel", "string", "Level at which the sound was classified.", TRUE, enum = c("media", "event", "interval")),
      f("observationType", "string", "Kind of sound, for example animal, rain or silence.", TRUE),
      f("scientificName", "string", "Scientific name of the species."),
      f("count", "integer", "Number of individuals."),
      f("lifeStage", "string", "Age class.", enum = c("adult", "subadult", "juvenile")),
      f("sex", "string", "Sex.", enum = c("female", "male")),
      f("behavior", "string", "Sound-related behavior, separated by |."),
      f("individualID", "string", "Identifier of the individual."),
      f("individualPositionRadius", "number", "Estimated distance from the recorder in meters."),
      f("classificationMethod", "string", "Who or what classified the sound.", enum = c("human", "machine")),
      f("classifiedBy", "string", "Name of the person or the classifier."),
      f("classificationTimestamp", "datetime", "When it was classified (ISO 8601)."),
      f("classificationProbability", "number", "Confidence of the classification, from 0 to 1."),
      f("observationTags", "string", "Tags, separated by |."),
      f("observationComments", "string", "Free comments."))
  )
}

#' Add missing columns and put a table in specification order (internal)
#' @keywords internal
#' @noRd
pam_pamdp_shape <- function(dt, fields) {
  dt <- data.table::as.data.table(dt)
  empty <- function(type, n) switch(type,
    number = rep(NA_real_, n), integer = rep(NA_integer_, n),
    boolean = rep(NA, n), rep(NA_character_, n))
  for (fl in fields) {
    if (!fl$name %in% names(dt)) data.table::set(dt, j = fl$name, value = empty(fl$type, nrow(dt)))
  }
  cols <- vapply(fields, function(fl) fl$name, character(1))
  dt[, ..cols]
}

#' Media type from a file extension (internal)
#' @keywords internal
#' @noRd
pam_media_type <- function(path) {
  ext <- tolower(tools::file_ext(path))
  out <- c(wav = "audio/wav", flac = "audio/flac", mp3 = "audio/mpeg", ogg = "audio/ogg",
           m4a = "audio/mp4", aac = "audio/aac")[ext]
  out[is.na(out)] <- "application/octet-stream"
  unname(out)
}

#' Build the pamDP tables from a project's results (internal)
#'
#' No files are written. Reads the deployment sheet, the audio master table
#' (Stage 1), the cleaned events (Stage 4) and, optionally, the review verdicts
#' (Stage 5).
#'
#' @inheritParams pam_export_pamdp
#' @return A list: `deployments`, `media`, `observations` (data.tables in
#'   specification order), `event_time` (POSIXct start of each observation, by
#'   `observationID`), `notes` (counts for messages) and `tz`.
#' @keywords internal
#' @noRd
pam_pamdp_tables <- function(cfg, run_id, use_validation = TRUE, qc_only = FALSE,
                             file_public = FALSE, media_url = NULL, classified_by = "BirdNET") {
  stage <- "09_export"; log_dir <- cfg$paths$logs
  spec <- pam_pamdp_spec()
  rd <- pam_read_master_local(cfg)
  master <- rd$master; tz <- rd$tz
  det_path <- file.path(cfg$paths$detections, run_id, "processed", "detections_clean.csv")
  if (!file.exists(det_path)) {
    rlang::abort(c(sprintf("No cleaned detections found for run '%s'.", run_id),
                   i = "Run Stage 4 first: pam_process_detections(cfg)."))
  }
  notes <- list()

  # --- deployments
  dep <- pam_read_deployments(cfg)
  dep[, deployment_id := as.character(deployment_id)]
  if (anyDuplicated(dep$deployment_id)) {
    rlang::abort(c("The deployment sheet has repeated deployment IDs.",
                   x = paste(unique(dep$deployment_id[duplicated(dep$deployment_id)]), collapse = ", ")))
  }
  deployments <- data.table::data.table(
    deploymentID = dep$deployment_id, locationID = dep$grid,
    latitude = dep$latitude, longitude = dep$longitude,
    deploymentStart = pam_iso8601(dep$deploy_start, tz),
    deploymentEnd = pam_iso8601(dep$retrieve_end, tz),
    setupBy = dep$deployer, recorderID = dep$recorder, habitat = dep$habitat,
    deploymentGroups = ifelse(is.na(dep$grid), NA_character_, paste0("grid:", dep$grid)))
  deployments <- pam_pamdp_shape(deployments, spec$deployments)

  # --- media
  m <- data.table::copy(master)
  m[, deployment_id := as.character(deployment_id)]
  m <- m[!is.na(deployment_id) & deployment_id %in% dep$deployment_id]
  if ("readable" %in% names(m)) {
    notes$unreadable <- sum(!m$readable %in% TRUE)
    m <- m[readable %in% TRUE]
  }
  if (isTRUE(qc_only) && "qc_pass" %in% names(m)) m <- m[qc_pass %in% TRUE]
  if (anyDuplicated(m$file_name)) {
    rlang::abort(c("Some audio files share a file name, so `mediaID` would not be unique.",
                   x = paste(utils::head(unique(m$file_name[duplicated(m$file_name)]), 5), collapse = ", ")))
  }
  m[, rel := as.character(fs::path_rel(file_path, start = cfg$paths$audio_standardized))]
  flag <- function(cond, text) ifelse(cond %in% TRUE, text, NA_character_)
  comments <- do.call(cbind, list(
    if ("truncated" %in% names(m)) flag(m$truncated, "truncated"),
    if ("short" %in% names(m)) flag(m$short, "short"),
    if ("duplicate" %in% names(m)) flag(m$duplicate, "duplicate of another file"),
    if ("in_deployment" %in% names(m)) flag(!(m$in_deployment %in% TRUE), "outside the deployment window")))
  m[, mediaComments := if (is.null(comments)) NA_character_ else
    apply(comments, 1L, function(r) { r <- r[!is.na(r)]; if (length(r)) paste(r, collapse = "; ") else NA_character_ })]
  base <- if (is.null(media_url)) m$rel else paste0(sub("/+$", "", media_url), "/", m$rel)
  media <- data.table::data.table(
    mediaID = m$file_name, deploymentID = m$deployment_id,
    timestamp = pam_iso8601(m$start_time, tz), filePath = base,
    filePublic = if (isTRUE(file_public)) TRUE else NA, fileName = m$file_name,
    fileMediatype = pam_media_type(m$file_name), sampleRate = as.integer(m$sample_rate),
    bitDepth = as.integer(m$bits), fileLength = as.numeric(m$duration_s),
    numChannels = as.integer(m$channels), mediaComments = m$mediaComments)
  media <- pam_pamdp_shape(media, spec$media)

  # --- observations
  ev <- data.table::fread(det_path, colClasses = list(character = "detection_datetime"))
  ev[, detection_datetime := as.POSIXct(detection_datetime, tz = tz)]
  key <- m[, .(rel, mediaID = file_name, deploymentID = deployment_id)]
  ev <- merge(ev, key, by = "rel", all.x = TRUE, sort = FALSE)
  notes$events_unmatched <- sum(is.na(ev$mediaID))
  ev <- ev[!is.na(mediaID)]
  data.table::setorder(ev, deploymentID, mediaID, start_time, scientific_name)
  ev[, obs_row := .I]
  obs <- data.table::data.table(
    deploymentID = ev$deploymentID, mediaID = ev$mediaID,
    eventStart = as.numeric(ev$start_time), eventEnd = as.numeric(ev$end_time),
    observationLevel = "interval", observationType = "animal",
    scientificName = ev$scientific_name, classificationMethod = "machine",
    classifiedBy = classified_by, classificationProbability = as.numeric(ev$confidence),
    observationTags = paste0("windows:", ev$n_windows),
    rel = ev$rel, obs_row = ev$obs_row, event_time = ev$detection_datetime)
  notes$verdicts <- list(used = FALSE)

  if (isTRUE(use_validation)) {
    val <- tryCatch(pam_validation_import(cfg, run_id), error = function(e) NULL)
    if (is.null(val) || !nrow(val)) {
      notes$verdicts <- list(used = FALSE, reason = "no review results found")
    } else {
      vv <- val[verdict %in% c("correct", "incorrect") & !is.na(rel),
                .(rel, scientific_name, vs = as.numeric(start_time), ve = as.numeric(end_time),
                  verdict, reviewer, reviewed_at)]
      vv[, vid := .I]
      hits <- obs[vv, on = .(rel, scientificName = scientific_name,
                             eventStart <= ve, eventEnd >= vs), nomatch = NULL,
                  .(obs_row = x.obs_row, verdict = i.verdict, reviewer = i.reviewer,
                    reviewed_at = i.reviewed_at, vid = i.vid)]
      notes$verdicts <- list(used = TRUE, n_verdicts = nrow(vv),
                             n_unmatched = nrow(vv) - data.table::uniqueN(hits$vid))
      if (nrow(hits)) {
        data.table::setorder(hits, obs_row, reviewed_at)
        last <- hits[, .SD[.N], by = obs_row]
        i_hit <- match(last$obs_row, obs$obs_row)
        right <- last$verdict == "correct"
        who <- ifelse(is.na(last$reviewer) | !nzchar(last$reviewer), "expert reviewer", last$reviewer)
        obs[i_hit[right], `:=`(classificationMethod = "human", classifiedBy = who[right],
                               classificationTimestamp = pam_iso8601(
                                 as.POSIXct(last$reviewed_at[right], tz = Sys.timezone()), tz))]
        notes$verdicts$n_human <- sum(right)
        notes$verdicts$n_dropped <- sum(!right)
        obs <- obs[!obs_row %in% last$obs_row[!right]]
      } else {
        notes$verdicts$n_human <- 0L; notes$verdicts$n_dropped <- 0L
      }
    }
  }
  data.table::setorder(obs, deploymentID, mediaID, eventStart, scientificName)
  obs[, observationID := sprintf(paste0("OBS%0", max(6L, nchar(nrow(obs))), "d"), .I)]
  event_time <- obs[, .(observationID, event_time)]
  observations <- pam_pamdp_shape(obs, spec$observations)

  list(deployments = deployments, media = media, observations = observations,
       event_time = event_time, notes = notes, tz = tz)
}

#' Check pamDP tables against the specification (internal)
#'
#' @param tabs List with `deployments`, `media`, `observations`.
#' @return A character vector of problems (empty when the tables are fine).
#' @keywords internal
#' @noRd
pam_check_pamdp <- function(tabs) {
  spec <- pam_pamdp_spec(); out <- character()
  for (tn in names(spec)) {
    d <- tabs[[tn]]
    for (fl in spec[[tn]]) {
      v <- d[[fl$name]]
      if (isTRUE(fl$required) && anyNA(v)) {
        out <- c(out, sprintf("%s: %d rows have no %s", tn, sum(is.na(v)), fl$name))
      }
      if (isTRUE(fl$unique) && anyDuplicated(v[!is.na(v)])) {
        out <- c(out, sprintf("%s: %s is not unique", tn, fl$name))
      }
      if (!is.null(fl$enum)) {
        bad <- !is.na(v) & !v %in% fl$enum
        if (any(bad)) out <- c(out, sprintf("%s: %s has values outside %s", tn, fl$name,
                                            paste(fl$enum, collapse = "/")))
      }
    }
  }
  dp <- tabs$deployments; me <- tabs$media; ob <- tabs$observations
  if (any(dp$latitude < -90 | dp$latitude > 90, na.rm = TRUE)) out <- c(out, "deployments: latitude outside -90 to 90")
  if (any(dp$longitude < -180 | dp$longitude > 180, na.rm = TRUE)) out <- c(out, "deployments: longitude outside -180 to 180")
  if (!all(me$deploymentID %in% dp$deploymentID)) out <- c(out, "media: deploymentID not found in deployments")
  if (!all(ob$deploymentID %in% dp$deploymentID)) out <- c(out, "observations: deploymentID not found in deployments")
  if (!all(ob$mediaID[!is.na(ob$mediaID)] %in% me$mediaID)) out <- c(out, "observations: mediaID not found in media")
  if (any(ob$eventEnd < ob$eventStart, na.rm = TRUE)) out <- c(out, "observations: eventEnd is before eventStart")
  if (any(ob$classificationProbability < 0 | ob$classificationProbability > 1, na.rm = TRUE)) {
    out <- c(out, "observations: classificationProbability outside 0 to 1")
  }
  out
}

#' Table Schema for one table (internal)
#' @keywords internal
#' @noRd
pam_table_schema <- function(fields) {
  list(fields = lapply(fields, function(fl) {
    cons <- list()
    if (isTRUE(fl$required)) cons$required <- TRUE
    if (isTRUE(fl$unique)) cons$unique <- TRUE
    if (!is.null(fl$enum)) cons$enum <- I(fl$enum)
    out <- list(name = fl$name, type = fl$type, description = fl$description)
    if (fl$type == "datetime") out$format <- "default"
    if (length(cons)) out$constraints <- cons
    out
  }))
}

#' Write datapackage.json (internal)
#' @keywords internal
#' @noRd
pam_write_datapackage <- function(path, title, description, license, contributors, run_id,
                                  resources = c("deployments", "media", "observations")) {
  spec <- pam_pamdp_spec()
  slug <- gsub("^-+|-+$", "", gsub("[^a-z0-9._-]+", "-", tolower(title)))
  if (!nzchar(slug)) slug <- "pam-dataset"
  res <- lapply(resources, function(tn) {
    sch <- pam_table_schema(spec[[tn]])
    sch$primaryKey <- switch(tn, deployments = "deploymentID", media = "mediaID",
                             observations = "observationID")
    fk <- switch(tn,
      media = list(list(fields = "deploymentID",
                        reference = list(resource = "deployments", fields = "deploymentID"))),
      observations = list(
        list(fields = "deploymentID", reference = list(resource = "deployments", fields = "deploymentID")),
        list(fields = "mediaID", reference = list(resource = "media", fields = "mediaID"))),
      NULL)
    if (!is.null(fk)) sch$foreignKeys <- fk
    list(name = tn, path = paste0(tn, ".csv"), type = "table", format = "csv",
         mediatype = "text/csv", encoding = "utf-8", schema = sch)
  })
  pkg <- list(`$schema` = "https://datapackage.org/profiles/2.0/datapackage.json",
              name = slug, title = title)
  if (!is.null(description)) pkg$description <- description
  pkg$created <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  if (!is.null(license)) pkg$licenses <- list(list(name = license))
  if (!is.null(contributors)) {
    pkg$contributors <- if (is.data.frame(contributors)) {
      lapply(seq_len(nrow(contributors)), function(i) as.list(contributors[i, , drop = FALSE]))
    } else contributors
  }
  pkg$resources <- res
  pkg$x_pamline <- list(version = as.character(utils::packageVersion("pamline")), run_id = run_id,
                        note = "Tables follow the pamDP field layout (Betancourt et al. 2026), adapted from Camtrap DP.")
  jsonlite::write_json(pkg, path, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
  invisible(path)
}

#' Report what an export did (internal)
#' @keywords internal
#' @noRd
pam_export_report <- function(tabs, cfg, out_dir) {
  n <- tabs$notes
  pam_log("INFO", sprintf("%d deployments, %d media files, %d observations written to %s",
                          nrow(tabs$deployments), nrow(tabs$media), nrow(tabs$observations), out_dir),
          "09_export", cfg$paths$logs)
  if (isTRUE(n$unreadable > 0)) {
    pam_log("WARN", sprintf("%d unreadable audio files left out of media", n$unreadable), "09_export", cfg$paths$logs)
  }
  if (isTRUE(n$events_unmatched > 0)) {
    pam_log("WARN", sprintf("%d events left out: their audio file is not in a deployment", n$events_unmatched),
            "09_export", cfg$paths$logs)
  }
  v <- n$verdicts
  if (isTRUE(v$used)) {
    pam_log("INFO", sprintf("review verdicts: %d marked human-verified, %d incorrect events dropped, %d verdicts matched no exported event (for example, events below your Stage 4 threshold)",
                            v$n_human, v$n_dropped, v$n_unmatched), "09_export", cfg$paths$logs)
  }
  invisible(NULL)
}

#' Export results as a pamDP data package
#'
#' Writes `deployments.csv`, `media.csv`, `observations.csv` and a
#' `datapackage.json` that describes them, so detections can be shared and
#' reused in a standard layout. The three tables use the field names of pamDP,
#' the layout defined by the Python pamflow (Betancourt et al. 2026) and adapted
#' from Camtrap DP (Bubnicki et al. 2023). `datapackage.json` follows the
#' Frictionless Data Package specification.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run (sub-folder of paths$detections).
#' @param out_dir Folder to write to (created if needed). Defaults to `pamdp` in
#'   `paths$outputs`.
#' @param use_validation If `TRUE` (default) and Stage 5 review results exist,
#'   events judged "correct" are written as human-verified, events judged
#'   "incorrect" are left out, and "unsure" or unreviewed events stay machine
#'   classifications. Verdicts are matched to events by file, species and
#'   overlapping time.
#' @param qc_only If `TRUE`, only audio files that passed the Stage 1 quality
#'   checks are listed in `media` (and only their events are kept).
#' @param file_public If `TRUE`, `filePublic` is TRUE for every file; otherwise it
#'   is left blank, which the standard reads as private.
#' @param media_url Optional web address under which the audio files are
#'   published. Each `filePath` becomes this address followed by the file's path
#'   relative to the standardized audio folder.
#' @param classified_by Name written in `classifiedBy` for machine
#'   classifications.
#' @param title,description Title and description of the data package.
#'   `title` defaults to `export$title` in the config, then to a name made from
#'   the project folder.
#' @param license Optional license name, for example `"CC-BY-4.0"`. Defaults to
#'   `export$license` in the config. Nothing is assumed when it is not given.
#' @param contributors Optional list (or data frame with columns such as
#'   `title`, `role`, `path`) of people to list in `datapackage.json`.
#' @return Invisibly, a list with the paths of the four files and the number of
#'   rows written to each table.
#' @details
#' ## What is filled in
#' Deployments come from the deployment sheet: `deploymentID`, location (the
#' recording grid becomes `locationID`), coordinates, start and end as ISO 8601
#' with the project's UTC offset, the person who set up the recorder, the
#' recorder and the habitat. Columns the sheet does not hold, such as the
#' recorder model or its height, are left empty and nothing is made up. Media
#' come from the Stage 1 master table; observations are the Stage 4 events, with
#' the event's best score as `classificationProbability`.
#'
#' ## Checks
#' Before anything is written the tables are checked: required fields, unique
#' IDs, that media and observations point at existing deployments and files,
#' coordinate ranges, allowed values and sensible times. Problems stop the
#' export with a list.
#'
#' ## Differences from the published field list
#' `bitDepth` and `filePublic` are optional here, because bit depth is not
#' stored for every audio format and a blank `filePublic` means private.
#' Review timestamps are read as the computer's local time.
#' @references
#' Betancourt, N., Toro-Gomez, M. P., Canas, J. S., Barona-Cortes, E.,
#' Martinez-Medina, D. and Ulloa, J. S. (2026). pamflow: An open-source workflow
#' for simplified passive acoustic monitoring data analysis. *Methods in Ecology
#' and Evolution*. \doi{10.1111/2041-210X.70432}
#'
#' Bubnicki, J. W. et al. (2023). Camtrap DP: an open standard for the FAIR
#' exchange and archiving of camera trap data. *Remote Sensing in Ecology and
#' Conservation*. \doi{10.1002/rse2.374}
#' @examples
#' ex <- pam_example_project()
#' # the export reads the master table (Stage 1) and the cleaned events (Stage 4)
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp")))
#' basename(unlist(out$files))
#' out$rows
#' @seealso [pam_export_darwincore()]
#' @export
pam_export_pamdp <- function(cfg, run_id = cfg$birdnet$run_id,
                             out_dir = file.path(cfg$paths$outputs, "pamdp"),
                             use_validation = TRUE, qc_only = FALSE,
                             file_public = pam_or(cfg$export$file_public, FALSE),
                             media_url = cfg$export$media_url, classified_by = "BirdNET",
                             title = NULL, description = NULL,
                             license = cfg$export$license, contributors = NULL) {
  if (is.null(out_dir) || length(out_dir) != 1L || is.na(out_dir) || !nzchar(out_dir)) {
    rlang::abort("`out_dir` must be a single folder path.")
  }
  tabs <- pam_pamdp_tables(cfg, run_id, use_validation, qc_only, file_public, media_url, classified_by)
  problems <- pam_check_pamdp(tabs)
  if (length(problems)) {
    rlang::abort(c("The tables do not meet the pamDP specification:",
                   stats::setNames(problems, rep("x", length(problems))),
                   i = "pam_check_deployments() lists problems in the deployment sheet."))
  }
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  files <- list(deployments = file.path(out_dir, "deployments.csv"),
                media = file.path(out_dir, "media.csv"),
                observations = file.path(out_dir, "observations.csv"),
                datapackage = file.path(out_dir, "datapackage.json"))
  for (tn in c("deployments", "media", "observations")) {
    data.table::fwrite(tabs[[tn]], files[[tn]], na = "")
  }
  if (is.null(title)) {
    title <- pam_or(cfg$export$title,
                    paste("Passive acoustic monitoring data:", basename(cfg$paths$project_root)))
  }
  pam_write_datapackage(files$datapackage, title, description, license, contributors, run_id)
  pam_export_report(tabs, cfg, out_dir)
  invisible(list(files = files,
                 rows = c(deployments = nrow(tabs$deployments), media = nrow(tabs$media),
                          observations = nrow(tabs$observations))))
}

#' Export detections as a Darwin Core occurrence table
#'
#' Writes `occurrence.csv`, one row per observation, with Darwin Core terms. It
#' is the flat table that publishing tools for GBIF (such as an IPT) map from.
#' The rows are the same observations as in [pam_export_pamdp()], so the two
#' exports always agree.
#'
#' @inheritParams pam_export_pamdp
#' @param out_dir Folder to write to. Defaults to `darwincore` in `paths$outputs`.
#' @return Invisibly, a list with the path of the file and its number of rows.
#' @details
#' `basisOfRecord` is "MachineObservation" for classifier detections and
#' "HumanObservation" for events you judged correct in Stage 5, with
#' `identificationVerificationStatus` "unverified" or "verified by expert".
#' `eventID` is the deployment, `eventDate` the start of the sound (ISO 8601 with
#' the project's UTC offset), and the coordinates are those of the deployment.
#' `associatedMedia` is filled only when `media_url` is given or
#' `file_public = TRUE`, because a private file path is not a useful reference.
#' Fields pamline does not know, such as `recordedBy` or the coordinate
#' uncertainty, are left out and not guessed.
#'
#' This is the occurrence table only. A Darwin Core Archive for GBIF also needs
#' a `meta.xml` and metadata (`eml.xml`), which publishing tools create.
#' @references
#' Wieczorek, J. et al. (2012). Darwin Core: an evolving community-developed
#' biodiversity data standard. *PLoS ONE* 7: e29715.
#' \doi{10.1371/journal.pone.0029715}
#' @examples
#' ex <- pam_example_project()
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' proc <- suppressMessages(pam_process_detections(ex$cfg))
#' out <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "dwc")))
#' out$rows
#' head(data.table::fread(out$file)[, c("occurrenceID", "scientificName", "basisOfRecord")], 3)
#' @seealso [pam_export_pamdp()]
#' @export
pam_export_darwincore <- function(cfg, run_id = cfg$birdnet$run_id,
                                  out_dir = file.path(cfg$paths$outputs, "darwincore"),
                                  use_validation = TRUE, qc_only = FALSE,
                                  file_public = pam_or(cfg$export$file_public, FALSE),
                                  media_url = cfg$export$media_url, classified_by = "BirdNET",
                                  license = cfg$export$license) {
  if (is.null(out_dir) || length(out_dir) != 1L || is.na(out_dir) || !nzchar(out_dir)) {
    rlang::abort("`out_dir` must be a single folder path.")
  }
  tabs <- pam_pamdp_tables(cfg, run_id, use_validation, qc_only, file_public, media_url, classified_by)
  problems <- pam_check_pamdp(tabs)
  if (length(problems)) {
    rlang::abort(c("The tables do not meet the pamDP specification:",
                   stats::setNames(problems, rep("x", length(problems)))))
  }
  ob <- tabs$observations; dp <- tabs$deployments; me <- tabs$media
  ob <- merge(ob, tabs$event_time, by = "observationID", sort = FALSE)
  ob <- merge(ob, dp[, .(deploymentID, locationID, latitude, longitude, habitat)],
              by = "deploymentID", all.x = TRUE, sort = FALSE)
  ob <- merge(ob, me[, .(mediaID, filePath, filePublic)], by = "mediaID", all.x = TRUE, sort = FALSE)
  data.table::setorder(ob, observationID)
  human <- ob$classificationMethod %in% "human"
  share <- !is.null(media_url) || isTRUE(file_public)
  occ <- data.table::data.table(
    occurrenceID = ob$observationID,
    basisOfRecord = ifelse(human, "HumanObservation", "MachineObservation"),
    occurrenceStatus = "present",
    scientificName = ob$scientificName,
    eventID = ob$deploymentID,
    eventDate = pam_iso8601(ob$event_time, tabs$tz),
    decimalLatitude = ob$latitude, decimalLongitude = ob$longitude,
    geodeticDatum = "WGS84",
    locationID = ob$locationID, habitat = ob$habitat,
    samplingProtocol = "passive acoustic monitoring",
    identifiedBy = ob$classifiedBy,
    identificationVerificationStatus = ifelse(human, "verified by expert", "unverified"),
    identificationRemarks = ifelse(human, NA_character_,
                                   sprintf("classifier score %.3f", ob$classificationProbability)),
    associatedMedia = if (share) ob$filePath else NA_character_,
    license = if (is.null(license)) NA_character_ else license)
  occ <- occ[, vapply(occ, function(col) !all(is.na(col)), logical(1)), with = FALSE]
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  path <- file.path(out_dir, "occurrence.csv")
  data.table::fwrite(occ, path, na = "")
  pam_export_report(tabs, cfg, out_dir)
  invisible(list(file = path, rows = nrow(occ)))
}
