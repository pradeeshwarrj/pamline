# See how many events a validation round would add

Works out the round that
[`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
would draw with the same arguments and counts it, without writing
anything. Use it to choose `n_per_cell` or `n` before you cut clips and
review them.

## Usage

``` r
pam_validation_preview(
  cfg,
  run_id = cfg$birdnet$run_id,
  strategy = c("stratified", "random", "rare", "gaps", "occasion"),
  n = 100L,
  species = NULL,
  n_per_cell = cfg$validation$n_per_cell,
  pool = NULL,
  source = pam_or(cfg$validation$source, "auto"),
  species_list = NULL,
  n_occasions = NULL
)
```

## Arguments

- cfg:

  A `pam_config` object (uses the `validation` section).

- run_id:

  Detection run.

- strategy:

  "stratified", "random", "rare" (see
  [`pam_validation_sample()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_sample.md)),
  "occasion" (whole days, see below) or "gaps": only the clips that are
  still missing according to
  [`pam_review_support()`](https://pradeeshwarrj.github.io/pamline/reference/pam_review_support.md),
  with `validation$min_judged_per_cell` and `validation$max_ci_width`.
  Review the earlier rounds first.

- n:

  Events for the "random" strategy.

- species:

  Optional species restriction.

- n_per_cell:

  Events per species x band for "stratified". Defaults to
  `validation$n_per_cell`.

- pool:

  Optional pool from
  [`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md)
  (computed if NULL).

- source:

  "auto", "pool" or "species_list" (see above). Defaults to
  `validation$source`, else "auto".

- species_list:

  Optional species names or species list file, used before the config
  files. Only used when the pool is computed here.

- n_occasions:

  For the "occasion" strategy: occasions per stratum. Defaults to
  `validation$n_occasions_per_stratum`, else 10.

## Value

A list:

- `n_new`: events the round would add.

- `n_species`: species they belong to.

- `n_drawn`: events already in the sample file.

- `n_waiting`: of those, events without a verdict yet.

- `n_total`: events in the sample file after the round.

- `n_left`: eligible events that would still not be drawn.

- `source`: the sampling source that would be used.

- `cells`: per species and confidence band, `n_pool`, `n_drawn` and
  `n_new`.

- `occasions`: for the "occasion" strategy, per stratum the occasions
  with events (`n_eligible`), drawn earlier (`n_drawn`) and drawn by
  this round (`n_new`); otherwise NULL.

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
plan <- pam_validation_preview(ex$cfg, strategy = "stratified", n_per_cell = 2)
#> 2026-12-23 06:35:15 [INFO] [03_assemble] assembled 19 detections (1 duplicates removed) from 1 batch files
plan$n_new
#> [1] 11
as.data.frame(plan$cells)
#>          scientific_name           common_name      band n_pool n_drawn n_new
#> 1         Gracula indica    Southern Hill Myna 0.30-0.40      1       0     1
#> 2         Gracula indica    Southern Hill Myna 0.70-1.00      1       0     1
#> 3       Ocyceros griseus Malabar Gray Hornbill 0.50-0.70      2       0     2
#> 4       Ocyceros griseus Malabar Gray Hornbill 0.70-1.00      2       0     2
#> 5 Psittacula columboides      Malabar Parakeet 0.40-0.50      1       0     1
#> 6 Psittacula columboides      Malabar Parakeet 0.50-0.70      2       0     2
#> 7 Psittacula columboides      Malabar Parakeet 0.70-1.00      3       0     2

# by day: how many events would two days per site and month give?
by_day <- pam_validation_preview(ex$cfg, strategy = "occasion", n_occasions = 2)
#> 2026-12-23 06:35:15 [INFO] [03_assemble] assembled 19 detections (1 duplicates removed) from 1 batch files
by_day$n_new
#> [1] 10
as.data.frame(by_day$occasions)
#>         stratum n_eligible n_drawn n_new
#> 1 G0059 2026-04          1       0     1
#> 2 G0110 2026-04          1       0     1
```
