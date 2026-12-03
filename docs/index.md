# pamline

**End-to-end Passive Acoustic Monitoring workflow**

`pamline` takes you from raw field recordings to ecological useful
information — with a single config file and a handful of function calls.

`Workflow A (Species Detection & Occupancy)`: Run BirdNET, clean & merge
detections, perform stratified validation with Shiny, build daily site
occupancy matrices, and compile executive reports.

`Workflow B (Soundscape Analysis)`: Compute core acoustic indices (ACI,
ADI, AEve, Bio, H, M, NDSI) following Bradfer-Lawrence et al. (2019)
with 500 Hz low-stop filtering, 1-minute memory-safe sub-chunking,
24-hour diel profiles, and automated HTML diagnostic reports.

## Features

- **Raven Compass-style Standardization & Triage** for raw
  multi-recorder workflow (SongMeter, AudioMoth, SwiftOne)
- **Scan & QC** thousands of WAV files automatically
- **Batch BirdNET detection** with parallel workers and resume support
  (runs the Python `birdnet` package; no birdnetR needed)
- **Clean & merge** overlapping detections into events
- **Interactive validation** via Shiny app with precision metrics
- **Occupancy detection histories** (1/0 matrices per site per species;
  occasion length set in the config)
- **Species list for your study area** with BirdNET’s location model
  (latitude, longitude and season, as in the BirdNET Analyzer), used to
  keep only the species that can occur there when the detections are
  cleaned
- **Activity, richness and diversity** from the detections and the
  recording effort: species thresholds from validation, activity
  patterns by hour or season, Hill numbers, species accumulation
- **Input for occupancy and abundance models** (`unmarked`, `ubms`,
  `spOccupancy`): count histories for one or many species and seasons,
  with covariates and checks. pamline prepares the data; it does not fit
  the models
- **Standalone BirdNET training tool** (separate from the workflow):
  train your own classifier from R or in a point-and-click app, with
  per-class test results
- **Ecoacoustic Soundscape Indices** Dynamic computation of ACI, ADI,
  AEve, Bio, H, M, and NDSI.
- **Soundscape Visualizations & HTML Reports** 24-hour diel profiles,
  Day vs. Night comparisons, site covariate tables, and standalone HTML
  reports.

## Prerequisites

| Software | Version | Notes                                                    |
|----------|---------|----------------------------------------------------------|
| R        | ≥ 4.3   | 64-bit                                                   |
| uv       | latest  | Creates pamline’s private Python environment for BirdNET |
| FFmpeg   | any     | Required for audio clipping                              |

On Windows install uv with `winget install --id astral-sh.uv` (other
systems: see <https://docs.astral.sh/uv/>). pamline downloads the Python
version it needs, so no system Python is required.

Verify in R after installing pamline:

\
`R.version.string``           ``# ≥ 4.3`\
[`system`](https://rdrr.io/r/base/system.html)`(``"ffmpeg -version"``)``  ``# prints version`\
`pamline``::`[`pam_birdnet_doctor`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md)`(``)`

## Installation

\
`# Install devtools if needed`\
[`install.packages`](https://rdrr.io/r/utils/install.packages.html)`(``"devtools"``)`\
\
`# Install pamline`\
`devtools``::`[`install_github`](https://devtools.r-lib.org/reference/install-deprecated.html)`(``"pradeeshwarrj/pamline"``)`\
\
`# Create the Python environment BirdNET runs in (once; downloads TensorFlow, a few minutes)`\
`pamline``::`[`pam_birdnet_setup`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)`(``"inference"``)`\
`# Optional, only for the standalone model-training tool (see "Training a custom BirdNET classifier"):`\
`pamline``::`[`pam_birdnet_setup`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)`(``"training"``)`

## Try it without any data

[`pam_example_project()`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md)
builds a tiny synthetic project in a temporary folder: six short
recordings, a deployment sheet, a config and a small detections file.
You can see how the stages work before using your own recordings. It
needs no FFmpeg, Python or internet connection.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
\
`ex`` ``<-`` `[`pam_example_project`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md)`(``)``             ``# created in a temporary folder`\
`res`` ``<-`` `[`pam_scan_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)`(``ex``$``cfg``)``           ``# Stage 1: scan the recordings`\
`res``$``summary``$``overall``                     ``# files, grids, hours, QC results`\
\
`out`` ``<-`` `[`pam_process_detections`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)`(``ex``$``cfg``)``   ``# Stage 4: clean the example detections`\
`out``$``steps``                               ``# what each cleaning rule removed`\
\
`occ`` ``<-`` `[`pam_build_occupancy`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md)`(``ex``$``cfg``)``      ``# Stage 6: detection histories`\
`occ``$``histories``[[``1``]``]`\
\
`act`` ``<-`` `[`pam_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)`(``ex``$``cfg``)``             ``# activity by hour of the day`\
`rich`` ``<-`` `[`pam_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)`(``ex``$``cfg``)``            ``# richness and diversity per site`\
`rich``$``sites`

Open `ex$root` in your file browser to see what each stage wrote. Every
help page has an example built on this project, for instance
[`?pam_validation_draw`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
or `example("pam_scan_audio")`. To keep the sandbox, give it a folder:
`pam_example_project("C:/pamline_sandbox")`.

## Quick Start

### 1. Set up your project folder

``` R
MyProject/
├── data/
│   └── raw/                # Original recorder dumps (untouched)
│       ├── SongMeter/
│       ├── AudioMoth/
│       └── SwiftOne/
├── metadata/
│   └── deployments.csv     # one row per deployment
├── models/
│   └── custom_classifier/  # your .tflite model and _Labels.txt
└── config/
    └── config.yml          # your settings
```

pamline creates the other folders (`data/standardized/`,
`data/detections/`, `data/occupancy/`, `logs/`, `reports/` …) as the
stages run.

### 2. Create `metadata/deployments.csv`

One row per deployment. Columns are read by position, so keep this order
(dates as `dd-mm-yyyy`, times as `hh:mm`; write the grid exactly as it
appears in your audio file names, for example `G0059` or `TAMIN001`):

``` csv
deployment_id,recorder,grid,habitat,deployer,latitude,longitude,deploy_date,deploy_time,retrieve_date,retrieve_time
13,SW010,G0059,Rainforest,Asha,10.32,76.95,05-04-2026,18:30,08-04-2026,16:00
7,SW012,G0110,Tea plantation,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00
```

Any grid naming convention works, as long as `filenames$pattern` in the
config captures the same grid from the file names. Before Stage 1, run
`pam_check_deployment_sheet(cfg)`: it reports misordered, missing or
extra headers, grids that the pattern cannot match (and suggests a
pattern for your naming), date and time formats that differ from the
config, and other differences from the config template. `fix = TRUE`
writes a corrected copy.

### 3. Create `config/config.yml`

You only need to set what differs from the defaults; every setting you
leave out falls back to the template that ships with pamline.

``` yaml
paths:
  project_root: "E:/MyProject"          # all other paths are relative to this folder

filenames:
  pattern: "^(?<grid>G\\d{4})_(?<date>\\d{8})_(?<time>\\d{6})(_chunk\\d+)?\\.(flac|wav)$"
  timezone: "Asia/Kolkata"

birdnet:
  run_id: "run01"
  model_dir: "models/custom_classifier"   # folder with your .tflite and _Labels.txt
  classifier_name: "CustomClassifier"     # files: <name>.tflite and <name>_Labels.txt
  min_confidence: 0.3
  workers: null                           # null = half of the physical cores

occupancy:
  run_id: "run01"
  occasion_length_days: 1
```

`project_root` can be a full path, as above, or a path relative to the
folder that holds the config file: `".."` (the template’s default) means
the folder above `config/`. Relative paths are never read from your
working directory, and
[`pam_config_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)
always needs the path of the config file.

To see every setting, copy the full template and edit it:

\
[`file.copy`](https://rdrr.io/r/base/files.html)`(`[`system.file`](https://rdrr.io/r/base/system.file.html)`(``"extdata"``, ``"config_template.yml"``, package ``=`` ``"pamline"``)``,`\
`          ``"config/config.yml"``)`

### 4. Run the pipeline

Stage 00: Standardization & Data Triage (Raven Compass)

Raw multi-recorder dumps are often messy (mixed formats, voice memos,
field notes, inconsistent filenames). Stage 00 standardizes them without
modifying original raw files.

### Interactive Shiny App

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
`cfg`` ``<-`` `[`pam_config_read`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)`(``"E:/MyProject/config/config.yml"``)`\
[`pam_standardization_app`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md)`(``cfg``)``   ``# folders are filled in from the config`

The GUI provides three tabs:

- **Inspect** — Preview files, extract metadata, test filename regex

- **Convert** — Batch convert and organize into standardized folders

- **Log** — Live processing log

The validation
([`pam_validate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate.md))
and annotation
([`pam_annotate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_annotate.md))
apps share this look, with a light and dark mode.

### Headless Standardization R

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
`cfg`` ``<-`` `[`pam_config_read`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)`(``"E:/MyProject/config/config.yml"``)`\
\
[`pam_standardize`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)`(``cfg``)``     ``# raw -> data/standardized, memos and non-audio -> data/isolated`

#### What Stage 00 does:

- Extracts grid IDs and timestamps from SongMeter, AudioMoth, and
  SwiftOne filenames

- Isolates voice memos (\< 60 s), text logs, and unreadable files into
  data/isolated/

- Converts and renames audio into a uniform structure under
  data/standardized/G####/

- Leaves all original raw files untouched

## Workflow A: Detection & Occupancy Pipeline

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
`cfg`` ``<-`` `[`pam_config_read`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)`(``"E:/MyProject/config/config.yml"``)`\
\
`# Stage 00: Standardize raw recorder dumps (if not done via Shiny app)`\
[`pam_standardize`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)`(``cfg``)`\
\
`# Before Stage 1: check the deployment sheet against the config and file names`\
[`pam_check_deployment_sheet`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_deployment_sheet.md)`(``cfg``)`\
\
`# Stage 1: Scan audio and check deployments`\
[`pam_scan_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)`(``cfg``)`\
\
`# Stage 2 (optional): high-pass filter the QC-passed files`\
`# pam_filter_audio(cfg)`\
\
`# Stage 3: Run BirdNET detection (parallel, resumable)`\
[`pam_detect`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)`(``cfg``)`\
\
`# Stage 4: Clean, filter, and merge detections`\
[`pam_process_detections`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)`(``cfg``)`\
\
`# Stage 5: Validate a sample of detections`\
[`pam_validation_draw`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)`(``cfg``)`\
[`pam_validation_export`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_export.md)`(``cfg``)`\
`pam_validation_app``(``cfg``)``          ``# opens Shiny app in browser`\
\
`# After closing the app:`\
`val``  ``<-`` `[`pam_validation_import`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_import.md)`(``cfg``)`\
`pool`` ``<-`` `[`pam_validation_pool`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md)`(``cfg``)`\
[`pam_validation_metrics`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_metrics.md)`(``val``, ``pool``, bands ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``0.5``, ``0.6``, ``0.7``, ``0.8``, ``0.9``)``)`\
\
`# Stage 5c (optional): logistic regression of correct/incorrect on the score;`\
`# the score at which a detection is correct with probability 0.9, per species`\
`cal`` ``<-`` `[`pam_calibrate`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)`(``cfg``, target ``=`` ``0.9``)`\
`cal``$``thresholds``                          ``# includes model status, AUC and review counts`\
[`pam_plot_calibration`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_calibration.md)`(``cal``)`\
[`pam_calibrated_probability`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrated_probability.md)`(``cal``, ``detections``)``   ``# probability each detection is correct`\
\
`# Stage 5b (optional): ground-truth segments to estimate recall`\
`# pam_recall_draw(cfg); pam_recall_export(cfg)`\
\
`# Stage 6: Build occupancy detection histories`\
[`pam_build_occupancy`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md)`(``cfg``)`\
\
`# Stage 7: Input for occupancy and abundance models (you fit them yourself)`\
`hist`` ``<-`` `[`pam_count_history`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md)`(``cfg``, species ``=`` ``"Gracula indica"``)`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``, binary ``=`` ``TRUE``)``   ``# y, siteCovs, obsCovs`\
\
`# Stage 8: Generate species detection reports`\
[`pam_report`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)`(``cfg``)`\
\
`# Share the results: pamDP tables + datapackage.json, and a Darwin Core occurrence table`\
[`pam_export_pamdp`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)`(``cfg``, license ``=`` ``"CC-BY-4.0"``)`\
[`pam_export_darwincore`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md)`(``cfg``, archive ``=`` ``TRUE``, contributors ``=`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(``title ``=`` ``"Asha Nair"``, email ``=`` ``"asha@example.org"``)``)`\
[`pam_validate_datapackage`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)`(`[`file.path`](https://rdrr.io/r/base/file.path.html)`(``cfg``$``paths``$``outputs``, ``"pamdp"``)``)`

## Workflow B: Soundscape Analysis Pipeline

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
`cfg`` ``<-`` `[`pam_config_read`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)`(``"E:/MyProject/config/config.yml"``)`\
\
`# Stage 00: Standardize raw recorder dumps`\
[`pam_standardize`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)`(``cfg``)`\
\
`# Before Stage 1: check the deployment sheet against the config and file names`\
[`pam_check_deployment_sheet`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_deployment_sheet.md)`(``cfg``)`\
\
`# Stage 1: Scan audio and check deployments`\
[`pam_scan_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)`(``cfg``)`\
\
`# Stage 2b: Calculate soundscape indices (ACI, Bio, NDSI, etc.)`\
`sc_results`` ``<-`` `[`pam_soundscape_run`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run.md)`(``cfg``)`\
\
`# Stage 2c: Generate 24-hour diel plots, Day/Night comparisons & HTML Report`\
`vis_results`` ``<-`` `[`pam_soundscape_run_vis`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run_vis.md)`(``cfg``)`

## Beyond occupancy: activity, richness and model input

The cleaned detections can answer more than occupancy questions. These
functions use the recording effort, so sites and periods recorded for
different lengths of time can be compared. pamline prepares the input
for occupancy and abundance models but does not fit them: use
`unmarked`, `ubms`, `spOccupancy` or any other package.

\
`# One confidence threshold per species, from the Stage 5 validation`\
`thr`` ``<-`` `[`pam_species_thresholds`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)`(``cfg``, write ``=`` ``TRUE``)`\
`# or from the logistic calibration of Stage 5c`\
`thr`` ``<-`` `[`pam_species_thresholds`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)`(``cfg``, method ``=`` ``"logistic"``, target ``=`` ``0.9``, write ``=`` ``TRUE``)`\
\
`# Activity: detections per recorded hour, by hour of day, day, week or month`\
`act`` ``<-`` `[`pam_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)`(``cfg``, by ``=`` ``"hour"``)`\
[`pam_plot_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)`(``act``)``                  ``# smooth kernel density curve over the 24 hours`\
[`pam_activity_density`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md)`(``act``)``               ``# the curve as a table (also in the Excel report)`\
\
`# Heatmap of detections by date (x) and hour (y); gray = not recorded`\
`grid`` ``<-`` `[`pam_activity_grid`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md)`(``cfg``, hours ``=`` ``0``:``23``, min_date ``=`` ``"2026-04-01"``)`\
[`pam_plot_heatmap`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md)`(``grid``, species ``=`` ``"Gracula indica"``)`\
\
`# Richness, Hill numbers, species accumulation and the Chao2 estimate`\
`rich`` ``<-`` `[`pam_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)`(``cfg``)`\
`rich``$``sites`\
[`pam_plot_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_richness.md)`(``rich``)`\
\
`# Input for occupancy and abundance models (one species, or many, and seasons)`\
`hist`` ``<-`` `[`pam_count_history`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md)`(``cfg``, species ``=`` ``"Gracula indica"``)`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``, binary ``=`` ``TRUE``)``    ``# y, siteCovs, obsCovs`\
[`pam_check_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_model_input.md)`(``x``)`\
`umf`` ``<-`` ``unmarked``::`[`unmarkedFrameOccu`](https://ecoverseR.github.io/unmarked/reference/unmarkedFrameOccu.html)`(``y ``=`` ``x``$``y``, siteCovs ``=`` ``x``$``siteCovs``, obsCovs ``=`` ``x``$``obsCovs``)`

Occasions follow `occupancy.occasion_length_days` in the config. See the
guide
([`vignette("pamline-guide")`](https://pradeeshwarrj.github.io/pamline/articles/pamline-guide.md))
for several species, several seasons and the details of each function.

## Pipeline Stages

| Workflow | Stage | Function | What it does |
|----|----|----|----|
| Both | 00 | [`pam_standardize()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md) / [`pam_standardization_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md) | Raven Compass-style triage: metadata extraction, memo isolation (\<60s), non-audio log separation, FLAC/WAV standardization |
| Both | 1 | [`pam_check_deployment_sheet()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_deployment_sheet.md) | Checks `deployments.csv` against the config, the template and the audio file names: header order, missing or extra columns, grid names the filename pattern cannot match (with a suggested pattern), date/time formats, coordinates, duplicates and overlaps; `fix = TRUE` writes a corrected copy |
| Both | 1 | [`pam_scan_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md) | Inventories audio files, runs the deployment sheet check, matches to deployments, flags QC issues |
| Both | 2 | [`pam_filter_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_filter_audio.md) | High-pass filter on the QC checked files; can be customized |
| B | 2b | [`pam_soundscape_run()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run.md) | Computes soundscape indices per 10-min window with 500Hz high-pass filter |
| B | 2c | [`pam_soundscape_run_vis()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run_vis.md) | Plots 24-hour diel profiles, Day/Night comparisons, and generates HTML report |
| A | 3 | [`pam_detect()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md) | Runs BirdNET on all files in parallel batches; resumable |
| A | 4 | [`pam_process_detections()`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md) | Filters by confidence, deployment window, species; merges overlapping windows |
| A | 5 | [`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md) | Draws a stratified random sample for manual review |
| A | 5 | [`pam_validation_export()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_export.md) | Cuts short WAV clips around each sampled detection |
| A | 5 | `pam_validation_app()` | Shiny app to listen and confirm/reject species |
| A | 5 | [`pam_validation_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_metrics.md) | Computes precision by species and confidence band |
| A | 5c | [`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md) / [`pam_plot_calibration()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_calibration.md) | Logistic regression of the reviewed verdicts on the score; the score with a chosen probability of being correct, per species |
| A | 5b | [`pam_recall_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_draw.md) / [`pam_recall_export()`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_export.md) / [`pam_recall_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_metrics.md) | Optional ground-truth segments to estimate recall |
| A | 6 | [`pam_build_occupancy()`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md) | Builds detection matrices (occasion length from the config), effort, and site covariates |
| A | 7 | [`pam_count_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md) / [`pam_count_histories()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_histories.md) | Counts of one or many species by site and occasion, with effort and covariates |
| A | 7 | [`pam_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md) / [`pam_define_seasons()`](https://pradeeshwarrj.github.io/pamline/reference/pam_define_seasons.md) / [`pam_check_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_model_input.md) | Input for `unmarked`, `ubms` or `spOccupancy`, for one or many species and seasons, checked before fitting |
| A | Eco | [`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md) | Species expected at your study area (latitude, longitude, months) from BirdNET’s location model; set `processing: species_list_file` to keep only them in Stage 4 |
| A | Eco | [`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md) | One confidence threshold per species from the validation |
| A | Eco | [`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md) / [`pam_richness()`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md) | Activity patterns (hourly, with smooth kernel density curves) and species richness and diversity from the detections |
| A | Eco | [`pam_activity_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md) / [`pam_plot_heatmap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md) | Detections per recorded hour by date and hour, drawn as a heatmap (similar to `birdnet_heatmap()` in birdnetTools) |
| A | 8 | [`pam_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md) | Generates HTML, PDF and Excel reports, including richness and activity |
| A | Export | [`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md) / [`pam_export_darwincore()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md) | Writes the detections in the pamDP layout (deployments, media, observations and `datapackage.json`) and as a Darwin Core occurrence table, for sharing and for GBIF publishing tools |

> **Note:** All stage functions take `cfg` as their primary argument.
> The run_id is read from the config file. Stage 00 can also be run
> interactively via
> [`pam_standardization_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md).

## Training a custom BirdNET classifier (standalone tool)

Training your own classifier is **separate from the workflow**: it is
not a pipeline stage, no stage function calls it, and the workflow runs
without it. Use it when you need a `.tflite` model to give to Stage 3.

\
`# Once: the training environment (downloads BirdNET-Analyzer and TensorFlow)`\
`pamline``::`[`pam_birdnet_setup`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)`(``"training"``)`\
\
`# Point-and-click app, laid out like the BirdNET-Analyzer GUI training tab`\
`pamline``::`[`pam_train_app`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)`(``)`\
\
`# Or from code`\
`pamline``::`[`pam_birdnet_train_prepare`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)`(``"E:/clips"``)``            ``# check the training folder`\
`res`` ``<-`` ``pamline``::`[`pam_birdnet_train`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)`(``"E:/clips"``, ``"E:/models/MyModel"``,`\
`                                  test_data ``=`` ``"E:/clips_test"``)`\
`res``$``evaluation``$``classes``                                     ``# precision, recall, F1, AUPRC, AUROC per class`

It runs BirdNET-Analyzer’s own `birdnet-train` (version 2.4.0), so
results match the Analyzer GUI, and it works on Windows without WSL or a
GPU. The app shows live progress and learning curves, per-class test
results, earlier runs, a light and dark theme, and the `birdnet:` config
lines for the new model. To use the model, set `birdnet$model_dir` and
`birdnet$classifier_name` in your config.

## Outputs

``` R
MyProject/
├── data/
│   ├── raw/                         # Original recorder dumps (never modified)
│   ├── standardized/                # Standardized audio (from Stage 00)
│   │   ├── G0059/
│   │   └── G0110/
│   ├── isolated/                    # Memos, logs, corrupt files (from Stage 00)
│   ├── filtered/                    # Only if you run the optional filter (Stage 2)
│   ├── soundscape/run01/
│   │   ├── soundscape_raw.csv
│   │   ├── soundscape_hourly.csv
│   │   ├── soundscape_diel_summary.csv
│   │   ├── soundscape_site_covariates.csv
│   │   ├── plots/
│   │   │   ├── diel_hourly_aci.png
│   │   │   └── diel_phase_aci.png
│   │   └── reports/
│   │       └── Soundscape_Report_run01.html
│   ├── detections/run01/
│   │   ├── batches/
│   │   ├── processed/
│   │   └── validation/              # Sampled events, clips and your verdicts (Stage 5)
│   ├── validation/ground_truth/     # Recall segments (Stage 5b)
│   └── occupancy/run01/
│       ├── detection_matrices/
│       ├── effort.csv
│       ├── site_covariates.csv
│       └── occupancy_summary.csv
├── metadata/
│   ├── audio_headers.csv
│   └── audio_master.csv             # Every recording with deployment match and QC flags
├── outputs/
│   ├── deployment_check.csv         # Deployment sheet checkpoint (pam_check_deployment_sheet)
│   ├── deployment_issues.csv
│   └── audio_summary_per_grid.csv
├── reports/
└── logs/
```

## Configuration Reference

The most-used settings and their defaults (the full list is in the
template, see step 3 above).

| Section | Key | Default | Description |
|----|----|----|----|
| `filenames` | `timezone` | `"Asia/Kolkata"` | Timezone for filename date-times and deployment dates |
| `filenames` | `pattern` | `G` + 4 digits, `_YYYYMMDD_HHMMSS` | Regex with named groups `grid`, `date`, `time`; the `grid` group must match every grid in the deployment sheet |
| `deployments` | `grid_prefix` | `"G"` | Bare numbers in the sheet are padded and prefixed (`59` becomes `G0059`); other grids (`TAMIN001`, `SITE-A12`) are used as written. `null` uses every grid as written |
| `deployments` | `strict_check` | `false` | `true` stops [`pam_scan_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md) when the deployment sheet check finds errors |
| `standardization` | `min_duration_s` | 60 | Files shorter than this are isolated as memos |
| `standardization` | `target_format` | `"flac"` | Output audio format (`flac` or `wav`) |
| `birdnet` | `run_id` | `"run01"` | Name of this detection run |
| `birdnet` | `input` | `"standardized"` | Audio to scan: `"standardized"` or `"filtered"` |
| `birdnet` | `model_dir` | `"models/custom_classifier"` | Folder with your `.tflite` model and `_Labels.txt` |
| `birdnet` | `classifier_name` | `"CustomClassifier"` | Model file name without `.tflite` |
| `birdnet` | `workers` | `null` | Worker processes; `null` = half of the physical cores |
| `birdnet` | `min_confidence` | 0.3 | Minimum BirdNET score to keep |
| `birdnet` | `chunk_size` | 100 | Files per batch; progress is saved after each batch |
| `processing` | `min_confidence` | 0.5 | Minimum confidence kept after processing |
| `processing` | `merge_gap_s` | 3 | Gap (seconds) for merging overlapping detections |
| `processing` | `drop_outside_deployment` | `true` | Remove detections outside deployment windows |
| `processing` | `species_thresholds_file` | `null` | CSV with `scientific_name` and `threshold`; see [`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md) |
| `processing` | `species_list_file` | `null` | Species to keep: a CSV with `scientific_name`, or one name per line; see [`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md) |
| `occupancy` | `occasion_length_days` | 1 | Days per occasion; also the default time bin of the Stage 7 and ecological functions |
| `occupancy` | `min_effort_hours` | 2 | Minimum recording hours in an occasion for it to count as surveyed |
| `occupancy` | `min_detections` | 10 | Minimum total detections to include a species |

## Resumability

If
[`pam_detect()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)
is interrupted (power loss, crash, etc.), simply run it again. It checks
for completed batches and picks up where it left off.

## Citing BirdNET and pamline

pamline runs BirdNET but does not include it. If you use pamline with
BirdNET, please cite the BirdNET paper:

> Kahl, S., Wood, C. M., Eibl, M. and Klinck, H. (2021). BirdNET: A deep
> learning solution for avian diversity monitoring. *Ecological
> Informatics*, 61, 101236.
> <https://doi.org/10.1016/j.ecoinf.2021.101236>

The BirdNET models and the BirdNET-Analyzer are licensed by their
authors (research and educational use is non-commercial and free; check
each model’s license before other uses). To cite pamline itself, run
`citation("pamline")`.

## License

MIT
