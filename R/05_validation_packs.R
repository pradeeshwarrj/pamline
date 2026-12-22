# Review packs: one zip per reviewer, for people on another computer.

#' Make a review pack for each reviewer
#'
#' For reviewers on another computer. A pack is one zip file with only what a
#' review needs: the reviewer's clips and spectrograms, and the list of species
#' names. The recordings, the detections and the project stay with you.
#'
#' The reviewer extracts the zip and either opens `review.html` in a browser
#' (nothing to install, no internet needed) or runs
#' `pam_validate(pack = "<the zip>")`. Both give one small file, `verdicts_....csv`,
#' which comes back to you for [pam_reviewer_import()]. pamline sends nothing
#' anywhere; pass the files on as you like.
#'
#' @section What a pack does not hold:
#' To keep the review blind, the confidence scores, the confidence bands and
#' the names and verdicts of other reviewers are left out, and clips that
#' several people review are not marked. Site names are left out unless
#' `include_site = TRUE`; coordinates are never included, and the information
#' that recorders write inside the audio files is removed. The clips themselves
#' are real recordings, so share them as carefully as your other audio.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @param reviewers Reviewers to make packs for. Defaults to everybody who
#'   has clips assigned (see [pam_validation_assign()]).
#' @param out_dir Folder for the zip files. Defaults to `review_packs` in the
#'   validation folder of the run.
#' @param only_open Leave out the clips the reviewer has already judged.
#' @param include_site Show the grid name to the reviewer.
#' @param lang Language of the browser page (see [pam_validate()]).
#' @return Invisibly, a data.table: `reviewer`, `n_clips`, `file`, `size_mb`
#'   and `pack_id`.
#' @examples
#' \donttest{
#' if (pam_ffmpeg_available() && requireNamespace("zip", quietly = TRUE)) {
#'   ex <- pam_example_project()
#'   res <- suppressMessages(pam_scan_audio(ex$cfg))
#'   new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 4))
#'   who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi")))
#'   out <- suppressMessages(pam_validation_export(ex$cfg))
#'   packs <- suppressMessages(pam_reviewer_pack(ex$cfg))
#'   packs[, c("reviewer", "n_clips")]
#' }
#' }
#' @export
pam_reviewer_pack <- function(cfg, run_id = cfg$birdnet$run_id, reviewers = NULL, out_dir = NULL,
                              only_open = TRUE, include_site = FALSE, lang = NULL) {
  if (!requireNamespace("zip", quietly = TRUE)) {
    rlang::abort("Package 'zip' is required for review packs: install.packages(\"zip\")")
  }
  stage <- "05_packs"; log_dir <- cfg$paths$logs
  p <- pam_review_paths(cfg, run_id)
  who <- pam_read_assignments(p)
  if (is.null(who)) rlang::abort("This review is not shared. Run pam_validation_assign() first.")
  people <- unique(who$reviewer)
  if (is.null(reviewers)) reviewers <- people
  unknown <- setdiff(reviewers, people)
  if (length(unknown)) {
    rlang::abort(sprintf("No clips are assigned to %s. Reviewers: %s",
                         paste(unknown, collapse = ", "), paste(people, collapse = ", ")))
  }
  ffmpeg <- pam_or(cfg$filter$ffmpeg_path, "ffmpeg")
  pam_check_ffmpeg(ffmpeg)
  if (is.null(out_dir)) out_dir <- p$packs
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  dir.create(p$packs, recursive = TRUE, showWarnings = FALSE)
  samples <- data.table::fread(p$samples)
  labels <- tryCatch(readLines(pam_detect_settings(cfg)$labels_file, warn = FALSE, encoding = "UTF-8"),
                     error = function(e) character())
  labels <- sort(unique(c(labels, samples$species)))
  tr <- pam_i18n(lang)

  out <- lapply(reviewers, function(r) {
    ids <- who$sample_id[who$reviewer == r]
    if (only_open) {
      done <- pam_read_verdicts(pam_reviewer_file(p, r))
      ids <- setdiff(ids, done$sample_id)
    }
    mine <- samples[sample_id %in% ids]
    ready <- file.exists(file.path(p$dir, "clips", mine$clip_file)) &
      file.exists(file.path(p$dir, "spectrograms", mine$spec_file))
    if (any(!ready)) {
      pam_log("WARN", sprintf("%s: %d clips are not exported yet and are left out; run pam_validation_export() first",
                              r, sum(!ready)), stage, log_dir)
    }
    mine <- mine[ready]
    if (!nrow(mine)) {
      pam_log("INFO", sprintf("%s: no clips to pack", r), stage, log_dir)
      return(NULL)
    }
    res <- pam_build_pack(mine, r, run_id, p$dir, out_dir, labels, include_site, ffmpeg, tr,
                          seed = pam_or(cfg$validation$seed, 1L))
    # what went into the pack, to check the verdicts against when they come back
    data.table::fwrite(mine[, .(pack_id = res$pack_id, reviewer = r, sample_id, event_id)],
                       file.path(p$packs, paste0(res$pack_id, ".csv")))
    pam_log("INFO", sprintf("%s: %d clips, %.1f MB, %s", r, res$n_clips, res$size_mb, res$file), stage, log_dir)
    res
  })
  invisible(data.table::rbindlist(out))
}

#' Build one review pack (internal)
#'
#' @param mine The reviewer's samples.
#' @param reviewer Name.
#' @param run_id Detection run.
#' @param val_dir Validation folder with `clips` and `spectrograms`.
#' @param out_dir Folder for the zip.
#' @param labels Species names offered for wrong detections.
#' @param include_site Keep the grid name.
#' @param ffmpeg FFmpeg executable.
#' @param tr Translation function.
#' @param seed Seed of the clip order.
#' @return A one-row data.table.
#' @keywords internal
#' @noRd
pam_build_pack <- function(mine, reviewer, run_id, val_dir, out_dir, labels, include_site, ffmpeg,
                           tr, seed) {
  slug <- pam_reviewer_slug(reviewer)
  pack_id <- sprintf("%s-%s-%s", gsub("[^A-Za-z0-9-]+", "_", run_id), slug, format(Sys.time(), "%Y%m%d%H%M%OS3"))
  pack_id <- gsub(".", "", pack_id, fixed = TRUE)
  name <- paste0("review_", pack_id)
  work <- tempfile("pam_pack_"); root <- file.path(work, name)
  dir.create(file.path(root, "clips"), recursive = TRUE)
  dir.create(file.path(root, "spectrograms"))
  on.exit(unlink(work, recursive = TRUE), add = TRUE)

  # same order for everybody would let neighbours compare; blind to species and score
  mine <- mine[withr::with_seed(seed + nchar(reviewer), sample.int(nrow(mine)))]
  flac <- paste0(tools::file_path_sans_ext(mine$clip_file), ".flac")
  for (i in seq_len(nrow(mine))) {
    r <- pam_ffmpeg_to_file(
      c("-i", shQuote(file.path(val_dir, "clips", mine$clip_file[i])),
        "-map", "0:a", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", "-c:a", "flac"),
      file.path(root, "clips", flac[i]), ffmpeg)
    if (!r$ok) rlang::abort(sprintf("Clip %s could not be packed: %s", mine$clip_file[i], r$message))
  }
  file.copy(file.path(val_dir, "spectrograms", mine$spec_file), file.path(root, "spectrograms"))

  col <- function(cn, default = "") if (cn %in% names(mine)) mine[[cn]] else rep(default, nrow(mine))
  table <- data.table::data.table(
    sample_id = mine$sample_id, scientific_name = mine$scientific_name, common_name = col("common_name"),
    species = col("species"), clip_file = flac, spec_file = mine$spec_file,
    detection_datetime = substr(as.character(col("detection_datetime")), 1L, 19L),
    event_offset_s = mine$event_offset_s, event_end_offset_s = mine$event_end_offset_s)
  if (include_site) table[, grid := as.character(col("grid"))]
  data.table::fwrite(table, file.path(root, "samples.csv"))
  writeLines(enc2utf8(labels), file.path(root, "species.txt"), useBytes = TRUE)
  verdict_file <- sprintf("verdicts_%s.csv", pack_id)
  info <- list(format = "pamline-review-pack", version = 1L, pack_id = pack_id, reviewer = reviewer,
               run_id = run_id, n_clips = nrow(table), created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
               verdict_file = verdict_file)
  jsonlite::write_json(info, file.path(root, "pack.json"), auto_unbox = TRUE, pretty = TRUE)
  pam_write_review_page(table, info, labels, tr, file.path(root, "review.html"))
  writeLines(enc2utf8(c(tr("pack_readme_1", reviewer), "", tr("pack_readme_2"), tr("pack_readme_3"),
                        tr("pack_readme_4", verdict_file), "", tr("pack_readme_5"))),
             file.path(root, "README.txt"), useBytes = TRUE)

  zip_path <- file.path(normalizePath(out_dir, winslash = "/"), paste0(name, ".zip"))
  # flac and png do not get smaller, so do not spend time compressing them
  zip::zip(zip_path, name, root = work, compression_level = 1)
  data.table::data.table(reviewer = reviewer, n_clips = nrow(table), file = zip_path,
                         size_mb = round(file.size(zip_path) / 1e6, 1), pack_id = pack_id)
}

#' Write the browser review page (internal)
#'
#' Browsers do not let a page opened from a folder read other files, so the
#' sample table and species names are placed inside the page.
#' @param table Sample table of the pack.
#' @param info Pack description.
#' @param labels Species names.
#' @param tr Translation function.
#' @param path Output file.
#' @return `path`, invisibly.
#' @keywords internal
#' @noRd
pam_write_review_page <- function(table, info, labels, tr, path) {
  keys <- c("page_title", "title", "who", "progress", "download", "continue", "save_help", "unsaved",
            "loaded", "wrong_file", "clip_no", "window", "whole", "only", "spec_alt", "question",
            "correct", "incorrect", "unsure", "true_species", "true_help", "note", "choose", "all_done",
            "save", "prev", "skip", "keys", "no_audio")
  text <- stats::setNames(lapply(keys, function(k) tr(paste0("web_", k))), keys)
  data <- list(
    pack_id = info$pack_id, reviewer = info$reviewer, verdict_file = info$verdict_file, text = text,
    species = I(as.character(labels)),
    samples = data.frame(
      sample_id = table$sample_id, scientific_name = table$scientific_name, common_name = table$common_name,
      clip_file = table$clip_file, spec_file = table$spec_file, time = table$detection_datetime,
      site = if ("grid" %in% names(table)) table$grid else "",
      from = table$event_offset_s, to = table$event_end_offset_s))
  json <- jsonlite::toJSON(data, auto_unbox = TRUE, digits = 3, na = "string")
  # "<" cannot end the script block or start a tag when written this way
  json <- gsub("<", "\\u003c", enc2utf8(as.character(json)), fixed = TRUE)
  tpl <- readLines(system.file("app", "review", "review.html", package = "pamline"),
                   warn = FALSE, encoding = "UTF-8")
  at <- grep("@@PACK@@", tpl, fixed = TRUE)
  half <- strsplit(tpl[at], "@@PACK@@", fixed = TRUE)[[1L]]
  tpl[at] <- paste0(half[1L], json, half[2L])
  writeLines(tpl, path, useBytes = TRUE)
  invisible(path)
}

#' Open a review pack: extract it if needed and read it (internal)
#'
#' @param pack Path of the zip, or of the extracted folder. A zip is extracted
#'   into a folder beside it; an extracted folder is used again, so a review
#'   can be continued.
#' @return A list for `pam_validation_app()`.
#' @keywords internal
#' @noRd
pam_open_pack <- function(pack) {
  if (!file.exists(pack)) rlang::abort(sprintf("Review pack not found: %s", pack))
  if (!dir.exists(pack)) {
    inside <- utils::unzip(pack, list = TRUE)$Name
    if (!any(basename(inside) == "pack.json") ||
          any(grepl("(^|[/\\\\])\\.\\.([/\\\\]|$)|^[/\\\\]|^[A-Za-z]:", inside))) {
      rlang::abort("This zip file is not a pamline review pack")
    }
    dir <- file.path(dirname(pack), unique(sub("[/\\\\].*$", "", inside[basename(inside) == "pack.json"]))[1L])
    if (!file.exists(file.path(dir, "pack.json"))) utils::unzip(pack, exdir = dirname(pack))
    pack <- dir
  }
  info_path <- file.path(pack, "pack.json")
  info <- if (file.exists(info_path)) jsonlite::read_json(info_path) else list()
  if (!identical(info$format, "pamline-review-pack")) {
    rlang::abort("This folder is not a pamline review pack (no valid pack.json)")
  }
  if (info$version > 1L) rlang::abort("This review pack was made by a newer pamline. Please update pamline.")
  samples <- data.table::fread(file.path(pack, "samples.csv"), encoding = "UTF-8",
                               colClasses = list(character = "detection_datetime"))
  if (!"grid" %in% names(samples)) samples[, grid := ""]
  list(samples = samples, clip_dir = file.path(pack, "clips"), spec_dir = file.path(pack, "spectrograms"),
       results_path = file.path(pack, basename(info$verdict_file)),
       labels = readLines(file.path(pack, "species.txt"), warn = FALSE, encoding = "UTF-8"),
       reviewer = info$reviewer, locked = TRUE, pack_id = info$pack_id, opinions = NULL)
}

#' Bring back the verdicts of review packs
#'
#' Reads the `verdicts_....csv` files that reviewers send back and adds them to
#' each reviewer's own verdict file. The files of other reviewers are never
#' touched. A part of the clips is fine; import the next file when it comes. When
#' a clip was judged twice, the later verdict counts.
#'
#' A file is refused when its pack was not made in this run, when it holds
#' clips or verdicts that do not belong to the pack, or when the samples were drawn
#' again since. Nothing is written unless all files are fine.
#'
#' @param cfg A `pam_config` object.
#' @param files Paths of one or more verdict files.
#' @param run_id Detection run.
#' @return A data.table per reviewer: `n_new` (clips without a verdict before),
#'   `n_changed`, `n_done` and `n_assigned`.
#' @examples
#' \donttest{
#' if (pam_ffmpeg_available() && requireNamespace("zip", quietly = TRUE)) {
#'   ex <- pam_example_project()
#'   res <- suppressMessages(pam_scan_audio(ex$cfg))
#'   new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 4))
#'   who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi")))
#'   out <- suppressMessages(pam_validation_export(ex$cfg))
#'   packs <- suppressMessages(pam_reviewer_pack(ex$cfg))
#'   # the reviewer's file; normally written by the review page or app
#'   asha <- who$sample_id[who$reviewer == "Asha"]
#'   back <- file.path(tempdir(), "verdicts_asha.csv")
#'   utils::write.csv(data.frame(pack_id = packs$pack_id[packs$reviewer == "Asha"], sample_id = asha,
#'                               verdict = "correct", true_species = "", note = "", reviewer = "Asha",
#'                               reviewed_at = "2026-05-01 10:00:00"), back, row.names = FALSE)
#'   suppressMessages(pam_reviewer_import(ex$cfg, back))
#' }
#' }
#' @export
pam_reviewer_import <- function(cfg, files, run_id = cfg$birdnet$run_id) {
  p <- pam_review_paths(cfg, run_id)
  who <- pam_read_assignments(p)
  if (is.null(who)) rlang::abort("This review is not shared. Run pam_validation_assign() first.")
  samples <- data.table::fread(p$samples)
  checked <- lapply(files, function(f) pam_check_verdict_file(f, p, samples))
  all_v <- data.table::rbindlist(checked)
  keep <- c("sample_id", "verdict", "true_species", "note", "reviewer", "reviewed_at")

  out <- data.table::rbindlist(lapply(unique(all_v$reviewer), function(r) {
    path <- pam_reviewer_file(p, r)
    old <- pam_read_verdicts(path)
    new <- all_v[reviewer == r, keep, with = FALSE]
    both <- data.table::rbindlist(list(old, new), use.names = TRUE, fill = TRUE)[, keep, with = FALSE]
    data.table::setorder(both, sample_id, reviewed_at)       # stable: on a tie the imported row is last
    both <- unique(both, by = "sample_id", fromLast = TRUE)
    n_changed <- if (is.null(old)) 0L else {
      j <- merge(old[, .(sample_id, was = verdict, was_sp = true_species)], both, by = "sample_id")
      sum(j$was != j$verdict | j$was_sp != j$true_species)
    }
    pam_write_csv_atomic(both, path)
    mine <- who$sample_id[who$reviewer == r]
    data.table::data.table(reviewer = r, n_new = nrow(both) - NROW(old), n_changed = n_changed,
                           n_done = sum(mine %in% both$sample_id), n_assigned = length(mine))
  }))
  for (i in seq_len(nrow(out))) {
    pam_log("INFO", sprintf("%s: %d new verdicts, %d changed; %d of %d clips reviewed", out$reviewer[i],
                            out$n_new[i], out$n_changed[i], out$n_done[i], out$n_assigned[i]),
            "05_packs", cfg$paths$logs)
  }
  out[]
}

#' Read one returned verdict file and check it against its pack (internal)
#' @param f CSV path.
#' @param p List from `pam_review_paths()`.
#' @param samples Current sample file.
#' @return The verdicts, with the reviewer the pack was made for.
#' @keywords internal
#' @noRd
pam_check_verdict_file <- function(f, p, samples) {
  stop_file <- function(...) rlang::abort(paste0(basename(f), ": ", sprintf(...)))
  if (!file.exists(f)) stop_file("file not found")
  v <- tryCatch(pam_read_verdicts(f), error = function(e) stop_file("cannot be read (%s)", conditionMessage(e)))
  if (!all(c("pack_id", "sample_id", "verdict") %in% names(v))) stop_file("this is not a verdict file of a review pack")
  if (!nrow(v)) stop_file("holds no verdicts yet")
  id <- unique(v$pack_id)
  known <- list.files(p$packs, pattern = "\\.csv$")
  if (length(id) != 1L || !paste0(id, ".csv") %in% known) {
    stop_file("its review pack was not made in this project and run")
  }
  reg <- data.table::fread(file.path(p$packs, paste0(id, ".csv")), colClasses = list(character = c("reviewer", "event_id")),
                           encoding = "UTF-8")
  if (anyNA(v$sample_id) || !all(v$sample_id %in% reg$sample_id)) stop_file("holds clips that were not in its pack")
  bad <- setdiff(v$verdict, c("correct", "incorrect", "unsure"))
  if (length(bad)) stop_file("unknown verdict \"%s\"", bad[1L])
  now <- samples$event_id[match(v$sample_id, samples$sample_id)]
  if (!identical(as.character(now), reg$event_id[match(v$sample_id, reg$sample_id)])) {
    stop_file("the samples were drawn again after this pack was made, so its verdicts belong to other clips")
  }
  v[, reviewer := reg$reviewer[1L]]
  unique(v[, .(sample_id, verdict, true_species, note, reviewer, reviewed_at)], by = "sample_id", fromLast = TRUE)
}
