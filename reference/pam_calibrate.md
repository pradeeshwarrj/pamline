# Calibrate detector scores with logistic regression (Stage 5c)

Relates the reviewed verdicts of Stage 5 (correct or incorrect) to the
detector's score with a logistic regression, one model per species, and
solves each model for the score at which a detection has the probability
`target` of being correct. This is the calibration approach described by
Wood and Kahl (2024) and Navine et al. (2024).

## Usage

``` r
pam_calibrate(
  cfg,
  run_id = cfg$birdnet$run_id,
  target = pam_or(cfg$calibration$target_precision, 0.9),
  score_scale = pam_or(cfg$calibration$score_scale, "logit"),
  min_judged = pam_or(cfg$calibration$min_judged, 30),
  min_per_class = pam_or(cfg$calibration$min_per_class, 5),
  own_max_p = pam_or(cfg$calibration$own_max_p, 0.05),
  engine = pam_or(cfg$calibration$engine, "per_species"),
  conf = 0.95,
  pooled_fallback = FALSE,
  pooled_max_p = 0.05,
  write = FALSE,
  plots = write
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run (sub-folder of paths\$detections).

- target:

  Probability that a kept detection is correct, strictly between 0
  and 1. Defaults to `calibration$target_precision` in the config (0.9).

- score_scale:

  `"logit"` (default) fits the model on the log-odds of the score;
  `"raw"` uses the score itself. Defaults to `calibration$score_scale`.

- min_judged:

  Minimum judged samples (correct or incorrect) a species needs for its
  own model. Defaults to `calibration$min_judged` (30).

- min_per_class:

  Minimum number of correct and of incorrect samples a species needs.
  Defaults to `calibration$min_per_class` (5).

- own_max_p:

  Largest p-value of the slope for which a species' own model is
  accepted (default 0.05, or `calibration$own_max_p`). A model whose
  slope is not clearly different from zero cannot tell good detections
  from bad ones, so its status is "weak_slope" and the species falls
  back like any other without a model. Use `Inf` to accept any positive
  slope.

- engine:

  `"per_species"` (the default) fits a separate model for each species.
  `"hierarchical"` fits one model shared by all species, in which each
  species may deviate from the average; see the section on it below.
  Defaults to `calibration$engine`. Needs the lme4 package; without it,
  or when no shared model can be fitted, the log says so and the
  per-species models are used.

- conf:

  Confidence level of the threshold interval.

- pooled_fallback:

  If `TRUE`, a species without a usable model of its own gets the
  threshold of the pooled model fitted on all species, provided that
  model's slope is significant (see `pooled_max_p`). If `FALSE`
  (default) it gets `processing$min_confidence`.

- pooled_max_p:

  Largest p-value of the pooled model's slope for which it may be used
  as a fallback (default 0.05).

- write:

  If `TRUE`, save `calibration_models.csv` and
  `calibration_thresholds.csv` in `<detections>/<run_id>/validation/`.
  Nothing is written by default.

- plots:

  If `TRUE`, also save one calibration plot per species with a fitted
  model, and one for the pooled model, as PNG files in
  `<detections>/<run_id>/validation/calibration_plots/`. Defaults to
  `write`.

## Value

A list:

- `thresholds`: one row per species with `scientific_name`, `threshold`,
  `ci_low`, `ci_high`, `method` ("logistic", "shared", "pooled" or
  "default"), `p_at_threshold` (fitted probability of being correct at
  the threshold), `precision_est` (expected share of the kept events
  that are correct), `n_events_kept`, `n_judged`, the reviewed counts
  `n_correct` and `n_incorrect`, `model_status` (the status of the
  species' own model: "ok", "too_few", "one_outcome", "no_score_range",
  "separation", "no_convergence", "no_slope", "weak_slope", or "none"
  when the species was not reviewed), `auc` (area under the ROC curve of
  the own model: how well the score separates correct from incorrect
  detections, 0.5 = not at all) and `reason`.

- `models`: the fitted coefficients and diagnostics (including `auc`)
  per species and for the pooled model ("ALL").

- `curve`: the fitted probability over the reviewed score range, with an
  interval, for plotting.

- `data`: the judged samples used.

- `target`, `score_scale`, and `engine`, the engine that was used.

- With the hierarchical engine also `selection` (the cross-validation
  scores of the candidate models and which was `chosen`), `quality` (how
  well the chosen model predicts clips it has not seen, per `species`,
  `month` and `site`), and `sites` and `site_effects`, which
  [`pam_calibrated_probability()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrated_probability.md)
  uses.

## Details

### What the threshold means

The threshold is the score at which a single detection has probability
`target` of being correct. `precision_est` is a different number: the
expected precision of **all** events at or above the threshold,
estimated as the average fitted probability over the events in the pool.
It is usually higher than `target`, because events above the threshold
score higher still. Both are reported.

### What the review sample needs

The model is fitted to the reviewed samples only, so they must cover the
range of scores you intend to use. Stratified samples (the Stage 5
default) are fine, because choosing samples by score does not bias a
regression of the outcome on the score. Scores below
`birdnet$min_confidence` are not in the pool and the model is never
extrapolated below the lowest reviewed score. "Unsure" verdicts are
ignored.

### When a species gets no model

A species needs `min_judged` judged samples, at least `min_per_class` of
each outcome, a spread of scores, and a positive slope. A fit in which
the outcome is perfectly predicted by the score (complete separation) is
rejected, because its coefficients are meaningless. Such species get the
default threshold, or, if you set `pooled_fallback = TRUE`, the
threshold of the pooled model; `reason` says why. The pooled model
assumes all species share one curve, which is often untrue, so it is off
by default, it is used only when its slope is significant, and its
thresholds are a rough guide. When a species' own reviewed samples were
all correct or all incorrect (at least 5), `reason` says so, because no
shared curve describes that species.

## Shared calibration (engine "hierarchical")

With a model per species, a species with fewer than `min_judged` judged
clips gets no calibration. A shared (hierarchical) model learns how
score and correctness relate in general and how much species differ, so
a species with few clips gets a curve that leans on the others, and one
with many clips keeps close to its own data. Species with fewer than
`calibration$min_judged_shared` (5) judged clips still get the default
threshold.

Up to four models are compared (`calibration$models`): `m0`, one curve
for all species; `m1`, species differ in level; `m2`, species also
differ in slope; `m3`, species also differ between sites (`site_id`, as
in the occupancy histories; in a simpler form when the clips do not
support all of it, as the `formula` column of `selection` shows). The
choice is made by cross-validation with `calibration$k_folds` folds;
clips of one recording (or night, see `calibration$fold_group`) stay in
one fold, because they resemble each other. `calibration$select` is
`"one_se_logloss"`, the simplest model within one standard error of the
best log-loss, or `"best_auc"`. Models that do not converge or are
singular are not chosen.

With `m3` the threshold of a species is for an average site, and
[`pam_calibrated_probability()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrated_probability.md)
uses the site of each detection.

The intervals are approximate. Look at `quality` before you use the
probabilities: `fits = FALSE` for a month or site means that the model
is off there. A few dozen reviewed clips give wide intervals with any
engine.

## References

Wood, C. M. and Kahl, S. (2024). Guidelines for appropriate use of
BirdNET scores and other detector outputs. *Journal of Ornithology* 165:
777-782.
[doi:10.1007/s10336-024-02144-5](https://doi.org/10.1007/s10336-024-02144-5)

Navine, A. K., Denton, T., Weldy, M. J. and Hart, P. J. (2024). All
thresholds barred: direct estimation of call density in bioacoustic
data. *Frontiers in Bird Science* 3: 1380636.
[doi:10.3389/fbirs.2024.1380636](https://doi.org/10.3389/fbirs.2024.1380636)

Bates, D., Maechler, M., Bolker, B. and Walker, S. (2015). Fitting
linear mixed-effects models using lme4. *Journal of Statistical
Software* 67(1), 1-48.
[doi:10.18637/jss.v067.i01](https://doi.org/10.18637/jss.v067.i01)

## See also

[`pam_plot_calibration()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_calibration.md),
[`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 8))
val_dir <- file.path(ex$cfg$paths$detections, "run01", "validation")
# normally the review app writes this file; here the verdicts are made up
results <- data.frame(sample_id = new$sample_id,
                      verdict = rep_len(c("correct", "correct", "incorrect"), nrow(new)),
                      true_species = NA_character_, note = "", reviewer = "example",
                      reviewed_at = format(Sys.time()), stringsAsFactors = FALSE)
utils::write.csv(results, file.path(val_dir, "validation_results.csv"), row.names = FALSE)
# a real project needs many more reviewed samples per species
cal <- suppressMessages(pam_calibrate(ex$cfg, min_judged = 3, min_per_class = 1))
as.data.frame(cal$thresholds)[, c("scientific_name", "threshold", "method")]
#>          scientific_name threshold  method
#> 1         Gracula indica       0.5 default
#> 2       Ocyceros griseus       0.5 default
#> 3 Psittacula columboides       0.5 default
```
