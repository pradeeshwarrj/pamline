# Stage 8: Reports (HTML, PDF, Excel)
# Gathers outputs from all stages and renders summary reports.

#' Gather report data from all completed stages
#'
#' Reads outputs from Stages 1, 4, 5, 5b and 6 and returns a single
#' list suitable for passing to the report template or Excel writer.
#' Missing stages are returned as NULL with a warning.
#'
#' @param cfg A list from \code{pam_config_read}.
#' @param run_id Character. The detection run to report on.
#' @param species Optional species (scientific or common names) to restrict
#'   the tables per species to. Effort, richness and the counts of the cleaning
#'   steps always describe the whole run.
#' @return A named list with elements \code{effort}, \code{detections},
#'   \code{species_counts}, \code{hourly_pattern}, \code{precision},
#'   \code{recall}, \code{occupancy}, and the ecological products
#'   \code{activity_hour}, \code{activity_week}, \code{richness_sites},
#'   \code{richness_estimates}, \code{richness_accumulation} and
#'   \code{thresholds} (see \code{pam_report_ecology}); then what the report
#'   says about the run itself: \code{project}, \code{methods},
#'   \code{quality} (data quality checks), \code{funnel} (from raw detections
#'   to kept events), \code{species_summary} (one row per species),
#'   \code{presence} (share of recorded days with a detection, per species and
#'   site), \code{by_threshold}, \code{still_to_review}, \code{confusion},
#'   \code{review} (number of verdicts), \code{agreement}, the
#'   \code{calibration} tables, \code{soundscape} (hourly indices) and
#'   \code{findings} (the key findings in words).
#' @keywords internal
pam_report_data <- function(cfg, run_id, species = NULL) {
  out <- list(
    effort = NULL,
    detections = NULL,
    species_counts = NULL,
    hourly_pattern = NULL,
    precision = NULL,
    recall = NULL,
    occupancy = NULL,
    activity_hour = NULL,
    activity_week = NULL,
    richness_sites = NULL,
    richness_estimates = NULL,
    richness_accumulation = NULL,
    thresholds = NULL
  )

  # ---- Effort (Stage 1) ----
  master_path <- file.path(cfg$paths$metadata, "audio_master.csv")
  if (file.exists(master_path)) {
    master <- data.table::fread(master_path)
    tz <- if (!is.null(cfg$filenames$timezone) &&
              nzchar(cfg$filenames$timezone)) {
      cfg$filenames$timezone
    } else {
      "Asia/Kolkata"
    }
    if ("start_time" %in% names(master)) {
      if (is.character(master$start_time)) {
        master[, start_time := as.POSIXct(start_time, tz = "UTC")]
      }
      attr(master$start_time, "tzone") <- tz
    }
    if ("grid" %in% names(master)) {
      pam_site_id(master)
    }
    min_effort_h <- if (!is.null(cfg$occupancy$min_effort_hours)) {
      cfg$occupancy$min_effort_hours
    } else {
      2
    }
    out$effort <- pam_daily_effort(master, tz = tz,
                                   min_effort_h = min_effort_h)
  } else {
    pam_log("WARN", "audio_master.csv not found; skipping effort",
            stage = "08_report", log_dir = cfg$paths$logs)
  }

  # ---- Detections (Stage 4) ----
  det_path <- file.path(cfg$paths$detections, run_id,
                        "processed", "detections_clean.csv")
  if (file.exists(det_path)) {
    det <- data.table::fread(det_path)
    out$detections <- det

    out$species_counts <- det[, .(
      events = .N,
      sites = data.table::uniqueN(grid)
    ), by = species][order(-events)]

    if ("detection_datetime" %in% names(det)) {
      det[, hour := as.integer(
        substr(as.character(detection_datetime), 12, 13)
      )]
      out$hourly_pattern <- det[, .(n = .N), by = hour][order(hour)]
    }
  } else {
    pam_log("WARN",
            paste("detections_clean.csv not found for run", run_id),
            stage = "08_report", log_dir = cfg$paths$logs)
  }

  # ---- Validation precision (Stage 5) ----
  prec_path <- file.path(cfg$paths$detections, run_id,
                         "validation", "precision_by_cell.csv")
  if (file.exists(prec_path)) {
    out$precision <- data.table::fread(prec_path)
  }

  # ---- Validation recall (Stage 5b) ----
  recall_path <- file.path(cfg$paths$detections, run_id,
                           "validation",
                           "recall_by_species_threshold.csv")
  if (file.exists(recall_path)) {
    out$recall <- data.table::fread(recall_path)
  }

  # ---- Occupancy (Stage 6) ----
  occ_path <- file.path(cfg$paths$occupancy, run_id,
                        "occupancy_summary.csv")
  if (file.exists(occ_path)) {
    out$occupancy <- data.table::fread(occ_path)
  }

  # ---- Activity, richness and thresholds ----
  ecology <- pam_report_ecology(cfg, run_id, out)
  out[names(ecology)] <- ecology

  # ---- The run itself, one row per species, reliability, findings ----
  details <- pam_report_details(cfg, run_id, out, species)
  out[names(details)] <- details
  if (!is.null(species) && !is.null(out$species_summary)) {
    chosen <- out$species_summary$scientific_name
    for (nm in c("species_counts", "precision", "recall", "occupancy", "activity_hour",
                 "activity_density", "activity_week", "thresholds")) {
      x <- out[[nm]]
      if (is.null(x)) next
      sci <- if ("scientific_name" %in% names(x)) x$scientific_name else sub("_.*$", "", x$species)
      out[[nm]] <- x[sci %in% chosen]
    }
  }
  out$findings <- pam_report_findings(out)

  return(out)
}


#' Activity, richness and threshold tables for the report
#'
#' Computes the tables of the ecological products from the cleaned detections
#' and the recording effort. Anything that cannot be computed (for example when
#' a stage has not been run) is left \code{NULL} and noted in the log; it never
#' stops the report.
#'
#' @param cfg A list from \code{pam_config_read}.
#' @param run_id Character. The detection run.
#' @param data The list built so far by \code{pam_report_data}.
#' @return A named list: \code{activity_hour} and \code{activity_week}
#'   (detections per recorded hour by hour of day and by week),
#'   \code{activity_density} (the smooth activity curves of
#'   \code{pam_activity_density}, with an "All species" curve),
#'   \code{richness_sites}, \code{richness_estimates},
#'   \code{richness_accumulation} (see \code{pam_richness}) and
#'   \code{thresholds} (the species thresholds saved by
#'   \code{pam_species_thresholds}, when present).
#' @keywords internal
pam_report_ecology <- function(cfg, run_id, data) {
  out <- list(activity_hour = NULL, activity_density = NULL, activity_week = NULL,
              richness_sites = NULL,
              richness_estimates = NULL, richness_accumulation = NULL, thresholds = NULL)
  skipped <- function(what, e) {
    pam_log("INFO", sprintf("%s not added to the report: %s", what, conditionMessage(e)),
            stage = "08_report", log_dir = cfg$paths$logs)
  }
  usable <- function(x) !is.null(x) && nrow(x) > 0L
  activity_columns <- c("period", "species", "scientific_name", "n_detections",
                        "effort_hours", "detections_per_hour", "relative_activity")

  if (usable(data$detections) && usable(data$effort)) {
    tryCatch({
      activity <- suppressMessages(pam_activity(cfg, run_id, by = "hour"))
      out$activity_hour <- activity[, activity_columns, with = FALSE]
      tryCatch(
        out$activity_density <- pam_activity_density(activity, all_species = TRUE),
        error = function(e) skipped("Activity density", e))
    }, error = function(e) skipped("Hourly activity", e))
    tryCatch({
      activity <- suppressMessages(pam_activity(cfg, run_id, by = "week"))
      out$activity_week <- activity[, activity_columns, with = FALSE]
    }, error = function(e) skipped("Weekly activity", e))
    tryCatch({
      richness <- suppressWarnings(suppressMessages(pam_richness(cfg, run_id)))
      if (nrow(richness$sites) > 0L) {
        out$richness_sites <- richness$sites
        out$richness_estimates <- richness$estimates
        out$richness_accumulation <- richness$accumulation
      }
    }, error = function(e) skipped("Richness", e))
  }

  thresholds_path <- file.path(cfg$paths$detections, run_id, "validation", "species_thresholds.csv")
  if (file.exists(thresholds_path)) {
    out$thresholds <- tryCatch(data.table::fread(thresholds_path), error = function(e) NULL)
  }
  out
}


#' Write summary tables to an Excel workbook
#'
#' Creates one sheet per report section with the key summary tables.
#'
#' @param data A list from \code{pam_report_data}.
#' @param output_path Character. Path for the \code{.xlsx} file.
#' @return Invisibly, the output path.
#' @keywords internal
pam_report_excel <- function(data, output_path) {
  if (!requireNamespace("openxlsx", quietly = TRUE)) {
    stop("Package 'openxlsx' is needed for Excel output. ",
         "Install with install.packages('openxlsx').", call. = FALSE)
  }

  wb <- openxlsx::createWorkbook()
  head_style <- openxlsx::createStyle(textDecoration = "bold", fgFill = "#E4E6D6", border = "bottom", wrapText = TRUE)
  has <- function(x) !is.null(x) && nrow(x) > 0

  p <- data$project
  about <- if (is.null(p)) NULL else data.table::data.table(
    item = c("Project", "Run", "First day", "Last day", "Sites", "Recorded hours", "Species chosen for this report", "Made with", "Made on"),
    value = c(p$name, p$run_id, format(p$first), format(p$last), format(p$n_sites), format(round(p$hours, 1)),
              if (is.null(p$species)) "all" else paste(p$species, collapse = ", "),
              paste("pamline", utils::packageVersion("pamline")), format(Sys.time(), "%Y-%m-%d %H:%M")))

  sheets <- list(
    Cover = about,
    Key_Findings = if (length(data$findings)) data.table::data.table(
      finding = gsub("**", "", data$findings, fixed = TRUE)),
    Methods = data$methods,
    Data_Quality = data$quality,
    Cleaning_Funnel = data$funnel,
    Species_Summary = data$species_summary,
    Effort = data$effort,
    Detections = data$species_counts,
    Hourly_Pattern = data$hourly_pattern,
    Precision = data$precision,
    Precision_Threshold = data$by_threshold,
    Still_To_Review = data$still_to_review,
    Confusion = data$confusion,
    Reviewer_Agreement = data$agreement,
    Recall = data$recall,
    Calibration = data$calibration,
    Species_Thresholds = data$thresholds,
    Occupancy = data$occupancy,
    Richness_Sites = data$richness_sites,
    Richness_Estimates = data$richness_estimates,
    Species_Accumulation = data$richness_accumulation,
    Activity_Hour = data$activity_hour,
    Activity_Density = data$activity_density,
    Activity_Week = data$activity_week,
    Soundscape_Hourly = data$soundscape
  )
  # an empty workbook cannot be opened, so the cover is always there
  if (!any(vapply(sheets, has, logical(1)))) sheets$Cover <- data.table::data.table(item = "Report", value = "no data")
  for (sheet in names(sheets)) {
    table <- sheets[[sheet]]
    if (!has(table)) next
    openxlsx::addWorksheet(wb, sheet)
    openxlsx::writeData(wb, sheet, table, headerStyle = head_style, withFilter = !sheet %in% c("Cover", "Key_Findings"))
    openxlsx::freezePane(wb, sheet, firstRow = TRUE)
    width <- vapply(seq_along(table), function(i) {
      max(nchar(names(table)[i]), nchar(as.character(utils::head(table[[i]], 200L))), 6L, na.rm = TRUE) + 3
    }, numeric(1))
    openxlsx::setColWidths(wb, sheet, cols = seq_along(table), widths = pmin(width, if (sheet == "Key_Findings") 140 else 60))
  }

  openxlsx::saveWorkbook(wb, output_path, overwrite = TRUE)
  invisible(output_path)
}


#' Generate PAM workflow reports
#'
#' Gathers outputs from all completed stages and renders summary
#' reports in HTML, PDF and/or Excel format.
#'
#' @param cfg A list from \code{pam_config_read}.
#' @param run_id Character. The detection run to report on. Defaults to
#'   \code{cfg$birdnet$run_id}.
#' @param formats Character vector. One or more of \code{"html"},
#'   \code{"pdf"}, \code{"excel"}. Defaults to
#'   \code{cfg$report$formats}.
#' @param output_dir Character. Directory for the output files.
#'   Defaults to \code{cfg$paths$reports}.
#' @param force Logical. Overwrite existing reports? Default FALSE.
#' @param sections Character vector. Sections to include, any of
#'   \code{"findings"}, \code{"effort"}, \code{"species"}, \code{"sites"},
#'   \code{"activity"}, \code{"reliability"}, \code{"occupancy"},
#'   \code{"soundscape"} and \code{"methods"}. Defaults to
#'   \code{cfg$report$sections}, or all of them.
#' @param top_n Number of species in the figures, and of rows shown at first
#'   in the long tables. Defaults to \code{cfg$report$top_n}, or 12.
#' @param species Optional species (scientific or common names) to restrict
#'   the tables and figures per species to. Defaults to
#'   \code{cfg$report$species}, or all species.
#' @param clips Logical. Show a spectrogram, with its sound, of one clip of the
#'   six most detected species in the HTML report? Defaults to
#'   \code{cfg$report$clips}, or \code{TRUE}.
#' @return Invisibly, a character vector of generated file paths.
#' @details
#' HTML and PDF are rendered from an R Markdown template using
#' \code{rmarkdown::render}. PDF requires a LaTeX installation
#' (e.g. \code{tinytex::install_tinytex()}). If PDF rendering fails,
#' a warning is issued and the other formats are still produced.
#'
#' The HTML report is one file that needs no internet connection. It opens with
#' key findings: sentences made only from the numbers of the run. Then come the
#' recording effort with the data quality checks and the cleaning steps, the
#' species, the sites with their richness, the activity over the day and by
#' week, how reliable the detections are (weighted precision, calibration,
#' what still needs review), naive occupancy, the acoustic indices when
#' [pam_soundscape_run()] was used, and the settings of the run. A section
#' without data is left out and named at the end with the reason.
#'
#' Excel output is a workbook with a cover sheet, the key findings, the
#' settings, one row per species with everything known about it, and one sheet
#' for every other table; it is made with \code{openxlsx}.
#'
#' @examples
#' \donttest{
#' if (requireNamespace("rmarkdown", quietly = TRUE) && rmarkdown::pandoc_available()) {
#'   ex <- pam_example_project()
#'   res <- suppressMessages(pam_scan_audio(ex$cfg))
#'   proc <- suppressMessages(pam_process_detections(ex$cfg))
#'   occ <- suppressMessages(pam_build_occupancy(ex$cfg))
#'   files <- suppressMessages(pam_report(ex$cfg, formats = "html"))
#'   basename(files)
#' }
#' }
#' @export
pam_report <- function(cfg,
                       run_id = cfg$birdnet$run_id,
                       formats = cfg$report$formats,
                       output_dir = cfg$paths$reports,
                       force = FALSE,
                       sections = NULL,
                       top_n = NULL,
                       species = NULL,
                       clips = NULL) {
  stage <- "08_report"

  # arguments win over the config, the config over the defaults
  all_sections <- pam_report_sections()
  sections <- as.character(unlist(pam_or(sections, pam_or(cfg$report$sections, all_sections))))
  if (!length(sections)) sections <- all_sections
  unknown <- setdiff(sections, all_sections)
  if (length(unknown)) {
    rlang::abort(c(sprintf("Unknown report section: %s", paste(unknown, collapse = ", ")),
                   i = paste("Choose from:", paste(all_sections, collapse = ", "))))
  }
  top_n <- pam_or(top_n, pam_or(cfg$report$top_n, 12L))
  if (!is.numeric(top_n) || length(top_n) != 1L || is.na(top_n) || top_n < 1) {
    rlang::abort("`top_n` must be a whole number of 1 or more.")
  }
  top_n <- as.integer(top_n)
  species <- unlist(pam_or(species, cfg$report$species))
  if (!length(species) || identical(tolower(species), "all")) species <- NULL
  clips <- isTRUE(as.logical(pam_or(clips, pam_or(cfg$report$clips, TRUE))))

  if (!requireNamespace("rmarkdown", quietly = TRUE)) {
    stop("Package 'rmarkdown' is needed. ",
         "Install with install.packages('rmarkdown').", call. = FALSE)
  }

  if (!dir.exists(output_dir)) {
    dir.create(output_dir, recursive = TRUE)
  }

  pam_log("INFO",
          paste("Generating reports for run:", run_id),
          stage = stage, log_dir = cfg$paths$logs)

  # ---- Gather data ----
  data <- pam_report_data(cfg, run_id, species = species)

  # ---- Report parameters ----
  title <- if (!is.null(cfg$report$title) &&
               nzchar(cfg$report$title)) {
    cfg$report$title
  } else {
    "PAM Workflow Report"
  }
  author <- if (!is.null(cfg$report$author)) {
    cfg$report$author
  } else {
    ""
  }

  rmd_params <- list(
    title = title, author = author, data = data, clips = NULL, sections = sections,
    top_n = top_n, score_scale = pam_or(cfg$calibration$score_scale, "logit")
  )

  generated <- character()
  failed <- character()
  not_written <- function(format, e, hint = "") {
    pam_log("WARN", paste0(format, " failed: ", conditionMessage(e), hint), stage = stage, log_dir = cfg$paths$logs)
    TRUE
  }

  # ---- Find template ----
  template <- system.file("rmd", "pam_report.Rmd", package = "pamline")
  if (!nzchar(template)) {
    stop("Report template not found. Is the package installed?",
         call. = FALSE)
  }

  # ---- HTML ----
  if ("html" %in% formats) {
    html_out <- file.path(output_dir,
                          paste0("report_", run_id, ".html"))
    if (!force && file.exists(html_out)) {
      pam_log("INFO", "HTML report exists; skipping (use force=TRUE)",
              stage = stage, log_dir = cfg$paths$logs)
    } else {
      pam_log("INFO", "Rendering HTML report...",
              stage = stage, log_dir = cfg$paths$logs)
      bad <- tryCatch({
        if (clips && "species" %in% sections) {
          rmd_params$clips <- tryCatch(pam_report_clips(cfg, data), error = function(e) {
            pam_log("INFO", paste("No clips in the report:", conditionMessage(e)),
                    stage = stage, log_dir = cfg$paths$logs)
            NULL
          })
        }
        rmarkdown::render(
          input = template,
          output_format = "html_document",
          output_file = basename(html_out),
          output_dir = output_dir,
          intermediates_dir = tempdir(),
          params = rmd_params,
          envir = new.env(parent = asNamespace("pamline")),
          quiet = TRUE
        )
        generated <- c(generated, html_out)
        pam_log("INFO", paste("HTML:", html_out),
                stage = stage, log_dir = cfg$paths$logs)
        FALSE
      }, error = function(e) {
        not_written("HTML rendering", e)
      })
      if (bad) failed <- c(failed, "HTML")
    }
  }

  # ---- PDF ----
  if ("pdf" %in% formats) {
    pdf_out <- file.path(output_dir,
                         paste0("report_", run_id, ".pdf"))
    if (!force && file.exists(pdf_out)) {
      pam_log("INFO", "PDF report exists; skipping (use force=TRUE)",
              stage = stage, log_dir = cfg$paths$logs)
    } else {
      pam_log("INFO", "Rendering PDF report...",
              stage = stage, log_dir = cfg$paths$logs)
      bad <- tryCatch({
        rmarkdown::render(
          input = template,
          output_format = "pdf_document",
          output_file = basename(pdf_out),
          output_dir = output_dir,
          intermediates_dir = tempdir(),
          params = rmd_params,
          envir = new.env(parent = asNamespace("pamline")),
          quiet = TRUE
        )
        generated <- c(generated, pdf_out)
        pam_log("INFO", paste("PDF:", pdf_out),
                stage = stage, log_dir = cfg$paths$logs)
        FALSE
      }, error = function(e) {
        not_written("PDF rendering", e, " \nInstall LaTeX with: tinytex::install_tinytex()")
      })
      if (bad) failed <- c(failed, "PDF")
    }
  }

  # ---- Excel ----
  if ("excel" %in% formats) {
    xlsx_out <- file.path(output_dir,
                          paste0("report_", run_id, ".xlsx"))
    if (!force && file.exists(xlsx_out)) {
      pam_log("INFO", "Excel report exists; skipping (use force=TRUE)",
              stage = stage, log_dir = cfg$paths$logs)
    } else {
      pam_log("INFO", "Writing Excel report...",
              stage = stage, log_dir = cfg$paths$logs)
      bad <- tryCatch({
        pam_report_excel(data, xlsx_out)
        generated <- c(generated, xlsx_out)
        pam_log("INFO", paste("Excel:", xlsx_out),
                stage = stage, log_dir = cfg$paths$logs)
        FALSE
      }, error = function(e) {
        not_written("Excel writing", e)
      })
      if (bad) failed <- c(failed, "Excel")
    }
  }

  pam_log("INFO",
          paste("Report generation complete.",
                length(generated), "files produced."),
          stage = stage, log_dir = cfg$paths$logs)

  # a warning, so that the stage does not end as if everything was written
  if (length(failed)) {
    warning(paste(failed, collapse = " and "), " report not written; the reason is in the log (08_report.log)", call. = FALSE)
  }
  invisible(generated)
}
