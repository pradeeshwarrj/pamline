# Changelog

## pamline 1.4.0

### Validation: know what you will review, and what the result is worth

- **[`pam_validation_preview()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_preview.md)
  counts a round before you draw it**: how many events and species it
  would add, how many are already drawn or waiting for a verdict, and
  the numbers per species and confidence band. It takes the arguments of
  [`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
  and writes nothing.

- **The weighted precision has an interval.**
  `pam_validation_metrics()$thresholds` gets `ci_low`, `ci_high`,
  `n_judged`, `n_recordings` and `n_eff`. The interval is the wider of a
  bootstrap over whole recordings (clips of one recording are not
  independent) and a Wilson interval on the effective sample size.
  `precision_est` itself is unchanged.

- **`by_source` gets a weighted precision** (`precision_weighted`,
  `weighted_low`, `weighted_high`) next to the raw share of correct
  clips, which describes the sample and not your detections.

- **New
  [`pam_validation_weights()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_weights.md)**
  gives each sampled event its inclusion probability and weight, over
  all rounds together. Sample files from earlier versions work.
  `validation_samples.csv` gets `n_stratum`;
  [`pam_validation_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_report.md)
  warns when the detections changed since the samples were drawn.

- **New
  [`pam_review_support()`](https://pradeeshwarrj.github.io/pamline/reference/pam_review_support.md):
  what still needs review.** It says how many more clips to review, per
  species and band, to reach `validation: min_judged_per_cell`
  (default 10) and a precision interval no wider than
  `validation: max_ci_width` (default 0.3).
  [`pam_validation_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_report.md)
  writes it to `still_to_review.csv`, and
  `pam_validation_draw(strategy = "gaps")` draws exactly those clips.

- **New by-day rounds: `pam_validation_draw(strategy = "occasion")`.**
  They draw whole days at random, in each site and month, and review
  every event at or above `validation: occasion_threshold` (default 0.5)
  in them, so the verdicts show on which days a species was really
  there. `n_occasions` sets the days per site and month, and the preview
  says how many clips they bring. By-day and other rounds can be mixed;
  `inclusion_prob` in `validation_samples.csv` and the weighted
  precision account for both.

### Several reviewers (optional)

- **Share the clips among reviewers.** List them in
  `validation: reviewers` (or call
  [`pam_validation_assign()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_assign.md)),
  and set in `validation: overlap` which share of the clips everybody
  reviews (default 0.1). Each reviewer opens
  `pam_validate(cfg, reviewer = "Asha")` and sees only their own clips.
  Without reviewers nothing changes: one person, one
  `validation_results.csv`, as before.
- **Reviewers on other computers.**
  [`pam_reviewer_pack()`](https://pradeeshwarrj.github.io/pamline/reference/pam_reviewer_pack.md)
  writes one zip file per reviewer with the clips and spectrograms. The
  reviewer opens `review.html` in a web browser, with nothing to
  install, or `pam_validate(pack = "...")` in R, and sends back one CSV
  file;
  [`pam_reviewer_import()`](https://pradeeshwarrj.github.io/pamline/reference/pam_reviewer_import.md)
  checks it and adds it to the project. The clips carry no metadata and
  the table no confidence scores.
- **[`pam_reviewer_agreement()`](https://pradeeshwarrj.github.io/pamline/reference/pam_reviewer_agreement.md)**
  gives the agreement of each pair of reviewers and Cohen’s or Fleiss’
  kappa.
  [`pam_validation_consensus()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_consensus.md)
  combines the verdicts (`validation: consensus`, `"all_agree"` or
  `"majority"`); clips without agreement stay out of the precision until
  somebody settles them with `pam_validate(cfg, adjudicate = TRUE)`.

### Calibration shared by all species (optional)

- **New `calibration: engine: "hierarchical"`** (also the `engine`
  argument of
  [`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md))
  fits one mixed model to all species, so a species with few judged
  clips borrows strength from the others. Four candidates, from one
  curve for all to differences between species and between sites, are
  compared by cross-validation on whole recordings. The default stays
  `"per_species"`. It needs the lme4 package.
- **The result says how well it works**: `selection` compares the
  candidates, `quality` compares predicted and observed shares of
  correct clips per species, month and site.
- **New
  [`pam_threshold_bootstrap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_threshold_bootstrap.md)**
  shows how much each species’ threshold moves when other recordings had
  been reviewed.

### A new report

- **[`pam_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)
  has a new design.** The HTML report opens with key findings, sentences
  made only from the numbers of the run, and then shows recording effort
  with data quality checks and cleaning steps, species (with a
  spectrogram and the sound of a clip for the six most detected), sites
  and richness, activity, how reliable the detections are, occupancy,
  the acoustic indices of Stage 2b, and the settings of the run. Tables
  can be sorted and searched. It is one file that works without an
  internet connection.
- **Choose what goes in**: `sections`, `top_n`, `species` and `clips`,
  as arguments or in the `report` section of the config. A section
  without data is left out and named at the end with the reason.
- **The report now includes the calibration, weighted precision with
  intervals and what still needs review.**
- **The Excel workbook** gets a cover, the key findings, the settings,
  the data quality checks and a sheet with one row per species. The
  sheets of earlier versions keep their names.

### Occupancy

- **New
  [`pam_export_occupancy_fp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_occupancy_fp.md)
  for occupancy models that allow false positives.** It writes, per
  species, a site by occasion table with 0 (no detection), 1 (detected,
  not confirmed) and 2 (confirmed by a reviewer), in the layout that
  [`unmarked::occuFP()`](https://ecoverseR.github.io/unmarked/reference/occuFP.html)
  takes, with the events, verdicts, annotated segments and a
  `schema.json` for other models.
- **Histories can count calibrated probability.** With
  `occupancy: detection: "p_correct"`, an event counts when its
  calibrated probability of being correct is at least `occupancy: p_min`
  (default 0.5). The default stays the confidence threshold.
  `occupancy_summary.csv` gets `detection_rule`.
- `recall_segments.csv` gets `site_id`, `occasion_id` and
  `inclusion_prob`.
- **Choose the species that get a detection history**:
  `occupancy: species` (also the `species` argument of
  [`pam_build_occupancy()`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md))
  takes `"all"` (the default), `"none"` (effort and covariate tables
  only) or a list of scientific or common names. A rebuild removes the
  history files of species that are no longer selected.
- **Fixed: per-species thresholds were ignored** when the detections
  carry names such as `Genus species_Common name`, as Stage 4 writes
  them. Every species then used the global threshold. Species are now
  matched by scientific name, and the log says how many matched.
  **Rebuild the histories with `force = TRUE` if you use
  `processing: species_thresholds_file`.**

## pamline 1.3.1

### BirdNET 2.4 and 3.0 as equal choices, both fast by default

- **New `birdnet: library: "onnx"`** runs the official BirdNET 3.0 on
  ONNX Runtime. It is valid only with `model: "birdnet_v3.0"`;
  [`pam_config_validate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_validate.md)
  and `pam_detect_settings()` reject it for BirdNET 2.4 and custom
  classifiers. On one 24-core PC (fp32, 12 workers, `py_batch_size = 1`)
  ONNX ran 54 segments per second against 33 to 40 on LiteRT, with the
  same detections (largest confidence difference 0.0003).
- **`birdnet: library` defaults to the fastest available** (was
  `"tflite"`). `null` or unset now means ONNX for `birdnet_v3.0` and
  LiteRT for BirdNET 2.4 and custom classifiers; int8 models stay on
  `"tflite"` when the library is not set, because int8 results differ on
  LiteRT. Set `"tflite"` to use TensorFlow as before. **Existing
  projects that did not set `library` now run on LiteRT or ONNX;
  detections matched TensorFlow in parity tests.**
- **`pam_birdnet_download("birdnet_v3.0")` fetches the ONNX file** (new
  `library` argument, taken from `cfg$birdnet$library` when set);
  [`pam_birdnet_doctor()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md)
  looks for the file of the configured library. `pam_birdnet_predict.py`
  accepts `--library onnx` for `--stock --version 3.0`, also with
  `--download` and `--check`.
- **Default workers are half of the physical cores, at most 12** (was
  half of the physical cores). More workers did not help on a 24-core
  PC, and each one holds a copy of the model. A value you set is still
  respected. The defaults `precision: "fp32"` and `py_batch_size: 1` are
  the fastest on a CPU; for BirdNET 3.0, `fp16` halves the download but
  ran about 2 times slower.
- **The documentation presents 2.4 and 3.0 as equal choices.** 2.4:
  about 6,500 species, about 4 times faster per segment, your 2.4
  thresholds and species lists keep working. 3.0: 11,725 classes and
  wider coverage, slower, labels and scores differ, so recalibrate
  (Stage 5c).

### Honest ETA in Stage 3

- **The
  [`pam_detect()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)
  log reports audio, not files.** Each batch line shows the audio hours
  done of the total, the speed in audio seconds per second (x real
  time), files per hour and an ETA from the audio still to do, for
  example
  `41.2 of 368.1 h audio done | 95 x real time | 160.3 files/h | ETA 3:25`.
  It uses `duration_s` from the Stage 1 master table; without it the ETA
  counts files.

## pamline 1.3.0

### Validation samples from the species list

- **New `validation: source`** (`"auto"`, `"pool"` or `"species_list"`,
  also the `source` argument of
  [`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)).
  With a species list, a round can draw only from the species on it, so
  the review effort goes to the species that can occur at your study
  area. `"auto"`, the default, uses the list when one is set and the
  whole pool otherwise. **With `"auto"`, a project that sets
  `processing: species_list_file` now gets a validation pool of the
  listed species only; use `source: "pool"` for the earlier behaviour.**
  Listed species with no detections are only reported, and more than
  half the names matching nothing gives a warning.
- **New `validation: species_list_file`** (and the `species_list`
  argument of
  [`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md)
  and
  [`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)).
  The list is taken from the argument, then
  `validation: species_list_file`, then `processing: species_list_file`;
  Stage 4 and the validation read it through the same code. A species on
  `processing: species_whitelist` counts as on the list.
- **[`pam_validation_pool()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_pool.md)
  gets an `on_list` column** (TRUE or FALSE; NA when there is no list).
  The pool itself is not filtered.
- **`validation_samples.csv` gets `source` and `on_list`.** Files from
  earlier rounds still work; their rows have NA in both. The review app
  does not show either.
  [`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
  returns the events and species on and off the list as the attribute
  `"list_report"`.
- **[`pam_validation_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_metrics.md)
  returns `by_source`**, precision by sampling source and `on_list`, and
  [`pam_validation_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_report.md)
  writes it to `precision_by_source.csv`. `cells` gets `on_list`;
  `n_pool` and the interval maths are unchanged.

### Official BirdNET 3.0

- **`birdnet: model: "birdnet_v3.0"` runs the official BirdNET 3.0**
  (11,725 classes: 11,709 animal species and 16 non-animal sound
  classes; Apache-2.0) as a stock model, like `"birdnet_v2.4"`.
  `pam_birdnet_download("birdnet_v3.0", cfg = cfg)` has the Python
  package download it into `model_dir` (fp32 about 350 MB, fp16 about
  170 MB; there is no int8 file). `precision` and `lang` follow the 3.0
  model’s lists, `library` applies, and TFLite runs 3.0 with
  `py_batch_size = 1`. It needs the birdnet 1.7 inference environment.
- **3.0 does not continue 2.4.** It has other classes in another order,
  and its scores are not on the 2.4 scale. Species lists, thresholds and
  validations made with 2.4 or with the old preview do not carry over:
  redo the calibration of Stage 5c when you change models.
  [`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)
  still uses the BirdNET 2.4 location model.
- **The BirdNET+ V3.0 preview 3.1 is deprecated.** Its download is now
  `pam_birdnet_download("birdnet_v3.0_preview")`, which warns, still
  works and is used as a custom classifier. It will be removed in the
  next release, and its labels differ from the final 3.0.
  [`pam_birdnet_models()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_models.md)
  lists it under that name.

### birdnet 1.7

- **Stage 3 runs on the `birdnet` Python package 1.7** (was 0.2.16).
  `pam_birdnet_setup("inference")` installs `birdnet[tf]>=1.7,<1.8`, and
  [`pam_birdnet_doctor()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md)
  flags an inference environment with an older birdnet; run
  `pam_birdnet_setup("inference", recreate = TRUE)` to update it. The
  training environment also gets `birdnet>=1.6,<1.8`. In a test on stock
  fp32, a custom classifier and the same files, 1.7 gave the same
  detections as 0.2.16 (confidence differences up to 0.000004).
- **New `birdnet: library`** (`"tflite"`, the default, or `"litert"`)
  chooses the interpreter that runs the TFLite models. LiteRT needs no
  TensorFlow in the environment and was about 4 times faster on CPU in a
  test; fp32 and custom classifiers gave the same detections as
  TensorFlow. Use fp32 with LiteRT: int8 results differ from TensorFlow
  (confidence differences up to about 0.07).
- **Custom classifiers are loaded with `version = "auto"`**: the package
  reads from the file whether the classifier is built on BirdNET 2.4 or
  3.0. `model_version` in the config still overrides it. The doctor
  probe also reports `ai-edge-litert` and `onnxruntime` when installed.

## pamline 1.2.0

### New features

- **New
  [`pam_label_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_app.md)**,
  a Shiny app for annotating recordings on a spectrogram. Draw a box
  around a sound, set its species, scientific name, sound type, sex,
  life stage, confidence and notes, and move, resize, select and edit
  boxes singly or several at once. The time axis is in seconds (minutes
  and seconds once past a minute) and the frequency axis in kHz, with a
  tag on every box. You can zoom and scroll in time and frequency, undo
  and redo up to 100 changes, use keyboard shortcuts, and play the view
  or the selected box. Work is saved as you go and resumes from the
  project folder. It imports and exports Raven, Audacity and CSV, and
  *Export clips for training* shows the number of clips per label before
  it cuts them.
- **New annotation-table functions.**
  [`pam_label_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_table.md)
  is the one table all formats are converted to.
  [`pam_label_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_read.md)
  reads Raven selection tables (including `Begin File` and
  `File Offset (s)`), Audacity label tracks and CSV files given a column
  mapping; it keeps every row and reports problems and recordings it
  cannot find.
  [`pam_label_write()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_write.md)
  writes Raven, Audacity or CSV.
  [`pam_label_check()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_check.md),
  [`pam_label_merge()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_merge.md),
  [`pam_label_summary()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_summary.md),
  [`pam_label_class_name()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_class_name.md),
  [`pam_label_detect_format()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_detect_format.md)
  and
  [`pam_label_columns()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_columns.md)
  check, combine and describe tables. The frequency lines of Audacity
  label tracks follow Audacity’s documented format and are not verified
  against every Audacity version.
- **New
  [`pam_label_clips()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_clips.md)**,
  with
  [`pam_label_windows()`](https://pradeeshwarrj.github.io/pamline/reference/pam_label_windows.md)
  for the planning step, cuts labeled sounds into one folder of clips
  per label, the layout the training tool needs. Windows are centered on
  the annotation and kept inside the recording; long annotations are cut
  into consecutive windows and close annotations of one species are
  merged, or whole recordings can be cut into tiles. Clips are 16-bit
  WAV or FLAC, sample-exact for WAV, with a manifest, optional
  background clips from fully annotated recordings, an optional held-out
  test folder, a dry run, and a choice of what to do with clips that
  already exist. The folder of each clip is the label exactly as written
  in the table.
- **Model training runs BirdNET-Analyzer 3.0.**
  `pam_birdnet_setup("training")` installs version 3.0 with its `train`
  extra, so autotune works without extra steps, and
  [`pam_birdnet_doctor()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md)
  flags an environment with another version. Classifiers are trained on
  the BirdNET 2.4 base model, the one Stage 3 runs custom classifiers
  on; `params = list(birdnet = "3.0")` trains on the 3.0 model for use
  outside the workflow. Training options follow the 3.0 command line:
  `model_formats` (one or more of tflite, raven and detached),
  `autotune_n_splits`, `autotune_n_repeats` and `autotune_metric`.
  `load_params` reads a run’s `.birdnet.train-params.csv`,
  `cache_mode = "save"` keeps the processed clips and
  `cache_mode = "load"` trains on them. `model_format` (with “both”) is
  still read as `model_formats`. The training app’s defaults are the
  Analyzer’s for the 2.4 base model (learning rate 0.01), and its
  autotune settings ask for the number of cross-validation folds.
- **A standalone tool.** Like model training, the labeling tools are not
  a workflow stage: no workflow function calls them, and the config file
  has no section for them.
  [`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md),
  [`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md)
  and
  [`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)
  train on the folder they make.

## pamline 1.1.0

### Species list for a study area

- **New
  [`pam_species_list()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_list.md)**
  makes a species list for a place and time of year with BirdNET’s
  location model, the model the BirdNET Analyzer uses for its species
  list. Give a latitude and longitude (several places are allowed), or a
  `cfg` to use every deployment in the deployment sheet; choose `months`
  or `weeks` (48 per year) or the whole year, and a `threshold` (default
  0.03, as in the Analyzer). It returns each species with its highest
  chance and in how many places it reached the threshold, and with
  `write = TRUE` it writes `metadata/species_list.csv` and
  `species_list.json` (places, weeks, threshold, model). The location
  model (about 46 MB) is downloaded once, like the other BirdNET models.
  Needs the BirdNET Python environment. The model file is the
  full-precision copy; the BirdNET Analyzer uses a half-precision copy
  of the same model, so species whose chance is within about 0.005 of
  the threshold can differ from the Analyzer’s list (in a test at one
  place, the same 272 species plus 5 borderline ones).
- **New `processing: species_list_file`** (and the `species_list`
  argument of
  [`pam_clean_detections()`](https://pradeeshwarrj.github.io/pamline/reference/pam_clean_detections.md)):
  Stage 4 keeps only the species on this list, a CSV with a
  `scientific_name` column or a text file with one name per line. A
  species on the list or on `species_whitelist` is kept; the others are
  removed with the reason “species not on whitelist”. An empty or
  missing file stops with a message.

## pamline 1.0.0

It covers a passive acoustic monitoring project from raw field
recordings to data ready for ecological analysis, driven by one YAML
configuration file, with 100 exported functions, help-page examples that
run on a built-in example project, and a full test suite. From this
version on, the configuration keys, function arguments and output files
described below are treated as stable: changes that break existing
projects will be announced here and kept to major versions.

### The workflow

Every stage reads the same configuration
([`pam_config_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)),
logs what it does and saves its progress, so an interrupted run resumes
where it stopped. Original recordings are never modified.

- **Stage 0, standardization.**
  [`pam_standardize()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)
  and the
  [`pam_standardization_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md)
  Shiny app turn raw recorder output into one consistently named set of
  FLAC or WAV files (`<grid>_YYYYMMDD_HHMMSS`), set aside voice memos,
  non-audio and corrupt files, and keep a log. A dry run shows the plan
  first.
- **Stage 1, deployment checkpoint and scan.**
  [`pam_check_deployment_sheet()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_deployment_sheet.md)
  checks the deployment sheet against the configuration and the audio
  file names before anything is processed.
  [`pam_scan_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)
  then lists the recordings, reads their headers, flags unreadable,
  truncated, short and duplicate files and gaps, and matches each
  recording to its deployment by grid and time window.
- **Stage 2, high-pass filter (optional).**
  [`pam_filter_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_filter_audio.md)
  applies a Butterworth high-pass through FFmpeg in parallel and checks
  every output file.
- **Workflow B, soundscape indices.**
  [`pam_soundscape_run()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run.md)
  computes ACI, ADI, AEve, Bio, H, M and NDSI per window
  (Bradfer-Lawrence et al. 2019) in R or, with
  `soundscape$engine: "maad"`, in ‘Python’;
  [`pam_soundscape_run_vis()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run_vis.md)
  and
  [`pam_soundscape_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_report.md)
  give 24-hour diel profiles, day-night comparisons and an HTML report.
- **Stage 3, BirdNET detection.**
  [`pam_detect()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)
  runs ‘BirdNET’ (Kahl et al. 2021) through its ‘Python’ package in
  parallel batches, with the stock v2.4 model or a custom classifier.
  [`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md),
  [`pam_birdnet_doctor()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md),
  [`pam_birdnet_download()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)
  and
  [`pam_birdnet_benchmark()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_benchmark.md)
  set up the environment, check it, fetch the model and time the run.
- **Stage 4, processing.**
  [`pam_process_detections()`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)
  removes invalid rows and detections outside deployment windows,
  applies confidence thresholds (global or per species), species lists,
  date ranges and seasons, merges consecutive windows into events, and
  keeps every removed detection with its reason.
- **Stage 5, validation.**
  [`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md)
  samples events (stratified, random or rare species),
  [`pam_validation_export()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_export.md)
  cuts clips and spectrograms,
  [`pam_validate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate.md)
  is the review app, and
  [`pam_validation_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_metrics.md)
  and
  [`pam_validation_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_report.md)
  give precision by species and confidence band. Stage 5b
  ([`pam_recall_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_draw.md),
  [`pam_annotate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_annotate.md),
  [`pam_recall_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_recall_report.md))
  estimates recall from blind annotation, and Stage 5c
  ([`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md),
  [`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md))
  turns the verdicts into one threshold per species.
- **Stage 6, occupancy histories.**
  [`pam_build_occupancy()`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md)
  writes one detection history per species (1 detected, 0 not detected,
  NA not surveyed) with recording effort and site covariates.
- **Stage 7, model input.**
  [`pam_count_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md),
  [`pam_count_histories()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_histories.md),
  [`pam_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md),
  [`pam_define_seasons()`](https://pradeeshwarrj.github.io/pamline/reference/pam_define_seasons.md)
  and
  [`pam_check_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_model_input.md)
  prepare single- and multi-species, single- and multi-season input for
  `unmarked`, `ubms` and `spOccupancy`. pamline prepares the data and
  does not fit models.
- **Ecological summaries.**
  [`pam_detection_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detection_table.md),
  [`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md),
  [`pam_activity_density()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md),
  [`pam_activity_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md)
  and
  [`pam_richness()`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md),
  with their plots, give effort-corrected activity patterns,
  date-by-hour heatmaps, species richness, Hill numbers and species
  accumulation.
- **Stage 8, reports.**
  [`pam_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)
  writes HTML, PDF and Excel reports of effort, detections, validation,
  richness and activity.
- **Export.**
  [`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)
  writes the results as a pamDP data package (a Frictionless
  `datapackage.json`, checked by
  [`pam_validate_datapackage()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)),
  and
  [`pam_export_darwincore()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md)
  writes Darwin Core occurrences, optionally as an archive for GBIF.
- **Custom classifiers (standalone tool).**
  [`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md),
  [`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md),
  [`pam_birdnet_train_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_metrics.md),
  [`pam_birdnet_train_repeat()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_repeat.md)
  and the
  [`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)
  Shiny app train and compare custom ‘BirdNET’ classifiers with
  BirdNET-Analyzer’s own trainer. No workflow stage calls them.
- **Audit trail.**
  [`pam_audio_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_audio_history.md)
  shows what happened to each recording at every stage.

### New since 0.6.1

#### Deployment sheet checkpoint

- **New
  [`pam_check_deployment_sheet()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_deployment_sheet.md)**
  compares `deployments.csv` with the config, the config template and
  the audio file names, and reports what should change: misordered,
  missing, extra or renamed headers (with the `deployments$columns` line
  to use), grids that `filenames$pattern` cannot match (with a suggested
  pattern built from your grids and file names), date and time formats
  that differ from the config, coordinates, duplicate ids and
  overlapping deployments. `fix = TRUE` writes a corrected copy
  (`*_fixed.csv`) and a log of every changed cell; the original is never
  touched.
- [`pam_scan_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)
  runs the check first and writes `outputs/deployment_check.csv`; set
  `deployments: strict_check: true` to stop on errors.
- **Grids that are not bare numbers are now read as written** (only
  spaces are trimmed), so any naming convention works (`G0059`,
  `TAMIN001`, `SITE-A12`); before, anything but a number became `NA`.
  Bare numbers are still padded and prefixed (`59` becomes `G0059`)
  while `deployments$grid_prefix` is set, which the template keeps at
  `"G"`. Set `grid_prefix: null` to use every grid exactly as written.
  The example project sheet now uses `G0059` and `G0110`.

#### BirdNET models

- **New
  [`pam_birdnet_download()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_download.md)**
  fetches a BirdNET model into the folder of your project
  (`birdnet$model_dir`, or `dest`). `"birdnet_v3.0"` downloads BirdNET+
  V3.0 preview 3.1 (global, 11K species; model precision `fp16_pruned`,
  `fp16` or `fp32`) and its labels from Zenodo, verifies the checksum,
  and writes the labels file Stage 3 expects; it runs as a custom
  classifier. `"birdnet_v2.4"` downloads the stock BirdNET v2.4 model
  (`fp32`, `fp16` or `int8`) through the Python `birdnet` package.
  `dry_run = TRUE` shows the plan and the size first, and in an
  interactive session you are asked to confirm. **New
  [`pam_birdnet_models()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_models.md)**
  lists the choices.
- **Stage 3 can run the stock v2.4 model** without a custom classifier:
  set `birdnet: model: "birdnet_v2.4"` (plus `precision` and `lang`).
  The default `model: "custom"` is unchanged, and the settings are
  recorded in `run_settings_*.yml`.
- `pam_birdnet_doctor(cfg = )` also checks that the configured model is
  in place.

#### Activity patterns

- **The activity pattern by hour of day is now a smooth kernel density
  curve instead of bars**, in
  [`pam_plot_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md),
  in the HTML and PDF report (Activity Patterns, and the all-species
  chart under Detections) and in a new `Activity_Density` sheet of the
  Excel report. The curve uses a circular kernel (23:00 and 01:00 are
  neighbors; Ridout and Linkie 2009), is corrected for the recording
  effort of each hour, has an area of 1 so species can be compared by
  timing, leaves hours without recordings blank and is dashed when it
  rests on fewer than 10 detections. `bw` sets the smoothing (default a
  standard deviation of 1 hour) and `kind = "bars"` brings back the
  bars.
- **New
  [`pam_activity_density()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_density.md)**
  returns the curves as a table: smoothed detections per recorded hour,
  the density, the number of detections and whether the curve is
  reliable, with an optional “All species” curve.
- **New
  [`pam_activity_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity_grid.md)
  and
  [`pam_plot_heatmap()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_heatmap.md)**
  show detections by date (horizontal axis) and hour of the day
  (vertical axis), one panel per species, similar to `birdnet_heatmap()`
  in the birdnetTools package. The color is detections per recorded
  hour, so days with different recording effort can be compared; hours
  that were recorded without a detection get the lightest color and
  hours that were not recorded stay gray. You can limit the dates
  (`min_date`, `max_date`), the hours (`hours`), the species and the
  confidence (`min_confidence`, or per-species `thresholds`), pick one
  site with `by_site = TRUE`, and plot raw counts (`value = "count"`) or
  each species’ rate relative to its peak (`relative = TRUE`).

#### Export (pamDP and Darwin Core)

- **New
  [`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)**
  writes the results as `deployments.csv`, `media.csv` and
  `observations.csv`, using the field names of pamDP (the layout of the
  Python package pamflow, Betancourt et al. 2026, adapted from Camtrap
  DP), plus a Frictionless `datapackage.json` with table schemas, keys
  and the allowed values. Deployments come from the deployment sheet,
  media from the Stage 1 master table and observations from the Stage 4
  events; times carry the project’s UTC offset. Events you judged
  correct in Stage 5 are written as human-verified and incorrect ones
  are left out (`use_validation = FALSE` turns this off). The tables are
  checked (required fields, unique IDs, keys, ranges) before anything is
  written. Fields pamline does not know are left empty.
- **New
  [`pam_validate_datapackage()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)**
  checks `datapackage.json` and its CSV files offline against the Data
  Package and Table Schema rules;
  [`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)
  runs it after writing (`validate = FALSE` turns it off) and warns
  about problems.
- **New
  [`pam_export_darwincore()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_darwincore.md)**
  writes a flat `occurrence.csv` with Darwin Core terms from the same
  observations, for GBIF publishing tools such as an IPT. With
  `archive = TRUE` it also writes `meta.xml` and `eml.xml` (title,
  creators, abstract, license, bounding box and recording period, all
  from your project or arguments), so the folder can be zipped into a
  Darwin Core Archive.
- New `export` section in the config (`license`, `file_public`,
  `media_url`, `title`).

#### Calibration (Stage 5c)

- **New
  [`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)**
  relates the reviewed verdicts of Stage 5 (correct or incorrect) to the
  detector score with a logistic regression, one model per species, and
  solves each model for the score at which a detection has a chosen
  probability of being correct (default 0.9; Wood and Kahl 2024, Navine
  et al. 2024). It returns the thresholds with an interval, the fitted
  curves, the expected precision of the events kept and, per species,
  the status of its own model (`model_status`), the reviewed counts and
  the AUC; `write = TRUE` also saves one calibration plot per species. A
  species’ own model must have a significant slope (`own_max_p`, default
  0.05); species without a usable model get the default threshold, and
  `reason` says why. `pooled_fallback = TRUE` gives them the threshold
  of a pooled model instead, but only when that model’s slope is
  significant. New
  [`pam_plot_calibration()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_calibration.md)
  draws the curves, and a new `calibration` section in the config sets
  the defaults.
- **New
  [`pam_calibrated_probability()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrated_probability.md)**
  adds the fitted probability of being correct to each detection.
- **`pam_species_thresholds(method = "logistic", target = )`** uses this
  calibration and returns the same table, so Stages 4 and 6 read the
  file as before. The default stays `method = "plateau"`.

#### Soundscape indices (Stage 2b)

- **Faster.** The indices are now computed with a few whole-window FFTs
  instead of `seewave`/`soundecology` calls that each rebuilt their own
  spectrogram. ACI, ADI, AEve, Bio and NDSI equal the `soundecology`
  values on the same audio; about 3x faster per file in R.
- **New `soundscape$engine: "maad"`** computes the same indices in
  ‘Python’, with the same values as the R engine (checked on 1094
  windows of real recordings; differences only in the last digits). ACI
  comes from scikit-maad (Ulloa et al. 2021); ADI, AEve, Bio, NDSI, H
  and M are ports of the `soundecology` and `seewave` formulas, because
  scikit-maad defines them differently. Set it up once with
  `pam_birdnet_setup("soundscape")`. The default stays `"r"`, which
  needs no ‘Python’. New `soundscape$batch_size` sets how many files are
  processed between checkpoints. On a pilot of 1-hour 48 kHz recordings
  the old code managed about 70 files per hour, the new R engine about
  300 and the maad engine about 500 (8 workers).

#### FFmpeg checks

- **New
  [`pam_ffmpeg_available()`](https://pradeeshwarrj.github.io/pamline/reference/pam_ffmpeg_available.md)**
  returns TRUE only when FFmpeg is found, runs and can run the Stage 2
  filter chain. Examples and tests now use it instead of
  `Sys.which("ffmpeg")`, so they are skipped, not failed, when the
  `ffmpeg` on the PATH is missing, a stub or a build that cannot filter.
- [`pam_check_ffmpeg()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_ffmpeg.md)
  errors now name the executable that was run and show FFmpeg’s own
  error text, instead of always advising an FFmpeg update.

#### Examples

- The example project, help-page examples, tests, README and vignette
  now use Western Ghats birds (Malabar Parakeet, Malabar Gray Hornbill,
  Southern Hill Myna) and coordinates in the Anamalai hills, instead of
  the Nicobar Islands.

### Bug fixes

- **Validation: events below the first band edge are no longer
  sampled.** With `validation$bands` starting at 0.7, events with a
  lower confidence (for example 0.41) were placed in the first band, so
  they were drawn and labelled “0.70-0.80”, and they inflated that
  band’s pool size in
  [`pam_validation_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_metrics.md).
  [`pam_validation_sample()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_sample.md)
  and
  [`pam_validation_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_metrics.md)
  now ignore events outside the band range. Draw the sample again if
  `validation_samples.csv` already holds such events.
- **Soundscape: H was always missing.** The acoustic entropy H was
  computed with a wrong call and came out as `NaN`; it is now spectral
  entropy times temporal entropy, as
  [`seewave::H()`](https://rdrr.io/pkg/seewave/man/H.html).
- **Soundscape: M was about 1000 times too small.** The high-pass filter
  returned the signal divided by its window length (1024), which only M
  (median amplitude envelope) depends on. M is now on the scale of
  [`seewave::M()`](https://rdrr.io/pkg/seewave/man/M.html) (a fraction
  of full scale).
- **Soundscape: no more tiny last windows.** A file whose length ends in
  a sliver (for example 40 minutes and 0.26 s) used to get a last window
  of a fraction of a second, with missing ACI and NDSI and meaningless
  values for the other indices. A last window shorter than 5 s is now
  left out (both engines); a file shorter than 5 s as a whole keeps its
  one window. The maad engine also reports a file whose header claims an
  impossible length as corrupt.
- **Soundscape: unfiltered windows.** The high-pass now keeps the full
  length of every window; before, a window whose length was not a
  multiple of 256 samples was silently left unfiltered. Values of the
  other indices change by less than 0.2%.
- **Soundscape: index list.** In `soundscape$acoustic_indices`, an index
  written without settings (`ACI:`) was dropped when the config was
  merged with the template, and template indices you had not listed were
  added. The list in your config is now taken as it is.

### Upgrading from 0.6.x

- **Re-run Stage 2b** for existing soundscape results rather than
  resuming an old run: H, M, the last windows and the filtering of short
  windows changed, so old and new windows should not be mixed.
- **Deployment sheets:** sheets with bare-number grids keep working
  while `deployments$grid_prefix` is set (the template default). If your
  file names use another convention, write the grids in the sheet as
  they appear in the file names and adapt `filenames$pattern`;
  `pam_check_deployment_sheet(cfg)` reports what to change.
- **New dependency:** `jsonlite` (export). `xml2` is suggested, for
  tests only.

### Requirements

- R 4.0.0 or later.
- FFmpeg for standardization, filtering and validation clips
  ([`pam_ffmpeg_available()`](https://pradeeshwarrj.github.io/pamline/reference/pam_ffmpeg_available.md)
  checks it).
- For BirdNET detection, the soundscape `maad` engine and classifier
  training: `uv`, which
  [`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)
  uses to create pamline’s own ‘Python’ environments. The workflow from
  standardization to occupancy input can run without ‘Python’ if
  detections come from elsewhere.

## pamline 0.6.1

Patch release made in response to the CRAN review of 0.6.0 (which was
not published on CRAN).

### Breaking change

- **No default write locations (breaking).**
  [`pam_config_read()`](https://pradeeshwarrj.github.io/pamline/reference/pam_config_read.md)
  and
  [`pam_load_config()`](https://pradeeshwarrj.github.io/pamline/reference/pam_load_config.md)
  now need the path to your config file; they no longer look for
  `config/config.yml` in the working directory or fall back to the
  template. A relative `paths$project_root` is resolved against the
  folder holding the config file (the template now uses `".."`, the
  folder above `config/`), never the working directory.
  [`pam_standardize()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)
  and
  [`pam_standardization_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md)
  have no default `data/...` folders: give the folders as arguments or
  in `cfg` (a dry run needs only `raw_dir`). The soundscape functions
  stop with a message when the configuration has no `project_root`.

### Bug fixes

- [`pam_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md):
  all `has_*` guards are defined at the top of the report template, so
  sections whose chunk options refer to them no longer fail when they
  are rendered before their check chunks.
- `data.table (>= 1.16.0)` is now required:
  `rbindlist(ignore.attr = TRUE)`, used by
  [`pam_inspect_raw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_inspect_raw.md)
  and
  [`pam_standardize()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md),
  does not exist in older versions.
- [`pam_check_ffmpeg()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_ffmpeg.md)
  runs its filter test with `-nostdin`, so ‘FFmpeg’ can no longer read
  from R’s standard input (this corrupted the example script under
  `R CMD check` on machines with ‘FFmpeg’ installed).

### CRAN compliance

- The Description no longer starts with “Tools for”, and software names
  are in single quotes (‘BirdNET’, ‘Python’, ‘shiny’, ‘Excel’, ‘HTML’,
  ‘PDF’).
- Internal helpers no longer use `<<-`; results are collected in a local
  environment. Parallel filter workers run
  [`pam_filter_one()`](https://pradeeshwarrj.github.io/pamline/reference/pam_filter_one.md)
  in the base environment instead of the global one.

## pamline 0.6.0

### Ecological products

- **[`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md)**
  chooses a confidence threshold for each species from the Stage 5
  validation. For each species it takes the lowest confidence whose
  estimated precision is within `tolerance` (0.05) of that species’ own
  best, so no precision target is needed. Species with too little
  validation get the global threshold (the `reason` column says why),
  and a `manual` table overrides any species. `write = TRUE` saves
  `species_thresholds.csv`, which can be used as
  `processing.species_thresholds_file`.
- **[`pam_detection_table()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detection_table.md)**
  gives one row per site, time bin and species with detections,
  recordings with a detection, recording effort and detections per hour
  (zeros included). The bin length defaults to
  `occupancy.occasion_length_days` (1 day) and can be set with
  `bin_days`. It is the base for the planned activity, richness and
  abundance functions.
- **[`pam_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_activity.md)**
  gives detections per recorded hour for each species by hour of the
  day, day, week or month (pooled over sites or per site), for daily and
  seasonal activity patterns. Recording effort is split over the clock
  hours each recording covers, so recordings that start part way through
  an hour or cross midnight are counted correctly. It accepts the same
  species selection and thresholds as the table, and returns a relative
  activity index (1 = the species’ peak).
  **[`pam_plot_activity()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_activity.md)**
  draws it.
- **[`pam_richness()`](https://pradeeshwarrj.github.io/pamline/reference/pam_richness.md)**
  gives species richness and Hill numbers (orders you choose, default 1
  and 2) for every site and time bin and for every site over the whole
  survey, the expected species accumulation over sites, and the Chao2
  estimate of how many species were missed. A species counts as present
  in a bin only with at least `min_events` events (default 1), and Hill
  numbers can weight species by their event counts or by presence only.
  The site table can be joined to habitat covariates by `site_id`.
  **[`pam_plot_richness()`](https://pradeeshwarrj.github.io/pamline/reference/pam_plot_richness.md)**
  draws the accumulation curve or richness per site.

### Stage 7: input for occupancy and abundance models

pamline prepares the data; it does not fit the models and does not
depend on any modeling package.

- **[`pam_count_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_history.md)**
  builds the count history of one species (detections or recordings with
  a detection per site and occasion, `NA` where a site was not surveyed)
  with matching matrices of recording effort and days.
  **[`pam_count_histories()`](https://pradeeshwarrj.github.io/pamline/reference/pam_count_histories.md)**
  does it for many species in one pass over the detections, on a shared
  grid of sites and occasions.
  **[`pam_as_count_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_as_count_history.md)**
  wraps counts from another source, and
  **[`pam_add_site_covariates()`](https://pradeeshwarrj.github.io/pamline/reference/pam_add_site_covariates.md)**
  attaches covariates by `site_id` later.
- **[`pam_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_model_input.md)**
  turns histories into `y`, `siteCovs` and `obsCovs` (counts or
  detection / non-detection, optionally standardized and written to
  CSV). For several species `y` is a species x site x occasion array.
  With `seasons` it groups occasions into primary periods for
  multi-season models and returns both the wide matrix (for `unmarked`
  and `ubms`) and arrays (for `spOccupancy`), padded to equal length,
  with optional season covariates as yearly site covariates.
  **[`pam_define_seasons()`](https://pradeeshwarrj.github.io/pamline/reference/pam_define_seasons.md)**
  builds seasons by year or month.
- **[`pam_check_model_input()`](https://pradeeshwarrj.github.io/pamline/reference/pam_check_model_input.md)**
  checks dimensions, site and occasion matching, response values and
  missing values before the input goes to a modeling package.

### Shiny apps

- **The standardization, validation and annotation apps now look like
  the training app**: a centered page with the pamline logo, a light and
  dark mode switch, one card per setting, pill-style choices and the
  same pastel colors. The standardization app has folder buttons and
  number cards for the scan; the validation and annotation apps show a
  progress bar, the spectrogram and the audio above the controls. What
  the apps save and how they work is unchanged.
- **All app texts are translatable.**
  [`pam_standardization_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md),
  [`pam_validate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate.md)
  and
  [`pam_annotate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_annotate.md)
  take a `lang` argument, and their texts live in `inst/i18n/<code>.yml`
  with the training app’s. Values saved in your result files (such as
  the “none” choice for the true species) stay in English.

### Occupancy occasions

- **Stage 6 now uses `occupancy.occasion_length_days`.** Until now
  [`pam_build_occupancy()`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md)
  always used one-day occasions and ignored the setting. Occasions are
  now blocks of that many days, starting on the first recorded day and
  the same for every site; `min_effort_hours` applies to the whole
  occasion. With the default of 1 day the results are unchanged.
  Existing occupancy outputs are kept unless you pass `force = TRUE`.

### Reports and guide

- **[`pam_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)
  has new sections**: species richness and diversity (per-site table,
  Hill numbers, species accumulation and the Chao2 estimate), activity
  patterns (detections per recorded hour by hour of day and by week) and
  the per-species thresholds saved by
  [`pam_species_thresholds()`](https://pradeeshwarrj.github.io/pamline/reference/pam_species_thresholds.md).
  The Excel workbook gets matching sheets. A section is left out, and
  noted in the log, when its inputs are missing.
- The guide and README describe the new functions: Stage 7 model input,
  thresholds, activity and richness, plus
  [`pam_audio_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_audio_history.md)
  in the function reference and FAQ, and the occasion length of Stage 6.

### Package and CRAN preparation

- BirdNET is cited (Kahl et al. 2021,
  <doi:10.1016/j.ecoinf.2021.101236>) in the description, help pages,
  README and guide.
- [`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)
  asks for confirmation before downloading (about 1 GB) in interactive
  sessions.
- Random samples use
  [`withr::with_seed()`](https://withr.r-lib.org/reference/with_seed.html),
  so your session’s random seed is no longer changed.
- Updated description, citation (with ORCID) and `SystemRequirements`;
  `ubms` and `spOccupancy` removed from Suggests.

## pamline 0.5.0

### Audio history

- **[`pam_audio_history()`](https://pradeeshwarrj.github.io/pamline/reference/pam_audio_history.md)**
  shows what happened to each audio file across the workflow:
  standardization, scan and QC flags, filtering, detection, cleaning,
  validation, recall annotation and whether it went into the occupancy
  histories. It is built from the files the stages already write, so it
  works on existing projects and writes nothing unless you pass
  `write = TRUE` (which saves `metadata/audio_history.csv`). Use
  `file =` to look at one file and `wide = TRUE` for one row per file
  with a status column per stage.

### Stage 5c and export follow-ups

- **[`pam_calibrate()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrate.md)**
  now reports, per species, the status of its own model
  (`model_status`), the reviewed counts (`n_correct`, `n_incorrect`) and
  the AUC, and with `write = TRUE` saves one calibration plot per
  species in `calibration_plots/`. A species’ own model must now have a
  significant slope (`own_max_p`, default 0.05, also
  `calibration: own_max_p` in the config); otherwise its status is
  `weak_slope` and it falls back to the default threshold (or the pooled
  model), as other species without a usable model do. Use
  `own_max_p = Inf` for the old behavior.
- **New
  [`pam_calibrated_probability()`](https://pradeeshwarrj.github.io/pamline/reference/pam_calibrated_probability.md)**
  adds the fitted probability of being correct to each detection.
- **New
  [`pam_validate_datapackage()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validate_datapackage.md)**
  checks `datapackage.json` and its CSV files offline against the Data
  Package and Table Schema rules;
  [`pam_export_pamdp()`](https://pradeeshwarrj.github.io/pamline/reference/pam_export_pamdp.md)
  runs it after writing (`validate = FALSE` turns it off) and warns
  about problems.
- **`pam_export_darwincore(archive = TRUE)`** also writes `meta.xml` and
  `eml.xml` (title, creators, abstract, license, bounding box and
  recording period, all from your project or arguments), so the folder
  can be zipped into a Darwin Core Archive. `xml2` is now suggested
  (tests only).

### Examples

- **[`pam_example_project()`](https://pradeeshwarrj.github.io/pamline/reference/pam_example_project.md)**
  builds a tiny synthetic project (six short WAV files from two grids, a
  deployment sheet and a config) in a temporary folder. It needs no
  FFmpeg, Python or internet, so help-page examples and tests can run
  anywhere.
- Runnable examples were added to the config, audio, filename-parsing,
  deployment, QC, scan, checkpoint and logging functions, and to the
  detection cleaning, validation, recall and occupancy functions (the
  example project includes a small BirdNET-style detections file for
  them).
- Examples that need FFmpeg, `rmarkdown` or `soundecology` run only when
  those are available (`\donttest` plus a check), the Shiny apps have
  `if (interactive())` examples, and functions that need the BirdNET
  Python environment keep `\dontrun`. Functions that need FFmpeg, Python
  or an interactive session get guarded examples in later batches.
- README: the deployment-sheet example gave the grid as `G0059`; the
  sheet expects a number (`59`).

### Standalone BirdNET model training (not a workflow stage)

Training your own classifier is a separate tool. No workflow stage calls
it and the workflow runs without it; the trained model is used by
pointing the `birdnet:` config section at it.
`pam_birdnet_setup("training")` creates the training environment.

- **Training app.**
  [`pam_train_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_train_app.md)
  is a Shiny app laid out like the Analyzer GUI’s training tab: choose
  the data, set the options, watch live progress and learning curves,
  repeat a training to see how much the scores vary, compare earlier
  runs, and copy the config lines for the new model. The interface text
  lives in `inst/i18n/` (English included; other languages can be added
  by translating one file).
- [`pam_birdnet_train_prepare()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_prepare.md),
  [`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md),
  [`pam_birdnet_train_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_metrics.md)
  and
  [`pam_birdnet_train_repeat()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train_repeat.md)
  run BirdNET-Analyzer’s own `birdnet-train` command, with the same
  defaults and results as the Analyzer GUI (version 2.4.0). Every run
  keeps a log and a record of what was run.
- **Per-class test results.** With a separate test folder,
  [`pam_birdnet_train()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_train.md)
  returns `evaluation`: precision, recall, F1, AUPRC and AUROC for every
  class plus the macro average, read from the Analyzer’s
  `<output>_evaluation.csv`. The training app shows them on the Results
  tab (best threshold per class or 0.5) with the confusion counts.

### BirdNET without birdnetR

- **birdnetR is no longer used.** Stage 3 runs the Python `birdnet`
  package (0.2.x) directly through a small batch script shipped with
  pamline (`inst/python/pam_birdnet_predict.py`). Detections are
  identical to birdnetR’s on the pilot data and the run is faster.
- **Own Python environment.**
  [`pam_birdnet_setup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_setup.md)
  creates private virtual environments (inference and training) with
  `uv`;
  [`pam_birdnet_doctor()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_doctor.md)
  checks the machine and the environments.
- **Worker control.** `birdnet$workers` sets the number of worker
  processes; if unset, half of the physical cores are used. New options:
  `top_k`, `py_batch_size`, `n_producers`, `sigmoid_sensitivity`,
  `device`, `python_env`. `batch_size` and `tflite_threads` were
  birdnetR settings and are ignored.
- **Benchmark.**
  [`pam_birdnet_benchmark()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_benchmark.md)
  measures throughput for several worker counts and estimates the time
  for the whole archive.
- **Clearer errors.**
  [`pam_detect()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)
  now names missing configuration entries.
- **No leftover processes.** Interrupting a run (Esc) stops BirdNET and
  all its worker processes;
  [`pam_birdnet_cleanup()`](https://pradeeshwarrj.github.io/pamline/reference/pam_birdnet_cleanup.md)
  stops workers left behind by an earlier crash.

## pamline 0.4.0

### Stage 00 Data Triage & Standardization

- **Audio Standardization Engine**: Added
  [`pam_standardize()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardize.md)
  to process multi-format field audio (WAV, FLAC, MP3) into uniform 48
  kHz Mono WAV format while keeping raw audio files strictly read-only.
- **Raven Compass Triage App**: Added
  [`pam_standardization_app()`](https://pradeeshwarrj.github.io/pamline/reference/pam_standardization_app.md),
  an interactive Shiny app with `[Inspect]`, `[Convert]`, and `[Log]`
  tabs.
- **Automatic Isolation**: Short files (\< 60 seconds) or corrupt audio
  are automatically segregated into `data/isolated/`.
- **Metadata Parsing**: Added
  [`pam_parse_datetime()`](https://pradeeshwarrj.github.io/pamline/reference/pam_parse_datetime.md)
  and
  [`pam_extract_grid()`](https://pradeeshwarrj.github.io/pamline/reference/pam_extract_grid.md)
  to extract timestamps and deployment/sensor IDs directly from
  filenames.

### Infrastructure, Branding & Documentation

- **Package Logo**: Integrated hexagonal logo (`man/figures/logo.png`)
  and site favicons.

### Compliance & Maintenance

- Standardized log outputs with strict uppercase log levels (`"INFO"`,
  `"WARN"`, `"ERROR"`).
- Ensured pure ASCII compliance across all `.R` files and Shiny
  interfaces.

## pamline 0.3.0

### Major Features

- **FLAC compatibility**: All 8 pipeline stages now natively support
  `.flac` files alongside `.wav`.
- **Audio Utilities Module (`R/utils_audio.R`)**: Added
  [`pam_read_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_read_audio.md),
  [`pam_audio_info()`](https://pradeeshwarrj.github.io/pamline/reference/pam_audio_info.md),
  [`pam_cut_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_cut_audio.md),
  [`pam_list_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_list_audio.md),
  and
  [`pam_is_flac()`](https://pradeeshwarrj.github.io/pamline/reference/pam_is_flac.md)
  for unified audio I/O.
- **Stage 1 (Scan)**: Vectorized header reading via `av` and `tuneR`.
- **Stage 2 (Filter)**: Dynamic FFmpeg codec branching (`-c:a flac` vs
  `-c:a pcm_s16le`).
- **Stage 2b (Soundscape)**: PSOCK worker export env with FLAC decoding.
- **Stage 5 (Validation)**: Format-preserving clip export and on-the-fly
  FLAC -\> WAV transcoding for Shiny browser playback.

## pamline 0.2.0

### Major Features

- **Workflow B: Soundscape Analysis** introduced.
- **Stage 2b (Soundscape Indices)**: Added
  [`pam_soundscape_run()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run.md)
  to compute ACI, ADI, AEve, Bio, H, M, and NDSI following
  Bradfer-Lawrence et al. (2019).
- **Stage 2c (Soundscape Visualizations)**: Added
  [`pam_soundscape_run_vis()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_run_vis.md)
  and
  [`pam_soundscape_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_soundscape_report.md)
  to generate automated 24-hour diel profiles, Day/Night comparisons,
  and HTML diagnostic reports.

### Performance & Optimizations

- Implemented 1-minute sub-windowing for high-performance memory safety.
- Optimized audio high-pass filtering (500 Hz) at the sub-window level.
- Added dynamic downsampling (to 24 kHz) for ecoacoustic frequency
  bounds, increasing processing speed by 10x-15x.
- Checkpointing mechanism (`done.txt`) implemented for crash-resilient
  resuming.

## pamline 0.1.0

- First release.
- **Stage 1 (Scan)**: Audio scanning and QC
  ([`pam_scan_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_scan_audio.md)).
- **Stage 2 (Filter)**: High-pass filtering (Optional)
  ([`pam_filter_audio()`](https://pradeeshwarrj.github.io/pamline/reference/pam_filter_audio.md)).
- **Stage 3 (Detection)**: BirdNET batch detection with parallel workers
  and resume support
  ([`pam_detect()`](https://pradeeshwarrj.github.io/pamline/reference/pam_detect.md)).
- **Stage 4 (Process Detection)**: Detection cleaning, filtering, and
  merging
  ([`pam_process_detections()`](https://pradeeshwarrj.github.io/pamline/reference/pam_process_detections.md)).
- **Stage 5 (Validation)**: Interactive validation app with precision
  metrics
  ([`pam_validation_draw()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_draw.md),
  [`pam_validation_export()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_export.md),
  `pam_validation_app()`,
  [`pam_validation_metrics()`](https://pradeeshwarrj.github.io/pamline/reference/pam_validation_metrics.md)).
- **Stage 6 (Occupancy detection History)**: Occupancy detection
  histories and covariates
  ([`pam_build_occupancy()`](https://pradeeshwarrj.github.io/pamline/reference/pam_build_occupancy.md)).
- **Stage 8 (Report)**: HTML and Excel reports
  ([`pam_report()`](https://pradeeshwarrj.github.io/pamline/reference/pam_report.md)).
- Config-driven pipeline — all settings in a single YAML file.
- R CMD check clean (0 errors, 0 warnings, 0 notes).
- Tested on pilot data.
