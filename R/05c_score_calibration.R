# Stage 5c: calibrate the detector's score against the reviewed verdicts.
# A logistic regression relates "was this detection correct?" to the score, and
# is solved for the score at which a detection has a chosen probability of being
# correct (Wood & Kahl 2024; Navine et al. 2024).

utils::globalVariables(c("score", "p", "lower", "upper", "correct", "species_label",
                         "threshold_line", "target_line", "n_events_kept", "p_correct", "p_model"))

#' Transform scores for the calibration model (internal)
#'
#' @param score Numeric scores in (0, 1).
#' @param scale `"logit"` or `"raw"`.
#' @return Numeric vector on the model scale. Scores are kept away from 0 and 1
#'   so that the logit stays finite.
#' @keywords internal
#' @noRd
pam_calib_x <- function(score, scale = c("logit", "raw")) {
  scale <- match.arg(scale)
  if (scale == "raw") return(as.numeric(score))
  stats::qlogis(pmin(pmax(as.numeric(score), 1e-6), 1 - 1e-6))
}

#' Back-transform from the model scale to a score (internal)
#' @keywords internal
#' @noRd
pam_calib_score <- function(x, scale = c("logit", "raw")) {
  scale <- match.arg(scale)
  if (scale == "raw") x else stats::plogis(x)
}

#' Fit one calibration model (internal)
#'
#' @param d Table with `x` (model-scale score) and `y` (1 = correct, 0 = incorrect).
#' @param min_judged,min_per_class Minimum judged samples, and minimum samples
#'   of each outcome, needed before a model is fitted.
#' @param max_p Largest p-value of the slope for which the model is accepted
#'   (`Inf` accepts any slope).
#' @return A one-row list with the coefficients and diagnostics, including the
#'   area under the ROC curve `auc`. `status` is "ok", "too_few",
#'   "one_outcome", "no_score_range", "separation", "no_convergence",
#'   "no_slope" (a slope that is not positive) or "weak_slope" (a positive slope
#'   that is not significant at `max_p`).
#' @keywords internal
#' @noRd
pam_calib_fit_one <- function(d, min_judged, min_per_class, max_p = Inf) {
  n <- nrow(d); nc <- sum(d$y == 1); ni <- sum(d$y == 0)
  out <- list(n_judged = n, n_correct = nc, n_incorrect = ni, intercept = NA_real_,
              slope = NA_real_, slope_se = NA_real_, slope_p = NA_real_, auc = NA_real_,
              x_min = if (n) min(d$x) else NA_real_, x_max = if (n) max(d$x) else NA_real_,
              vcov = matrix(NA_real_, 2, 2), status = "ok")
  if (n < min_judged) { out$status <- "too_few"; return(out) }
  if (min(nc, ni) < min_per_class) { out$status <- "one_outcome"; return(out) }
  if (length(unique(d$x)) < 3L) { out$status <- "no_score_range"; return(out) }
  out$auc <- pam_calib_auc(d$x, d$y)
  flags <- new.env(parent = emptyenv()); flags$sep <- FALSE
  fit <- withCallingHandlers(
    tryCatch(stats::glm(y ~ x, data = d, family = stats::binomial()), error = function(e) NULL),
    warning = function(w) {
      if (grepl("fitted probabilities numerically 0 or 1", conditionMessage(w), fixed = TRUE)) {
        flags$sep <- TRUE
      }
      invokeRestart("muffleWarning")
    })
  if (is.null(fit)) { out$status <- "no_convergence"; return(out) }
  if (!isTRUE(fit$converged)) {
    # a non-converging logistic fit is almost always (quasi-)complete separation
    out$status <- if (flags$sep) "separation" else "no_convergence"
    return(out)
  }
  sm <- summary(fit)$coefficients
  out$intercept <- unname(stats::coef(fit)[1]); out$slope <- unname(stats::coef(fit)[2])
  out$slope_se <- sm[2, 2]; out$slope_p <- sm[2, 4]; out$vcov <- stats::vcov(fit)
  if (flags$sep || !is.finite(out$slope_se) || out$slope_se > 1e3) {
    out$status <- "separation"
  } else if (out$slope <= 0) {
    out$status <- "no_slope"
  } else if (is.finite(max_p) && (!is.finite(out$slope_p) || out$slope_p > max_p)) {
    out$status <- "weak_slope"
  }
  out
}

#' Area under the ROC curve (internal)
#'
#' The probability that a correct detection scores higher than an incorrect one
#' (the Mann-Whitney statistic; ties count one half).
#'
#' @param x Scores.
#' @param y 1 for correct, 0 for incorrect.
#' @return A number from 0 to 1, or `NA` when one outcome is missing.
#' @keywords internal
#' @noRd
pam_calib_auc <- function(x, y) {
  nc <- sum(y == 1); ni <- sum(y == 0)
  if (nc == 0L || ni == 0L) return(NA_real_)
  (sum(rank(x)[y == 1]) - nc * (nc + 1) / 2) / (nc * ni)
}

#' Fit the calibration models, one per species and one pooled (internal)
#'
#' Pure function (no file access), so it can be tested directly.
#'
#' @param val Reviewed samples from `pam_validation_import()` (needs
#'   `scientific_name`, `confidence`, `verdict`). Verdicts other than "correct"
#'   and "incorrect" (for example "unsure") are ignored.
#' @param score_scale `"logit"` (the default) or `"raw"`.
#' @param min_judged Minimum judged samples for a model.
#' @param min_per_class Minimum samples of each outcome for a model.
#' @param own_max_p Largest p-value of a species' slope for its own model to be
#'   accepted. The pooled model ("ALL") is not subject to it.
#' @return A list with `models` (a data.table with one row per species and a
#'   final "ALL" row: counts, coefficients, `slope_p`, the observed score range
#'   `score_min` and `score_max`, and `status`) and `fits` (the matching list
#'   with coefficient covariance matrices, used to solve for thresholds).
#' @keywords internal
#' @noRd
pam_fit_calibration <- function(val, score_scale = c("logit", "raw"), min_judged = 30,
                                min_per_class = 5, own_max_p = Inf) {
  score_scale <- match.arg(score_scale)
  v <- data.table::as.data.table(val)
  v <- v[tolower(trimws(verdict)) %in% c("correct", "incorrect") & !is.na(confidence)]
  v <- v[, .(scientific_name, x = pam_calib_x(confidence, score_scale),
             y = as.integer(tolower(trimws(verdict)) == "correct"))]
  groups <- c(split(v, v$scientific_name), list(ALL = v))
  fits <- lapply(names(groups), function(g) {
    pam_calib_fit_one(groups[[g]], min_judged = min_judged, min_per_class = min_per_class,
                      max_p = if (g == "ALL") Inf else own_max_p)
  })
  names(fits) <- names(groups)
  list(models = pam_models_table(fits, score_scale), fits = fits, score_scale = score_scale)
}

#' Coefficients and diagnostics of fitted models as a table (internal)
#' @param fits Named list of fits.
#' @param score_scale Scale of the models.
#' @return A data.table, one row per fit.
#' @keywords internal
#' @noRd
pam_models_table <- function(fits, score_scale) {
  data.table::rbindlist(lapply(names(fits), function(sp) {
    f <- fits[[sp]]
    data.table::data.table(
      scientific_name = sp, n_judged = f$n_judged, n_correct = f$n_correct,
      n_incorrect = f$n_incorrect, intercept = f$intercept, slope = f$slope,
      slope_se = f$slope_se, slope_p = f$slope_p, auc = f$auc,
      score_min = if (is.na(f$x_min)) NA_real_ else pam_calib_score(f$x_min, score_scale),
      score_max = if (is.na(f$x_max)) NA_real_ else pam_calib_score(f$x_max, score_scale),
      status = f$status)
  }))[]
}

#' Solve a calibration model for the score with a chosen probability (internal)
#'
#' @param fit One element of `pam_fit_calibration()$fits`.
#' @param target Probability that a detection is correct, strictly between 0 and 1.
#' @param score_scale Scale the model was fitted on.
#' @param conf Confidence level of the interval.
#' @return A list: `threshold` (a score, or `NA` when it cannot be solved),
#'   `ci_low`, `ci_high`, `note` (empty when nothing needs saying) and `extrapolated`
#'   (the solution lies above the highest reviewed score).
#' @details The solution is `x = (logit(target) - b0) / b1`. Its interval uses
#'   the delta method on the two coefficients. When the target is already met at
#'   the lowest reviewed score, that lowest score is returned (the model is not
#'   extrapolated downwards).
#' @keywords internal
#' @noRd
pam_calib_solve <- function(fit, target, score_scale = "logit", conf = 0.95) {
  na <- function(why) list(threshold = NA_real_, ci_low = NA_real_, ci_high = NA_real_,
                           note = why, extrapolated = FALSE)
  if (fit$status != "ok") return(na(sprintf("model status: %s", fit$status)))
  b0 <- fit$intercept; b1 <- fit$slope
  lt <- stats::qlogis(target)
  x_star <- (lt - b0) / b1
  grad <- c(-1 / b1, -(lt - b0) / b1^2)
  se <- sqrt(max(0, as.numeric(t(grad) %*% fit$vcov %*% grad)))
  z <- stats::qnorm(1 - (1 - conf) / 2)
  lo <- pam_calib_score(x_star - z * se, score_scale)
  hi <- pam_calib_score(x_star + z * se, score_scale)
  thr <- pam_calib_score(x_star, score_scale)
  if (!is.finite(thr) || thr >= 0.999) {
    return(na("the target probability is not reached at any realistic score"))
  }
  note <- ""
  if (x_star < fit$x_min) {
    thr <- pam_calib_score(fit$x_min, score_scale)
    note <- "target already met at the lowest reviewed score"
  }
  list(threshold = thr, ci_low = lo, ci_high = hi, note = note,
       extrapolated = x_star > fit$x_max)
}

#' Calibrate detector scores with logistic regression (Stage 5c)
#'
#' Relates the reviewed verdicts of Stage 5 (correct or incorrect) to the
#' detector's score with a logistic regression, one model per species, and
#' solves each model for the score at which a detection has the probability
#' `target` of being correct. This is the calibration approach described by
#' Wood and Kahl (2024) and Navine et al. (2024).
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run (sub-folder of paths$detections).
#' @param target Probability that a kept detection is correct, strictly between
#'   0 and 1. Defaults to `calibration$target_precision` in the config (0.9).
#' @param score_scale `"logit"` (default) fits the model on the log-odds of the
#'   score; `"raw"` uses the score itself. Defaults to `calibration$score_scale`.
#' @param min_judged Minimum judged samples (correct or incorrect) a species
#'   needs for its own model. Defaults to `calibration$min_judged` (30).
#' @param min_per_class Minimum number of correct and of incorrect samples a
#'   species needs. Defaults to `calibration$min_per_class` (5).
#' @param own_max_p Largest p-value of the slope for which a species' own model is
#'   accepted (default 0.05, or `calibration$own_max_p`). A model whose slope is
#'   not clearly different from zero cannot tell good detections from bad ones, so
#'   its status is "weak_slope" and the species falls back like any other without a
#'   model. Use `Inf` to accept any positive slope.
#' @param engine `"per_species"` (the default) fits a separate model for each
#'   species. `"hierarchical"` fits one model shared by all species, in which
#'   each species may deviate from the average; see the section on it below.
#'   Defaults to `calibration$engine`. Needs the lme4 package; without it, or
#'   when no shared model can be fitted, the log says so and the per-species
#'   models are used.
#' @param conf Confidence level of the threshold interval.
#' @param pooled_fallback If `TRUE`, a species without a usable model of its own
#'   gets the threshold of the pooled model fitted on all species, provided
#'   that model's slope is significant (see `pooled_max_p`). If `FALSE`
#'   (default) it gets `processing$min_confidence`.
#' @param pooled_max_p Largest p-value of the pooled model's slope for which it
#'   may be used as a fallback (default 0.05).
#' @param write If `TRUE`, save `calibration_models.csv` and
#'   `calibration_thresholds.csv` in `<detections>/<run_id>/validation/`.
#'   Nothing is written by default.
#' @param plots If `TRUE`, also save one calibration plot per species with a
#'   fitted model, and one for the pooled model, as PNG files in
#'   `<detections>/<run_id>/validation/calibration_plots/`. Defaults to `write`.
#' @return A list:
#'   * `thresholds`: one row per species with `scientific_name`, `threshold`,
#'     `ci_low`, `ci_high`, `method` ("logistic", "shared", "pooled" or "default"),
#'     `p_at_threshold` (fitted probability of being correct at the threshold),
#'     `precision_est` (expected share of the kept events that are correct),
#'     `n_events_kept`, `n_judged`, the reviewed counts `n_correct` and
#'     `n_incorrect`, `model_status` (the status of the species' own model: "ok",
#'     "too_few", "one_outcome", "no_score_range", "separation", "no_convergence",
#'     "no_slope", "weak_slope", or "none" when the species was not reviewed),
#'     `auc` (area under the ROC curve of the own model: how well the score
#'     separates correct from incorrect detections, 0.5 = not at all) and `reason`.
#'   * `models`: the fitted coefficients and diagnostics (including `auc`) per
#'     species and for the pooled model ("ALL").
#'   * `curve`: the fitted probability over the reviewed score range, with an
#'     interval, for plotting.
#'   * `data`: the judged samples used.
#'   * `target`, `score_scale`, and `engine`, the engine that was used.
#'   * With the hierarchical engine also `selection` (the cross-validation
#'     scores of the candidate models and which was `chosen`), `quality` (how
#'     well the chosen model predicts clips it has not seen, per `species`,
#'     `month` and `site`), and `sites` and `site_effects`, which
#'     [pam_calibrated_probability()] uses.
#' @section Shared calibration (engine "hierarchical"):
#' With a model per species, a species with fewer than `min_judged` judged clips
#' gets no calibration. A shared (hierarchical) model learns how score and
#' correctness relate in general and how much species differ, so a species
#' with few clips gets a curve that leans on the others, and one with many
#' clips keeps close to its own data. Species with fewer than
#' `calibration$min_judged_shared` (5) judged clips still get the default threshold.
#'
#' Up to four models are compared (`calibration$models`): `m0`, one curve for
#' all species; `m1`, species differ in level; `m2`, species also differ in
#' slope; `m3`, species also differ between sites (`site_id`, as in the occupancy
#' histories; in a simpler form when the clips do not support all of it, as
#' the `formula` column of `selection` shows). The choice is made by cross-validation with `calibration$k_folds`
#' folds; clips of one recording (or night, see `calibration$fold_group`) stay in
#' one fold, because they resemble each other. `calibration$select` is
#' `"one_se_logloss"`, the simplest model within one standard error of the best
#' log-loss, or `"best_auc"`. Models that do not converge or are singular are
#' not chosen.
#'
#' With `m3` the threshold of a species is for an average site, and
#' [pam_calibrated_probability()] uses the site of each detection.
#'
#' The intervals are approximate. Look at `quality` before you use the
#' probabilities: `fits = FALSE` for a month or site means that the model is
#' off there. A few dozen reviewed clips give wide intervals with any engine.
#' @details
#' ## What the threshold means
#' The threshold is the score at which a single detection has probability
#' `target` of being correct. `precision_est` is a different number: the
#' expected precision of **all** events at or above the threshold, estimated
#' as the average fitted probability over the events in the pool. It is
#' usually higher than `target`, because events above the threshold score
#' higher still. Both are reported.
#'
#' ## What the review sample needs
#' The model is fitted to the reviewed samples only, so they must cover the
#' range of scores you intend to use. Stratified samples (the Stage 5 default)
#' are fine, because choosing samples by score does not bias a regression of
#' the outcome on the score. Scores below `birdnet$min_confidence` are not in
#' the pool and the model is never extrapolated below the lowest reviewed
#' score. "Unsure" verdicts are ignored.
#'
#' ## When a species gets no model
#' A species needs `min_judged` judged samples, at least `min_per_class` of each
#' outcome, a spread of scores, and a positive slope. A fit in which the
#' outcome is perfectly predicted by the score (complete separation) is
#' rejected, because its coefficients are meaningless. Such species get the
#' default threshold, or, if you set `pooled_fallback = TRUE`, the threshold of
#' the pooled model; `reason` says why. The pooled model assumes all species
#' share one curve, which is often untrue, so it is off by default, it is used
#' only when its slope is significant, and its thresholds are a rough guide.
#' When a species' own reviewed samples were all correct or all incorrect
#' (at least 5), `reason` says so, because no shared curve describes that
#' species.
#'
#' @references
#' Wood, C. M. and Kahl, S. (2024). Guidelines for appropriate use of BirdNET
#' scores and other detector outputs. *Journal of Ornithology* 165: 777-782.
#' \doi{10.1007/s10336-024-02144-5}
#'
#' Navine, A. K., Denton, T., Weldy, M. J. and Hart, P. J. (2024). All
#' thresholds barred: direct estimation of call density in bioacoustic data.
#' *Frontiers in Bird Science* 3: 1380636. \doi{10.3389/fbirs.2024.1380636}
#'
#' Bates, D., Maechler, M., Bolker, B. and Walker, S. (2015). Fitting linear
#' mixed-effects models using lme4. *Journal of Statistical Software* 67(1),
#' 1-48. \doi{10.18637/jss.v067.i01}
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' # normally the review app writes this file; here the verdicts are made up
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
#'                       true_species = NA_character_, note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#' # a real project needs many more reviewed samples per species
#' cal <- suppressMessages(pam_calibrate(ex$cfg, min_judged = 3, min_per_class = 1))
#' as.data.frame(cal$thresholds)[, c("scientific_name", "threshold", "method")]
#' @seealso [pam_plot_calibration()], [pam_species_thresholds()]
#' @export
pam_calibrate <- function(cfg, run_id = cfg$birdnet$run_id,
                          target = pam_or(cfg$calibration$target_precision, 0.9),
                          score_scale = pam_or(cfg$calibration$score_scale, "logit"),
                          min_judged = pam_or(cfg$calibration$min_judged, 30),
                          min_per_class = pam_or(cfg$calibration$min_per_class, 5),
                          own_max_p = pam_or(cfg$calibration$own_max_p, 0.05),
                          engine = pam_or(cfg$calibration$engine, "per_species"),
                          conf = 0.95, pooled_fallback = FALSE, pooled_max_p = 0.05,
                          write = FALSE, plots = write) {
  stage <- "05c_calibration"; log_dir <- cfg$paths$logs
  if (!is.numeric(target) || length(target) != 1L || is.na(target) || target <= 0 || target >= 1) {
    rlang::abort("`target` must be a single number strictly between 0 and 1.")
  }
  score_scale <- match.arg(score_scale, c("logit", "raw"))
  if (!is.numeric(own_max_p) || length(own_max_p) != 1L || is.na(own_max_p) || own_max_p <= 0) {
    rlang::abort("`own_max_p` must be a single positive number (use Inf to accept any slope).")
  }
  engine <- match.arg(engine, c("per_species", "hierarchical"))
  val <- pam_validation_import(cfg, run_id)
  pool <- pam_validation_pool(cfg, run_id)
  default <- pam_or(cfg$processing$min_confidence, 0.5)

  fit <- pam_fit_calibration(val, score_scale, min_judged, min_per_class, own_max_p)
  models <- fit$models
  shared <- NULL
  if (engine == "hierarchical") {
    cc <- cfg$calibration
    shared <- pam_calibrate_shared(cfg, val, score_scale, list(
      models = pam_or(unlist(cc$models), c("m0", "m1", "m2", "m3")),
      select = pam_or(cc$select, "one_se_logloss"), k_folds = pam_or(cc$k_folds, 5L),
      fold_group = pam_or(cc$fold_group, "recording"), min_judged_shared = pam_or(cc$min_judged_shared, 5L)))
    if (!is.null(shared$why)) {
      pam_log("WARN", sprintf("shared calibration not used: %s. Per-species models are used instead", shared$why),
              stage, log_dir)
      engine <- "per_species"; shared <- NULL
    } else {
      # the shared curves take the place of the species' own models
      for (sp in names(shared$fits)) fit$fits[[sp]] <- shared$fits[[sp]]
      for (sp in setdiff(names(fit$fits), c(names(shared$fits), "ALL"))) fit$fits[[sp]]$status <- "too_few"
      models <- pam_models_table(fit$fits, score_scale)
      pam_log("INFO", sprintf("shared model %s chosen for %d species", shared$model, length(shared$fits)), stage, log_dir)
    }
  }
  pooled_fit <- fit$fits[["ALL"]]
  pooled_sol <- pam_calib_solve(pooled_fit, target, score_scale, conf)
  # the pooled model is only trusted when score and outcome are clearly related
  pooled_why <- if (is.na(pooled_sol$threshold)) {
    sprintf("pooled model not usable: %s", pooled_sol$note)
  } else if (!is.finite(pooled_fit$slope_p) || pooled_fit$slope_p >= pooled_max_p) {
    sprintf("pooled model not trusted: its slope is not significant (p = %.2f)", pooled_fit$slope_p)
  } else ""

  species <- sort(unique(c(pool$scientific_name, val$scientific_name)))
  rows <- lapply(species, function(sp) {
    own <- fit$fits[[sp]]
    nj <- if (is.null(own)) 0L else as.integer(own$n_judged)
    sol <- if (is.null(own)) pam_calib_solve(list(status = "too_few"), target) else
      pam_calib_solve(own, target, score_scale, conf)
    used <- own; method <- if (is.null(shared)) "logistic" else "shared"; reason <- sol$note
    if (is.na(sol$threshold)) {
      why <- sol$note
      if (isTRUE(pooled_fallback) && !nzchar(pooled_why)) {
        sol <- pooled_sol; used <- pooled_fit; method <- "pooled"
        reason <- sprintf("own model not usable (%s); threshold from the pooled model", why)
      } else {
        sol <- list(threshold = default, ci_low = NA_real_, ci_high = NA_real_,
                    note = "", extrapolated = FALSE)
        used <- NULL; method <- "default"
        reason <- sprintf("%s; default threshold used", why)
        if (isTRUE(pooled_fallback) && nzchar(pooled_why)) {
          reason <- sprintf("%s (%s)", reason, pooled_why)
        }
      }
      # the species' own reviews point one way: say so, because no shared curve fits that
      if (!is.null(own) && own$n_judged >= 5L) {
        if (own$n_incorrect == 0L) {
          reason <- sprintf("%s; all %d reviewed samples were correct, so this threshold may discard good detections",
                            reason, own$n_judged)
        } else if (own$n_correct == 0L) {
          reason <- sprintf("%s; all %d reviewed samples were incorrect, so this species may need a much higher threshold or exclusion",
                            reason, own$n_judged)
        }
      }
    }
    if (isTRUE(sol$extrapolated)) {
      reason <- trimws(paste(reason, "threshold lies above the highest reviewed score"))
    }
    ev <- pool[scientific_name == sp & confidence >= sol$threshold]
    p_at <- NA_real_; prec <- NA_real_
    if (!is.null(used) && used$status == "ok") {
      eta <- function(s) used$intercept + used$slope * pam_calib_x(s, score_scale)
      p_at <- stats::plogis(eta(sol$threshold))
      shift <- if (method == "shared") pam_site_shift(shared, ev) else 0
      if (nrow(ev)) prec <- mean(stats::plogis(eta(ev$confidence) + shift))
    }
    data.table::data.table(
      scientific_name = sp, threshold = sol$threshold, ci_low = sol$ci_low,
      ci_high = sol$ci_high, method = method, p_at_threshold = p_at,
      precision_est = prec, n_events_kept = nrow(ev), n_judged = nj,
      n_correct = if (is.null(own)) 0L else as.integer(own$n_correct),
      n_incorrect = if (is.null(own)) 0L else as.integer(own$n_incorrect),
      model_status = if (is.null(own)) "none" else own$status,
      auc = if (is.null(own)) NA_real_ else own$auc, reason = reason)
  })
  thresholds <- data.table::rbindlist(rows)
  data.table::setorder(thresholds, scientific_name)

  z <- stats::qnorm(1 - (1 - conf) / 2)
  curve <- data.table::rbindlist(lapply(names(fit$fits), function(sp) {
    f <- fit$fits[[sp]]
    if (f$status != "ok") return(NULL)
    xs <- seq(f$x_min, f$x_max, length.out = 100L)
    eta <- f$intercept + f$slope * xs
    se <- sqrt(pmax(0, f$vcov[1, 1] + 2 * xs * f$vcov[1, 2] + xs^2 * f$vcov[2, 2]))
    data.table::data.table(scientific_name = sp, score = pam_calib_score(xs, score_scale),
                           p = stats::plogis(eta), lower = stats::plogis(eta - z * se),
                           upper = stats::plogis(eta + z * se))
  }))
  judged <- data.table::as.data.table(val)[
    tolower(trimws(verdict)) %in% c("correct", "incorrect"),
    .(scientific_name, score = confidence, correct = as.integer(tolower(trimws(verdict)) == "correct"))]

  pam_log("INFO", sprintf("%d species: %d %s, %d pooled, %d default threshold (target %.2f)",
                          nrow(thresholds), sum(thresholds$method %in% c("logistic", "shared")),
                          if (is.null(shared)) "own model" else "shared model",
                          sum(thresholds$method == "pooled"), sum(thresholds$method == "default"),
                          target), stage, log_dir)
  if (isTRUE(write)) {
    out_dir <- file.path(cfg$paths$detections, run_id, "validation")
    dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
    pam_write_csv_atomic(models, file.path(out_dir, "calibration_models.csv"))
    pam_write_csv_atomic(thresholds, file.path(out_dir, "calibration_thresholds.csv"))
    q <- shared$quality
    extra <- list(calibration_selection.csv = shared$selection, calibration_quality_species.csv = q$species,
                  calibration_quality_month.csv = q$month, calibration_quality_site.csv = q$site)
    for (f in names(extra)) {
      # tables of an earlier shared calibration must not be read as this one's
      if (is.null(extra[[f]])) unlink(file.path(out_dir, f)) else pam_write_csv_atomic(extra[[f]], file.path(out_dir, f))
    }
    pam_log("INFO", sprintf("Calibration tables written to %s", out_dir), stage, log_dir)
  }
  cal <- list(thresholds = thresholds[], models = models, curve = curve[], data = judged[],
              target = target, score_scale = score_scale, engine = engine)
  if (!is.null(shared)) {
    cal[c("selection", "quality", "sites")] <- shared[c("selection", "quality", "sites")]
    cal$site_effects <- shared$site_effects
  }
  if (isTRUE(write) && isTRUE(plots) && nrow(cal$curve)) {
    plot_dir <- file.path(cfg$paths$detections, run_id, "validation", "calibration_plots")
    dir.create(plot_dir, recursive = TRUE, showWarnings = FALSE)
    fitted_sp <- unique(cal$curve$scientific_name)
    for (sp in fitted_sp) {
      file <- file.path(plot_dir, paste0(gsub("[^A-Za-z0-9]+", "_", sp), ".png"))
      ggplot2::ggsave(file, pam_plot_calibration(cal, species = sp), width = 5, height = 4,
                      dpi = 100)
    }
    pam_log("INFO", sprintf("%d calibration plots written to %s", length(fitted_sp), plot_dir),
            stage, log_dir)
  }
  cal
}

#' Calibrated probability that each detection is correct
#'
#' Applies the fitted calibration to detections, using for each species the
#' model that [pam_calibrate()] used for its threshold: the species' own model,
#' or the pooled model when the species fell back to it. Species that got only
#' the default threshold have no model, so their probability is `NA`; so are
#' scores below the lowest reviewed score of the model (the curve is not
#' extrapolated downwards).
#'
#' @param cal The list returned by [pam_calibrate()].
#' @param detections A data frame with `scientific_name` and `confidence` (for
#'   example a table from [pam_validation_draw()]). When the shared model has
#'   site effects, the site comes from a `site_id` or `rel` column; without
#'   either, an average site is assumed.
#' @return `detections` as a data.table with two added columns: `p_correct` (the
#'   fitted probability, `NA` where there is no model) and `p_model`
#'   ("logistic", "shared", "pooled" or "none").
#' @details The probability is the model's estimate for a single detection with
#'   that score, so it is a calibrated score, not a guarantee. It is only as good
#'   as the review sample behind the model (see `auc` and `n_judged` in
#'   `cal$thresholds`).
#' @examples
#' ex <- pam_example_project()
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
#'                       true_species = NA_character_, note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#' cal <- suppressMessages(pam_calibrate(ex$cfg, min_judged = 3, min_per_class = 1,
#'                                       own_max_p = Inf))
#' p <- pam_calibrated_probability(cal, new)
#' head(as.data.frame(p)[, c("scientific_name", "confidence", "p_correct")], 3)
#' @seealso [pam_calibrate()]
#' @export
pam_calibrated_probability <- function(cal, detections) {
  if (!is.list(cal) || !all(c("thresholds", "models", "score_scale") %in% names(cal))) {
    rlang::abort("`cal` must be the list returned by pam_calibrate().")
  }
  if (!is.data.frame(detections) || !all(c("scientific_name", "confidence") %in% names(detections))) {
    rlang::abort("`detections` must be a data frame with `scientific_name` and `confidence`.")
  }
  out <- data.table::copy(data.table::as.data.table(detections))
  method <- cal$thresholds$method[match(out$scientific_name, cal$thresholds$scientific_name)]
  method[is.na(method)] <- "default"
  key <- ifelse(method == "pooled", "ALL",
                ifelse(method %in% c("logistic", "shared"), out$scientific_name, NA_character_))
  m <- cal$models[match(key, cal$models$scientific_name)]
  eta <- m$intercept + m$slope * pam_calib_x(out$confidence, cal$score_scale)
  eta <- eta + ifelse(method == "shared", pam_site_shift(cal, out), 0)
  p <- stats::plogis(eta)
  p[is.na(key) | !(m$status %in% "ok") | out$confidence < m$score_min] <- NA_real_
  out[, p_correct := p]
  out[, p_model := ifelse(is.na(p), "none", method)]
  out[]
}

#' Plot the calibration curves
#'
#' Shows, for each species, the reviewed detections (correct = 1, incorrect = 0)
#' against the detector's score, the fitted probability of being correct with its
#' interval, the target probability, and the chosen threshold.
#'
#' @param cal The list returned by [pam_calibrate()].
#' @param species Optional species (scientific names, or "ALL" for the pooled
#'   model). Defaults to every species with a fitted model, up to 12.
#' @return A ggplot object.
#' @examples
#' ex <- pam_example_project()
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
#'                       true_species = NA_character_, note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#' cal <- suppressMessages(pam_calibrate(ex$cfg, min_judged = 3, min_per_class = 1))
#' if (nrow(cal$curve)) pam_plot_calibration(cal, species = "ALL")
#' @seealso [pam_calibrate()]
#' @export
pam_plot_calibration <- function(cal, species = NULL) {
  if (!is.list(cal) || !all(c("curve", "data", "thresholds", "target") %in% names(cal))) {
    rlang::abort("`cal` must be the list returned by pam_calibrate().")
  }
  have <- unique(cal$curve$scientific_name)
  if (is.null(species)) {
    species <- utils::head(setdiff(have, "ALL"), 12L)
    if (!length(species)) species <- have
  }
  species <- intersect(species, have)
  if (!length(species)) {
    rlang::abort("None of the requested species has a fitted calibration model.")
  }
  curve <- cal$curve[scientific_name %in% species]
  pts <- if ("ALL" %in% species) {
    data.table::rbindlist(list(cal$data[scientific_name %in% species],
                               data.table::copy(cal$data)[, scientific_name := "ALL"]))
  } else cal$data[scientific_name %in% species]
  thr <- cal$thresholds[scientific_name %in% setdiff(species, "ALL") & !is.na(threshold),
                        .(scientific_name, threshold_line = threshold)]
  ggplot2::ggplot() +
    ggplot2::geom_ribbon(data = curve, ggplot2::aes(x = score, ymin = lower, ymax = upper),
                         fill = "#6c9bd2", alpha = 0.25) +
    ggplot2::geom_line(data = curve, ggplot2::aes(x = score, y = p), colour = "#3a6ea5") +
    ggplot2::geom_point(data = pts, ggplot2::aes(x = score, y = correct), alpha = 0.4,
                        position = ggplot2::position_jitter(height = 0.03, width = 0)) +
    ggplot2::geom_hline(yintercept = cal$target, linetype = "dashed", colour = "grey40") +
    ggplot2::geom_vline(data = thr, ggplot2::aes(xintercept = threshold_line),
                        linetype = "dotted", colour = "#c0392b") +
    ggplot2::facet_wrap(~ scientific_name) +
    ggplot2::scale_y_continuous(limits = c(-0.05, 1.05), breaks = seq(0, 1, 0.25)) +
    ggplot2::labs(x = "Detector score", y = "Probability the detection is correct") +
    ggplot2::theme_minimal()
}
