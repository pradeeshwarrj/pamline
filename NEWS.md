# pamline (development version)

## FFmpeg checks
* **New `pam_ffmpeg_available()`** returns TRUE only when FFmpeg is found, runs and can run the Stage 2 filter chain. Examples and tests now use it instead of `Sys.which("ffmpeg")`, so they are skipped, not failed, when the `ffmpeg` on the PATH is missing, a stub or a build that cannot filter.
* `pam_check_ffmpeg()` errors now name the executable that was run and show FFmpeg's own error text, instead of always advising an FFmpeg update.

## Deployment sheet checkpoint
* **New `pam_check_deployment_sheet()`** compares `deployments.csv` with the config, the config template and the audio file names, and reports what should change: misordered, missing, extra or renamed headers (with the `deployments$columns` line to use), grids that `filenames$pattern` cannot match (with a suggested pattern built from your grids and file names), date and time formats that differ from the config, coordinates, duplicate ids and overlapping deployments. `fix = TRUE` writes a corrected copy (`*_fixed.csv`) and a log of every changed cell; the original is never touched.
* `pam_scan_audio()` runs the check first and writes `outputs/deployment_check.csv`; set `deployments: strict_check: true` to stop on errors.
* **Grids that are not bare numbers are now read as written** (only spaces are trimmed), so any naming convention works (`G0059`, `TAMIN001`, `SITE-A12`); before, anything but a number became `NA`. Bare numbers are still padded and prefixed (`59` becomes `G0059`) while `deployments$grid_prefix` is set, which the template keeps at `"G"` so existing projects are unchanged. Set `grid_prefix: null` to use every grid exactly as written. The example project sheet now uses `G0059` and `G0110`.

## BirdNET model download
* **New `pam_birdnet_download()`** fetches a BirdNET model into the folder of your project (`birdnet$model_dir`, or `dest`). `"birdnet_v3.0"` downloads BirdNET+ V3.0 preview 3.1 (global, 11K species; model precision `fp16_pruned`, `fp16` or `fp32`) and its labels from Zenodo, verifies the checksum, and writes the labels file Stage 3 expects; it runs as a custom classifier. `"birdnet_v2.4"` downloads the stock BirdNET v2.4 model (`fp32`, `fp16` or `int8`) through the Python `birdnet` package. `dry_run = TRUE` shows the plan and the size first, and in an interactive session you are asked to confirm. **New `pam_birdnet_models()`** lists the choices.
* **Stage 3 can run the stock v2.4 model** without a custom classifier: set `birdnet: model: "birdnet_v2.4"` (plus `precision` and `lang`). The default `model: "custom"` is unchanged, and the settings are recorded in `run_settings_*.yml`.
* `pam_birdnet_doctor(cfg = )` also checks that the configured model is in place.

## Activity density
* **The activity pattern by hour of day is now a smooth kernel density curve instead of bars**, in `pam_plot_activity()`, in the HTML and PDF report (Activity Patterns, and the all-species chart under Detections) and in a new `Activity_Density` sheet of the Excel report. The curve uses a circular kernel (23:00 and 01:00 are neighbors; Ridout and Linkie 2009), is corrected for the recording effort of each hour, has an area of 1 so species can be compared by timing, leaves hours without recordings blank and is dashed when it rests on fewer than 10 detections. `bw` sets the smoothing (default a standard deviation of 1 hour) and `kind = "bars"` brings back the bars.
* **New `pam_activity_density()`** returns the curves as a table: smoothed detections per recorded hour, the density, the number of detections and whether the curve is reliable, with an optional "All species" curve.

## Heatmap by date and hour
* **New `pam_activity_grid()` and `pam_plot_heatmap()`** show detections by date (horizontal axis) and hour of the day (vertical axis), one panel per species, similar to `birdnet_heatmap()` in the birdnetTools package. The color is detections per recorded hour, so days with different recording effort can be compared; hours that were recorded without a detection get the lightest color and hours that were not recorded stay gray. You can limit the dates (`min_date`, `max_date`), the hours (`hours`), the species, and the confidence (`min_confidence`, or per-species `thresholds`), pick one site with `by_site = TRUE`, and plot raw counts (`value = "count"`) or each species' rate relative to its peak (`relative = TRUE`).

## Export (pamDP and Darwin Core)
* **New `pam_export_pamdp()`** writes the results as `deployments.csv`, `media.csv` and `observations.csv`, using the field names of pamDP (the layout of the Python package pamflow, Betancourt et al. 2026, adapted from Camtrap DP), plus a Frictionless `datapackage.json` with table schemas, keys and the allowed values. Deployments come from the deployment sheet, media from the Stage 1 master table and observations from the Stage 4 events; times carry the project's UTC offset. Events you judged correct in Stage 5 are written as human-verified and incorrect ones are left out (`use_validation = FALSE` turns this off). The tables are checked (required fields, unique IDs, keys, ranges) before anything is written. Fields pamline does not know are left empty.
* **New `pam_export_darwincore()`** writes a flat `occurrence.csv` with Darwin Core terms from the same observations, for GBIF publishing tools such as an IPT.
* New `export` section in the config (`license`, `file_public`, `media_url`, `title`). New dependency: `jsonlite`.

## Calibration (Stage 5c)
* **New `pam_calibrate()`** relates the reviewed verdicts of Stage 5 (correct or incorrect) to the detector score with a logistic regression, one model per species, and solves each model for the score at which a detection has a chosen probability of being correct (default 0.9; Wood and Kahl 2024, Navine et al. 2024). It returns the thresholds with an interval, the fitted curves, and the expected precision of the events kept. Species without enough reviewed samples, with no positive slope, or with a perfectly separated fit get the default threshold, and `reason` says why (and flags a species whose reviewed samples were all correct or all incorrect). `pooled_fallback = TRUE` gives them the threshold of a pooled model fitted on all species instead, but only when that model's slope is significant; it is off by default because it assumes all species share one curve. New `pam_plot_calibration()` draws the curves, and a new `calibration` section in the config sets the defaults.
* **`pam_species_thresholds(method = "logistic", target = )`** uses this calibration and returns the same table, so Stages 4 and 6 read the file as before. The default stays `method = "plateau"`.

## Stage 5c and export follow-ups
* **`pam_calibrate()`** now reports, per species, the status of its own model (`model_status`), the reviewed counts (`n_correct`, `n_incorrect`) and the AUC, and with `write = TRUE` saves one calibration plot per species in `calibration_plots/`. A species' own model must now have a significant slope (`own_max_p`, default 0.05, also `calibration: own_max_p` in the config); otherwise its status is `weak_slope` and it falls back to the default threshold (or the pooled model), as other species without a usable model do. Use `own_max_p = Inf` for the old behavior.
* **New `pam_calibrated_probability()`** adds the fitted probability of being correct to each detection.
* **New `pam_validate_datapackage()`** checks `datapackage.json` and its CSV files offline against the Data Package and Table Schema rules; `pam_export_pamdp()` runs it after writing (`validate = FALSE` turns it off) and warns about problems.
* **`pam_export_darwincore(archive = TRUE)`** also writes `meta.xml` and `eml.xml` (title, creators, abstract, license, bounding box and recording period, all from your project or arguments), so the folder can be zipped into a Darwin Core Archive. `xml2` is now suggested (tests only).

## Examples
* The example project, help-page examples, tests, README and vignette now use Western Ghats birds (Malabar Parakeet, Malabar Gray Hornbill, Southern Hill Myna) and coordinates in the Anamalai hills, instead of the Nicobar Islands.

## Soundscape indices (Stage 2b)
* **Faster.** The indices are now computed with a few whole-window FFTs instead of `seewave`/`soundecology` calls that each rebuilt their own spectrogram, filtered with a 1024-point STFT and looped in R. ACI, ADI, AEve, Bio and NDSI equal the `soundecology` values on the same audio; about 3x faster per file in R.
* **New `soundscape$engine: "maad"`** computes the same indices in 'Python', with the same values as the R engine (checked on 1094 windows of real recordings; differences only in the last digits). ACI comes from scikit-maad (Ulloa et al. 2021); ADI, AEve, Bio, NDSI, H and M are ports of the `soundecology` and `seewave` formulas, because scikit-maad defines them differently. It reads each 10-minute window in one go, takes every second sample for 48 to 24 kHz, and keeps one math thread per worker. Set it up once with `pam_birdnet_setup("soundscape")`; `pam_birdnet_doctor()` reports it. The default stays `"r"`, which needs no 'Python'. New `soundscape$batch_size` sets how many files are processed between checkpoints; keep it at least as large as `workers`. On a pilot of 1-hour 48 kHz recordings the old code managed about 70 files per hour, the new R engine about 300 and the maad engine about 500 (8 workers). Beyond about 8 workers the gain is small, because the computer's memory bandwidth, not the processor count, sets the limit.
* **No more tiny last windows.** A file whose length ends in a sliver (for example 40 minutes and 0.26 s) used to get a last window of a fraction of a second, with missing ACI and NDSI and meaningless values for the other indices. A last window shorter than 5 s is now left out (both engines); a file that is shorter than 5 s as a whole keeps its one window. Re-run Stage 2b to drop the slivers from older results. The maad engine also reports a file whose header claims an impossible length (more than a week) as corrupt instead of trying to allocate terabytes.
* **Indices listed without settings were dropped.** In `soundscape$acoustic_indices`, an index written as `ACI:` (no settings) was removed when the config was merged with the template, and template indices you had not listed were added. The list in your config is now taken as it is.
* **H was always missing.** The acoustic entropy H was computed with a wrong call and came out as `NaN`; it is now spectral entropy times temporal entropy, as `seewave::H()`.
* **M was about 1000 times too small.** The high-pass filter returned the signal divided by its window length (1024), which only M (median amplitude envelope) depends on. M is now on the scale of `seewave::M()` (a fraction of full scale).
* The high-pass now keeps the full length of every window; before, a window whose length was not a multiple of 256 samples (for example the last, shorter window of a file) was silently left unfiltered. Values of the other indices change by less than 0.2% because of the filter. Re-run Stage 2b for a project rather than resuming an old run, so all windows use the same method.

# pamline 0.6.1

Patch release made in response to the CRAN review of 0.6.0 (which was not published on CRAN).

## Breaking change
* **No default write locations (breaking).** `pam_config_read()` and `pam_load_config()` now need the path to your config file; they no longer look for `config/config.yml` in the working directory or fall back to the template. A relative `paths$project_root` is resolved against the folder holding the config file (the template now uses `".."`, the folder above `config/`), never the working directory. `pam_standardize()` and `pam_standardization_app()` have no default `data/...` folders: give the folders as arguments or in `cfg` (a dry run needs only `raw_dir`). The soundscape functions stop with a message when the configuration has no `project_root`.

## Bug fixes
* `pam_report()`: all `has_*` guards are defined at the top of the report template, so sections whose chunk options refer to them no longer fail when they are rendered before their check chunks.
* `data.table (>= 1.16.0)` is now required: `rbindlist(ignore.attr = TRUE)`, used by `pam_inspect_raw()` and `pam_standardize()`, does not exist in older versions.
* `pam_check_ffmpeg()` runs its filter test with `-nostdin`, so 'FFmpeg' can no longer read from R's standard input (this corrupted the example script under `R CMD check` on machines with 'FFmpeg' installed).

## CRAN compliance
* The Description no longer starts with "Tools for", and software names are in single quotes ('BirdNET', 'Python', 'shiny', 'Excel', 'HTML', 'PDF').
* Internal helpers no longer use `<<-`; results are collected in a local environment. Parallel filter workers run `pam_filter_one()` in the base environment instead of the global one.

# pamline 0.6.0

## Ecological products
* **`pam_species_thresholds()`** chooses a confidence threshold for each species from the Stage 5 validation. For each species it takes the lowest confidence whose estimated precision is within `tolerance` (0.05) of that species' own best, so no precision target is needed. Species with too little validation get the global threshold (the `reason` column says why), and a `manual` table overrides any species. `write = TRUE` saves `species_thresholds.csv`, which can be used as `processing.species_thresholds_file`.
* **`pam_detection_table()`** gives one row per site, time bin and species with detections, recordings with a detection, recording effort and detections per hour (zeros included). The bin length defaults to `occupancy.occasion_length_days` (1 day) and can be set with `bin_days`. It is the base for the planned activity, richness and abundance functions.
* **`pam_activity()`** gives detections per recorded hour for each species by hour of the day, day, week or month (pooled over sites or per site), for daily and seasonal activity patterns. Recording effort is split over the clock hours each recording covers, so recordings that start part way through an hour or cross midnight are counted correctly. It accepts the same species selection and thresholds as the table, and returns a relative activity index (1 = the species' peak). **`pam_plot_activity()`** draws it.
* **`pam_richness()`** gives species richness and Hill numbers (orders you choose, default 1 and 2) for every site and time bin and for every site over the whole survey, the expected species accumulation over sites, and the Chao2 estimate of how many species were missed. A species counts as present in a bin only with at least `min_events` events (default 1), and Hill numbers can weight species by their event counts or by presence only. The site table can be joined to habitat covariates by `site_id`. **`pam_plot_richness()`** draws the accumulation curve or richness per site.

## Stage 7: input for occupancy and abundance models
pamline prepares the data; it does not fit the models and does not depend on any modeling package.

* **`pam_count_history()`** builds the count history of one species (detections or recordings with a detection per site and occasion, `NA` where a site was not surveyed) with matching matrices of recording effort and days. **`pam_count_histories()`** does it for many species in one pass over the detections, on a shared grid of sites and occasions. **`pam_as_count_history()`** wraps counts from another source, and **`pam_add_site_covariates()`** attaches covariates by `site_id` later.
* **`pam_model_input()`** turns histories into `y`, `siteCovs` and `obsCovs` (counts or detection / non-detection, optionally standardized and written to CSV). For several species `y` is a species x site x occasion array. With `seasons` it groups occasions into primary periods for multi-season models and returns both the wide matrix (for `unmarked` and `ubms`) and arrays (for `spOccupancy`), padded to equal length, with optional season covariates as yearly site covariates. **`pam_define_seasons()`** builds seasons by year or month.
* **`pam_check_model_input()`** checks dimensions, site and occasion matching, response values and missing values before the input goes to a modeling package.

## Shiny apps
* **The standardization, validation and annotation apps now look like the training app**: a centered page with the pamline logo, a light and dark mode switch, one card per setting, pill-style choices and the same pastel colors. The standardization app has folder buttons and number cards for the scan; the validation and annotation apps show a progress bar, the spectrogram and the audio above the controls. What the apps save and how they work is unchanged.
* **All app texts are translatable.** `pam_standardization_app()`, `pam_validate()` and `pam_annotate()` take a `lang` argument, and their texts live in `inst/i18n/<code>.yml` with the training app's. Values saved in your result files (such as the "none" choice for the true species) stay in English.

## Occupancy occasions
* **Stage 6 now uses `occupancy.occasion_length_days`.** Until now `pam_build_occupancy()` always used one-day occasions and ignored the setting. Occasions are now blocks of that many days, starting on the first recorded day and the same for every site; `min_effort_hours` applies to the whole occasion. With the default of 1 day the results are unchanged. Existing occupancy outputs are kept unless you pass `force = TRUE`.

## Reports and guide
* **`pam_report()` has new sections**: species richness and diversity (per-site table, Hill numbers, species accumulation and the Chao2 estimate), activity patterns (detections per recorded hour by hour of day and by week) and the per-species thresholds saved by `pam_species_thresholds()`. The Excel workbook gets matching sheets. A section is left out, and noted in the log, when its inputs are missing.
* The guide and README describe the new functions: Stage 7 model input, thresholds, activity and richness, plus `pam_audio_history()` in the function reference and FAQ, and the occasion length of Stage 6.

## Package and CRAN preparation
* BirdNET is cited (Kahl et al. 2021, doi:10.1016/j.ecoinf.2021.101236) in the description, help pages, README and guide.
* `pam_birdnet_setup()` asks for confirmation before downloading (about 1 GB) in interactive sessions.
* Random samples use `withr::with_seed()`, so your session's random seed is no longer changed.
* Updated description, citation (with ORCID) and `SystemRequirements`; `ubms` and `spOccupancy` removed from Suggests.

# pamline 0.5.0

## Audio history
* **`pam_audio_history()`** shows what happened to each audio file across the workflow: standardization, scan and QC flags, filtering, detection, cleaning, validation, recall annotation and whether it went into the occupancy histories. It is built from the files the stages already write, so it works on existing projects and writes nothing unless you pass `write = TRUE` (which saves `metadata/audio_history.csv`). Use `file =` to look at one file and `wide = TRUE` for one row per file with a status column per stage.

## Stage 5c and export follow-ups
* **`pam_calibrate()`** now reports, per species, the status of its own model (`model_status`), the reviewed counts (`n_correct`, `n_incorrect`) and the AUC, and with `write = TRUE` saves one calibration plot per species in `calibration_plots/`. A species' own model must now have a significant slope (`own_max_p`, default 0.05, also `calibration: own_max_p` in the config); otherwise its status is `weak_slope` and it falls back to the default threshold (or the pooled model), as other species without a usable model do. Use `own_max_p = Inf` for the old behavior.
* **New `pam_calibrated_probability()`** adds the fitted probability of being correct to each detection.
* **New `pam_validate_datapackage()`** checks `datapackage.json` and its CSV files offline against the Data Package and Table Schema rules; `pam_export_pamdp()` runs it after writing (`validate = FALSE` turns it off) and warns about problems.
* **`pam_export_darwincore(archive = TRUE)`** also writes `meta.xml` and `eml.xml` (title, creators, abstract, license, bounding box and recording period, all from your project or arguments), so the folder can be zipped into a Darwin Core Archive. `xml2` is now suggested (tests only).

## Examples
* **`pam_example_project()`** builds a tiny synthetic project (six short WAV files from two grids, a deployment sheet and a config) in a temporary folder. It needs no FFmpeg, Python or internet, so help-page examples and tests can run anywhere.
* Runnable examples were added to the config, audio, filename-parsing, deployment, QC, scan, checkpoint and logging functions, and to the detection cleaning, validation, recall and occupancy functions (the example project includes a small BirdNET-style detections file for them).
* Examples that need FFmpeg, `rmarkdown` or `soundecology` run only when those are available (`\donttest` plus a check), the Shiny apps have `if (interactive())` examples, and functions that need the BirdNET Python environment keep `\dontrun`. Functions that need FFmpeg, Python or an interactive session get guarded examples in later batches.
* README: the deployment-sheet example gave the grid as `G0059`; the sheet expects a number (`59`).

## Standalone BirdNET model training (not a workflow stage)
Training your own classifier is a separate tool. No workflow stage calls it and the workflow runs without it; the trained model is used by pointing the `birdnet:` config section at it. `pam_birdnet_setup("training")` creates the training environment.

* **Training app.** `pam_train_app()` is a Shiny app laid out like the Analyzer GUI's training tab: choose the data, set the options, watch live progress and learning curves, repeat a training to see how much the scores vary, compare earlier runs, and copy the config lines for the new model. The interface text lives in `inst/i18n/` (English included; other languages can be added by translating one file).
* `pam_birdnet_train_prepare()`, `pam_birdnet_train()`, `pam_birdnet_train_metrics()` and `pam_birdnet_train_repeat()` run BirdNET-Analyzer's own `birdnet-train` command, with the same defaults and results as the Analyzer GUI (version 2.4.0). Every run keeps a log and a record of what was run.
* **Per-class test results.** With a separate test folder, `pam_birdnet_train()` returns `evaluation`: precision, recall, F1, AUPRC and AUROC for every class plus the macro average, read from the Analyzer's `<output>_evaluation.csv`. The training app shows them on the Results tab (best threshold per class or 0.5) with the confusion counts.

## BirdNET without birdnetR
* **birdnetR is no longer used.** Stage 3 runs the Python `birdnet` package (0.2.x) directly through a small batch script shipped with pamline (`inst/python/pam_birdnet_predict.py`). Detections are identical to birdnetR's on the pilot data and the run is faster.
* **Own Python environment.** `pam_birdnet_setup()` creates private virtual environments (inference and training) with `uv`; `pam_birdnet_doctor()` checks the machine and the environments.
* **Worker control.** `birdnet$workers` sets the number of worker processes; if unset, half of the physical cores are used. New options: `top_k`, `py_batch_size`, `n_producers`, `sigmoid_sensitivity`, `device`, `python_env`. `batch_size` and `tflite_threads` were birdnetR settings and are ignored.
* **Benchmark.** `pam_birdnet_benchmark()` measures throughput for several worker counts and estimates the time for the whole archive.
* **Clearer errors.** `pam_detect()` now names missing configuration entries.
* **No leftover processes.** Interrupting a run (Esc) stops BirdNET and all its worker processes; `pam_birdnet_cleanup()` stops workers left behind by an earlier crash.


# pamline 0.4.0

## Stage 00 Data Triage & Standardization
* **Audio Standardization Engine**: Added `pam_standardize()` to process multi-format field audio (WAV, FLAC, MP3) into uniform 48 kHz Mono WAV format while keeping raw audio files strictly read-only.
* **Raven Compass Triage App**: Added `pam_standardization_app()`, an interactive Shiny app with `[Inspect]`, `[Convert]`, and `[Log]` tabs.
* **Automatic Isolation**: Short files (< 60 seconds) or corrupt audio are automatically segregated into `data/isolated/`.
* **Metadata Parsing**: Added `pam_parse_datetime()` and `pam_extract_grid()` to extract timestamps and deployment/sensor IDs directly from filenames.

## Infrastructure, Branding & Documentation
* **Package Logo**: Integrated hexagonal logo (`man/figures/logo.png`) and site favicons.

## Compliance & Maintenance
* Standardized log outputs with strict uppercase log levels (`"INFO"`, `"WARN"`, `"ERROR"`).
* Ensured pure ASCII compliance across all `.R` files and Shiny interfaces.


# pamline 0.3.0

## Major Features

- **FLAC compatibility**: All 8 pipeline stages now natively support `.flac` files alongside `.wav`.
- **Audio Utilities Module (`R/utils_audio.R`)**: Added `pam_read_audio()`, `pam_audio_info()`, `pam_cut_audio()`, `pam_list_audio()`, and `pam_is_flac()` for unified audio I/O.
- **Stage 1 (Scan)**: Vectorized header reading via `av` and `tuneR`.
- **Stage 2 (Filter)**: Dynamic FFmpeg codec branching (`-c:a flac` vs `-c:a pcm_s16le`).
- **Stage 2b (Soundscape)**: PSOCK worker export env with FLAC decoding.
- **Stage 5 (Validation)**: Format-preserving clip export and on-the-fly FLAC -\> WAV transcoding for Shiny browser playback.

# pamline 0.2.0

## Major Features

- **Workflow B: Soundscape Analysis** introduced.
- **Stage 2b (Soundscape Indices)**: Added `pam_soundscape_run()` to compute ACI, ADI, AEve, Bio, H, M, and NDSI following Bradfer-Lawrence et al. (2019).
- **Stage 2c (Soundscape Visualizations)**: Added `pam_soundscape_run_vis()` and `pam_soundscape_report()` to generate automated 24-hour diel profiles, Day/Night comparisons, and HTML diagnostic reports.

## Performance & Optimizations

- Implemented 1-minute sub-windowing for high-performance memory safety.
- Optimized audio high-pass filtering (500 Hz) at the sub-window level.
- Added dynamic downsampling (to 24 kHz) for ecoacoustic frequency bounds, increasing processing speed by 10x-15x.
- Checkpointing mechanism (`done.txt`) implemented for crash-resilient resuming.

# pamline 0.1.0

- First release.
- **Stage 1 (Scan)**: Audio scanning and QC (`pam_scan_audio()`).
- **Stage 2 (Filter)**: High-pass filtering (Optional) (`pam_filter_audio()`).
- **Stage 3 (Detection)**: BirdNET batch detection with parallel workers and resume support (`pam_detect()`).
- **Stage 4 (Process Detection)**: Detection cleaning, filtering, and merging (`pam_process_detections()`).
- **Stage 5 (Validation)**: Interactive validation app with precision metrics (`pam_validation_draw()`, `pam_validation_export()`, `pam_validation_app()`, `pam_validation_metrics()`).
- **Stage 6 (Occupancy detection History)**: Occupancy detection histories and covariates (`pam_build_occupancy()`).
- **Stage 8 (Report)**: HTML and Excel reports (`pam_report()`).
- Config-driven pipeline — all settings in a single YAML file.
- R CMD check clean (0 errors, 0 warnings, 0 notes).
- Tested on pilot data.
