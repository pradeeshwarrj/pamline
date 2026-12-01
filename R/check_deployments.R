# Checkpoint for the deployment sheet: compare what the user wrote in
# deployments.csv with what the config (and the audio file names) expect, and say
# what should change. Read-only unless `fix = TRUE`, which writes a corrected copy.

# header-name aliases: canonical config column -> normalised alternatives ------
pam_deployment_aliases <- function() {
  list(
    deployment_id = c("deployment", "deploymentid", "dep_id", "depid", "id", "deployment_no", "deployment_number"),
    recorder = c("recorder_id", "recorderid", "device", "device_id", "unit", "unit_id", "sensor", "serial", "serial_no", "sm_id"),
    grid = c("grid_id", "gridid", "grid_no", "grid_number", "grid_name", "site", "site_id", "siteid", "site_name", "location", "location_id", "station", "plot"),
    habitat = c("habitat_type", "vegetation", "landcover", "land_cover"),
    deployer = c("deployed_by", "observer", "surveyor", "person", "team"),
    latitude = c("lat", "latitude_dd", "y", "decimal_latitude"),
    longitude = c("lon", "long", "lng", "longitude_dd", "x", "decimal_longitude"),
    deploy_date = c("deployment_date", "start_date", "date_deployed", "installed_date", "install_date", "deploy_day"),
    deploy_time = c("deployment_time", "start_time", "time_deployed", "installed_time", "install_time"),
    retrieve_date = c("retrieval_date", "recovery_date", "recovered_date", "end_date", "pickup_date", "retrieved_date", "collect_date"),
    retrieve_time = c("retrieval_time", "recovery_time", "recovered_time", "end_time", "pickup_time", "retrieved_time", "collect_time")
  )
}

# parse dates with a format and keep only values the format reads in full
# (as.Date quietly ignores trailing text, so "04-05-2026" would read as year 4)
pam_dep_parse_date <- function(x, fmt) {
  strip0 <- function(z) gsub("(^|[^0-9])0+([0-9])", "\\1\\2", z)
  p <- suppressWarnings(as.Date(x, format = fmt))
  ok <- !is.na(p) & !is.na(x) & strip0(format(p, fmt)) == strip0(x)
  p[!ok] <- NA
  p
}

pam_dep_norm_name <- function(x) {
  x <- tolower(trimws(as.character(x)))
  x <- gsub("[^a-z0-9]+", "_", x)
  gsub("^_+|_+$", "", x)
}

# sheet row number (as seen in a spreadsheet) for data row i
pam_dep_rows_txt <- function(idx, offset, max_n = 8L) {
  r <- idx + offset
  txt <- paste(utils::head(r, max_n), collapse = ", ")
  if (length(r) > max_n) txt <- sprintf("%s, ... (%d rows)", txt, length(r))
  txt
}

# run-length "shape" of a grid id: letters = L, digits = D, other characters literal
pam_dep_shape <- function(x) {
  vapply(x, function(s) {
    if (is.na(s) || !nzchar(s)) return(NA_character_)
    ch <- strsplit(s, "")[[1L]]
    cls <- ifelse(grepl("[A-Za-z]", ch), "L", ifelse(grepl("[0-9]", ch), "D", ch))
    r <- rle(cls)
    paste0(r$values, ifelse(r$values %in% c("L", "D"), r$lengths, ""), collapse = "")
  }, character(1), USE.NAMES = FALSE)
}

# the regex inside the (?<grid>...) group of a filename pattern, or NA
pam_dep_grid_subpattern <- function(pattern) {
  if (is.null(pattern) || !nzchar(pattern)) return(NA_character_)
  hit <- regexpr("\\(\\?<grid>", pattern, perl = TRUE)
  if (hit == -1L) return(NA_character_)
  ch <- strsplit(pattern, "")[[1L]]
  i <- hit + attr(hit, "match.length")
  start <- i
  depth <- 1L
  in_class <- FALSE
  while (i <= length(ch)) {
    c1 <- ch[i]
    if (c1 == "\\") { i <- i + 2L; next }
    if (in_class) {
      if (c1 == "]") in_class <- FALSE
    } else if (c1 == "[") {
      in_class <- TRUE
    } else if (c1 == "(") {
      depth <- depth + 1L
    } else if (c1 == ")") {
      depth <- depth - 1L
      if (depth == 0L) return(paste(ch[start:(i - 1L)], collapse = ""))
    }
    i <- i + 1L
  }
  NA_character_
}

# regex for the grid group, built from example grid ids
pam_dep_grid_regex <- function(grids) {
  grids <- unique(grids[!is.na(grids) & nzchar(grids)])
  if (!length(grids)) return("[A-Za-z0-9-]+")
  parts <- lapply(grids, function(s) {
    ch <- strsplit(s, "")[[1L]]
    cls <- ifelse(grepl("[A-Za-z]", ch), "L", ifelse(grepl("[0-9]", ch), "D", ch))
    r <- rle(cls)
    data.frame(cls = r$values, n = r$lengths, stringsAsFactors = FALSE)
  })
  skeleton <- vapply(parts, function(p) paste(p$cls, collapse = "|"), character(1))
  if (length(unique(skeleton)) != 1L) return("[A-Za-z0-9-]+")
  p1 <- parts[[1L]]
  out <- character(nrow(p1))
  for (k in seq_len(nrow(p1))) {
    cls <- p1$cls[k]
    ns <- vapply(parts, function(p) p$n[k], integer(1))
    q <- if (length(unique(ns)) == 1L) sprintf("{%d}", ns[1L]) else sprintf("{%d,%d}", min(ns), max(ns))
    if (identical(q, "{1}")) q <- ""
    out[k] <- if (cls == "L") paste0("[A-Za-z]", q)
              else if (cls == "D") paste0("\\d", q)
              else gsub("([][{}()|^$.*+?\\\\-])", "\\\\\\1", cls, perl = TRUE)
  }
  paste(out, collapse = "")
}

# filename pattern suggestion from example standardized file names -------------
pam_dep_suggest_pattern <- function(file_names, grids = character()) {
  stems <- file_names[grepl("\\.(wav|flac)$", file_names, ignore.case = TRUE)]
  if (!length(stems)) return(NULL)
  rx <- "^(.+?)([_-])(\\d{8})([_T-]?)(\\d{6})(.*)\\.(wav|flac)$"
  m <- regmatches(stems, regexec(rx, stems, ignore.case = TRUE, perl = TRUE))
  ok <- lengths(m) == 8L
  if (!any(ok)) return(NULL)
  mm <- do.call(rbind, m[ok])
  sep1 <- names(sort(table(mm[, 3L]), decreasing = TRUE))[1L]
  sep2 <- names(sort(table(mm[, 5L]), decreasing = TRUE))[1L]
  tail_chr <- mm[, 7L]
  tail_rx <- if (all(!nzchar(tail_chr) | grepl("^_chunk\\d+$", tail_chr))) "(_chunk\\d+)?" else "(.*)"
  esc <- function(z) if (nzchar(z)) gsub("([.|()\\[{^$*+?\\\\-])", "\\\\\\1", z, perl = TRUE) else ""
  grid_rx <- pam_dep_grid_regex(unique(c(mm[, 2L], grids)))
  sprintf("^(?<grid>%s)%s(?<date>\\d{8})%s(?<time>\\d{6})%s\\.(flac|wav)$",
          grid_rx, esc(sep1), esc(sep2), tail_rx)
}

#' Check the deployment sheet against the config and the audio file names
#'
#' A checkpoint to run before Stage 1. It reads `deployments.csv` (never
#' changing it) and reports what should be changed so the sheet, the config
#' and the audio file names agree: header names and order, extra or missing
#' columns, the grid naming convention, date and time formats, coordinates,
#' duplicate ids, and differences between your config and the template.
#'
#' @param cfg A `pam_config` object.
#' @param path Deployment sheet. Defaults to `cfg$paths$deployment_sheet`.
#' @param audio_dir Folder with the standardized audio, used to compare the
#'   grids in the sheet with the grids in the file names. Defaults to
#'   `cfg$paths$audio_standardized`; skipped when it does not exist.
#' @param files Optional character vector of audio files (skips the folder
#'   listing).
#' @param max_files Most audio files whose names are compared (a sample of the
#'   first `max_files` if there are more).
#' @param fix If TRUE, write a corrected copy of the sheet (see Details).
#' @param out Path of the corrected copy. Defaults to `<sheet>_fixed.csv` next
#'   to the original.
#' @param strict If TRUE, abort when the report contains an ERROR.
#' @return A `pam_deployment_report`: a list with `issues` (data.table
#'   `severity`, `check`, `column`, `rows`, `found`, `expected`, `fix`),
#'   `header_found`, `header_expected`, `suggested_columns`,
#'   `suggested_pattern`, `fixed` (paths written, or NULL) and `ok` (no
#'   ERROR). `rows` are row numbers as seen in a spreadsheet (the header is
#'   row 1).
#' @details Grids are read exactly as written, so any convention works
#'   (`G0059`, `TAMIN001`, `SITE-A12`, `59`). The one place the convention is
#'   written down is `filenames$pattern`, whose `(?<grid>...)` group must
#'   match every grid of the sheet; when it does not, the report suggests a
#'   pattern built from your grid names and file names. The standardized file
#'   names are `<grid>_YYYYMMDD_HHMMSS`, so the suggestion has that shape.
#'
#'   `fix = TRUE` writes the corrected copy and `<name>_changes.csv` (every
#'   changed cell: row, column, old, new). Safe repairs only: columns renamed
#'   and reordered to `deployments$columns` (extra columns kept at the end),
#'   spaces trimmed, blank rows dropped, and dates and times rewritten to the
#'   configured format when the format is unambiguous for the whole column.
#'   Grids are never rewritten. Ambiguous dates, missing recovery times,
#'   overlaps, duplicate ids and grid/pattern mismatches stay in the report for
#'   you to decide.
#' @examples
#' ex <- pam_example_project()
#' rep <- pam_check_deployment_sheet(ex$cfg)
#' rep$ok
#' rep$issues
#' @export
pam_check_deployment_sheet <- function(cfg, path = cfg$paths$deployment_sheet,
                                       audio_dir = cfg$paths$audio_standardized,
                                       files = NULL, max_files = 50000L,
                                       fix = FALSE, out = NULL, strict = FALSE) {
  d <- cfg$deployments
  expected <- as.character(unlist(d$columns))
  acc <- new.env(parent = emptyenv())
  acc$rows <- list()
  add <- function(severity, check, column = NA_character_, rows = NA_character_,
                  found = NA_character_, expected_txt = NA_character_, fix_txt = NA_character_) {
    acc$rows[[length(acc$rows) + 1L]] <- data.table::data.table(
      severity = severity, check = check, column = as.character(column),
      rows = as.character(rows), found = as.character(found),
      expected = as.character(expected_txt), fix = as.character(fix_txt))
  }
  finish <- function(extra = list()) {
    issues <- if (length(acc$rows)) data.table::rbindlist(acc$rows) else
      data.table::data.table(severity = character(), check = character(), column = character(),
                             rows = character(), found = character(), expected = character(),
                             fix = character())
    ord <- match(issues$severity, c("ERROR", "WARN", "INFO"))
    issues <- issues[order(ord)]
    rep <- c(list(issues = issues), extra)
    rep$ok <- !any(issues$severity == "ERROR")
    structure(rep, class = "pam_deployment_report")
  }

  if (is.null(path) || length(path) != 1L || !file.exists(path)) {
    add("ERROR", "sheet_missing", found = as.character(path),
        fix_txt = "Create the deployment sheet or correct paths$deployment_sheet in the config")
    rep <- finish(list(header_found = character(), header_expected = expected,
                       suggested_columns = NULL, suggested_pattern = NULL, fixed = NULL))
    if (isTRUE(strict)) rlang::abort("Deployment sheet not found; see the report.")
    return(rep)
  }
  has_header <- isTRUE(d$has_header)
  offset <- if (has_header) 1L else 0L

  raw <- data.table::fread(path, header = FALSE, colClasses = "character",
                           na.strings = c("", "NA"), strip.white = TRUE, fill = TRUE,
                           skip = 0L, blank.lines.skip = FALSE)
  header_found <- character()
  if (nrow(raw) && has_header) {
    header_found <- as.character(unlist(raw[1L]))
    raw <- raw[-1L]
  } else if (nrow(raw)) {
    header_found <- rep(NA_character_, ncol(raw))
  }
  header_found[is.na(header_found)] <- ""
  n_col <- ncol(raw)

  # blank rows ---------------------------------------------------------------
  blank <- if (nrow(raw)) rowSums(!is.na(raw)) == 0L else logical()
  if (any(blank)) {
    add("INFO", "blank_rows", rows = pam_dep_rows_txt(which(blank), offset),
        fix_txt = "Delete the empty rows (they are skipped when reading is positional but can hide data)")
  }
  keep <- !blank

  # has_header sanity --------------------------------------------------------
  known <- unique(c(expected, unlist(pam_deployment_aliases(), use.names = FALSE)))
  first_row <- if (has_header) header_found else as.character(unlist(utils::head(raw, 1L)))
  looks_header <- mean(pam_dep_norm_name(first_row) %in% known, na.rm = TRUE) >= 0.4
  if (has_header && !looks_header && length(first_row)) {
    add("WARN", "has_header", found = paste(utils::head(first_row, 4L), collapse = " | "),
        expected_txt = "a header row",
        fix_txt = "The first row does not look like a header: set deployments$has_header: false, or add a header row")
  } else if (!has_header && looks_header) {
    add("WARN", "has_header", found = paste(utils::head(first_row, 4L), collapse = " | "),
        expected_txt = "data rows only",
        fix_txt = "The first row looks like a header: set deployments$has_header: true")
  }

  # headers: map found names onto expected columns --------------------------
  suggested_columns <- NULL
  col_map <- stats::setNames(rep(NA_integer_, length(expected)), expected)  # expected -> sheet column
  if (has_header) {
    norm <- pam_dep_norm_name(header_found)
    dupes <- unique(header_found[duplicated(norm) & nzchar(norm)])
    if (length(dupes)) {
      add("ERROR", "header_duplicate", found = paste(dupes, collapse = ", "),
          fix_txt = "Give every column a unique name")
    }
    aliases <- pam_deployment_aliases()
    claimed <- logical(n_col)
    for (j in seq_along(expected)) {                                   # exact (normalised) names
      hit <- which(norm == pam_dep_norm_name(expected[j]) & !claimed)
      if (length(hit)) { col_map[j] <- hit[1L]; claimed[hit[1L]] <- TRUE }
    }
    for (j in which(is.na(col_map))) {                                 # known aliases
      al <- aliases[[expected[j]]]
      hit <- if (is.null(al)) integer() else which(norm %in% al & !claimed)
      if (length(hit)) {
        col_map[j] <- hit[1L]; claimed[hit[1L]] <- TRUE
        add(if (hit[1L] == j) "INFO" else "WARN", "header_alias", column = expected[j],
            found = header_found[hit[1L]], expected_txt = expected[j],
            fix_txt = if (hit[1L] == j)
              sprintf("'%s' is read as '%s' (same position); harmless, rename for clarity", header_found[hit[1L]], expected[j])
            else sprintf("Rename the column '%s' to '%s' (or fix = TRUE)", header_found[hit[1L]], expected[j]))
      }
    }
  } else {
    col_map[seq_len(min(length(expected), n_col))] <- seq_len(min(length(expected), n_col))
  }
  # last resort for a missing name: the column at the configured position, if unclaimed
  if (has_header) {
    claimed <- seq_len(n_col) %in% col_map
    for (j in which(is.na(col_map))) {
      if (j <= n_col && !claimed[j] && !nzchar(header_found[j])) {
        col_map[j] <- j; claimed[j] <- TRUE
      }
    }
  }

  missing_cols <- expected[is.na(col_map)]
  if (length(missing_cols)) {
    add("ERROR", "header_missing", column = paste(missing_cols, collapse = ", "),
        found = paste(header_found, collapse = ", "),
        expected_txt = paste(expected, collapse = ", "),
        fix_txt = sprintf("Add the column(s): %s", paste(missing_cols, collapse = ", ")))
  }
  if (has_header) {
    extras_idx <- setdiff(seq_len(n_col), col_map[!is.na(col_map)])
    extras_idx <- extras_idx[nzchar(header_found[extras_idx])]
    if (length(extras_idx)) {
      add("INFO", "header_extra", column = paste(header_found[extras_idx], collapse = ", "),
          fix_txt = "Not in deployments$columns: ignored by pamline (kept at the end by fix = TRUE)")
    }
  }
  if (n_col < length(expected)) {
    add("ERROR", "header_count", found = as.character(n_col), expected_txt = as.character(length(expected)),
        fix_txt = sprintf("The sheet has %d columns; deployments$columns lists %d", n_col, length(expected)))
  }

  # position check: pamline reads the first length(expected) columns by position
  pos_ok <- !is.na(col_map) & col_map == seq_along(expected)
  moved <- which(!is.na(col_map) & !pos_ok)
  if (length(moved)) {
    in_front <- !is.na(col_map) & col_map <= length(expected)
    leading_extras <- any(!seq_len(min(n_col, length(expected))) %in% col_map)
    actual_order <- vapply(seq_len(min(n_col, max(length(expected), n_col))), function(k) {
      j <- match(k, col_map)
      if (is.na(j)) header_found[k] else expected[j]
    }, character(1))
    suggested_columns <- actual_order
    can_config <- !leading_extras && all(in_front | is.na(col_map))
    add("ERROR", "header_order", column = paste(expected[moved], collapse = ", "),
        found = paste(header_found[seq_len(min(n_col, length(expected)))], collapse = ", "),
        expected_txt = paste(expected, collapse = ", "),
        fix_txt = if (can_config)
          sprintf("Columns are read by position. Either reorder the sheet or set deployments$columns to: [%s]",
                  paste(actual_order[seq_len(length(expected))], collapse = ", "))
        else "Columns are read by position and extra columns sit among them: reorder the sheet to match deployments$columns (fix = TRUE writes a corrected copy)")
  } else if (has_header && !length(missing_cols)) {
    # same order; mention renamed headers (names in the sheet are not used)
    renamed <- which(pam_dep_norm_name(header_found[col_map]) != pam_dep_norm_name(expected))
    had_alias <- any(vapply(acc$rows, function(r) r$check[1L] == "header_alias", logical(1)))
    if (length(renamed) && !had_alias) {
      add("INFO", "header_names", column = paste(expected[renamed], collapse = ", "),
          found = paste(header_found[col_map[renamed]], collapse = ", "),
          fix_txt = "Header names differ from deployments$columns; pamline reads by position so this is harmless")
    }
  }

  # resolved table, named by the expected columns ----------------------------
  res <- data.table::data.table(.row = which(keep))
  for (j in seq_along(expected)) {
    res[[expected[j]]] <- if (!is.na(col_map[j])) raw[[col_map[j]]][keep] else rep(NA_character_, sum(keep))
  }
  has <- function(x) x %in% names(res) && !is.na(col_map[match(x, expected)])
  rows_of <- function(idx) pam_dep_rows_txt(res$.row[idx], offset)

  # grids --------------------------------------------------------------------
  grid_raw <- if (has("grid")) res$grid else character()
  suggested_pattern <- NULL
  sheet_grids <- character()
  audio_info <- NULL
  if (has("grid")) {
    prefix <- d$grid_prefix
    legacy <- !is.null(prefix) && length(prefix) == 1L && !is.na(prefix) && nzchar(prefix)
    sheet_grids <- pam_normalise_grid(grid_raw, prefix)
    padded <- which(!is.na(grid_raw) & trimws(grid_raw) != sheet_grids)
    if (legacy && length(padded)) {
      add("INFO", "grid_legacy_prefix", column = "grid", rows = rows_of(padded),
          found = sprintf("grid_prefix: \"%s\"; %s -> %s", prefix, trimws(grid_raw[padded[1L]]), sheet_grids[padded[1L]]),
          fix_txt = "Bare numbers are padded and prefixed when read. Write the grids as in the file names, or set deployments$grid_prefix: null to use grids as written")
    }
    miss <- which(is.na(sheet_grids))
    if (length(miss)) add("ERROR", "grid_empty", column = "grid", rows = rows_of(miss),
                          fix_txt = "Every deployment needs a grid")
    g <- sheet_grids[!is.na(sheet_grids)]
    if (length(g)) {
      sh <- pam_dep_shape(g)
      tab <- sort(table(sh), decreasing = TRUE)
      if (length(tab) > 1L) {
        add("WARN", "grid_mixed_conventions", column = "grid",
            found = paste(sprintf("%s (e.g. %s, %d)", names(tab), vapply(names(tab), function(s) g[sh == s][1L], ""), as.integer(tab)), collapse = "; "),
            fix_txt = "Grids follow more than one naming convention; make sure filenames$pattern matches all of them")
      }
      lo <- tolower(g)
      cs <- tapply(g, lo, function(v) length(unique(v)))
      if (any(cs > 1L)) {
        add("WARN", "grid_case_variants", column = "grid",
            found = paste(unlist(lapply(names(cs)[cs > 1L], function(k) paste(unique(g[lo == k]), collapse = "/"))), collapse = "; "),
            fix_txt = "The same grid is written with different capitals; grids are matched case-sensitively")
      }
      bad_chr <- which(!is.na(sheet_grids) & (grepl("[/\\\\:*?\"<>|]", sheet_grids) | grepl("[. ]$", sheet_grids)))
      if (length(bad_chr)) {
        add("ERROR", "grid_bad_characters", column = "grid", rows = rows_of(bad_chr),
            found = paste(unique(sheet_grids[bad_chr]), collapse = ", "),
            fix_txt = "Grids become folder names: avoid / \\ : * ? \" < > | and a trailing dot or space")
      }
      us <- unique(g[grepl("_", g)])
      if (length(us)) {
        add("WARN", "grid_underscore", column = "grid", found = paste(us, collapse = ", "),
            fix_txt = "Underscores make site ids such as '<grid>_<deployment_id>' ambiguous; prefer '-'")
      }
    }

    # regex of the config against the sheet grids
    sub_rx <- pam_dep_grid_subpattern(cfg$filenames$pattern)
    if (is.na(sub_rx)) {
      add("ERROR", "pattern_no_grid_group", column = "filenames$pattern", found = as.character(cfg$filenames$pattern),
          expected_txt = "a named group (?<grid>...), plus (?<date>...) and (?<time>...)",
          fix_txt = "filenames$pattern must capture grid, date and time as named groups")
    } else {
      miss_nm <- setdiff(c("date", "time"), regmatches(cfg$filenames$pattern,
                         gregexpr("(?<=\\(\\?<)[a-z]+(?=>)", cfg$filenames$pattern, perl = TRUE))[[1L]])
      if (length(miss_nm)) {
        add("ERROR", "pattern_missing_groups", column = "filenames$pattern",
            found = paste(miss_nm, collapse = ", "),
            fix_txt = sprintf("filenames$pattern needs the named group(s): %s", paste(miss_nm, collapse = ", ")))
      }
      fits <- tryCatch(grepl(paste0("^(?:", sub_rx, ")$"), g, perl = TRUE), error = function(e) rep(NA, length(g)))
      if (anyNA(fits)) {
        add("ERROR", "pattern_invalid", column = "filenames$pattern", fix_txt = "The grid group is not a valid regex")
      } else if (any(!fits)) {
        add("ERROR", "grid_vs_pattern", column = "grid",
            found = paste(utils::head(unique(g[!fits]), 6L), collapse = ", "),
            expected_txt = sprintf("grid group: %s", sub_rx),
            fix_txt = "These grids can never appear in a file name matched by filenames$pattern, so their audio will not match a deployment. Change the grid group of filenames$pattern (see the suggested pattern) or the sheet")
        suggested_pattern <- sprintf("(see below)")
      }
    }

    # audio file names -------------------------------------------------------
    if (is.null(files) && !is.null(audio_dir) && length(audio_dir) == 1L && dir.exists(audio_dir)) {
      files <- pam_list_audio(audio_dir)
    }
    if (length(files)) {
      if (length(files) > max_files) files <- files[seq_len(max_files)]
      fn <- basename(files)
      parsed <- tryCatch(
        suppressWarnings(pam_parse_filenames(files, cfg$filenames$pattern, cfg$filenames$timezone)),
        error = function(e) NULL)
      if (is.null(parsed)) {
        audio_info <- NULL
      } else {
        bad <- which(!parsed$valid_name)
        audio_grids <- unique(parsed$grid[!is.na(parsed$grid)])
        audio_info <- list(n_files = length(files), n_unmatched = length(bad), grids = audio_grids)
        if (length(bad)) {
          add("ERROR", "audio_names_vs_pattern", column = "filenames$pattern",
              found = sprintf("%d of %d file names do not match, e.g. %s", length(bad), length(files),
                              paste(utils::head(fn[bad], 3L), collapse = ", ")),
              fix_txt = "Adapt filenames$pattern to your file names (see the suggested pattern) or standardize the audio with Stage 0, which names files <grid>_YYYYMMDD_HHMMSS")
        }
        only_audio <- setdiff(audio_grids, g)
        only_sheet <- setdiff(unique(g), audio_grids)
        num_sheet <- length(g) > 0L && all(grepl("^[0-9]+$", g))
        if (length(only_audio) && length(only_sheet)) {
          strip <- function(z) tolower(sub("^0+", "", gsub("[^A-Za-z0-9]", "", gsub("^[A-Za-z]+", "", z))))
          near_case <- only_audio[tolower(trimws(only_audio)) %in% tolower(trimws(only_sheet))]
          near_num <- only_audio[strip(only_audio) %in% strip(only_sheet)]
          if (length(near_case)) {
            add("WARN", "grid_case_mismatch", column = "grid", found = paste(near_case, collapse = ", "),
                fix_txt = "Audio and sheet spell these grids with different capitals; they will not match. Edit the sheet to match the file names")
          }
          if (num_sheet && length(near_num)) {
            add("ERROR", "grid_numeric_vs_prefixed", column = "grid",
                found = sprintf("sheet: %s | audio: %s", paste(utils::head(only_sheet, 3L), collapse = ", "),
                                paste(utils::head(near_num, 3L), collapse = ", ")),
                fix_txt = "The sheet has bare numbers but the file names use a prefixed grid. Write the grids in the sheet exactly as in the file names, or set deployments$grid_prefix (legacy padding) / capture bare numbers in filenames$pattern")
          }
        }
        if (length(only_audio)) {
          add("WARN", "grid_audio_without_deployment", column = "grid",
              found = paste(utils::head(only_audio, 10L), collapse = ", "),
              fix_txt = "Audio exists for these grids but the sheet has no deployment with this exact name")
        }
        if (length(only_sheet)) {
          add("WARN", "grid_deployment_without_audio", column = "grid",
              found = paste(utils::head(only_sheet, 10L), collapse = ", "),
              fix_txt = "The sheet has these grids but no audio file name carries them")
        }
      }
      sp <- pam_dep_suggest_pattern(fn, g)
      if (!is.null(sp)) {
        cur_ok <- !is.null(parsed) && all(parsed$valid_name)
        grids_fit <- !is.na(sub_rx) && isTRUE(all(grepl(paste0("^(?:", sub_rx, ")$"), g, perl = TRUE)))
        if (!cur_ok || !grids_fit) {
          suggested_pattern <- sp
          sugg_ok <- all(grepl(sp, fn, perl = TRUE))
          add("INFO", "pattern_suggestion", column = "filenames$pattern", found = sp,
              fix_txt = if (sugg_ok) "Suggested from your file names and grids (matches every sampled file); review it before use"
              else "Suggested from your file names; some sampled files do not fit it, so review it")
        }
      } else if (!is.null(parsed) && !all(parsed$valid_name)) {
        add("WARN", "pattern_not_inferred", column = "filenames$pattern",
            fix_txt = "File names do not look like <grid>_YYYYMMDD_HHMMSS; run Stage 0 standardization or write filenames$pattern by hand")
      }
    }
    if (identical(suggested_pattern, "(see below)")) {
      suggested_pattern <- sprintf("^(?<grid>%s)_(?<date>\\d{8})_(?<time>\\d{6})(_chunk\\d+)?\\.(flac|wav)$",
                                   pam_dep_grid_regex(g))
      add("INFO", "pattern_suggestion", column = "filenames$pattern", found = suggested_pattern,
          fix_txt = "Built from the grids in the sheet, assuming standardized names <grid>_YYYYMMDD_HHMMSS; review it before use")
    }
  }

  # ids, coordinates ---------------------------------------------------------
  if (has("deployment_id")) {
    dup <- which(!is.na(res$deployment_id) & duplicated(res$deployment_id) |
                   !is.na(res$deployment_id) & duplicated(res$deployment_id, fromLast = TRUE))
    if (length(dup)) add("ERROR", "deployment_id_duplicate", column = "deployment_id", rows = rows_of(dup),
                         found = paste(unique(res$deployment_id[dup]), collapse = ", "),
                         fix_txt = "deployment_id must be unique")
    nid <- which(is.na(res$deployment_id))
    if (length(nid)) add("ERROR", "deployment_id_missing", column = "deployment_id", rows = rows_of(nid),
                         fix_txt = "Every deployment needs an id")
  }
  if (has("latitude") && has("longitude")) {
    lat <- suppressWarnings(as.numeric(res$latitude)); lon <- suppressWarnings(as.numeric(res$longitude))
    nn <- which((!is.na(res$latitude) & is.na(lat)) | (!is.na(res$longitude) & is.na(lon)))
    if (length(nn)) add("ERROR", "coordinates_not_numeric", column = "latitude, longitude", rows = rows_of(nn),
                        found = paste(utils::head(unique(c(res$latitude[nn], res$longitude[nn])), 4L), collapse = ", "),
                        fix_txt = "Use decimal degrees (10.32), not degrees/minutes or text")
    sw <- which(!is.na(lat) & !is.na(lon) & abs(lat) > 90 & abs(lon) <= 90)
    if (length(sw)) add("WARN", "coordinates_swapped", column = "latitude, longitude", rows = rows_of(sw),
                        fix_txt = "Latitude is outside +-90 while longitude is not: the two may be swapped")
    oor <- which(!is.na(lat) & !is.na(lon) & (abs(lat) > 90 | abs(lon) > 180) & !(abs(lat) > 90 & abs(lon) <= 90))
    if (length(oor)) add("ERROR", "coordinates_out_of_range", column = "latitude, longitude", rows = rows_of(oor),
                         fix_txt = "Latitude must be within +-90 and longitude within +-180")
    nc <- which(is.na(res$latitude) | is.na(res$longitude))
    if (length(nc)) add("WARN", "coordinates_missing", column = "latitude, longitude", rows = rows_of(nc),
                        fix_txt = "Missing coordinates are left empty in the master table and the export")
  }

  # dates and times ----------------------------------------------------------
  clean_date <- function(x) gsub("[./]", "-", trimws(x))
  clean_time <- function(x) sub("^(\\d{1,2}:\\d{2}):\\d{2}$", "\\1", gsub("\\.", ":", trimws(x)))
  alt_formats <- c("%d-%m-%Y", "%m-%d-%Y", "%Y-%m-%d")
  date_cols <- intersect(c("deploy_date", "retrieve_date"), expected[!is.na(col_map)])
  date_fix <- list()
  for (cl in date_cols) {
    x <- clean_date(res[[cl]])
    present <- which(!is.na(x))
    if (!length(present)) next
    cur <- pam_dep_parse_date(x, d$date_format)
    shape_ok <- grepl("^\\d{1,4}-\\d{1,2}-\\d{1,4}$", x)
    failing <- which(!is.na(x) & (is.na(cur) | !shape_ok))
    if (!length(failing)) next
    ok_fmt <- vapply(alt_formats, function(f) all(!is.na(pam_dep_parse_date(x[present], f)) & shape_ok[present]), logical(1))
    cand <- alt_formats[ok_fmt]
    if (length(cand) == 1L) {
      date_fix[[cl]] <- cand
      add("WARN", "date_format", column = cl, rows = rows_of(failing),
          found = paste(utils::head(res[[cl]][failing], 3L), collapse = ", "),
          expected_txt = d$date_format,
          fix_txt = sprintf("Every value fits %s: set deployments$date_format to \"%s\", or rewrite the column (fix = TRUE)", cand, cand))
    } else if (length(cand) > 1L) {
      add("WARN", "date_ambiguous", column = cl, rows = rows_of(failing),
          found = paste(utils::head(res[[cl]][failing], 3L), collapse = ", "),
          expected_txt = d$date_format,
          fix_txt = sprintf("Day and month cannot be told apart (fits %s); pick the format and set deployments$date_format", paste(cand, collapse = " or ")))
    } else {
      add("ERROR", "date_unparseable", column = cl, rows = rows_of(failing),
          found = paste(utils::head(res[[cl]][failing], 3L), collapse = ", "),
          expected_txt = d$date_format,
          fix_txt = "These dates fit none of the usual formats (dd-mm-yyyy, mm-dd-yyyy, yyyy-mm-dd); correct them")
    }
  }
  time_cols <- intersect(c("deploy_time", "retrieve_time"), expected[!is.na(col_map)])
  for (cl in time_cols) {
    x <- clean_time(res[[cl]])
    miss_t <- which(is.na(x))
    if (cl == "retrieve_time" && length(miss_t)) {
      add("WARN", "recovery_time_blank", column = cl, rows = rows_of(miss_t),
          fix_txt = sprintf("Blank: end of day (%s) is assumed", d$default_recovery_time))
    } else if (length(miss_t)) {
      add("ERROR", "time_missing", column = cl, rows = rows_of(miss_t), fix_txt = "Deployment times are required")
    }
    present <- which(!is.na(x))
    bad <- present[is.na(strptime(x[present], d$time_format, tz = "UTC"))]
    if (length(bad)) {
      add("ERROR", "time_format", column = cl, rows = rows_of(bad),
          found = paste(utils::head(res[[cl]][bad], 3L), collapse = ", "), expected_txt = d$time_format,
          fix_txt = sprintf("Write times as %s (e.g. 18:30) or change deployments$time_format", d$time_format))
    }
    changed <- present[!is.na(res[[cl]][present]) & res[[cl]][present] != x[present] &
                         !is.na(strptime(x[present], d$time_format, tz = "UTC"))]
    if (length(changed)) {
      add("INFO", "time_repaired", column = cl, rows = rows_of(changed),
          found = paste(utils::head(res[[cl]][changed], 3L), collapse = ", "),
          fix_txt = "Repaired when read (seconds dropped, '.' -> ':'); fix = TRUE rewrites them")
    }
  }

  # parsed-table checks (overlaps, recovery before deployment, repaired years) -
  core <- c("deployment_id", "grid", "deploy_date", "deploy_time", "retrieve_date", "retrieve_time",
            "latitude", "longitude", "recorder")
  if (all(core %in% expected[!is.na(col_map)]) && nrow(res)) {
    tbl <- data.table::copy(res[, expected, with = FALSE])
    cleaned <- tryCatch(withCallingHandlers(
      pam_clean_deployments(tbl, cfg),
      warning = function(w) {
        add("INFO", "recovery_year_repaired", column = "retrieve_date", found = conditionMessage(w),
            fix_txt = "The recovery year looked wrong (e.g. 0206) and was replaced by the deployment year; correct it in the sheet")
        invokeRestart("muffleWarning")
      }), error = function(e) NULL)
    if (!is.null(cleaned)) {
      iss <- pam_check_deployments(cleaned)
      if (nrow(iss)) {
        iss <- iss[!grepl("recovery time blank", iss$issue), ]
        for (k in seq_len(nrow(iss))) {
          add(if (grepl("overlaps|before", iss$issue[k])) "ERROR" else "WARN", "deployment_window",
              column = "deployment_id", found = sprintf("%s (grid %s)", iss$deployment_id[k], iss$grid[k]),
              fix_txt = iss$issue[k])
        }
      }
    }
  }

  # config drift against the template ----------------------------------------
  tpl_path <- system.file("extdata", "config_template.yml", package = "pamline")
  if (nzchar(tpl_path)) {
    tpl <- yaml::read_yaml(tpl_path)$deployments
    diffs <- character()
    if (!identical(as.character(unlist(tpl$columns)), expected)) {
      diffs <- c(diffs, sprintf("columns: [%s]", paste(expected, collapse = ", ")))
    }
    for (k in c("date_format", "time_format", "default_recovery_time", "has_header")) {
      if (!is.null(d[[k]]) && !identical(d[[k]], tpl[[k]])) diffs <- c(diffs, sprintf("%s: %s", k, format(d[[k]])))
    }
    if (length(diffs)) {
      add("INFO", "config_differs_from_template", column = "deployments", found = paste(diffs, collapse = "; "),
          fix_txt = "Fine if intentional; these differ from the config template")
    }
  }

  fixed <- NULL
  if (isTRUE(fix)) {
    fixed <- pam_dep_write_fixed(raw, header_found, has_header, expected, col_map, keep,
                                 d, date_fix, path, out, offset)
  }

  rep <- finish(list(header_found = header_found[nzchar(header_found)], header_expected = expected,
                     suggested_columns = suggested_columns, suggested_pattern = suggested_pattern,
                     fixed = fixed))
  if (isTRUE(strict) && !rep$ok) {
    rlang::abort(c("The deployment sheet has errors; fix them before running Stage 1.",
                   i = sprintf("%d error(s): print the report for details.", sum(rep$issues$severity == "ERROR"))))
  }
  rep
}

# write the corrected copy and the change log -------------------------------------
pam_dep_write_fixed <- function(raw, header_found, has_header, expected, col_map, keep,
                                d, date_fix, path, out, offset) {
  if (is.null(out)) {
    out <- file.path(dirname(path), paste0(tools::file_path_sans_ext(basename(path)), "_fixed.csv"))
  }
  changes_path <- file.path(dirname(out), paste0(tools::file_path_sans_ext(basename(out)), "_changes.csv"))
  rows <- which(keep)
  n <- length(rows)
  out_dt <- data.table::data.table(.i = seq_len(n))
  log_env <- new.env(parent = emptyenv())
  log_env$rows <- list()
  log_add <- function(col, old, new) {
    ch <- which((!is.na(old) & !is.na(new) & old != new) | xor(is.na(old), is.na(new)))
    if (length(ch)) {
      log_env$rows[[length(log_env$rows) + 1L]] <- data.table::data.table(
        row = rows[ch] + offset, column = col, old = old[ch], new = new[ch])
    }
  }
  clean_date <- function(x) gsub("[./]", "-", trimws(x))
  clean_time <- function(x) sub("^(\\d{1,2}:\\d{2}):\\d{2}$", "\\1", gsub("\\.", ":", trimws(x)))
  for (j in seq_along(expected)) {
    cl <- expected[j]
    old <- if (!is.na(col_map[j])) raw[[col_map[j]]][keep] else rep(NA_character_, n)
    new <- old
    if (cl %in% c("deploy_date", "retrieve_date")) {
      x <- clean_date(old)
      fmt <- if (!is.null(date_fix[[cl]])) date_fix[[cl]] else d$date_format
      p <- pam_dep_parse_date(x, fmt)
      new[!is.na(x)] <- x[!is.na(x)]
      ok <- !is.na(p)
      new[ok] <- format(p[ok], d$date_format)
    } else if (cl %in% c("deploy_time", "retrieve_time")) {
      x <- clean_time(old)
      p <- strptime(x, d$time_format, tz = "UTC")
      new[!is.na(x)] <- x[!is.na(x)]
      ok <- !is.na(p)
      new[ok] <- format(p[ok], d$time_format)
    }
    log_add(cl, old, new)
    out_dt[[cl]] <- new
  }
  extra <- if (has_header) setdiff(seq_len(ncol(raw)), col_map[!is.na(col_map)]) else integer()
  extra <- extra[nzchar(header_found[extra])]
  for (k in extra) out_dt[[header_found[k]]] <- raw[[k]][keep]
  out_dt[[".i"]] <- NULL
  data.table::fwrite(out_dt, out, na = "")
  changes <- if (length(log_env$rows)) data.table::rbindlist(log_env$rows) else
    data.table::data.table(row = integer(), column = character(), old = character(), new = character())
  data.table::fwrite(changes, changes_path)
  list(file = out, changes = changes_path, n_changed = nrow(changes))
}

#' @export
print.pam_deployment_report <- function(x, ...) {
  iss <- x$issues
  cat(sprintf("Deployment sheet check: %d error(s), %d warning(s), %d note(s)\n",
              sum(iss$severity == "ERROR"), sum(iss$severity == "WARN"), sum(iss$severity == "INFO")))
  if (!nrow(iss)) {
    cat("  nothing to change\n")
  } else {
    for (k in seq_len(nrow(iss))) {
      r <- iss[k]
      cat(sprintf("\n[%s] %s%s%s\n", r$severity, r$check,
                  if (!is.na(r$column)) sprintf(" (%s)", r$column) else "",
                  if (!is.na(r$rows)) sprintf(", row %s", r$rows) else ""))
      if (!is.na(r$found)) cat("  found:    ", r$found, "\n", sep = "")
      if (!is.na(r$expected)) cat("  expected: ", r$expected, "\n", sep = "")
      if (!is.na(r$fix)) cat("  change:   ", r$fix, "\n", sep = "")
    }
  }
  if (!is.null(x$suggested_columns)) {
    cat("\nSuggested deployments$columns (if you keep the sheet as it is):\n  [",
        paste(x$suggested_columns, collapse = ", "), "]\n", sep = "")
  }
  if (!is.null(x$suggested_pattern) && !identical(x$suggested_pattern, "(see below)")) {
    cat("\nSuggested filenames$pattern (review before use):\n  pattern: \"",
        gsub("\\\\", "\\\\\\\\", x$suggested_pattern), "\"\n", sep = "")
  }
  if (!is.null(x$fixed)) {
    cat(sprintf("\nCorrected copy: %s\nChange log (%d cells): %s\n", x$fixed$file, x$fixed$n_changed, x$fixed$changes))
  }
  invisible(x)
}
