# Generate PAM workflow reports

Gathers outputs from all completed stages and renders summary reports in
HTML, PDF and/or Excel format.

## Usage

``` r
pam_report(
  cfg,
  run_id = cfg$birdnet$run_id,
  formats = cfg$report$formats,
  output_dir = cfg$paths$reports,
  force = FALSE,
  sections = NULL,
  top_n = NULL,
  species = NULL,
  clips = NULL
)
```

## Arguments

- cfg:

  A list from `pam_config_read`.

- run_id:

  Character. The detection run to report on. Defaults to
  `cfg$birdnet$run_id`.

- formats:

  Character vector. One or more of `"html"`, `"pdf"`, `"excel"`.
  Defaults to `cfg$report$formats`.

- output_dir:

  Character. Directory for the output files. Defaults to
  `cfg$paths$reports`.

- force:

  Logical. Overwrite existing reports? Default FALSE.

- sections:

  Character vector. Sections to include, any of `"findings"`,
  `"effort"`, `"species"`, `"sites"`, `"activity"`, `"reliability"`,
  `"occupancy"`, `"soundscape"` and `"methods"`. Defaults to
  `cfg$report$sections`, or all of them.

- top_n:

  Number of species in the figures, and of rows shown at first in the
  long tables. Defaults to `cfg$report$top_n`, or 12.

- species:

  Optional species (scientific or common names) to restrict the tables
  and figures per species to. Defaults to `cfg$report$species`, or all
  species.

- clips:

  Logical. Show a spectrogram, with its sound, of one clip of the six
  most detected species in the HTML report? Defaults to
  `cfg$report$clips`, or `TRUE`.

## Value

Invisibly, a character vector of generated file paths.

## Details

HTML and PDF are rendered from an R Markdown template using
[`rmarkdown::render`](https://pkgs.rstudio.com/rmarkdown/reference/render.html).
PDF requires a LaTeX installation (e.g.
[`tinytex::install_tinytex()`](https://rdrr.io/pkg/tinytex/man/install_tinytex.html)).
If PDF rendering fails, a warning is issued and the other formats are
still produced.

The HTML report is one file that needs no internet connection. It opens
with key findings: sentences made only from the numbers of the run. Then
come the recording effort with the data quality checks and the cleaning
steps, the species, the sites with their richness, the activity over the
day and by week, how reliable the detections are (weighted precision,
calibration, what still needs review), naive occupancy, the acoustic
indices when
[`pam_soundscape_run()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run.md)
was used, and the settings of the run. A section without data is left
out and named at the end with the reason.

Excel output is a workbook with a cover sheet, the key findings, the
settings, one row per species with everything known about it, and one
sheet for every other table; it is made with `openxlsx`.

## Examples

``` r
# \donttest{
if (requireNamespace("rmarkdown", quietly = TRUE) && rmarkdown::pandoc_available()) {
  ex <- pam_example_project()
  res <- suppressMessages(pam_scan_audio(ex$cfg))
  proc <- suppressMessages(pam_process_detections(ex$cfg))
  occ <- suppressMessages(pam_build_occupancy(ex$cfg))
  files <- suppressMessages(pam_report(ex$cfg, formats = "html"))
  basename(files)
}
#> [1] "report_run01.html"
# }
```
