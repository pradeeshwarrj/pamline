# Export detections as a Darwin Core occurrence table

Writes `occurrence.csv`, one row per observation, with Darwin Core
terms. It is the flat table that publishing tools for GBIF (such as an
IPT) map from. The rows are the same observations as in
[`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md),
so the two exports always agree.

## Usage

``` r
pam_export_darwincore(
  cfg,
  run_id = cfg$birdnet$run_id,
  out_dir = file.path(cfg$paths$outputs, "darwincore"),
  use_validation = TRUE,
  qc_only = FALSE,
  file_public = pam_or(cfg$export$file_public, FALSE),
  media_url = cfg$export$media_url,
  classified_by = "BirdNET",
  license = cfg$export$license
)
```

## Arguments

- cfg:

  A `pam_config` object.

- run_id:

  Detection run (sub-folder of paths\$detections).

- out_dir:

  Folder to write to. Defaults to `darwincore` in `paths$outputs`.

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

- license:

  Optional license name, for example `"CC-BY-4.0"`. Defaults to
  `export$license` in the config. Nothing is assumed when it is not
  given.

## Value

Invisibly, a list with the path of the file and its number of rows.

## Details

`basisOfRecord` is "MachineObservation" for classifier detections and
"HumanObservation" for events you judged correct in Stage 5, with
`identificationVerificationStatus` "unverified" or "verified by expert".
`eventID` is the deployment, `eventDate` the start of the sound (ISO
8601 with the project's UTC offset), and the coordinates are those of
the deployment. `associatedMedia` is filled only when `media_url` is
given or `file_public = TRUE`, because a private file path is not a
useful reference. Fields pamline does not know, such as `recordedBy` or
the coordinate uncertainty, are left out and not guessed.

This is the occurrence table only. A Darwin Core Archive for GBIF also
needs a `meta.xml` and metadata (`eml.xml`), which publishing tools
create.

## References

Wieczorek, J. et al. (2012). Darwin Core: an evolving
community-developed biodiversity data standard. *PLoS ONE* 7: e29715.
[doi:10.1371/journal.pone.0029715](https://doi.org/10.1371/journal.pone.0029715)

## See also

[`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)

## Examples

``` r
ex <- pam_example_project()
res <- suppressMessages(pam_scan_audio(ex$cfg))
proc <- suppressMessages(pam_process_detections(ex$cfg))
out <- suppressMessages(pam_export_darwincore(ex$cfg, out_dir = file.path(ex$root, "dwc")))
out$rows
#> [1] 10
head(data.table::fread(out$file)[, c("occurrenceID", "scientificName", "basisOfRecord")], 3)
#>    occurrenceID         scientificName      basisOfRecord
#>          <char>                 <char>             <char>
#> 1:    OBS000001       Ocyceros griseus MachineObservation
#> 2:    OBS000002 Psittacula columboides MachineObservation
#> 3:    OBS000003       Ocyceros griseus MachineObservation
```
