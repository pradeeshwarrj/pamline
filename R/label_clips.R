#' Look up recording durations by file name (internal)
#'
#' Exact name first, then file name, then file name without extension, all
#' case-insensitive for the last two.
#'
#' @param files Character vector of file names.
#' @param durations Named numeric vector or data frame with `file` and
#'   `duration_s`; or NULL.
#' @return Numeric vector, `NA` where unknown.
#' @keywords internal
#' @noRd
pam_label_dur_lookup <- function(files, durations) {
  out <- rep(NA_real_, length(files))
  if (is.null(durations) || length(files) == 0L) return(out)
  if (is.data.frame(durations)) {
    dn <- as.character(durations[["file"]])
    dv <- as.numeric(durations[["duration_s"]])
  } else {
    dn <- names(durations)
    dv <- as.numeric(durations)
    if (is.null(dn)) stop("`durations` must be named by file.", call. = FALSE)
  }
  files <- as.character(files)
  m <- match(files, dn)
  miss <- is.na(m)
  m[miss] <- match(tolower(pam_label_basename(files[miss])), tolower(pam_label_basename(dn)))
  miss <- is.na(m)
  m[miss] <- match(tolower(pam_label_stem(files[miss])), tolower(pam_label_stem(dn)))
  out[!is.na(m)] <- dv[m[!is.na(m)]]
  out
}

#' Length of the union of intervals (internal)
#' @keywords internal
#' @noRd
pam_label_union_len <- function(s, e) {
  keep <- e > s
  s <- s[keep]
  e <- e[keep]
  if (length(s) == 0L) return(0)
  o <- order(s)
  s <- s[o]
  e <- e[o]
  ce <- cummax(e)
  new <- c(TRUE, s[-1L] > ce[-length(ce)])
  g <- cumsum(new)
  sum(tapply(e, g, max) - tapply(s, g, min))
}

#' Plan clip windows from annotations (no audio)
#'
#' Works out which time windows to cut from each recording, without touching
#' audio. It is the planning step of [pam_label_clips()], exposed so the
#' result can be inspected or tested.
#'
#' **Annotation mode** (default). Annotations of the same species that are
#' less than `merge_gap_s` apart form a group. A group that fits in `clip_s`
#' gets one window of `clip_s` centered on it; at the start or end of a
#' recording the window is shifted inward, so it never runs past the file. A
#' longer group is split into consecutive windows that start every
#' `clip_s - overlap_s` seconds. A window is kept only if at least
#' `min_overlap_s` seconds of the species' annotations lie inside it (for
#' annotations shorter than that, their own length). A recording shorter than
#' `clip_s` gets one window per species, from 0 to `clip_s`, marked
#' `padded = TRUE`: the clip cutter fills the missing part with silence.
#'
#' **Tile mode**. Only recordings listed in `complete_files` (recordings in
#' which every sound of interest is annotated) are cut, into consecutive
#' segments of `clip_s`. A final segment shorter than `clip_s` is dropped
#' unless `keep_last = TRUE` (then it is padded). A segment gets the class of
#' every species whose annotations overlap it by `min_overlap_s`. Segments
#' with no species are not returned; use `noise` for background clips.
#'
#' **Several species.** Windows are planned per species, so a stretch with
#' two species gives a window for each (`multi_species = "each"`). With
#' `"skip"`, any window in which another species is also present is dropped.
#'
#' **Noise.** With `noise = "per_file"`, up to `noise_per_file` random windows
#' per complete recording that stay at least `noise_margin_s` away from every
#' annotation (of any species) are returned with class `"noise"`. The choice is
#' reproducible with `seed`.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param tbl An annotation table, see [pam_label_table()].
#' @param durations Recording lengths in seconds: a named numeric vector
#'   (names are file names) or a data frame with `file` and `duration_s`.
#' @param mode `"annotation"` (default) or `"tile"`.
#' @param clip_s Clip length in seconds.
#' @param merge_gap_s Same-species annotations closer than this are grouped.
#' @param min_overlap_s Minimum annotated seconds inside a window.
#' @param overlap_s Overlap between consecutive windows of a long group (or
#'   tile segments). Must be less than `clip_s`.
#' @param keep_last Tile mode: keep a short final segment (padded).
#' @param multi_species `"each"` (default) or `"skip"`, see Details.
#' @param noise `"none"` (default) or `"per_file"`.
#' @param noise_per_file Noise windows per complete recording.
#' @param noise_margin_s Distance noise windows keep from annotations.
#' @param complete_files Names of fully annotated recordings (matched like
#'   annotation file names: case-insensitive, extension optional).
#' @param seed Random seed for noise windows.
#' @param species Optional species names (common or scientific): only these
#'   get event windows. Other annotations still keep noise windows away and
#'   count for `multi_species = "skip"`.
#' @return A data.table with `file`, `clip_start_s`, `clip_end_s`,
#'   `class_species` (common name, else scientific), `common_name`,
#'   `scientific_name`, `annotation_ids` (`;`-separated), `overlap_s`
#'   (annotated seconds inside the window), `padded` and `kind` (`"event"` or
#'   `"noise"`). `clip_end_s - clip_start_s` is always `clip_s`.
#' @seealso [pam_label_clips()]
#' @examples
#' tbl <- pam_label_table(data.frame(
#'   file = "rec1.wav", start_s = c(10, 11, 40), end_s = c(10.8, 12, 41),
#'   common_name = c("Great Tit", "Great Tit", "Blackbird")
#' ))
#' pam_label_windows(tbl, durations = c(rec1.wav = 60))
#' pam_label_windows(tbl, durations = c(rec1.wav = 60), mode = "tile",
#'                   complete_files = "rec1.wav")
#' @export
pam_label_windows <- function(tbl, durations, mode = c("annotation", "tile"),
                              clip_s = 3, merge_gap_s = 1, min_overlap_s = 1,
                              overlap_s = 0, keep_last = FALSE,
                              multi_species = c("each", "skip"),
                              noise = c("none", "per_file"), noise_per_file = 1,
                              noise_margin_s = 1, complete_files = NULL, seed = 1,
                              species = NULL) {
  mode <- match.arg(mode)
  multi_species <- match.arg(multi_species)
  noise <- match.arg(noise)
  num1 <- function(x, nm, lo) {
    if (!is.numeric(x) || length(x) != 1L || is.na(x) || x < lo) {
      stop("`", nm, "` must be a single number >= ", lo, ".", call. = FALSE)
    }
  }
  num1(clip_s, "clip_s", 0.01)
  num1(merge_gap_s, "merge_gap_s", 0)
  num1(min_overlap_s, "min_overlap_s", 0)
  num1(overlap_s, "overlap_s", 0)
  num1(noise_per_file, "noise_per_file", 0)
  num1(noise_margin_s, "noise_margin_s", 0)
  if (overlap_s >= clip_s) stop("`overlap_s` must be less than `clip_s`.", call. = FALSE)
  step <- clip_s - overlap_s
  eps <- 1e-9

  tbl <- pam_label_table(tbl)
  ok <- !is.na(tbl$file) & !is.na(tbl$start_s) & !is.na(tbl$end_s) &
    tbl$end_s > tbl$start_s & tbl$start_s >= 0
  b <- tbl[ok]
  sp_key <- tolower(trimws(paste(ifelse(is.na(b$common_name), "", b$common_name),
                                 ifelse(is.na(b$scientific_name), "", b$scientific_name),
                                 sep = "|")))
  sp_key[sp_key == "|"] <- NA_character_
  b_species_ok <- rep(TRUE, nrow(b))
  if (!is.null(species)) {
    known <- tolower(trimws(as.character(species)))
    b_species_ok <- (!is.na(b$common_name) & tolower(b$common_name) %in% known) |
      (!is.na(b$scientific_name) & tolower(b$scientific_name) %in% known)
  }

  cf <- if (is.null(complete_files)) character() else as.character(complete_files)
  is_complete <- function(f) {
    tolower(pam_label_basename(f)) %in% tolower(pam_label_basename(cf)) |
      tolower(pam_label_stem(f)) %in% tolower(pam_label_stem(cf))
  }
  files <- unique(b$file)
  extra <- cf[!pam_label_is_complete_in(cf, files)]
  all_files <- sort(unique(c(files, extra)))

  empty <- data.table::data.table(
    file = character(), clip_start_s = numeric(), clip_end_s = numeric(),
    class_species = character(), common_name = character(),
    scientific_name = character(), annotation_ids = character(),
    overlap_s = numeric(), padded = logical(), kind = character())
  acc <- new.env(parent = emptyenv())
  acc$out <- list()
  push <- function(x) {
    acc$out[[length(acc$out) + 1L]] <- x
    invisible(NULL)
  }

  withr::with_seed(seed, {
    for (f in all_files) {
      dur <- pam_label_dur_lookup(f, durations)
      dur_known <- is.finite(dur)
      fb <- which(b$file == f)
      bs <- b$start_s[fb]
      be <- b$end_s[fb]
      if (dur_known) be <- pmin(be, dur)
      valid <- be > bs
      fb <- fb[valid]
      bs <- bs[valid]
      be <- be[valid]
      key <- sp_key[fb]
      ids <- b$id[fb]
      cm <- b$common_name[fb]
      sc <- b$scientific_name[fb]
      want <- b_species_ok[fb]
      complete <- is_complete(f)

      # annotated seconds of one species key inside a window, and the
      # boxes involved
      sp_overlap <- function(k, ws, we) {
        i <- which(key == k)
        ov <- pmax(0, pmin(be[i], we) - pmax(bs[i], ws))
        hit <- ov > eps
        if (!any(hit)) return(list(overlap = 0, ids = character(), need = Inf))
        list(overlap = pam_label_union_len(pmax(bs[i][hit], ws), pmin(be[i][hit], we)),
             ids = ids[i][hit],
             need = min(min_overlap_s, max(be[i][hit] - bs[i][hit])))
      }
      species_keys <- unique(key[!is.na(key)])
      mk_names <- function(k) {
        i <- which(key == k)
        list(cn = cm[i][which(!is.na(cm[i]))[1L]], sn = sc[i][which(!is.na(sc[i]))[1L]])
      }
      other_present <- function(k, ws, we) {
        for (k2 in setdiff(species_keys, k)) {
          o <- sp_overlap(k2, ws, we)
          if (o$overlap > 0 && o$overlap >= o$need - eps) return(TRUE)
        }
        FALSE
      }
      emit <- function(k, ws, padded) {
        we <- ws + clip_s
        o <- sp_overlap(k, ws, we)
        if (o$overlap <= 0 || o$overlap < o$need - eps) return(NULL)
        if (multi_species == "skip" && other_present(k, ws, we)) return(NULL)
        nm <- mk_names(k)
        data.table::data.table(
          file = f, clip_start_s = ws, clip_end_s = we,
          class_species = if (!is.na(nm$cn)) nm$cn else nm$sn,
          common_name = nm$cn, scientific_name = nm$sn,
          annotation_ids = paste(unique(o$ids), collapse = ";"),
          overlap_s = o$overlap, padded = padded, kind = "event")
      }

      if (mode == "annotation") {
        for (k in unique(key[!is.na(key) & want])) {
          i <- which(key == k)
          o <- order(bs[i])
          s <- bs[i][o]
          e <- be[i][o]
          if (dur_known && dur < clip_s - eps) {
            r <- emit(k, 0, TRUE)
            if (!is.null(r)) push(r)
            next
          }
          grp <- cumsum(c(TRUE, s[-1L] - cummax(e)[-length(e)] >= merge_gap_s))
          starts <- numeric()
          for (g in unique(grp)) {
            gs <- min(s[grp == g])
            ge <- max(e[grp == g])
            if (ge - gs <= clip_s + eps) {
              starts <- c(starts, (gs + ge) / 2 - clip_s / 2)
            } else {
              starts <- c(starts, seq(gs, ge - eps, by = step))
            }
          }
          starts <- pmax(starts, 0)
          if (dur_known) starts <- pmax(pmin(starts, dur - clip_s), 0)
          starts <- unique(round(starts, 6))
          for (ws in starts) {
            r <- emit(k, ws, FALSE)
            if (!is.null(r)) push(r)
          }
        }
      } else if (complete && dur_known) {
        if (dur >= clip_s - eps) {
          starts <- seq(0, dur - clip_s + eps, by = step)
        } else {
          starts <- numeric()
        }
        if (keep_last) {
          nxt <- if (length(starts)) max(starts) + step else 0
          if (nxt < dur - eps && !(length(starts) && max(starts) + clip_s >= dur - eps)) {
            starts <- c(starts, nxt)
          }
        }
        for (ws in starts) {
          padded <- ws + clip_s > dur + eps
          for (k in unique(key[!is.na(key) & want])) {
            r <- emit(k, ws, padded)
            if (!is.null(r)) push(r)
          }
        }
      }

      if (noise == "per_file" && complete && dur_known && noise_per_file > 0 &&
          dur >= clip_s - eps) {
        chosen <- numeric()
        tries <- 0L
        while (length(chosen) < noise_per_file && tries < 500L) {
          tries <- tries + 1L
          ws <- stats::runif(1L, 0, max(dur - clip_s, 0))
          we <- ws + clip_s
          clear <- !any(bs < we + noise_margin_s & be > ws - noise_margin_s)
          apart <- !any(abs(chosen - ws) < clip_s)
          if (clear && apart) chosen <- c(chosen, ws)
        }
        for (ws in sort(chosen)) {
          push(data.table::data.table(
            file = f, clip_start_s = ws, clip_end_s = ws + clip_s,
            class_species = "noise", common_name = NA_character_,
            scientific_name = NA_character_, annotation_ids = NA_character_,
            overlap_s = 0, padded = FALSE, kind = "noise"))
        }
      }
    }
  })
  if (length(acc$out) == 0L) return(empty)
  res <- data.table::rbindlist(acc$out)
  res <- res[order(res$file, res$clip_start_s, res$class_species)]
  res[]
}

#' Which complete-file names match a set of files (internal)
#' @keywords internal
#' @noRd
pam_label_is_complete_in <- function(cf, files) {
  tolower(pam_label_basename(cf)) %in% tolower(pam_label_basename(files)) |
    tolower(pam_label_stem(cf)) %in% tolower(pam_label_stem(files))
}

#' Make a file-name-safe recording stem (internal)
#' @keywords internal
#' @noRd
pam_label_clip_stem <- function(file) {
  s <- pam_label_stem(file)
  s <- gsub("[<>:\"|?*[:cntrl:]]", "_", s)
  s <- sub("[. ]+$", "", s)
  s[!nzchar(s)] <- "recording"
  substr(s, 1L, 80L)
}

#' Cut labeled clips for BirdNET training
#'
#' Turns annotation tables and their recordings into a training folder: each
#' annotated sound is cut to a fixed-length clip and saved in a folder named
#' after its species, the layout `birdnet-train` and
#' [pam_birdnet_train_train()] expect. Original recordings are only read.
#'
#' Windows are planned by [pam_label_windows()] (see there for the window
#' rules, `mode`, noise and several-species handling). Clips are written
#' straight into one sub-folder per label:
#' `<out_dir>/<label>/<recording>_<start_ms>_<id8>.<ext>`. The label is the
#' text of the table's species/label column (common name, or scientific name
#' where there is only that), exactly as written, only trimmed and made safe
#' as a folder name on Windows (illegal characters become `_`, trailing dots
#' and spaces are removed, reserved names such as `CON` get a trailing `_`,
#' at most 100 characters). Different spellings give different folders. On
#' Windows and macOS, names that differ only in capitals are the same folder.
#' Noise windows go to a folder called `noise`. With `test_fraction > 0`, that
#' share of the recordings (chosen at random, whole recordings only) goes to
#' `test_dir` instead, in the same one-folder-per-label layout, so no
#' recording is in both sets; this needs at least two recordings. A manifest
#' `<out_dir>/clips_manifest.csv` lists every clip with its source and times.
#' The folder `out_dir` can be given directly to `birdnet-train` or
#' [pam_birdnet_train_prepare()]; the manifest is a file, not a class folder.
#'
#' Rows are skipped, and listed in `skipped`, when the file name, the times or
#' the species name is missing, when the recording cannot be found in
#' `audio_dir` or read, or when the annotation starts after the end of the
#' recording.
#'
#' Clips of WAV recordings are cut sample-exactly. For flac, mp3, ogg and m4a
#' the audio is decoded with av and trimmed afterwards; seeking in compressed
#' audio is only accurate to tens of milliseconds, so those clips can be off by
#' that much. Output is 16-bit; stereo is mixed to mono unless `mono = FALSE`.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param annotations An annotation table (see [pam_label_table()]) or the path
#'   of an annotation file, read with [pam_label_read()].
#' @param audio_dir Folder with the recordings (searched recursively; names are
#'   matched case-insensitively, extension optional). `NULL`: the `file`
#'   column must hold paths that exist.
#' @param out_dir Output folder (created): one sub-folder per label goes here.
#' @param mode,clip_s,merge_gap_s,min_overlap_s,overlap_s,keep_last,multi_species,noise,noise_per_file,noise_margin_s,complete_files,seed
#'   See [pam_label_windows()].
#' @param class_name How folders are named: `"label"` (default), the label
#'   text of the table as written; or, built from the two name columns with
#'   [pam_label_class_name()], `"scientific_common"`, `"scientific"` or
#'   `"common"`.
#' @param species Optional species names (common or scientific): cut only
#'   these.
#' @param test_fraction Share of recordings (0 to 0.9) to put in `test_dir`.
#' @param test_dir Folder for the held-out recordings. Default:
#'   `out_dir` with `_test` added to its name.
#' @param format `"wav"` (default) or `"flac"`.
#' @param sample_rate Output sample rate; `NULL` keeps each recording's own.
#' @param mono Mix to one channel (default).
#' @param on_existing What to do with a clip that already exists: `"skip"`
#'   (default, keeps it), `"overwrite"`, or `"replace"`, which first deletes
#'   the clips that the existing manifest lists for the recordings being cut
#'   again (and nothing else) and then cuts them anew.
#' @param dry_run If `TRUE`, return the plan and write nothing.
#' @param quiet If `TRUE`, no progress messages.
#' @return Invisibly, a list with `clips` (data.table, one row per planned
#'   clip with its `clip` path (`<label>/<file>`, relative to `out_dir`, or to
#'   `test_dir` where `set` is `"test"`), `set`, `class`,
#'   `source_file`, times, `annotation_ids`, `overlap_s`, `padded`, `created`
#'   and `status`: `"created"`, `"existing"` or `"failed"`), `summary` (clips
#'   per class and set), `skipped` (data.table with the annotation `row` and
#'   the `reason`), `train_check` (the result of
#'   [pam_birdnet_train_prepare()] on `out_dir`, `NULL` for a dry
#'   run), `out_dir` and `test_dir`.
#' @seealso [pam_label_windows()], [pam_label_read()],
#'   [pam_birdnet_train_prepare()], [pam_train_app()]
#' @examples
#' dir <- file.path(tempdir(), "clips_demo")
#' dir.create(file.path(dir, "audio"), recursive = TRUE, showWarnings = FALSE)
#' sr <- 16000
#' tone <- tuneR::Wave(left = round(8000 * sin(2 * pi * 2000 * (1:(sr * 20)) / sr)),
#'                     samp.rate = sr, bit = 16)
#' tuneR::writeWave(tone, file.path(dir, "audio", "rec1.wav"))
#' ann <- pam_label_table(data.frame(
#'   file = "rec1.wav", start_s = c(5, 12), end_s = c(6, 13),
#'   common_name = "Great Tit", scientific_name = "Parus major"
#' ))
#' res <- pam_label_clips(ann, audio_dir = file.path(dir, "audio"),
#'                        out_dir = file.path(dir, "training"), quiet = TRUE)
#' res$summary
#' list.files(file.path(dir, "training"), recursive = TRUE)
#' @export
pam_label_clips <- function(annotations, audio_dir = NULL, out_dir,
                            mode = c("annotation", "tile"), clip_s = 3,
                            merge_gap_s = 1, min_overlap_s = 1, overlap_s = 0,
                            keep_last = FALSE,
                            class_name = c("label", "scientific_common", "scientific", "common"),
                            species = NULL,
                            multi_species = c("each", "skip"),
                            noise = c("none", "per_file"), noise_per_file = 1,
                            noise_margin_s = 1, complete_files = NULL,
                            test_fraction = 0, test_dir = NULL, seed = 1,
                            format = c("wav", "flac"),
                            sample_rate = NULL, mono = TRUE,
                            on_existing = c("skip", "overwrite", "replace"),
                            dry_run = FALSE, quiet = FALSE) {
  mode <- match.arg(mode)
  class_name <- match.arg(class_name)
  multi_species <- match.arg(multi_species)
  noise <- match.arg(noise)
  format <- match.arg(format)
  on_existing <- match.arg(on_existing)
  if (missing(out_dir) || !is.character(out_dir) || length(out_dir) != 1L) {
    stop("`out_dir` must be a folder path.", call. = FALSE)
  }
  if (!is.numeric(test_fraction) || length(test_fraction) != 1L || is.na(test_fraction) ||
      test_fraction < 0 || test_fraction > 0.9) {
    stop("`test_fraction` must be a number from 0 to 0.9.", call. = FALSE)
  }
  log <- function(level, msg) pam_log(level, msg, stage = "label_clips", echo = !quiet)
  if (is.null(test_dir)) test_dir <- paste0(sub("[/\\\\]+$", "", out_dir), "_test")

  tbl <- if (is.character(annotations) && length(annotations) == 1L) {
    pam_label_read(annotations, audio_dir = audio_dir)
  } else {
    pam_label_table(annotations)
  }
  n <- nrow(tbl)
  reason <- rep(NA_character_, n)
  set_reason <- function(reason, rows, txt) {
    rows <- rows[is.na(reason[rows])]
    reason[rows] <- txt
    reason
  }

  reason <- set_reason(reason, which(is.na(tbl$file)), "missing file name")
  bad_time <- is.na(tbl$start_s) | is.na(tbl$end_s) | tbl$start_s < 0 | tbl$end_s <= tbl$start_s
  reason <- set_reason(reason, which(bad_time), "invalid start or end time")
  reason <- set_reason(reason, which(is.na(tbl$common_name) & is.na(tbl$scientific_name)),
                       "no species name")

  idx <- if (!is.null(audio_dir)) pam_label_audio_index(audio_dir) else NULL
  resolve <- function(files) {
    full <- rep(NA_character_, length(files))
    if (!is.null(idx)) {
      m <- pam_label_match_audio(files, idx)
      full[!is.na(m)] <- file.path(audio_dir, m[!is.na(m)])
    } else {
      ex <- !is.na(files) & file.exists(files)
      full[ex] <- files[ex]
    }
    full
  }
  cf <- if (is.null(complete_files)) character() else as.character(complete_files)
  uf <- unique(c(tbl$file[is.na(reason)], cf))
  uf <- uf[!is.na(uf)]
  full <- stats::setNames(resolve(uf), uf)
  dur <- stats::setNames(rep(NA_real_, length(uf)), uf)
  why <- stats::setNames(rep(NA_character_, length(uf)), uf)
  for (f in uf) {
    if (is.na(full[[f]])) {
      why[[f]] <- "audio file not found"
    } else {
      d <- pam_label_audio_duration(full[[f]])
      if (is.na(d)) why[[f]] <- paste0("cannot read audio file (", attr(d, "reason"), ")") else dur[[f]] <- d
    }
  }
  rows_bad <- which(is.na(reason) & !is.na(tbl$file) & !is.na(why[tbl$file]))
  for (r in rows_bad) reason[r] <- why[[tbl$file[r]]]
  past_end <- which(is.na(reason) & tbl$start_s >= dur[tbl$file])
  reason <- set_reason(reason, past_end, "annotation starts after the end of the recording")

  # annotations of unusable rows still keep noise away; pass all time-valid
  # rows for the recordings that can be read
  ctx <- tbl[is.na(reason) | reason %in% c("no species name",
                                          "annotation starts after the end of the recording")]
  ctx <- ctx[!is.na(ctx$file) & !is.na(dur[ctx$file])]
  w <- pam_label_windows(ctx, durations = dur[!is.na(dur)], mode = mode, clip_s = clip_s,
                         merge_gap_s = merge_gap_s, min_overlap_s = min_overlap_s,
                         overlap_s = overlap_s, keep_last = keep_last,
                         multi_species = multi_species, noise = noise,
                         noise_per_file = noise_per_file, noise_margin_s = noise_margin_s,
                         complete_files = cf, seed = seed, species = species)
  skipped <- data.table::data.table(row = which(!is.na(reason)), reason = reason[!is.na(reason)])
  if (nrow(skipped) > 0L) {
    log("WARN", sprintf("%d annotation row(s) skipped: %s", nrow(skipped),
                        paste(sprintf("%s (%d)", names(table(skipped$reason)), as.integer(table(skipped$reason))),
                              collapse = "; ")))
  }

  ext <- format
  plan <- w
  label_text <- ifelse(!is.na(plan$common_name) & nzchar(trimws(plan$common_name)),
                       plan$common_name, plan$scientific_name)
  folder <- if (class_name == "label") {
    pam_label_safe_name(label_text)
  } else {
    pam_label_class_name(plan$common_name, plan$scientific_name, style = class_name)
  }
  plan$class <- ifelse(plan$kind == "noise", "noise", folder)
  plan <- plan[!is.na(plan$class)]
  recs <- unique(plan$file)
  plan$set <- "train"
  if (test_fraction > 0) {
    if (length(recs) < 2L) {
      log("WARN", "test_fraction ignored: fewer than two recordings")
    } else {
      n_test <- min(length(recs) - 1L, max(1L, round(test_fraction * length(recs))))
      test_recs <- withr::with_seed(seed, sample(sort(recs), n_test))
      plan$set[plan$file %in% test_recs] <- "test"
    }
  }
  stem <- pam_label_clip_stem(plan$file)
  start_ms <- as.integer(round(plan$clip_start_s * 1000))
  id8 <- substr(pam_label_hash(paste(plan$class, plan$file, plan$clip_start_s, plan$annotation_ids)), 1L, 8L)
  plan$clip <- file.path(plan$class, sprintf("%s_%d_%s.%s", stem, start_ms, id8, ext))
  plan$root <- ifelse(plan$set == "test", test_dir, out_dir)
  plan$source_file <- plan$file
  plan$created <- NA_character_
  plan$status <- NA_character_

  keep_cols <- c("clip", "set", "class", "source_file", "clip_start_s", "clip_end_s",
                 "annotation_ids", "overlap_s", "padded", "created", "status")
  summarise <- function(p) {
    if (nrow(p) == 0L) {
      return(data.table::data.table(class = character(), set = character(), n_clips = integer()))
    }
    s <- p[, list(n_clips = .N), by = c("class", "set")]
    s[order(s$set, s$class)][]
  }
  log("INFO", sprintf("%d clip window(s) planned in %d recording(s)", nrow(plan), length(recs)))

  if (dry_run) {
    return(invisible(list(clips = plan[, keep_cols, with = FALSE], summary = summarise(plan),
                          skipped = skipped, train_check = NULL, out_dir = out_dir,
                          test_dir = test_dir)))
  }

  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  man_path <- file.path(out_dir, "clips_manifest.csv")
  old <- if (file.exists(man_path)) data.table::fread(man_path, colClasses = "character") else NULL

  if (on_existing == "replace" && !is.null(old) && nrow(old) > 0L) {
    sel <- old$source_file %in% recs
    gone <- old$clip[sel]
    gp <- file.path(ifelse(old$set[sel] == "test", test_dir, out_dir), gone)
    gp <- gp[!grepl("..", gone, fixed = TRUE)]
    unlink(gp[file.exists(gp)])
    log("INFO", sprintf("replace: removed %d earlier clip(s) listed in the manifest", length(gp)))
  }

  for (i in seq_len(nrow(plan))) {
    path <- file.path(plan$root[i], plan$clip[i])
    if (file.exists(path) && on_existing != "overwrite") {
      plan$status[i] <- "existing"
      plan$created[i] <- format(file.info(path)$mtime, "%Y-%m-%dT%H:%M:%S")
      next
    }
    res <- tryCatch({
      seg <- pam_label_read_segment(full[[plan$file[i]]], plan$clip_start_s[i], plan$clip_end_s[i],
                                    mono = mono, sample_rate = sample_rate)
      pam_label_write_segment(seg, path, format)
      "created"
    }, error = function(e) paste0("failed: ", conditionMessage(e)))
    if (identical(res, "created")) {
      plan$status[i] <- "created"
      plan$created[i] <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S")
    } else {
      plan$status[i] <- "failed"
      log("ERROR", sprintf("%s at %.2f s: %s", plan$file[i], plan$clip_start_s[i], res))
    }
  }

  done <- plan[plan$status %in% c("created", "existing"), keep_cols, with = FALSE]
  man <- done[, setdiff(keep_cols, "status"), with = FALSE]
  if (!is.null(old) && nrow(old) > 0L) {
    old_root <- ifelse(old$set == "test", test_dir, out_dir)
    prev <- old[!(paste(old$set, old$clip) %in% paste(man$set, man$clip)) &
                  file.exists(file.path(old_root, old$clip))]
    prev <- prev[, intersect(names(man), names(prev)), with = FALSE]
    man <- data.table::rbindlist(list(prev, man), use.names = TRUE, fill = TRUE)
  }
  data.table::fwrite(man, man_path)

  train_check <- if (length(list.dirs(out_dir, recursive = FALSE)) > 0L) {
    tryCatch(pam_birdnet_train_prepare(out_dir, quiet = TRUE), error = function(e) NULL)
  } else NULL
  n_ok <- sum(plan$status == "created")
  log("INFO", sprintf("%d clip(s) created, %d already existed, %d failed; manifest: %s",
                      n_ok, sum(plan$status == "existing"), sum(plan$status == "failed"), man_path))
  invisible(list(clips = plan[, keep_cols, with = FALSE], summary = summarise(plan),
                 skipped = skipped, train_check = train_check, out_dir = out_dir,
                 test_dir = test_dir))
}

#' Folder-safe version of a label, exactly as written (internal)
#'
#' Trims spaces, replaces illegal characters and control characters with `_`,
#' drops trailing dots and spaces, adds `_` to reserved Windows names and cuts
#' to `max_chars`. Unlike `pam_label_class_name()` it keeps underscores, spaces
#' and capitals as they are.
#'
#' @param x Character vector.
#' @param max_chars Maximum length.
#' @return Character vector, `NA` where nothing is left.
#' @keywords internal
#' @noRd
pam_label_safe_name <- function(x, max_chars = 100) {
  x <- trimws(as.character(x))
  x <- gsub("[[:cntrl:]]", "_", x)
  x <- gsub("[<>:\"/\\\\|?*]", "_", x)
  x <- substr(x, 1L, max_chars)
  x <- sub("[. ]+$", "", x)
  x[!is.na(x) & !nzchar(x)] <- NA_character_
  r <- !is.na(x) & grepl("^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\\..*)?$", x, ignore.case = TRUE)
  x[r] <- paste0(x[r], "_")
  x
}
