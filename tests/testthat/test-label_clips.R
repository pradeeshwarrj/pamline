mk_tbl <- function(file, s, e, common = "Great Tit", sci = NA) {
  pam_label_table(data.frame(file = file, start_s = s, end_s = e,
                             common_name = common, scientific_name = sci,
                             stringsAsFactors = FALSE))
}

make_wav <- function(path, seconds, sr = 16000, freq = 1000, stereo = FALSE) {
  t <- seq_len(round(seconds * sr)) / sr
  l <- round(8000 * sin(2 * pi * freq * t))
  w <- if (stereo) {
    tuneR::Wave(left = l, right = round(l / 2), samp.rate = sr, bit = 16)
  } else {
    tuneR::Wave(left = l, samp.rate = sr, bit = 16)
  }
  tuneR::writeWave(w, path)
  path
}

new_dir <- function(name) {
  d <- file.path(tempdir(), name)
  unlink(d, recursive = TRUE)
  dir.create(d, recursive = TRUE)
  d
}

test_that("a short annotation gets one centred window", {
  w <- pam_label_windows(mk_tbl("a.wav", 10, 11), c(a.wav = 60))
  expect_equal(nrow(w), 1L)
  expect_equal(w$clip_start_s, 9)
  expect_equal(w$clip_end_s, 12)
  expect_equal(w$overlap_s, 1)
  expect_false(w$padded)
  expect_equal(w$kind, "event")
  expect_equal(w$class_species, "Great Tit")
  expect_equal(w$annotation_ids, pam_label_table(mk_tbl("a.wav", 10, 11))$id)
})

test_that("windows are shifted inward at both file edges", {
  w1 <- pam_label_windows(mk_tbl("a.wav", 0.2, 0.9), c(a.wav = 60))
  expect_equal(c(w1$clip_start_s, w1$clip_end_s), c(0, 3))
  w2 <- pam_label_windows(mk_tbl("a.wav", 59.2, 59.9), c(a.wav = 60))
  expect_equal(c(w2$clip_start_s, w2$clip_end_s), c(57, 60))
  expect_false(w2$padded)
})

test_that("a file shorter than the clip gets one padded window", {
  w <- pam_label_windows(mk_tbl("a.wav", c(0.5, 1.5), c(1, 2)), c(a.wav = 2.2))
  expect_equal(nrow(w), 1L)
  expect_equal(c(w$clip_start_s, w$clip_end_s), c(0, 3))
  expect_true(w$padded)
  expect_equal(w$overlap_s, 1)
})

test_that("a long annotation is split into consecutive windows, with overlap", {
  w <- pam_label_windows(mk_tbl("a.wav", 10, 17), c(a.wav = 60))
  expect_equal(w$clip_start_s, c(10, 13, 16))
  w <- pam_label_windows(mk_tbl("a.wav", 10, 17.5), c(a.wav = 60))
  expect_equal(w$clip_start_s, c(10, 13, 16))
  expect_equal(w$overlap_s, c(3, 3, 1.5))
  w2 <- pam_label_windows(mk_tbl("a.wav", 10, 17.5), c(a.wav = 60), overlap_s = 1)
  expect_equal(w2$clip_start_s, c(10, 12, 14, 16))
  expect_error(pam_label_windows(mk_tbl("a.wav", 1, 2), c(a.wav = 60), overlap_s = 3), "overlap_s")
})

test_that("a tail with too little annotation is dropped", {
  w <- pam_label_windows(mk_tbl("a.wav", 10, 16.4), c(a.wav = 60))
  expect_equal(w$clip_start_s, c(10, 13))
  w <- pam_label_windows(mk_tbl("a.wav", 10, 16.4), c(a.wav = 60), min_overlap_s = 0.2)
  expect_equal(w$clip_start_s, c(10, 13, 16))
})

test_that("merge_gap_s groups close annotations of the same species", {
  tbl <- mk_tbl("a.wav", c(10, 11.2), c(10.5, 11.7))
  w <- pam_label_windows(tbl, c(a.wav = 60), merge_gap_s = 1)
  expect_equal(nrow(w), 1L)
  expect_equal(w$overlap_s, 1)
  expect_equal(w$clip_start_s, 9.35)
  expect_equal(length(strsplit(w$annotation_ids, ";")[[1L]]), 2L)
  w2 <- pam_label_windows(tbl, c(a.wav = 60), merge_gap_s = 0.5, min_overlap_s = 0.5)
  expect_equal(nrow(w2), 2L)
})

test_that("min_overlap_s uses the box length for short annotations", {
  w <- pam_label_windows(mk_tbl("a.wav", 10, 10.3), c(a.wav = 60), min_overlap_s = 1)
  expect_equal(nrow(w), 1L)
  expect_equal(w$overlap_s, 0.3)
})

test_that("several species: each gives a row per species, skip drops mixed windows", {
  tbl <- pam_label_table(data.frame(
    file = "a.wav", start_s = c(10, 10.5, 40), end_s = c(11, 11.5, 41),
    common_name = c("Great Tit", "Blackbird", "Robin")))
  each <- pam_label_windows(tbl, c(a.wav = 60))
  expect_setequal(each$class_species, c("Great Tit", "Blackbird", "Robin"))
  expect_equal(nrow(each), 3L)
  skip <- pam_label_windows(tbl, c(a.wav = 60), multi_species = "skip")
  expect_equal(skip$class_species, "Robin")
})

test_that("species argument limits event windows only", {
  tbl <- pam_label_table(data.frame(
    file = "a.wav", start_s = c(10, 40), end_s = c(11, 41),
    common_name = c("Great Tit", "Robin")))
  w <- pam_label_windows(tbl, c(a.wav = 60), species = "robin")
  expect_equal(w$class_species, "Robin")
})

test_that("tile mode cuts complete files only and handles the last segment", {
  tbl <- pam_label_table(data.frame(
    file = c("a.wav", "b.wav"), start_s = c(1, 1), end_s = c(2.5, 2.5),
    common_name = "Great Tit"))
  d <- c(a.wav = 7, b.wav = 7)
  w <- pam_label_windows(tbl, d, mode = "tile", complete_files = "a")
  expect_equal(unique(w$file), "a.wav")
  expect_equal(w$clip_start_s, 0)
  expect_equal(w$overlap_s, 1.5)
  w2 <- pam_label_windows(pam_label_table(data.frame(file = "a.wav", start_s = 6.2, end_s = 6.9,
                                                    common_name = "Great Tit")),
                          d, mode = "tile", complete_files = "a.wav", min_overlap_s = 0.5)
  expect_equal(nrow(w2), 0L)  # last segment (6-7) is short and dropped
  w3 <- pam_label_windows(pam_label_table(data.frame(file = "a.wav", start_s = 6.2, end_s = 6.9,
                                                    common_name = "Great Tit")),
                          d, mode = "tile", complete_files = "a.wav", min_overlap_s = 0.5,
                          keep_last = TRUE)
  expect_equal(nrow(w3), 1L)
  expect_equal(c(w3$clip_start_s, w3$clip_end_s), c(6, 9))
  expect_true(w3$padded)
  expect_equal(nrow(pam_label_windows(tbl, d, mode = "tile")), 0L)
})

test_that("noise windows are clear of annotations and reproducible", {
  tbl <- pam_label_table(data.frame(
    file = "a.wav", start_s = c(10, 20), end_s = c(12, 22), common_name = "Great Tit"))
  args <- list(tbl = tbl, durations = c(a.wav = 60), noise = "per_file",
               noise_per_file = 5, noise_margin_s = 1, complete_files = "a.wav")
  w <- do.call(pam_label_windows, args)
  n <- w[w$kind == "noise"]
  expect_equal(nrow(n), 5L)
  expect_true(all(n$class_species == "noise"))
  clear <- vapply(seq_len(nrow(n)), function(i) {
    all(c(12 + 1 <= n$clip_start_s[i] | 10 - 1 >= n$clip_end_s[i]),
        c(22 + 1 <= n$clip_start_s[i] | 20 - 1 >= n$clip_end_s[i]))
  }, logical(1))
  expect_true(all(clear))
  expect_true(all(n$clip_start_s >= 0 & n$clip_end_s <= 60))
  w2 <- do.call(pam_label_windows, args)
  expect_equal(w, w2)
  w3 <- do.call(pam_label_windows, c(args, list(seed = 99)))
  expect_false(isTRUE(all.equal(w, w3)))
  # not complete: no noise
  args$complete_files <- NULL
  expect_false(any(do.call(pam_label_windows, args)$kind == "noise"))
})

test_that("pam_label_windows with nothing to cut returns an empty typed table", {
  w <- pam_label_windows(pam_label_table(), c(a.wav = 5))
  expect_equal(nrow(w), 0L)
  expect_true(all(c("file", "clip_start_s", "clip_end_s", "class_species", "kind") %in% names(w)))
})

test_that("clips have the exact length, and the manifest matches the files", {
  d <- new_dir("clips_basic")
  make_wav(file.path(d, "rec1.wav"), 20, sr = 16000)
  ann <- mk_tbl("rec1.wav", c(5, 12), c(6, 13), "Great Tit", "Parus major")
  res <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "out"), quiet = TRUE)
  expect_equal(nrow(res$clips), 2L)
  expect_true(all(res$clips$status == "created"))
  files <- list.files(file.path(d, "out"), recursive = TRUE, pattern = "\\.wav$")
  expect_equal(length(files), 2L)
  expect_true(all(grepl("^Great Tit/rec1_[0-9]+_[0-9a-f]{8}\\.wav$", files)))
  expect_false(dir.exists(file.path(d, "out", "clips")))
  expect_true(file.exists(file.path(d, "out", "clips_manifest.csv")))
  w <- tuneR::readWave(file.path(d, "out", files[1]))
  expect_equal(length(w@left), 48000L)
  expect_false(w@stereo)
  man <- data.table::fread(file.path(d, "out", "clips_manifest.csv"))
  expect_setequal(man$clip, files)
  expect_true(all(file.exists(file.path(d, "out", man$clip))))
  expect_true(all(c("clip", "set", "class", "source_file", "clip_start_s", "clip_end_s",
                    "annotation_ids", "overlap_s", "padded", "created") %in% names(man)))
  expect_equal(res$summary$n_clips, 2L)
  expect_type(res$train_check$issues, "character")
  expect_equal(res$train_check$classes$class, "Great Tit")
  # the source audio is untouched
  expect_equal(tuneR::readWave(file.path(d, "rec1.wav"), header = TRUE)$samples, 20 * 16000)
})

test_that("the clip holds the right part of the recording", {
  d <- new_dir("clips_content")
  sr <- 8000
  x <- c(rep(0, 5 * sr), round(10000 * sin(2 * pi * 500 * seq_len(2 * sr) / sr)), rep(0, 13 * sr))
  tuneR::writeWave(tuneR::Wave(left = x, samp.rate = sr, bit = 16), file.path(d, "r.wav"))
  res <- pam_label_clips(mk_tbl("r.wav", 5, 7), audio_dir = d, out_dir = file.path(d, "o"), quiet = TRUE)
  f <- list.files(file.path(d, "o"), recursive = TRUE, full.names = TRUE, pattern = "\\.wav$")
  w <- tuneR::readWave(f)
  expect_equal(res$clips$clip_start_s, 4.5)
  seg <- w@left
  expect_equal(seg[1:(0.5 * sr)], rep(0, 0.5 * sr))
  expect_equal(seg[(0.5 * sr + 1):(2.5 * sr)], x[(5 * sr + 1):(7 * sr)])
})

test_that("stereo is mixed to mono, or kept with mono = FALSE", {
  d <- new_dir("clips_stereo")
  make_wav(file.path(d, "s.wav"), 10, stereo = TRUE)
  ann <- mk_tbl("s.wav", 4, 5)
  pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "m"), quiet = TRUE)
  w <- tuneR::readWave(list.files(file.path(d, "m"), recursive = TRUE, full.names = TRUE, pattern = "\\.wav$"))
  expect_false(w@stereo)
  src <- tuneR::readWave(file.path(d, "s.wav"), from = 3, to = 6, units = "seconds")
  expect_equal(w@left[1:200], round((src@left[1:200] + src@right[1:200]) / 2), tolerance = 1)
  pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "st"), mono = FALSE, quiet = TRUE)
  w2 <- tuneR::readWave(list.files(file.path(d, "st"), recursive = TRUE, full.names = TRUE, pattern = "\\.wav$"))
  expect_true(w2@stereo)
})

test_that("sample_rate resamples to the exact length", {
  d <- new_dir("clips_resample")
  make_wav(file.path(d, "r.wav"), 10, sr = 16000)
  pam_label_clips(mk_tbl("r.wav", 4, 5), audio_dir = d, out_dir = file.path(d, "o"),
                  sample_rate = 8000, quiet = TRUE)
  w <- tuneR::readWave(list.files(file.path(d, "o"), recursive = TRUE, full.names = TRUE, pattern = "\\.wav$"))
  expect_equal(w@samp.rate, 8000)
  expect_equal(length(w@left), 24000L)
})

test_that("a second run skips existing clips, and the manifest stays the same", {
  d <- new_dir("clips_idem")
  make_wav(file.path(d, "r.wav"), 20)
  ann <- mk_tbl("r.wav", c(3, 10), c(4, 11))
  out <- file.path(d, "o")
  pam_label_clips(ann, audio_dir = d, out_dir = out, quiet = TRUE)
  f <- list.files(out, recursive = TRUE, full.names = TRUE, pattern = "\\.wav$")
  mt <- file.info(f)$mtime
  Sys.sleep(1.1)
  r2 <- pam_label_clips(ann, audio_dir = d, out_dir = out, quiet = TRUE)
  expect_true(all(r2$clips$status == "existing"))
  expect_equal(file.info(f)$mtime, mt)
  expect_equal(nrow(data.table::fread(file.path(out, "clips_manifest.csv"))), 2L)
  r3 <- pam_label_clips(ann, audio_dir = d, out_dir = out, on_existing = "overwrite", quiet = TRUE)
  expect_true(all(r3$clips$status == "created"))
})

test_that("replace removes only the clips in the manifest for the recordings re-cut", {
  d <- new_dir("clips_replace")
  make_wav(file.path(d, "r.wav"), 30)
  make_wav(file.path(d, "q.wav"), 30)
  out <- file.path(d, "o")
  ann <- mk_tbl(c("r.wav", "q.wav"), c(3, 3), c(4, 4))
  pam_label_clips(ann, audio_dir = d, out_dir = out, quiet = TRUE)
  cls <- list.dirs(out, recursive = FALSE)
  foreign <- file.path(cls, "mine.wav")
  file.copy(file.path(d, "r.wav"), foreign)
    # re-cut only r.wav with a different annotation
  ann2 <- mk_tbl("r.wav", 20, 21)
  pam_label_clips(ann2, audio_dir = d, out_dir = out, on_existing = "replace", quiet = TRUE)
  after <- list.files(out, recursive = TRUE, pattern = "\\.wav$")
  expect_true(file.exists(foreign))
  expect_equal(sum(grepl("^.*/q_", after)), 1L)       # q.wav untouched
  expect_equal(sum(grepl("^.*/r_", after)), 1L)       # r.wav re-cut
  expect_false(any(grepl("r_1500_", after)))           # old r clip gone
  man <- data.table::fread(file.path(out, "clips_manifest.csv"))
  expect_equal(nrow(man), 2L)
  expect_true(all(file.exists(file.path(out, man$clip))))
})

test_that("test_fraction puts whole recordings in test_clips", {
  d <- new_dir("clips_split")
  for (r in c("a", "b", "c", "d")) make_wav(file.path(d, paste0(r, ".wav")), 15)
  ann <- mk_tbl(paste0(c("a", "b", "c", "d"), ".wav"), 4, 5)
  res <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o"),
                         test_fraction = 0.5, seed = 3, quiet = TRUE)
  cl <- res$clips
  expect_equal(sum(cl$set == "test"), 2L)
  expect_equal(length(intersect(cl$source_file[cl$set == "test"], cl$source_file[cl$set == "train"])), 0L)
  expect_equal(length(list.files(file.path(d, "o_test"), recursive = TRUE)), 2L)
  expect_equal(length(list.files(file.path(d, "o"), recursive = TRUE, pattern = "\\.wav$")), 2L)
  expect_equal(res$test_dir, file.path(d, "o_test"))
  res2 <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o2"),
                          test_fraction = 0.5, seed = 3, dry_run = TRUE, quiet = TRUE)
  expect_equal(sort(res2$clips$source_file[res2$clips$set == "test"]),
               sort(cl$source_file[cl$set == "test"]))
  expect_error(pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o3"),
                               test_fraction = 2, quiet = TRUE), "test_fraction")
})

test_that("dry_run plans and writes nothing", {
  d <- new_dir("clips_dry")
  make_wav(file.path(d, "r.wav"), 20)
  out <- file.path(d, "o")
  res <- pam_label_clips(mk_tbl("r.wav", 3, 4), audio_dir = d, out_dir = out, dry_run = TRUE, quiet = TRUE)
  expect_equal(nrow(res$clips), 1L)
  expect_null(res$train_check)
  expect_false(dir.exists(out))
})

test_that("unmatched audio, missing species and bad rows are reported, not fatal", {
  d <- new_dir("clips_skip")
  make_wav(file.path(d, "r.wav"), 20)
  ann <- pam_label_table(data.frame(
    file = c("r.wav", "nope.wav", "r.wav", "r.wav", "r.wav", NA),
    start_s = c(3, 3, 5, 9, 50, 1), end_s = c(4, 4, 6, 8, 51, 2),
    common_name = c("Great Tit", "Great Tit", NA, "Great Tit", "Great Tit", "Great Tit")))
  res <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o"), quiet = TRUE)
  expect_equal(nrow(res$clips), 1L)
  sk <- res$skipped
  expect_equal(sk$row, c(2L, 3L, 4L, 5L, 6L))
  expect_match(sk$reason[1], "not found")
  expect_match(sk$reason[2], "no species")
  expect_match(sk$reason[3], "invalid")
  expect_match(sk$reason[4], "after the end")
  expect_match(sk$reason[5], "missing file")
})

test_that("unsafe class names are sanitised in folder names", {
  d <- new_dir("clips_names")
  make_wav(file.path(d, "r.wav"), 20)
  ann <- mk_tbl("r.wav", 3, 4, common = "CON", sci = "Bad: name?")
  pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o"), quiet = TRUE)
  expect_equal(setdiff(list.files(file.path(d, "o")), "clips_manifest.csv"), "CON_")
  ann2 <- mk_tbl("r.wav", 3, 4, common = "NUL", sci = NA)
  pam_label_clips(ann2, audio_dir = d, out_dir = file.path(d, "o2"), quiet = TRUE)
  expect_equal(setdiff(list.files(file.path(d, "o2")), "clips_manifest.csv"), "NUL_")
})

test_that("noise clips and tile mode work end to end", {
  d <- new_dir("clips_noise")
  make_wav(file.path(d, "c.wav"), 30)
  ann <- mk_tbl("c.wav", 10, 11)
  res <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o"), noise = "per_file",
                         noise_per_file = 2, complete_files = "c", quiet = TRUE)
  expect_equal(sum(res$clips$class == "noise"), 2L)
  expect_true(dir.exists(file.path(d, "o", "noise")))
  expect_true("noise" %in% res$train_check$classes$class)
  res2 <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o2"), mode = "tile",
                          complete_files = "c.wav", quiet = TRUE)
  expect_equal(nrow(res2$clips), 1L)
  expect_equal(res2$clips$clip_start_s, 9)
})

test_that("annotation files can be given as a path, and files by path without audio_dir", {
  d <- new_dir("clips_path")
  make_wav(file.path(d, "site1_rec1.wav"), 20)
  sel <- file.path(d, "site1_rec1_selections.txt")
  writeLines(c("Selection\tView\tChannel\tBegin Time (s)\tEnd Time (s)\tLow Freq (Hz)\tHigh Freq (Hz)\tcommon_name",
               "1\tS\t1\t5\t6\t1000\t2000\tGreat Tit"), sel)
  res <- pam_label_clips(sel, audio_dir = d, out_dir = file.path(d, "o"), quiet = TRUE)
  expect_equal(nrow(res$clips), 1L)
  ann <- mk_tbl(file.path(d, "site1_rec1.wav"), 5, 6)
  res2 <- pam_label_clips(ann, out_dir = file.path(d, "o2"), quiet = TRUE)
  expect_equal(nrow(res2$clips), 1L)
})

test_that("flac output and flac or mp3 input work where av supports them", {
  skip_if_not("flac" %in% av::av_encoders()$name, "av cannot encode flac")
  d <- new_dir("clips_flac")
  make_wav(file.path(d, "r.wav"), 12, sr = 16000)
  suppressMessages(av::av_audio_convert(file.path(d, "r.wav"), file.path(d, "f.flac"), format = "flac",
                                        verbose = FALSE))
  expect_equal(pam_label_audio_duration(file.path(d, "f.flac")), 12, tolerance = 0.01)
  res <- pam_label_clips(mk_tbl(c("r.wav", "f.flac"), 4, 5), audio_dir = d,
                         out_dir = file.path(d, "o"), format = "flac", quiet = TRUE)
  expect_equal(nrow(res$clips), 2L)
  f <- list.files(file.path(d, "o"), recursive = TRUE, full.names = TRUE, pattern = "\\.flac$")
  expect_equal(length(f), 2L)
  for (p in f) {
    b <- suppressMessages(av::read_audio_bin(p))
    expect_equal(length(b), 48000L)
  }
  skip_if_not("libmp3lame" %in% av::av_encoders()$name, "av cannot encode mp3")
  suppressMessages(av::av_audio_convert(file.path(d, "r.wav"), file.path(d, "m.mp3"), verbose = FALSE))
  res2 <- pam_label_clips(mk_tbl("m.mp3", 4, 5), audio_dir = d, out_dir = file.path(d, "o2"), quiet = TRUE)
  w <- tuneR::readWave(file.path(d, "o2", res2$clips$clip))
  expect_equal(length(w@left), round(3 * w@samp.rate))
})

test_that("an undecodable file is skipped with a reason", {
  d <- new_dir("clips_bad")
  writeLines("not audio", file.path(d, "bad.wav"))
  res <- pam_label_clips(mk_tbl("bad.wav", 3, 4), audio_dir = d, out_dir = file.path(d, "o"), quiet = TRUE)
  expect_equal(nrow(res$clips), 0L)
  expect_match(res$skipped$reason, "cannot read audio")
})

test_that("folders are named after the label exactly as written", {
  d <- new_dir("clips_label")
  make_wav(file.path(d, "r.wav"), 60)
  ann <- pam_label_table(data.frame(
    file = "r.wav", start_s = c(3, 12, 21, 30, 39, 48), end_s = c(4, 13, 22, 31, 40, 49),
    common_name = c(" Great_Tit ", "Great Tit", "frog (sp.)", "a/b: c?", "Un ID", "Un ID"),
    scientific_name = c("Parus major", NA, NA, NA, NA, NA)))
  res <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o"), quiet = TRUE)
  dirs <- setdiff(list.files(file.path(d, "o")), "clips_manifest.csv")
  expect_setequal(dirs, c("Great_Tit", "Great Tit", "frog (sp.)", "a_b_ c_", "Un ID"))
  expect_equal(sum(res$clips$class == "Un ID"), 2L)
  # the training helper sees only the label folders, not the manifest
  expect_setequal(res$train_check$classes$class, dirs)
  # a name built from both columns is still available
  res2 <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "o2"),
                          class_name = "scientific_common", quiet = TRUE)
  expect_true("Parus major_ Great_Tit" %in% list.files(file.path(d, "o2")) ||
                any(grepl("^Parus major_", list.files(file.path(d, "o2")))))
  expect_equal(pam_label_safe_name(c("CON", "x.", " y ", "a|b", "")), c("CON_", "x", "y", "a_b", NA))
})

test_that("a test set goes to test_dir with the same per-label layout", {
  d <- new_dir("clips_testdir")
  for (r in c("a", "b")) make_wav(file.path(d, paste0(r, ".wav")), 15)
  ann <- mk_tbl(c("a.wav", "b.wav"), 4, 5)
  res <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "tr"),
                         test_dir = file.path(d, "held_out"), test_fraction = 0.5, quiet = TRUE)
  expect_true(dir.exists(file.path(d, "held_out", "Great Tit")))
  expect_true(dir.exists(file.path(d, "tr", "Great Tit")))
  expect_equal(res$test_dir, file.path(d, "held_out"))
  # second run does not duplicate and replace keeps the test set consistent
  res2 <- pam_label_clips(ann, audio_dir = d, out_dir = file.path(d, "tr"),
                          test_dir = file.path(d, "held_out"), test_fraction = 0.5,
                          on_existing = "replace", quiet = TRUE)
  expect_equal(nrow(data.table::fread(file.path(d, "tr", "clips_manifest.csv"))), 2L)
  expect_equal(length(list.files(file.path(d, "held_out"), recursive = TRUE)), 1L)
})
