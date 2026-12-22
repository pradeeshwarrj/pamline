# What still needs review

Compares the reviewed clips with what a trustworthy precision needs, and
says how many more clips to review, for which species and confidence
band. `pam_validation_draw(cfg, strategy = "gaps")` draws exactly those
clips.

## Usage

``` r
pam_review_support(
  val,
  pool,
  bands,
  samples = val,
  min_judged = 10L,
  max_ci_width = 0.3
)
```

## Arguments

- val:

  Reviewed samples from
  [`pam_validation_import()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_import.md),
  or NULL when nothing has been reviewed.

- pool:

  Pool of all events from
  [`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md).

- bands:

  Confidence band edges used when sampling.

- samples:

  All drawn events (`validation_samples.csv`), so that clips waiting for
  a verdict are counted. Defaults to the reviewed ones.

- min_judged:

  Judged clips wanted per species and band.

- max_ci_width:

  Widest acceptable 95% interval of a species' precision, for example
  0.3 for plus or minus 0.15. NULL switches this rule off.

## Value

A list:

- `cells`: per species x band, `n_pool`, `n_drawn`, `n_judged`,
  `n_waiting` (drawn, no verdict yet) and `n_extra` (clips still to
  draw).

- `species`: per species, the weighted `precision_est` with `ci_low`,
  `ci_high` and `ci_width`, the sums of the counts, and `status`:
  `"enough"`, `"review the waiting clips"`, `"draw more"` or
  `"all events reviewed"` (nothing is left to draw).

## Details

A species x band needs `min_judged` clips judged "correct" or
"incorrect" (or all of its events, when it has fewer). On top of that,
the 95% interval of the species' weighted precision should be no wider
than `max_ci_width`; the extra clips for that are shared among its bands
by pool size, because the large bands decide the estimate. Clips drawn
but not reviewed yet count first, so `n_extra` is what is missing after
you finish them.

The number of clips for the interval is a forecast from the precision
seen so far. Look again after each round.

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
pool <- suppressMessages(pam_validation_pool(ex$cfg))
# nothing reviewed yet: every species needs clips
support <- pam_review_support(NULL, pool, bands = unlist(ex$cfg$validation$bands))
as.data.frame(support$species)[, c("scientific_name", "n_pool", "n_judged", "n_extra", "status")]
#>          scientific_name n_pool n_judged n_extra    status
#> 1 Psittacula columboides      6        0       6 draw more
#> 2       Ocyceros griseus      4        0       4 draw more
#> 3         Gracula indica      2        0       2 draw more
```
