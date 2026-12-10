#' Number of display windows of a recording (internal)
#'
#' @param duration Recording length in seconds.
#' @param window_s Window length in seconds.
#' @return Integer, at least 1.
#' @keywords internal
#' @noRd
pam_lab_n_windows <- function(duration, window_s) {
  if (!is.finite(duration) || duration <= 0) return(1L)
  max(1L, as.integer(ceiling(duration / window_s - 1e-9)))
}

#' Start and end of a display window (internal)
#'
#' @param duration Recording length in seconds.
#' @param window_s Window length in seconds.
#' @param index Window number (clamped to the valid range).
#' @return Numeric `c(start, end)`; the last window is shorter.
#' @keywords internal
#' @noRd
pam_lab_window_bounds <- function(duration, window_s, index) {
  n <- pam_lab_n_windows(duration, window_s)
  index <- min(max(1L, as.integer(index)), n)
  start <- (index - 1L) * window_s
  c(start, if (is.finite(duration)) min(duration, start + window_s) else start + window_s)
}

#' Window number that holds a time (internal)
#' @keywords internal
#' @noRd
pam_lab_window_of <- function(time, duration, window_s) {
  n <- pam_lab_n_windows(duration, window_s)
  min(max(1L, as.integer(floor(time / window_s)) + 1L), n)
}

#' Colour palette of the spectrogram (internal)
#'
#' @param name `"viridis"` or `"grey"`.
#' @param n Number of colours.
#' @return Character vector of `#RRGGBB` colours from quiet to loud.
#' @keywords internal
#' @noRd
pam_lab_palette <- function(name = c("viridis", "grey"), n = 256L) {
  name <- match.arg(name)
  anchors <- if (name == "viridis") {
    rbind(c(68, 1, 84), c(72, 40, 120), c(62, 74, 137), c(49, 104, 142), c(38, 130, 142),
          c(31, 158, 137), c(53, 183, 121), c(109, 205, 89), c(180, 222, 44), c(253, 231, 37))
  } else {
    rbind(c(250, 250, 250), c(0, 0, 0))
  }
  pos <- seq(0, 1, length.out = nrow(anchors))
  at <- seq(0, 1, length.out = n)
  ch <- vapply(1:3, function(j) stats::approx(pos, anchors[, j], xout = at)$y, numeric(n))
  sprintf("#%02X%02X%02X", round(ch[, 1]), round(ch[, 2]), round(ch[, 3]))
}

#' Short-time Fourier transform of a mono signal (internal)
#'
#' Hann-windowed frames, one `stats::mvfft()` call. The hop is half the FFT
#' size, or larger if that would give more than `max_frames` frames.
#'
#' @param x Numeric samples.
#' @param rate Sample rate in Hz.
#' @param nfft FFT size (512, 1024 or 2048).
#' @param max_hz Highest frequency to keep (`NULL`: the Nyquist frequency).
#' @param max_frames Cap on the number of time frames.
#' @return A list: `db` (matrix, rows are frequencies from low to high, columns
#'   are frames, in dB), `times` (frame centres in seconds from the first
#'   sample) and `freqs` (Hz).
#' @keywords internal
#' @noRd
pam_lab_stft <- function(x, rate, nfft = 1024L, max_hz = NULL, max_frames = 2400L) {
  nfft <- as.integer(nfft)
  n <- length(x)
  if (n < nfft) x <- c(x, numeric(nfft - n))
  n <- length(x)
  hop <- max(nfft %/% 2L, as.integer(ceiling((n - nfft) / max_frames)))
  starts <- seq.int(0L, n - nfft, by = hop)
  idx <- outer(seq_len(nfft), starts, "+")
  hann <- 0.5 - 0.5 * cos(2 * pi * (seq_len(nfft) - 1L) / (nfft - 1L))
  fr <- matrix(x[idx], nrow = nfft) * hann
  sp <- stats::mvfft(fr)
  top <- if (is.null(max_hz)) nfft %/% 2L else min(nfft %/% 2L, as.integer(floor(max_hz / rate * nfft)))
  top <- max(top, 2L)
  p <- Mod(sp[seq_len(top + 1L), , drop = FALSE])^2 / sum(hann^2)
  list(db = 10 * log10(p + 1e-12),
       times = (starts + nfft / 2) / rate,
       freqs = (seq_len(top + 1L) - 1L) * rate / nfft)
}

#' Scale dB values to 0..1 for display (internal)
#'
#' The loudest value (plus `gain`) is 1 and everything `contrast` dB quieter
#' is 0.
#'
#' @param db Matrix in dB.
#' @param contrast Dynamic range in dB.
#' @param gain Shift of the top in dB.
#' @return Matrix of the same shape, values in [0, 1].
#' @keywords internal
#' @noRd
pam_lab_scale <- function(db, contrast = 60, gain = 0) {
  top <- stats::quantile(db, 0.999, names = FALSE, na.rm = TRUE) + gain
  z <- (db - (top - contrast)) / contrast
  z[z < 0] <- 0
  z[z > 1] <- 1
  z
}

#' Turn a scaled matrix into an image of colours (internal)
#'
#' @param z Matrix in [0, 1] with frequencies in rows, low to high.
#' @param palette Colour vector from `pam_lab_palette()`.
#' @param max_cols,max_rows Cap on the size of the image; larger inputs are
#'   thinned by taking every k-th column or row of the maximum.
#' @return A character matrix of colours, highest frequency in the first row.
#' @keywords internal
#' @noRd
pam_lab_raster <- function(z, palette, max_cols = 1600L, max_rows = 420L) {
  nr <- nrow(z)
  nc <- ncol(z)
  if (nc > max_cols) {
    g <- ceiling(seq_len(nc) / (nc / max_cols))
    z <- t(rowsum(t(z), g, reorder = FALSE) / as.vector(table(g)[as.character(unique(g))]))
  }
  if (nr > max_rows) {
    g <- ceiling(seq_len(nr) / (nr / max_rows))
    z <- rowsum(z, g, reorder = FALSE) / as.vector(table(g)[as.character(unique(g))])
  }
  ix <- pmin(length(palette), pmax(1L, as.integer(round(z * (length(palette) - 1L)) + 1L)))
  img <- matrix(palette[ix], nrow = nrow(z))
  img[rev(seq_len(nrow(img))), , drop = FALSE]
}

#' Spectrogram of one window of a recording (internal)
#'
#' @param path Audio file.
#' @param start_s,end_s Window in seconds.
#' @param nfft FFT size.
#' @param max_hz Highest frequency shown.
#' @return A list: `db`, `times` (absolute seconds), `freqs`, `rate`, `start`,
#'   `end`.
#' @keywords internal
#' @noRd
pam_lab_spectrogram <- function(path, start_s, end_s, nfft = 1024L, max_hz = NULL) {
  seg <- pam_label_read_segment(path, start_s, end_s, mono = TRUE)
  x <- as.numeric(seg$x[, 1L]) / 32768
  st <- pam_lab_stft(x, seg$rate, nfft = nfft, max_hz = max_hz)
  list(db = st$db, times = start_s + st$times, freqs = st$freqs, rate = seg$rate,
       start = start_s, end = end_s)
}

#' Box that contains a point, if any (internal)
#'
#' @param boxes Annotation table.
#' @param file Recording name.
#' @param x,y Time in seconds and frequency in Hz.
#' @return The `id` of the smallest box containing the point, or `NA`.
#' @keywords internal
#' @noRd
pam_lab_box_at <- function(boxes, file, x, y) {
  if (is.null(x) || is.null(y) || nrow(boxes) == 0L) return(NA_character_)
  hit <- which(boxes$file == file & !is.na(boxes$start_s) & boxes$start_s <= x & boxes$end_s >= x &
                 (is.na(boxes$low_hz) | (boxes$low_hz <= y & boxes$high_hz >= y)))
  if (length(hit) == 0L) return(NA_character_)
  area <- (boxes$end_s[hit] - boxes$start_s[hit]) *
    ifelse(is.na(boxes$high_hz[hit]), 1, boxes$high_hz[hit] - boxes$low_hz[hit])
  boxes$id[hit[which.min(area)]]
}

#' Keep a box inside the recording and the frequency range (internal)
#'
#' @return Named list `start_s`, `end_s`, `low_hz`, `high_hz`, ordered and clamped.
#' @keywords internal
#' @noRd
pam_lab_clamp_box <- function(start_s, end_s, low_hz, high_hz, duration, max_hz) {
  s <- sort(c(start_s, end_s))
  f <- sort(c(low_hz, high_hz))
  list(start_s = max(0, s[1L]), end_s = min(duration, s[2L]),
       low_hz = max(0, f[1L]), high_hz = min(max_hz, f[2L]))
}

#' Boxes of one recording (internal)
#' @keywords internal
#' @noRd
pam_lab_boxes_of <- function(ann, rec_name) {
  keep <- which(!is.na(ann$file) & ann$file == rec_name)
  ann[keep]
}

#' Steps used for axis ticks (internal)
#' @keywords internal
#' @noRd
pam_lab_time_steps <- function() {
  c(0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600)
}

#' @keywords internal
#' @noRd
pam_lab_freq_steps <- function() c(10, 20, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000, 10000)

#' Pick the step between major ticks (internal)
#'
#' The step from `steps` that gives a number of ticks closest to `target`.
#'
#' @param span Width of the axis range.
#' @param steps Allowed steps, in the unit of the axis.
#' @param target Wanted number of major ticks.
#' @return One of `steps`.
#' @keywords internal
#' @noRd
pam_lab_nice_step <- function(span, steps, target = 8) {
  if (!is.finite(span) || span <= 0) return(steps[1L])
  steps[which.min(abs(span / steps - target))]
}

#' Number of minor intervals per major step (internal)
#'
#' The first divisor (5, 4, 3, 6, 2) that gives a minor step which is itself a
#' step of the axis, so minor ticks fall on round numbers.
#'
#' @keywords internal
#' @noRd
pam_lab_minor_per <- function(step, steps) {
  for (d in c(5L, 4L, 3L, 6L, 2L)) {
    if (any(abs(steps - step / d) < 1e-9 * max(1, step))) return(d)
  }
  1L
}

#' Major and minor tick positions inside a range (internal)
#'
#' @param lo,hi Axis range.
#' @param step Step between major ticks.
#' @param minor_per Minor intervals per major step.
#' @return A list with `major` and `minor` (minor ticks that are not major).
#' @keywords internal
#' @noRd
pam_lab_ticks <- function(lo, hi, step, minor_per = 1L) {
  grid <- function(s) {
    k0 <- ceiling(lo / s - 1e-9)
    k1 <- floor(hi / s + 1e-9)
    if (k1 < k0) numeric() else round((k0:k1) * s, 10)
  }
  major <- grid(step)
  minor <- if (minor_per > 1L) setdiff(grid(step / minor_per), major) else numeric()
  list(major = major, minor = minor)
}

#' Digits needed to show multiples of a step (internal)
#' @keywords internal
#' @noRd
pam_lab_digits <- function(step, max_digits = 3L) {
  for (d in 0:max_digits) {
    if (abs(step * 10^d - round(step * 10^d)) < 1e-7) return(d)
  }
  max_digits
}

#' Frequency tick labels in kHz (internal)
#'
#' Decimals only when the step needs them.
#'
#' @param hz Tick values in Hz.
#' @param step Step between major ticks in Hz.
#' @return Character vector.
#' @keywords internal
#' @noRd
pam_lab_fmt_khz <- function(hz, step) {
  formatC(hz / 1000, format = "f", digits = pam_lab_digits(step / 1000))
}

#' How the time axis is written (internal)
#'
#' @param view_start,view_end Visible range in seconds.
#' @return `"s"` (seconds), `"ms"` (m:ss, once the view starts past 60 s) or
#'   `"hms"` (h:mm:ss, when the view reaches an hour).
#' @keywords internal
#' @noRd
pam_lab_time_mode <- function(view_start, view_end) {
  if (view_end >= 3600) "hms" else if (view_start >= 60) "ms" else "s"
}

#' Time tick labels (internal)
#'
#' @param x Tick values in seconds from the start of the recording.
#' @param step Step between major ticks in seconds.
#' @param mode See `pam_lab_time_mode()`.
#' @return Character vector.
#' @keywords internal
#' @noRd
pam_lab_fmt_time <- function(x, step, mode = "s") {
  dec <- pam_lab_digits(step)
  if (mode == "s") return(formatC(x, format = "f", digits = dec))
  h <- floor(x / 3600)
  m <- floor((x - 3600 * h) / 60)
  s <- x - 3600 * h - 60 * m
  sec <- if (dec == 0L) sprintf("%02d", as.integer(round(s))) else {
    sprintf(paste0("%0", 3L + dec, ".", dec, "f"), s)
  }
  if (mode == "hms") sprintf("%d:%02d:%s", as.integer(h), as.integer(m), sec)
  else sprintf("%d:%s", as.integer(m + 60 * h), sec)
}

#' Rows for the box tags: nudge neighbours apart (internal)
#'
#' Tags are placed left to right; a tag that would overlap an earlier one on the
#' same row moves to the next row.
#'
#' @param x Left edge of each tag.
#' @param width Width of each tag, in the same unit.
#' @param max_levels Number of rows available (the last one is reused).
#' @return Integer row numbers starting at 0, in the order of the input.
#' @keywords internal
#' @noRd
pam_lab_tag_levels <- function(x, width, max_levels = 4L) {
  n <- length(x)
  lev <- integer(n)
  if (n == 0L) return(lev)
  ends <- rep(-Inf, max_levels)
  for (i in order(x)) {
    free <- which(ends <= x[i] + 1e-9)
    k <- if (length(free)) free[1L] else which.min(ends)
    lev[i] <- k - 1L
    ends[k] <- x[i] + width[i]
  }
  lev
}

#' Text of a box tag (internal)
#'
#' @param boxes Annotation rows.
#' @param num Number of each box (its place in the recording by start time).
#' @param mode `"species"`, `"number"` or `"both"`.
#' @return Character vector (empty where there is nothing to show).
#' @keywords internal
#' @noRd
pam_lab_tag_text <- function(boxes, num, mode = c("species", "number", "both")) {
  mode <- match.arg(mode)
  sp <- ifelse(!is.na(boxes$common_name), boxes$common_name,
               ifelse(!is.na(boxes$scientific_name), boxes$scientific_name, ""))
  sp <- ifelse(nchar(sp) > 30, paste0(substr(sp, 1L, 28L), "..."), sp)
  switch(mode, species = sp, number = as.character(num),
         both = ifelse(nzchar(sp), paste0(num, ": ", sp), as.character(num)))
}

#' Colour of a box by species, the same one every time (internal)
#'
#' Colour-blind-safe colours (Okabe and Ito); the colour comes from the name, so
#' it does not change with the view or the order of the boxes.
#'
#' @param name Species labels.
#' @return Character vector of colours.
#' @keywords internal
#' @noRd
pam_lab_species_colour <- function(name) {
  pal <- c("#E69F00", "#56B4E9", "#009E73", "#F0E442", "#0072B2", "#D55E00", "#CC79A7")
  key <- tolower(trimws(ifelse(is.na(name), "", name)))
  idx <- vapply(key, function(k) strtoi(substr(pam_label_hash(k), 1L, 6L), 16L) %% length(pal) + 1L,
                integer(1), USE.NAMES = FALSE)
  pal[idx]
}

#' Look of the plots in the light and the dark theme (internal)
#' @keywords internal
#' @noRd
pam_lab_plot_colours <- function(dark = FALSE) {
  if (dark) list(bg = "#1a1e26", ink = "#e6e9ee") else list(bg = "#ffffff", ink = "#1f2328")
}

#' The spectrogram plot (internal)
#'
#' Raven-like: frequency in kHz on the left, time along the bottom, major and
#' minor ticks outside the panel, every box with a tag.
#'
#' @param spec Result of `pam_lab_spectrogram()`.
#' @param boxes Boxes of the recording (all of them: boxes are numbered by their
#'   place in the recording).
#' @param sel Ids of the selected boxes.
#' @param palette Palette name.
#' @param contrast,gain See `pam_lab_scale()`.
#' @param max_hz Unused, kept for callers.
#' @param dark Logical, dark page theme.
#' @param f_lim Optional frequency range `c(low, high)` to show (zoom).
#' @param show_labels Draw the tags.
#' @param label_text What the tags say, see `pam_lab_tag_text()`.
#' @param show_grid Draw faint lines at the major ticks.
#' @param titles Named list of axis titles: `time_s`, `time_ms`, `time_hms`, `freq`.
#' @return A ggplot.
#' @keywords internal
#' @noRd
pam_lab_spec_plot <- function(spec, boxes, sel = character(), palette = "grey",
                              contrast = 60, gain = 0, max_hz = 12000, dark = FALSE, f_lim = NULL,
                              show_labels = TRUE, label_text = "species", show_grid = FALSE,
                              titles = list()) {
  titles <- utils::modifyList(list(time_s = "Time (s)", time_ms = "Time (m:ss)",
                                   time_hms = "Time (h:mm:ss)", freq = "Frequency (kHz)"), titles)
  cols <- pam_lab_plot_colours(dark)
  z <- pam_lab_scale(spec$db, contrast, gain)
  img <- pam_lab_raster(z, pam_lab_palette(palette))
  top <- max(spec$freqs)
  v_t <- c(spec$start, spec$end)
  v_f <- if (is.null(f_lim)) c(0, top) else f_lim

  # ticks
  t_step <- pam_lab_nice_step(diff(v_t), pam_lab_time_steps(), 9)
  f_step <- pam_lab_nice_step(diff(v_f), pam_lab_freq_steps(), 7)
  t_tk <- pam_lab_ticks(v_t[1L], v_t[2L], t_step, pam_lab_minor_per(t_step, pam_lab_time_steps()))
  f_tk <- pam_lab_ticks(v_f[1L], v_f[2L], f_step, pam_lab_minor_per(f_step, pam_lab_freq_steps()))
  t_mode <- pam_lab_time_mode(v_t[1L], v_t[2L])
  x_title <- titles[[paste0("time_", t_mode)]]
  axis_guide <- if ("minor.ticks" %in% names(formals(ggplot2::guide_axis))) {
    ggplot2::guide_axis(minor.ticks = TRUE)
  } else "axis"

  # boxes: numbered over the whole recording, drawn if they touch the view
  all_b <- boxes[!is.na(boxes$start_s)]
  all_b <- all_b[order(all_b$start_s, all_b$end_s)]
  all_b$num <- seq_len(nrow(all_b))
  b <- all_b[all_b$start_s < v_t[2L] & all_b$end_s > v_t[1L]]
  species <- ifelse(is.na(b$common_name), b$scientific_name, b$common_name)
  d <- data.frame(
    x0 = b$start_s, x1 = b$end_s,
    y0 = ifelse(is.na(b$low_hz), 0, b$low_hz), y1 = ifelse(is.na(b$high_hz), top, b$high_hz),
    sel = b$id %in% sel, col = pam_lab_species_colour(species), stringsAsFactors = FALSE)
  d$col[d$sel] <- "#e03131"

  p <- ggplot2::ggplot() +
    ggplot2::annotation_raster(img, xmin = spec$start, xmax = spec$end, ymin = 0, ymax = top,
                               interpolate = TRUE)
  if (show_grid) {
    p <- p +
      ggplot2::geom_vline(xintercept = t_tk$major, colour = "#7a7a7a", alpha = 0.4, linewidth = 0.25) +
      ggplot2::geom_hline(yintercept = f_tk$major, colour = "#7a7a7a", alpha = 0.4, linewidth = 0.25)
  }
  if (nrow(d)) {
    p <- p +
      ggplot2::geom_rect(data = d[!d$sel, ], ggplot2::aes(xmin = .data$x0, xmax = .data$x1, ymin = .data$y0,
                                                         ymax = .data$y1, colour = .data$col),
                         fill = NA, linewidth = 0.8) +
      ggplot2::geom_rect(data = d[d$sel, ], ggplot2::aes(xmin = .data$x0, xmax = .data$x1, ymin = .data$y0,
                                                        ymax = .data$y1, colour = .data$col),
                         fill = "#e03131", alpha = 0.15, linewidth = 1.4)
  }
  if (show_labels && nrow(d)) {
    tag <- data.frame(text = pam_lab_tag_text(b, b$num, label_text), stringsAsFactors = FALSE)
    tag$x <- pmax(d$x0, v_t[1L] + 0.004 * diff(v_t))
    tag$sel <- d$sel
    tag$box_col <- d$col
    tag$top <- pmin(d$y1, v_f[2L])
    tag$bottom <- pmax(d$y0, v_f[1L])
    tag_h <- diff(v_f) * 0.065
    cw <- diff(v_t) * 0.0072
    tag$w <- nchar(tag$text) * cw + 2 * cw
    tag$x <- pmax(v_t[1L] + 0.004 * diff(v_t), pmin(tag$x, v_t[2L] - tag$w * 1.05))
    keep <- nzchar(tag$text) & tag$top > tag$bottom
    tag <- tag[keep, , drop = FALSE]
    if (nrow(tag)) {
      above <- (tag$top + 1.4 * tag_h <= v_f[2L]) & (tag$top - tag$bottom <= tag_h * 2.2)
      tag$above <- above
      tag$level <- 0L
      for (g in c(TRUE, FALSE)) {
        i <- which(tag$above == g)
        if (length(i)) tag$level[i] <- pam_lab_tag_levels(tag$x[i], tag$w[i], 4L)
      }
      tag$y <- ifelse(tag$above, tag$top + 0.08 * tag_h + tag$level * tag_h * 1.05,
                      tag$top - 0.08 * tag_h - tag$level * tag_h * 1.05)
      tag$fill <- ifelse(tag$sel, "#fff3bf", "#000000")
      tag$txt <- ifelse(tag$sel, "#1f2328", "#ffffff")
      for (g in c(TRUE, FALSE)) {
        tg <- tag[tag$above == g, , drop = FALSE]
        if (!nrow(tg)) next
        p <- p + ggplot2::geom_label(
          data = tg, ggplot2::aes(x = .data$x, y = .data$y, label = .data$text, fill = .data$fill,
                                  colour = .data$txt),
          hjust = 0, vjust = if (g) 0 else 1, size = 3.2, alpha = 0.78,
          label.padding = ggplot2::unit(0.14, "lines"), label.r = ggplot2::unit(0.08, "lines"))
      }
    }
  }
  p +
    ggplot2::scale_colour_identity() +
    ggplot2::scale_fill_identity() +
    ggplot2::scale_x_continuous(limits = v_t, expand = c(0, 0), breaks = t_tk$major,
                                minor_breaks = t_tk$minor, guide = axis_guide,
                                labels = pam_lab_fmt_time(t_tk$major, t_step, t_mode)) +
    ggplot2::scale_y_continuous(limits = c(0, top), expand = c(0, 0), breaks = f_tk$major,
                                minor_breaks = f_tk$minor, guide = axis_guide,
                                labels = pam_lab_fmt_khz(f_tk$major, f_step)) +
    ggplot2::labs(x = x_title, y = titles$freq) +
    (if (is.null(f_lim)) NULL else ggplot2::coord_cartesian(ylim = f_lim, expand = FALSE)) +
    ggplot2::theme_minimal(base_size = 10) +
    ggplot2::theme(
      panel.grid = ggplot2::element_blank(),
      panel.border = ggplot2::element_rect(colour = cols$ink, fill = NA, linewidth = 0.6),
      axis.ticks = ggplot2::element_line(colour = cols$ink, linewidth = 0.5),
      axis.ticks.length = ggplot2::unit(4, "pt"),
      axis.minor.ticks.length = ggplot2::rel(0.55),
      axis.text = ggplot2::element_text(colour = cols$ink, size = 9),
      axis.text.x = ggplot2::element_text(colour = cols$ink, size = 9, margin = ggplot2::margin(t = 3)),
      axis.text.y = ggplot2::element_text(colour = cols$ink, size = 9, margin = ggplot2::margin(r = 3)),
      axis.title = ggplot2::element_text(colour = cols$ink, size = 9.5),
      axis.title.x = ggplot2::element_text(colour = cols$ink, size = 9.5, margin = ggplot2::margin(t = 4)),
      axis.title.y = ggplot2::element_text(colour = cols$ink, size = 9.5, margin = ggplot2::margin(r = 4)),
      plot.margin = ggplot2::margin(8, 18, 6, 8),
      plot.background = ggplot2::element_rect(fill = cols$bg, colour = NA))
}

#' Strip of the whole recording with the boxes and the current view (internal)
#' @keywords internal
#' @noRd
pam_lab_overview_plot <- function(boxes, duration, win, dark = FALSE) {
  cols <- pam_lab_plot_colours(dark)
  d <- boxes[!is.na(boxes$start_s)]
  step <- pam_lab_nice_step(duration, pam_lab_time_steps(), 8)
  tk <- pam_lab_ticks(0, duration, step, 1L)
  mode <- pam_lab_time_mode(0, duration)
  p <- ggplot2::ggplot() +
    ggplot2::annotate("rect", xmin = win[1L], xmax = win[2L], ymin = 0, ymax = 1,
                      fill = "#8fb4e3", alpha = 0.45)
  if (nrow(d)) {
    p <- p + ggplot2::geom_rect(
      data = data.frame(x0 = d$start_s, x1 = pmax(d$end_s, d$start_s + duration / 600)),
      ggplot2::aes(xmin = .data$x0, xmax = .data$x1), ymin = 0.15, ymax = 0.85,
      fill = "#E69F00", colour = NA)
  }
  p +
    ggplot2::scale_x_continuous(limits = c(0, duration), expand = c(0, 0), breaks = tk$major,
                                labels = pam_lab_fmt_time(tk$major, step, mode)) +
    ggplot2::scale_y_continuous(limits = c(0, 1), expand = c(0, 0)) +
    ggplot2::labs(x = NULL, y = NULL) +
    ggplot2::theme_minimal(base_size = 10) +
    ggplot2::theme(panel.grid = ggplot2::element_blank(), axis.text.y = ggplot2::element_blank(),
                   axis.text.x = ggplot2::element_text(colour = cols$ink, size = 8.5),
                   axis.ticks.x = ggplot2::element_line(colour = cols$ink, linewidth = 0.4),
                   axis.ticks.length.x = ggplot2::unit(3, "pt"),
                   plot.margin = ggplot2::margin(3, 18, 2, 8),
                   plot.background = ggplot2::element_rect(fill = cols$bg, colour = NA),
                   panel.border = ggplot2::element_rect(fill = NA, colour = cols$ink, linewidth = 0.5))
}

#' Write the session file of the label app (internal)
#'
#' @param out_dir Project folder.
#' @param recs Recordings table (`path`, `name`, `done`).
#' @param settings Named list of display settings.
#' @param current Name of the recording being annotated.
#' @return The path written, invisibly.
#' @keywords internal
#' @noRd
pam_lab_write_session <- function(out_dir, recs, settings, current = NULL) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  rec_list <- lapply(seq_len(nrow(recs)), function(i) {
    list(path = recs$path[i], name = recs$name[i], done = isTRUE(recs$done[i]))
  })
  p <- file.path(out_dir, "session.yml")
  yaml::write_yaml(list(version = 1L, recordings = rec_list, settings = settings,
                        current = if (is.null(current)) "" else current), p)
  invisible(p)
}

#' Read the session file of the label app (internal)
#'
#' @param out_dir Project folder.
#' @return A list with `recordings` (data.table `path`, `name`, `done`,
#'   `missing`), `settings` and `current`, or `NULL` if there is no session.
#' @keywords internal
#' @noRd
pam_lab_read_session <- function(out_dir) {
  p <- file.path(out_dir, "session.yml")
  if (!file.exists(p)) return(NULL)
  s <- tryCatch(yaml::read_yaml(p), error = function(e) NULL)
  if (is.null(s)) return(NULL)
  recs <- data.table::rbindlist(lapply(s$recordings, function(r) {
    data.table::data.table(path = as.character(r$path), name = as.character(r$name),
                           done = isTRUE(r$done))
  }))
  if (nrow(recs) == 0L) recs <- data.table::data.table(path = character(), name = character(), done = logical())
  recs$missing <- !file.exists(recs$path)
  list(recordings = recs, settings = pam_or(s$settings, list()), current = pam_or(s$current, ""))
}

#' Audio files directly in a folder, not in its sub-folders unless asked (internal)
#' @keywords internal
#' @noRd
pam_lab_list_audio <- function(folder, recursive = FALSE) {
  f <- list.files(folder, pattern = pam_label_audio_pattern(), recursive = recursive,
                  full.names = TRUE, ignore.case = TRUE)
  normalizePath(sort(f), winslash = "/", mustWork = FALSE)
}

#' Let the user pick several audio files (internal)
#' @return Character vector of paths, or NULL.
#' @keywords internal
#' @noRd
pam_lab_pick_files <- function() {
  if (.Platform$OS.type == "windows") {
    f <- tryCatch(getExportedValue("utils", "choose.files")(
      caption = "Select recordings", multi = TRUE,
      filters = matrix(c("Audio (wav, flac, mp3, ogg, m4a)", "*.wav;*.flac;*.mp3;*.ogg;*.m4a",
                         "All files", "*.*"), ncol = 2, byrow = TRUE)),
      error = function(e) NULL)
    if (length(f) == 0L || all(!nzchar(f))) return(NULL)
    return(normalizePath(f, winslash = "/", mustWork = FALSE))
  }
  f <- pam_pick_file()
  if (is.null(f)) NULL else f
}

#' Match imported annotation file names to the loaded recordings (internal)
#'
#' @param tbl Annotation table read from a file.
#' @param names Names of the loaded recordings.
#' @return A list: `tbl` (file names replaced by the matching recording's name)
#'   and `unmatched` (file names with no recording).
#' @keywords internal
#' @noRd
pam_lab_match_recordings <- function(tbl, names) {
  idx <- data.table::data.table(rel = names, name = tolower(names), stem = tolower(pam_label_stem(names)))
  m <- pam_label_match_audio(tbl$file, idx)
  bad <- !is.na(tbl$file) & is.na(m)
  tbl$file[!is.na(m)] <- m[!is.na(m)]
  list(tbl = tbl, unmatched = unique(tbl$file[bad]))
}

# ---- view maths: zoom and pan of a range ---------------------------------------------------

#' Zoom a range around an anchor point (internal)
#'
#' The new range is `factor` times as wide (limited to `min_width`,
#' `max_width` and the bounds), keeps the anchor at the same relative position
#' and stays inside `[min, max]`.
#'
#' @param lo,hi Current range.
#' @param factor New width divided by the old one (below 1 zooms in).
#' @param anchor Value that stays put (default: the middle).
#' @param min,max Bounds of the whole axis.
#' @param min_width,max_width Limits of the width.
#' @return Numeric `c(lo, hi)`.
#' @keywords internal
#' @noRd
pam_lab_zoom_range <- function(lo, hi, factor, anchor = (lo + hi) / 2, min = 0, max = Inf,
                               min_width = 0.5, max_width = Inf) {
  w <- hi - lo
  nw <- w * factor
  cap <- base::min(max_width, max - min)
  nw <- base::min(base::max(nw, min_width), cap)
  anchor <- base::min(base::max(anchor, lo), hi)
  frac <- if (w > 0) (anchor - lo) / w else 0.5
  frac <- base::min(base::max(frac, 0), 1)
  nlo <- anchor - frac * nw
  nlo <- base::min(base::max(nlo, min), max - nw)
  c(nlo, nlo + nw)
}

#' Pan a range, keeping its width inside the bounds (internal)
#' @keywords internal
#' @noRd
pam_lab_pan_range <- function(lo, hi, delta, min = 0, max = Inf) {
  w <- base::min(hi - lo, max - min)
  nlo <- base::min(base::max(lo + delta, min), max - w)
  c(nlo, nlo + w)
}

#' Position of a range as a fraction of the room it can move in (internal)
#' @keywords internal
#' @noRd
pam_lab_range_frac <- function(lo, hi, min, max) {
  room <- (max - min) - (hi - lo)
  if (room <= 1e-9) 0 else base::min(base::max((lo - min) / room, 0), 1)
}

#' Range that sits at a fraction of the room it can move in (internal)
#' @keywords internal
#' @noRd
pam_lab_range_at <- function(frac, width, min, max) {
  width <- base::min(width, max - min)
  lo <- min + base::min(base::max(frac, 0), 1) * ((max - min) - width)
  c(lo, lo + width)
}

# ---- editing boxes -----------------------------------------------------------------------------

#' Set the extent of one box, clamped (internal)
#'
#' @param ann Annotation table.
#' @param id Box id.
#' @param start,end,low,high New extent (any order).
#' @param duration,top Recording length and highest frequency.
#' @return The table; unchanged if `id` is not there or the box would be empty.
#' @keywords internal
#' @noRd
pam_lab_set_box <- function(ann, id, start, end, low, high, duration, top) {
  i <- which(ann$id == id)
  if (length(i) != 1L || any(!is.finite(c(start, end, low, high)))) return(ann)
  b <- pam_lab_clamp_box(start, end, low, high, duration, top)
  if (b$end_s - b$start_s < 0.01 || b$high_hz - b$low_hz < 1) return(ann)
  a <- data.table::copy(ann)
  data.table::set(a, i, "start_s", b$start_s)
  data.table::set(a, i, "end_s", b$end_s)
  data.table::set(a, i, "low_hz", b$low_hz)
  data.table::set(a, i, "high_hz", b$high_hz)
  a
}

#' Move boxes together, keeping all of them inside the recording (internal)
#'
#' The shift is reduced, not the boxes squeezed, so shapes are kept. Boxes
#' without a frequency range move in time only.
#'
#' @param ann Annotation table.
#' @param ids Ids of the boxes to move.
#' @param dt,df Shift in seconds and in Hz.
#' @param duration,top Recording length and highest frequency.
#' @return The table.
#' @keywords internal
#' @noRd
pam_lab_move_boxes <- function(ann, ids, dt, df, duration, top) {
  i <- which(ann$id %in% ids)
  if (length(i) == 0L) return(ann)
  dt <- base::min(base::max(dt, -base::min(ann$start_s[i])), duration - base::max(ann$end_s[i]))
  fi <- i[!is.na(ann$low_hz[i]) & !is.na(ann$high_hz[i])]
  if (length(fi)) {
    df <- base::min(base::max(df, -base::min(ann$low_hz[fi])), top - base::max(ann$high_hz[fi]))
  } else {
    df <- 0
  }
  a <- data.table::copy(ann)
  data.table::set(a, i, "start_s", ann$start_s[i] + dt)
  data.table::set(a, i, "end_s", ann$end_s[i] + dt)
  if (length(fi)) {
    data.table::set(a, fi, "low_hz", ann$low_hz[fi] + df)
    data.table::set(a, fi, "high_hz", ann$high_hz[fi] + df)
  }
  a
}

#' Set fields of several boxes at once (internal)
#'
#' @param ann Annotation table.
#' @param ids Ids of the boxes.
#' @param values Named list; only the fields present are set. Allowed:
#'   `common_name`, `scientific_name`, `sound_type`, `sex`, `life_stage`,
#'   `confidence`, `notes`. Empty text or `NA` clears the field.
#' @return The table.
#' @keywords internal
#' @noRd
pam_lab_bulk_set <- function(ann, ids, values) {
  i <- which(ann$id %in% ids)
  allowed <- c("common_name", "scientific_name", "sound_type", "sex", "life_stage", "confidence", "notes")
  a <- data.table::copy(ann)
  for (f in intersect(names(values), allowed)) {
    v <- values[[f]]
    if (f == "confidence") {
      v <- suppressWarnings(as.numeric(v))
    } else {
      v <- trimws(as.character(v))
      if (!nzchar(v) || is.na(v)) v <- NA_character_
    }
    data.table::set(a, i, f, v)
  }
  a
}

#' Scientific name already used with a common name (internal)
#' @return The first scientific name found for the common name (ignoring case),
#'   or `NA`.
#' @keywords internal
#' @noRd
pam_lab_sci_lookup <- function(ann, common) {
  common <- trimws(as.character(common))
  if (length(common) != 1L || is.na(common) || !nzchar(common)) return(NA_character_)
  hit <- which(!is.na(ann$common_name) & tolower(ann$common_name) == tolower(common) &
                 !is.na(ann$scientific_name))
  if (length(hit)) ann$scientific_name[hit[1L]] else NA_character_
}

#' Boxes of a recording that touch a rectangle (internal)
#' @return Ids.
#' @keywords internal
#' @noRd
pam_lab_boxes_in_rect <- function(ann, rec_name, x0, x1, y0, y1) {
  xs <- sort(c(x0, x1))
  ys <- sort(c(y0, y1))
  hit <- which(!is.na(ann$file) & ann$file == rec_name & !is.na(ann$start_s) &
                 ann$start_s <= xs[2L] & ann$end_s >= xs[1L] &
                 (is.na(ann$low_hz) | (ann$low_hz <= ys[2L] & ann$high_hz >= ys[1L])))
  ann$id[hit]
}

#' Next or previous box of a recording in time order (internal)
#' @param dir `1` for the next box, `-1` for the previous one.
#' @return An id, or `NA` if there are no boxes.
#' @keywords internal
#' @noRd
pam_lab_step_box <- function(ann, rec_name, current = NA_character_, dir = 1L) {
  if (length(current) != 1L) current <- NA_character_
  b <- ann[which(!is.na(ann$file) & ann$file == rec_name & !is.na(ann$start_s))]
  if (nrow(b) == 0L) return(NA_character_)
  b <- b[order(b$start_s, b$end_s)]
  pos <- match(current, b$id)
  if (is.na(pos)) return(if (dir >= 0) b$id[1L] else b$id[nrow(b)])
  b$id[base::min(base::max(pos + dir, 1L), nrow(b))]
}

#' Selection after a click (internal)
#'
#' @param sel Current selection (ids).
#' @param id Clicked id or `NA` (empty area).
#' @param add TRUE when shift or ctrl was held: toggle instead of replace.
#' @return New selection.
#' @keywords internal
#' @noRd
pam_lab_sel_update <- function(sel, id, add = FALSE) {
  sel <- as.character(sel)
  if (is.na(id)) return(if (add) sel else character())
  if (!add) return(id)
  if (id %in% sel) setdiff(sel, id) else c(sel, id)
}

# ---- undo / redo ----------------------------------------------------------------------------------

#' New edit history (internal)
#' @keywords internal
#' @noRd
pam_lab_hist_new <- function(limit = 100L) list(undo = list(), redo = list(), limit = limit)

#' Record the state before a change; this clears redo (internal)
#' @keywords internal
#' @noRd
pam_lab_hist_push <- function(h, state) {
  u <- c(h$undo, list(state))
  if (length(u) > h$limit) u <- u[(length(u) - h$limit + 1L):length(u)]
  h$undo <- u
  h$redo <- list()
  h
}

#' Step back (internal)
#' @param h History.
#' @param current The present state, kept for redo.
#' @return `NULL` if there is nothing to undo, else `list(hist, state)`.
#' @keywords internal
#' @noRd
pam_lab_hist_undo <- function(h, current) {
  n <- length(h$undo)
  if (n == 0L) return(NULL)
  state <- h$undo[[n]]
  h$undo <- h$undo[-n]
  h$redo <- c(h$redo, list(current))
  list(hist = h, state = state)
}

#' Step forward again (internal)
#' @return `NULL` if there is nothing to redo, else `list(hist, state)`.
#' @keywords internal
#' @noRd
pam_lab_hist_redo <- function(h, current) {
  n <- length(h$redo)
  if (n == 0L) return(NULL)
  state <- h$redo[[n]]
  h$redo <- h$redo[-n]
  h$undo <- c(h$undo, list(current))
  list(hist = h, state = state)
}

#' Where the view must go to show a box (internal)
#'
#' A box that is fully inside both views leaves them alone. Otherwise the time
#' view is moved so the box is centered (same width; a box wider than the view
#' widens it to the box plus a small margin, up to `max_span`), and the
#' frequency view is moved or widened to include the box's frequency range.
#'
#' @param start,end,low,high Extent of the box (`low` and `high` may be `NA`).
#' @param t_view,f_view Current views as `c(low, high)`.
#' @param duration Length of the recording.
#' @param top Highest frequency of the spectrogram.
#' @param max_span Longest time view allowed.
#' @return A list: `t`, `f` (new views) and `moved` (TRUE if either changed).
#' @keywords internal
#' @noRd
pam_lab_target_view <- function(start, end, low, high, t_view, f_view, duration, top, max_span = 300) {
  t_new <- t_view
  f_new <- f_view
  eps <- 1e-9
  if (start < t_view[1L] - eps || end > t_view[2L] + eps) {
    width <- t_view[2L] - t_view[1L]
    need <- end - start
    if (need > width) width <- need + 2 * base::max(0.5, 0.1 * need)
    width <- base::min(width, max_span, duration)
    lo <- (start + end) / 2 - width / 2
    lo <- base::min(base::max(lo, 0), base::max(0, duration - width))
    t_new <- c(lo, lo + width)
  }
  if (!is.na(low) && !is.na(high) && (low < f_view[1L] - eps || high > f_view[2L] + eps)) {
    fw <- f_view[2L] - f_view[1L]
    need <- high - low
    if (need > fw) fw <- base::min(top, need + 2 * 0.1 * need)
    lo <- (low + high) / 2 - fw / 2
    lo <- base::min(base::max(lo, 0), base::max(0, top - fw))
    f_new <- c(lo, lo + fw)
  }
  list(t = t_new, f = f_new, moved = !isTRUE(all.equal(t_new, t_view)) || !isTRUE(all.equal(f_new, f_view)))
}

#' R expression that opens the training app on a folder (internal)
#' @keywords internal
#' @noRd
pam_lab_train_expr <- function(data_dir) {
  sprintf("shiny::runApp(pamline::pam_train_app(data_dir = %s), launch.browser = TRUE)",
          deparse(as.character(data_dir)))
}

#' Open the training app on a folder in a separate R process (internal)
#'
#' The process is not tied to the label app, so closing the label app does not
#' close the training app. The training app opens in the browser.
#'
#' @param data_dir Folder of clips, one sub-folder per label.
#' @return `TRUE` if the process started, otherwise an error is raised.
#' @keywords internal
#' @noRd
pam_lab_launch_training <- function(data_dir) {
  rscript <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
  if (!file.exists(rscript)) stop("Rscript was not found.", call. = FALSE)
  processx::process$new(rscript, c("-e", pam_lab_train_expr(data_dir)), cleanup = FALSE,
                        supervise = FALSE, stdout = NULL, stderr = NULL)
  TRUE
}
