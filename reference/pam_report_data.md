# Gather report data from all completed stages

Reads outputs from Stages 1, 4, 5, 5b and 6 and returns a single list
suitable for passing to the report template or Excel writer. Missing
stages are returned as NULL with a warning.

## Usage

``` r
pam_report_data(cfg, run_id, species = NULL)
```

## Arguments

- cfg:

  A list from `pam_config_read`.

- run_id:

  Character. The detection run to report on.

- species:

  Optional species (scientific or common names) to restrict the tables
  per species to. Effort, richness and the counts of the cleaning steps
  always describe the whole run.

## Value

A named list with elements `effort`, `detections`, `species_counts`,
`hourly_pattern`, `precision`, `recall`, `occupancy`, and the ecological
products `activity_hour`, `activity_week`, `richness_sites`,
`richness_estimates`, `richness_accumulation` and `thresholds` (see
`pam_report_ecology`); then what the report says about the run itself:
`project`, `methods`, `quality` (data quality checks), `funnel` (from
raw detections to kept events), `species_summary` (one row per species),
`presence` (share of recorded days with a detection, per species and
site), `by_threshold`, `still_to_review`, `confusion`, `review` (number
of verdicts), `agreement`, the `calibration` tables, `soundscape`
(hourly indices) and `findings` (the key findings in words).
