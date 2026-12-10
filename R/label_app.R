#' Empty recordings table of the label app (internal)
#' @keywords internal
#' @noRd
pam_lab_empty_recs <- function() {
  data.table::data.table(id = integer(), path = character(), name = character(),
                         duration = numeric(), done = logical(), missing = logical())
}

#' Extra style rules of the label app (internal)
#' @keywords internal
#' @noRd
pam_lab_css <- function() {
  paste(
    ".container-fluid { max-width:1760px; }",
    ".lab-main { display:grid; grid-template-columns:270px minmax(0,1fr) 330px; gap:12px; align-items:start; }",
    "@media (max-width: 1150px) { .lab-main { grid-template-columns:1fr; } }",
    ".lab-main .pam-card { margin-bottom:12px; }",
    ".lab-rec { padding:6px 8px; border-radius:8px; cursor:pointer; display:flex; justify-content:space-between; gap:6px; font-size:13px; }",
    ".lab-rec:hover { background:var(--line); }",
    ".lab-rec.active { background:var(--accent); color:var(--on-accent); }",
    ".lab-rec .lab-n { color:var(--muted); white-space:nowrap; }",
    ".lab-rec.active .lab-n { color:var(--on-accent); }",
    ".lab-rec.missing { opacity:.6; font-style:italic; }",
    ".lab-rec-name { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }",
    ".lab-bar { display:flex; flex-wrap:wrap; gap:8px 14px; align-items:center; margin-bottom:8px; }",
    ".lab-bar .form-group { margin-bottom:0; }",
    ".lab-bar .shiny-options-group { display:flex; gap:12px; }",
    ".lab-tbl { width:100%; font-size:12.5px; border-collapse:collapse; }",
    ".lab-tbl th { text-align:left; color:var(--muted); font-weight:600; padding:3px 6px; }",
    ".lab-tbl td { padding:3px 6px; border-top:1px solid var(--line); }",
    ".lab-tbl tr.lab-row { cursor:pointer; }",
    ".lab-tbl tr.lab-row:hover { background:var(--line); }",
    ".lab-tbl tr.sel { background:var(--accent); color:var(--on-accent); }",
    ".lab-scroll { max-height:240px; overflow:auto; }",
    ".lab-muted { color:var(--muted); font-size:12.5px; }",
    "#upload_progress { margin-top:6px; }",
    ".lab-drop .form-group { margin-bottom:6px; }",
    ".lab-drop .input-group { width:100%; }",
    "details.lab-settings summary { cursor:pointer; font-weight:600; font-size:13px; margin-bottom:6px; }",
    ".lab-plotbox { display:flex; gap:6px; align-items:stretch; }",
    ".lab-plotbox .shiny-plot-output { flex:1; min-width:0; }",
    ".lab-range-h { width:100%; margin:4px 0 6px; accent-color:var(--accent); }",
    ".lab-range-v { writing-mode:vertical-lr; direction:rtl; width:18px !important; flex:0 0 18px; height:380px; accent-color:var(--accent); }",
    ".lab-tbl input[type=checkbox] { margin:0; }",
    sep = "\n")
}

#' Annotate recordings on a spectrogram
#'
#' Opens an app for labeling recordings by drawing boxes on a spectrogram:
#' add recordings (drag and drop, **Browse files** or **Browse folder**), page
#' through the spectrogram, draw a box around a sound in *Draw* mode, choose
#' *Select* mode to pick a box, and fill in the species and the other fields.
#' Everything is saved as you go, so you can close the app and come back.
#' Annotations from Raven, Audacity or CSV files can be imported, annotations
#' can be exported again, and **Export clips for training** cuts the
#' recordings into one folder per label for BirdNET training (see
#' [pam_label_clips()]).
#'
#' Recordings chosen with Browse are read in place. Recordings dropped into the
#' app are copied into `<out_dir>/_uploads`. Original recordings are never
#' changed. The project folder holds `annotations.csv` (the boxes) and
#' `session.yml` (the recordings and the display settings); give the same
#' `out_dir` next time to continue where you stopped. Marking a recording as
#' fully annotated lets it supply background (noise) clips and tiles.
#'
#' The spectrogram shows one stretch of the recording at a time (30 seconds at
#' first). Zoom and scroll in time and frequency with the buttons, the two scroll
#' bars, the mouse wheel (wheel: pan time, Ctrl+wheel: zoom time, Alt+wheel: zoom
#' frequency) or the *Zoom* mode, where you drag a rectangle to zoom to it. In
#' *Select* mode, click a box to select it (Shift or Ctrl adds to the selection),
#' drag inside it to move it and drag its edges or corners to resize it; the
#' editor applies filled-in fields to all selected boxes. Undo and redo keep
#' your last 100 changes. Press the *Shortcuts* button to see the keyboard
#' shortcuts.
#' The strip below the spectrogram shows the whole recording, with the
#' boxes and the part that is in view.
#'
#'
#' @details This is a standalone tool for building training data for a custom BirdNET
#'   classifier. It is not a workflow stage and no workflow function calls it. Use
#'   [pam_label_app()] or [pam_label_read()] to get annotations, [pam_label_clips()] to cut
#'   them into one folder of clips per label, [pam_birdnet_train_prepare()] to check that
#'   folder, and [pam_birdnet_train()] or [pam_train_app()] to train.
#' @param files Optional recordings to load at the start (paths).
#' @param folder Optional folder whose recordings (wav, flac, mp3, ogg, m4a;
#'   sub-folders are not searched)
#'   are loaded at the start.
#' @param annotations Optional annotation file(s) or an annotation table to
#'   import at the start (see [pam_label_read()]).
#' @param out_dir Project folder. If `NULL` it is `<project_root>/label_project` when `cfg`
#'   gives a project root; otherwise it is chosen in the app.
#' @param cfg Optional parsed configuration (see [pam_config_read()]).
#' @param lang Interface language code (default: from the system, falling back
#'   to English).
#' @return A Shiny app object; running it opens the app.
#' @seealso [pam_label_clips()], [pam_label_read()], [pam_label_write()], [pam_train_app()]
#' @examples
#' if (interactive()) {
#'   pam_label_app(out_dir = file.path(tempdir(), "label_project"))
#' }
#' @export
pam_label_app <- function(files = NULL, folder = NULL, annotations = NULL, out_dir = NULL,
                          cfg = NULL, lang = NULL) {
  tr <- pam_i18n(lang)
  w <- pam_app_widgets(tr)
  pam_app_assets()
  if (is.null(out_dir) && !is.null(cfg)) {
    out_dir <- if (!is.null(cfg$paths$project_root)) file.path(cfg$paths$project_root, "label_project") else NULL
  }
  out_dir <- pam_or(out_dir, "")
  fmt_choices <- c("raven_file", "raven_all", "audacity", "csv")
  names(fmt_choices) <- vapply(c("lab_exp_raven_file", "lab_exp_raven_all", "lab_exp_audacity",
                                 "lab_exp_csv"), tr, character(1))

  ui <- shiny::fluidPage(
    pam_app_head(),
    shiny::tags$style(shiny::HTML(pam_lab_css())),
    shiny::tags$head(shiny::tags$script(src = "pamline-assets/pam_label.js")),
    pam_app_header(tr, "lab_title"),
    shiny::div(
      class = "lab-main",
      # ---- left: recordings ----
      shiny::div(
        class = "lab-left",
        shiny::div(class = "pam-card",
                   shiny::tags$label(class = "pam-card-title", `for` = "out_dir", tr("lab_out_dir")),
                   w$path_row("out_dir", out_dir, "pick_out")),
        shiny::div(
          class = "pam-card lab-drop",
          shiny::fileInput("upload", label = NULL, multiple = TRUE, width = "100%",
                           buttonLabel = tr("lab_browse_files"), placeholder = tr("lab_drop_hint"),
                           accept = c("audio/*", ".wav", ".flac", ".mp3", ".ogg", ".m4a")),
          shiny::div(class = "lab-bar",
                     shiny::actionButton("browse_files", tr("lab_browse_files")),
                     shiny::actionButton("browse_folder", tr("lab_browse_folder")))),
        shiny::div(class = "pam-card",
                   shiny::div(class = "pam-card-title", tr("lab_recordings")),
                   shiny::div(class = "lab-scroll", shiny::uiOutput("rec_list")),
                   shiny::div(style = "margin-top:8px;", shiny::uiOutput("done_button")),
                   shiny::div(class = "lab-muted", tr("lab_done_hint")))),
      # ---- centre: spectrogram ----
      shiny::div(
        class = "lab-centre",
        shiny::div(
          class = "pam-card",
          shiny::div(
            class = "lab-bar",
            shiny::radioButtons("mode", NULL, inline = TRUE,
                                choices = stats::setNames(c("draw", "select", "zoom"),
                                                          c(tr("lab_mode_draw"), tr("lab_mode_select"),
                                                            tr("lab_mode_zoom")))),
            shiny::actionButton("prev_win", tr("lab_prev")),
            shiny::actionButton("next_win", tr("lab_next")),
            shiny::textOutput("win_label", inline = TRUE),
            shiny::actionButton("play_window", tr("lab_play_window")),
            shiny::actionButton("show_shortcuts", tr("lab_shortcuts"))),
          shiny::div(
            class = "lab-bar",
            shiny::span(class = "lab-muted", tr("lab_zoom_time")),
            shiny::actionButton("t_zoom_in", "+"), shiny::actionButton("t_zoom_out", "\u2212"),
            shiny::actionButton("t_reset", tr("lab_zoom_reset")),
            shiny::span(class = "lab-muted", tr("lab_zoom_freq")),
            shiny::actionButton("f_zoom_in", "+"), shiny::actionButton("f_zoom_out", "\u2212"),
            shiny::actionButton("f_reset", tr("lab_zoom_reset"))),
          shiny::tags$details(
            class = "lab-settings",
            shiny::tags$summary(tr("lab_display_settings")),
            shiny::div(
              class = "lab-bar",
              shiny::numericInput("window_s", tr("lab_window_s"), value = 30, min = 0.5, max = 300, width = "110px"),
              shiny::selectInput("nfft", tr("lab_nfft"), choices = c(512, 1024, 2048), selected = 1024, width = "110px"),
              shiny::numericInput("max_hz", tr("lab_max_hz"), value = 12000, min = 500, max = 96000, width = "140px"),
              shiny::selectInput("palette", tr("lab_palette"), width = "110px",
                                 choices = stats::setNames(c("grey", "viridis"),
                                                           c(tr("lab_pal_grey"), tr("lab_pal_viridis")))),
              shiny::checkboxInput("show_labels", tr("lab_show_labels"), TRUE),
              shiny::selectInput("label_text", tr("lab_label_text"), width = "140px",
                                 choices = stats::setNames(c("species", "number", "both"),
                                                           c(tr("lab_lt_species"), tr("lab_lt_number"),
                                                             tr("lab_lt_both")))),
              shiny::checkboxInput("show_grid", tr("lab_show_grid"), FALSE),
              shiny::sliderInput("contrast", tr("lab_contrast"), min = 20, max = 100, value = 60, width = "170px"),
              shiny::sliderInput("gain", tr("lab_gain"), min = -30, max = 30, value = 0, width = "170px"))),
          shiny::div(
            class = "lab-plotbox",
            shiny::tags$input(type = "range", id = "f_scroll", class = "lab-range-v", min = 0, max = 1000,
                              value = 0, title = tr("lab_scroll_freq")),
            shiny::plotOutput("spec", height = "380px",
                              brush = shiny::brushOpts("brush", direction = "xy", resetOnNew = TRUE,
                                                       fill = "#ff5a5f", opacity = 0.2),
                              click = "spec_click",
                              hover = shiny::hoverOpts("spec_hover", delay = 60, delayType = "throttle"))),
          shiny::tags$input(type = "range", id = "t_scroll", class = "lab-range-h", min = 0, max = 1000,
                            value = 0, title = tr("lab_scroll_time")),
          shiny::plotOutput("overview", height = "64px", click = "overview_click"),
          shiny::tags$audio(id = "lab_audio", controls = NA, style = "width:100%;margin-top:6px;")),
        shiny::div(class = "pam-card",
                   shiny::div(class = "pam-card-title", tr("lab_boxes")),
                   shiny::div(class = "lab-scroll", shiny::uiOutput("box_table")))),
      # ---- right: editor, import / export ----
      shiny::div(
        class = "lab-right",
        shiny::div(
          class = "pam-card",
          shiny::div(class = "pam-card-title", tr("lab_editor")),
          shiny::uiOutput("editor_hint"),
          shiny::div(class = "lab-bar",
                     shiny::numericInput("ed_start", tr("lab_col_start"), NA, width = "120px"),
                     shiny::numericInput("ed_end", tr("lab_col_end"), NA, width = "120px")),
          shiny::div(class = "lab-bar",
                     shiny::numericInput("ed_low", tr("lab_col_low"), NA, width = "120px"),
                     shiny::numericInput("ed_high", tr("lab_col_high"), NA, width = "120px")),
          shiny::selectizeInput("ed_species", tr("lab_species"), choices = NULL, width = "100%",
                                options = list(create = TRUE, placeholder = "")),
          shiny::selectizeInput("ed_sci", tr("lab_sci_name"), choices = NULL, width = "100%",
                                options = list(create = TRUE, placeholder = "")),
          shiny::textInput("ed_sound", tr("lab_sound_type"), width = "100%"),
          shiny::div(class = "lab-bar",
                     shiny::textInput("ed_sex", tr("lab_sex"), width = "120px"),
                     shiny::textInput("ed_stage", tr("lab_life_stage"), width = "120px")),
          shiny::numericInput("ed_conf", tr("lab_confidence"), NA, min = 0, max = 1, step = 0.05, width = "100%"),
          shiny::textAreaInput("ed_notes", tr("lab_notes"), rows = 2, width = "100%"),
          shiny::div(class = "lab-bar",
                     shiny::actionButton("save_box", tr("lab_save"), class = "btn-primary"),
                     shiny::actionButton("delete_box", tr("lab_delete")),
                     shiny::actionButton("play_box", tr("lab_play_box"))),
          shiny::uiOutput("hist_buttons")),
        shiny::div(
          class = "pam-card",
          shiny::div(class = "pam-card-title", tr("lab_import")),
          shiny::div(class = "lab-muted", tr("lab_import_hint")),
          shiny::fileInput("import_file", label = NULL, multiple = TRUE, width = "100%",
                           buttonLabel = tr("lab_browse_files"), placeholder = "")),
        shiny::div(
          class = "pam-card",
          shiny::div(class = "pam-card-title", tr("lab_export")),
          shiny::selectInput("export_format", tr("lab_export_format"), choices = fmt_choices, width = "100%"),
          shiny::div(class = "lab-bar",
                     shiny::actionButton("do_export", tr("lab_export_now")),
                     shiny::actionButton("open_clips", tr("lab_clips"), class = "btn-primary"))))))

  server <- function(input, output, session) {
    old_max <- getOption("shiny.maxRequestSize")
    options(shiny.maxRequestSize = 4 * 1024^3)
    session_dir <- tempfile("pamlab_")
    dir.create(session_dir, recursive = TRUE)
    prefix <- paste0("pamlab", paste(sample(c(letters, 0:9), 10L, replace = TRUE), collapse = ""))
    shiny::addResourcePath(prefix, session_dir)
    session$onSessionEnded(function() {
      options(shiny.maxRequestSize = old_max)
      unlink(session_dir, recursive = TRUE)
      try(shiny::removeResourcePath(prefix), silent = TRUE)
    })

    rv <- shiny::reactiveValues(
      recs = pam_lab_empty_recs(), cur = NA_integer_, t0 = 0, span = 30, f0 = NA_real_, f1 = NA_real_,
      ann = pam_label_table(), sel = character(), hist = pam_lab_hist_new(100L), audio = NULL,
      imp = NULL, clips_prev = NULL, clips_res = NULL)
    cache <- new.env(parent = emptyenv())
    flags <- new.env(parent = emptyenv())
    flags$warned <- FALSE
    flags$tick <- 0L
    flags$geom <- NULL
    flags$hover <- NULL
    flags$sent <- numeric()   # span values we put into the box ourselves

    nz <- function(x) if (length(x) == 0L || is.na(x)) "" else as.character(x)
    say <- function(key, ..., type = "message") {
      shiny::showNotification(tr(key, ...), type = type)
      invisible(NULL)
    }
    push <- function(type, msg) try(session$sendCustomMessage(type, msg), silent = TRUE)
    inp <- function(name, default) {
      v <- input[[name]]
      if (is.null(v) || length(v) == 0L || (length(v) == 1L && is.na(v))) default else v
    }
    out_path <- function() {
      d <- input$out_dir
      if (is.null(d)) d <- out_dir  # before the page has reported its inputs
      d <- trimws(as.character(d))
      if (length(d) != 1L || is.na(d) || !nzchar(d)) NULL else d
    }
    settings <- function() {
      list(window_s = as.numeric(rv$span), nfft = as.integer(inp("nfft", 1024)),
           max_hz = as.numeric(inp("max_hz", 12000)), palette = inp("palette", "grey"),
           contrast = as.numeric(inp("contrast", 60)), gain = as.numeric(inp("gain", 0)),
           show_labels = isTRUE(inp("show_labels", TRUE)), label_text = inp("label_text", "species"),
           show_grid = isTRUE(inp("show_grid", FALSE)))
    }
    cur_rec <- shiny::reactive({
      r <- rv$recs
      i <- match(rv$cur, r$id)
      if (is.null(i) || is.na(i)) NULL else as.list(r[i])
    })
    current_name <- function() {
      r <- rv$recs[match(rv$cur, rv$recs$id)]
      if (nrow(r)) r$name else NULL
    }
    mods <- function() {
      m <- input$mods
      list(shift = isTRUE(m$shift), ctrl = isTRUE(m$ctrl), add = isTRUE(m$shift) || isTRUE(m$ctrl))
    }

    save_all <- function() {
      d <- out_path()
      if (is.null(d)) {
        if (!flags$warned) {
          flags$warned <- TRUE
          say("lab_need_out_dir", type = "warning")
        }
        return(invisible(FALSE))
      }
      ok <- tryCatch({
        dir.create(d, recursive = TRUE, showWarnings = FALSE)
        pam_label_write(rv$ann, file.path(d, "annotations.csv"), format = "csv")
        pam_lab_write_session(d, rv$recs, settings(), current_name())
        TRUE
      }, error = function(e) {
        pam_log("ERROR", paste("Could not save:", conditionMessage(e)), stage = "label_app")
        shiny::showNotification(conditionMessage(e), type = "error")
        FALSE
      })
      invisible(ok)
    }

    # every change of the boxes goes through here: history, selection, autosave
    change_ann <- function(new, sel = rv$sel) {
      rv$hist <- pam_lab_hist_push(rv$hist, rv$ann)
      rv$ann <- pam_label_table(new)
      rv$sel <- intersect(as.character(sel), rv$ann$id)
      save_all()
    }

    # ---- view: time range, frequency range ----
    duration <- function() {
      r <- cur_rec()
      if (is.null(r) || !is.finite(r$duration)) NA_real_ else r$duration
    }
    set_time_view <- function(rng) {
      rv$t0 <- rng[1L]
      rv$span <- rng[2L] - rng[1L]
      shown <- round(rv$span, 2)
      flags$sent <- utils::tail(c(flags$sent, shown), 8L)
      shiny::updateNumericInput(session, "window_s", value = shown)
    }
    zoom_time <- function(factor, anchor = NULL) {
      d <- duration()
      if (is.na(d)) return(invisible(NULL))
      lo <- rv$t0
      hi <- min(d, rv$t0 + rv$span)
      if (is.null(anchor) || !is.finite(anchor)) anchor <- (lo + hi) / 2
      set_time_view(pam_lab_zoom_range(lo, hi, factor, anchor, 0, d, 0.5, 300))
    }
    pan_time <- function(delta) {
      d <- duration()
      if (is.na(d)) return(invisible(NULL))
      set_time_view(pam_lab_pan_range(rv$t0, min(d, rv$t0 + rv$span), delta, 0, d))
    }
    top_hz <- function() {
      s <- tryCatch(spec(), error = function(e) NULL)
      if (is.null(s)) as.numeric(inp("max_hz", 12000)) else max(s$freqs)
    }
    freq_view <- function() {
      top <- top_hz()
      if (is.na(rv$f0) || is.na(rv$f1)) c(0, top) else c(max(0, rv$f0), min(top, rv$f1))
    }
    zoom_freq <- function(factor, anchor = NULL) {
      top <- top_hz()
      fv <- freq_view()
      if (is.null(anchor) || !is.finite(anchor)) anchor <- mean(fv)
      rng <- pam_lab_zoom_range(fv[1L], fv[2L], factor, anchor, 0, top, min_width = 200)
      if (rng[2L] - rng[1L] >= top - 1) {
        rv$f0 <- NA_real_
        rv$f1 <- NA_real_
      } else {
        rv$f0 <- rng[1L]
        rv$f1 <- rng[2L]
      }
    }
    pan_freq <- function(delta) {
      top <- top_hz()
      fv <- freq_view()
      rng <- pam_lab_pan_range(fv[1L], fv[2L], delta, 0, top)
      rv$f0 <- rng[1L]
      rv$f1 <- rng[2L]
    }
    reset_view <- function() {
      rv$t0 <- 0
      rv$f0 <- NA_real_
      rv$f1 <- NA_real_
    }
    # make a box visible: switch recording if needed, move the views only when the box is not
    # already fully inside them (so dragging a box never makes the view jump)
    show_box <- function(box_id) {
      row <- rv$ann[which(rv$ann$id == box_id)]
      if (nrow(row) != 1L || is.na(row$start_s) || is.na(row$end_s)) return(invisible(NULL))
      ri <- match(row$file, rv$recs$name)
      if (is.na(ri) || isTRUE(rv$recs$missing[ri])) return(invisible(NULL))
      d <- rv$recs$duration[ri]
      if (!is.finite(d)) return(invisible(NULL))
      if (!identical(rv$cur, rv$recs$id[ri])) {
        rv$cur <- rv$recs$id[ri]
        rv$f0 <- NA_real_
        rv$f1 <- NA_real_
        rv$t0 <- 0
      }
      span <- min(rv$span, d)
      t_view <- c(min(max(0, rv$t0), max(0, d - span)), 0)
      t_view[2L] <- t_view[1L] + span
      top <- tryCatch(top_hz(), error = function(e) as.numeric(inp("max_hz", 12000)))
      tg <- pam_lab_target_view(row$start_s, row$end_s, row$low_hz, row$high_hz, t_view,
                                freq_view(), d, top)
      if (tg$moved) {
        set_time_view(tg$t)
        if (tg$f[2L] - tg$f[1L] >= top - 1) {
          rv$f0 <- NA_real_
          rv$f1 <- NA_real_
        } else {
          rv$f0 <- tg$f[1L]
          rv$f1 <- tg$f[2L]
        }
      }
      invisible(NULL)
    }

    # ---- recordings ----
    add_recs <- function(paths) {
      paths <- as.character(paths)
      paths <- unique(normalizePath(paths[file.exists(paths)], winslash = "/", mustWork = FALSE))
      ok <- grepl(pam_label_audio_pattern(), paths, ignore.case = TRUE)
      for (p in paths[!ok]) say("lab_unsupported", basename(p), type = "warning")
      paths <- setdiff(paths[ok], rv$recs$path)
      if (length(paths) == 0L) return(invisible(0L))
      rows <- lapply(paths, function(p) {
        data.table::data.table(id = NA_integer_, path = p, name = basename(p),
                               duration = as.numeric(pam_label_audio_duration(p)),
                               done = FALSE, missing = FALSE)
      })
      new <- data.table::rbindlist(rows)
      bad <- is.na(new$duration)
      for (p in new$name[bad]) say("lab_unsupported", p, type = "warning")
      new <- new[!bad]
      used <- new$name %in% rv$recs$name | duplicated(new$name)
      for (p in new$name[used]) say("lab_name_in_use", p, type = "warning")
      new <- new[!used]
      if (nrow(new) == 0L) return(invisible(0L))
      first <- if (nrow(rv$recs)) max(rv$recs$id) + 1L else 1L
      new$id <- first + seq_len(nrow(new)) - 1L
      rv$recs <- data.table::rbindlist(list(rv$recs, new), use.names = TRUE)
      if (is.na(rv$cur)) {
        rv$cur <- new$id[1L]
        reset_view()
      }
      save_all()
      invisible(nrow(new))
    }

    apply_import <- function(tbl, mode = "merge") {
      m <- pam_lab_match_recordings(tbl, rv$recs$name)
      change_ann(pam_label_merge(rv$ann, m$tbl, mode = mode))
      invisible(m$unmatched)
    }

    resume <- function(d) {
      s <- pam_lab_read_session(d)
      if (is.null(s)) return(invisible(FALSE))
      recs <- s$recordings
      recs$id <- seq_len(nrow(recs))
      recs$duration <- vapply(seq_len(nrow(recs)), function(i) {
        if (recs$missing[i]) NA_real_ else as.numeric(pam_label_audio_duration(recs$path[i]))
      }, numeric(1))
      rv$recs <- recs[, names(pam_lab_empty_recs()), with = FALSE]
      csv <- file.path(d, "annotations.csv")
      rv$ann <- if (file.exists(csv)) pam_label_read(csv, format = "csv") else pam_label_table()
      rv$hist <- pam_lab_hist_new(100L)
      rv$sel <- character()
      cur <- match(s$current, recs$name)
      rv$cur <- if (is.na(cur)) (if (nrow(recs)) recs$id[1L] else NA_integer_) else recs$id[cur]
      reset_view()
      st <- s$settings
      if (!is.null(st$window_s)) {
        rv$span <- as.numeric(st$window_s)
        shiny::updateNumericInput(session, "window_s", value = st$window_s)
      }
      if (!is.null(st$nfft)) shiny::updateSelectInput(session, "nfft", selected = st$nfft)
      if (!is.null(st$max_hz)) shiny::updateNumericInput(session, "max_hz", value = st$max_hz)
      if (!is.null(st$palette)) shiny::updateSelectInput(session, "palette", selected = st$palette)
      if (!is.null(st$contrast)) shiny::updateSliderInput(session, "contrast", value = st$contrast)
      if (!is.null(st$gain)) shiny::updateSliderInput(session, "gain", value = st$gain)
      if (!is.null(st$show_labels)) shiny::updateCheckboxInput(session, "show_labels", value = isTRUE(st$show_labels))
      if (!is.null(st$label_text)) shiny::updateSelectInput(session, "label_text", selected = st$label_text)
      if (!is.null(st$show_grid)) shiny::updateCheckboxInput(session, "show_grid", value = isTRUE(st$show_grid))
      n_missing <- sum(recs$missing)
      if (n_missing > 0L) {
        pam_log("WARN", sprintf("%d recording(s) of the saved session were not found", n_missing),
                stage = "label_app")
      }
      invisible(TRUE)
    }

    shiny::isolate({
      if (nzchar(out_dir) && dir.exists(out_dir)) resume(out_dir)
      if (length(files)) add_recs(files)
      if (length(folder)) add_recs(pam_lab_list_audio(folder))
      if (!is.null(annotations)) {
        tabs <- if (is.data.frame(annotations)) {
          list(pam_label_table(annotations))
        } else {
          lapply(as.character(annotations), pam_label_read)
        }
        for (t in tabs) apply_import(t, "merge")
        rv$hist <- pam_lab_hist_new(100L)
      }
    })

    shiny::observeEvent(input$out_dir, {
      d <- out_path()
      if (!is.null(d) && nrow(rv$recs) == 0L && dir.exists(d)) resume(d)
    }, ignoreInit = TRUE)
    shiny::observeEvent(input$pick_out, {
      pam_app_pick_into(session, input, tr, "out_dir", "lab_out_dir")
    })

    shiny::observeEvent(input$upload, {
      f <- input$upload
      d <- out_path()
      dest <- file.path(if (is.null(d)) session_dir else d, "_uploads")
      dir.create(dest, recursive = TRUE, showWarnings = FALSE)
      paths <- character()
      for (i in seq_len(nrow(f))) {
        to <- file.path(dest, f$name[i])
        if (file.copy(f$datapath[i], to, overwrite = TRUE)) paths <- c(paths, to)
      }
      add_recs(paths)
    })
    shiny::observeEvent(input$browse_files, {
      f <- pam_lab_pick_files()
      if (is.null(f)) say("picker_unavailable") else add_recs(f)
    })
    shiny::observeEvent(input$browse_folder, {
      d <- pam_pick_dir(tr("lab_browse_folder"))
      if (is.null(d)) say("picker_unavailable") else add_recs(pam_lab_list_audio(d))
    })

    output$rec_list <- shiny::renderUI({
      r <- rv$recs
      if (nrow(r) == 0L) return(shiny::div(class = "lab-muted", tr("lab_no_recordings")))
      counts <- table(factor(rv$ann$file, levels = r$name))
      shiny::tagList(lapply(seq_len(nrow(r)), function(i) {
        cls <- paste(c("lab-rec", if (identical(r$id[i], rv$cur)) "active", if (r$missing[i]) "missing"),
                     collapse = " ")
        shiny::div(
          class = cls, title = r$path[i],
          onclick = sprintf("Shiny.setInputValue('pick_rec', %d, {priority: 'event'})", r$id[i]),
          shiny::span(class = "lab-rec-name", paste0(if (r$done[i]) "\u2713 " else "", r$name[i])),
          shiny::span(class = "lab-n", if (r$missing[i]) tr("lab_missing") else tr("lab_boxes_n", as.integer(counts[[r$name[i]]]))))
      }))
    })
    output$done_button <- shiny::renderUI({
      r <- cur_rec()
      if (is.null(r)) return(NULL)
      shiny::actionButton("toggle_done", if (isTRUE(r$done)) tr("lab_unmark_done") else tr("lab_mark_done"))
    })
    shiny::observeEvent(input$pick_rec, {
      rv$cur <- as.integer(input$pick_rec)
      reset_view()
      rv$sel <- character()
      save_all()
    })
    shiny::observeEvent(input$toggle_done, {
      i <- match(rv$cur, rv$recs$id)
      if (!is.na(i)) {
        r <- data.table::copy(rv$recs)
        data.table::set(r, i, "done", !isTRUE(r$done[i]))
        rv$recs <- r
        save_all()
      }
    })

    # ---- spectrogram and view controls ----
    view_t <- shiny::reactive({
      r <- cur_rec()
      shiny::req(r)
      d <- r$duration
      span <- min(rv$span, if (is.finite(d)) d else rv$span)
      lo <- min(max(0, rv$t0), max(0, (if (is.finite(d)) d else lo_inf()) - span))
      c(lo, lo + span)
    })
    lo_inf <- function() Inf
    win_bounds <- view_t   # the visible time range (kept under its old name)
    shiny::observeEvent(input$window_s, {
      v <- as.numeric(input$window_s)
      # the box echoes values the app set itself (zoom buttons, wheel): not a typed change
      echoed <- which(abs(flags$sent - v) < 0.005)
      if (length(echoed)) {
        flags$sent <- flags$sent[-echoed[1L]]
        return()
      }
      d <- duration()
      if (is.finite(v) && abs(v - rv$span) > 0.005) {
        v <- min(max(v, 0.5), 300)
        if (!is.na(d)) set_time_view(pam_lab_zoom_range(rv$t0, rv$t0 + rv$span, v / rv$span, rv$t0, 0, d, 0.5, 300))
        else rv$span <- v
      }
    }, ignoreInit = TRUE)
    shiny::observeEvent(input$next_win, pan_time(rv$span))
    shiny::observeEvent(input$prev_win, pan_time(-rv$span))
    output$win_label <- shiny::renderText({
      r <- cur_rec()
      if (is.null(r)) "" else {
        v <- win_bounds()
        tr("lab_view_range", format(round(v[1L], 1)), format(round(v[2L], 1)), format(round(r$duration)))
      }
    })
    shiny::observeEvent(input$t_zoom_in, zoom_time(0.5))
    shiny::observeEvent(input$t_zoom_out, zoom_time(2))
    shiny::observeEvent(input$t_reset, {
      d <- duration()
      if (!is.na(d)) set_time_view(c(0, min(d, 30)))
    })
    shiny::observeEvent(input$f_zoom_in, zoom_freq(0.5))
    shiny::observeEvent(input$f_zoom_out, zoom_freq(2))
    shiny::observeEvent(input$f_reset, {
      rv$f0 <- NA_real_
      rv$f1 <- NA_real_
    })
    shiny::observeEvent(input$t_scroll, {
      d <- duration()
      if (!is.na(d)) {
        v <- win_bounds()
        rv$t0 <- pam_lab_range_at(input$t_scroll$frac, v[2L] - v[1L], 0, d)[1L]
      }
    })
    shiny::observeEvent(input$f_scroll, {
      top <- top_hz()
      fv <- freq_view()
      rng <- pam_lab_range_at(input$f_scroll$frac, fv[2L] - fv[1L], 0, top)
      if (fv[2L] - fv[1L] < top - 1) {
        rv$f0 <- rng[1L]
        rv$f1 <- rng[2L]
      }
    })
    shiny::observeEvent(input$spec_wheel, {
      w <- input$spec_wheel
      if (is.null(duration()) || is.na(duration())) return()
      dy <- as.numeric(w$dy)
      if (!is.finite(dy) || dy == 0) return()
      n <- min(5, max(1, round(abs(dy) / 100)))
      dir <- sign(dy)
      switch(as.character(w$kind),
             pan_t = pan_time(dir * 0.2 * rv$span * n),
             zoom_t = zoom_time(if (dir < 0) 0.8^n else 1.25^n, w$anchor_t),
             zoom_f = zoom_freq(if (dir < 0) 0.8^n else 1.25^n, w$anchor_f),
             pan_f = {
               fv <- freq_view()
               pan_freq(-dir * 0.2 * (fv[2L] - fv[1L]) * n)
             })
    })

    spec <- shiny::reactive({
      r <- cur_rec()
      shiny::req(r, !isTRUE(r$missing))
      b <- win_bounds()
      nfft <- as.integer(inp("nfft", 1024))
      mh <- as.numeric(inp("max_hz", 12000))
      key <- paste(r$path, round(b[1L], 3), round(b[2L], 3), nfft, mh)
      hit <- cache[[key]]
      if (!is.null(hit)) return(hit)
      s <- pam_lab_spectrogram(r$path, b[1L], b[2L], nfft, mh)
      keys <- ls(cache)
      if (length(keys) > 12L) rm(list = keys[1L], envir = cache)
      assign(key, s, envir = cache)
      s
    })
    dark <- function() identical(input$theme, "dark")
    output$spec <- shiny::renderPlot({
      s <- spec()
      r <- cur_rec()
      fv <- freq_view()
      pam_lab_spec_plot(s, pam_lab_boxes_of(rv$ann, r$name), rv$sel, inp("palette", "grey"),
                        as.numeric(inp("contrast", 60)), as.numeric(inp("gain", 0)), dark = dark(),
                        f_lim = if (fv[2L] - fv[1L] < max(s$freqs) - 1) fv else NULL,
                        show_labels = isTRUE(inp("show_labels", TRUE)),
                        label_text = inp("label_text", "species"), show_grid = isTRUE(inp("show_grid", FALSE)),
                        titles = list(time_s = tr("lab_axis_time_s"), time_ms = tr("lab_axis_time_ms"),
                                      time_hms = tr("lab_axis_time_hms"), freq = tr("lab_axis_freq")))
    }, res = 96)
    output$overview <- shiny::renderPlot({
      r <- cur_rec()
      shiny::req(r, is.finite(r$duration))
      pam_lab_overview_plot(pam_lab_boxes_of(rv$ann, r$name), r$duration, win_bounds(), dark = dark())
    }, res = 96)
    shiny::observeEvent(input$overview_click, {
      d <- duration()
      if (!is.na(d)) {
        v <- win_bounds()
        w <- v[2L] - v[1L]
        rv$t0 <- min(max(0, input$overview_click$x - w / 2), max(0, d - w))
      }
    })

    # what the browser script needs: boxes, plot geometry, scroll positions
    shiny::observe({
      r <- cur_rec()
      b <- if (is.null(r)) rv$ann[0L] else pam_lab_boxes_of(rv$ann, r$name)
      push("pamlab_state", list(
        mode = inp("mode", "draw"), sel = as.list(rv$sel),
        boxes = list(id = b$id, s = b$start_s, e = b$end_s,
                     lo = ifelse(is.na(b$low_hz), -1, b$low_hz),
                     hi = ifelse(is.na(b$high_hz), -1, b$high_hz))))
    })
    shiny::observe({
      r <- cur_rec()
      shiny::req(r, is.finite(r$duration))
      v <- win_bounds()
      fv <- freq_view()
      top <- top_hz()
      push("pamlab_view", list(t_frac = pam_lab_range_frac(v[1L], v[2L], 0, r$duration),
                               f_frac = pam_lab_range_frac(fv[1L], fv[2L], 0, top)))
    })
    shiny::observeEvent(input$spec_hover, {
      hv <- input$spec_hover
      flags$hover <- list(x = hv$x, y = hv$y)
      g <- list(range = hv$range, domain = hv$domain, img_css_ratio = hv$img_css_ratio)
      if (!identical(g, flags$geom)) {
        flags$geom <- g
        push("pamlab_geom", g)
      }
    })

    # ---- boxes: drawing, picking, dragging ----
    shiny::observeEvent(input$brush, {
      r <- cur_rec()
      b <- input$brush
      if (is.null(r) || is.null(b)) return()
      mode <- inp("mode", "draw")
      s <- spec()
      top <- max(s$freqs)
      if (identical(mode, "draw")) {
        bx <- pam_lab_clamp_box(b$xmin, b$xmax, b$ymin, b$ymax, r$duration, top)
        if (bx$end_s - bx$start_s < 0.02 || bx$high_hz - bx$low_hz < 10) return()
        sp <- trimws(as.character(inp("ed_species", "")))
        sci <- trimws(as.character(inp("ed_sci", "")))
        if (!nzchar(sci) && nzchar(sp)) sci <- nz(pam_lab_sci_lookup(rv$ann, sp))
        row <- pam_label_table(data.frame(
          file = r$name, start_s = bx$start_s, end_s = bx$end_s, low_hz = bx$low_hz, high_hz = bx$high_hz,
          common_name = if (nzchar(sp)) sp else NA_character_,
          scientific_name = if (nzchar(sci)) sci else NA_character_, source = "pamline label app",
          created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), stringsAsFactors = FALSE))
        change_ann(data.table::rbindlist(list(rv$ann, row), use.names = TRUE, fill = TRUE), row$id)
      } else if (identical(mode, "select")) {
        ids <- pam_lab_boxes_in_rect(rv$ann, r$name, b$xmin, b$xmax, b$ymin, b$ymax)
        rv$sel <- if (mods()$add) union(rv$sel, ids) else ids
      } else {
        d <- r$duration
        t_rng <- pam_lab_zoom_range(b$xmin, b$xmax, 1, b$xmin, 0, d, 0.5, 300)
        set_time_view(t_rng)
        if (b$ymax - b$ymin >= 200 && b$ymax - b$ymin < top - 1) {
          rv$f0 <- max(0, b$ymin)
          rv$f1 <- min(top, b$ymax)
        }
      }
      try(session$resetBrush("brush"), silent = TRUE)
    })
    shiny::observeEvent(input$spec_click, {
      r <- cur_rec()
      if (is.null(r) || !identical(inp("mode", "draw"), "select")) return()
      id <- pam_lab_box_at(rv$ann, r$name, input$spec_click$x, input$spec_click$y)
      rv$sel <- pam_lab_sel_update(rv$sel, id, mods()$add)
    })
    shiny::observeEvent(input$box_click, {
      b <- input$box_click
      id <- as.character(b$id)
      if (length(id) == 1L && id %in% rv$ann$id) {
        rv$sel <- pam_lab_sel_update(rv$sel, id, isTRUE(b$shift) || isTRUE(b$ctrl))
      }
    })
    shiny::observeEvent(input$box_drag, {
      d <- input$box_drag
      id <- as.character(d$id)
      i <- which(rv$ann$id == id)
      r <- cur_rec()
      if (length(i) != 1L || is.null(r)) return()
      top <- top_hz()
      if (identical(d$kind, "move")) {
        ids <- if (id %in% rv$sel) rv$sel else id
        lo <- sort(c(as.numeric(d$start), as.numeric(d$end)))[1L]
        fl <- sort(c(as.numeric(d$low), as.numeric(d$high)))[1L]
        dt <- lo - rv$ann$start_s[i]
        df <- if (is.na(rv$ann$low_hz[i])) 0 else fl - rv$ann$low_hz[i]
        if (!is.finite(dt) || !is.finite(df)) return()
        change_ann(pam_lab_move_boxes(rv$ann, ids, dt, df, r$duration, top), ids)
      } else {
        new <- pam_lab_set_box(rv$ann, id, as.numeric(d$start), as.numeric(d$end),
                               as.numeric(d$low), as.numeric(d$high), r$duration, top)
        if (!identical(new, rv$ann)) change_ann(new, id)
      }
    })
    shiny::observeEvent(input$pick_box, {
      p <- input$pick_box
      want <- as.character(p$id)
      if (length(want) == 1L && want %in% rv$ann$id) {
        rv$sel <- pam_lab_sel_update(rv$sel, want, isTRUE(p$ctrl) || isTRUE(p$shift))
        show_box(want)   # also when the box was already selected but the view moved away
      }
    })
    shiny::observeEvent(input$toggle_box, {
      want <- as.character(input$toggle_box$id)
      if (length(want) == 1L && want %in% rv$ann$id) rv$sel <- pam_lab_sel_update(rv$sel, want, TRUE)
    })
    output$box_table <- shiny::renderUI({
      r <- cur_rec()
      if (is.null(r)) return(NULL)
      b <- pam_lab_boxes_of(rv$ann, r$name)
      if (nrow(b) == 0L) return(shiny::div(class = "lab-muted", tr("lab_no_boxes")))
      b <- b[order(b$start_s)]
      fmt <- function(x, d = 2L) ifelse(is.na(x), "", formatC(x, format = "f", digits = d))
      rows <- lapply(seq_len(nrow(b)), function(i) {
        chosen <- b$id[i] %in% rv$sel
        shiny::tags$tr(
          class = paste(c("lab-row", if (chosen) "sel"), collapse = " "),
          `data-id` = b$id[i],
          onclick = sprintf(paste0("Shiny.setInputValue('pick_box', {id: '%s', ctrl: event.ctrlKey || event.metaKey, ",
                                   "shift: event.shiftKey, t: Date.now()}, {priority: 'event'})"), b$id[i]),
          shiny::tags$td(shiny::tags$input(
            type = "checkbox", checked = if (chosen) NA else NULL,
            onclick = sprintf(paste0("event.stopPropagation(); Shiny.setInputValue('toggle_box', ",
                                     "{id: '%s', t: Date.now()}, {priority: 'event'})"), b$id[i]))),
          shiny::tags$td(i), shiny::tags$td(fmt(b$start_s[i])), shiny::tags$td(fmt(b$end_s[i])),
          shiny::tags$td(fmt(b$low_hz[i], 0L)), shiny::tags$td(fmt(b$high_hz[i], 0L)),
          shiny::tags$td(nz(b$common_name[i])), shiny::tags$td(nz(b$scientific_name[i])))
      })
      shiny::tags$table(
        class = "lab-tbl",
        shiny::tags$thead(shiny::tags$tr(
          shiny::tags$th(""), shiny::tags$th(tr("lab_col_n")), shiny::tags$th(tr("lab_col_start")),
          shiny::tags$th(tr("lab_col_end")), shiny::tags$th(tr("lab_col_low")), shiny::tags$th(tr("lab_col_high")),
          shiny::tags$th(tr("lab_col_species")), shiny::tags$th(tr("lab_col_sci")))),
        shiny::tags$tbody(rows))
    })

    # whenever the primary selected box changes or moves: jump to it (see show_box)
    shiny::observeEvent(list(rv$sel, rv$ann), {
      if (length(rv$sel) == 0L) return()
      id <- utils::tail(rv$sel, 1L)
      show_box(id)
      push("pamlab_scroll_row", list(id = id))
    }, ignoreNULL = FALSE)

    # ---- editor ----
    names_seen <- function(col) {
      v <- rv$ann[[col]]
      sort(unique(v[!is.na(v)]))
    }
    shiny::observe({
      shiny::updateSelectizeInput(session, "ed_species", choices = names_seen("common_name"),
                                  selected = shiny::isolate(input$ed_species))
      shiny::updateSelectizeInput(session, "ed_sci", choices = names_seen("scientific_name"),
                                  selected = shiny::isolate(input$ed_sci))
    })
    output$editor_hint <- shiny::renderUI({
      n <- length(rv$sel)
      if (n == 0L) shiny::div(class = "lab-muted", tr("lab_no_selection"))
      else if (n > 1L) shiny::div(class = "lab-muted", tr("lab_multi_hint", n))
      else NULL
    })
    shiny::observeEvent(list(rv$sel, rv$ann), {
      if (length(rv$sel) == 0L) return()
      if (length(rv$sel) > 1L) {
        for (f in c("ed_sound", "ed_sex", "ed_stage")) shiny::updateTextInput(session, f, value = "")
        shiny::updateTextAreaInput(session, "ed_notes", value = "")
        shiny::updateNumericInput(session, "ed_conf", value = NA)
        shiny::updateSelectizeInput(session, "ed_species", choices = names_seen("common_name"), selected = "")
        shiny::updateSelectizeInput(session, "ed_sci", choices = names_seen("scientific_name"), selected = "")
        return()
      }
      row <- rv$ann[rv$ann$id == rv$sel]
      if (nrow(row) != 1L) return()
      shiny::updateNumericInput(session, "ed_start", value = round(row$start_s, 3))
      shiny::updateNumericInput(session, "ed_end", value = round(row$end_s, 3))
      shiny::updateNumericInput(session, "ed_low", value = round(row$low_hz, 1))
      shiny::updateNumericInput(session, "ed_high", value = round(row$high_hz, 1))
      shiny::updateSelectizeInput(session, "ed_species", choices = names_seen("common_name"),
                                  selected = nz(row$common_name))
      shiny::updateSelectizeInput(session, "ed_sci", choices = names_seen("scientific_name"),
                                  selected = nz(row$scientific_name))
      shiny::updateTextInput(session, "ed_sound", value = nz(row$sound_type))
      shiny::updateTextInput(session, "ed_sex", value = nz(row$sex))
      shiny::updateTextInput(session, "ed_stage", value = nz(row$life_stage))
      shiny::updateNumericInput(session, "ed_conf", value = row$confidence)
      shiny::updateTextAreaInput(session, "ed_notes", value = nz(row$notes))
    }, ignoreNULL = FALSE)
    # a common name that is already used with a scientific name fills it in
    shiny::observeEvent(input$ed_species, {
      sp <- trimws(as.character(input$ed_species))
      if (length(sp) == 1L && nzchar(sp) && !nzchar(trimws(as.character(inp("ed_sci", ""))))) {
        sci <- pam_lab_sci_lookup(rv$ann, sp)
        if (!is.na(sci)) shiny::updateSelectizeInput(session, "ed_sci", choices = names_seen("scientific_name"), selected = sci)
      }
    })

    txt <- function(x) {
      v <- trimws(as.character(inp(x, "")))
      if (nzchar(v)) v else NA_character_
    }
    do_save <- function() {
      n <- length(rv$sel)
      if (n == 0L) return(invisible(NULL))
      if (n > 1L) {
        vals <- list()
        if (!is.na(txt("ed_species"))) vals$common_name <- txt("ed_species")
        if (!is.na(txt("ed_sci"))) vals$scientific_name <- txt("ed_sci")
        if (!is.na(txt("ed_sound"))) vals$sound_type <- txt("ed_sound")
        if (!is.na(txt("ed_sex"))) vals$sex <- txt("ed_sex")
        if (!is.na(txt("ed_stage"))) vals$life_stage <- txt("ed_stage")
        if (!is.na(txt("ed_notes"))) vals$notes <- txt("ed_notes")
        cf <- inp("ed_conf", NA_real_)
        if (!is.na(cf)) vals$confidence <- cf
        if (length(vals)) change_ann(pam_lab_bulk_set(rv$ann, rv$sel, vals))
        return(invisible(NULL))
      }
      i <- which(rv$ann$id == rv$sel)
      if (length(i) != 1L) return(invisible(NULL))
      s <- inp("ed_start", NA_real_)
      e <- inp("ed_end", NA_real_)
      lo <- inp("ed_low", NA_real_)
      hi <- inp("ed_high", NA_real_)
      if (!is.na(s) && !is.na(e) && s >= e) return(say("lab_invalid_box", type = "error"))
      a <- data.table::copy(rv$ann)
      data.table::set(a, i, "start_s", s)
      data.table::set(a, i, "end_s", e)
      data.table::set(a, i, "low_hz", lo)
      data.table::set(a, i, "high_hz", hi)
      data.table::set(a, i, "common_name", txt("ed_species"))
      data.table::set(a, i, "scientific_name", txt("ed_sci"))
      data.table::set(a, i, "sound_type", txt("ed_sound"))
      data.table::set(a, i, "sex", txt("ed_sex"))
      data.table::set(a, i, "life_stage", txt("ed_stage"))
      data.table::set(a, i, "confidence", as.numeric(inp("ed_conf", NA_real_)))
      data.table::set(a, i, "notes", txt("ed_notes"))
      change_ann(a)
    }
    do_delete <- function() {
      if (length(rv$sel)) change_ann(rv$ann[!(rv$ann$id %in% rv$sel)], character())
    }
    shiny::observeEvent(input$save_box, do_save())
    shiny::observeEvent(input$delete_box, do_delete())

    # ---- undo / redo ----
    do_undo <- function() {
      u <- pam_lab_hist_undo(rv$hist, rv$ann)
      if (is.null(u)) return(invisible(NULL))
      rv$hist <- u$hist
      rv$ann <- u$state
      rv$sel <- intersect(rv$sel, rv$ann$id)
      save_all()
    }
    do_redo <- function() {
      u <- pam_lab_hist_redo(rv$hist, rv$ann)
      if (is.null(u)) return(invisible(NULL))
      rv$hist <- u$hist
      rv$ann <- u$state
      rv$sel <- intersect(rv$sel, rv$ann$id)
      save_all()
    }
    shiny::observeEvent(input$undo, do_undo())
    shiny::observeEvent(input$redo, do_redo())
    output$hist_buttons <- shiny::renderUI({
      off <- function(btn, empty) if (empty) shiny::tagAppendAttributes(btn, disabled = NA) else btn
      shiny::div(class = "lab-bar",
                 off(shiny::actionButton("undo", tr("lab_undo")), length(rv$hist$undo) == 0L),
                 off(shiny::actionButton("redo", tr("lab_redo")), length(rv$hist$redo) == 0L))
    })

    # ---- playback ----
    play <- function(start, end) {
      r <- cur_rec()
      if (is.null(r) || isTRUE(r$missing)) return(invisible(NULL))
      end <- min(end, start + 120, r$duration)
      seg <- pam_label_read_segment(r$path, start, end, mono = TRUE)
      if (!is.null(rv$audio)) unlink(file.path(session_dir, rv$audio$file))
      flags$tick <- flags$tick + 1L
      f <- sprintf("play_%d.wav", flags$tick)
      pam_label_write_segment(seg, file.path(session_dir, f), "wav")
      rv$audio <- list(file = f, src = paste0(prefix, "/", f), start = start, end = end)
      push("pamlab_play", list(src = rv$audio$src))
      invisible(NULL)
    }
    play_view <- function() {
      b <- win_bounds()
      play(b[1L], b[2L])
    }
    play_selection <- function() {
      want <- utils::tail(rv$sel, 1L)
      row <- if (length(want)) rv$ann[which(rv$ann$id == want)] else rv$ann[0L]
      if (nrow(row) == 1L) play(max(0, row$start_s - 0.1), row$end_s + 0.1)
    }
    shiny::observeEvent(input$play_window, play_view())
    shiny::observeEvent(input$play_box, play_selection())

    # ---- keyboard shortcuts (sent by pam_label.js) ----
    shiny::observeEvent(input$show_shortcuts, {
      keys <- sprintf("lab_sc_%d", 1:17)
      shiny::showModal(shiny::modalDialog(
        title = tr("lab_shortcuts"), easyClose = TRUE, footer = shiny::modalButton(tr("lab_close")),
        shiny::tags$table(class = "lab-tbl", shiny::tags$tbody(lapply(keys, function(k) {
          kv <- strsplit(tr(k), "|", fixed = TRUE)[[1L]]
          shiny::tags$tr(shiny::tags$td(shiny::tags$b(kv[1L])), shiny::tags$td(kv[2L]))
        })))))
    })
    set_mode <- function(m) shiny::updateRadioButtons(session, "mode", selected = m)
    shiny::observeEvent(input$key, {
      k <- input$key
      key <- as.character(k$key)
      ctrl <- isTRUE(k$ctrl)
      shift <- isTRUE(k$shift)
      r <- cur_rec()
      if (ctrl) {
        switch(key,
               z = if (shift) do_redo() else do_undo(),
               y = do_redo(),
               a = if (!is.null(r)) {
                 v <- win_bounds()
                 rv$sel <- pam_lab_boxes_in_rect(rv$ann, r$name, v[1L], v[2L], 0, 1e9)
               })
        return()
      }
      switch(key,
             d = set_mode("draw"), s = set_mode("select"), z = set_mode("zoom"),
             " " = play_view(), p = play_selection(),
             Delete = do_delete(), Backspace = do_delete(), Escape = rv$sel <- character(),
             ArrowLeft = pan_time(-(if (shift) 1 else 0.1) * rv$span),
             ArrowRight = pan_time((if (shift) 1 else 0.1) * rv$span),
             "+" = zoom_time(0.8), "=" = zoom_time(0.8), "-" = zoom_time(1.25), "_" = zoom_time(1.25),
             Enter = do_save(),
             n = , b = {
               if (!is.null(r)) {
                 id <- pam_lab_step_box(rv$ann, r$name, utils::tail(rv$sel, 1L), if (key == "n") 1L else -1L)
                 if (!is.na(id)) {
                   rv$sel <- id
                 }
               }
             })
    })

    # ---- import ----
    shiny::observeEvent(input$import_file, {
      f <- input$import_file
      dir.create(file.path(session_dir, "import"), showWarnings = FALSE)
      tabs <- list()
      read_rows <- 0L
      flagged <- 0L
      for (i in seq_len(nrow(f))) {
        cp <- file.path(session_dir, "import", f$name[i])
        file.copy(f$datapath[i], cp, overwrite = TRUE)
        t <- tryCatch(pam_label_read(cp), error = function(e) {
          say("lab_import_failed", f$name[i], conditionMessage(e), type = "error")
          NULL
        })
        if (is.null(t)) next
        rep <- attr(t, "import_report")
        read_rows <- read_rows + rep$rows_read
        flagged <- flagged + rep$n_flagged
        tabs[[length(tabs) + 1L]] <- t
      }
      if (length(tabs) == 0L) return()
      all <- pam_label_table(data.table::rbindlist(tabs, use.names = TRUE, fill = TRUE))
      m <- pam_lab_match_recordings(all, rv$recs$name)
      rv$imp <- list(tbl = m$tbl, rows = read_rows, flagged = flagged, unmatched = m$unmatched)
      shiny::showModal(shiny::modalDialog(
        title = tr("lab_import_title"), easyClose = TRUE,
        shiny::p(tr("lab_import_rows", read_rows, flagged)),
        if (length(m$unmatched)) shiny::p(tr("lab_import_unmatched", paste(utils::head(m$unmatched, 10L), collapse = ", "))),
        shiny::radioButtons("import_mode", NULL,
                            choices = stats::setNames(c("merge", "replace"),
                                                      c(tr("lab_import_merge"), tr("lab_import_replace")))),
        footer = shiny::tagList(shiny::modalButton(tr("lab_close")),
                                shiny::actionButton("import_apply", tr("lab_import_apply"), class = "btn-primary"))))
    })
    shiny::observeEvent(input$import_apply, {
      if (!is.null(rv$imp)) apply_import(rv$imp$tbl, inp("import_mode", "merge"))
      rv$imp <- NULL
      shiny::removeModal()
    })

    # ---- export ----
    shiny::observeEvent(input$do_export, {
      d <- out_path()
      if (is.null(d)) return(say("lab_need_out_dir", type = "warning"))
      ex <- file.path(d, "exports")
      a <- rv$ann
      switch(inp("export_format", "raven_file"),
             raven_file = pam_label_write(a, ex, "raven", by_file = TRUE),
             raven_all = pam_label_write(a, file.path(ex, "annotations_selections.txt"), "raven"),
             audacity = pam_label_write(a, file.path(ex, "audacity"), "audacity"),
             csv = pam_label_write(a, file.path(ex, "annotations_export.csv"), "csv"))
      say("lab_exported", ex)
    })

    # ---- clips for training ----
    clip_args <- function() {
      a <- data.table::copy(rv$ann)
      m <- match(a$file, rv$recs$name)
      a$file <- ifelse(is.na(m), a$file, rv$recs$path[m])
      done <- rv$recs$path[rv$recs$done & !rv$recs$missing]
      list(annotations = a, audio_dir = NULL,
           out_dir = trimws(as.character(inp("cl_out", ""))),
           mode = inp("cl_mode", "annotation"), clip_s = as.numeric(inp("cl_len", 3)),
           class_name = inp("cl_naming", "label"),
           noise = if (isTRUE(input$cl_noise)) "per_file" else "none",
           complete_files = if (length(done)) done else NULL,
           test_fraction = as.numeric(inp("cl_test", 0)), quiet = TRUE)
    }
    shiny::observeEvent(input$open_clips, {
      d <- out_path()
      rv$clips_prev <- NULL
      rv$clips_res <- NULL
      shiny::showModal(shiny::modalDialog(
        title = tr("lab_clips"), size = "l", easyClose = TRUE,
        shiny::radioButtons("cl_mode", tr("lab_clips_mode"),
                            choices = stats::setNames(c("annotation", "tile"),
                                                      c(tr("lab_clips_mode_annotation"), tr("lab_clips_mode_tile")))),
        shiny::div(
          class = "lab-bar",
          shiny::numericInput("cl_len", tr("lab_clips_len"), 3, min = 1, max = 30, width = "140px"),
          shiny::selectInput("cl_naming", tr("lab_clips_naming"), width = "260px",
                             choices = stats::setNames(c("label", "scientific_common", "scientific", "common"),
                                                       vapply(c("lab_naming_label", "lab_naming_scientific_common",
                                                                "lab_naming_scientific", "lab_naming_common"),
                                                              tr, character(1)))),
          shiny::numericInput("cl_test", tr("lab_clips_test"), 0, min = 0, max = 0.9, step = 0.1, width = "200px")),
        shiny::checkboxInput("cl_noise", tr("lab_clips_noise"), FALSE),
        shiny::textInput("cl_out", tr("lab_clips_out"), value = if (is.null(d)) "" else file.path(d, "clips"), width = "100%"),
        shiny::uiOutput("clips_report"),
        footer = shiny::tagList(shiny::modalButton(tr("lab_close")),
                                shiny::actionButton("cl_preview", tr("lab_clips_preview")),
                                shiny::actionButton("cl_run", tr("lab_clips_run"), class = "btn-primary"))))
    })
    shiny::observeEvent(input$cl_preview, {
      a <- clip_args()
      if (!nzchar(a$out_dir)) a$out_dir <- file.path(session_dir, "clips_preview")
      rv$clips_res <- NULL
      rv$clips_prev <- tryCatch(do.call(pam_label_clips, c(a, list(dry_run = TRUE))),
                                error = function(e) {
                                  shiny::showNotification(conditionMessage(e), type = "error")
                                  NULL
                                })
    })
    shiny::observeEvent(input$cl_run, {
      a <- clip_args()
      if (!nzchar(a$out_dir)) return(say("lab_clips_need_out", type = "warning"))
      rv$clips_prev <- NULL
      rv$clips_res <- tryCatch(
        shiny::withProgress(message = tr("lab_clips_run"), value = 0.3,
                            do.call(pam_label_clips, a)),
        error = function(e) {
          pam_log("ERROR", paste("Clips failed:", conditionMessage(e)), stage = "label_app")
          shiny::showNotification(conditionMessage(e), type = "error")
          NULL
        })
    })
    shiny::observeEvent(input$train_now, {
      folder <- rv$clips_res$out_dir
      if (is.null(folder) || !nzchar(folder)) return()
      ok <- tryCatch(pam_lab_launch_training(folder), error = function(e) FALSE)
      if (isTRUE(ok)) {
        say("lab_train_started")
      } else {
        say("lab_train_failed", pam_lab_train_expr(folder), type = "warning")
      }
    })
    output$clips_report <- shiny::renderUI({
      res <- if (!is.null(rv$clips_res)) rv$clips_res else rv$clips_prev
      if (is.null(res)) return(NULL)
      s <- res$summary
      by_label <- if (nrow(s)) s[, list(n_clips = sum(n_clips)), by = "class"] else s
      head_txt <- if (!is.null(rv$clips_res)) {
        tr("lab_clips_done", sum(s$n_clips), res$out_dir)
      } else {
        tr("lab_clips_preview_n", sum(s$n_clips), nrow(by_label), nrow(res$skipped))
      }
      next_step <- if (!is.null(rv$clips_res)) {
        tr("lab_clips_next", gsub("\\\\", "/", res$out_dir, fixed = FALSE))
      }
      issues <- if (!is.null(res$train_check)) {
        if (length(res$train_check$issues)) tr("lab_clips_issues", paste(res$train_check$issues, collapse = " | "))
        else tr("lab_clips_ok")
      }
      shiny::tagList(
        shiny::p(head_txt),
        if (nrow(by_label)) {
          shiny::div(class = "lab-scroll", shiny::tags$table(
            class = "lab-tbl",
            shiny::tags$thead(shiny::tags$tr(shiny::tags$th(tr("lab_clips_col_label")), shiny::tags$th(tr("lab_clips_col_n")))),
            shiny::tags$tbody(lapply(seq_len(nrow(by_label)), function(i) {
              shiny::tags$tr(shiny::tags$td(by_label$class[i]), shiny::tags$td(by_label$n_clips[i]))
            }))))
        },
        if (!is.null(issues)) shiny::p(class = "lab-muted", issues),
        if (!is.null(next_step)) shiny::p(class = "lab-muted", next_step),
        if (!is.null(rv$clips_res) && nrow(rv$clips_res$clips) > 0L) {
          shiny::actionButton("train_now", tr("lab_train_now"), class = "btn-primary")
        })
    })
  }

  shiny::shinyApp(ui, server)
}
