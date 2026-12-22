# Several reviewers: assignment, consensus, agreement and review packs

rv_samples <- function(n = c(40, 25, 3)) {
  data.table::data.table(
    sample_id = seq_len(sum(n)),
    scientific_name = rep(c("Myophonus horsfieldii", "Eumyias albicaudatus", "Ocyceros griseus"), n),
    common_name = rep(c("Malabar Whistling-Thrush", "Nilgiri Flycatcher", "Malabar Grey Hornbill"), n),
    event_id = sprintf("ev%03d", seq_len(sum(n))), rel = sprintf("r%02d.wav", seq_len(sum(n)) %% 9),
    confidence = rep_len(c(0.35, 0.6, 0.9), sum(n)))
}

rv_cfg <- function(root, ...) {
  list(paths = list(detections = file.path(root, "det"), logs = file.path(root, "logs"), project_root = root,
                    audio_standardized = file.path(root, "audio"), filtered = file.path(root, "filt")),
       birdnet = list(run_id = "t", input = "standardized"), filter = list(ffmpeg_path = "ffmpeg"),
       validation = utils::modifyList(list(bands = list(0.3, 0.5, 0.7, 1.0), seed = 1, clip_pad_s = 1,
                                           n_per_cell = 3, rare_max_events = 10, rare_n = 10,
                                           spec_max_hz = 8000, spec_px = list(300, 120)), list(...)))
}

rv_project <- function(root, samples = rv_samples(), ...) {
  cfg <- rv_cfg(root, ...)
  dir.create(file.path(root, "det", "t", "validation"), recursive = TRUE)
  data.table::fwrite(samples, file.path(root, "det", "t", "validation", "validation_samples.csv"))
  cfg
}

rv_say <- function(cfg, who, ids, verdict, true_species = "", file = NULL, at = "2026-05-01 10:00:00") {
  if (is.null(file)) file <- paste0("validation_results_", who, ".csv")
  data.table::fwrite(data.table::data.table(sample_id = ids, verdict = verdict, true_species = true_species,
                                            note = "", reviewer = who, reviewed_at = at),
                     file.path(cfg$paths$detections, "t", "validation", file))
}

assign_quiet <- function(...) suppressMessages(pam_validation_assign(...))

test_that("clips are split evenly within each species, with the chosen overlap", {
  s <- rv_samples()
  for (ov in c(0, 0.1, 0.5, 1)) {
    a <- pam_split_clips(s, c("Asha", "Ravi", "Meera"), ov)
    expect_setequal(a$sample_id, s$sample_id)
    n_shared <- data.table::uniqueN(a[shared == TRUE, sample_id])
    expect_equal(n_shared, floor(nrow(s) * ov + 0.5), info = ov)
    expect_equal(a[shared == FALSE, anyDuplicated(sample_id)], 0L)
    per <- a[shared == FALSE, .N, by = reviewer]
    if (nrow(per)) expect_lte(diff(range(per$N)), 1L)
    if (ov == 0) {
      sp <- merge(a, s, by = "sample_id")[, .N, by = .(scientific_name, reviewer)]
      expect_true(all(sp[, diff(range(N)), by = scientific_name]$V1 <= 1L))
    }
  }
  expect_false(any(pam_split_clips(s, "Asha", 0.5)$shared))   # one person cannot overlap
  expect_equal(nrow(pam_split_clips(s[0], "Asha", 0.5)), 0L)
})

test_that("a new round only shares out the new clips; reassign moves unreviewed ones", {
  cfg <- rv_project(withr::local_tempdir(), rv_samples(c(20, 0, 0)))
  a1 <- assign_quiet(cfg, reviewers = c("Asha", "Ravi"), overlap = 0.2)
  data.table::fwrite(rv_samples(c(20, 10, 0)), file.path(cfg$paths$detections, "t", "validation", "validation_samples.csv"))
  a2 <- assign_quiet(cfg, reviewers = c("Asha", "Ravi"), overlap = 0.2)
  expect_equal(a2[sample_id <= 20], a1)
  expect_setequal(a2$sample_id, 1:30)
  done <- a2[reviewer == "Asha", sample_id][1:3]
  rv_say(cfg, "Asha", done, "correct")
  a3 <- assign_quiet(cfg, reviewers = c("Asha", "Meera"), overlap = 0, reassign = TRUE)
  expect_equal(a3[sample_id %in% done], a2[sample_id %in% done])
  expect_false("Ravi" %in% a3[!sample_id %in% done, reviewer])
  expect_error(assign_quiet(cfg, reviewers = character()), "names of the reviewers")
  expect_error(assign_quiet(cfg, reviewers = "Asha", overlap = 2), "from 0 to 1")
  expect_error(assign_quiet(cfg, reviewers = c("Asha", "asha")), "upper and lower case")
})

test_that("verdicts given before the review was shared are kept", {
  cfg <- rv_project(withr::local_tempdir(), rv_samples(c(10, 0, 0)))
  rv_say(cfg, "GNI", 1:4, "correct", file = "validation_results.csv")
  a <- assign_quiet(cfg, reviewers = c("Asha", "Ravi"), overlap = 0)
  expect_setequal(a$sample_id, 5:10)
  rv_say(cfg, "Asha", a[reviewer == "Asha", sample_id], "incorrect")
  val <- pam_validation_import(cfg, "t")
  expect_equal(val[sample_id <= 4, unique(verdict)], "correct")
  expect_equal(nrow(val), 4L + a[reviewer == "Asha", .N])
})

test_that("consensus: agreement stands, the rest is a disagreement until settled", {
  cfg <- rv_project(withr::local_tempdir(), rv_samples(c(6, 0, 0)))
  assign_quiet(cfg, reviewers = c("Asha", "Ravi", "Meera"), overlap = 1)
  rv_say(cfg, "Asha", 1:5, c("correct", "incorrect", "correct", "incorrect", "unsure"), c("", "Pavo cristatus", "", "A", ""))
  rv_say(cfg, "Ravi", 1:5, c("correct", "incorrect", "incorrect", "incorrect", "correct"), c("", "Pavo cristatus", "", "B", ""))
  rv_say(cfg, "Meera", 1:3, c("correct", "incorrect", "correct"))
  co <- pam_validation_consensus(cfg, "t")
  expect_equal(co$verdict, c("correct", "incorrect", "disagreement", "incorrect", "disagreement"))
  expect_equal(co$true_species, c("", "Pavo cristatus", "", "", ""))   # clip 4: they named different species
  expect_equal(co$n_reviewers, c(3L, 3L, 3L, 2L, 2L))
  maj <- pam_validation_consensus(cfg, "t", rule = "majority")
  expect_equal(maj$verdict, c("correct", "incorrect", "correct", "incorrect", "disagreement"))
  rv_say(cfg, "GNI", 3, "incorrect", "Pavo cristatus", file = "validation_results_adjudicated.csv")
  fin <- pam_validation_consensus(cfg, "t")
  expect_equal(fin[sample_id == 3, verdict], "incorrect")
  expect_true(fin[sample_id == 3, adjudicated])

  val <- pam_validation_import(cfg, "t")
  pool <- rv_samples(c(6, 0, 0))
  m <- pam_validation_metrics(val, pool, c(0.3, 0.5, 0.7, 1))
  expect_equal(sum(m$cells$n_judged), 4L)       # clip 5 is left out
  sup <- pam_review_support(val, pool, c(0.3, 0.5, 0.7, 1), samples = pool)
  expect_equal(sup$species$n_waiting, 2L)       # clip 5 to settle, clip 6 to review
})

test_that("the report of a shared review holds the agreement", {
  cfg <- rv_project(withr::local_tempdir(), rv_samples(c(10, 0, 0)))
  assign_quiet(cfg, reviewers = c("Asha", "Ravi"), overlap = 1)
  rv_say(cfg, "Asha", 1:10, "correct")
  rv_say(cfg, "Ravi", 1:8, c(rep("correct", 6), "incorrect", "incorrect"))
  m <- suppressMessages(pam_validation_report(cfg, "t", pool = rv_samples(c(10, 0, 0))[, on_list := NA]))
  expect_equal(m$agreement$overall$n, 8L)
  expect_equal(m$agreement$overall$agreement, 0.75)
  expect_equal(nrow(m$agreement$disagreements), 2L)
  expect_false(any(m$agreement$disagreements$settled))
  expect_equal(m$agreement$progress[order(reviewer), done], c(10L, 8L))
  expect_true(file.exists(file.path(cfg$paths$detections, "t", "validation", "reviewer_agreement.csv")))
})

test_that("kappa matches values worked out by hand", {
  # 50 clips: both yes 20, a yes b no 5, a no b yes 10, both no 15 -> po 0.7, pe 0.5
  a <- rep(c("correct", "correct", "incorrect", "incorrect"), c(20, 5, 10, 15))
  b <- rep(c("correct", "incorrect", "correct", "incorrect"), c(20, 5, 10, 15))
  expect_equal(pam_kappa_cohen(a, b), 0.4)
  expect_true(is.na(pam_kappa_cohen(rep("correct", 5), rep("correct", 5))))
  # 4 clips, 3 reviewers, counts (3,0) (2,1) (1,2) (0,3): P = 2/3, pe = 1/2
  m <- rbind(c("c", "c", "c"), c("c", "c", "i"), c("c", "i", "i"), c("i", "i", "i"))
  expect_equal(pam_kappa_fleiss(m)$agreement, 2 / 3)
  expect_equal(pam_kappa_fleiss(m)$kappa, 1 / 3)
})

test_that("file names stay apart for different names", {
  s <- pam_reviewer_slug(c("Asha", "A. Rao", "A Rao", "\u0b85\u0bb0\u0bc1\u0ba3\u0bcd", "adjudicated", "../x"))
  expect_equal(s[1], "Asha")
  expect_equal(anyDuplicated(s), 0L)
  expect_true(all(grepl("^[A-Za-z0-9_-]+$", s)))
  expect_false("adjudicated" %in% s)
})

test_that("without reviewers nothing changes", {
  root <- withr::local_tempdir(); cfg <- rv_project(root)
  rv_say(cfg, "GNI", 1:5, "correct", file = "validation_results.csv")
  val <- pam_validation_import(cfg, "t")
  expect_equal(nrow(val), 5L)
  expect_false(any(c("n_reviewers", "adjudicated") %in% names(val)))
  expect_error(pam_validation_consensus(cfg, "t"), "not shared")
  expect_error(pam_review_source(cfg, "t", adjudicate = TRUE), "not shared")
  expect_equal(pam_review_source(cfg, "t", "x")$results_path, pam_review_paths(cfg, "t")$results)
})

# ---- the app and the packs need clips --------------------------------------------

rv_audio_project <- function(root) {
  cfg <- rv_cfg(root, reviewers = list("Asha", "Ravi"), overlap = 0.5)
  src <- file.path(root, "audio", "G_0001", "test.wav"); dir.create(dirname(src), recursive = TRUE)
  sr <- 16000; t <- seq_len(30 * sr) / sr
  tuneR::writeWave(tuneR::Wave(left = as.integer(8000 * sin(2 * pi * 2000 * t)), samp.rate = sr, bit = 16), src)
  n <- 8
  pool <- data.table::data.table(
    rel = "G_0001/test.wav", filename = "test.wav", grid = "G0001", recorder = "SW01",
    scientific_name = rep(c("Myophonus horsfieldii", "Eumyias albicaudatus"), n / 2),
    common_name = rep(c("Malabar Whistling-Thrush", "Nilgiri Flycatcher"), n / 2),
    confidence = seq(0.35, 0.95, length.out = n), mean_confidence = 0.5, n_windows = 1L,
    start_time = seq_len(n) * 3, end_time = seq_len(n) * 3 + 3, recording_date = as.Date("2026-04-10"),
    detection_datetime = as.POSIXct("2026-04-10 08:00:00", tz = "Asia/Kolkata") + seq_len(n) * 3, on_list = NA)
  pool[, species := paste(scientific_name, common_name, sep = "_")]
  pool[, event_id := paste(rel, scientific_name, start_time, sep = "|")]
  suppressMessages({
    pam_validation_draw(cfg, "t", "stratified", pool = pool)   # shares the clips out by itself
    pam_validation_export(cfg, "t")
  })
  cfg
}

test_that("in a shared review the app shows and saves only the reviewer's own clips", {
  skip_if_not_installed("shiny"); skip_if_not(pam_ffmpeg_available())
  cfg <- rv_audio_project(withr::local_tempdir())
  p <- pam_review_paths(cfg, "t"); who <- pam_read_assignments(p)
  expect_setequal(who$reviewer, c("Asha", "Ravi"))
  expect_error(pam_review_source(cfg, "t", "Nobody"), "Asha")
  judge <- function(r, verdict, n) shiny::testServer(pam_validation_app(cfg, "t", reviewer = r), {
    for (i in seq_len(n)) session$setInputs(verdict = verdict, true_species = "", note = "", save = i)
  })
  n_asha <- who[reviewer == "Asha", .N]; n_ravi <- who[reviewer == "Ravi", .N]
  judge("Asha", "correct", 1); judge("Ravi", "incorrect", n_ravi); judge("Asha", "correct", n_asha - 1)
  a <- pam_read_verdicts(pam_reviewer_file(p, "Asha")); r <- pam_read_verdicts(pam_reviewer_file(p, "Ravi"))
  expect_setequal(a$sample_id, who[reviewer == "Asha", sample_id])     # Ravi's saves did not touch Asha's
  expect_setequal(r$sample_id, who[reviewer == "Ravi", sample_id])
  expect_equal(unique(a$reviewer), "Asha")
  expect_false(file.exists(p$results))

  shared <- unique(who[shared == TRUE, sample_id])
  src <- pam_review_source(cfg, "t", adjudicate = TRUE)
  expect_setequal(src$samples$sample_id, shared)
  shiny::testServer(pam_validation_app(src = src, reviewer = ""), {
    for (i in seq_along(shared)) session$setInputs(verdict = "correct", true_species = "", note = "", reviewer = "GNI", save = i)
    expect_match(as.character(output$meta$html), "Ravi: Incorrect")
  })
  expect_equal(pam_validation_import(cfg, "t")[sample_id %in% shared, unique(verdict)], "correct")
  # settled clips stay listed, so a decision can be changed
  expect_setequal(pam_review_source(cfg, "t", adjudicate = TRUE)$samples$sample_id, shared)
})

test_that("a pack goes out, is reviewed and comes back", {
  skip_if_not_installed("shiny"); skip_if_not_installed("zip"); skip_if_not(pam_ffmpeg_available())
  root <- withr::local_tempdir(); cfg <- rv_audio_project(root)
  p <- pam_review_paths(cfg, "t"); who <- pam_read_assignments(p)
  packs <- suppressMessages(pam_reviewer_pack(cfg, "t"))
  expect_equal(packs[order(reviewer), n_clips], who[, .N, by = reviewer][order(reviewer), N])
  away <- withr::local_tempdir()
  zip_a <- file.path(away, basename(packs[reviewer == "Asha", file])); file.copy(packs[reviewer == "Asha", file], zip_a)

  src <- pam_open_pack(zip_a)
  expect_setequal(src$samples$sample_id, who[reviewer == "Asha", sample_id])
  dir <- dirname(src$results_path)
  # blind: no score, band, site, other reviewers or shared mark anywhere in the text files
  txt <- unlist(lapply(file.path(dir, c("samples.csv", "pack.json", "review.html", "README.txt")), readLines, warn = FALSE))
  expect_false(any(grepl("Ravi|confidence|G0001|G_0001|SW01|\"shared\"|0\\.35", txt)))
  clip <- file.path(dir, "clips", src$samples$clip_file[1])
  expect_match(clip, "\\.flac$"); expect_gt(file.size(clip), 0)

  shiny::testServer(pam_validation_app(src = src), {
    session$setInputs(verdict = "incorrect", true_species = "Pavo cristatus_Indian Peafowl", note = "far, \"loud\"", save = 1)
    session$setInputs(verdict = "correct", true_species = "", note = "", save = 2)
  })
  expect_equal(pam_open_pack(zip_a)$results_path, src$results_path)      # opening again continues
  res <- suppressMessages(pam_reviewer_import(cfg, src$results_path, "t"))
  expect_equal(res$n_new, 2L); expect_equal(res$n_done, 2L)
  back <- pam_read_verdicts(pam_reviewer_file(p, "Asha"))
  expect_equal(back[verdict == "incorrect", note], "far, \"loud\"")
  expect_equal(suppressMessages(pam_reviewer_import(cfg, src$results_path, "t"))$n_new, 0L)

  # an older file does not undo a later verdict
  v <- data.table::fread(src$results_path, colClasses = "character")
  old <- file.path(away, "old.csv")
  data.table::fwrite(data.table::copy(v)[, `:=`(verdict = "unsure", reviewed_at = "2020-01-01 00:00:00")], old)
  suppressMessages(pam_reviewer_import(cfg, old, "t"))
  expect_equal(pam_read_verdicts(pam_reviewer_file(p, "Asha"))$verdict, back$verdict)
  expect_false(file.exists(pam_reviewer_file(p, "Ravi")))

  # files that do not belong here are refused
  bad <- function(change) {
    f <- file.path(away, "bad.csv"); w <- data.table::copy(v); change(w); data.table::fwrite(w, f)
    suppressMessages(pam_reviewer_import(cfg, f, "t"))
  }
  expect_error(bad(function(w) w[, pack_id := "other"]), "not made in this project")
  expect_error(bad(function(w) w[1, sample_id := "999"]), "not in its pack")
  expect_error(bad(function(w) w[1, verdict := "yes"]), "unknown verdict")
  smp <- data.table::fread(p$samples)[, event_id := rev(event_id)]
  data.table::fwrite(smp, p$samples)
  expect_error(bad(function(w) w), "drawn again")
})

test_that("a note with quotes survives being read and saved again", {
  f <- withr::local_tempfile(fileext = ".csv")
  d <- data.table::data.table(sample_id = 1L, verdict = "correct", true_species = NA, note = 'a "b", c',
                              reviewer = "x", reviewed_at = "")
  for (i in 1:3) { data.table::fwrite(d, f); d <- pam_read_verdicts(f) }
  expect_equal(d$note, 'a "b", c')
  expect_equal(d$true_species, "")
})

test_that("only a pamline pack is opened", {
  skip_if_not_installed("zip")
  d <- withr::local_tempdir(); writeLines("x", file.path(d, "a.txt"))
  zip::zip(file.path(d, "a.zip"), "a.txt", root = d)
  expect_error(pam_open_pack(file.path(d, "a.zip")), "not a pamline review pack")
  expect_error(pam_open_pack(d), "not a pamline review pack")
  expect_error(pam_open_pack(file.path(d, "none.zip")), "not found")
})

test_that("text in the pack cannot break out of the review page", {
  tab <- data.table::data.table(sample_id = 1L, scientific_name = "</script><b>", common_name = "x", species = "y",
                                clip_file = "a.flac", spec_file = "a.png", detection_datetime = "", event_offset_s = 1, event_end_offset_s = 2)
  f <- withr::local_tempfile(fileext = ".html")
  pam_write_review_page(tab, list(pack_id = "p", reviewer = "r", verdict_file = "v.csv"), "</script>", pam_i18n("en"), f)
  h <- paste(readLines(f, warn = FALSE), collapse = "\n")
  expect_length(gregexpr("</script>", h, fixed = TRUE)[[1]], 2L)
  expect_false(grepl("@@PACK@@", h, fixed = TRUE))
  # every text the page asks for exists
  asked <- unique(regmatches(h, gregexpr("(?<=\\bT\\.)[a-z_]+", h, perl = TRUE))[[1]])
  tr <- pam_i18n("en")
  expect_true(all(vapply(asked, function(k) tr(paste0("web_", k)) != paste0("web_", k), logical(1))))
})
