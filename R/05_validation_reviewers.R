# Several reviewers (optional). Switched on by `validation: reviewers`; with one
# reviewer none of this is used and validation_results.csv works as before.
#
# In a team every reviewer has a verdict file of their own, so two people can
# never overwrite each other. pam_validation_import() combines the files.

# ---- files -----------------------------------------------------------------------

#' Reviewer name as part of a file name (internal)
#'
#' Letters and digits stay. When anything else had to be replaced, a short
#' number made from the full name is added, so "A. Rao" and "A Rao" differ.
#' @param x Reviewer names.
#' @return Character vector.
#' @keywords internal
#' @noRd
pam_reviewer_slug <- function(x) {
  vapply(as.character(x), function(nm) {
    s <- gsub("[^A-Za-z0-9-]+", "_", nm)
    if (identical(s, nm) && !identical(tolower(s), "adjudicated")) return(s)
    code <- Reduce(function(a, b) (a * 31 + b) %% 1000003, utf8ToInt(enc2utf8(nm)), 7)
    sprintf("%s_%06d", gsub("^_+|_+$", "", s), as.integer(code))
  }, character(1), USE.NAMES = FALSE)
}

#' Paths of the review files of a run (internal)
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @return A list of paths.
#' @keywords internal
#' @noRd
pam_review_paths <- function(cfg, run_id) {
  dir <- file.path(cfg$paths$detections, run_id, "validation")
  list(dir = dir,
       samples = file.path(dir, "validation_samples.csv"),
       results = file.path(dir, "validation_results.csv"),
       assignments = file.path(dir, "validation_assignments.csv"),
       adjudicated = file.path(dir, "validation_results_adjudicated.csv"),
       packs = file.path(dir, "review_packs"))
}

#' Verdict file of one reviewer (internal)
#' @param p List from `pam_review_paths()`.
#' @param reviewer Reviewer name.
#' @return A path.
#' @keywords internal
#' @noRd
pam_reviewer_file <- function(p, reviewer) {
  file.path(p$dir, sprintf("validation_results_%s.csv", pam_reviewer_slug(reviewer)))
}

#' Read a verdict file (internal)
#' @param path CSV path.
#' @return A data.table, or NULL when the file does not exist.
#' @keywords internal
#' @noRd
pam_read_verdicts <- function(path) {
  if (!file.exists(path)) return(NULL)
  txt <- c("verdict", "true_species", "note", "reviewer", "reviewed_at", "pack_id")
  head <- names(data.table::fread(path, nrows = 0L))
  d <- data.table::fread(path, colClasses = list(character = intersect(txt, head)),
                         encoding = "UTF-8")
  for (cn in setdiff(txt, c("pack_id", head))) d[, (cn) := ""]
  for (cn in intersect(txt, names(d))) {
    x <- d[[cn]]; x[is.na(x)] <- ""
    data.table::set(d, j = cn, value = gsub('""', '"', x, fixed = TRUE))   # fread keeps doubled quotes
  }
  d[, verdict := tolower(trimws(verdict))]
  d[]
}

#' Read the assignments of a run (internal)
#' @param p List from `pam_review_paths()`.
#' @return A data.table, or NULL when the review is not shared.
#' @keywords internal
#' @noRd
pam_read_assignments <- function(p) {
  if (!file.exists(p$assignments)) return(NULL)
  data.table::fread(p$assignments, colClasses = list(character = "reviewer"), encoding = "UTF-8")
}

#' Has any sample of the run a verdict? (internal)
#' @param p List from `pam_review_paths()`.
#' @return TRUE or FALSE.
#' @keywords internal
#' @noRd
pam_has_verdicts <- function(p) {
  file.exists(p$results) || length(list.files(p$dir, pattern = "^validation_results_.*\\.csv$")) > 0L
}

#' Every verdict of a shared review, one row per sample and reviewer (internal)
#'
#' Verdicts in `validation_results.csv`, given before the review was shared,
#' count as verdicts of the reviewer named there.
#' @param p List from `pam_review_paths()`.
#' @param assignments Table from `pam_read_assignments()`.
#' @return A data.table.
#' @keywords internal
#' @noRd
pam_team_verdicts <- function(p, assignments) {
  own <- lapply(unique(assignments$reviewer), function(r) {
    v <- pam_read_verdicts(pam_reviewer_file(p, r))
    if (is.null(v)) return(NULL)
    v[, reviewer := r][]
  })
  before <- pam_read_verdicts(p$results)
  if (!is.null(before)) before <- unique(before, by = "sample_id", fromLast = TRUE)
  keep <- c("sample_id", "verdict", "true_species", "note", "reviewer", "reviewed_at")
  all_v <- data.table::rbindlist(c(list(before), own), use.names = TRUE, fill = TRUE)
  if (!nrow(all_v)) {
    return(data.table::data.table(sample_id = integer(), verdict = character(), true_species = character(),
                                  note = character(), reviewer = character(), reviewed_at = character()))
  }
  unique(all_v[, keep, with = FALSE], by = c("sample_id", "reviewer"), fromLast = TRUE)
}

# ---- assignment ------------------------------------------------------------------

#' Share a validation sample among reviewers
#'
#' Splits the drawn clips evenly among the reviewers, species by species, so
#' that everyone gets a similar mix. A share of the clips (`overlap`) goes to
#' every reviewer; these show how well the reviewers agree (see
#' [pam_reviewer_agreement()]). Reviewers are not told which clips are shared.
#'
#' Sharing a review is optional. Without it, one person reviews everything and
#' nothing changes.
#'
#' Clips that already have a reviewer keep them, so call it again after a new
#' round and only the new clips are shared out. `pam_validation_draw()` does
#' this by itself when `validation: reviewers` is set.
#'
#' @section Files:
#' `validation_assignments.csv` lists the clips of each reviewer. Every reviewer
#' has a verdict file of their own, `validation_results_<reviewer>.csv`, so
#' people can work at the same time, also on a shared drive. For reviewers on
#' another computer, see [pam_reviewer_pack()].
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @param reviewers Names of the reviewers. Defaults to `validation$reviewers`.
#' @param overlap Share of the clips that every reviewer gets, from 0 to 1.
#'   Defaults to `validation$overlap`, else 0.1. More overlap gives a steadier
#'   measure of agreement and costs more review time.
#' @param reassign Share out again all clips that nobody has reviewed yet, for
#'   example after a reviewer left or joined.
#' @return Invisibly, a data.table with `sample_id`, `reviewer` and `shared`
#'   (TRUE for the clips every reviewer gets).
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 10))
#' who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi"), overlap = 0.2))
#' table(who$reviewer, who$shared)
#' @export
pam_validation_assign <- function(cfg, run_id = cfg$birdnet$run_id,
                                  reviewers = cfg$validation$reviewers,
                                  overlap = pam_or(cfg$validation$overlap, 0.1),
                                  reassign = FALSE) {
  reviewers <- unique(trimws(as.character(unlist(reviewers))))
  reviewers <- reviewers[nzchar(reviewers)]
  if (!length(reviewers)) rlang::abort("Give the names of the reviewers (`reviewers` or validation: reviewers)")
  if (!is.numeric(overlap) || length(overlap) != 1L || is.na(overlap) || overlap < 0 || overlap > 1) {
    rlang::abort("`overlap` must be a number from 0 to 1")
  }
  slugs <- tolower(pam_reviewer_slug(reviewers))
  if (anyDuplicated(slugs)) {
    rlang::abort("Two reviewer names differ only in upper and lower case; make them clearly different")
  }
  p <- pam_review_paths(cfg, run_id)
  if (!file.exists(p$samples)) rlang::abort("No samples yet. Run pam_validation_draw() first.")
  samples <- data.table::fread(p$samples)
  old <- pam_read_assignments(p)
  # verdicts given before the review was shared stay as they are
  judged <- if (is.null(old)) {
    v <- pam_read_verdicts(p$results); if (is.null(v)) integer() else unique(v$sample_id)
  } else unique(pam_team_verdicts(p, old)$sample_id)
  if (isTRUE(reassign) && !is.null(old)) old <- old[sample_id %in% judged]
  todo <- samples[!sample_id %in% c(old$sample_id, judged)]
  new <- pam_split_clips(todo, reviewers, overlap,
                         seed = pam_or(cfg$validation$seed, 1L) + length(judged) + NROW(old))
  out <- data.table::rbindlist(list(old, new), use.names = TRUE)
  data.table::setorder(out, sample_id, reviewer)
  pam_write_csv_atomic(out, p$assignments)
  n <- out[, .N, by = reviewer]
  pam_log("INFO", sprintf("clips per reviewer: %s (%d shared by all)",
                          paste(sprintf("%s %d", n$reviewer, n$N), collapse = ", "),
                          data.table::uniqueN(out$sample_id[out$shared])),
          "05_validation", cfg$paths$logs)
  invisible(out[])
}

#' Split clips evenly within each species (internal)
#'
#' Pure function. Clips are put in random order within species and dealt out
#' in turn; the turn carries on from one species to the next, so both the
#' totals and the species are balanced.
#' @param samples Drawn clips with `sample_id` and `scientific_name`.
#' @param reviewers Names.
#' @param overlap Share every reviewer gets.
#' @param seed Random seed.
#' @return A data.table: `sample_id`, `reviewer`, `shared`.
#' @keywords internal
#' @noRd
pam_split_clips <- function(samples, reviewers, overlap, seed = 1L) {
  n <- nrow(samples)
  if (!n) {
    return(data.table::data.table(sample_id = integer(), reviewer = character(), shared = logical()))
  }
  withr::with_seed(seed, {
    ids <- samples$sample_id[order(samples$scientific_name, stats::runif(n))]
    reviewers <- reviewers[sample.int(length(reviewers))]    # nobody is always first
  })
  shared <- if (length(reviewers) > 1L) {
    # evenly spread; the small number keeps 0.1 * 30 from ending up just below 3
    diff(floor(seq(0, n) * overlap + 0.5 + 1e-9)) > 0
  } else rep(FALSE, n)
  own <- ids[!shared]
  data.table::rbindlist(list(
    data.table::CJ(sample_id = ids[shared], reviewer = reviewers)[, shared := TRUE],
    data.table::data.table(sample_id = own, reviewer = rep_len(reviewers, length(own)), shared = FALSE)))
}

# ---- consensus -------------------------------------------------------------------

#' One verdict per clip from several reviewers
#'
#' Combines the verdicts of a shared review. A clip seen by one reviewer keeps
#' that verdict. A clip seen by more than one gets the verdict they agree on;
#' without agreement it becomes `"disagreement"` and is left out of precision
#' and calibration until someone settles it with
#' `pam_validate(cfg, adjudicate = TRUE)`. A settled verdict always wins.
#'
#' [pam_validation_import()] uses this by itself when a review is shared.
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @param rule `"all_agree"`: every reviewer of the clip gave the same verdict
#'   ("unsure" is a verdict like the others). `"majority"`: more than half did.
#'   Defaults to `validation$consensus`, else "all_agree".
#' @return A data.table, one row per reviewed clip: `sample_id`, `verdict`
#'   ("correct", "incorrect", "unsure" or "disagreement"), `true_species` (when
#'   the reviewers named the same one), `note`, `reviewer` (all names),
#'   `reviewed_at` (the latest), `n_reviewers` and `adjudicated`.
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 6))
#' who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi"), overlap = 0.5))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' # normally the review app writes these files; here the verdicts are made up
#' for (r in c("Asha", "Ravi")) {
#'   mine <- who$sample_id[who$reviewer == r]
#'   verdicts <- data.frame(sample_id = mine, verdict = "correct", true_species = "", note = "",
#'                          reviewer = r, reviewed_at = "2026-05-01 10:00:00")
#'   if (r == "Ravi") verdicts$verdict[1] <- "incorrect"
#'   utils::write.csv(verdicts, file.path(val_dir, paste0("validation_results_", r, ".csv")),
#'                    row.names = FALSE)
#' }
#' as.data.frame(pam_validation_consensus(ex$cfg))[, c("sample_id", "verdict", "reviewer")]
#' @export
pam_validation_consensus <- function(cfg, run_id = cfg$birdnet$run_id,
                                     rule = pam_or(cfg$validation$consensus, "all_agree")) {
  rule <- match.arg(rule, c("all_agree", "majority"))
  p <- pam_review_paths(cfg, run_id)
  who <- pam_read_assignments(p)
  if (is.null(who)) rlang::abort("This review is not shared. Run pam_validation_assign() first.")
  out <- pam_combine_verdicts(pam_team_verdicts(p, who), rule)
  final <- pam_read_verdicts(p$adjudicated)
  if (!is.null(final) && nrow(final)) {
    final <- unique(final, by = "sample_id", fromLast = TRUE)
    out[final, `:=`(verdict = i.verdict, true_species = i.true_species, note = i.note,
                    reviewed_at = i.reviewed_at, adjudicated = TRUE), on = "sample_id"]
  }
  out[]
}

#' Combine verdicts clip by clip (internal)
#' @param v One row per sample and reviewer.
#' @param rule "all_agree" or "majority".
#' @return One row per sample.
#' @keywords internal
#' @noRd
pam_combine_verdicts <- function(v, rule) {
  if (!nrow(v)) {
    return(data.table::data.table(
      sample_id = integer(), verdict = character(), true_species = character(), note = character(),
      reviewer = character(), reviewed_at = character(), n_reviewers = integer(), adjudicated = logical()))
  }
  same_or_blank <- function(x) { x <- unique(x[nzchar(x)]); if (length(x) == 1L) x else "" }
  out <- v[order(reviewer), {
    votes <- sort(table(verdict), decreasing = TRUE)
    top <- names(votes)[1L]
    ok <- if (rule == "all_agree") length(votes) == 1L else votes[[1L]] > .N / 2
    list(verdict = if (ok) top else "disagreement",
         true_species = if (ok && top == "incorrect") same_or_blank(true_species[verdict == top]) else "",
         note = paste(unique(note[nzchar(note)]), collapse = " | "),
         reviewer = paste(reviewer, collapse = ", "),
         reviewed_at = max(reviewed_at), n_reviewers = .N, adjudicated = FALSE)
  }, by = sample_id]
  data.table::setorder(out, sample_id)
  out[]
}

# ---- agreement -------------------------------------------------------------------

#' How well do the reviewers agree?
#'
#' Compares the verdicts on clips that more than one reviewer judged. Kappa is
#' the agreement beyond what chance alone would give: 1 is perfect, 0 is no
#' better than chance. For every pair of reviewers it is Cohen's kappa; with
#' three or more reviewers, Fleiss' kappa over the clips that all of them
#' judged is given as well.
#'
#' @details Kappa depends on how common each verdict is: when nearly all clips
#' are correct it can be low although the reviewers agree on almost all of
#' them, so read it with `agreement`. It is NA when every verdict is the same,
#' because chance agreement is then complete. With few shared clips it is
#' unsteady; raise `overlap` in [pam_validation_assign()].
#'
#' @param cfg A `pam_config` object.
#' @param run_id Detection run.
#' @return A list:
#'   * `pairs`: per pair of reviewers, `n` clips both judged, `agreement` (share
#'     with the same verdict) and `kappa`.
#'   * `overall`: `method`, `n_reviewers`, `n`, `agreement` (for Fleiss' kappa
#'     the mean share of agreeing pairs) and `kappa`; NULL when no clip was
#'     judged by all reviewers.
#'   * `disagreements`: the clips with different verdicts, one column per
#'     reviewer, and whether they are `settled`.
#'   * `progress`: per reviewer, clips `assigned` and `done`.
#' @references
#' Cohen, J. (1960). A coefficient of agreement for nominal scales. *Educational
#' and Psychological Measurement* 20, 37-46. \doi{10.1177/001316446002000104}
#'
#' Fleiss, J. L. (1971). Measuring nominal scale agreement among many raters.
#' *Psychological Bulletin* 76, 378-382. \doi{10.1037/h0031619}
#' @examples
#' ex <- pam_example_project()
#' # the later stages read the master table that the scan builds
#' res <- suppressMessages(pam_scan_audio(ex$cfg))
#' new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
#' who <- suppressMessages(pam_validation_assign(ex$cfg, reviewers = c("Asha", "Ravi"), overlap = 1))
#' val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
#' # normally the review app writes these files; here the verdicts are made up
#' made_up <- list(Asha = c("correct", "correct", "incorrect", "correct"),
#'                 Ravi = c("correct", "incorrect", "incorrect", "correct"))
#' for (r in names(made_up)) {
#'   utils::write.csv(data.frame(sample_id = new$sample_id, verdict = rep_len(made_up[[r]], nrow(new)),
#'                               true_species = "", note = "", reviewer = r,
#'                               reviewed_at = "2026-05-01 10:00:00"),
#'                    file.path(val_dir, paste0("validation_results_", r, ".csv")), row.names = FALSE)
#' }
#' pam_reviewer_agreement(ex$cfg)$pairs
#' @export
pam_reviewer_agreement <- function(cfg, run_id = cfg$birdnet$run_id) {
  p <- pam_review_paths(cfg, run_id)
  who <- pam_read_assignments(p)
  if (is.null(who)) rlang::abort("This review is not shared. Run pam_validation_assign() first.")
  v <- pam_team_verdicts(p, who)
  progress <- who[, .(assigned = .N), by = reviewer]
  progress[, done := vapply(reviewer, function(r) {
    sum(who$sample_id[who$reviewer == r] %in% v$sample_id[v$reviewer == r])
  }, integer(1))]
  out <- pam_agreement(v)
  out$progress <- progress[]
  if (nrow(out$disagreements)) {
    final <- pam_read_verdicts(p$adjudicated)
    out$disagreements[, settled := sample_id %in% final$sample_id]
    smp <- data.table::fread(p$samples)
    nm <- intersect(c("sample_id", "scientific_name", "common_name"), names(smp))
    out$disagreements <- merge(smp[, nm, with = FALSE], out$disagreements, by = "sample_id")
  }
  out
}

#' Agreement tables from verdicts (internal)
#' @param v One row per sample and reviewer.
#' @return A list: `pairs`, `overall`, `disagreements`.
#' @keywords internal
#' @noRd
pam_agreement <- function(v) {
  pairs <- data.table::data.table(reviewer_1 = character(), reviewer_2 = character(), n = integer(),
                                  agreement = numeric(), kappa = numeric())
  none <- list(pairs = pairs, overall = NULL, disagreements = data.table::data.table(sample_id = integer()))
  multi <- v[, if (.N > 1L) .SD, by = sample_id]
  if (!nrow(multi)) return(none)
  wide <- data.table::dcast(multi, sample_id ~ reviewer, value.var = "verdict")
  people <- setdiff(names(wide), "sample_id")
  pairs <- data.table::rbindlist(utils::combn(people, 2L, simplify = FALSE, FUN = function(two) {
    a <- wide[[two[1L]]]; b <- wide[[two[2L]]]; both <- !is.na(a) & !is.na(b)
    if (!any(both)) return(NULL)
    data.table::data.table(reviewer_1 = two[1L], reviewer_2 = two[2L], n = sum(both),
                           agreement = mean(a[both] == b[both]), kappa = pam_kappa_cohen(a[both], b[both]))
  }))
  m <- as.matrix(wide[, people, with = FALSE])
  full <- m[stats::complete.cases(m), , drop = FALSE]
  overall <- if (!nrow(full)) NULL else if (length(people) == 2L) {
    data.table::data.table(method = "Cohen's kappa", n_reviewers = 2L, n = pairs$n,
                           agreement = pairs$agreement, kappa = pairs$kappa)
  } else {
    f <- pam_kappa_fleiss(full)
    data.table::data.table(method = "Fleiss' kappa", n_reviewers = length(people), n = nrow(full),
                           agreement = f$agreement, kappa = f$kappa)
  }
  differ <- apply(m, 1L, function(x) length(unique(x[!is.na(x)])) > 1L)
  list(pairs = pairs[], overall = overall, disagreements = wide[differ])
}

#' Cohen's kappa of two reviewers (internal)
#' @param a,b Verdicts on the same clips.
#' @return A number; NA when chance agreement is 1.
#' @keywords internal
#' @noRd
pam_kappa_cohen <- function(a, b) {
  lev <- unique(c(a, b))
  t <- table(factor(a, lev), factor(b, lev)) / length(a)
  chance <- sum(rowSums(t) * colSums(t))
  if (chance >= 1) NA_real_ else (sum(diag(t)) - chance) / (1 - chance)
}

#' Fleiss' kappa of three or more reviewers (internal)
#' @param m Character matrix, a row per clip and a column per reviewer, no gaps.
#' @return A list: `agreement` and `kappa` (NA when chance agreement is 1).
#' @keywords internal
#' @noRd
pam_kappa_fleiss <- function(m) {
  lev <- unique(as.vector(m)); k <- ncol(m)
  n <- vapply(lev, function(l) rowSums(m == l), numeric(nrow(m)))
  dim(n) <- c(nrow(m), length(lev))
  agree <- mean((rowSums(n^2) - k) / (k * (k - 1)))
  chance <- sum((colSums(n) / sum(n))^2)
  list(agreement = agree, kappa = if (chance >= 1) NA_real_ else (agree - chance) / (1 - chance))
}
