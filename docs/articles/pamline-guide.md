# PAM Workflow Guide

## 1. What Is `pamline`?

`pamline` is an R package that automates the pipeline for **passive
acoustic monitoring (PAM)** of birds (or any vocalizing animal). You
point it at a folder of field recordings and a spreadsheet of deployment
dates, and it can:

1.  Standardize raw recorder dumps into one clean folder structure
    (Stage 0)
2.  Read and quality-check every audio file and match it to its
    deployment (Stage 1)
3.  Optionally filter out low-frequency noise (Stage 2)
4.  Run a custom BirdNET classifier to detect species (Stage 3)
5.  Clean the raw detections: remove false positives, merge overlapping
    calls (Stage 4)
6.  Let you validate detector accuracy (precision, Stage 5) and estimate
    recall against annotated ground truth (Stage 5b)
7.  Build occupancy detection histories ready for statistical modeling
    (Stage 6)
8.  Generate HTML, PDF and Excel reports (Stage 8)

A second, independent workflow computes **soundscape indices** (ACI,
ADI, AEve, Bio, H, M, NDSI) with diel plots and an HTML report (Stages
2b and 2c). Training your own BirdNET classifier is a separate,
standalone tool (see the appendix).

Everything is **resumable** (if it crashes, it picks up where it left
off), **reproducible** (one config file controls the settings), and
**robust** (one bad file never kills the whole run).

------------------------------------------------------------------------

## 2. Who Is It For?

- **Ecologists** running acoustic surveys with autonomous recording
  units (ARUs)
- **Conservation biologists** monitoring bird communities across sites
- **Graduate students** who need a repeatable pipeline from raw
  recordings to occupancy models
- **Anyone** with a folder of `.wav` or `.flac` files and a deployment
  spreadsheet

You need basic familiarity with R and RStudio. No Python or command-line
experience is required: the package sets up and runs its own private
Python environment for BirdNET.

------------------------------------------------------------------------

## 3. What You Need Before Starting

### Hardware

- A Windows, Mac, or Linux computer (tested on Windows 11)
- At least 16 GB RAM (32 GB recommended for large datasets)
- Enough disk space for your recordings plus filtered copies (if
  filtering)
- BirdNET runs on the CPU. There is no GPU support on native Windows.

### Software

- **R** (\>= 4.3) and **RStudio**
- **FFmpeg** (free audio tool), needed for the filter stage and for
  exporting validation clips and spectrograms: `winget install ffmpeg`
  on Windows, `brew install ffmpeg` on Mac
- **uv** (creates the Python environment BirdNET runs in):
  `winget install --id astral-sh.uv` on Windows, see
  <https://docs.astral.sh/uv/> for other systems
- A **custom BirdNET classifier** (a `.tflite` model file and a
  `_Labels.txt` file). If you do not have one, the standalone training
  tool can make it (see the appendix).

### Data

- **Audio files**: `.wav` or `.flac` files, organized in subfolders (one
  folder per site/grid) and named with a consistent pattern such as
  `G0059_20260410_081553.wav` (grid, date, time). If your recorders name
  files differently, Stage 0 can rename and sort them for you.
- **Deployment spreadsheet**: a CSV with one row per deployment (see
  section 5.2).

------------------------------------------------------------------------

## 4. Installation

\
`# Install devtools if you don't have it`\
[`install.packages`](https://rdrr.io/r/utils/install.packages.html)`(``"devtools"``)`\
\
`# Install pamline from GitHub`\
`devtools``::`[`install_github`](https://devtools.r-lib.org/reference/install-deprecated.html)`(``"pradeeshwarrj/pamline"``)`\
\
`# Install additional suggested packages as needed`\
[`install.packages`](https://rdrr.io/r/utils/install.packages.html)`(`[`c`](https://rdrr.io/r/base/c.html)`(``"rmarkdown"``, ``"openxlsx"``, ``"tinytex"``)``)`\
`tinytex``::`[`install_tinytex`](https://rdrr.io/pkg/tinytex/man/install_tinytex.html)`(``)``  ``# only if you want PDF reports`\
\
`# Create the Python environment BirdNET runs in (once; downloads TensorFlow, a few minutes)`\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
[`pam_birdnet_setup`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)`(``"inference"``)`\
[`pam_birdnet_doctor`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md)`(``)``        ``# checks everything is in place`

### Try it with the example project

Before using your own recordings, you can try the stages on a tiny
synthetic project.
[`pam_example_project()`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md)
builds one in a temporary folder (six short recordings, a deployment
sheet, a config and a small detections file) and needs no FFmpeg, Python
or internet connection.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
\
`ex`` ``<-`` `[`pam_example_project`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md)`(``)``             ``# created in a temporary folder`\
`res`` ``<-`` `[`pam_scan_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)`(``ex``$``cfg``)``           ``# Stage 1: scan the recordings`\
`res``$``summary``$``overall`\
\
`out`` ``<-`` `[`pam_process_detections`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)`(``ex``$``cfg``)``   ``# Stage 4: clean the example detections`\
`out``$``steps`\
\
`act`` ``<-`` `[`pam_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)`(``ex``$``cfg``)``             ``# activity by hour of day`\
`rich`` ``<-`` `[`pam_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)`(``ex``$``cfg``)``            ``# richness and diversity per site`\
`rich``$``sites`

`ex$root` is the project folder, so you can see what each stage writes.
Every help page has an example that uses this project (try
[`?pam_scan_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)).

------------------------------------------------------------------------

## 5. Project Setup

### 5.1 Create a project folder

Create a folder on your computer to hold all inputs and outputs. pamline
creates the other folders (`data/standardized/`, `data/detections/`,
`data/occupancy/`, `logs/`, `reports/`, …) as the stages run:

    E:/my_pam_project/
    ├── data/
    │   └── raw/                   <- recorder dumps, untouched (Stage 0 input)
    ├── metadata/
    │   └── deployments.csv        <- your deployment spreadsheet
    ├── models/
    │   └── custom_classifier/     <- your .tflite model and _Labels.txt
    └── config/
        └── config.yml             <- your settings file

If your recordings are already named `G0059_20260410_081553.wav` and
sorted into one folder per grid, put them in `data/standardized/G0059/`
and skip Stage 0.

### 5.2 Create the deployment spreadsheet

One row per deployment. Columns are read **by position**, so keep this
order. Give dates as `dd-mm-yyyy` and times as `hh:mm`, and the grid as
a number (`59` becomes the grid `G0059`):

``` csv
deployment_id,recorder,grid,habitat,deployer,latitude,longitude,deploy_date,deploy_time,retrieve_date,retrieve_time
13,SW010,59,Rainforest,Asha,10.32,76.95,05-04-2026,18:30,08-04-2026,16:00
7,SW012,110,Tea plantation,Ravi,10.35,76.98,01-04-2026,06:00,10-04-2026,18:00
```

[`pam_scan_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)
reports problems it finds in this sheet (a missing recovery date,
overlapping deployments of one grid, and so on) in
`outputs/deployment_issues.csv`.

### 5.3 Create the config file

Create `config/config.yml`. You only need to set what differs from the
defaults: every setting you leave out falls back to the template that
ships with pamline. A minimal example:

``` yaml
paths:
  project_root: "E:/my_pam_project"      # all other paths are relative to this folder

filenames:
  timezone: "Asia/Kolkata"               # timezone of the file names and deployment dates

birdnet:
  run_id: "run01"
  model_dir: "models/custom_classifier"
  classifier_name: "CustomClassifier"    # files: <name>.tflite and <name>_Labels.txt
  min_confidence: 0.3
  workers: null                          # null = half of the physical cores

processing:
  min_confidence: 0.5

occupancy:
  run_id: "run01"
  occasion_length_days: 1
  min_effort_hours: 2
  min_detections: 10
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

**Key settings:**

| Setting | Meaning |
|----|----|
| `paths.project_root` | Top-level project folder: a full path, or relative to the folder holding the config file |
| `filenames.timezone` | Timezone of file names and deployment dates |
| `birdnet.model_dir` | Folder with your custom BirdNET model |
| `birdnet.classifier_name` | Model file name without `.tflite` |
| `birdnet.input` | `"standardized"` (default) or `"filtered"` audio |
| `birdnet.run_id` | Name of this detection run |
| `birdnet.workers` | Worker processes for BirdNET; `null` = half the physical cores |
| `birdnet.min_confidence` | Lowest BirdNET score kept (0.3 by default) |
| `processing.min_confidence` | Confidence cut applied when cleaning (0.5 by default) |
| `processing.species_thresholds_file` | CSV of per-species thresholds (see [`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)) |
| `processing.species_list_file` | Species to keep: a CSV with `scientific_name` or one name per line (see [`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)) |
| `occupancy.occasion_length_days` | Days per occasion; also the default time bin of the Stage 7 and ecological functions |
| `occupancy.min_effort_hours` | Min recording hours in an occasion for it to count as surveyed |
| `occupancy.min_detections` | Min detections for a species to get a history |

------------------------------------------------------------------------

## 6. The Workflow: Stage by Stage

All stage functions take the configuration as their first argument. The
detection run is named by `birdnet$run_id` in the config; the functions
that work on a run take an optional `run_id` argument that defaults to
that value.

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
`cfg`` ``<-`` `[`pam_config_read`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)`(``"E:/my_pam_project/config/config.yml"``)`

### Stage 0: Standardize Raw Recordings (Optional)

Raw recorder dumps are often messy: mixed formats, voice memos, field
notes, inconsistent file names. Stage 0 sorts them into one clean
structure and never changes the originals. It reads grid and time from
the file names, converts audio to FLAC or WAV at a common sample rate,
and sets voice memos (shorter than 60 s), non-audio files and unreadable
files aside in `data/isolated/`.

\
[`pam_standardization_app`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md)`(``cfg``)``   ``# point-and-click: Inspect, Convert and Log tabs`\
\
`# or from code; dry_run = TRUE only plans what would happen`\
`plan`` ``<-`` `[`pam_standardize`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)`(``cfg``, dry_run ``=`` ``TRUE``)`\
[`table`](https://rdrr.io/r/base/table.html)`(``plan``$``action``)`\
[`pam_standardize`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)`(``cfg``)`

**Outputs:** `data/standardized/G0059/...`, `data/isolated/`, and
`standardization_log.csv`.

------------------------------------------------------------------------

### Stage 1: Scan Audio and Quality Control

Reads every `.wav` and `.flac` header, parses file names, matches
recordings to deployments, and flags quality issues (truncated files,
gaps, duplicates, recordings outside any deployment).

\
`res`` ``<-`` `[`pam_scan_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)`(``cfg``)`\
`res``$``summary``$``overall`

**Outputs:** `metadata/audio_master.csv`,
`outputs/audio_summary_per_grid.csv`, `outputs/deployment_issues.csv`.
Header reading is cached, so a re-run only reads new files.

------------------------------------------------------------------------

### Stage 2: High-Pass Filter (Optional)

Applies a Butterworth high-pass filter via FFmpeg. Writes filtered
copies to a separate folder; originals are never modified. Skip it if
your classifier was trained on unfiltered audio. To detect on the
filtered copies, set `birdnet.input: "filtered"`.

\
[`pam_filter_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_filter_audio.md)`(``cfg``)`

**Outputs:** `data/filtered/` (mirrored folder tree). Resumable.

------------------------------------------------------------------------

### Stage 3: BirdNET Detection

Runs your custom classifier on every QC-passed recording, using several
worker processes. Resumable: if it crashes or you press Esc, rerunning
picks up where it stopped. BirdNET runs on the CPU in pamline’s own
Python environment (created once with `pam_birdnet_setup("inference")`).

**Getting a model.**
[`pam_birdnet_download()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)
fetches a BirdNET model into `birdnet.model_dir` (or any folder you give
as `dest`). `dry_run = TRUE` shows the plan and the size first, and
[`pam_birdnet_models()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_models.md)
lists the choices.

\
[`pam_birdnet_models`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_models.md)`(``)``                       ``# what can be downloaded`\
\
`# BirdNET+ V3.0 preview 3.1 (global, 11K species): a custom classifier.`\
`# Downloads the model and labels from Zenodo and checks the checksum.`\
[`pam_birdnet_download`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)`(``"birdnet_v3.0"``, cfg ``=`` ``cfg``)``        ``# "fp16_pruned" (70 MB)`\
`# then, in config.yml:  birdnet: classifier_name: "<the name it prints>"`\
\
`# BirdNET v2.4 (global, stock model): downloaded by the birdnet Python package`\
[`pam_birdnet_download`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)`(``"birdnet_v2.4"``, cfg ``=`` ``cfg``)``        ``# "fp32"`\
`# then, in config.yml:  birdnet: model: "birdnet_v2.4"`

With `birdnet.model: "custom"` (the default) Stage 3 uses
`classifier_name` in `model_dir`, which is also how a classifier you
trained yourself or BirdNET+ V3.0 is used. With
`birdnet.model: "birdnet_v2.4"` it uses the stock v2.4 model, with
`birdnet.precision` (`fp32`, `fp16` or `int8`) and `birdnet.lang` for
the species names. `pam_birdnet_doctor(cfg = cfg)` checks that the
configured model is in place.

\
[`pam_detect`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)`(``cfg``)`\
\
`# Quick test on a subset, in a separate run:`\
`cfg_test`` ``<-`` ``cfg`\
`cfg_test``$``birdnet``$``run_id`` ``<-`` ``"test"`\
[`pam_detect`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)`(``cfg_test``, sample_n ``=`` ``20``, seed ``=`` ``42``)`

**How many workers?** Each worker holds its own copy of the model, so
more workers use more memory and cores. Keep `birdnet.workers` below
your physical core count so the computer stays usable. To measure what
is fastest on your machine and estimate the time for your whole archive:

\
[`pam_birdnet_benchmark`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_benchmark.md)`(``cfg``, workers ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``2``, ``4``, ``8``)``, n_files ``=`` ``8``)`

If a run is interrupted and Python worker processes are left behind,
[`pam_birdnet_cleanup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_cleanup.md)
stops them.

**Outputs:** `data/detections/run01/batches/batch_*.csv`,
`file_results.csv`, `done.txt` (the checkpoint) and `run_settings_*.yml`
(the settings and BirdNET version used). `pam_assemble_detections(cfg)`
combines the batches into `detections.csv`; Stage 4 does this for you.

------------------------------------------------------------------------

### Stage 4: Clean Detections

Applies the rules in a fixed order: invalid values, files not in the
master table, windows past the end of a recording, outside the
deployment, species whitelist and blacklist, date range, species season,
confidence threshold (global or per species), and finally merges
overlapping windows into events. Every removed detection is kept with
the reason.

\
`result`` ``<-`` `[`pam_process_detections`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)`(``cfg``)`\
`result``$``steps``                 ``# what each rule removed`\
[`head`](https://rdrr.io/r/utils/head.html)`(``result``$``removed``)`

**Outputs:** `data/detections/run01/processed/detections_clean.csv`,
`removed_detections.csv`, `processing_steps.csv`.

**Species list for your study area.** BirdNET can name thousands of
species, many of which cannot occur where you recorded.
[`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)
uses BirdNET’s location model, the one the BirdNET Analyzer uses for its
species list, to list the species expected at a place and time of year.
The first call downloads the location model (about 46 MB) once.

\
`# the places are the deployments of your sheet; whole year, threshold 0.03`\
`sp`` ``<-`` `[`pam_species_list`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)`(``cfg``, write ``=`` ``TRUE``)``   ``# writes metadata/species_list.csv`\
`# or one typed place and the months of the survey`\
`sp`` ``<-`` `[`pam_species_list`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)`(``latitude ``=`` ``10.4``, longitude ``=`` ``77.0``, months ``=`` ``3``:``5``)`\
[`head`](https://rdrr.io/r/utils/head.html)`(``sp``)``   ``# scientific_name, common_name, probability, n_points`

Check the list against what you know of the area; it is an estimate, not
a checklist. Then keep only these species in Stage 4 by setting

``` yaml
processing:
  species_list_file: "metadata/species_list.csv"
```

A species on this list or on `species_whitelist` is kept; the others are
removed with the reason “species not on whitelist”. The file can be
edited (delete or add rows) or be a plain text file with one name per
line. The location model knows the species of BirdNET v2.4: with a
custom classifier or BirdNET+ V3.0, check that your species names are on
the list.

The list can differ a little from the one the BirdNET Analyzer makes for
the same place, week and threshold. pamline uses the full-precision copy
of the location model and the Analyzer a half-precision copy, so species
whose chance is close to the threshold (within about 0.005) can be on
one list and not the other. In a test at one place the Analyzer listed
272 species and
[`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)
the same 272 plus 5 borderline ones; at other places a borderline
species can also be missing from the pamline list but on the Analyzer’s.

------------------------------------------------------------------------

### Stage 5: Validation (Precision)

Draws a sample of detected events, exports a clip and spectrogram for
each, opens a Shiny app for you to review them, and calculates precision
per species and confidence band. The sample can be stratified (the
default), random, or restricted to rare species or chosen species. Each
call adds a new round and never repeats an event.

\
[`pam_validation_draw`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)`(``cfg``)``                                 ``# stratified`\
[`pam_validation_draw`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)`(``cfg``, strategy ``=`` ``"random"``, n ``=`` ``100``)``   ``# or a random round`\
[`pam_validation_export`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_export.md)`(``cfg``)``                               ``# clips and spectrograms (needs FFmpeg)`\
[`pam_validate`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate.md)`(``cfg``)``                                        ``# opens the review app in your browser`\
[`pam_validation_report`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_report.md)`(``cfg``)`

**Outputs** (in `data/detections/run01/validation/`):
`validation_samples.csv`, `validation_results.csv`, `clips/`,
`spectrograms/`, `precision_by_cell.csv`, `precision_by_threshold.csv`,
`confusion_incorrect.csv`.

------------------------------------------------------------------------

### Stage 5b: Ground Truth and Recall

Reviewing detections can only estimate precision. To estimate recall you
need recordings annotated independently of the detector. The package
draws random segments (60 s by default), you annotate them without
seeing the detections, and it calculates recall, precision and F1 at
several confidence thresholds.

\
[`pam_recall_draw`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_draw.md)`(``cfg``, n ``=`` ``20``)``     ``# draw 20 random segments`\
[`pam_recall_export`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_export.md)`(``cfg``)``           ``# clips and spectrograms (needs FFmpeg)`\
[`pam_annotate`](https://pradeeshwarrj.github.io/pamline/reference/pam_annotate.md)`(``cfg``)``                ``# opens the annotation app in your browser`\
[`pam_recall_report`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_report.md)`(``cfg``)`

**Outputs:** `data/validation/ground_truth/recall_segments.csv`,
`recall_annotations.csv`, and
`data/detections/run01/validation/recall_by_species_threshold.csv`.

------------------------------------------------------------------------

### Stage 6: Occupancy Detection Histories

Converts cleaned detections into wide-format matrices (sites x
occasions) with 1, 0 and NA values, one matrix per species. An occasion
is a block of `occupancy.occasion_length_days` days (default 1, one
calendar day), starting on the first recorded day and the same for every
site; occasions with less recording than `occupancy.min_effort_hours` in
total are coded NA (not surveyed). Species with fewer than
`occupancy.min_detections` detections get no history.

\
`occ`` ``<-`` `[`pam_build_occupancy`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md)`(``cfg``)`\
`occ``$``summary`\
[`names`](https://rdrr.io/r/base/names.html)`(``occ``$``histories``)`

**Outputs:** `data/occupancy/run01/detection_history_<species>.csv`,
`occasion_covariates.csv`, `site_covariates.csv`,
`occupancy_summary.csv`.

pamline does not fit occupancy models. The histories can go straight
into `unmarked`, or you can use Stage 7 below, which also handles
covariates, several species and several seasons:

\
`hist`` ``<-`` ``occ``$``histories``[[``1``]``]``              ``# the first species`\
`y`` ``<-`` `[`as.matrix`](https://rdrr.io/r/base/matrix.html)`(``hist``[``, ``-``1``]``)``              ``# drop the site_id column`\
[`rownames`](https://rdrr.io/r/base/colnames.html)`(``y``)`` ``<-`` ``hist``$``site_id`\
\
`umf`` ``<-`` ``unmarked``::`[`unmarkedFrameOccu`](https://ecoverseR.github.io/unmarked/reference/unmarkedFrameOccu.html)`(``y ``=`` ``y``)`\
`fm`` ``<-`` ``unmarked``::`[`occu`](https://ecoverseR.github.io/unmarked/reference/occu.html)`(``~`` ``1`` ``~`` ``1``, data ``=`` ``umf``)`\
[`summary`](https://rdrr.io/r/base/summary.html)`(``fm``)`

------------------------------------------------------------------------

### Stage 7: Input for Occupancy and Abundance Models

pamline does **not** fit occupancy or abundance models. Stage 7 prepares
the input for the packages that do (`unmarked`, `ubms`, `spOccupancy` or
any other) and checks that it is consistent, so you can fit the models
yourself.

**1. A count history for one species.** Counts the detections of a
species in every site and occasion (a block of
`occupancy.occasion_length_days` days). The result has the counts, with
`NA` where a site was not surveyed, and matching matrices of recording
effort and days.

\
`hist`` ``<-`` `[`pam_count_history`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md)`(``cfg``, species ``=`` ``"Gracula indica"``)`\
`hist``$``y``                                  ``# sites x occasions`\
`hist``$``effort``                             ``# recorded hours, same shape`\
\
`# count recordings with a detection instead of detected events`\
`hist_files`` ``<-`` `[`pam_count_history`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md)`(``cfg``, species ``=`` ``"Gracula indica"``, count ``=`` ``"files"``)`

`species` can be a scientific name, a common name or the species label,
and must identify one species. Use `thresholds =` to apply per-species
thresholds (see the next section) and `min_effort_hours` to set how much
recording makes an occasion count as surveyed.

**2. Site covariates.** Attach habitat, elevation or any other site
covariate, either when you build the history (`site_covariates =`) or
later. Rows are matched by `site_id`, so the order of your table does
not matter, and every site needs a row.

\
`covs`` ``<-`` `[`read.csv`](https://rdrr.io/r/utils/read.table.html)`(``"metadata/site_covariates_habitat.csv"``)``   ``# needs a site_id column`\
`hist`` ``<-`` `[`pam_add_site_covariates`](https://pradeeshwarrj.github.io/pamline/reference/pam_add_site_covariates.md)`(``hist``, ``covs``)`

**3. Model input.**
[`pam_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)
turns the history into the three pieces that the modeling packages use:
the response `y`, the site covariates `siteCovs` and the observation
covariates `obsCovs` (`effort` and `day`).

\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``)``                          ``# counts, for abundance models`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``, binary ``=`` ``TRUE``)``           ``# detection / non-detection, for occupancy`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``, binary ``=`` ``TRUE``, standardize ``=`` ``TRUE``)``   ``# covariates centered and scaled`\
[`pam_check_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_model_input.md)`(``x``)``                            ``# dimensions, sites, values, missing data`

Standardizing keeps the center and scale in `x$scaling`. Sites that were
never surveyed are left out (with a message). `dir = "path"` also writes
the pieces as CSV files for use outside R.

**4. Several species.**
[`pam_count_histories()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_histories.md)
builds the histories of all species (or those you name) in one pass, on
the same sites and occasions.
[`pam_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)
then gives `y` as a species x site x occasion array, the layout of
multi-species models.

\
`hists`` ``<-`` `[`pam_count_histories`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_histories.md)`(``cfg``)``                   ``# or species = c("...", "...")`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hists``, binary ``=`` ``TRUE``)`\
[`dim`](https://rdrr.io/r/base/dim.html)`(``x``$``y``)`

**5. Several seasons.** For multi-season models, group the occasions
into seasons (primary periods).
[`pam_define_seasons()`](https://pradeeshwarrj.github.io/pamline/reference/pam_define_seasons.md)
makes one season per year or month; or give your own table with
`season`, `start` and `end` (dates). An occasion belongs to the season
that contains its first day. Seasonal covariates (for example rainfall)
go in `season_covariates`.

\
`seasons`` ``<-`` `[`pam_define_seasons`](https://pradeeshwarrj.github.io/pamline/reference/pam_define_seasons.md)`(``hist``, by ``=`` ``"year"``)`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``, binary ``=`` ``TRUE``, seasons ``=`` ``seasons``,`\
`                     season_covariates ``=`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(``season ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``"2025"``, ``"2026"``)``,`\
`                                                    rain ``=`` `[`c`](https://rdrr.io/r/base/c.html)`(``1210``, ``980``)``)``)`\
`x``$``y``                ``# sites x (seasons * occasions), for unmarked and ubms`\
`x``$``y_array``          ``# sites x seasons x occasions, for spOccupancy`\
`x``$``num_primary``      ``# number of seasons`

Seasons with fewer occasions than the longest are padded with `NA`, and
seasons without any occasion are kept as `NA` so that the spacing is
right.

**6. Fit the model with your package.**

\
`# unmarked: occupancy`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``, binary ``=`` ``TRUE``)`\
`umf`` ``<-`` ``unmarked``::`[`unmarkedFrameOccu`](https://ecoverseR.github.io/unmarked/reference/unmarkedFrameOccu.html)`(``y ``=`` ``x``$``y``, siteCovs ``=`` ``x``$``siteCovs``, obsCovs ``=`` ``x``$``obsCovs``)`\
`fit`` ``<-`` ``unmarked``::`[`occu`](https://ecoverseR.github.io/unmarked/reference/occu.html)`(``~`` ``effort`` ``~`` ``canopy``, data ``=`` ``umf``)`\
\
`# unmarked: N-mixture abundance index`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``)`\
`umf`` ``<-`` ``unmarked``::`[`unmarkedFramePCount`](https://ecoverseR.github.io/unmarked/reference/unmarkedFramePCount.html)`(``y ``=`` ``x``$``y``, siteCovs ``=`` ``x``$``siteCovs``, obsCovs ``=`` ``x``$``obsCovs``)`\
`fit`` ``<-`` ``unmarked``::`[`pcount`](https://ecoverseR.github.io/unmarked/reference/pcount.html)`(``~`` ``effort`` ``~`` ``canopy``, data ``=`` ``umf``, K ``=`` ``100``)`\
\
`# spOccupancy: the same pieces under other names`\
`data`` ``<-`` `[`list`](https://rdrr.io/r/base/list.html)`(``y ``=`` ``x``$``y``, occ.covs ``=`` ``x``$``siteCovs``, det.covs ``=`` ``x``$``obsCovs``, coords ``=`` ``coords``)`

`ubms` uses the same `unmarkedFrame*` objects as `unmarked`. Check the
argument names in each package’s documentation.

**Counts are not animals.** The counts are numbers of detected events or
recordings. A model fitted to them gives a *relative abundance index*
for comparing sites, habitats and years for one species; it is not a
population size, and indices of different species cannot be compared.
N-mixture models also become slow and unstable when counts are large
(the upper bound `K` must exceed the highest count), so
`count = "files"` or shorter occasions are often better than raw event
counts.

------------------------------------------------------------------------

### Beyond Occupancy: Thresholds, Activity and Richness

The cleaned detections can answer more questions than occupancy. These
functions work on the Stage 4 output and use the recording effort, so
sites and periods that were recorded for different lengths of time can
be compared.

**Species thresholds.** BirdNET is more reliable for some species than
for others, so one confidence cut-off for all species is rarely right.
[`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)
reads the Stage 5 validation and gives each species its own threshold:
the lowest confidence whose estimated precision is within a tolerance
(0.05) of that species’ own best, so no precision target is needed.
Species with too little validation get the global threshold (the
`reason` column says why), and you can override any species.

If you would rather choose a precision target, `method = "logistic"`
uses the calibration of Stage 5c
([`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)).
For each species it fits a logistic regression of the reviewed verdicts
(correct or incorrect) on the BirdNET score, then solves for the score
at which a detection has the probability `target` (default 0.9) of being
correct (Wood and Kahl 2024; Navine et al. 2024). The result also gives
an interval for each threshold and the expected precision of the
detections you keep. A species needs about 30 reviewed samples, with at
least 5 correct and 5 incorrect, spread over the range of scores;
species without that get the default threshold, and the `reason` column
says why (it also flags a species whose reviewed samples were all
correct or all incorrect). `pam_calibrate(pooled_fallback = TRUE)` can
instead give them the threshold of a pooled model fitted on all species,
but that assumes every species shares one curve and is used only when
its slope is significant. A species’ own model is also accepted only
when its slope is clearly above zero (p below 0.05, `own_max_p`);
otherwise its status is `weak_slope` and it falls back like the others.
`cal$thresholds` lists each species’ model status, the reviewed counts
and the AUC (how well the score separates correct from incorrect
detections; 0.5 means not at all).
[`pam_calibrated_probability()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrated_probability.md)
adds the fitted probability of being correct to each detection, and
`pam_calibrate(write = TRUE)` also saves one plot per species.
[`pam_plot_calibration()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_calibration.md)
shows the fitted curves.

\
`thr`` ``<-`` `[`pam_species_thresholds`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)`(``cfg``)``                       ``# one row per species`\
`thr`` ``<-`` `[`pam_species_thresholds`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)`(``cfg``, manual ``=`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(`\
`  scientific_name ``=`` ``"Gracula indica"``, threshold ``=`` ``0.8``)``)`\
[`pam_species_thresholds`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)`(``cfg``, write ``=`` ``TRUE``)``                ``# saves species_thresholds.csv`\
\
`cal`` ``<-`` `[`pam_calibrate`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)`(``cfg``, target ``=`` ``0.9``)``                  ``# Stage 5c: logistic calibration`\
`cal``$``thresholds``                                           ``# threshold, interval, expected precision`\
[`pam_plot_calibration`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_calibration.md)`(``cal``)`\
`thr`` ``<-`` `[`pam_species_thresholds`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)`(``cfg``, method ``=`` ``"logistic"``)``  ``# same table layout as above`

Set `processing.species_thresholds_file` in the config to that file to
make Stages 4 and 6 use it, or pass `thresholds = thr` to the functions
below.

**Detections and effort per site, time bin and species.**
[`pam_detection_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detection_table.md)
is the base table for these products: detections, recordings with a
detection, recording hours and detections per hour, with zeros where a
species was not detected. The bin length defaults to
`occupancy.occasion_length_days`; use `bin_days = 7` for weeks.

\
`tab`` ``<-`` `[`pam_detection_table`](https://pradeeshwarrj.github.io/pamline/reference/pam_detection_table.md)`(``cfg``, bin_days ``=`` ``7``)`

**Activity patterns.**
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)
gives detections per recorded hour by hour of the day, day, week or
month, pooled over sites or per site, for daily (diel) and seasonal
patterns. A recording that starts part way through an hour or crosses
midnight is split over the hours it covers.

\
`act`` ``<-`` `[`pam_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)`(``cfg``, by ``=`` ``"hour"``)``                    ``# diel pattern`\
`act_week`` ``<-`` `[`pam_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)`(``cfg``, by ``=`` ``"week"``, by_site ``=`` ``TRUE``)`\
[`pam_plot_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)`(``act``)`\
[`pam_plot_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)`(``act``, species ``=`` ``"Gracula indica"``, relative ``=`` ``TRUE``)`

For the hour of the day,
[`pam_plot_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)
draws a smooth kernel density curve instead of bars: the hourly
detections are smoothed with a circular kernel (so 23:00 and 01:00 are
neighbors; Ridout and Linkie 2009), and the curve is corrected for the
time recorded in each hour. Its area is 1, so species can be compared by
when they are active. Hours with no recording nearby are left blank, and
a dashed curve rests on fewer than 10 detections. Use `bw` to smooth
more or less (the default is a standard deviation of 1 hour),
`kind = "bars"` for the bars, and
[`pam_activity_density()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md)
for the curve as a table. The report uses the same curves and the Excel
report has an `Activity_Density` sheet.

\
[`pam_plot_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)`(``act``, bw ``=`` ``2``)``           ``# smoother`\
[`pam_plot_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)`(``act``, kind ``=`` ``"bars"``)``    ``# one bar per hour`\
`dens`` ``<-`` `[`pam_activity_density`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md)`(``act``, all_species ``=`` ``TRUE``)`

**Heatmap by date and hour.**
[`pam_activity_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md)
gives the same rate for every date and hour together, and
[`pam_plot_heatmap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md)
draws it with the date on the horizontal axis and the hour of the day on
the vertical axis, one panel per species. It is similar to
`birdnet_heatmap()` in the birdnetTools package (Sunny Tseng,
<https://birdnet-team.github.io/birdnetTools/>), with the recording
effort added: the color is detections per recorded hour, hours that were
recorded without a detection get the lightest color, and hours that were
not recorded stay gray, so a quiet day and a day without recordings do
not look alike. You can limit the dates (`min_date`, `max_date`), the
hours (`hours`), the species, the confidence (`min_confidence`, or
per-species `thresholds`), and use `value = "count"` for raw counts.

\
`grid`` ``<-`` `[`pam_activity_grid`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md)`(``cfg``, species ``=`` ``"Gracula indica"``,`\
`                          min_date ``=`` ``"2026-04-01"``, max_date ``=`` ``"2026-04-30"``,`\
`                          hours ``=`` ``4``:``8``, min_confidence ``=`` ``0.7``)`\
[`pam_plot_heatmap`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md)`(``grid``)`\
[`pam_plot_heatmap`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md)`(``grid``, value ``=`` ``"count"``)`

The rate is an activity index: it depends on how often animals call, not
only on how many there are, so compare it between periods and sites for
the same species rather than between species.

**Richness and diversity.**
[`pam_richness()`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)
gives species richness and Hill numbers for every site and time bin and
for every site over the whole survey, the expected species accumulation
over sites, and the Chao2 estimate of how many species were missed. The
site table can be joined to habitat covariates by `site_id`.

\
`rich`` ``<-`` `[`pam_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)`(``cfg``)`\
`rich``$``sites``                  ``# richness and Hill numbers per site`\
`rich``$``estimates``              ``# observed richness, Chao2 estimate, completeness`\
[`pam_plot_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_richness.md)`(``rich``)``     ``# accumulation curve`\
[`pam_plot_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_richness.md)`(``rich``, ``"sites"``)`\
\
`# count a species only with at least 3 events in a bin; weight species equally`\
`rich3`` ``<-`` `[`pam_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)`(``cfg``, min_events ``=`` ``3``, abundance ``=`` ``"presence"``)`

`min_events` removes species known only from a lone, possibly false,
detection, at the cost of missing rare species. With
`abundance = "counts"` (the default) the Hill numbers weight species by
their event counts, so they describe the acoustic community; use
`"presence"` when only occurrence matters. Species that are false
positives count as present in all of these numbers, so validated
thresholds matter.

------------------------------------------------------------------------

### Stage 8: Reports

Generates HTML, PDF and Excel reports with effort, detections, species
richness and diversity, activity patterns, validation (with the species
thresholds, when saved) and occupancy summaries. A section is left out
when its inputs are not there. The formats come from `report.formats` in
the config (PDF needs a LaTeX installation).

\
`files`` ``<-`` `[`pam_report`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)`(``cfg``)`\
`files`\
\
[`pam_report`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)`(``cfg``, formats ``=`` ``"html"``)``      ``# only the HTML report`

### Sharing the results: pamDP and Darwin Core

Detections are easier to reuse and to publish when they follow a
standard.
[`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)
writes the three tables of the pamDP layout (the layout of the Python
package pamflow, Betancourt et al. 2026, adapted from Camtrap DP):
`deployments.csv`, `media.csv` and `observations.csv`, plus a
`datapackage.json` that describes them for the Frictionless Data Package
standard.
[`pam_export_darwincore()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md)
writes `occurrence.csv`, a flat table with Darwin Core terms that
publishing tools for GBIF map from.

\
[`pam_export_pamdp`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)`(``cfg``, license ``=`` ``"CC-BY-4.0"``)`\
[`pam_export_darwincore`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md)`(``cfg``)`\
\
`# audio files published online, and marked as public`\
[`pam_export_pamdp`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)`(``cfg``, media_url ``=`` ``"https://example.org/audio"``, file_public ``=`` ``TRUE``)`

Deployments come from your deployment sheet, media from the Stage 1
master table and observations from the Stage 4 events. Times carry the
project’s UTC offset. Where you have reviewed detections in Stage 5,
events you judged correct are written as human-verified and events you
judged incorrect are left out (`use_validation = FALSE` keeps every
event as a machine classification). Fields pamline does not know, such
as the recorder model, are left empty and nothing is made up. The tables
are checked against the specification before they are written, and a
problem stops the export with a list. After writing,
[`pam_validate_datapackage()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)
checks `datapackage.json` and the CSV files against the Data Package and
Table Schema rules (types, required, unique and allowed values, keys);
[`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)
runs it for you. For a Darwin Core Archive, add `archive = TRUE` and the
people behind the dataset: `meta.xml` and `eml.xml` are written next to
`occurrence.csv`, ready to zip and check with the GBIF data validator.

\
[`pam_export_darwincore`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md)`(``cfg``, archive ``=`` ``TRUE``, license ``=`` ``"CC-BY-4.0"``,`\
`                      contributors ``=`` `[`data.frame`](https://rdrr.io/r/base/data.frame.html)`(``title ``=`` ``"Asha Nair"``, email ``=`` ``"asha@example.org"``)``)`\
[`pam_validate_datapackage`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)`(`[`file.path`](https://rdrr.io/r/base/file.path.html)`(``cfg``$``paths``$``outputs``, ``"pamdp"``)``)`

------------------------------------------------------------------------

## 7. Soundscape Analysis (Workflow B)

The soundscape workflow is independent of BirdNET. After Stages 0 and 1,
it computes acoustic indices for each window of each recording, then
summarizes them by hour of day and by day and night, and draws the
plots.

\
`sc`` ``<-`` `[`pam_soundscape_run`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run.md)`(``cfg``)``            ``# Stage 2b: indices per 10-minute window`\
`vis`` ``<-`` `[`pam_soundscape_run_vis`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run_vis.md)`(``cfg``)``       ``# Stage 2c: diel plots, day/night comparison, HTML report`

The settings are in the `soundscape` section of the config: the window
length, the 500 Hz low-stop filter, which indices to compute and their
frequency ranges, the day and night hours, and the engine. With
`engine: "r"` (the default) the indices are computed in R. With
`engine: "maad"` the same indices are computed in Python with
scikit-maad, which is several times faster on long recordings; set up
its environment once with `pam_birdnet_setup("soundscape")`. `workers`
sets how many files are processed at the same time.

**Outputs:** `data/soundscape/run01/` with `soundscape_raw.csv`,
`soundscape_hourly.csv`, `soundscape_diel_summary.csv`,
`soundscape_site_covariates.csv`, `plots/` and a standalone HTML report.

------------------------------------------------------------------------

## 8. Complete Function Reference

| Function | Stage | Purpose |
|----|----|----|
| `pam_config_read(path)` | Setup | Read and validate the config |
| [`pam_example_project()`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md) | Setup | Build a small sample project to try |
| `pam_birdnet_setup(component)` | Setup | Create the BirdNET Python environment |
| [`pam_birdnet_doctor()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md) | Setup | Check the machine and environments |
| `pam_birdnet_download(model)` | Setup | Download BirdNET v2.4 or BirdNET+ V3.0 |
| [`pam_birdnet_models()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_models.md) | Setup | List the downloadable BirdNET models |
| [`pam_standardization_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md) | 0 | Standardization and triage app |
| `pam_standardize(cfg)` | 0 | Standardize raw recordings |
| `pam_scan_audio(cfg)` | 1 | Scan, QC, deployment matching |
| `pam_filter_audio(cfg)` | 2 | High-pass filter via FFmpeg |
| `pam_soundscape_run(cfg)` | 2b | Soundscape indices |
| `pam_soundscape_run_vis(cfg)` | 2c | Soundscape plots and report |
| `pam_detect(cfg)` | 3 | BirdNET detection (parallel, resumable) |
| `pam_birdnet_benchmark(cfg, workers)` | 3 | Measure speed for several worker counts |
| [`pam_birdnet_cleanup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_cleanup.md) | 3 | Stop leftover BirdNET worker processes |
| `pam_assemble_detections(cfg)` | 3, 4 | Combine detection batches |
| `pam_process_detections(cfg)` | 4 | Clean and merge detections |
| `pam_validation_draw(cfg, strategy, n)` | 5 | Draw a validation sample |
| `pam_validation_export(cfg)` | 5 | Export clips and spectrograms |
| `pam_validate(cfg)` | 5 | Open the review app |
| `pam_validation_report(cfg)` | 5 | Precision metrics |
| `pam_recall_draw(cfg, n)` | 5b | Draw ground-truth segments |
| `pam_recall_export(cfg)` | 5b | Export segment clips and spectrograms |
| `pam_annotate(cfg)` | 5b | Open the annotation app |
| `pam_recall_report(cfg)` | 5b | Recall, precision and F1 |
| `pam_build_occupancy(cfg)` | 6 | Detection histories |
| `pam_count_history(cfg, species)` | 7 | Counts of one species by site and occasion |
| `pam_count_histories(cfg)` | 7 | Counts of many species on a shared grid |
| `pam_as_count_history(y)` | 7 | Use your own counts |
| `pam_add_site_covariates(x, covs)` | 7 | Attach site covariates by site |
| `pam_define_seasons(x)` | 7 | Seasons by year or month |
| `pam_model_input(x)` | 7 | Input for unmarked, ubms or spOccupancy |
| `pam_check_model_input(x)` | 7 | Check the input before fitting |
| `pam_species_list(cfg)` | Eco | Species expected in the study area (BirdNET location model) |
| `pam_species_thresholds(cfg)` | Eco | One confidence threshold per species |
| `pam_detection_table(cfg)` | Eco | Detections and effort per site, bin, species |
| `pam_activity(cfg)` | Eco | Detections per recorded hour, by period |
| `pam_plot_activity(act)` | Eco | Plot activity patterns (density curve by hour) |
| `pam_activity_density(act)` | Eco | Smooth activity curves over the 24 hours |
| `pam_activity_grid(cfg)` | Eco | Detections per recorded hour by date and hour |
| `pam_plot_heatmap(grid)` | Eco | Heatmap of detections by date and hour |
| `pam_richness(cfg)` | Eco | Richness, Hill numbers, accumulation, Chao2 |
| `pam_plot_richness(rich)` | Eco | Plot richness |
| `pam_report(cfg)` | 8 | HTML, PDF and Excel reports |
| `pam_export_pamdp(cfg)` | Export | Deployments, media, observations and `datapackage.json` in the pamDP layout |
| `pam_export_darwincore(cfg)` | Export | Darwin Core occurrence table for GBIF tools |
| `pam_audio_history(cfg)` | Any | Follow audio files across the stages |

Every function has a help page with an example you can run on
[`pam_example_project()`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md).

------------------------------------------------------------------------

## 9. Typical Workflow

\
[`library`](https://rdrr.io/r/base/library.html)`(`[`pamline`](https://pradeeshwarrj.github.io/pamline/)`)`\
`cfg`` ``<-`` `[`pam_config_read`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)`(``"E:/my_pam_project/config/config.yml"``)`\
\
[`pam_standardize`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)`(``cfg``)``               ``# Stage 0 (skip if your audio is already standardized)`\
[`pam_scan_audio`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)`(``cfg``)``                ``# Stage 1`\
[`pam_detect`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)`(``cfg``)``                    ``# Stage 3`\
[`pam_process_detections`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)`(``cfg``)``        ``# Stage 4`\
\
[`pam_validation_draw`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)`(``cfg``)``           ``# Stage 5`\
[`pam_validation_export`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_export.md)`(``cfg``)`\
[`pam_validate`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate.md)`(``cfg``)`\
[`pam_validation_report`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_report.md)`(``cfg``)`\
\
`occ`` ``<-`` `[`pam_build_occupancy`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md)`(``cfg``)``    ``# Stage 6`\
`occ``$``summary`\
\
`hist`` ``<-`` `[`pam_count_history`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md)`(``cfg``, species ``=`` ``"Gracula indica"``)``   ``# Stage 7`\
`x`` ``<-`` `[`pam_model_input`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)`(``hist``, binary ``=`` ``TRUE``)``   ``# input for unmarked, ubms, spOccupancy`\
\
`act`` ``<-`` `[`pam_activity`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)`(``cfg``)``           ``# activity patterns`\
`rich`` ``<-`` `[`pam_richness`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)`(``cfg``)``          ``# richness and diversity`\
\
[`pam_report`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)`(``cfg``)``                    ``# Stage 8`

------------------------------------------------------------------------

## 10. Frequently Asked Questions

**Q: Can I resume a crashed detection run?** Yes. Rerun
`pam_detect(cfg)`. It reads the checkpoint and skips completed files. If
you pressed Esc or the computer crashed and Python processes are still
running, call
[`pam_birdnet_cleanup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_cleanup.md)
first.

**Q: How do I change the confidence threshold?** Edit
`processing.min_confidence` in your config (or give per-species
thresholds in a CSV, see `processing.species_thresholds_file`) and rerun
Stage 4. No need to rerun Stage 3.

**Q: Does pamline fit occupancy or abundance models?** No. It prepares
the input (Stage 7) and checks it; you fit the models with `unmarked`,
`ubms`, `spOccupancy` or another package. This keeps pamline free of
modeling dependencies and lets you choose the model.

**Q: How do I use per-species confidence thresholds?** Run
`pam_species_thresholds(cfg, write = TRUE)` after validation, then set
`processing.species_thresholds_file` to the saved file and rerun Stage
4, or pass `thresholds =` to
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md),
[`pam_richness()`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)
or
[`pam_count_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md).

**Q: How do I see what happened to one recording?**
`pam_audio_history(cfg, file = "G0059_20260405_183000.wav")` lists what
each stage recorded about it.

**Q: Can I add more species to the model later?** Yes. Replace the model
files (or train a new classifier, see the appendix), set a new
`birdnet.run_id` in the config, and rerun Stage 3.

**Q: What if my file names don’t match the default pattern?** Either let
Stage 0 rename them, or change `filenames.pattern` in the config using
named capture groups: `(?<grid>...)`, `(?<date>...)`, `(?<time>...)`.

**Q: My deployment sheet gives an error or odd dates.** Check the column
order and the `dd-mm-yyyy` and `hh:mm` formats (section 5.2), and write
the grid as a number. `outputs/deployment_issues.csv` lists the rows
that could not be read.

**Q: How much disk space do I need?** Original audio, plus filtered
copies (if filtering), plus the detection CSVs. For 1 TB of audio,
budget about 2.1 TB in total.

**Q: Can I use a GPU?** Not on native Windows: TensorFlow no longer
supports it there, so BirdNET runs on the CPU.

**Q: Can I run this on a Mac or Linux?** Yes. Install FFmpeg and `uv`
with your package manager (for example `brew install ffmpeg uv`).

------------------------------------------------------------------------

## Appendix: Training a custom BirdNET classifier (standalone, optional)

Training is **not part of the workflow**. No stage calls it and the
workflow does not need it; it only produces the model files that Stage 3
uses.

\
`# Once: create the training environment (downloads BirdNET-Analyzer and TensorFlow)`\
[`pam_birdnet_setup`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)`(``"training"``)`\
\
[`pam_train_app`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)`(``)``                         ``# point-and-click, like the Analyzer GUI`\
\
`# or from code`\
[`pam_birdnet_train_prepare`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)`(``"E:/clips"``)``   ``# checks classes and file counts`\
`res`` ``<-`` `[`pam_birdnet_train`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)`(``"E:/clips"``, ``"E:/models/MyModel"``, test_data ``=`` ``"E:/clips_test"``)`\
`res``$``evaluation``$``classes``                  ``# per-class precision, recall, F1, AUPRC, AUROC`

The training folder has one sub-folder of audio clips per class (plus a
background class such as `noise`). With a separate `test_data` folder
you get per-class results; without one, scores come from clips held out
of the training folder and are optimistic.
[`pam_birdnet_train_repeat()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_repeat.md)
trains the same classifier several times to show how much the scores
vary.

To use the trained model, point the config at it:

``` yaml
birdnet:
  model_dir: "E:/models"
  classifier_name: "MyModel"
```

| Function | Purpose |
|----|----|
| [`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md) | Training app (progress, curves, results, runs) |
| [`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md) | Check a training folder before training |
| [`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md) | Train one classifier |
| [`pam_birdnet_train_repeat()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_repeat.md) | Train several times and summarize the scores |
| [`pam_birdnet_train_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_metrics.md) | Read the scores from a training log |

## Citing BirdNET and pamline

pamline runs BirdNET but does not include it. If you use pamline with
BirdNET, please cite the BirdNET paper:

> Kahl, S., Wood, C. M., Eibl, M. and Klinck, H. (2021). BirdNET: A deep
> learning solution for avian diversity monitoring. *Ecological
> Informatics*, 61, 101236.
> <https://doi.org/10.1016/j.ecoinf.2021.101236>

The BirdNET models and the BirdNET-Analyzer are licensed by their
authors. Research and educational use is free and non-commercial; check
each model’s license before other uses. To cite pamline itself, run
`citation("pamline")`.
