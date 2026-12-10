#' Annotation table: columns and constructors
#'
#' Every annotation workflow in pamline (Raven selection tables, Audacity
#' label tracks, generic spreadsheets) is converted into one canonical table
#' with the columns returned by `pam_label_columns()`. One row is one labeled
#' sound: a time span in seconds (`start_s`, `end_s`) in a recording (`file`),
#' optionally bounded in frequency (`low_hz`, `high_hz`), with the species
#' and descriptive fields.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @return `pam_label_columns()` returns the canonical column names, in order.
#' @examples
#' pam_label_columns()
#' @export
pam_label_columns <- function() {
  c("file", "start_s", "end_s", "low_hz", "high_hz", "common_name",
    "scientific_name", "sound_type", "sex", "life_stage", "confidence",
    "notes", "source", "annotator", "created", "id")
}

#' Numeric canonical columns (internal)
#' @keywords internal
#' @noRd
pam_label_num_cols <- function() {
  c("start_s", "end_s", "low_hz", "high_hz", "confidence")
}

#' Stable hash of strings (internal)
#'
#' Two polynomial hashes modulo a prime below 2^31, joined as 16 hex digits.
#' Deterministic across sessions and platforms; not for security.
#'
#' @param x Character vector.
#' @return Character vector of 16 hex digits.
#' @keywords internal
#' @noRd
pam_label_hash <- function(x) {
  m <- 2147483647
  vapply(x, function(s) {
    cp <- utf8ToInt(enc2utf8(s))
    if (length(cp) == 0L) cp <- 0L
    h1 <- 5381
    h2 <- 52711
    for (c in cp) {
      h1 <- (h1 * 33 + c) %% m
      h2 <- (h2 * 131 + c + 7) %% m
    }
    sprintf("%08x%08x", as.integer(h1), as.integer(h2))
  }, character(1), USE.NAMES = FALSE)
}

#' Make annotation ids (internal)
#'
#' Existing non-missing ids are kept. Missing ids are derived from the file,
#' times, frequencies and species, so the same annotation always gets the same
#' id. Identical rows get a numeric suffix to stay unique.
#'
#' @param dt Canonical annotation table.
#' @return Character vector of ids.
#' @keywords internal
#' @noRd
pam_label_make_ids <- function(dt) {
  id <- as.character(dt[["id"]])
  need <- is.na(id) | !nzchar(id)
  if (any(need)) {
    f <- function(x) ifelse(is.na(x), "", sprintf("%.6f", x))
    key <- paste(ifelse(is.na(dt[["file"]]), "", dt[["file"]]),
                 f(dt[["start_s"]]), f(dt[["end_s"]]), f(dt[["low_hz"]]),
                 f(dt[["high_hz"]]),
                 ifelse(is.na(dt[["common_name"]]), "", dt[["common_name"]]),
                 ifelse(is.na(dt[["scientific_name"]]), "", dt[["scientific_name"]]),
                 sep = "|")
    id[need] <- pam_label_hash(key[need])
  }
  dup <- stats::ave(seq_along(id), id, FUN = seq_along)
  id <- ifelse(dup > 1L, paste0(id, "-", dup), id)
  id
}

#' Build a canonical annotation table
#'
#' Coerces a data frame (or nothing) into the canonical annotation table used
#' throughout the label tools: missing columns are filled with `NA`, column
#' types are fixed, columns are put in canonical order and every row gets a
#' stable `id`. Columns that are not part of the canonical set are kept after
#' the canonical ones. Values that cannot be converted to numbers become `NA`
#' (the file readers, `pam_label_read()`, report them instead).
#'
#' Ids that are already present are kept. New ids are a hash of the file,
#' times, frequencies and species names, so re-importing the same annotations
#' gives the same ids and `pam_label_merge()` can recognize them.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param x A data frame or data.table, or `NULL` for an empty table.
#' @return A [data.table::data.table] with the columns of
#'   `pam_label_columns()` followed by any extra columns.
#' @seealso [pam_label_check()], [pam_label_read()]
#' @examples
#' tbl <- pam_label_table(data.frame(
#'   file = "rec1.wav", start_s = c(1, 5), end_s = c(2.5, 6),
#'   low_hz = 2000, high_hz = 6000, common_name = "Common Chaffinch"
#' ))
#' tbl[, c("file", "start_s", "end_s", "common_name", "id")]
#' pam_label_table()
#' @export
pam_label_table <- function(x = NULL) {
  cols <- pam_label_columns()
  if (is.null(x)) x <- data.table::data.table()
  if (!is.data.frame(x)) stop("`x` must be a data frame or NULL.", call. = FALSE)
  dt <- data.table::copy(data.table::as.data.table(x))
  n <- nrow(dt)
  num <- pam_label_num_cols()
  for (cn in cols) {
    v <- if (cn %in% names(dt)) dt[[cn]] else rep(NA, n)
    if (is.factor(v)) v <- as.character(v)
    if (cn %in% num) {
      v <- if (is.numeric(v)) as.numeric(v) else suppressWarnings(as.numeric(as.character(v)))
    } else {
      v <- as.character(v)
    }
    data.table::set(dt, j = cn, value = v)
  }
  for (cn in c("file", "common_name", "scientific_name")) {
    v <- trimws(dt[[cn]])
    v[!is.na(v) & !nzchar(v)] <- NA_character_
    data.table::set(dt, j = cn, value = v)
  }
  data.table::set(dt, j = "id", value = pam_label_make_ids(dt))
  extra <- setdiff(names(dt), cols)
  data.table::setcolorder(dt, c(cols, extra))
  dt[]
}

#' Basename that also understands Windows separators (internal)
#' @keywords internal
#' @noRd
pam_label_basename <- function(x) {
  x <- as.character(x)
  out <- sub("^.*[/\\\\]", "", x)
  out[is.na(x)] <- NA_character_
  out
}

#' Strip a supported audio extension (internal)
#' @keywords internal
#' @noRd
pam_label_stem <- function(x) {
  sub(paste0("\\.(", paste(pam_label_audio_exts(), collapse = "|"), ")$"), "",
      pam_label_basename(x), ignore.case = TRUE)
}

#' Index the audio files in a folder (internal)
#'
#' @param audio_dir Folder with audio files (searched recursively).
#' @return A data.table with `rel` (path relative to `audio_dir`, forward
#'   slashes), `name` (lower-case file name) and `stem` (lower-case file name
#'   without extension).
#' @keywords internal
#' @noRd
pam_label_audio_index <- function(audio_dir) {
  if (!dir.exists(audio_dir)) {
    stop("`audio_dir` does not exist: ", audio_dir, call. = FALSE)
  }
  rel <- list.files(audio_dir, pattern = pam_label_audio_pattern(), recursive = TRUE,
                    ignore.case = TRUE)
  rel <- sort(rel)
  data.table::data.table(rel = rel, name = tolower(basename(rel)),
                         stem = tolower(pam_label_stem(rel)))
}

#' Match annotation file names to indexed audio files (internal)
#'
#' Matching is case-insensitive and ignores the extension: a name is first
#' compared with the full file names, then with the names without extension.
#' A name that includes a folder is tried as a relative path first.
#'
#' @param files Character vector of file names from the annotation table.
#' @param idx Result of `pam_label_audio_index()`.
#' @return Character vector of relative audio paths, `NA` where no match.
#' @keywords internal
#' @noRd
pam_label_match_audio <- function(files, idx) {
  files <- as.character(files)
  out <- rep(NA_character_, length(files))
  ok <- which(!is.na(files))
  if (length(ok) == 0L || nrow(idx) == 0L) return(out)
  rel_l <- tolower(idx$rel)
  for (i in ok) {
    f <- gsub("\\\\", "/", files[i])
    hit <- match(tolower(f), rel_l)
    if (is.na(hit)) hit <- match(tolower(basename(f)), idx$name)
    if (is.na(hit)) hit <- match(tolower(pam_label_stem(f)), idx$stem)
    if (!is.na(hit)) out[i] <- idx$rel[hit]
  }
  out
}

#' Check an annotation table
#'
#' Looks for problems that would give wrong clips or training data and
#' returns them as a table. Nothing is changed.
#'
#' The checks are: a missing file name or missing times (`ERROR`); start not
#' before end (`ERROR`); low frequency not below high frequency (`ERROR`);
#' negative times or frequencies (`ERROR`); a file that is not in `audio_dir`
#' (`ERROR`); a box that runs past the end of the recording, from `durations`
#' (`ERROR`); a species that is not in `species` (`WARN`); and audio files in
#' `audio_dir` that have no annotation at all (`INFO`). File names are
#' matched to audio case-insensitively and without the extension.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param tbl An annotation table, see [pam_label_table()].
#' @param audio_dir Optional folder with the recordings (searched
#'   recursively). Enables the missing-file and unmatched-audio checks.
#' @param durations Optional recording lengths in seconds: a named numeric
#'   vector (names are file names) or a data frame with columns `file` and
#'   `duration_s`. Enables the box-beyond-duration check.
#' @param species Optional character vector of accepted species names
#'   (common or scientific, case-insensitive). Enables the unknown-species
#'   check.
#' @return A data.table with columns `row` (row of `tbl`, `NA` for problems
#'   that belong to no row), `severity` (`"ERROR"`, `"WARN"` or `"INFO"`) and
#'   `problem`. Zero rows means no problems were found.
#' @examples
#' tbl <- pam_label_table(data.frame(
#'   file = c("a.wav", "a.wav", "b.wav"),
#'   start_s = c(1, 8, 3), end_s = c(2, 7, 4),
#'   low_hz = c(1000, 1000, 5000), high_hz = c(4000, 4000, 2000),
#'   common_name = c("Great Tit", "Great Tit", "Blackbird")
#' ))
#' pam_label_check(tbl, durations = c(a.wav = 10, b.wav = 3.5),
#'                 species = "Great Tit")
#' @export
pam_label_check <- function(tbl, audio_dir = NULL, durations = NULL, species = NULL) {
  tbl <- pam_label_table(tbl)
  st <- new.env(parent = emptyenv())
  st$issues <- list()
  add <- function(rows, severity, problem) {
    if (length(rows) == 0L) return(invisible(NULL))
    st$issues[[length(st$issues) + 1L]] <- data.table::data.table(
      row = as.integer(rows), severity = severity, problem = problem)
    invisible(NULL)
  }
  s <- tbl$start_s
  e <- tbl$end_s
  lo <- tbl$low_hz
  hi <- tbl$high_hz

  add(which(is.na(tbl$file)), "ERROR", "missing file name")
  add(which(is.na(s) | is.na(e)), "ERROR", "missing start or end time")
  add(which(!is.na(s) & !is.na(e) & s >= e), "ERROR", "start is not before end")
  add(which((!is.na(s) & s < 0) | (!is.na(e) & e < 0)), "ERROR", "negative time")
  add(which(!is.na(lo) & !is.na(hi) & lo >= hi), "ERROR",
      "low frequency is not below high frequency")
  add(which((!is.na(lo) & lo < 0) | (!is.na(hi) & hi < 0)), "ERROR",
      "negative frequency")

  if (!is.null(audio_dir)) {
    idx <- pam_label_audio_index(audio_dir)
    m <- pam_label_match_audio(tbl$file, idx)
    add(which(!is.na(tbl$file) & is.na(m)), "ERROR", "audio file not found in audio_dir")
    unused <- setdiff(idx$rel, m[!is.na(m)])
    if (length(unused) > 0L) {
      add(rep(NA_integer_, length(unused)), "INFO",
          paste0("audio file has no annotations: ", unused))
    }
  }

  if (!is.null(durations)) {
    if (is.data.frame(durations)) {
      dn <- as.character(durations[["file"]])
      dv <- as.numeric(durations[["duration_s"]])
    } else {
      dn <- names(durations)
      dv <- as.numeric(durations)
      if (is.null(dn)) stop("`durations` must be named by file.", call. = FALSE)
    }
    d_name <- stats::setNames(dv, tolower(pam_label_basename(dn)))
    d_stem <- stats::setNames(dv, tolower(pam_label_stem(dn)))
    f <- tbl$file
    dur <- d_name[tolower(pam_label_basename(f))]
    miss <- is.na(dur)
    dur[miss] <- d_stem[tolower(pam_label_stem(f))][miss]
    dur <- as.numeric(dur)
    add(which(!is.na(dur) & !is.na(e) & e > dur + 1e-6), "ERROR",
        "box extends beyond the end of the recording")
  }

  if (!is.null(species)) {
    known <- tolower(trimws(as.character(species)))
    cn <- tolower(tbl$common_name)
    sn <- tolower(tbl$scientific_name)
    has <- !is.na(cn) | !is.na(sn)
    ok <- (!is.na(cn) & cn %in% known) | (!is.na(sn) & sn %in% known)
    add(which(has & !ok), "WARN", "species not in the accepted list")
  }

  if (length(st$issues) == 0L) {
    return(data.table::data.table(row = integer(), severity = character(),
                                  problem = character()))
  }
  out <- data.table::rbindlist(st$issues)
  out <- out[order(is.na(out$row), out$row)]
  out[]
}

#' Merge annotation tables
#'
#' Combines an existing annotation table with new annotations.
#'
#' With `mode = "merge"` rows are matched by `id`: a new row with an id that
#' is already present replaces that row, and other new rows are added. With
#' `mode = "replace"` every recording that appears in `new` is taken from `new`
#' alone (its old rows are dropped), and recordings that are not in `new` are
#' kept. Merging never touches audio files.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param existing An annotation table, see [pam_label_table()].
#' @param new An annotation table with new or revised annotations.
#' @param mode `"merge"` (default) or `"replace"`, see Details.
#' @return A canonical annotation table.
#' @examples
#' old <- pam_label_table(data.frame(file = "a.wav", start_s = 1, end_s = 2,
#'                                   common_name = "Great Tit"))
#' new <- pam_label_table(data.frame(file = c("a.wav", "a.wav"),
#'                                   start_s = c(1, 5), end_s = c(2, 6),
#'                                   common_name = c("Great Tit", "Blackbird")))
#' nrow(pam_label_merge(old, new))
#' nrow(pam_label_merge(old, new, mode = "replace"))
#' @export
pam_label_merge <- function(existing, new, mode = c("merge", "replace")) {
  mode <- match.arg(mode)
  existing <- pam_label_table(existing)
  new <- pam_label_table(new)
  if (mode == "merge") {
    keep <- existing[!(existing$id %in% new$id)]
  } else {
    keep <- existing[!(tolower(existing$file) %in% tolower(new$file))]
  }
  out <- data.table::rbindlist(list(keep, new), use.names = TRUE, fill = TRUE)
  pam_label_table(out)
}

#' Summarize an annotation table
#'
#' Counts annotations per species and per recording.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param tbl An annotation table, see [pam_label_table()].
#' @return A list with two data.tables: `by_species` (`species`, `n`,
#'   `n_files`, `total_s`, the summed annotated time) and `by_file` (`file`,
#'   `n`, `n_species`). The species name is `common_name`, or
#'   `scientific_name` where there is no common name, or `"(unlabeled)"`.
#' @examples
#' tbl <- pam_label_table(data.frame(
#'   file = c("a.wav", "a.wav", "b.wav"), start_s = c(1, 5, 2),
#'   end_s = c(2, 6.5, 3), common_name = c("Great Tit", "Blackbird", "Great Tit")
#' ))
#' pam_label_summary(tbl)
#' @export
pam_label_summary <- function(tbl) {
  tbl <- pam_label_table(tbl)
  sp <- ifelse(!is.na(tbl$common_name), tbl$common_name,
               ifelse(!is.na(tbl$scientific_name), tbl$scientific_name, "(unlabeled)"))
  fl <- ifelse(is.na(tbl$file), "(no file)", tbl$file)
  dur <- tbl$end_s - tbl$start_s
  d <- data.table::data.table(species = sp, file = fl, dur = dur)
  by_species <- d[, list(n = .N, n_files = length(unique(file)),
                         total_s = sum(dur, na.rm = TRUE)), by = "species"]
  by_species <- by_species[order(-by_species$n, by_species$species)]
  by_file <- d[, list(n = .N, n_species = length(unique(species))), by = "file"]
  by_file <- by_file[order(-by_file$n, by_file$file)]
  list(by_species = by_species[], by_file = by_file[])
}

#' Folder-safe class name for a species
#'
#' Builds the name of a class folder from a species' names, safe on Windows,
#' macOS and Linux. Illegal characters (`< > : " / \ | ? *` and control
#' characters) are removed, runs of spaces are collapsed, trailing dots and
#' spaces are dropped, reserved Windows device names (`CON`, `NUL`, `COM1`
#' and so on) get a trailing underscore and the result is cut to `max_chars`
#' characters. Underscores inside a name become spaces, because the underscore
#' joins the scientific and common name.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param common Common name (character vector).
#' @param scientific Scientific name (character vector).
#' @param style `"scientific_common"` (default, `Genus species_Common name`),
#'   `"scientific"` or `"common"`. If the requested name is missing the other
#'   one is used.
#' @param max_chars Maximum length of the result. Default 100.
#' @return Character vector, `NA` where both names are missing.
#' @examples
#' pam_label_class_name("Common Chaffinch", "Fringilla coelebs")
#' pam_label_class_name("Great Tit", "Parus major", style = "common")
#' pam_label_class_name("a/b: c?", NA)
#' pam_label_class_name("CON", NA)
#' @export
pam_label_class_name <- function(common, scientific = NA_character_,
                                 style = c("scientific_common", "scientific", "common"),
                                 max_chars = 100) {
  style <- match.arg(style)
  n <- max(length(common), length(scientific))
  common <- rep_len(as.character(common), n)
  scientific <- rep_len(as.character(scientific), n)
  clean <- function(x) {
    x <- gsub("[[:cntrl:]]", " ", x)
    x <- gsub("[<>:\"/\\\\|?*]", "", x)
    x <- gsub("_", " ", x, fixed = TRUE)
    x <- gsub("[[:space:]]+", " ", x)
    x <- trimws(x)
    x[!nzchar(x)] <- NA_character_
    x
  }
  cm <- clean(common)
  sc <- clean(scientific)
  nm <- switch(style,
    scientific_common = ifelse(!is.na(sc) & !is.na(cm), paste(sc, cm, sep = "_"),
                               ifelse(!is.na(sc), sc, cm)),
    scientific = ifelse(!is.na(sc), sc, cm),
    common = ifelse(!is.na(cm), cm, sc))
  nm <- substr(nm, 1L, max_chars)
  nm <- sub("[. ]+$", "", nm)
  nm[!is.na(nm) & !nzchar(nm)] <- NA_character_
  reserved <- "^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\\..*)?$"
  r <- !is.na(nm) & grepl(reserved, nm, ignore.case = TRUE)
  nm[r] <- paste0(nm[r], "_")
  nm
}

#' Audio extensions the label tools accept (internal)
#'
#' The formats `birdnet-train` reads. Kept separate from [pam_audio_exts()],
#' which the scanner and the rest of the pipeline rely on.
#'
#' @keywords internal
#' @noRd
pam_label_audio_exts <- function() c("wav", "flac", "mp3", "ogg", "m4a")

#' Regex for the audio extensions of the label tools (internal)
#' @keywords internal
#' @noRd
pam_label_audio_pattern <- function() {
  paste0("\\.(", paste(pam_label_audio_exts(), collapse = "|"), ")$")
}
