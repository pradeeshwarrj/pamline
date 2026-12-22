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

``` r
# Install devtools if you don't have it
install.packages("devtools")

# Install pamline from GitHub
devtools::install_github("pradeeshwarrj/pamline")

# Install additional suggested packages as needed
install.packages(c("rmarkdown", "openxlsx", "tinytex"))
tinytex::install_tinytex()  # only if you want PDF reports

# Create the Python environment BirdNET runs in (once; downloads TensorFlow, a few minutes)
library(pamline)
pam_birdnet_setup("inference")
pam_birdnet_doctor()        # checks everything is in place
```

### Try it with the example project

Before using your own recordings, you can try the stages on a tiny
synthetic project.
[`pam_example_project()`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md)
builds one in a temporary folder (six short recordings, a deployment
sheet, a config and a small detections file) and needs no FFmpeg, Python
or internet connection.

``` r
library(pamline)

ex <- pam_example_project()             # created in a temporary folder
res <- pam_scan_audio(ex$cfg)           # Stage 1: scan the recordings
res$summary$overall

out <- pam_process_detections(ex$cfg)   # Stage 4: clean the example detections
out$steps

act <- pam_activity(ex$cfg)             # activity by hour of day
rich <- pam_richness(ex$cfg)            # richness and diversity per site
rich$sites
```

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
  workers: null                          # null = half of the physical cores, at most 12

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

``` r
file.copy(system.file("extdata", "config_template.yml", package = "pamline"),
          "config/config.yml")
```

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
| `occupancy.species` | Species to build histories for: `"all"`, `"none"` or a list of names |

------------------------------------------------------------------------

## 6. The Workflow: Stage by Stage

All stage functions take the configuration as their first argument. The
detection run is named by `birdnet$run_id` in the config; the functions
that work on a run take an optional `run_id` argument that defaults to
that value.

``` r
library(pamline)
cfg <- pam_config_read("E:/my_pam_project/config/config.yml")
```

### Stage 0: Standardize Raw Recordings (Optional)

Raw recorder dumps are often messy: mixed formats, voice memos, field
notes, inconsistent file names. Stage 0 sorts them into one clean
structure and never changes the originals. It reads grid and time from
the file names, converts audio to FLAC or WAV at a common sample rate,
and sets voice memos (shorter than 60 s), non-audio files and unreadable
files aside in `data/isolated/`.

``` r
pam_standardization_app(cfg)   # point-and-click: Inspect, Convert and Log tabs

# or from code; dry_run = TRUE only plans what would happen
plan <- pam_standardize(cfg, dry_run = TRUE)
table(plan$action)
pam_standardize(cfg)
```

**Outputs:** `data/standardized/G0059/...`, `data/isolated/`, and
`standardization_log.csv`.

------------------------------------------------------------------------

### Stage 1: Scan Audio and Quality Control

Reads every `.wav` and `.flac` header, parses file names, matches
recordings to deployments, and flags quality issues (truncated files,
gaps, duplicates, recordings outside any deployment).

``` r
res <- pam_scan_audio(cfg)
res$summary$overall
```

**Outputs:** `metadata/audio_master.csv`,
`outputs/audio_summary_per_grid.csv`, `outputs/deployment_issues.csv`.
Header reading is cached, so a re-run only reads new files.

------------------------------------------------------------------------

### Stage 2: High-Pass Filter (Optional)

Applies a Butterworth high-pass filter via FFmpeg. Writes filtered
copies to a separate folder; originals are never modified. Skip it if
your classifier was trained on unfiltered audio. To detect on the
filtered copies, set `birdnet.input: "filtered"`.

``` r
pam_filter_audio(cfg)
```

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

``` r
pam_birdnet_models()                       # what can be downloaded

# BirdNET 3.0 (official, 11,725 classes): downloaded by the birdnet Python package
pam_birdnet_download("birdnet_v3.0", cfg = cfg)        # "fp32" (about 350 MB)
# then, in config.yml:  birdnet: model: "birdnet_v3.0"

# BirdNET v2.4 (global, stock model): downloaded the same way
pam_birdnet_download("birdnet_v2.4", cfg = cfg)        # "fp32"
# then, in config.yml:  birdnet: model: "birdnet_v2.4"
```

**BirdNET 2.4 or 3.0?** Both are equal choices with different
trade-offs:

|  | BirdNET 2.4 | BirdNET 3.0 |
|----|----|----|
| Classes | about 6,500 species | 11,725 (11,709 animal species and 16 non-animal sound classes) |
| Speed | about 4 times faster per segment | slower |
| Existing 2.4 work | thresholds and species lists keep working | labels and scores differ: recalibrate (Stage 5c) |
| Coverage | the established global model | wider taxonomic coverage |

BirdNET 3.0 has other classes than 2.4, in another order, and its scores
are not on the 2.4 scale, so species lists, thresholds and validations
made with 2.4 (or with the old BirdNET+ V3.0 preview) do not carry over:
redo the calibration of Stage 5c when you change models. The preview is
still available as the deprecated `"birdnet_v3.0_preview"` for one
release.

With `birdnet.model: "custom"` (the default) Stage 3 uses
`classifier_name` in `model_dir`, which is also how a classifier you
trained yourself is used. With `birdnet.model: "birdnet_v2.4"` or
`"birdnet_v3.0"` it uses the stock model of that version, with
`birdnet.precision` (`fp32`, `fp16` or `int8`) and `birdnet.lang` for
the species names. The defaults are the fastest settings: `fp32`,
`py_batch_size: 1`, and `birdnet.library: null`, which means ONNX for
3.0 and LiteRT for 2.4 and custom classifiers (set `"tflite"` to use
TensorFlow instead; `"onnx"` runs only 3.0). On one 24-core PC, 3.0 on
ONNX (fp32, 12 workers, batch size 1) ran at 54 segments per second
against 33 to 40 on LiteRT, with the same detections (largest confidence
difference 0.0003); larger batches were slower. For 3.0, `fp16` halves
the download (about 170 against 350 MB) but ran about 2 times slower on
a CPU. Use `fp32` with LiteRT, because int8 results differ from
TensorFlow. `pam_birdnet_doctor(cfg = cfg)` checks that the configured
model is in place.

``` r
pam_detect(cfg)

# Quick test on a subset, in a separate run:
cfg_test <- cfg
cfg_test$birdnet$run_id <- "test"
pam_detect(cfg_test, sample_n = 20, seed = 42)
```

**How many workers?** Each worker holds its own copy of the model, so
more workers use more memory and cores. Unset, `birdnet.workers` is half
of the physical cores, at most 12: more workers did not help on a
24-core PC. Keep it below your physical core count so the computer stays
usable. To measure what is fastest on your machine and estimate the time
for your whole archive:

``` r
pam_birdnet_benchmark(cfg, workers = c(2, 4, 8), n_files = 8)
```

The log shows how much audio is done and an ETA based on it, for example
`41.2 of 368.1 h audio done | 95 x real time | 160.3 files/h | ETA 3:25`.
It uses the audio hours left and the speed so far, so you can judge how
much longer 3.0 takes than 2.4 before you commit the whole archive.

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

``` r
result <- pam_process_detections(cfg)
result$steps                 # what each rule removed
head(result$removed)
```

**Outputs:** `data/detections/run01/processed/detections_clean.csv`,
`removed_detections.csv`, `processing_steps.csv`.

**Species list for your study area.** BirdNET can name thousands of
species, many of which cannot occur where you recorded.
[`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)
uses BirdNET’s location model, the one the BirdNET Analyzer uses for its
species list, to list the species expected at a place and time of year.
The first call downloads the location model (about 46 MB) once.

``` r
# the places are the deployments of your sheet; whole year, threshold 0.03
sp <- pam_species_list(cfg, write = TRUE)   # writes metadata/species_list.csv
# or one typed place and the months of the survey
sp <- pam_species_list(latitude = 10.4, longitude = 77.0, months = 3:5)
head(sp)   # scientific_name, common_name, probability, n_points
```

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
custom classifier or BirdNET 3.0, check that your species names are on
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
call adds a new round and never repeats an event. If a species list is
set (`validation.species_list_file`, else
`processing.species_list_file`), the default `validation.source: "auto"`
draws only from the listed species; use `source = "pool"` to draw from
every species. The sample file records the source and whether each
species is on the list.

To validate a short list of Western Ghats species without a list file,
give the names directly (scientific names, common names or BirdNET
labels):

``` r
wg <- c("Malabar Whistling-Thrush", "Nilgiri Flycatcher", "Malabar Parakeet")
pool <- pam_validation_pool(cfg, species_list = wg)   # adds on_list
pam_validation_draw(cfg, pool = pool, source = "species_list")
```

``` r
pam_validation_preview(cfg)$n_new                        # how many events a round would add
pam_validation_draw(cfg)                                 # stratified
pam_validation_draw(cfg, strategy = "random", n = 100)   # or a random round
pam_validation_draw(cfg, source = "species_list")        # only species on the species list
pam_validation_export(cfg)                               # clips and spectrograms (needs FFmpeg)
pam_validate(cfg)                                        # opens the review app in your browser
pam_validation_report(cfg)
```

**Outputs** (in `data/detections/run01/validation/`):
`validation_samples.csv`, `validation_results.csv`, `clips/`,
`spectrograms/`, `precision_by_cell.csv`, `precision_by_threshold.csv`,
`precision_by_source.csv`, `confusion_incorrect.csv`,
`still_to_review.csv`.

**How many clips are enough?**
[`pam_validation_preview()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_preview.md)
tells how many events a round would add, per species and confidence
band, before you cut any clips. After a review, the report lists what is
still missing in `still_to_review.csv`: by default each species needs 10
judged clips per band (`validation.min_judged_per_cell`) and a precision
interval no wider than 0.3 (`validation.max_ci_width`). Draw exactly the
missing clips with:

``` r
pam_validation_draw(cfg, strategy = "gaps")
```

**By-day rounds, for occupancy.** The rounds above draw single events.
To know on which days a species was really there, draw whole days and
review every event at or above `validation.occasion_threshold` in them.
The number of clips follows from the days drawn, so count first:

``` r
pam_validation_preview(cfg, strategy = "occasion", n_occasions = 5,
                       species = "Nilgiri Flycatcher")$n_new
pam_validation_draw(cfg, strategy = "occasion", n_occasions = 5,
                    species = "Nilgiri Flycatcher")
```

`n_occasions` is the number of days per site and month. You can mix
by-day and other rounds; the weighted precision accounts for how each
clip was drawn.

**Which precision to report.** A stratified round reviews as many clips
of a rare species as of a common one, so the plain share of correct
clips describes the sample. `precision_by_threshold.csv` weights each
species and band by its number of events, which describes your
detections, and gives a 95% interval.

#### Working with several reviewers (optional)

List the reviewers in the config; without the list everything works as
above.

``` yaml
validation:
  reviewers: ["Asha", "Ravi"]
  overlap: 0.1          # share of the clips that everybody reviews
  consensus: "all_agree"
```

The next
[`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
shares out the clips (for clips drawn earlier, call
`pam_validation_assign(cfg)`). On the same computer or a shared folder,
each reviewer opens their own clips:

``` r
pam_validate(cfg, reviewer = "Asha")
```

For reviewers on other computers, make one zip file each:

``` r
pam_reviewer_pack(cfg)                                 # review_packs/*.zip
pam_reviewer_import(cfg, "verdicts_Ravi.csv")          # the file Ravi sends back
```

The reviewer extracts the zip file and opens `review.html` in a web
browser. Nothing has to be installed, and no internet connection is
needed. The last button of the page saves the CSV file to send back.

``` r
pam_reviewer_agreement(cfg)$pairs                      # agreement and kappa
pam_validate(cfg, adjudicate = TRUE)                   # settle the clips without agreement
pam_validation_report(cfg)
```

Clips on which the reviewers disagree are left out of the precision
until they are settled.

------------------------------------------------------------------------

### Stage 5b: Ground Truth and Recall

Reviewing detections can only estimate precision. To estimate recall you
need recordings annotated independently of the detector. The package
draws random segments (60 s by default), you annotate them without
seeing the detections, and it calculates recall, precision and F1 at
several confidence thresholds.

``` r
pam_recall_draw(cfg, n = 20)     # draw 20 random segments
pam_recall_export(cfg)           # clips and spectrograms (needs FFmpeg)
pam_annotate(cfg)                # opens the annotation app in your browser
pam_recall_report(cfg)
```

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

``` r
occ <- pam_build_occupancy(cfg)
# or only the species you choose, by scientific or common name
occ <- pam_build_occupancy(cfg, force = TRUE,
                           species = c("Malabar Whistling-Thrush", "Nilgiri Flycatcher"))
occ$summary
names(occ$histories)
```

**Outputs:** `data/occupancy/run01/detection_history_<species>.csv`,
`occasion_covariates.csv`, `site_covariates.csv`,
`occupancy_summary.csv`.

pamline does not fit occupancy models. The histories can go straight
into `unmarked`, or you can use Stage 7 below, which also handles
covariates, several species and several seasons:

``` r
hist <- occ$histories[[1]]              # the first species
y <- as.matrix(hist[, -1])              # drop the site_id column
rownames(y) <- hist$site_id

umf <- unmarked::unmarkedFrameOccu(y = y)
fm <- unmarked::occu(~ 1 ~ 1, data = umf)
summary(fm)
```

**Counting by probability.** After a review and calibration, set
`occupancy.detection: "p_correct"` to count the events whose calibrated
probability of being correct is at least `occupancy.p_min`, instead of
those above a confidence threshold.

**When detections can be wrong.** `occu()` takes every detection as
true. If you reviewed clips, best with a by-day round (Stage 5), export
confirmed and unconfirmed detections for a model that estimates the
false-positive rate:

``` r
fp <- pam_export_occupancy_fp(cfg)      # outputs/occupancy_fp/
fp$summary                              # occasions with confirmed detections, per species
umf <- unmarked::unmarkedFrameOccuFP(y = fp$y[["Eumyias albicaudatus"]], type = fp$type)
fm <- unmarked::occuFP(~ 1, ~ 1, ~ 1, ~ 1, data = umf)
```

Such a model needs confirmed detections, and sites without the species.
Check that the estimates make sense: these models can settle on a
solution in which false and true detections are swapped, and other
starting values then help.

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

``` r
hist <- pam_count_history(cfg, species = "Gracula indica")
hist$y                                  # sites x occasions
hist$effort                             # recorded hours, same shape

# count recordings with a detection instead of detected events
hist_files <- pam_count_history(cfg, species = "Gracula indica", count = "files")
```

`species` can be a scientific name, a common name or the species label,
and must identify one species. Use `thresholds =` to apply per-species
thresholds (see the next section) and `min_effort_hours` to set how much
recording makes an occasion count as surveyed.

**2. Site covariates.** Attach habitat, elevation or any other site
covariate, either when you build the history (`site_covariates =`) or
later. Rows are matched by `site_id`, so the order of your table does
not matter, and every site needs a row.

``` r
covs <- read.csv("metadata/site_covariates_habitat.csv")   # needs a site_id column
hist <- pam_add_site_covariates(hist, covs)
```

**3. Model input.**
[`pam_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)
turns the history into the three pieces that the modeling packages use:
the response `y`, the site covariates `siteCovs` and the observation
covariates `obsCovs` (`effort` and `day`).

``` r
x <- pam_model_input(hist)                          # counts, for abundance models
x <- pam_model_input(hist, binary = TRUE)           # detection / non-detection, for occupancy
x <- pam_model_input(hist, binary = TRUE, standardize = TRUE)   # covariates centered and scaled
pam_check_model_input(x)                            # dimensions, sites, values, missing data
```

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

``` r
hists <- pam_count_histories(cfg)                   # or species = c("...", "...")
x <- pam_model_input(hists, binary = TRUE)
dim(x$y)
```

**5. Several seasons.** For multi-season models, group the occasions
into seasons (primary periods).
[`pam_define_seasons()`](https://pradeeshwarrj.github.io/pamline/reference/pam_define_seasons.md)
makes one season per year or month; or give your own table with
`season`, `start` and `end` (dates). An occasion belongs to the season
that contains its first day. Seasonal covariates (for example rainfall)
go in `season_covariates`.

``` r
seasons <- pam_define_seasons(hist, by = "year")
x <- pam_model_input(hist, binary = TRUE, seasons = seasons,
                     season_covariates = data.frame(season = c("2025", "2026"),
                                                    rain = c(1210, 980)))
x$y                # sites x (seasons * occasions), for unmarked and ubms
x$y_array          # sites x seasons x occasions, for spOccupancy
x$num_primary      # number of seasons
```

Seasons with fewer occasions than the longest are padded with `NA`, and
seasons without any occasion are kept as `NA` so that the spacing is
right.

**6. Fit the model with your package.**

``` r
# unmarked: occupancy
x <- pam_model_input(hist, binary = TRUE)
umf <- unmarked::unmarkedFrameOccu(y = x$y, siteCovs = x$siteCovs, obsCovs = x$obsCovs)
fit <- unmarked::occu(~ effort ~ canopy, data = umf)

# unmarked: N-mixture abundance index
x <- pam_model_input(hist)
umf <- unmarked::unmarkedFramePCount(y = x$y, siteCovs = x$siteCovs, obsCovs = x$obsCovs)
fit <- unmarked::pcount(~ effort ~ canopy, data = umf, K = 100)

# spOccupancy: the same pieces under other names
data <- list(y = x$y, occ.covs = x$siteCovs, det.covs = x$obsCovs, coords = coords)
```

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

With few reviewed clips per species, `engine = "hierarchical"` (package
lme4) fits one mixed model to all species. Each species still has its
own curve, but a species with few clips is pulled towards the average of
the others, so 5 judged clips are enough to give it a curve. pamline
compares four models, from one curve for all species to differences
between species and between sites, and keeps the simplest that predicts
clips from recordings it has not seen about as well as the best one.
Look at `cal$selection` and `cal$quality` before you use the thresholds,
and at
[`pam_threshold_bootstrap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_threshold_bootstrap.md)
to see how steady they are.

``` r
thr <- pam_species_thresholds(cfg)                       # one row per species
thr <- pam_species_thresholds(cfg, manual = data.frame(
  scientific_name = "Gracula indica", threshold = 0.8))
pam_species_thresholds(cfg, write = TRUE)                # saves species_thresholds.csv

cal <- pam_calibrate(cfg, target = 0.9)                  # Stage 5c: logistic calibration
cal$thresholds                                           # threshold, interval, expected precision
pam_plot_calibration(cal)
thr <- pam_species_thresholds(cfg, method = "logistic")  # same table layout as above
```

Set `processing.species_thresholds_file` in the config to that file to
make Stages 4 and 6 use it, or pass `thresholds = thr` to the functions
below.

**Detections and effort per site, time bin and species.**
[`pam_detection_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detection_table.md)
is the base table for these products: detections, recordings with a
detection, recording hours and detections per hour, with zeros where a
species was not detected. The bin length defaults to
`occupancy.occasion_length_days`; use `bin_days = 7` for weeks.

``` r
tab <- pam_detection_table(cfg, bin_days = 7)
```

**Activity patterns.**
[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)
gives detections per recorded hour by hour of the day, day, week or
month, pooled over sites or per site, for daily (diel) and seasonal
patterns. A recording that starts part way through an hour or crosses
midnight is split over the hours it covers.

``` r
act <- pam_activity(cfg, by = "hour")                    # diel pattern
act_week <- pam_activity(cfg, by = "week", by_site = TRUE)
pam_plot_activity(act)
pam_plot_activity(act, species = "Gracula indica", relative = TRUE)
```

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

``` r
pam_plot_activity(act, bw = 2)           # smoother
pam_plot_activity(act, kind = "bars")    # one bar per hour
dens <- pam_activity_density(act, all_species = TRUE)
```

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

``` r
grid <- pam_activity_grid(cfg, species = "Gracula indica",
                          min_date = "2026-04-01", max_date = "2026-04-30",
                          hours = 4:8, min_confidence = 0.7)
pam_plot_heatmap(grid)
pam_plot_heatmap(grid, value = "count")
```

The rate is an activity index: it depends on how often animals call, not
only on how many there are, so compare it between periods and sites for
the same species rather than between species.

**Richness and diversity.**
[`pam_richness()`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)
gives species richness and Hill numbers for every site and time bin and
for every site over the whole survey, the expected species accumulation
over sites, and the Chao2 estimate of how many species were missed. The
site table can be joined to habitat covariates by `site_id`.

``` r
rich <- pam_richness(cfg)
rich$sites                  # richness and Hill numbers per site
rich$estimates              # observed richness, Chao2 estimate, completeness
pam_plot_richness(rich)     # accumulation curve
pam_plot_richness(rich, "sites")

# count a species only with at least 3 events in a bin; weight species equally
rich3 <- pam_richness(cfg, min_events = 3, abundance = "presence")
```

`min_events` removes species known only from a lone, possibly false,
detection, at the cost of missing rare species. With
`abundance = "counts"` (the default) the Hill numbers weight species by
their event counts, so they describe the acoustic community; use
`"presence"` when only occurrence matters. Species that are false
positives count as present in all of these numbers, so validated
thresholds matter.

------------------------------------------------------------------------

### Stage 8: Reports

Generates HTML, PDF and Excel reports. The HTML report is one file that
you can send to others and open without an internet connection. It
starts with the key findings, sentences made only from the numbers of
the run, and then shows the recording effort and data quality, the
species, the sites and their richness, the activity, how reliable the
detections are, naive occupancy, the acoustic indices (if you ran the
soundscape analysis) and the settings of the run. A section is left out
when its inputs are not there, and the end of the report says why. The
formats come from `report.formats` in the config (PDF needs a LaTeX
installation; you can also print the HTML report to PDF).

``` r
files <- pam_report(cfg)
files

pam_report(cfg, formats = "html")      # only the HTML report
pam_report(cfg, formats = "html", force = TRUE,
           sections = c("findings", "species", "activity"),
           species = c("Malabar Whistling-Thrush", "Nilgiri Flycatcher"))
```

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

``` r
pam_export_pamdp(cfg, license = "CC-BY-4.0")
pam_export_darwincore(cfg)

# audio files published online, and marked as public
pam_export_pamdp(cfg, media_url = "https://example.org/audio", file_public = TRUE)
```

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

``` r
pam_export_darwincore(cfg, archive = TRUE, license = "CC-BY-4.0",
                      contributors = data.frame(title = "Asha Nair", email = "asha@example.org"))
pam_validate_datapackage(file.path(cfg$paths$outputs, "pamdp"))
```

------------------------------------------------------------------------

## 7. Soundscape Analysis (Workflow B)

The soundscape workflow is independent of BirdNET. After Stages 0 and 1,
it computes acoustic indices for each window of each recording, then
summarizes them by hour of day and by day and night, and draws the
plots.

``` r
sc <- pam_soundscape_run(cfg)            # Stage 2b: indices per 10-minute window
vis <- pam_soundscape_run_vis(cfg)       # Stage 2c: diel plots, day/night comparison, HTML report
```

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
| `pam_birdnet_download(model)` | Setup | Download BirdNET v2.4 or BirdNET 3.0 |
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
| `pam_export_occupancy_fp(cfg)` | 6 | Tables for false-positive occupancy models |
| `pam_validation_preview(cfg)` | 5 | Count the events a round would add |
| `pam_validation_assign(cfg)` | 5 | Share the clips among reviewers |
| `pam_reviewer_pack(cfg)` | 5 | Zip file per reviewer, for other computers |
| `pam_reviewer_import(cfg, files)` | 5 | Read the verdict files that come back |
| `pam_reviewer_agreement(cfg)` | 5 | Agreement and kappa between reviewers |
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
| [`pam_label_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_app.md) | Label | Annotation app (standalone, for BirdNET training) |
| `pam_label_clips(tbl, audio_dir, out_dir)` | Label | Cut labeled clips, one folder per label |

Every function has a help page with an example you can run on
[`pam_example_project()`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md).

------------------------------------------------------------------------

## 9. Typical Workflow

``` r
library(pamline)
cfg <- pam_config_read("E:/my_pam_project/config/config.yml")

pam_standardize(cfg)               # Stage 0 (skip if your audio is already standardized)
pam_scan_audio(cfg)                # Stage 1
pam_detect(cfg)                    # Stage 3
pam_process_detections(cfg)        # Stage 4

pam_validation_draw(cfg)           # Stage 5
pam_validation_export(cfg)
pam_validate(cfg)
pam_validation_report(cfg)

occ <- pam_build_occupancy(cfg)    # Stage 6
occ$summary

hist <- pam_count_history(cfg, species = "Gracula indica")   # Stage 7
x <- pam_model_input(hist, binary = TRUE)   # input for unmarked, ubms, spOccupancy

act <- pam_activity(cfg)           # activity patterns
rich <- pam_richness(cfg)          # richness and diversity

pam_report(cfg)                    # Stage 8
```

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

``` r
# Once: create the training environment (downloads BirdNET-Analyzer and TensorFlow)
pam_birdnet_setup("training")

pam_train_app()                         # point-and-click, like the Analyzer GUI

# or from code
pam_birdnet_train_prepare("E:/clips")   # checks classes and file counts
res <- pam_birdnet_train("E:/clips", "E:/models/MyModel", test_data = "E:/clips_test")
res$evaluation$classes                  # per-class precision, recall, F1, AUPRC, AUROC
```

The training folder has one sub-folder of audio clips per class (plus a
background class such as `noise`). With a separate `test_data` folder
you get per-class results; without one, scores come from clips held out
of the training folder and are optimistic.
[`pam_birdnet_train_repeat()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_repeat.md)
trains the same classifier several times to show how much the scores
vary.

Training runs BirdNET-Analyzer 3.0 on the BirdNET 2.4 base model, the
model Stage 3 runs custom classifiers on. The Analyzer can also train on
its 3.0 model (`params = list(birdnet = "3.0")`), but such a classifier
cannot be used in Stage 3.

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

### Annotate recordings and export training clips

The clips a classifier is trained on come from recordings you have
labeled. This is also a standalone tool: no stage calls it. You can
annotate in an app, or use tables you already have from Raven or
Audacity.

``` r
pam_label_app(folder = "E:/recordings", out_dir = "E:/label_project")
```

In the app, add recordings by dropping them in or with *Browse files*
and *Browse folder* (the recordings are only read, never changed). Draw
a box around a sound in *Draw* mode, and use *Select* mode to pick, move
or resize boxes and to select several at once. Type the species and, if
you have it, the scientific name in the panel on the right. The time
axis is in seconds and the frequency axis in kHz, and you can zoom and
scroll in both. Everything is saved in the project folder as you work,
so you can close the app and open it again with the same `out_dir`. The
*Shortcuts* button lists the keys. *Export clips for training* cuts the
clips, and *Train with these clips* opens the training app on the
folder.

If you already have tables, read them instead.
[`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)
recognizes Raven selection tables, Audacity label tracks and CSV files,
keeps every row, and reports problems and recordings it cannot find. The
example below uses a generated recording and table, so it runs anywhere:

``` r
library(pamline)
dir <- file.path(tempdir(), "label_demo")
dir.create(file.path(dir, "audio"), recursive = TRUE, showWarnings = FALSE)
sr <- 16000
tone <- tuneR::Wave(left = round(8000 * sin(2 * pi * 2000 * (1:(sr * 20)) / sr)),
                    samp.rate = sr, bit = 16)
tuneR::writeWave(tone, file.path(dir, "audio", "rec1.wav"))

tbl <- pam_label_table(data.frame(
  file = "rec1.wav", start_s = c(4, 12), end_s = c(5, 13),
  low_hz = 1500, high_hz = 2500,
  common_name = c("Great Tit", "Blackbird")
))
pam_label_check(tbl, audio_dir = file.path(dir, "audio"))   # no rows: nothing wrong
#> Empty data.table (0 rows and 3 cols): row,severity,problem

res <- pam_label_clips(tbl, audio_dir = file.path(dir, "audio"),
                       out_dir = file.path(dir, "clips"), quiet = TRUE)
list.files(file.path(dir, "clips"), recursive = TRUE)
#> [1] "Blackbird/rec1_11000_00235b81.wav" "clips_manifest.csv"               
#> [3] "Great Tit/rec1_3000_4865d7e0.wav"
pam_birdnet_train_prepare(file.path(dir, "clips"), quiet = TRUE)$classes
#>       class n_audio n_other n_subdirs is_noise
#> 1 Blackbird       1       0         0    FALSE
#> 2 Great Tit       1       0         0    FALSE
```

Each annotation gets a window of `clip_s` seconds (3 by default)
centered on it, and a longer annotation is cut into consecutive windows.
The clips go straight into one folder per label, named as the label is
written in the table (made safe for Windows), and `clips_manifest.csv`
lists every clip. Two spellings of a name give two folders, so correct
the names in the table first. Recordings you mark as fully annotated can
also give background clips (`noise = "per_file"`, in a folder called
`noise`), and `test_fraction` holds whole recordings back for a test
folder. `dry_run = TRUE` shows the plan without writing anything.

The folder is then the training folder: check it with
[`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)
and train with `pam_train_app(data_dir = ...)` or
[`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md),
as above.

| Function | Purpose |
|----|----|
| [`pam_label_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_app.md) | Annotation app |
| [`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md) | Read a Raven, Audacity or CSV table, with a report |
| [`pam_label_write()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_write.md) | Write Raven, Audacity or CSV |
| [`pam_label_check()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_check.md) | Find problems in a table |
| [`pam_label_merge()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_merge.md), [`pam_label_summary()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_summary.md) | Combine tables; count by species and file |
| [`pam_label_windows()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_windows.md) | Plan the clip windows without touching audio |
| [`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md) | Cut the clips into one folder per label |

------------------------------------------------------------------------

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
