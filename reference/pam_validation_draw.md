# Draw a validation round and add it to the sample file

Each call adds a new round to
`<detections>/<run_id>/validation/ validation_samples.csv`. Events drawn
in earlier rounds are never drawn again, so you can start small and add
more later.

## Usage

``` r
pam_validation_draw(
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

Invisibly, the newly added rows. When a species list is in force the
attribute `"list_report"` holds the events and species on and off the
list and the listed names that matched no event.

## Which events are eligible

`source = "pool"` samples from every species in the pool.
`source = "species_list"` samples only from the species on the species
list, so the review effort goes to the species that can occur in your
study area; listed species with no detections are only reported.
`source = "auto"` (the default) uses the species list when one is set
(`validation: species_list_file`, else `processing: species_list_file`)
and the whole pool otherwise. The sample file records the source that
was used and whether each event's species is on the list (`on_list`).
The review app does not show either.

## By-day rounds

`strategy = "occasion"` draws whole occasions instead of single events:
at random, `n_occasions` site-days in each stratum (site and month by
default), among those with at least one event at or above
`validation$occasion_threshold` (default 0.5). **Every** event of the
chosen species at or above that confidence is then reviewed in them, so
the verdicts show on which days a species was really there, which is
what false-positive occupancy models need (see
[`pam_export_occupancy_fp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_occupancy_fp.md)).
The number of clips follows from the days drawn; count them first with
[`pam_validation_preview()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_preview.md)
and name a few `species` if there are too many. A day is the calendar
day of the detection histories; `validation$occasion_unit` can also be
`"recording"` or `"segment"` (of `recall$segment_s` seconds). The drawn
occasions are kept in `validation_occasions.csv`. By-day and other
rounds can be mixed: the `inclusion_prob` column accounts for both.

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
new <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 5))
as.data.frame(new)[, c("sample_id", "species", "confidence", "clip_file")]
#>   sample_id                                 species confidence   clip_file
#> 1         1 Psittacula columboides_Malabar Parakeet       0.81 s000001.wav
#> 2         2 Psittacula columboides_Malabar Parakeet       0.66 s000002.wav
#> 3         3 Psittacula columboides_Malabar Parakeet       0.58 s000003.wav
#> 4         4  Ocyceros griseus_Malabar Gray Hornbill       0.83 s000004.wav
#> 5         5  Ocyceros griseus_Malabar Gray Hornbill       0.71 s000005.wav
# the sample file is written to the run folder
file.exists(file.path(ex$cfg$paths$detections, "run01", "validation", "validation_samples.csv"))
#> [1] TRUE

# sample only the species expected in the Western Ghats study area
wg <- c("Malabar Whistling-Thrush", "Nilgiri Flycatcher", "Malabar Parakeet")
more <- suppressMessages(pam_validation_draw(ex$cfg, strategy = "random", n = 5,
                                             source = "auto", species_list = wg))
unique(more$source)
#> [1] "species_list"
attr(more, "list_report")$no_detections
#> [1] "Malabar Whistling-Thrush" "Nilgiri Flycatcher"      
```
