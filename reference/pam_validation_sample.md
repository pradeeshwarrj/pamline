# Draw a validation sample from a pool of events

Pure function (no file access). Strategies:

- `"stratified"`: up to `n_per_cell` events per species x confidence
  band; restrict to some species with `species`.

- `"random"`: `n` events drawn at random from the whole pool (or from
  `species`).

- `"rare"`: species with at most `rare_max_events` events in the pool;
  up to `rare_n` events of each.

- `"gaps"`: the events named in `gaps`, usually the clips that
  [`pam_review_support()`](https://pradeeshwarrj.github.io/pamline/reference/pam_review_support.md)
  says are still missing.

## Usage

``` r
pam_validation_sample(
  pool,
  strategy = c("stratified", "random", "rare", "gaps"),
  bands,
  n_per_cell = 25L,
  n = 100L,
  species = NULL,
  rare_max_events = 30L,
  rare_n = 50L,
  seed = 1L,
  exclude_ids = character(),
  gaps = NULL
)
```

## Arguments

- pool:

  Events from
  [`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md).

- strategy:

  One of "stratified", "random", "rare", "gaps".

- bands:

  Increasing confidence band edges.

- n_per_cell, n, rare_max_events, rare_n:

  See above.

- species:

  Optional names (scientific, common or "Scientific_Common").

- seed:

  Random seed.

- exclude_ids:

  `event_id`s already sampled; never drawn again.

- gaps:

  For the "gaps" strategy: a table with `scientific_name`, `band` and
  `n_extra` (events to draw), such as the `cells` of
  [`pam_review_support()`](https://pradeeshwarrj.github.io/pamline/reference/pam_review_support.md).

## Value

A data.table: the sampled rows with `band_idx`, `band` and `n_stratum`
(events of that species and band in the pool, before earlier rounds are
left out).

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
pool <- suppressMessages(pam_validation_pool(ex$cfg))
bands <- unlist(ex$cfg$validation$bands)
# at most one event per species and confidence band
smp <- pam_validation_sample(pool, "stratified", bands = bands, n_per_cell = 1)
as.data.frame(smp)[, c("species", "confidence", "band")]
#>                                   species confidence      band
#> 1  Ocyceros griseus_Malabar Gray Hornbill       0.71 0.70-1.00
#> 2 Psittacula columboides_Malabar Parakeet       0.74 0.70-1.00
#> 3       Gracula indica_Southern Hill Myna       0.31 0.30-0.40
#> 4  Ocyceros griseus_Malabar Gray Hornbill       0.58 0.50-0.70
#> 5 Psittacula columboides_Malabar Parakeet       0.66 0.50-0.70
#> 6       Gracula indica_Southern Hill Myna       0.95 0.70-1.00
#> 7 Psittacula columboides_Malabar Parakeet       0.45 0.40-0.50

# five events at random from the whole pool
rnd <- pam_validation_sample(pool, "random", bands = bands, n = 5, seed = 42)
nrow(rnd)
#> [1] 5
```
