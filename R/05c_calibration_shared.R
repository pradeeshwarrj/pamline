# Stage 5c, engine "hierarchical": one calibration model shared by all species.
# Species with few reviewed clips borrow strength from the others (partial
# pooling), and the model is chosen by cross-validation. The result is written
# in the same form as the per-species models, so thresholds, curves and
# probabilities are computed by the same code.

#' Candidate models, from simple to flexible (internal)
#' @keywords internal
#' @noRd
pam_shared_formulas <- function() {
  list(m0 = y ~ x,
       m1 = y ~ x + (1 | scientific_name),
       m2 = y ~ x + (1 + x | scientific_name),
       m3 = y ~ x + (1 + x | scientific_name) + (1 | site_species),
       # simpler forms of m3, for when the data show no difference in slope, or
       # no difference between species beyond that between their sites
       m3_level = y ~ x + (1 | scientific_name) + (1 | site_species),
       m3_site = y ~ x + (1 | site_species))
}

#' Fit one candidate (internal)
#' @param name "m0" to "m3".
#' @param d Judged clips: `y`, `x` (centred), `scientific_name`, `site_species`.
#' @return A list: `fit` (NULL when it failed) and `status` ("ok", "singular",
#'   "no_convergence" or "failed").
#' @keywords internal
#' @noRd
pam_shared_fit <- function(name, d) {
  f <- pam_shared_formulas()[[name]]
  notes <- new.env(parent = emptyenv()); notes$bad <- FALSE
  fit <- withCallingHandlers(
    tryCatch(
      if (name == "m0") stats::glm(f, data = d, family = stats::binomial()) else
        lme4::glmer(f, data = d, family = stats::binomial(),
                    control = lme4::glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5),
                                                 check.conv.singular = "ignore")),
      error = function(e) NULL),
    warning = function(w) {
      if (grepl("converge|unidentifiable", conditionMessage(w))) notes$bad <- TRUE
      invokeRestart("muffleWarning")
    }, message = function(m) invokeRestart("muffleMessage"))
  status <- if (is.null(fit)) "failed" else if (notes$bad) "no_convergence" else
    if (name != "m0" && lme4::isSingular(fit)) "singular" else "ok"
  list(fit = fit, status = status)
}

#' Predicted probabilities of a candidate (internal)
#' @param fit Fitted model.
#' @param d New data. Unknown species and sites get the average.
#' @return Numeric vector.
#' @keywords internal
#' @noRd
pam_shared_predict <- function(fit, d) {
  if (inherits(fit, "glm")) return(unname(stats::predict(fit, d, type = "response")))
  unname(stats::predict(fit, d, type = "response", allow.new.levels = TRUE))
}

#' Put whole groups into folds (internal)
#'
#' Large groups first, each into the fold with the fewest clips so far.
#' @param group Group of each clip.
#' @param k Number of folds.
#' @param seed Random seed.
#' @return Integer fold of each clip.
#' @keywords internal
#' @noRd
pam_group_folds <- function(group, k, seed = 1L) {
  size <- table(group)
  if (length(size) < k) {
    rlang::abort(sprintf(
      "Cross-validation with %d folds needs clips from at least %d different groups, but there are %d. Use fewer folds (calibration: k_folds), or fold_group: \"clip\".",
      k, k, length(size)))
  }
  size <- withr::with_seed(seed, size[sample.int(length(size))])
  size <- size[order(-size)]
  load <- integer(k); fold <- stats::setNames(integer(length(size)), names(size))
  for (g in names(size)) {
    i <- which.min(load); fold[g] <- i; load[i] <- load[i] + size[[g]]
  }
  unname(fold[as.character(group)])
}

#' Scores of predicted probabilities (internal)
#' @param y 1 for correct, 0 for incorrect.
#' @param p Predicted probabilities.
#' @return A one-row data.table: `log_loss`, `brier`, `auc`, `calib_intercept`
#'   (0 is ideal) and `calib_slope` (1 is ideal; below 1 the predictions are too
#'   extreme).
#' @keywords internal
#' @noRd
pam_calib_scores <- function(y, p) {
  q <- pmin(pmax(p, 1e-6), 1 - 1e-6); lp <- stats::qlogis(q)
  one <- function(f, i) tryCatch(suppressWarnings(unname(stats::coef(f())[i])), error = function(e) NA_real_)
  both <- length(unique(y)) == 2L && length(unique(lp)) > 1L
  data.table::data.table(
    log_loss = -mean(y * log(q) + (1 - y) * log(1 - q)), brier = mean((y - p)^2), auc = pam_calib_auc(p, y),
    calib_intercept = if (both) one(function() stats::glm(y ~ 1, offset = lp, family = stats::binomial()), 1L) else NA_real_,
    calib_slope = if (both) one(function() stats::glm(y ~ lp, family = stats::binomial()), 2L) else NA_real_)
}

#' Judged clips with everything the shared models need (internal)
#' @param cfg A `pam_config` object.
#' @param val Reviewed samples.
#' @param score_scale "logit" or "raw".
#' @param fold_group "clip", "recording" or "night".
#' @param sites Table from `pam_site_lookup()`, or NULL.
#' @return A data.table.
#' @keywords internal
#' @noRd
pam_shared_data <- function(val, score_scale, fold_group, sites = NULL) {
  d <- data.table::copy(data.table::as.data.table(val))
  d <- d[tolower(trimws(verdict)) %in% c("correct", "incorrect") & !is.na(confidence)]
  has <- function(cn) cn %in% names(d)
  d[, `:=`(y = as.integer(tolower(trimws(verdict)) == "correct"), x_raw = pam_calib_x(confidence, score_scale))]
  when <- if (has("detection_datetime")) {
    as.POSIXct(substr(as.character(d$detection_datetime), 1L, 19L), format = "%Y-%m-%d %H:%M:%S", tz = "UTC")
  } else rep(as.POSIXct(NA), nrow(d))
  d[, month := format(when, "%Y-%m")]
  if ("site_id" %in% names(d)) d[, site_id := NULL]
  if (!is.null(sites) && has("rel")) d[sites, site_id := i.site_id, on = "rel"] else d[, site_id := NA_character_]
  rec <- if (has("rel")) as.character(d$rel) else as.character(seq_len(nrow(d)))
  # a night runs from noon to noon at one recorder, so an owl's night is not cut in two
  where <- ifelse(is.na(d$site_id), dirname(rec), d$site_id)
  d[, group := switch(fold_group, clip = as.character(seq_len(.N)), recording = rec,
                      night = ifelse(is.na(when), rec, paste(where, as.Date(when - 12 * 3600))))]
  d[, .(scientific_name, confidence, y, x_raw, month, site_id, group,
        site_species = paste(ifelse(is.na(site_id), "", site_id), scientific_name, sep = "|"))]
}

#' Site of each recording, named as in the occupancy histories (internal)
#' @param cfg A `pam_config` object.
#' @return A data.table `rel`, `site_id`, or NULL without a usable master table.
#' @keywords internal
#' @noRd
pam_site_lookup <- function(cfg) {
  path <- file.path(cfg$paths$metadata, "audio_master.csv")
  if (!length(path) || !file.exists(path)) return(NULL)
  m <- data.table::fread(path)
  if (!all(c("file_path", "grid") %in% names(m))) return(NULL)
  if (all(c("qc_pass", "in_deployment") %in% names(m))) m <- m[qc_pass %in% TRUE & in_deployment %in% TRUE]
  if (!nrow(m)) return(NULL)
  pam_site_id(m)
  m[, rel := as.character(fs::path_rel(file_path, start = cfg$paths$audio_standardized))]
  unique(m[, .(rel, site_id = as.character(site_id))], by = "rel")
}

#' Choose and fit the shared model (internal)
#'
#' @param d Table from `pam_shared_data()`.
#' @param models Candidates, some of "m0" to "m3".
#' @param select "one_se_logloss" or "best_auc".
#' @param k Number of folds.
#' @param seed Random seed of the folds.
#' @return A list: `model` (name), `fit`, `centre` (subtracted from the score
#'   scale), `selection` (one row per candidate) and `held_out` (`y`, `p` from
#'   the folds, for the chosen model). `model` is NULL when none could be used.
#' @keywords internal
#' @noRd
pam_shared_select <- function(d, models, select, k, seed = 1L) {
  centre <- mean(d$x_raw)
  d <- data.table::copy(d)[, x := x_raw - centre]
  n_sites <- data.table::uniqueN(d$site_id[!is.na(d$site_id)])
  fold <- pam_group_folds(d$group, k, seed)
  tried <- lapply(stats::setNames(nm = models), function(m) {
    row <- data.table::data.table(model = m, formula = paste(deparse(pam_shared_formulas()[[m]]), collapse = " "))
    if (m == "m3" && n_sites < 2L) {
      return(list(row = row[, status := "needs two or more sites"], fit = NULL, p = NULL))
    }
    if (m != "m0" && data.table::uniqueN(d$scientific_name) < 2L) {
      return(list(row = row[, status := "needs two or more species"], fit = NULL, p = NULL))
    }
    use <- m
    full <- pam_shared_fit(m, d)
    if (m == "m3") for (simpler in c("m3_level", "m3_site")) {
      if (identical(full$status, "ok")) break
      use <- simpler
      full <- pam_shared_fit(use, d)
    }
    row[, formula := paste(deparse(pam_shared_formulas()[[use]]), collapse = " ")]
    row[, status := full$status]
    if (is.null(full$fit)) return(list(row = row, fit = NULL, p = NULL))
    p <- rep(NA_real_, nrow(d))
    for (i in seq_len(k)) {
      part <- pam_shared_fit(use, d[fold != i])$fit
      if (is.null(part)) break
      p[fold == i] <- pam_shared_predict(part, d[fold == i])
    }
    if (anyNA(p)) return(list(row = row[, status := "failed in cross-validation"], fit = NULL, p = NULL))
    q <- pmin(pmax(p, 1e-6), 1 - 1e-6)
    per_fold <- vapply(split(-(d$y * log(q) + (1 - d$y) * log(1 - q)), fold), mean, numeric(1))
    row <- cbind(row, pam_calib_scores(d$y, p))
    row[, log_loss_se := stats::sd(per_fold) / sqrt(k)]
    list(row = row, fit = full$fit, p = p)
  })
  sel <- data.table::rbindlist(lapply(tried, `[[`, "row"), fill = TRUE)
  for (cn in c("log_loss", "log_loss_se", "auc")) if (!cn %in% names(sel)) sel[, (cn) := NA_real_]
  usable <- sel[status == "ok" & !is.na(log_loss)]
  pick <- NULL
  if (nrow(usable)) {
    pick <- if (select == "best_auc") usable$model[which.max(usable$auc)] else {
      best <- usable[which.min(log_loss)]
      usable[log_loss <= best$log_loss + best$log_loss_se][order(model)]$model[1L]   # m0 is the simplest
    }
  }
  sel[, chosen := model %in% pick]
  if (is.null(pick)) return(list(model = NULL, selection = sel[]))
  list(model = pick, fit = tried[[pick]]$fit, centre = centre, selection = sel[],
       held_out = data.table::data.table(d[, .(scientific_name, month, site_id, y)], p = tried[[pick]]$p))
}

#' Species curves of the shared model, in the form of the own models (internal)
#'
#' The covariance adds the uncertainty of the shared part and of the species'
#' own deviation as if they were independent, so the intervals are approximate.
#' @param s Result of `pam_shared_select()`.
#' @param species Species to describe.
#' @param d Judged clips.
#' @return A named list like `pam_fit_calibration()$fits`.
#' @keywords internal
#' @noRd
pam_shared_fits <- function(s, species, d) {
  glm0 <- inherits(s$fit, "glm")
  beta <- if (glm0) stats::coef(s$fit) else lme4::fixef(s$fit)
  v0 <- as.matrix(stats::vcov(s$fit))
  re <- if (glm0) NULL else lme4::ranef(s$fit, condVar = TRUE)$scientific_name
  shift <- rbind(c(1, -s$centre), c(0, 1))              # from the centred to the plain score scale
  lapply(stats::setNames(nm = species), function(sp) {
    b <- unname(beta); v <- unname(v0)
    i <- match(sp, rownames(re))
    if (!is.null(re) && !is.na(i)) {
      u <- as.numeric(re[i, ]); cv <- attr(re, "postVar")[, , i, drop = FALSE]
      cv <- matrix(cv, length(u))
      b[seq_along(u)] <- b[seq_along(u)] + u
      v[seq_along(u), seq_along(u)] <- v[seq_along(u), seq_along(u)] + cv
    }
    b <- as.numeric(shift %*% b); v <- shift %*% v %*% t(shift)
    own <- d[scientific_name == sp]
    list(n_judged = nrow(own), n_correct = sum(own$y == 1), n_incorrect = sum(own$y == 0),
         intercept = b[1L], slope = b[2L], slope_se = sqrt(v[2L, 2L]), slope_p = NA_real_,
         auc = pam_calib_auc(own$x_raw, own$y), x_min = min(d$x_raw), x_max = max(d$x_raw),
         vcov = v, status = if (b[2L] > 0) "ok" else "no_slope")
  })
}

#' Predicted against observed share of correct clips, per group (internal)
#' @param h Held-out predictions: the grouping column, `y` and `p`.
#' @param by Column name.
#' @param min_n Groups with fewer clips are not judged.
#' @return A data.table with `n`, `observed`, `ci_low`, `ci_high`, `predicted`
#'   and `fits` (the prediction lies inside the interval; NA for small groups).
#' @keywords internal
#' @noRd
pam_calib_check <- function(h, by, min_n = 10L) {
  g <- h[!is.na(h[[by]]) & nzchar(h[[by]])]
  if (!nrow(g)) return(NULL)
  out <- g[, .(n = .N, observed = mean(y), predicted = mean(p)), by = by]
  ci <- pam_wilson_ci(out$observed * out$n, out$n)
  out[, `:=`(ci_low = ci$low, ci_high = ci$high)]
  out[, fits := data.table::fifelse(n < min_n, NA, predicted >= ci_low & predicted <= ci_high)]
  data.table::setcolorder(out, c(by, "n", "observed", "ci_low", "ci_high", "predicted", "fits"))
  data.table::setorderv(out, by)
  out[]
}

#' Fit the shared calibration for `pam_calibrate()` (internal)
#'
#' @param cfg A `pam_config` object.
#' @param val Reviewed samples.
#' @param score_scale "logit" or "raw".
#' @param opts List with `models`, `select`, `k_folds`, `fold_group` and
#'   `min_judged_shared`.
#' @return A list: `fits` (species curves), `sites`, `site_effects`,
#'   `selection`, `quality` and `model`; or `why`, the reason it cannot be used.
#' @keywords internal
#' @noRd
pam_calibrate_shared <- function(cfg, val, score_scale, opts) {
  if (!requireNamespace("lme4", quietly = TRUE)) {
    return(list(why = "package 'lme4' is not installed; run install.packages(\"lme4\")"))
  }
  sites <- pam_site_lookup(cfg)
  d <- pam_shared_data(val, score_scale, opts$fold_group, sites)
  if (nrow(d) < 30L || min(sum(d$y), sum(1L - d$y)) < 5L || length(unique(d$x_raw)) < 3L) {
    return(list(why = "a shared model needs at least 30 judged clips, with 5 or more correct and 5 or more incorrect"))
  }
  s <- pam_shared_select(d, opts$models, opts$select, opts$k_folds, pam_or(cfg$validation$seed, 1L))
  if (is.null(s$model)) return(list(why = "no shared model could be fitted to these clips", selection = s$selection))
  n <- d[, .N, by = scientific_name]
  species <- n[N >= opts$min_judged_shared, scientific_name]
  effects <- NULL
  if (s$model == "m3") {
    re <- lme4::ranef(s$fit)$site_species
    key <- rownames(re)
    effects <- data.table::data.table(site_id = sub("\\|.*$", "", key), scientific_name = sub("^[^|]*\\|", "", key),
                                      shift = re[[1L]])
  }
  h <- s$held_out
  sp <- h[, c(list(n = .N, share_correct = mean(y), mean_p = mean(p)),
              pam_calib_scores(y, p)[, .(log_loss, brier, auc)]), by = scientific_name]
  # the null model gives every clip the overall share of correct clips
  base <- mean(h$y)
  null <- h[, .(log_loss_null = -mean(y * log(base) + (1 - y) * log(1 - base))), by = scientific_name]
  sp <- merge(sp, null, by = "scientific_name")
  list(model = s$model, fits = pam_shared_fits(s, species, d), sites = sites, site_effects = effects,
       selection = s$selection,
       quality = list(species = sp[], month = pam_calib_check(h, "month"), site = pam_calib_check(h, "site_id")))
}

#' Shift of the linear predictor for a species at its site (internal)
#' @param cal List with `site_effects` and `sites`.
#' @param det Detections with `scientific_name` and `site_id` or `rel`.
#' @return Numeric vector; 0 where the site is unknown.
#' @keywords internal
#' @noRd
pam_site_shift <- function(cal, det) {
  if (is.null(cal$site_effects)) return(rep(0, nrow(det)))
  site <- if ("site_id" %in% names(det)) as.character(det$site_id) else if ("rel" %in% names(det)) {
    cal$sites$site_id[match(det$rel, cal$sites$rel)]
  } else rep(NA_character_, nrow(det))
  s <- cal$site_effects$shift[match(paste(site, det$scientific_name, sep = "|"),
                                    paste(cal$site_effects$site_id, cal$site_effects$scientific_name, sep = "|"))]
  ifelse(is.na(s), 0, s)
}

#' How steady are the thresholds?
#'
#' Refits each species' own calibration model many times on whole recordings
#' drawn with replacement, and reports the spread of the thresholds. Clips from
#' one recording resemble each other, so this interval is more honest than the
#' one from the model alone, which treats every clip as independent.
#'
#' `threshold_safe` is the upper end of the interval. Use it instead of the
#' threshold when wrong detections are costly and losing some good ones is not.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @param n_boot Number of refits.
#' @param conf Confidence level.
#' @param seed Random seed.
#' @param ... Passed to [pam_calibrate()] (for example `target`, `min_judged`).
#' @return A data.table, one row per species with a model of its own:
#'   `threshold`, `boot_low`, `boot_high`, `threshold_safe`, `n_recordings` and
#'   `share_solved`, the share of refits that gave a threshold. Below 0.9 the
#'   threshold is not steady, and the interval is NA below 0.5.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 12))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' # normally the review app writes this file; here the verdicts are made up
#' results <- data.frame(sample_id = new$sample_id,
#'                       verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
#'                       true_species = "", note = "", reviewer = "example",
#'                       reviewed_at = format(Sys.time()))
#' utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
#' # the example is far too small for a real answer
#' suppressMessages(pam_threshold_bootstrap(ex$cfg, n_boot = 20, min_judged = 3, min_per_class = 1,
#'                                          own_max_p = Inf))
#' @seealso [pam_calibrate()]
#' @export
pam_threshold_bootstrap <- function(cfg, run_id = cfg$birdnet$run_id, n_boot = 500L, conf = 0.95,
                                    seed = pam_or(cfg$validation$seed, 1L), ...) {
  cal <- pam_calibrate(cfg, run_id, engine = "per_species", ...)
  d <- pam_shared_data(pam_validation_import(cfg, run_id), cal$score_scale, "recording")
  species <- cal$thresholds[method == "logistic", scientific_name]
  a <- (1 - conf) / 2
  data.table::rbindlist(lapply(species, function(sp) {
    s <- d[scientific_name == sp, .(x = x_raw, y, group)]
    rows <- split(seq_len(nrow(s)), s$group)
    thr <- withr::with_seed(seed, vapply(seq_len(n_boot), function(i) {
      b <- s[unlist(rows[sample.int(length(rows), replace = TRUE)], use.names = FALSE)]
      pam_calib_solve(pam_calib_fit_one(b, 2L, 1L), cal$target, cal$score_scale)$threshold
    }, numeric(1)))
    solved <- mean(!is.na(thr))
    q <- if (solved >= 0.5) stats::quantile(thr, c(a, 1 - a), na.rm = TRUE, names = FALSE) else c(NA_real_, NA_real_)
    data.table::data.table(scientific_name = sp, threshold = cal$thresholds$threshold[cal$thresholds$scientific_name == sp],
                           boot_low = q[1L], boot_high = q[2L], threshold_safe = q[2L],
                           n_recordings = length(rows), share_solved = solved)
  }))
}
