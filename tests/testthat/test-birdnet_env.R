test_that("probe output is parsed and log noise is ignored", {
  lines <- c("2026-10-29 tensorflow: some noisy log line",
             "PAMPROBE python=3.11.9",
             "PAMPROBE pkg_tensorflow=2.19.0",
             "PAMPROBE pkg_birdnet=missing",
             "W0000 another noisy line with = sign",
             "PAMPROBE tf_gpus=0")
  p <- pam_birdnet_parse_probe(lines)
  expect_equal(p$python, "3.11.9")
  expect_equal(p$pkg_tensorflow, "2.19.0")
  expect_equal(p$pkg_birdnet, "missing")
  expect_equal(p$tf_gpus, "0")
  expect_length(p, 4L)
})

test_that("probe parsing returns an empty list when there are no probe lines", {
  expect_equal(pam_birdnet_parse_probe(character()), list())
  expect_equal(pam_birdnet_parse_probe(c("hello", "world")), list())
})

test_that("probe of a missing python executable is empty, not an error", {
  expect_equal(pam_birdnet_probe(file.path(tempdir(), "no", "python")), list())
  expect_equal(pam_birdnet_probe(""), list())
})

test_that("python path follows the platform layout", {
  p <- pam_birdnet_python_path("envdir")
  if (.Platform$OS.type == "windows") {
    expect_match(p, "Scripts[/\\\\]python\\.exe$")
  } else {
    expect_match(p, "bin/python$")
  }
})

test_that("default requirements keep inference, training and soundscape separate", {
  req <- pam_birdnet_default_requirements()
  expect_named(req, c("inference", "training", "soundscape"))
  expect_true(any(grepl("^scikit-maad>=", req$soundscape)))
  expect_true("soundfile" %in% req$soundscape)
  expect_equal(req$inference, "birdnet[tf]>=1.7,<1.8")
  expect_true(any(grepl("birdnet-analyzer", req$training)))
  expect_true("birdnet>=1.6,<1.8" %in% req$training)
})

test_that("doctor reports missing environments as failures without erroring", {
  envs <- list(inference = file.path(tempdir(), "no_inference_env"),
               training = file.path(tempdir(), "no_training_env"))
  res <- suppressMessages(pam_birdnet_doctor(envs = envs, quiet = TRUE))
  expect_s3_class(res, "pam_birdnet_doctor")
  expect_named(res, c("check", "status", "detail"))
  expect_true(all(res$status %in% c("ok", "warn", "fail", "info")))
  expect_equal(res$status[res$check == "env_inference"], "fail")
  expect_equal(res$status[res$check == "env_training"], "fail")
})

test_that("a missing soundscape environment is only a warning", {
  envs <- list(soundscape = file.path(tempdir(), "no_soundscape_env"))
  res <- suppressMessages(pam_birdnet_doctor(envs = envs, quiet = TRUE))
  expect_equal(res$status[res$check == "env_soundscape"], "warn")
})

test_that("the soundscape environment has its own folder and setup plan", {
  expect_match(pam_birdnet_env_dir("soundscape"), "birdnet-soundscape$")
  plan <- pam_birdnet_setup("soundscape", envdir = file.path(tempdir(), "dry_ss"), dry_run = TRUE)
  expect_true("soundfile" %in% plan$packages)
})

test_that("setup dry run returns the plan and creates nothing", {
  dir <- file.path(tempdir(), "dry_run_env")
  plan <- pam_birdnet_setup("training", python_version = "3.11", envdir = dir, dry_run = TRUE)
  expect_equal(plan$envdir, dir)
  expect_equal(plan$python_version, "3.11")
  expect_true(any(startsWith(plan$packages, "birdnet-analyzer[train]>=3.0")))
  expect_false(dir.exists(dir))
})

test_that("setup rejects an unknown component", {
  expect_error(pam_birdnet_setup("embedding", dry_run = TRUE))
})

test_that("uv lookup returns NA or an existing file", {
  uv <- pam_find_uv()
  expect_length(uv, 1L)
  expect_true(is.na(uv) || file.exists(uv))
})

test_that("default environment folders use forward slashes", {
  expect_false(grepl("\\\\", pam_birdnet_env_dir("inference")))
})

# --- model download -------------------------------------------------------------

file_url <- function(path) paste0("file:///", normalizePath(path, winslash = "/"))

fake_download_catalog <- function(model_file, md5 = unname(tools::md5sum(model_file))) {
  data.frame(model = "birdnet_v3.0_preview", precision = "fp16_pruned", size_mb = 0.1,
             url = file_url(model_file), md5 = md5, classifier_name = "FakeV3",
             needs_python = FALSE, stringsAsFactors = FALSE)
}

write_fake_labels_csv <- function(path) {
  writeLines(c("idx;id;sci_name;com_name;class;order",
               "1;5;Abroscopus albogularis;Rufous-faced Warbler;Aves;Passeriformes",
               "0;3;Abeillia abeillei;Emerald-chinned Hummingbird;Aves;Apodiformes"), path)
  invisible(path)
}

test_that("the model catalog lists v2.4 and v3.0 with checksums for the downloads", {
  m <- pam_birdnet_models()
  expect_true(all(c("model", "precision", "size_mb", "url", "md5", "classifier_name",
                    "needs_python") %in% names(m)))
  expect_setequal(unique(m$model), c("birdnet_v2.4", "birdnet_v3.0", "birdnet_v3.0_preview"))
  pv <- m[m$model == "birdnet_v3.0_preview", ]
  expect_true(all(grepl("^[0-9a-f]{32}$", pv$md5)))
  expect_true(all(startsWith(pv$url, "https://zenodo.org/")))
  expect_false(any(pv$needs_python))
  # the stock models are downloaded by the Python package
  expect_true(all(m$needs_python[m$model %in% c("birdnet_v2.4", "birdnet_v3.0")]))
  expect_true(all(is.na(m$url[m$model %in% c("birdnet_v2.4", "birdnet_v3.0")])))
  # the official 3.0 has fp32 and fp16 only
  expect_setequal(m$precision[m$model == "birdnet_v3.0"], c("fp32", "fp16"))
})

test_that("pam_birdnet_download() needs a destination and a valid precision", {
  expect_error(pam_birdnet_download("birdnet_v3.0", dry_run = TRUE), "dest")
  expect_error(pam_birdnet_download("birdnet_v3.0", precision = "int8",
                                    dest = withr::local_tempdir(), dry_run = TRUE),
               "precision")
  expect_error(pam_birdnet_download("birdnet_v3.0", labels_lang = "xx",
                                    dest = withr::local_tempdir(), dry_run = TRUE),
               "labels_lang")
  expect_error(pam_birdnet_download("birdnet_v9"), "should be one of")
})

test_that("a dry run reports the plan and writes nothing", {
  dest <- file.path(withr::local_tempdir(), "models")
  plan <- suppressMessages(pam_birdnet_download("birdnet_v3.0", dest = dest, dry_run = TRUE))
  expect_false(dir.exists(dest))
  expect_equal(plan$config$model, "birdnet_v3.0")      # the official model is a stock model
  expect_equal(plan$config$precision, "fp32")
  expect_true(is.na(plan$classifier_name))
  expect_warning(
    pv <- suppressMessages(pam_birdnet_download("birdnet_v3.0_preview", dest = dest, dry_run = TRUE)),
    class = "pamline_deprecated")
  expect_equal(pv$config$model, "custom")
  expect_match(pv$classifier_name, "FP16_pruned")
  plan24 <- suppressMessages(pam_birdnet_download("birdnet_v2.4", dest = dest, dry_run = TRUE))
  expect_equal(plan24$config$model, "birdnet_v2.4")
  expect_equal(plan24$config$precision, "fp32")
  expect_false(dir.exists(dest))
})

test_that("dest comes from the config when cfg is given", {
  root <- withr::local_tempdir()
  cfg <- list(paths = list(project_root = root),
              birdnet = list(model_dir = "models/x"))
  plan <- suppressMessages(pam_birdnet_download("birdnet_v3.0", cfg = cfg, dry_run = TRUE))
  # fs::path_norm collapses the double slash some temp folders have (macOS)
  expect_equal(as.character(fs::path_norm(plan$dest)),
               as.character(fs::path_norm(file.path(root, "models/x"))))
})

test_that("labels CSV is converted to a labels text file in model order", {
  csv <- write_fake_labels_csv(withr::local_tempfile(fileext = ".csv"))
  txt <- withr::local_tempfile(fileext = ".txt")
  pam_birdnet_labels_csv_to_txt(csv, txt)
  expect_equal(readLines(txt, encoding = "UTF-8"),
               c("Abeillia abeillei_Emerald-chinned Hummingbird",
                 "Abroscopus albogularis_Rufous-faced Warbler"))
})

test_that("a v3.0 preview download verifies the checksum and writes model and labels", {
  src <- withr::local_tempdir()
  model <- file.path(src, "m.tflite"); writeBin(as.raw(1:50), model)
  labels <- write_fake_labels_csv(file.path(src, "labels.csv"))
  testthat::local_mocked_bindings(
    pam_birdnet_models = function() fake_download_catalog(model),
    pam_birdnet_v3_labels = function() list(url = file_url(labels),
                                            md5 = unname(tools::md5sum(labels))))
  dest <- file.path(withr::local_tempdir(), "models")
  utils::capture.output(suppressMessages(suppressWarnings(
    res <- pam_birdnet_download("birdnet_v3.0_preview", dest = dest))))
  expect_equal(res$classifier_name, "FakeV3")
  expect_true(file.exists(file.path(dest, "FakeV3.tflite")))
  expect_equal(length(readLines(file.path(dest, "FakeV3_Labels.txt"))), 2L)
  expect_false(any(grepl("[.]part$", list.files(dest))))
  # a second call keeps the existing, verified file
  expect_no_error(utils::capture.output(suppressMessages(suppressWarnings(
    pam_birdnet_download("birdnet_v3.0_preview", dest = dest)))))
})

test_that("a checksum mismatch aborts and keeps no model file", {
  src <- withr::local_tempdir()
  model <- file.path(src, "m.tflite"); writeBin(as.raw(1:50), model)
  testthat::local_mocked_bindings(
    pam_birdnet_models = function() fake_download_catalog(model, md5 = strrep("0", 32)))
  dest <- file.path(withr::local_tempdir(), "models")
  expect_error(suppressMessages(suppressWarnings(
    pam_birdnet_download("birdnet_v3.0_preview", dest = dest))), "Checksum mismatch")
  expect_false(file.exists(file.path(dest, "FakeV3.tflite")))
  expect_false(any(grepl("[.]part$", list.files(dest))))
})

test_that("a v2.4 download without the Python environment explains what to do", {
  testthat::local_mocked_bindings(pam_birdnet_env_dir = function(...) file.path(tempdir(), "no_such_env"))
  expect_error(suppressMessages(pam_birdnet_download("birdnet_v2.4", dest = withr::local_tempdir())),
               "pam_birdnet_setup")
})

test_that("a v3.0 download without the Python environment explains what to do", {
  testthat::local_mocked_bindings(pam_birdnet_env_dir = function(...) file.path(tempdir(), "no_such_env"))
  expect_error(suppressMessages(pam_birdnet_download("birdnet_v3.0", dest = withr::local_tempdir())),
               "pam_birdnet_setup")
})

test_that("the doctor finds a downloaded v3.0 model by its content-tagged name", {
  envs <- list(inference = file.path(tempdir(), "none_i"))
  models <- withr::local_tempdir()
  cfg <- list(paths = list(project_root = models),
              birdnet = list(model = "birdnet_v3.0", model_dir = models, precision = "fp32"))
  d <- suppressMessages(pam_birdnet_doctor(envs, quiet = TRUE, cfg = cfg))
  expect_equal(d$status[d$check == "model"], "warn")
  expect_match(d$detail[d$check == "model"], "birdnet_v3.0")
  # 3.0 runs on ONNX unless the config says otherwise: only the onnx file counts
  tf <- file.path(models, "acoustic-models", "v3.0", "tf"); dir.create(tf, recursive = TRUE)
  file.create(file.path(tf, "model-fp32-a932aea50ec9.tflite"))
  d <- suppressMessages(pam_birdnet_doctor(envs, quiet = TRUE, cfg = cfg))
  expect_equal(d$status[d$check == "model"], "warn")
  ox <- file.path(models, "acoustic-models", "v3.0", "onnx"); dir.create(ox, recursive = TRUE)
  file.create(file.path(ox, "model-fp32-a932aea50ec9.onnx"))
  d <- suppressMessages(pam_birdnet_doctor(envs, quiet = TRUE, cfg = cfg))
  expect_equal(d$status[d$check == "model"], "ok")
  cfg$birdnet$library <- "litert"
  d <- suppressMessages(pam_birdnet_doctor(envs, quiet = TRUE, cfg = cfg))
  expect_equal(d$status[d$check == "model"], "ok")
})

test_that("the doctor reports the configured model", {
  envs <- list(inference = file.path(tempdir(), "none_i"), training = file.path(tempdir(), "none_t"),
               soundscape = file.path(tempdir(), "none_s"))
  empty <- withr::local_tempdir()
  cfg <- list(paths = list(project_root = empty),
              birdnet = list(model_dir = empty, classifier_name = "Missing"))
  d <- suppressMessages(pam_birdnet_doctor(envs, quiet = TRUE, cfg = cfg))
  row <- d[d$check == "model", ]
  expect_equal(row$status, "fail")
  expect_match(row$detail, "pam_birdnet_download")
  cfg$birdnet$model <- "birdnet_v2.4"
  d <- suppressMessages(pam_birdnet_doctor(envs, quiet = TRUE, cfg = cfg))
  expect_equal(d$status[d$check == "model"], "warn")
})

test_that("doctor flags an inference environment with birdnet older than 1.7", {
  env <- withr::local_tempdir()
  py <- pam_birdnet_python_path(env)
  dir.create(dirname(py), recursive = TRUE); file.create(py)
  probe <- function(ver) function(python) list(python = "3.12.0", `pkg_birdnet` = ver,
                                              `pkg_tensorflow` = "2.21.0", `pkg_ai-edge-litert` = "missing")
  local_mocked_bindings(pam_birdnet_probe = probe("0.2.16"))
  res <- suppressMessages(pam_birdnet_doctor(envs = list(inference = env), quiet = TRUE))
  expect_equal(res$status[res$check == "inference:birdnet"], "fail")
  expect_match(res$detail[res$check == "inference:birdnet"], "recreate = TRUE", fixed = TRUE)
  local_mocked_bindings(pam_birdnet_probe = probe("1.7.0"))
  res <- suppressMessages(pam_birdnet_doctor(envs = list(inference = env), quiet = TRUE))
  expect_equal(res$status[res$check == "inference:birdnet"], "ok")
})

test_that("the probe script looks for the LiteRT and ONNX runtimes", {
  s <- paste(pam_birdnet_probe_script(), collapse = "\n")
  expect_match(s, "ai-edge-litert", fixed = TRUE)
  expect_match(s, "onnxruntime", fixed = TRUE)
})
