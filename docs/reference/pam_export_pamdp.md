# Export results as a pamDP data package

Writes `deployments.csv`, `media.csv`, `observations.csv` and a
`datapackage.json` that describes them, so detections can be shared and
reused in a standard layout. The three tables use the field names of
pamDP, the layout defined by the Python pamflow (Betancourt et al. 2026)
and adapted from Camtrap DP (Bubnicki et al. 2023). `datapackage.json`
follows the Frictionless Data Package specification.

## Usage

``` r
pam_export_pamdp(
  cfg,
  run_id = cfg$birdnet$run_id,
  out_dir = file.path(cfg$paths$outputs, "pamdp"),
  use_validation = TRUE,
  qc_only = FALSE,
  file_public = pam_or(cfg$export$file_public, FALSE),
  media_url = cfg$export$media_url,
  classified_by = "BirdNET",
  title = NULL,
  description = NULL,
  license = cfg$export$license,
  contributors = NULL,
  validate = TRUE
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run (sub-folder of paths\$detections).

- out_dir:

  Folder to write to (created if needed). Defaults to `pamdp` in
  `paths$outputs`.

- use_validation:

  If `TRUE` (default) and Stage 5 review results exist, events judged
  "correct" are written as human-verified, events judged "incorrect" are
  left out, and "unsure" or unreviewed events stay machine
  classifications. Verdicts are matched to events by file, species and
  overlapping time.

- qc_only:

  If `TRUE`, only audio files that passed the Stage 1 quality checks are
  listed in `media` (and only their events are kept).

- file_public:

  If `TRUE`, `filePublic` is TRUE for every file; otherwise it is left
  blank, which the standard reads as private.

- media_url:

  Optional web address under which the audio files are published. Each
  `filePath` becomes this address followed by the file's path relative
  to the standardized audio folder.

- classified_by:

  Name written in `classifiedBy` for machine classifications.

- title, description:

  Title and description of the data package. `title` defaults to
  `export$title` in the config, then to a name made from the project
  folder.

- license:

  Optional license name, for example `"CC-BY-4.0"`. Defaults to
  `export$license` in the config. Nothing is assumed when it is not
  given.

- contributors:

  Optional list (or data frame with columns such as `title`, `role`,
  `path`) of people to list in `datapackage.json`.

- validate:

  If `TRUE` (default), the written package is checked with
  [`pam_validate_datapackage()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)
  and a warning lists any problems found.

## Value

Invisibly, a list with the paths of the four files (`files`), the number
of rows written to each table (`rows`) and `valid` (the result of the
check, `NA` when `validate = FALSE`).

## Details

### What is filled in

Deployments come from the deployment sheet: `deploymentID`, location
(the recording grid becomes `locationID`), coordinates, start and end as
ISO 8601 with the project's UTC offset, the person who set up the
recorder, the recorder and the habitat. Columns the sheet does not hold,
such as the recorder model or its height, are left empty and nothing is
made up. Media come from the Stage 1 master table; observations are the
Stage 4 events, with the event's best score as
`classificationProbability`.

### Checks

Before anything is written the tables are checked: required fields,
unique IDs, that media and observations point at existing deployments
and files, coordinate ranges, allowed values and sensible times.
Problems stop the export with a list.

### Differences from the published field list

`bitDepth` and `filePublic` are optional here, because bit depth is not
stored for every audio format and a blank `filePublic` means private.
Review timestamps are read as the computer's local time.

## References

Betancourt, N., Toro-Gomez, M. P., Canas, J. S., Barona-Cortes, E.,
Martinez-Medina, D. and Ulloa, J. S. (2026). pamflow: An open-source
workflow for simplified passive acoustic monitoring data analysis.
*Methods in Ecology and Evolution*.
[doi:10.1111/2041-210X.70432](https://doi.org/10.1111/2041-210X.70432)

Bubnicki, J. W. et al. (2023). Camtrap DP: an open standard for the FAIR
exchange and archiving of camera trap data. *Remote Sensing in Ecology
and Conservation*.
[doi:10.1002/rse2.374](https://doi.org/10.1002/rse2.374)

## See also

[`pam_export_darwincore()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md),
[`pam_validate_datapackage()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)

## Examples

``` r
ex <- pam_example_project()
# the export reads the master table (Stage 1) and the cleaned events (Stage 4)
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))
out <- suppressMessages(pam_export_pamdp(ex$cfg, out_dir = file.path(ex$root, "pamdp")))
basename(unlist(out$files))
#> [1] "deployments.csv"  "media.csv"        "observations.csv" "datapackage.json"
out$rows
#>  deployments        media observations 
#>            2            6           10 
```
