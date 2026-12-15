#' Read the lines of a text file (internal)
#'
#' Strips a byte-order mark and stray carriage returns, so UTF-8 files with or
#' without a BOM, and files with CRLF or LF line ends, read the same way.
#'
#' @param path File path.
#' @return Character vector of lines (may be empty).
#' @keywords internal
#' @noRd
pam_label_read_lines <- function(path) {
  if (!file.exists(path) || dir.exists(path)) {
    stop("File not found: ", path, call. = FALSE)
  }
  lines <- readLines(path, warn = FALSE, encoding = "UTF-8")
  if (length(lines) > 0L) lines[1L] <- sub("^(\ufeff|\u00ef\u00bb\u00bf)", "", lines[1L])
  gsub("\r", "", lines, fixed = TRUE)
}

#' Normalise a column name for matching (internal)
#' @keywords internal
#' @noRd
pam_label_key <- function(x) gsub("[^a-z0-9]", "", tolower(x))

#' Split tab-separated lines into a character matrix (internal)
#' @keywords internal
#' @noRd
pam_label_split_tab <- function(lines) {
  parts <- strsplit(paste0(lines, "\t"), "\t", fixed = TRUE)
  parts <- lapply(parts, function(p) if (length(p) == 0L) "" else p)
  w <- max(lengths(parts))
  m <- matrix(NA_character_, nrow = length(parts), ncol = w)
  for (i in seq_along(parts)) m[i, seq_along(parts[[i]])] <- parts[[i]]
  m
}

#' Parse a delimited table into a character data.table (internal)
#'
#' The first line is the header. Blank lines are skipped. Empty header cells
#' become `V<i>` and repeated names are made unique with a `_1`, `_2` suffix.
#'
#' @param lines Lines of the file.
#' @param sep Field separator.
#' @return A list with `data` (all-character data.table) and `dup_names`
#'   (header names that were repeated).
#' @keywords internal
#' @noRd
pam_label_parse_table <- function(lines, sep) {
  lines <- lines[nzchar(trimws(lines))]
  if (length(lines) == 0L) return(list(data = data.table::data.table(), dup_names = character()))
  if (identical(sep, "\t")) {
    m <- pam_label_split_tab(lines)
  } else {
    d <- data.table::fread(text = paste(lines, collapse = "\n"), sep = sep,
                           header = FALSE, colClasses = "character", fill = TRUE,
                           na.strings = NULL, strip.white = FALSE, showProgress = FALSE)
    m <- as.matrix(d)
    m[!is.na(m) & m == ""] <- NA_character_
  }
  hdr <- trimws(m[1L, ])
  hdr[is.na(hdr) | !nzchar(hdr)] <- paste0("V", which(is.na(hdr) | !nzchar(hdr)))
  dup <- unique(hdr[duplicated(hdr)])
  hdr <- make.unique(hdr, sep = "_")
  body <- m[-1L, , drop = FALSE]
  out <- data.table::as.data.table(body)
  data.table::setnames(out, hdr)
  for (j in seq_along(out)) {
    v <- trimws(out[[j]])
    v[!is.na(v) & !nzchar(v)] <- NA_character_
    data.table::set(out, j = j, value = v)
  }
  list(data = out, dup_names = dup)
}

#' Aliases accepted for each canonical column (internal)
#'
#' Keys are normalised (lower case, letters and digits only), so
#' `Begin Time (s)` is `begintimes`.
#'
#' @keywords internal
#' @noRd
pam_label_aliases <- function() {
  list(
    file = c("beginfile", "file", "filename", "recording", "audiofile"),
    start_s = c("begintimes", "starts", "start", "starttime"),
    end_s = c("endtimes", "ends", "end", "endtime"),
    low_hz = c("lowfreqhz", "lowhz", "lowfreq"),
    high_hz = c("highfreqhz", "highhz", "highfreq"),
    common_name = c("commonname", "species", "annotation", "label"),
    scientific_name = c("scientificname", "scientific"),
    sound_type = c("soundtype", "calltype"),
    sex = "sex",
    life_stage = c("lifestage", "age"),
    confidence = c("confidence", "score"),
    notes = c("notes", "remarks", "comments", "comment"),
    source = "source",
    annotator = c("annotator", "observer"),
    created = "created",
    id = "id"
  )
}

#' Parse numbers and flag the malformed ones (internal)
#'
#' @param x Character vector.
#' @param what Name used in the flag text.
#' @return A list: `value` (numeric) and `flags` (data.table of `row`,
#'   `problem`).
#' @keywords internal
#' @noRd
pam_label_parse_num <- function(x, what) {
  x <- trimws(as.character(x))
  val <- suppressWarnings(as.numeric(x))
  bad <- which(is.na(val) & !is.na(x) & nzchar(x) & !(toupper(x) %in% "NA"))
  fl <- data.table::data.table(row = bad,
                               problem = if (length(bad)) paste0("malformed ", what, ": '", x[bad], "'") else character())
  list(value = val, flags = fl)
}

#' Recording name implied by a table's file name (internal)
#'
#' `rec1_selections.txt`, `rec1.Table.1.selections.txt` and
#' `rec1.labels.txt` all give `rec1`.
#'
#' @keywords internal
#' @noRd
pam_label_stem_from_table <- function(path) {
  b <- tools::file_path_sans_ext(basename(path))
  b <- sub("([._ -]*Table[._ ]?[0-9]+)?[._ -]*selections?$", "", b, ignore.case = TRUE)
  b <- sub("[._ -]*labels?$", "", b, ignore.case = TRUE)
  b
}

#' Detect the format of an annotation file
#'
#' Looks at the first lines of a text file and decides which annotation
#' format it is. Detection is by content, not by file name:
#' \describe{
#'   \item{`"raven"`}{a tab-separated table whose header has
#'     `Begin Time (s)` and `End Time (s)` (a Raven selection table).}
#'   \item{`"audacity"`}{tab-separated lines of start, end and label, with
#'     optional lines that start with a backslash (an Audacity label track).}
#'   \item{`"textgrid"`}{a Praat TextGrid (`File type = "ooTextFile"`).}
#'   \item{`"csv_generic"`}{any other delimited table with a header, which
#'     needs a column mapping, see [pam_label_read()].}
#' }
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param path Path to the annotation file.
#' @return A list with `format` (one of the four names above) and `reason`
#'   (a short sentence saying why).
#' @examples
#' f <- tempfile(fileext = ".txt")
#' writeLines(c("1.0\t2.5\tGreat Tit", "3.0\t4.0\tBlackbird"), f)
#' pam_label_detect_format(f)
#' @export
pam_label_detect_format <- function(path) {
  lines <- pam_label_read_lines(path)
  lines <- lines[nzchar(trimws(lines))]
  if (length(lines) == 0L) {
    return(list(format = "csv_generic", reason = "file is empty"))
  }
  if (any(grepl("^File type\\s*=\\s*\"ooTextFile", utils::head(lines, 5L)))) {
    return(list(format = "textgrid", reason = "Praat TextGrid header (File type = \"ooTextFile\")"))
  }
  keys <- pam_label_key(strsplit(lines[1L], "\t", fixed = TRUE)[[1L]])
  if (all(c("begintimes", "endtimes") %in% keys)) {
    return(list(format = "raven",
                reason = "tab-separated header with Begin Time (s) and End Time (s)"))
  }
  data_lines <- utils::head(lines[!grepl("^\\\\", lines)], 20L)
  num <- "-?[0-9]*\\.?[0-9]+([eE][-+]?[0-9]+)?"
  if (length(data_lines) > 0L &&
      all(grepl(paste0("^\\s*", num, "\t", num, "(\t|$)"), data_lines))) {
    return(list(format = "audacity",
                reason = "tab-separated lines of start, end and label (no header)"))
  }
  list(format = "csv_generic",
       reason = "delimited table with a header; map its columns with `columns`")
}

#' Read an annotation file into the canonical table
#'
#' Reads a Raven selection table, an Audacity label track or a generic
#' delimited table, and returns the canonical annotation table of
#' [pam_label_table()]. Rows are never dropped: problems are flagged in the
#' import report instead. Files with a byte-order mark, CRLF line ends, empty
#' lines, empty or repeated column names are all accepted.
#'
#' **Raven** (tab-separated, header with `Begin Time (s)`): `Begin File` and
#' `File Offset (s)` are used when present, so a table that covers several
#' recordings is split correctly (start is the file offset, end is the offset
#' plus the selection length). Without a file column the recording is taken
#' from `file`, or from the name of the table with a `_selections`,
#' `.selections` or `.Table.1.selections` ending removed. A column called
#' `common_name`, `species`, `annotation` or `label` (first one found) becomes
#' `common_name`; `confidence` or `score` becomes `confidence`; `remarks`,
#' `notes` or `comments` becomes `notes`. Columns that are not recognized are
#' kept after the canonical columns.
#'
#' **Audacity** label tracks have lines of start, end and label. A line that
#' begins with a backslash and carries two numbers gives the low and high
#' frequency of the label before it (a spectral selection). Labels without
#' such a line get `NA` frequencies and are flagged. The backslash-line
#' syntax follows Audacity's documented label export and is **unverified**
#' against files from every Audacity version.
#'
#' **Generic** tables (comma, semicolon or tab separated) are read through
#' `columns`, or through column names that match the canonical names or the
#' usual aliases (`start`, `end`, `species`, ...). TextGrid files are detected
#' but not read yet.
#'
#' Annotations are matched to recordings by file name when `audio_dir` is
#' given: case-insensitive, extension optional, folders searched recursively.
#' A matched row gets the audio path relative to `audio_dir`. A row with no
#' matching recording is kept and flagged.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param path Path to the annotation file.
#' @param format `NULL` (detect it, see [pam_label_detect_format()]) or one of
#'   `"raven"`, `"audacity"`, `"csv"` (generic), `"textgrid"`.
#' @param file Recording name to use when the file has no file column.
#'   Default: derived from the name of the annotation file.
#' @param columns Named character vector (or list) mapping canonical column
#'   names to column names in the file, e.g.
#'   `c(start_s = "Start", end_s = "End", common_name = "Species")`. Takes
#'   priority over automatic matching.
#' @param audio_dir Optional folder with the recordings, to match file names.
#' @return A canonical annotation table. The attribute `"import_report"` is a
#'   list with `path`, `format`, `rows_read`, `n_flagged` (rows with a
#'   problem), `flags` (data.table with `row` and `problem`) and
#'   `unmatched_files` (file names with no recording in `audio_dir`).
#' @seealso [pam_label_write()], [pam_label_check()]
#' @examples
#' f <- file.path(tempdir(), "rec1_selections.txt")
#' writeLines(c(
#'   paste(c("Selection", "View", "Channel", "Begin Time (s)", "End Time (s)",
#'           "Low Freq (Hz)", "High Freq (Hz)", "common_name", "confidence", "remarks"),
#'         collapse = "\t"),
#'   "1\tSpectrogram 1\t1\t1.5\t2.4\t2000\t6000\tGreat Tit\t0.9\tclear",
#'   "2\tSpectrogram 1\t1\t7.0\t8.1\t1500\t4000\tBlackbird\t0.8\t"
#' ), f)
#' tbl <- pam_label_read(f)
#' tbl[, c("file", "start_s", "end_s", "common_name", "notes")]
#' attr(tbl, "import_report")$rows_read
#' @export
pam_label_read <- function(path, format = NULL, file = NULL, columns = NULL,
                           audio_dir = NULL) {
  if (is.null(format)) {
    format <- pam_label_detect_format(path)$format
  } else {
    format <- match.arg(format, c("raven", "audacity", "csv", "csv_generic", "textgrid"))
  }
  if (format == "csv") format <- "csv_generic"
  if (format == "textgrid") {
    stop("Reading TextGrid files is not supported yet; export the tier as a CSV ",
         "and read it with format = \"csv\".", call. = FALSE)
  }
  lines <- pam_label_read_lines(path)
  lines <- lines[nzchar(trimws(lines))]
  stem <- pam_label_stem_from_table(path)
  file_default <- if (!is.null(file)) as.character(file)[1L] else stem

  if (format == "audacity") {
    res <- pam_label_parse_audacity(lines)
  } else {
    res <- pam_label_parse_columns(lines, format, columns)
  }
  df <- res$df
  flags <- res$flags
  n <- nrow(df)
  if (n == 0L) {
    tbl <- pam_label_table()
    attr(tbl, "import_report") <- list(
      path = path, format = format, rows_read = 0L, n_flagged = 0L,
      flags = flags, unmatched_files = character())
    return(tbl)
  }

  f <- if ("file" %in% names(df)) as.character(df$file) else rep(NA_character_, n)
  f <- pam_label_basename_keep_dir(f)
  f[is.na(f)] <- file_default
  df$file <- f

  unmatched <- character()
  if (!is.null(audio_dir)) {
    idx <- pam_label_audio_index(audio_dir)
    m <- pam_label_match_audio(df$file, idx)
    no <- which(is.na(m) & !is.na(df$file))
    if (length(no) > 0L) {
      flags <- data.table::rbindlist(list(flags, data.table::data.table(
        row = no, problem = paste0("no audio file matches '", df$file[no], "'"))))
      unmatched <- unique(df$file[no])
    }
    df$file[!is.na(m)] <- m[!is.na(m)]
  }

  if (!"source" %in% names(df)) df$source <- basename(path)
  src_na <- is.na(df$source)
  df$source[src_na] <- basename(path)
  tbl <- pam_label_table(df)

  flags <- unique(data.table::as.data.table(flags))
  flags <- flags[order(flags$row)]
  attr(tbl, "import_report") <- list(
    path = path, format = format, rows_read = n,
    n_flagged = length(unique(flags$row[!is.na(flags$row)])),
    flags = flags, unmatched_files = unmatched)
  tbl
}

#' Keep a folder part but unify separators (internal)
#' @keywords internal
#' @noRd
pam_label_basename_keep_dir <- function(x) {
  x <- gsub("\\\\", "/", as.character(x))
  x
}

#' Parse an Audacity label track (internal)
#' @keywords internal
#' @noRd
pam_label_parse_audacity <- function(lines) {
  n_max <- length(lines)
  s <- e <- lo <- hi <- rep(NA_real_, n_max)
  lab <- rep(NA_character_, n_max)
  acc <- new.env(parent = emptyenv())
  acc$fl <- list()
  add_flag <- function(row, problem) {
    acc$fl[[length(acc$fl) + 1L]] <- data.table::data.table(row = row, problem = problem)
  }
  k <- 0L
  num <- function(x) suppressWarnings(as.numeric(trimws(x)))
  for (ln in lines) {
    if (grepl("^\\\\", ln)) {
      if (k == 0L) {
        add_flag(NA_integer_, "frequency line before any label was ignored")
        next
      }
      p <- strsplit(paste0(ln, "\t"), "\t", fixed = TRUE)[[1L]]
      a <- if (length(p) >= 2L) num(p[2L]) else NA_real_
      b <- if (length(p) >= 3L) num(p[3L]) else NA_real_
      if (is.na(a) || is.na(b)) {
        add_flag(k, paste0("malformed frequency line: '", ln, "'"))
      } else {
        lo[k] <- a
        hi[k] <- b
      }
      next
    }
    k <- k + 1L
    p <- strsplit(paste0(ln, "\t"), "\t", fixed = TRUE)[[1L]]
    st <- if (length(p) >= 1L) p[1L] else NA_character_
    en <- if (length(p) >= 2L) p[2L] else NA_character_
    s[k] <- num(st)
    e[k] <- num(en)
    if (is.na(s[k])) add_flag(k, paste0("malformed start time: '", st, "'"))
    if (is.na(e[k])) add_flag(k, paste0("malformed end time: '", en, "'"))
    if (length(p) >= 3L) {
      txt <- trimws(paste(p[-(1:2)], collapse = " "))
      if (nzchar(txt)) lab[k] <- txt
    }
  }
  s <- s[seq_len(k)]
  e <- e[seq_len(k)]
  lo <- lo[seq_len(k)]
  hi <- hi[seq_len(k)]
  lab <- lab[seq_len(k)]
  if (k > 0L) {
    nofreq <- which(is.na(lo) | is.na(hi))
    pointl <- which(!is.na(s) & !is.na(e) & s == e)
    if (length(nofreq)) add_flag(nofreq, "time-only label: no frequency range")
    if (length(pointl)) add_flag(pointl, "point label (start equals end)")
  }
  df <- data.table::data.table(start_s = s, end_s = e, low_hz = lo, high_hz = hi,
                               common_name = lab)
  flags <- if (length(acc$fl)) data.table::rbindlist(acc$fl) else
    data.table::data.table(row = integer(), problem = character())
  if (k == 0L) {
    flags <- data.table::data.table(row = NA_integer_, problem = "no labels found (empty file)")
  }
  list(df = df, flags = flags)
}

#' Parse a Raven or generic delimited table (internal)
#' @keywords internal
#' @noRd
pam_label_parse_columns <- function(lines, format, columns) {
  empty_flags <- data.table::data.table(row = integer(), problem = character())
  if (length(lines) == 0L) {
    return(list(df = data.table::data.table(),
                flags = data.table::data.table(row = NA_integer_, problem = "empty file")))
  }
  if (format == "raven") {
    sep <- "\t"
  } else {
    h <- lines[1L]
    cnt <- c(`\t` = lengths(regmatches(h, gregexpr("\t", h, fixed = TRUE))),
             `;` = lengths(regmatches(h, gregexpr(";", h, fixed = TRUE))),
             `,` = lengths(regmatches(h, gregexpr(",", h, fixed = TRUE))))
    sep <- if (max(cnt) == 0L) "," else names(cnt)[which.max(cnt)]
  }
  parsed <- pam_label_parse_table(lines, sep)
  d <- parsed$data
  flags <- empty_flags
  if (length(parsed$dup_names)) {
    flags <- data.table::rbindlist(list(flags, data.table::data.table(
      row = NA_integer_,
      problem = paste0("repeated column name '", parsed$dup_names, "' (later copies renamed)"))))
  }
  n <- nrow(d)
  keys <- pam_label_key(names(d))
  aliases <- pam_label_aliases()
  src <- stats::setNames(rep(NA_integer_, length(aliases)), names(aliases))
  user <- NULL
  if (!is.null(columns)) {
    user <- unlist(columns)
    if (is.null(names(user)) || any(!nzchar(names(user)))) {
      stop("`columns` must be named by canonical column.", call. = FALSE)
    }
    bad <- setdiff(names(user), names(aliases))
    if (length(bad)) stop("Unknown canonical column in `columns`: ", paste(bad, collapse = ", "), call. = FALSE)
  }
  for (cn in names(aliases)) {
    if (!is.null(user) && cn %in% names(user)) {
      j <- match(pam_label_key(user[[cn]]), keys)
      if (is.na(j)) {
        stop("Column '", user[[cn]], "' (for ", cn, ") not found in the file. Columns: ",
             paste(names(d), collapse = ", "), call. = FALSE)
      }
      src[[cn]] <- j
    } else {
      j <- match(aliases[[cn]], keys)
      j <- j[!is.na(j)]
      if (length(j)) src[[cn]] <- j[1L]
    }
  }
  # a column used for one field is not reused for another
  used <- integer()
  for (cn in names(aliases)) {
    j <- src[[cn]]
    if (!is.na(j) && j %in% used) src[[cn]] <- NA_integer_ else if (!is.na(j)) used <- c(used, j)
  }
  if (is.na(src[["start_s"]]) || is.na(src[["end_s"]])) {
    stop("Cannot find start and end time columns. Use `columns = c(start_s = ..., end_s = ...)`. ",
         "Columns in the file: ", paste(names(d), collapse = ", "), call. = FALSE)
  }
  get <- function(cn) if (is.na(src[[cn]])) rep(NA_character_, n) else d[[src[[cn]]]]
  out <- data.table::data.table(row_ = seq_len(n))
  for (cn in c("start_s", "end_s", "low_hz", "high_hz", "confidence")) {
    p <- pam_label_parse_num(get(cn), paste0(cn, " value"))
    data.table::set(out, j = cn, value = p$value)
    if (nrow(p$flags)) flags <- data.table::rbindlist(list(flags, p$flags))
  }
  # Raven: File Offset (s) is the position inside the recording
  off_j <- match("fileoffsets", keys)
  if (format == "raven" && !is.na(off_j)) {
    po <- pam_label_parse_num(d[[off_j]], "File Offset (s)")
    if (nrow(po$flags)) flags <- data.table::rbindlist(list(flags, po$flags))
    len <- out$end_s - out$start_s
    ok <- !is.na(po$value) & !is.na(len)
    out$start_s[ok] <- po$value[ok]
    out$end_s[ok] <- po$value[ok] + len[ok]
    used <- c(used, off_j)
  }
  for (cn in c("file", "common_name", "scientific_name", "sound_type", "sex",
               "life_stage", "notes", "source", "annotator", "created", "id")) {
    data.table::set(out, j = cn, value = get(cn))
  }
  out$row_ <- NULL
  if (format == "raven") {
    nofreq <- which(is.na(out$low_hz) | is.na(out$high_hz))
    if (length(nofreq)) {
      flags <- data.table::rbindlist(list(flags, data.table::data.table(
        row = nofreq, problem = "no frequency range")))
    }
  }
  structural <- if (format == "raven") match(c("selection", "view", "channel"), keys) else integer()
  extra_j <- setdiff(seq_along(d), c(used, structural[!is.na(structural)]))
  canon <- pam_label_columns()
  for (j in extra_j) {
    nm <- names(d)[j]
    if (nm %in% names(out) || nm %in% canon) nm <- paste0("extra_", nm)
    data.table::set(out, j = nm, value = d[[j]])
  }
  list(df = out, flags = flags)
}

#' Escape text fields for tab-separated output (internal)
#' @keywords internal
#' @noRd
pam_label_clean_text <- function(dt) {
  dt <- data.table::copy(dt)
  for (j in seq_along(dt)) {
    if (is.character(dt[[j]])) {
      data.table::set(dt, j = j, value = gsub("[\t\r\n]+", " ", dt[[j]]))
    }
  }
  dt
}

#' Write an annotation table to a Raven, Audacity or CSV file
#'
#' Writes the canonical annotation table in a format other tools can open.
#' The files are UTF-8 without byte-order mark. Audio is never touched.
#'
#' * `"raven"`: a tab-separated selection table with the columns `Selection`,
#'   `View`, `Channel`, `Begin Time (s)`, `End Time (s)`, `Low Freq (Hz)`,
#'   `High Freq (Hz)`, `Begin File` and `File Offset (s)`, followed by the
#'   annotation fields (`remarks` holds `notes`). It reads back with
#'   [pam_label_read()] without loss. Missing frequencies are written empty.
#' * `"audacity"`: one label track per recording, with a backslash line for
#'   the frequency range of each label that has one. Always writes into the
#'   folder `path`, as `<recording>.labels.txt`. The backslash-line syntax is
#'   **unverified** against every Audacity version.
#' * `"csv"`: a comma-separated copy of the table.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param tbl An annotation table, see [pam_label_table()].
#' @param path Output file. A folder for `format = "audacity"`, and for the
#'   other formats when `by_file = TRUE`.
#' @param format `"raven"`, `"audacity"` or `"csv"`.
#' @param by_file If `TRUE`, write one file per recording into the folder
#'   `path` (`<recording>.selections.txt` or `<recording>.csv`).
#' @return The paths written, invisibly.
#' @seealso [pam_label_read()]
#' @examples
#' tbl <- pam_label_table(data.frame(
#'   file = c("rec1.wav", "rec1.wav", "rec2.wav"),
#'   start_s = c(1, 5, 2), end_s = c(2, 6, 3.5),
#'   low_hz = 2000, high_hz = 6000,
#'   common_name = c("Great Tit", "Blackbird", "Great Tit")
#' ))
#' out <- file.path(tempdir(), "selections.txt")
#' pam_label_write(tbl, out, format = "raven")
#' nrow(pam_label_read(out))
#' pam_label_write(tbl, file.path(tempdir(), "labels"), format = "audacity")
#' @export
pam_label_write <- function(tbl, path, format = c("raven", "audacity", "csv"),
                            by_file = FALSE) {
  format <- match.arg(format)
  tbl <- pam_label_table(tbl)
  tbl <- pam_label_clean_text(tbl)
  extra <- setdiff(names(tbl), pam_label_columns())
  written <- character()

  mk_dir <- function(d) if (!dir.exists(d)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
  write_one <- function(x, p) {
    mk_dir(dirname(p))
    if (format == "raven") {
      out <- data.table::data.table(
        Selection = seq_len(nrow(x)), View = rep("Spectrogram 1", nrow(x)),
        Channel = rep(1L, nrow(x)))
      out[["Begin Time (s)"]] <- x$start_s
      out[["End Time (s)"]] <- x$end_s
      out[["Low Freq (Hz)"]] <- x$low_hz
      out[["High Freq (Hz)"]] <- x$high_hz
      out[["Begin File"]] <- x$file
      out[["File Offset (s)"]] <- x$start_s
      for (cn in c("common_name", "scientific_name", "sound_type", "sex",
                   "life_stage", "confidence")) out[[cn]] <- x[[cn]]
      out[["remarks"]] <- x$notes
      for (cn in c("source", "annotator", "created", "id", extra)) out[[cn]] <- x[[cn]]
      data.table::fwrite(out, p, sep = "\t", quote = FALSE, na = "", eol = "\n")
    } else if (format == "csv") {
      data.table::fwrite(x, p, sep = ",", na = "", eol = "\n")
    } else {
      lab <- ifelse(!is.na(x$common_name), x$common_name,
                    ifelse(!is.na(x$scientific_name), x$scientific_name, ""))
      ln <- character()
      for (i in seq_len(nrow(x))) {
        ln <- c(ln, sprintf("%.6f\t%.6f\t%s", x$start_s[i], x$end_s[i], lab[i]))
        if (!is.na(x$low_hz[i]) && !is.na(x$high_hz[i])) {
          ln <- c(ln, sprintf("\\\t%.6f\t%.6f", x$low_hz[i], x$high_hz[i]))
        }
      }
      con <- file(p, open = "wb")
      on.exit(close(con), add = TRUE)
      writeLines(enc2utf8(ln), con, sep = "\n", useBytes = TRUE)
    }
    p
  }

  if (format == "audacity" || by_file) {
    mk_dir(path)
    f <- ifelse(is.na(tbl$file), "unknown", tbl$file)
    suffix <- switch(format, raven = ".selections.txt", audacity = ".labels.txt", csv = ".csv")
    for (g in unique(f)) {
      stem <- gsub("[/\\\\:*?\"<>|]", "_", pam_label_stem(g))
      written <- c(written, write_one(tbl[f == g], file.path(path, paste0(stem, suffix))))
    }
  } else {
    written <- write_one(tbl, path)
  }
  invisible(written)
}
