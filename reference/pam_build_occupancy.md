# Build occupancy detection histories for all qualifying species

Reads cleaned detections and the audio master, constructs per-species
detection history matrices (wide format), occasion covariates (effort
and Julian date), and site covariates. Writes everything to
`data/occupancy/<run_id>/`.

## Usage

``` r
pam_build_occupancy(
  cfg,
  run_id = cfg$occupancy$run_id,
  force = FALSE,
  species = pam_or(cfg$occupancy$species, "all")
)
```

## Arguments

- cfg:

  A list from `pam_config_read`.

- run_id:

  Character. The detection run to use. Defaults to
  `cfg$occupancy$run_id`.

- force:

  Logical. Rebuild even if outputs exist? Default FALSE.

- species:

  Species to build histories for: `"all"` (the default), `"none"` (only
  the effort and covariate tables) or a character vector of names
  (scientific, common or "Scientific_Common"). Defaults to
  `cfg$occupancy$species`.

## Value

Invisibly, a list with `histories` (named list of wide matrices),
`effort`, `site_covariates`, `summary`.

## Details

### Occasion definition

An occasion is a block of `occupancy$occasion_length_days` calendar days
(default 1, midnight to midnight in the project timezone). Blocks start
on the first day with any recording in the project and are the same for
every site. Occasions with less than `min_effort_hours` of recording in
total are coded NA (not surveyed). A detection counts in the occasion
that contains its date. Outputs that already exist are kept unless
`force = TRUE`, so rebuild after changing the occasion length.

### Site definition

Grids with a single deployment use the grid name as the site ID. Grids
with multiple deployments get `grid_deployment_id`.

### Confidence thresholds

If `processing.species_thresholds_file` points to a CSV with columns
`scientific_name` and `threshold`, those per-species values are used.
Species not listed fall back to `processing.min_confidence`.

### Counting by probability

With `occupancy.detection: "p_correct"`, an event counts when its
calibrated probability of being correct (see
[`pam_calibrated_probability`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrated_probability.md))
is at least `occupancy.p_min` (default 0.5), instead of by its
confidence. It needs a reviewed validation sample of the run. Events
scoring below the lowest reviewed score of the calibration do not count,
and species without a usable calibration keep their confidence
threshold. The `detection_rule` column of the summary says which rule
each species got.

### Species filter

Only species with at least `occupancy.min_detections` total detections
(after the confidence cut) get a history matrix. With `species`, only
the species you name are considered; the minimum still applies to them,
and the log names those that miss it. A rebuild removes the history
files of species that are no longer selected.

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))   # occupancy builds on cleaned detections
occ <- suppressMessages(pam_build_occupancy(ex$cfg))
names(occ$histories)
#> [1] "Ocyceros griseus_Malabar Gray Hornbill" 
#> [2] "Psittacula columboides_Malabar Parakeet"
#> [3] "Gracula indica_Southern Hill Myna"      
occ$summary
#>                                    species threshold_used n_sites n_occasions
#>                                     <char>          <num>   <int>       <int>
#> 1:  Ocyceros griseus_Malabar Gray Hornbill            0.5       2           2
#> 2: Psittacula columboides_Malabar Parakeet            0.5       2           2
#> 3:       Gracula indica_Southern Hill Myna            0.5       2           2
#>    n_sites_detected naive_occupancy    detection_rule
#>               <int>           <num>            <char>
#> 1:                2             1.0 confidence >= 0.5
#> 2:                2             1.0 confidence >= 0.5
#> 3:                1             0.5 confidence >= 0.5
# detection history of the first species: rows = sites, columns = days, NA = not surveyed
occ$histories[[1]]
#> Key: <site_id>
#>    site_id 2026-04-05 2026-04-06
#>     <char>      <int>      <int>
#> 1:   G0059          1         NA
#> 2:   G0110         NA          1

# only one species, chosen by name
one <- suppressMessages(pam_build_occupancy(ex$cfg, force = TRUE, species = occ$summary$species[1]))
names(one$histories)
#> [1] "Ocyceros griseus_Malabar Gray Hornbill"
```
