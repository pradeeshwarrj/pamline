# Stage 8: Pieces of the report page

#' Text for HTML (internal)
#' @keywords internal
#' @noRd
pam_rep_esc <- function(x) {
  x <- gsub("&", "&amp;", as.character(x), fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE); x <- gsub(">", "&gt;", x, fixed = TRUE)
  gsub("\"", "&quot;", x, fixed = TRUE)
}

#' `**bold**` to HTML, everything else escaped (internal)
#' @keywords internal
#' @noRd
pam_rep_bold <- function(x) gsub("\\*\\*(.+?)\\*\\*", "<b>\\1</b>", pam_rep_esc(x), perl = TRUE)

#' Raw HTML block for the template (internal)
#' @keywords internal
#' @noRd
pam_rep_raw <- function(...) cat("\n\n```{=html}\n", ..., "\n```\n\n", sep = "")

#' Table of the report (internal)
#'
#' @param x A data.frame.
#' @param names Column headings.
#' @param html HTML output? Otherwise a Markdown table.
#' @param show Rows shown at first; a button shows the others.
#' @param search Add a search box?
#' @param raw Columns that already hold HTML.
#' @param sort Values to sort by, a list with one vector (or NULL) per column.
#' @return Nothing; the table is printed.
#' @keywords internal
#' @noRd
pam_rep_table <- function(x, names, html = TRUE, show = 12L, search = nrow(x) > 12L, raw = character(), sort = list()) {
  if (is.null(x) || !nrow(x)) return(invisible(NULL))
  x <- as.data.frame(x)
  numeric <- vapply(x, is.numeric, logical(1))
  text <- lapply(seq_along(x), function(j) {
    v <- x[[j]]
    s <- if (is.numeric(v)) ifelse(is.na(v), "", if (all(v == round(v), na.rm = TRUE)) pam_rep_num(v) else pam_rep_num(v, 2L)) else
      ifelse(is.na(v), "", as.character(v))
    if (html && !base::names(x)[j] %in% raw) pam_rep_esc(s) else s
  })
  if (!html) {
    d <- as.data.frame(text, optional = TRUE); base::names(d) <- names
    print(knitr::kable(d, align = ifelse(numeric, "r", "l"), row.names = FALSE))
    cat("\n")
    return(invisible(NULL))
  }
  cls <- ifelse(numeric, " class=\"n\"", "")
  dates <- vapply(seq_along(x), function(j) length(sort) >= j && inherits(sort[[j]], "Date"), logical(1))
  tdc <- ifelse(dates, " class=\"d\"", cls)
  cells <- vapply(seq_along(x), function(j) {
    key <- if (length(sort) >= j && !is.null(sort[[j]])) sort[[j]] else x[[j]]
    key <- if (inherits(key, "Date")) as.numeric(key) else if (is.numeric(key)) key else tolower(as.character(key))
    sprintf("<td%s data-k=\"%s\">%s</td>", tdc[j], ifelse(is.na(key), "", pam_rep_esc(key)), text[[j]])
  }, character(nrow(x)))
  cells <- matrix(cells, nrow = nrow(x))
  rows <- sprintf("<tr%s>%s</tr>", ifelse(seq_len(nrow(x)) > show, " class=\"more\"", ""), apply(cells, 1L, paste, collapse = ""))
  pam_rep_raw(
    "<div class=\"tbl\">",
    if (search) "<input type=\"search\" class=\"find\" placeholder=\"Search\" aria-label=\"Search this table\">",
    "<div class=\"scroll\"><table><thead><tr>",
    paste0("<th", cls, " scope=\"col\"><button type=\"button\">", pam_rep_esc(names), "</button></th>", collapse = ""),
    "</tr></thead><tbody>\n", paste(rows, collapse = "\n"), "\n</tbody></table></div>",
    if (nrow(x) > show) sprintf("<button type=\"button\" class=\"all\">Show all %s</button>", pam_rep_num(nrow(x))),
    "</div>")
}

#' Best clip of the most detected species, as picture and sound (internal)
#'
#' A clip judged correct comes first, then the highest score; clips judged
#' incorrect are never used.
#' @param cfg A `pam_config` object.
#' @param data List from `pam_report_data()`.
#' @param n Number of species.
#' @return A list with one element per species, or NULL.
#' @keywords internal
#' @noRd
pam_report_clips <- function(cfg, data, n = 6L) {
  det <- data$detections; sp <- pam_rep_top(data, n)
  if (is.null(det) || is.null(sp) || !all(c("rel", "start_time", "end_time", "confidence") %in% names(det))) return(NULL)
  det <- data.table::copy(det)
  if (!"scientific_name" %in% names(det)) det[, scientific_name := sub("_.*$", "", species)]
  det[, verdict := NA_character_]
  v <- data$reviewed
  if (!is.null(v) && all(c("rel", "scientific_name", "start_time", "verdict") %in% names(v))) {
    v <- unique(v[, .(rel, scientific_name, start_time = as.numeric(start_time), verdict)], by = c("rel", "scientific_name", "start_time"))
    det[, start_time := as.numeric(start_time)]
    det[v, verdict := i.verdict, on = c("rel", "scientific_name", "start_time")]
  }
  dir <- withr::local_tempdir()
  out <- lapply(seq_len(nrow(sp)), function(i) {
    d <- det[scientific_name == sp$scientific_name[i] & !verdict %in% c("incorrect", "disagreement")]
    d <- d[order(!verdict %in% "correct", -as.numeric(confidence))]
    # a few tries, in case a recording was moved since
    for (j in seq_len(min(3L, nrow(d)))) {
      path <- file.path(cfg$paths$audio_standardized, d$rel[j])
      if (!file.exists(path)) next
      one <- tryCatch(suppressWarnings(pam_report_clip(path, d$start_time[j], d$end_time[j], file.path(dir, paste0("c", i, "_", j)))),
                      error = function(e) NULL)
      if (is.null(one)) next
      return(c(one, list(common_name = sp$common_name[i], scientific_name = sp$scientific_name[i], events = sp$events[i],
                         confidence = as.numeric(d$confidence[j]), checked = d$verdict[j] %in% "correct",
                         site_id = as.character(if ("site_id" %in% names(d)) d$site_id[j] else d$grid[j]),
                         when = substr(as.character(d$detection_datetime[j]), 1L, 16L))))
    }
    NULL
  })
  out <- out[lengths(out) > 0L]
  if (length(out)) out else NULL
}

#' Picture and sound of a piece of a recording (internal)
#' @param path Recording.
#' @param from,to Seconds.
#' @param stem Path of the temporary files, without extension.
#' @return A list with data URIs `image` and `audio` (NULL when it could not
#'   be made).
#' @keywords internal
#' @noRd
pam_report_clip <- function(path, from, to, stem) {
  # 6 s at most, with the detection in the middle
  mid <- (from + min(to, from + 6)) / 2
  from <- max(0, mid - max(1.5, min(3, (to - from) / 2))); to <- from + 2 * (mid - from)
  s <- pam_lab_spectrogram(path, from, to, nfft = 512L, max_hz = 12000)
  img <- pam_lab_raster(pam_lab_scale(s$db, contrast = 55), pam_rep_spectrum(), max_cols = 520L, max_rows = 220L)
  p <- ggplot2::ggplot() +
    ggplot2::annotation_raster(img, xmin = 0, xmax = 1, ymin = 0, ymax = 1, interpolate = TRUE) +
    ggplot2::coord_cartesian(xlim = c(0, 1), ylim = c(0, 1), expand = FALSE) + ggplot2::theme_void()
  png <- paste0(stem, ".png")
  ggplot2::ggsave(png, p, width = 5.2, height = 2.2, dpi = 100)
  uri <- function(f, type) paste0("data:", type, ";base64,", gsub("\\s", "", jsonlite::base64_enc(readBin(f, "raw", file.size(f)))))
  audio <- tryCatch({
    mp3 <- paste0(stem, ".mp3")
    suppressMessages(av::av_audio_convert(path, mp3, channels = 1L, bit_rate = 64000L, start_time = from, total_time = to - from, verbose = FALSE))
    uri(mp3, "audio/mpeg")
  }, error = function(e) NULL)
  list(image = uri(png, "image/png"), audio = audio, seconds = to - from, top_khz = max(s$freqs) / 1000)
}

#' Colours of the spectrograms, dark green to cream (internal)
#' @keywords internal
#' @noRd
pam_rep_spectrum <- function() {
  t <- seq(0, 1, length.out = 128L)
  at <- c(0, 0.45, 0.75, 1)
  ch <- function(v) stats::approx(at, v, t)$y / 255
  mapply(function(r, g, b) sprintf("#%02X%02X%02X", as.integer(r * 255), as.integer(g * 255), as.integer(b * 255)),
         ch(c(30, 47, 201, 250)), ch(c(42, 102, 176, 243)), ch(c(36, 74, 106, 220)))
}

#' Cards of the clips (internal)
#' @keywords internal
#' @noRd
pam_rep_clip_cards <- function(clips) {
  if (is.null(clips)) return(invisible(NULL))
  cards <- vapply(clips, function(k) {
    paste0("<figure class=\"pf\"><figcaption><b>", pam_rep_esc(k$common_name), "</b><i>", pam_rep_esc(k$scientific_name), "</i></figcaption>",
           "<img alt=\"Spectrogram of ", pam_rep_esc(k$common_name), "\" src=\"", k$image, "\">",
           if (!is.null(k$audio)) paste0("<audio controls preload=\"none\" src=\"", k$audio, "\"></audio>"),
           "<p>", pam_rep_esc(sprintf("%s, %s, score %s, %s. %s s, up to %s kHz.", k$site_id, k$when, pam_rep_num(k$confidence, 2L),
                                      if (k$checked) "reviewed as correct" else "not reviewed", pam_rep_num(k$seconds, 1L), pam_rep_num(k$top_khz))),
           "</p></figure>")
  }, character(1))
  pam_rep_raw("<div class=\"prof\">", paste(cards, collapse = "\n"), "</div>")
}

#' Which sections go into the report (internal)
#'
#' @param data List from `pam_report_data()`.
#' @param sections Wanted sections.
#' @return A list: `show` (section names in order) and `missing`, a named
#'   vector with the reason why a wanted section has nothing to show.
#' @keywords internal
#' @noRd
pam_report_plan <- function(data, sections = pam_report_sections()) {
  has <- function(x) !is.null(x) && NROW(x) > 0L
  ok <- c(findings = length(data$findings) > 0L,
          effort = has(data$effort) || has(data$funnel) || has(data$quality),
          species = has(data$species_summary),
          sites = has(data$richness_sites),
          activity = has(data$activity_density) || has(data$activity_week),
          reliability = has(data$by_threshold) || has(data$precision) || has(data$recall) || has(data$calibration) || has(data$thresholds),
          occupancy = has(data$occupancy), soundscape = has(data$soundscape), methods = has(data$methods))
  why <- c(findings = "nothing to report yet",
           effort = "the recordings have not been scanned (Stage 1)",
           species = "no cleaned detections (Stage 4)",
           sites = "needs scanned recordings and cleaned detections (Stages 1 and 4)",
           activity = "needs scanned recordings and cleaned detections (Stages 1 and 4)",
           reliability = "no clips have been reviewed (Stage 5)",
           occupancy = "no detection histories (Stage 6)",
           soundscape = "no acoustic indices (Stage 2b)", methods = "no settings")
  wanted <- intersect(pam_report_sections(), sections)
  list(show = wanted[ok[wanted]], missing = why[wanted[!ok[wanted]]])
}
