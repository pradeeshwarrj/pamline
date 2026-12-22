#' Read and validate a pamline configuration file
#'
#' @param path Path to a YAML config file (required). There is no default:
#'   pamline never looks for a configuration in the working directory.
#' @return A named list of class `pam_config`, with all paths resolved
#'   against `paths$project_root`.
#' @details Missing keys fall back to the template defaults
#'   (`system.file("extdata", "config_template.yml", package = "pamline")`).
#'   A relative `paths$project_root` is resolved against the folder that holds
#'   the config file, not the working directory. The template uses `".."`, so a
#'   config saved as `<project>/config/config.yml` points at `<project>`.
#' @export
#' @examples
#' ex <- pam_example_project()
#' cfg <- pam_config_read(ex$config)
#' cfg$birdnet$run_id
#' cfg$paths$audio_standardized
pam_config_read <- function(path) {
  if (missing(path) || is.null(path) || !is.character(path) || length(path) != 1L ||
      is.na(path) || !nzchar(path)) {
    rlang::abort(c("`path` must be the path to your config file.",
                   i = "For example: pam_config_read(\"E:/MyProject/config/config.yml\")."))
  }
  if (!file.exists(path)) {
    rlang::abort(sprintf("Config file not found: %s", path))
  }

  default_template <- system.file("extdata", "config_template.yml", package = "pamline", mustWork = FALSE)
  defaults <- if (nzchar(default_template) && file.exists(default_template)) {
    yaml::read_yaml(default_template)
  } else {
    list()
  }

  user <- yaml::read_yaml(path)
  if (!is.list(user)) user <- list()
  cfg <- utils::modifyList(defaults, user)
  # The user's acoustic_indices is a selection, not overrides of the template:
  # modifyList() would drop indices listed without settings ("ACI:") and keep
  # template indices the user left out.
  if (is.list(user$soundscape) && "acoustic_indices" %in% names(user$soundscape)) {
    cfg$soundscape["acoustic_indices"] <- list(user$soundscape$acoustic_indices)
  }

  config_dir <- dirname(normalizePath(path, winslash = "/", mustWork = TRUE))
  root_dir <- pam_or(cfg$paths$project_root, ".")
  if (!fs::is_absolute_path(root_dir)) root_dir <- file.path(config_dir, root_dir)
  root <- normalizePath(root_dir, winslash = "/", mustWork = FALSE)

  if (!is.null(cfg$paths)) {
    cfg$paths <- lapply(cfg$paths, function(p) {
      if (fs::is_absolute_path(p)) p else as.character(fs::path(root, p))
    })
  }
  cfg$paths$project_root <- root

  pam_config_validate(cfg)
  structure(cfg, class = c("pam_config", "list"))
}

#' Project folder of a configuration
#'
#' @param cfg A config list.
#' @return `cfg$paths$project_root`. Aborts when it is missing, so no output
#'   is ever written relative to the working directory by default.
#' @keywords internal
#' @noRd
pam_project_root <- function(cfg) {
  root <- cfg$paths$project_root
  if (is.null(root) || length(root) != 1L || is.na(root) || !nzchar(root)) {
    rlang::abort(c("The configuration has no `paths$project_root`.",
                   i = "Read it with pam_config_read(\"<path to config.yml>\")."))
  }
  root
}

#' Alias for pam_config_read
#'
#' @param path Path to config file (required).
#' @return pam_config object.
#' @examples
#' ex <- pam_example_project()
#' cfg <- pam_load_config(ex$config)
#' cfg$filenames$timezone
#' @export
pam_load_config <- function(path) {
  pam_config_read(path = path)
}

#' Validate a pamline configuration
#'
#' @param cfg A config list.
#' @return `cfg`, invisibly. Aborts with a clear message on invalid values.
#' @examples
#' ex <- pam_example_project()
#' pam_config_validate(ex$cfg)          # fine: returns the config invisibly
#'
#' bad <- ex$cfg
#' bad$birdnet$min_confidence <- 2      # must be between 0 and 1
#' res <- try(pam_config_validate(bad), silent = TRUE)
#' inherits(res, "try-error")
#' @export
pam_config_validate <- function(cfg) {
  acc <- new.env(parent = emptyenv())   # local accumulator (no `<<-`)
  acc$problems <- character()
  chk <- function(ok, msg) if (!isTRUE(ok)) acc$problems <- c(acc$problems, msg)

  if (!is.null(cfg$birdnet)) {
    if (!is.null(cfg$birdnet$min_confidence)) {
      chk(cfg$birdnet$min_confidence >= 0 && cfg$birdnet$min_confidence <= 1, "birdnet$min_confidence must be in [0, 1]")
    }
    if (!is.null(cfg$birdnet$workers)) {
      chk(cfg$birdnet$workers >= 1, "birdnet$workers must be >= 1")
    }
    if (!is.null(cfg$birdnet$overlap_s)) {
      chk(cfg$birdnet$overlap_s >= 0, "birdnet$overlap_s must be >= 0")
    }
    if (!is.null(cfg$birdnet$backend)) {
      chk(identical(cfg$birdnet$backend, "birdnet"),
          "birdnet$backend must be \"birdnet\" (the birdnetR engine was removed); delete the line to use the default")
    }
    if (!is.null(cfg$birdnet$model)) {
      chk(length(cfg$birdnet$model) == 1L &&
            cfg$birdnet$model %in% c("custom", "birdnet_v2.4", "birdnet_v3.0"),
          "birdnet$model must be \"custom\", \"birdnet_v2.4\" or \"birdnet_v3.0\" (see pam_birdnet_download())")
    }
    if (identical(cfg$birdnet$model, "birdnet_v3.0")) {
      chk(is.null(cfg$birdnet$precision) || cfg$birdnet$precision %in% c("fp16", "fp32"),
          "birdnet$precision for birdnet_v3.0 must be \"fp16\" or \"fp32\" (there is no int8 file)")
      chk(is.null(cfg$birdnet$lang) || (length(cfg$birdnet$lang) == 1L &&
                                         cfg$birdnet$lang %in% pam_birdnet_v3_languages()),
          sprintf("birdnet$lang for birdnet_v3.0 must be one of: %s",
                  paste(pam_birdnet_v3_languages(), collapse = ", ")))
    }
    if (!is.null(cfg$birdnet$precision)) {
      chk(length(cfg$birdnet$precision) == 1L && cfg$birdnet$precision %in% c("int8", "fp16", "fp32"),
          "birdnet$precision must be \"int8\", \"fp16\" or \"fp32\"")
    }
    if (!is.null(cfg$birdnet$library)) {
      chk(length(cfg$birdnet$library) == 1L && cfg$birdnet$library %in% c("tflite", "litert", "onnx"),
          "birdnet$library must be \"tflite\", \"litert\" or \"onnx\" (or null for the fastest available)")
      chk(!identical(cfg$birdnet$library, "onnx") || identical(cfg$birdnet$model, "birdnet_v3.0"),
          "birdnet$library \"onnx\" is only for birdnet$model \"birdnet_v3.0\"; use \"tflite\" or \"litert\" for BirdNET 2.4 and custom classifiers")
    }
    if (!is.null(cfg$birdnet$top_k)) {
      chk(is.numeric(cfg$birdnet$top_k) && length(cfg$birdnet$top_k) == 1L &&
            cfg$birdnet$top_k >= 1 && cfg$birdnet$top_k == round(cfg$birdnet$top_k),
          "birdnet$top_k must be a whole number >= 1, or null for no limit")
    }
    for (key in c("py_batch_size", "n_producers")) {
      if (!is.null(cfg$birdnet[[key]])) {
        v <- cfg$birdnet[[key]]
        chk(is.numeric(v) && length(v) == 1L && v >= 1 && v == round(v),
            sprintf("birdnet$%s must be a whole number >= 1", key))
      }
    }
    if (!is.null(cfg$birdnet$sigmoid_sensitivity)) {
      chk(is.numeric(cfg$birdnet$sigmoid_sensitivity) && cfg$birdnet$sigmoid_sensitivity > 0,
          "birdnet$sigmoid_sensitivity must be > 0")
    }
  }

  if (!is.null(cfg$soundscape$engine)) {
    chk(length(cfg$soundscape$engine) == 1L && cfg$soundscape$engine %in% c("r", "maad"),
        "soundscape$engine must be \"r\" or \"maad\"")
  }

  if (!is.null(cfg$calibration)) {
    cc <- cfg$calibration
    if (!is.null(cc$target_precision)) {
      chk(is.numeric(cc$target_precision) && length(cc$target_precision) == 1L &&
            cc$target_precision > 0 && cc$target_precision < 1,
          "calibration$target_precision must be a number between 0 and 1 (not 0 or 1)")
    }
    for (key in c("min_judged", "min_per_class")) {
      if (!is.null(cc[[key]])) {
        chk(is.numeric(cc[[key]]) && length(cc[[key]]) == 1L && cc[[key]] >= 1,
            sprintf("calibration$%s must be a number >= 1", key))
      }
    }
    if (!is.null(cc$own_max_p)) {
      chk(is.numeric(cc$own_max_p) && length(cc$own_max_p) == 1L && cc$own_max_p > 0 &&
            cc$own_max_p <= 1,
          "calibration$own_max_p must be a number above 0 and up to 1")
    }
    one_of <- function(key, ok) {
      if (!is.null(cc[[key]])) {
        chk(length(cc[[key]]) == 1L && cc[[key]] %in% ok,
            sprintf("calibration$%s must be one of: %s", key, paste(ok, collapse = ", ")))
      }
    }
    one_of("engine", c("per_species", "hierarchical"))
    one_of("select", c("one_se_logloss", "best_auc"))
    one_of("fold_group", c("clip", "recording", "night"))
    if (!is.null(cc$models)) {
      chk(length(cc$models) > 0L && all(unlist(cc$models) %in% c("m0", "m1", "m2", "m3")),
          "calibration$models must be some of: m0, m1, m2, m3")
    }
    if (!is.null(cc$k_folds)) {
      chk(is.numeric(cc$k_folds) && length(cc$k_folds) == 1L && cc$k_folds >= 2, "calibration$k_folds must be 2 or more")
    }
    if (!is.null(cc$score_scale)) {
      chk(length(cc$score_scale) == 1L && cc$score_scale %in% c("logit", "raw"),
          "calibration$score_scale must be \"logit\" or \"raw\"")
    }
  }

  if (!is.null(cfg$validation$overlap)) {
    ov <- cfg$validation$overlap
    chk(is.numeric(ov) && length(ov) == 1L && ov >= 0 && ov <= 1, "validation$overlap must be a number from 0 to 1")
  }
  vc <- cfg$validation
  if (!is.null(vc$occasion_unit)) {
    chk(length(vc$occasion_unit) == 1L && vc$occasion_unit %in% c("day", "recording", "segment"),
        "validation$occasion_unit must be \"day\", \"recording\" or \"segment\"")
  }
  if (!is.null(vc$occasion_threshold)) {
    ot <- vc$occasion_threshold
    chk(is.numeric(ot) && length(ot) == 1L && ot >= 0 && ot <= 1, "validation$occasion_threshold must be a number from 0 to 1")
  }
  if (length(unlist(vc$occasion_strata))) {
    chk(all(unlist(vc$occasion_strata) %in% c("site", "month")), "validation$occasion_strata can hold \"site\" and \"month\" only")
  }
  if (!is.null(vc$n_occasions_per_stratum)) {
    no <- vc$n_occasions_per_stratum
    chk(is.numeric(no) && length(no) == 1L && no >= 1, "validation$n_occasions_per_stratum must be 1 or more")
  }
  if (!is.null(cfg$validation$consensus)) {
    chk(length(cfg$validation$consensus) == 1L && cfg$validation$consensus %in% c("all_agree", "majority"),
        "validation$consensus must be \"all_agree\" or \"majority\"")
  }

  if (!is.null(cfg$occupancy$occasion_length_days)) {
    chk(cfg$occupancy$occasion_length_days >= 1, "occupancy$occasion_length_days must be >= 1")
  }
  if (!is.null(cfg$occupancy$detection)) {
    chk(length(cfg$occupancy$detection) == 1L && cfg$occupancy$detection %in% c("threshold", "p_correct"),
        "occupancy$detection must be \"threshold\" or \"p_correct\"")
  }
  if (!is.null(cfg$occupancy$p_min)) {
    pm <- cfg$occupancy$p_min
    chk(is.numeric(pm) && length(pm) == 1L && pm > 0 && pm < 1, "occupancy$p_min must be between 0 and 1")
  }

  if (!is.null(cfg$filenames$pattern) && nzchar(cfg$filenames$pattern)) {
    chk(!is.na(tryCatch(regexpr(cfg$filenames$pattern, "x", perl = TRUE), error = function(e) NA)), "filenames$pattern is not a valid PCRE regex")
  }

  if (!is.null(cfg$filenames$timezone) && nzchar(cfg$filenames$timezone)) {
    chk(cfg$filenames$timezone %in% OlsonNames(), "filenames$timezone is not a valid Olson timezone")
  }

  if (length(acc$problems)) {
    rlang::abort(c("Invalid pamline configuration:", stats::setNames(acc$problems, rep("x", length(acc$problems)))))
  }
  invisible(cfg)
}

