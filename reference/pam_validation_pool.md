# Build the pool of candidate events for validation

Takes the run's assembled detections through the Stage 4 rules
(deployment window, species lists, merging of windows into events) but
with the confidence cutoff set to the lowest stored confidence and no
species thresholds or seasons, so that events below your intended cutoff
can also be reviewed.

## Usage

``` r
pam_validation_pool(cfg, run_id = cfg$birdnet$run_id, species_list = NULL)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run (sub-folder of paths\$detections).

- species_list:

  Optional species names (scientific, common or "Scientific_Common"), or
  the path of a species list file. Defaults to
  `validation: species_list_file`, then `processing: species_list_file`.
  A species on `processing: species_whitelist` also counts as on the
  list.

## Value

A data.table of events with `event_id` (rel\|species\|start) and
`on_list` (TRUE or FALSE; NA for every event when no list is set).

## Details

The pool holds the events of every species; a species list does not
remove any of them here. It only sets `on_list`, so that
[`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
can sample from the listed species alone and the metrics can report both
groups.

## Examples

``` r
ex <- pam_example_project()
# the later stages read the master table that the scan builds
res <- suppressMessages(pam_scan_audio(ex$cfg))
pool <- suppressMessages(pam_validation_pool(ex$cfg))
as.data.frame(pool)[, c("species", "confidence", "n_windows", "start_time")]
#>                                    species confidence n_windows start_time
#> 1   Ocyceros griseus_Malabar Gray Hornbill       0.71         1          0
#> 2  Psittacula columboides_Malabar Parakeet       0.92         2          0
#> 3        Gracula indica_Southern Hill Myna       0.31         1          0
#> 4   Ocyceros griseus_Malabar Gray Hornbill       0.64         1          0
#> 5  Psittacula columboides_Malabar Parakeet       0.81         2          0
#> 6  Psittacula columboides_Malabar Parakeet       0.66         2          0
#> 7        Gracula indica_Southern Hill Myna       0.95         1          0
#> 8   Ocyceros griseus_Malabar Gray Hornbill       0.83         1          0
#> 9  Psittacula columboides_Malabar Parakeet       0.74         2          0
#> 10  Ocyceros griseus_Malabar Gray Hornbill       0.58         1          0
#> 11 Psittacula columboides_Malabar Parakeet       0.58         2          0
#> 12 Psittacula columboides_Malabar Parakeet       0.45         2          0

# with a list of the species expected in the Western Ghats study area
wg <- c("Malabar Whistling-Thrush", "Nilgiri Flycatcher", "Malabar Parakeet")
pool <- suppressMessages(pam_validation_pool(ex$cfg, species_list = wg))
table(pool$on_list)
#> 
#> FALSE  TRUE 
#>     6     6 
```
