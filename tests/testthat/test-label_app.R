quiet_ui <- function(.env = parent.frame()) {
  testthat::local_mocked_bindings(showNotification = function(...) invisible(NULL),
                                  showModal = function(...) invisible(NULL),
                                  removeModal = function(...) invisible(NULL),
                                  .package = "shiny", .env = .env)
}

tone_wav <- function(path, seconds = 20, sr = 16000, freq = 2000) {
  t <- seq_len(round(seconds * sr)) / sr
  tuneR::writeWave(tuneR::Wave(left = round(9000 * sin(2 * pi * freq * t)), samp.rate = sr, bit = 16), path)
  path
}

test_that("window paging maths", {
  expect_equal(pam_lab_n_windows(65, 30), 3L)
  expect_equal(pam_lab_n_windows(60, 30), 2L)
  expect_equal(pam_lab_n_windows(5, 30), 1L)
  expect_equal(pam_lab_n_windows(NA_real_, 30), 1L)
  expect_equal(pam_lab_window_bounds(65, 30, 1), c(0, 30))
  expect_equal(pam_lab_window_bounds(65, 30, 3), c(60, 65))
  expect_equal(pam_lab_window_bounds(65, 30, 99), c(60, 65))
  expect_equal(pam_lab_window_bounds(65, 30, 0), c(0, 30))
  expect_equal(pam_lab_window_of(0, 65, 30), 1L)
  expect_equal(pam_lab_window_of(30, 65, 30), 2L)
  expect_equal(pam_lab_window_of(64.9, 65, 30), 3L)
  expect_equal(pam_lab_window_of(500, 65, 30), 3L)
})

test_that("palettes are colour vectors from quiet to loud", {
  v <- pam_lab_palette("viridis", 10)
  expect_length(v, 10L)
  expect_true(all(grepl("^#[0-9A-F]{6}$", v)))
  expect_equal(v[1], "#440154")
  g <- pam_lab_palette("grey", 3)
  expect_equal(g[3], "#000000")
  expect_error(pam_lab_palette("nope"))
})

test_that("the STFT has the right shape and finds the tone", {
  sr <- 16000
  x <- sin(2 * pi * 2000 * seq_len(sr * 2) / sr)
  st <- pam_lab_stft(x, sr, nfft = 512, max_hz = 6000)
  expect_equal(nrow(st$db), length(st$freqs))
  expect_equal(ncol(st$db), length(st$times))
  expect_lte(max(st$freqs), 6000)
  expect_equal(st$freqs[which.max(rowMeans(st$db))], 2000, tolerance = sr / 512)
  expect_equal(st$freqs[2] - st$freqs[1], sr / 512)
  long <- pam_lab_stft(rnorm(sr * 60), sr, nfft = 1024, max_hz = NULL, max_frames = 500L)
  expect_lte(ncol(long$db), 502L)
  expect_equal(nrow(long$db), 513L)
  short <- pam_lab_stft(rnorm(100), sr, nfft = 512)
  expect_equal(ncol(short$db), 1L)
})

test_that("scaling and rasters", {
  db <- matrix(seq(-100, 0, length.out = 40), nrow = 4)
  z <- pam_lab_scale(db, contrast = 50, gain = 0)
  expect_equal(dim(z), dim(db))
  expect_true(all(z >= 0 & z <= 1))
  expect_equal(max(z), 1)
  expect_equal(min(z), 0)
  pal <- pam_lab_palette("grey", 11)
  img <- pam_lab_raster(matrix(c(0, 1, 0, 1), nrow = 2), pal)
  expect_equal(dim(img), c(2L, 2L))
  # highest frequency (last row of z) is the first row of the image
  expect_equal(img[1, 1], pal[11])
  expect_equal(img[2, 1], pal[1])
  big <- pam_lab_raster(matrix(runif(2000 * 3000), nrow = 2000), pal, max_cols = 100L, max_rows = 50L)
  expect_lte(ncol(big), 100L)
  expect_lte(nrow(big), 51L)
})

test_that("box helpers", {
  ann <- pam_label_table(data.frame(
    file = c("a.wav", "a.wav", "b.wav"), start_s = c(1, 2, 1), end_s = c(5, 3, 5),
    low_hz = c(1000, 1500, 1000), high_hz = c(5000, 2500, 5000), common_name = "x"))
  expect_equal(pam_lab_box_at(ann, "a.wav", 2.5, 2000), ann$id[2])   # smallest wins
  expect_equal(pam_lab_box_at(ann, "a.wav", 4, 4000), ann$id[1])
  expect_true(is.na(pam_lab_box_at(ann, "a.wav", 9, 2000)))
  expect_true(is.na(pam_lab_box_at(ann, "a.wav", 2.5, 100)))
  expect_true(is.na(pam_lab_box_at(ann[0L], "a.wav", 2.5, 100)))
  expect_equal(nrow(pam_lab_boxes_of(ann, "a.wav")), 2L)
  b <- pam_lab_clamp_box(8, -2, 9000, -50, duration = 6, max_hz = 8000)
  expect_equal(unlist(b), c(start_s = 0, end_s = 6, low_hz = 0, high_hz = 8000))
})

test_that("spectrogram plot builds, with and without boxes", {
  d <- withr::local_tempdir()
  p <- tone_wav(file.path(d, "t.wav"), 6)
  sp <- pam_lab_spectrogram(p, 0, 6, nfft = 512, max_hz = 6000)
  expect_equal(sp$rate, 16000)
  expect_equal(sp$start, 0)
  expect_gte(min(sp$times), 0)
  ann <- pam_label_table(data.frame(file = "t.wav", start_s = 1, end_s = 2, low_hz = 1500, high_hz = 3000,
                                    common_name = "Tone"))
  expect_s3_class(pam_lab_spec_plot(sp, ann, ann$id), "ggplot")
  expect_s3_class(pam_lab_spec_plot(sp, ann[0L], NA_character_, palette = "grey"), "ggplot")
  expect_s3_class(pam_lab_overview_plot(ann, 6, c(0, 3)), "ggplot")
  expect_s3_class(pam_lab_overview_plot(ann[0L], 6, c(0, 3), dark = TRUE), "ggplot")
  tf <- tempfile(fileext = ".png")
  ggplot2::ggsave(tf, pam_lab_spec_plot(sp, ann, NA_character_), width = 6, height = 3, dpi = 60)
  expect_true(file.exists(tf))
})

test_that("session files round trip and flag missing recordings", {
  d <- withr::local_tempdir()
  a <- tone_wav(file.path(d, "a.wav"), 2)
  recs <- data.table::data.table(path = c(a, file.path(d, "gone.wav")), name = c("a.wav", "gone.wav"),
                                 done = c(TRUE, FALSE))
  pam_lab_write_session(file.path(d, "proj"), recs, list(window_s = 20, nfft = 512L), "a.wav")
  s <- pam_lab_read_session(file.path(d, "proj"))
  expect_equal(s$recordings$name, c("a.wav", "gone.wav"))
  expect_equal(s$recordings$done, c(TRUE, FALSE))
  expect_equal(s$recordings$missing, c(FALSE, TRUE))
  expect_equal(s$settings$window_s, 20)
  expect_equal(s$current, "a.wav")
  expect_null(pam_lab_read_session(file.path(d, "nothing")))
})

test_that("imported rows are matched to loaded recordings, case and extension aside", {
  tbl <- pam_label_table(data.frame(file = c("SITE1_rec1", "other.wav", "x.flac"), start_s = 1, end_s = 2,
                                    common_name = "a"))
  m <- pam_lab_match_recordings(tbl, c("site1_REC1.wav", "x.flac"))
  expect_equal(m$tbl$file, c("site1_REC1.wav", "other.wav", "x.flac"))
  expect_equal(m$unmatched, "other.wav")
  expect_equal(pam_lab_list_audio(withr::local_tempdir()), character())
})

test_that("the app object builds", {
  expect_s3_class(pam_label_app(), "shiny.appobj")
  expect_s3_class(pam_label_app(out_dir = "x", lang = "en"), "shiny.appobj")
  cfg <- list(paths = list(project_root = "/p"))
  expect_s3_class(pam_label_app(cfg = cfg), "shiny.appobj")
})

test_that("zooming a range keeps the anchor and respects the limits", {
  z <- pam_lab_zoom_range(10, 40, 0.5, anchor = 10, min = 0, max = 100, min_width = 0.5)
  expect_equal(z, c(10, 25))
  z <- pam_lab_zoom_range(10, 40, 0.5, anchor = 25, min = 0, max = 100)
  expect_equal(z, c(17.5, 32.5))
  z <- pam_lab_zoom_range(10, 40, 2, anchor = 40, min = 0, max = 100)
  expect_equal(z, c(0, 60))   # width 60, anchor at the right end, pushed inside the bounds
  expect_equal(diff(z), 60)
  expect_gte(z[1], 0)
  expect_lte(z[2], 100)
  # zooming out is capped by the recording, zooming in by the minimum width
  expect_equal(pam_lab_zoom_range(10, 40, 100, 20, 0, 100), c(0, 100))
  expect_equal(diff(pam_lab_zoom_range(10, 10.6, 0.01, 10.3, 0, 100, min_width = 0.5)), 0.5)
  expect_equal(diff(pam_lab_zoom_range(0, 50, 10, 25, 0, 1000, max_width = 300)), 300)
  # an anchor outside the range is treated as at the edge
  z <- pam_lab_zoom_range(10, 20, 0.5, anchor = 99, 0, 100)
  expect_equal(z, c(15, 20))
})

test_that("panning is clamped and keeps the width", {
  expect_equal(pam_lab_pan_range(10, 20, 5, 0, 100), c(15, 25))
  expect_equal(pam_lab_pan_range(10, 20, -50, 0, 100), c(0, 10))
  expect_equal(pam_lab_pan_range(10, 20, 500, 0, 100), c(90, 100))
  expect_equal(pam_lab_pan_range(0, 30, 5, 0, 20), c(0, 20))
})

test_that("scroll positions convert both ways", {
  expect_equal(pam_lab_range_frac(0, 30, 0, 90), 0)
  expect_equal(pam_lab_range_frac(60, 90, 0, 90), 1)
  expect_equal(pam_lab_range_frac(30, 60, 0, 90), 0.5)
  expect_equal(pam_lab_range_frac(0, 90, 0, 90), 0)
  expect_equal(pam_lab_range_at(0.5, 30, 0, 90), c(30, 60))
  expect_equal(pam_lab_range_at(2, 30, 0, 90), c(60, 90))
  expect_equal(pam_lab_range_at(0, 500, 0, 90), c(0, 90))
})

make_ann <- function() {
  pam_label_table(data.frame(
    file = "a.wav", start_s = c(2, 6, 10), end_s = c(3, 8, 11),
    low_hz = c(1000, 2000, NA), high_hz = c(3000, 4000, NA),
    common_name = c("Wren", "Robin", "Wren"),
    scientific_name = c("Troglodytes troglodytes", NA, NA)))
}

test_that("setting and moving boxes is clamped to the recording", {
  a <- make_ann()
  b <- pam_lab_set_box(a, a$id[1], 4, 1, 500, 9000, duration = 20, top = 8000)
  expect_equal(b$start_s[1], 1)
  expect_equal(b$end_s[1], 4)
  expect_equal(b$low_hz[1], 500)
  expect_equal(b$high_hz[1], 8000)
  expect_identical(pam_lab_set_box(a, a$id[1], 3, 3, 500, 900, 20, 8000), a)    # empty box refused
  expect_identical(pam_lab_set_box(a, "nope", 1, 2, 500, 900, 20, 8000), a)
  expect_identical(pam_lab_set_box(a, a$id[1], NA, 2, 500, 900, 20, 8000), a)
  m <- pam_lab_move_boxes(a, a$id[1:2], dt = 1, df = 500, duration = 20, top = 8000)
  expect_equal(m$start_s, c(3, 7, 10))
  expect_equal(m$low_hz[1:2], c(1500, 2500))
  expect_equal(m$end_s[3], 11)               # not selected: unchanged
  # moves are limited as a group, shapes are kept
  m <- pam_lab_move_boxes(a, a$id[1:2], dt = -100, df = 0, duration = 20, top = 8000)
  expect_equal(m$start_s[1:2], c(0, 4))
  m <- pam_lab_move_boxes(a, a$id[1:2], dt = 100, df = 100000, duration = 20, top = 8000)
  expect_equal(m$end_s[1:2], c(15, 20))
  expect_equal(max(m$high_hz[1:2]), 8000)
  expect_equal(m$high_hz[1] - m$low_hz[1], 2000)
  # a box without a frequency range moves in time only
  m <- pam_lab_move_boxes(a, a$id[3], dt = 2, df = 500, duration = 20, top = 8000)
  expect_equal(c(m$start_s[3], m$low_hz[3]), c(12, NA))
})

test_that("bulk edits set only the fields given", {
  a <- make_ann()
  b <- pam_lab_bulk_set(a, a$id[2:3], list(common_name = "Great Tit", confidence = "0.7", sound_type = " song "))
  expect_equal(b$common_name, c("Wren", "Great Tit", "Great Tit"))
  expect_equal(b$confidence, c(NA, 0.7, 0.7))
  expect_equal(b$sound_type, c(NA, "song", "song"))
  expect_equal(b$scientific_name, a$scientific_name)
  c2 <- pam_lab_bulk_set(a, a$id, list(scientific_name = "", bogus = "x"))
  expect_true(all(is.na(c2$scientific_name)))
  expect_false("bogus" %in% names(c2))
})

test_that("scientific names are looked up from the common name", {
  a <- make_ann()
  expect_equal(pam_lab_sci_lookup(a, "wren"), "Troglodytes troglodytes")
  expect_true(is.na(pam_lab_sci_lookup(a, "Robin")))
  expect_true(is.na(pam_lab_sci_lookup(a, "")))
  expect_true(is.na(pam_lab_sci_lookup(a, NA)))
})

test_that("rectangles, stepping and selection helpers", {
  a <- make_ann()
  expect_equal(pam_lab_boxes_in_rect(a, "a.wav", 2.5, 7, 0, 5000), a$id[1:2])
  expect_equal(pam_lab_boxes_in_rect(a, "a.wav", 9, 12, 100, 200), a$id[3])   # no frequency: any
  expect_equal(pam_lab_boxes_in_rect(a, "a.wav", 7, 2.5, 5000, 0), a$id[1:2])  # any corner order
  expect_length(pam_lab_boxes_in_rect(a, "b.wav", 0, 100, 0, 9000), 0L)
  expect_equal(pam_lab_step_box(a, "a.wav", NA, 1), a$id[1])
  expect_equal(pam_lab_step_box(a, "a.wav", NA, -1), a$id[3])
  expect_equal(pam_lab_step_box(a, "a.wav", a$id[1], 1), a$id[2])
  expect_equal(pam_lab_step_box(a, "a.wav", a$id[3], 1), a$id[3])
  expect_equal(pam_lab_step_box(a, "a.wav", a$id[1], -1), a$id[1])
  expect_true(is.na(pam_lab_step_box(a[0L], "a.wav", NA, 1)))
  expect_equal(pam_lab_sel_update(character(), "x"), "x")
  expect_equal(pam_lab_sel_update("x", "y"), "y")
  expect_equal(pam_lab_sel_update("x", "y", add = TRUE), c("x", "y"))
  expect_equal(pam_lab_sel_update(c("x", "y"), "x", add = TRUE), "y")
  expect_equal(pam_lab_sel_update(c("x", "y"), NA), character())
  expect_equal(pam_lab_sel_update(c("x", "y"), NA, add = TRUE), c("x", "y"))
})

test_that("the history keeps 100 steps and clears redo after a new edit", {
  h <- pam_lab_hist_new(3L)
  expect_null(pam_lab_hist_undo(h, "now"))
  expect_null(pam_lab_hist_redo(h, "now"))
  h <- pam_lab_hist_push(h, "s1")
  h <- pam_lab_hist_push(h, "s2")
  u <- pam_lab_hist_undo(h, "s3")
  expect_equal(u$state, "s2")
  r <- pam_lab_hist_redo(u$hist, "s2")
  expect_equal(r$state, "s3")
  expect_length(r$hist$redo, 0L)
  # a new edit after an undo drops redo
  u <- pam_lab_hist_undo(h, "s3")
  expect_length(u$hist$redo, 1L)
  h2 <- pam_lab_hist_push(u$hist, "s2")
  expect_length(h2$redo, 0L)
  # the oldest step falls out
  h <- pam_lab_hist_new(3L)
  for (i in 1:5) h <- pam_lab_hist_push(h, i)
  expect_equal(unlist(h$undo), 3:5)
  # many steps back, in order
  h <- pam_lab_hist_new(100L)
  for (i in 1:60) h <- pam_lab_hist_push(h, i)
  cur <- 61
  for (k in 60:1) {
    u <- pam_lab_hist_undo(h, cur)
    expect_equal(u$state, k)
    h <- u$hist
    cur <- u$state
  }
  expect_null(pam_lab_hist_undo(h, cur))
})

test_that("the spectrogram plot can show a frequency range", {
  d <- withr::local_tempdir()
  p <- tone_wav(file.path(d, "t.wav"), 4)
  sp <- pam_lab_spectrogram(p, 0, 4, nfft = 512, max_hz = 6000)
  gp <- pam_lab_spec_plot(sp, pam_label_table()[0L], character(), f_lim = c(1000, 3000))
  expect_s3_class(gp, "ggplot")
  expect_equal(gp$coordinates$limits$y, c(1000, 3000))
})

test_that("the app loads recordings, draws, edits and saves", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 20)
  out <- file.path(d, "proj")
  shiny::testServer(pam_label_app(files = rec, out_dir = out), {
    expect_equal(nrow(rv$recs), 1L)
    expect_equal(rv$recs$name, "rec1.wav")
    expect_equal(rv$cur, 1L)
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, mode = "draw", window_s = 10, nfft = 512, max_hz = 6000,
                      palette = "viridis", contrast = 60, gain = 0)
    expect_equal(rv$span, 10)
    s <- spec()
    expect_equal(s$start, 0)
    expect_equal(s$end, 10)
    expect_equal(s$rate, 16000)
    session$setInputs(ed_species = "Great Tit")
    session$setInputs(brush = list(xmin = 2, xmax = 3.5, ymin = 1000, ymax = 4000))
    expect_equal(nrow(rv$ann), 1L)
    expect_equal(rv$ann$file, "rec1.wav")
    expect_equal(rv$ann$start_s, 2)
    expect_equal(rv$ann$common_name, "Great Tit")
    expect_equal(rv$sel, rv$ann$id)
    saved <- data.table::fread(file.path(out, "annotations.csv"))
    expect_equal(nrow(saved), 1L)
    expect_equal(saved$common_name, "Great Tit")
    expect_true(file.exists(file.path(out, "session.yml")))
    # a too small brush draws nothing
    session$setInputs(brush = list(xmin = 5, xmax = 5.001, ymin = 1000, ymax = 4000))
    expect_equal(nrow(rv$ann), 1L)
    # edit the box, including its scientific name
    session$setInputs(ed_start = 2.2, ed_end = 3.4, ed_low = 1200, ed_high = 3800,
                      ed_species = "Blackbird", ed_sci = "Turdus merula", ed_sound = "song", ed_sex = "m",
                      ed_stage = "", ed_conf = 0.8, ed_notes = "clear")
    session$setInputs(save_box = 1)
    expect_equal(rv$ann$start_s, 2.2)
    expect_equal(rv$ann$common_name, "Blackbird")
    expect_equal(rv$ann$scientific_name, "Turdus merula")
    expect_equal(rv$ann$sound_type, "song")
    expect_equal(rv$ann$confidence, 0.8)
    expect_true(is.na(rv$ann$life_stage))
    saved <- data.table::fread(file.path(out, "annotations.csv"))
    expect_equal(saved$scientific_name, "Turdus merula")
    # an invalid edit is refused
    session$setInputs(ed_start = 9, ed_end = 3, save_box = 2)
    expect_equal(rv$ann$start_s, 2.2)
    # select mode picks the box under the click, and clicking empty space clears it
    session$setInputs(mode = "select")
    session$setInputs(spec_click = list(x = 2.5, y = 2000))
    expect_equal(rv$sel, rv$ann$id)
    session$setInputs(spec_click = list(x = 8, y = 5000))
    expect_length(rv$sel, 0L)
    # no drawing in select mode
    session$setInputs(brush = list(xmin = 6, xmax = 8, ymin = 5000, ymax = 5500))
    expect_equal(nrow(rv$ann), 1L)
    # delete
    session$setInputs(spec_click = list(x = 2.5, y = 2000))
    session$setInputs(delete_box = 1)
    expect_equal(nrow(rv$ann), 0L)
    expect_length(rv$sel, 0L)
    expect_equal(nrow(data.table::fread(file.path(out, "annotations.csv"))), 0L)
  })
})

test_that("undo and redo go back and forward through many steps", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 40)
  out <- file.path(d, "proj")
  shiny::testServer(pam_label_app(files = rec, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 40, mode = "draw", nfft = 512, max_hz = 6000)
    for (k in 1:6) {
      session$setInputs(brush = list(xmin = 2 * k, xmax = 2 * k + 1, ymin = 1000, ymax = 3000))
    }
    expect_equal(nrow(rv$ann), 6L)
    expect_equal(length(rv$hist$undo), 6L)
    for (k in 1:4) session$setInputs(undo = k)
    expect_equal(nrow(rv$ann), 2L)
    expect_equal(length(rv$hist$redo), 4L)
    session$setInputs(redo = 1)
    expect_equal(nrow(rv$ann), 3L)
    expect_equal(nrow(data.table::fread(file.path(out, "annotations.csv"))), 3L)
    # a new change clears redo
    session$setInputs(brush = list(xmin = 30, xmax = 31, ymin = 1000, ymax = 3000))
    expect_equal(nrow(rv$ann), 4L)
    expect_length(rv$hist$redo, 0L)
    session$setInputs(redo = 2)
    expect_equal(nrow(rv$ann), 4L)
    # undo everything
    for (k in 10:20) session$setInputs(undo = k)
    expect_equal(nrow(rv$ann), 0L)
    expect_length(rv$hist$undo, 0L)
    expect_match(output$hist_buttons$html, "disabled", fixed = TRUE)
    # keyboard: Ctrl+Z / Ctrl+Y
    session$setInputs(redo = 99)
    expect_equal(nrow(rv$ann), 1L)
    session$setInputs(key = list(key = "z", ctrl = TRUE, shift = FALSE, alt = FALSE, t = 1))
    expect_equal(nrow(rv$ann), 0L)
    session$setInputs(key = list(key = "y", ctrl = TRUE, shift = FALSE, alt = FALSE, t = 2))
    expect_equal(nrow(rv$ann), 1L)
    session$setInputs(key = list(key = "z", ctrl = TRUE, shift = FALSE, alt = FALSE, t = 3))
    session$setInputs(key = list(key = "z", ctrl = TRUE, shift = TRUE, alt = FALSE, t = 4))
    expect_equal(nrow(rv$ann), 1L)
  })
})

test_that("moving and resizing boxes with the drag input of the browser script", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 30)
  out <- file.path(d, "proj")
  ann <- pam_label_table(data.frame(file = "rec1.wav", start_s = c(5, 12), end_s = c(7, 14),
                                    low_hz = c(1000, 2000), high_hz = c(3000, 4000), common_name = "Wren"))
  shiny::testServer(pam_label_app(files = rec, annotations = ann, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 30, mode = "select", nfft = 512, max_hz = 6000)
    first <- rv$ann$id[1]
    second <- rv$ann$id[2]
    # resize: the new extent comes straight from the script
    session$setInputs(box_drag = list(kind = "resize", id = first, start = 4.5, end = 8, low = 900,
                                      high = 3500, t = 1))
    expect_equal(rv$ann$start_s[1], 4.5)
    expect_equal(rv$ann$end_s[1], 8)
    expect_equal(rv$ann$high_hz[1], 3500)
    # the extent is clamped to the recording and the frequency range, and swapped corners are fine
    session$setInputs(box_drag = list(kind = "resize", id = first, start = 40, end = 8, low = 99999,
                                      high = 3500, t = 2))
    expect_equal(rv$ann$start_s[1], 8)
    expect_equal(rv$ann$end_s[1], 30)
    expect_lte(rv$ann$high_hz[1], 8000)
    # a collapsed box is refused
    before <- data.table::copy(rv$ann)
    session$setInputs(box_drag = list(kind = "resize", id = first, start = 5, end = 5, low = 1000,
                                      high = 2000, t = 3))
    expect_equal(rv$ann$start_s, before$start_s)
    # move: the first box shifts by the difference of its start and low
    session$setInputs(box_drag = list(kind = "move", id = second, start = 15, end = 17, low = 2500,
                                      high = 4500, t = 4))
    expect_equal(rv$ann$start_s[2], 15)
    expect_equal(rv$ann$end_s[2], 17)
    expect_equal(rv$ann$low_hz[2], 2500)
    expect_equal(rv$ann$high_hz[2], 4500)
    # moving past the end is limited, the size is kept
    session$setInputs(box_drag = list(kind = "move", id = second, start = 50, end = 52, low = 2500,
                                      high = 4500, t = 5))
    expect_equal(rv$ann$end_s[2], 30)
    expect_equal(rv$ann$end_s[2] - rv$ann$start_s[2], 2)
    # unknown ids do nothing
    n_hist <- length(rv$hist$undo)
    session$setInputs(box_drag = list(kind = "move", id = "nope", start = 1, end = 2, low = 1, high = 2, t = 6))
    expect_equal(length(rv$hist$undo), n_hist)
    # every drag can be undone
    session$setInputs(undo = 1)
    expect_equal(rv$ann$start_s[2], 15)
    expect_equal(data.table::fread(file.path(out, "annotations.csv"))$start_s[2], 15)
  })
})

test_that("dragging one box of a multi-selection moves them all", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 30)
  ann <- pam_label_table(data.frame(file = "rec1.wav", start_s = c(5, 12, 20), end_s = c(7, 14, 22),
                                    low_hz = 1000, high_hz = 3000, common_name = "Wren"))
  shiny::testServer(pam_label_app(files = rec, annotations = ann, out_dir = file.path(d, "p")), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = file.path(d, "p"), window_s = 30, mode = "select")
    ids <- rv$ann$id
    session$setInputs(box_click = list(id = ids[1], shift = FALSE, ctrl = FALSE, t = 1))
    session$setInputs(box_click = list(id = ids[2], shift = TRUE, ctrl = FALSE, t = 2))
    expect_equal(rv$sel, ids[1:2])
    session$setInputs(box_drag = list(kind = "move", id = ids[1], start = 6, end = 8, low = 1500,
                                      high = 3500, t = 3))
    expect_equal(rv$ann$start_s, c(6, 13, 20))
    expect_equal(rv$ann$low_hz, c(1500, 1500, 1000))
    expect_equal(rv$sel, ids[1:2])
  })
})

test_that("multi-select by click, ctrl-click, rubber band, table and keyboard", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 30)
  ann <- pam_label_table(data.frame(file = "rec1.wav", start_s = c(5, 12, 20), end_s = c(7, 14, 22),
                                    low_hz = 1000, high_hz = 3000, common_name = c("Wren", "Robin", "Wren")))
  out <- file.path(d, "p")
  shiny::testServer(pam_label_app(files = rec, annotations = ann, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 30, mode = "select", nfft = 512, max_hz = 6000)
    ids <- rv$ann$id
    # ctrl+click toggles
    session$setInputs(mods = list(shift = FALSE, ctrl = TRUE, t = 1))
    session$setInputs(spec_click = list(x = 6, y = 2000))
    session$setInputs(spec_click = list(x = 13, y = 2000))
    expect_equal(rv$sel, ids[1:2])
    session$setInputs(spec_click = list(x = 6, y = 2000))
    expect_equal(rv$sel, ids[2])
    # plain click replaces
    session$setInputs(mods = list(shift = FALSE, ctrl = FALSE, t = 2))
    session$setInputs(spec_click = list(x = 21, y = 2000))
    expect_equal(rv$sel, ids[3])
    # rubber band in select mode
    session$setInputs(brush = list(xmin = 4, xmax = 15, ymin = 500, ymax = 3500))
    expect_equal(rv$sel, ids[1:2])
    session$setInputs(mods = list(shift = TRUE, ctrl = FALSE, t = 3))
    session$setInputs(brush = list(xmin = 19, xmax = 23, ymin = 500, ymax = 3500))
    expect_equal(sort(rv$sel), sort(ids))
    # table: toggle with the checkbox, ctrl-click on a row
    session$setInputs(toggle_box = list(id = ids[1], t = 1))
    expect_equal(sort(rv$sel), sort(ids[2:3]))
    session$setInputs(pick_box = list(id = ids[1], ctrl = TRUE, shift = FALSE, t = 2))
    expect_equal(sort(rv$sel), sort(ids))
    session$setInputs(pick_box = list(id = ids[2], ctrl = FALSE, shift = FALSE, t = 3))
    expect_equal(rv$sel, ids[2])
    expect_match(output$box_table$html, "checked", fixed = TRUE)
    # keyboard: select all in view, escape, delete
    session$setInputs(key = list(key = "a", ctrl = TRUE, shift = FALSE, alt = FALSE, t = 1))
    expect_equal(sort(rv$sel), sort(ids))
    session$setInputs(key = list(key = "Escape", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 2))
    expect_length(rv$sel, 0L)
    session$setInputs(key = list(key = "n", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 3))
    expect_equal(rv$sel, ids[1])
    session$setInputs(key = list(key = "n", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 4))
    expect_equal(rv$sel, ids[2])
    session$setInputs(key = list(key = "b", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 5))
    expect_equal(rv$sel, ids[1])
  })
})

test_that("bulk edits and bulk delete act on all selected boxes", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 30)
  ann <- pam_label_table(data.frame(file = "rec1.wav", start_s = c(5, 12, 20), end_s = c(7, 14, 22),
                                    low_hz = 1000, high_hz = 3000, common_name = c("Wren", "Robin", "Wren"),
                                    notes = c("a", "b", "c")))
  out <- file.path(d, "p")
  shiny::testServer(pam_label_app(files = rec, annotations = ann, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 30, mode = "select")
    ids <- rv$ann$id
    session$setInputs(pick_box = list(id = ids[1], ctrl = FALSE, shift = FALSE, t = 1))
    session$setInputs(pick_box = list(id = ids[3], ctrl = TRUE, shift = FALSE, t = 2))
    expect_equal(rv$sel, ids[c(1, 3)])
    expect_match(output$editor_hint$html, "2 boxes selected", fixed = TRUE)
    # empty fields leave things as they are; filled ones are applied to both
    session$setInputs(ed_species = "Great Tit", ed_sci = "Parus major", ed_sound = "call", ed_sex = "",
                      ed_stage = "", ed_conf = 0.6, ed_notes = "", ed_start = 1, ed_end = 2)
    session$setInputs(save_box = 1)
    expect_equal(rv$ann$common_name, c("Great Tit", "Robin", "Great Tit"))
    expect_equal(rv$ann$scientific_name, c("Parus major", NA, "Parus major"))
    expect_equal(rv$ann$sound_type, c("call", NA, "call"))
    expect_equal(rv$ann$confidence, c(0.6, NA, 0.6))
    expect_equal(rv$ann$notes, c("a", "b", "c"))           # notes untouched
    expect_equal(rv$ann$start_s, c(5, 12, 20))             # times untouched
    # one undo undoes the whole bulk edit
    session$setInputs(undo = 1)
    expect_equal(rv$ann$common_name, c("Wren", "Robin", "Wren"))
    # bulk delete
    session$setInputs(redo = 1)
    session$setInputs(delete_box = 1)
    expect_equal(nrow(rv$ann), 1L)
    expect_equal(rv$ann$common_name, "Robin")
    expect_length(rv$sel, 0L)
    session$setInputs(key = list(key = "z", ctrl = TRUE, shift = FALSE, alt = FALSE, t = 1))
    expect_equal(nrow(rv$ann), 3L)
    # Delete key
    session$setInputs(pick_box = list(id = ids[2], ctrl = FALSE, shift = FALSE, t = 3))
    session$setInputs(key = list(key = "Delete", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 4))
    expect_equal(nrow(rv$ann), 2L)
  })
})

test_that("scientific names fill in from the common name and survive export", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 30)
  ann <- pam_label_table(data.frame(file = "rec1.wav", start_s = 5, end_s = 7, low_hz = 1000, high_hz = 3000,
                                    common_name = "Wren", scientific_name = "Troglodytes troglodytes"))
  out <- file.path(d, "p")
  shiny::testServer(pam_label_app(files = rec, annotations = ann, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 30, mode = "draw", nfft = 512, max_hz = 6000)
    # a new box with the same common name gets the known scientific name
    session$setInputs(ed_species = "wren", ed_sci = "")
    session$setInputs(brush = list(xmin = 10, xmax = 12, ymin = 1000, ymax = 3000))
    expect_equal(rv$ann$scientific_name, rep("Troglodytes troglodytes", 2L))
    # the table shows the column
    expect_match(output$box_table$html, "Troglodytes troglodytes", fixed = TRUE)
    session$setInputs(export_format = "csv", do_export = 1)
    exp <- data.table::fread(file.path(out, "exports", "annotations_export.csv"))
    expect_equal(exp$scientific_name, rep("Troglodytes troglodytes", 2L))
    session$setInputs(export_format = "raven_all", do_export = 2)
    back <- pam_label_read(file.path(out, "exports", "annotations_selections.txt"))
    expect_equal(back$scientific_name, rep("Troglodytes troglodytes", 2L))
  })
})

test_that("zoom and scroll in time and frequency", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 100)
  out <- file.path(d, "p")
  shiny::testServer(pam_label_app(files = rec, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 30, mode = "draw", nfft = 512, max_hz = 6000)
    expect_equal(win_bounds(), c(0, 30))
    # buttons: zoom in halves the span, keeping the middle
    session$setInputs(t_zoom_in = 1)
    expect_equal(rv$span, 15)
    expect_equal(win_bounds(), c(7.5, 22.5))
    session$setInputs(t_zoom_out = 1)
    expect_equal(win_bounds(), c(0, 30))
    session$setInputs(t_zoom_out = 2)
    expect_equal(rv$span, 60)
    # limits: not below 0.5 s, not above 300 s or the recording
    for (k in 1:12) session$setInputs(t_zoom_in = 10 + k)
    expect_equal(rv$span, 0.5)
    for (k in 1:12) session$setInputs(t_zoom_out = 30 + k)
    expect_equal(win_bounds(), c(0, 100))
    # the span box and the wheel
    session$setInputs(window_s = 20)
    expect_equal(rv$span, 20)
    session$setInputs(spec_wheel = list(kind = "zoom_t", dy = -100, anchor_t = 10, anchor_f = 2000, t = 1))
    expect_equal(rv$span, 16)
    expect_gte(rv$span, 0)
    expect_gt(10, rv$t0)
    expect_lt(10, rv$t0 + rv$span)
    session$setInputs(spec_wheel = list(kind = "pan_t", dy = 100, t = 2))
    t_after <- rv$t0
    session$setInputs(spec_wheel = list(kind = "pan_t", dy = -100, t = 3))
    expect_lt(rv$t0, t_after)
    # scroll bar: the middle of the room
    session$setInputs(t_scroll = list(frac = 1, t = 1))
    expect_equal(win_bounds()[2], 100)
    session$setInputs(t_scroll = list(frac = 0, t = 2))
    expect_equal(win_bounds()[1], 0)
    # paging by one view width
    session$setInputs(next_win = 1)
    expect_equal(win_bounds()[1], rv$span)
    session$setInputs(prev_win = 1)
    expect_equal(win_bounds()[1], 0)
    # overview click centres the view
    session$setInputs(overview_click = list(x = 50, y = 0.5))
    expect_equal(mean(win_bounds()), 50)
    # reset
    session$setInputs(t_reset = 1)
    expect_equal(win_bounds(), c(0, 30))
    # frequency: zoom in, scroll, zoom out, reset
    expect_equal(freq_view()[1], 0)
    top <- freq_view()[2]
    session$setInputs(f_zoom_in = 1)
    fv <- freq_view()
    expect_equal(fv[2] - fv[1], top / 2, tolerance = 1e-6)
    session$setInputs(f_scroll = list(frac = 1, t = 1))
    expect_equal(freq_view()[2], top)
    session$setInputs(f_scroll = list(frac = 0, t = 2))
    expect_equal(freq_view()[1], 0)
    session$setInputs(spec_wheel = list(kind = "zoom_f", dy = -100, anchor_f = 1000, t = 4))
    expect_lt(diff(freq_view()), top / 2)
    session$setInputs(spec_wheel = list(kind = "pan_f", dy = 100, t = 5))
    expect_gte(freq_view()[1], 0)
    for (k in 1:5) session$setInputs(f_zoom_out = 10 + k)
    expect_equal(freq_view(), c(0, top))
    session$setInputs(f_zoom_in = 5)
    session$setInputs(f_reset = 1)
    expect_equal(freq_view(), c(0, top))
    # the plot renders zoomed in both ways
    session$setInputs(t_zoom_in = 100, f_zoom_in = 6)
    expect_type(spec(), "list")
    expect_true(!is.null(output$spec))
  })
})

test_that("zoom mode sets the view from a brush, keys pan and zoom", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 100)
  out <- file.path(d, "p")
  key <- function(k, shift = FALSE) list(key = k, ctrl = FALSE, shift = shift, alt = FALSE, t = 1)
  shiny::testServer(pam_label_app(files = rec, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 30, mode = "zoom", nfft = 512, max_hz = 6000)
    session$setInputs(brush = list(xmin = 40, xmax = 46, ymin = 1000, ymax = 3000))
    expect_equal(win_bounds(), c(40, 46))
    expect_equal(freq_view(), c(1000, 3000))
    expect_equal(nrow(rv$ann), 0L)               # zoom mode draws nothing
    session$setInputs(key = key("ArrowRight"))
    expect_equal(win_bounds()[1], 40.6)
    session$setInputs(key = key("ArrowLeft", TRUE))
    expect_equal(win_bounds()[1], 34.6)
    session$setInputs(key = key("+"))
    expect_equal(rv$span, 4.8, tolerance = 1e-6)
    session$setInputs(key = key("-"))
    expect_equal(rv$span, 6, tolerance = 1e-6)
    session$setInputs(f_reset = 1)
    expect_equal(freq_view()[1], 0)
  })
})

test_that("keyboard shortcuts play and save", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 30)
  ann <- pam_label_table(data.frame(file = "rec1.wav", start_s = 5, end_s = 7, low_hz = 1000, high_hz = 3000,
                                    common_name = "Wren"))
  key <- function(k) list(key = k, ctrl = FALSE, shift = FALSE, alt = FALSE, t = 1)
  shiny::testServer(pam_label_app(files = rec, annotations = ann, out_dir = file.path(d, "p")), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = file.path(d, "p"), window_s = 10, mode = "draw")
    session$setInputs(key = key(" "))
    expect_true(file.exists(file.path(session_dir, rv$audio$file)))
    expect_equal(length(tuneR::readWave(file.path(session_dir, rv$audio$file))@left), 10 * 16000)
    session$setInputs(key = key("n"))
    expect_equal(rv$sel, rv$ann$id)
    session$setInputs(key = key("p"))
    expect_equal(length(tuneR::readWave(file.path(session_dir, rv$audio$file))@left), round(2.2 * 16000), tolerance = 4)
    session$setInputs(ed_species = "Robin", ed_start = 5, ed_end = 7, ed_low = 1000, ed_high = 3000)
    session$setInputs(key = key("Enter"))
    expect_equal(rv$ann$common_name, "Robin")
    session$setInputs(key = key("x"))             # unknown keys do nothing
    expect_equal(nrow(rv$ann), 1L)
  })
})

test_that("paging, done toggle, playback and table clicks", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 25)
  out <- file.path(d, "proj")
  shiny::testServer(pam_label_app(files = rec, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 10, mode = "draw", nfft = 512, max_hz = 6000)
    expect_equal(win_bounds(), c(0, 10))
    session$setInputs(next_win = 1)
    expect_equal(win_bounds(), c(10, 20))
    session$setInputs(next_win = 2)
    session$setInputs(next_win = 3)
    expect_equal(win_bounds(), c(15, 25))
    session$setInputs(prev_win = 1)
    expect_equal(win_bounds(), c(5, 15))
    session$setInputs(overview_click = list(x = 24, y = 0.5))
    expect_equal(win_bounds(), c(15, 25))
    session$setInputs(toggle_done = 1)
    expect_true(rv$recs$done)
    expect_equal(pam_lab_read_session(out)$recordings$done, TRUE)
    # a box in the last stretch is reached from the table
    session$setInputs(brush = list(xmin = 21, xmax = 22, ymin = 1000, ymax = 3000))
    id <- rv$ann$id
    rv$t0 <- 0
    session$setInputs(pick_box = list(id = id, ctrl = FALSE, shift = FALSE, t = 1))
    expect_equal(rv$sel, id)
    expect_gte(21, win_bounds()[1])
    expect_lte(22, win_bounds()[2])
    session$setInputs(play_window = 1)
    expect_true(file.exists(file.path(session_dir, rv$audio$file)))
    w <- tuneR::readWave(file.path(session_dir, rv$audio$file))
    expect_equal(length(w@left), 10 * 16000)
    session$setInputs(play_box = 1)
    expect_equal(length(tuneR::readWave(file.path(session_dir, rv$audio$file))@left), round(1.2 * 16000), tolerance = 4)
    expect_match(rv$audio$src, "^pamlab[a-z0-9]+/play_[0-9]+\\.wav$")
  })
})

test_that("closing and reopening with the same folder resumes the work", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 12)
  out <- file.path(d, "proj")
  shiny::testServer(pam_label_app(files = rec, out_dir = out), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = out, window_s = 8, mode = "draw")
    session$setInputs(ed_species = "Wren")
    session$setInputs(brush = list(xmin = 1, xmax = 2, ymin = 1000, ymax = 3000))
    session$setInputs(toggle_done = 1)
  })
  shiny::testServer(pam_label_app(out_dir = out), {
    expect_equal(nrow(rv$recs), 1L)
    expect_equal(rv$recs$name, "rec1.wav")
    expect_true(rv$recs$done)
    expect_false(rv$recs$missing)
    expect_equal(nrow(rv$ann), 1L)
    expect_equal(rv$ann$common_name, "Wren")
    expect_equal(rv$cur, 1L)
  })
  # a recording that moved is flagged, not lost
  file.rename(rec, file.path(d, "moved.wav"))
  shiny::testServer(pam_label_app(out_dir = out), {
    expect_true(rv$recs$missing)
    expect_equal(nrow(rv$ann), 1L)
  })
})

test_that("annotations can be imported at the start and from the import box", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "site1_rec1.wav"), 30)
  fx <- testthat::test_path("fixtures", "label", "site1_rec1_selections.txt")
  out <- file.path(d, "proj")
  shiny::testServer(pam_label_app(files = rec, annotations = fx, out_dir = out), {
    expect_equal(nrow(rv$ann), 3L)
    expect_equal(unique(rv$ann$file), "site1_rec1.wav")
    session$setInputs(out_dir = out)
    # a second import: the same file through the import box, merge keeps 3
    session$setInputs(import_file = data.frame(name = "site1_rec1_selections.txt", datapath = fx,
                                               size = file.size(fx), type = "text/plain"))
    expect_equal(rv$imp$rows, 3L)
    expect_equal(rv$imp$unmatched, character())
    session$setInputs(import_mode = "merge", import_apply = 1)
    expect_equal(nrow(rv$ann), 3L)
    # an Audacity track for a recording that is not loaded is kept and reported
    aud <- file.path(d, "other_labels.txt")
    writeLines("1.0\t2.0\tWren", aud)
    session$setInputs(import_file = data.frame(name = "other_labels.txt", datapath = aud,
                                               size = file.size(aud), type = "text/plain"))
    expect_equal(rv$imp$unmatched, "other")
    session$setInputs(import_mode = "merge", import_apply = 2)
    expect_equal(nrow(rv$ann), 4L)
  })
})

test_that("export writes the chosen format into the project folder", {
  quiet_ui()
  d <- withr::local_tempdir()
  tone_wav(file.path(d, "a.wav"), 10)
  tone_wav(file.path(d, "b.wav"), 10)
  out <- file.path(d, "proj")
  ann <- pam_label_table(data.frame(file = c("a.wav", "b.wav"), start_s = 1, end_s = 2,
                                    low_hz = 1000, high_hz = 3000, common_name = "Wren"))
  shiny::testServer(pam_label_app(files = file.path(d, c("a.wav", "b.wav")), annotations = ann, out_dir = out), {
    session$setInputs(out_dir = out)
    session$setInputs(export_format = "raven_file", do_export = 1)
    expect_setequal(list.files(file.path(out, "exports")), c("a.selections.txt", "b.selections.txt"))
    session$setInputs(export_format = "csv", do_export = 2)
    expect_true(file.exists(file.path(out, "exports", "annotations_export.csv")))
    session$setInputs(export_format = "audacity", do_export = 3)
    expect_setequal(list.files(file.path(out, "exports", "audacity")), c("a.labels.txt", "b.labels.txt"))
    session$setInputs(export_format = "raven_all", do_export = 4)
    expect_equal(nrow(pam_label_read(file.path(out, "exports", "annotations_selections.txt"))), 2L)
  })
})

test_that("the clips dialog previews and cuts clips into label folders", {
  quiet_ui()
  d <- withr::local_tempdir()
  tone_wav(file.path(d, "a.wav"), 30)
  tone_wav(file.path(d, "b.wav"), 30)
  out <- file.path(d, "proj")
  ann <- pam_label_table(data.frame(file = c("a.wav", "a.wav", "b.wav"), start_s = c(4, 14, 8),
                                    end_s = c(5, 15, 9), low_hz = 1000, high_hz = 3000,
                                    common_name = c("Wren", "Robin", "Wren")))
  shiny::testServer(pam_label_app(files = file.path(d, c("a.wav", "b.wav")), annotations = ann, out_dir = out), {
    clips_out <- file.path(d, "training")
    session$setInputs(out_dir = out, cl_mode = "annotation", cl_len = 3, cl_naming = "label",
                      cl_noise = TRUE, cl_test = 0, cl_out = clips_out)
    session$setInputs(toggle_done = 1)   # a.wav is fully annotated
    session$setInputs(cl_preview = 1)
    expect_equal(nrow(rv$clips_prev$clips), 4L)  # 3 events + 1 noise window from a.wav
    expect_false(dir.exists(clips_out))
    expect_setequal(rv$clips_prev$summary$class, c("Wren", "Robin", "noise"))
    session$setInputs(cl_run = 1)
    expect_setequal(list.files(clips_out, include.dirs = TRUE, no.. = TRUE),
                    c("Wren", "Robin", "noise", "clips_manifest.csv"))
    expect_equal(length(list.files(file.path(clips_out, "Wren"))), 2L)
    expect_true(is.list(rv$clips_res$train_check))
    expect_match(output$clips_report$html, "Wren", fixed = TRUE)
  })
})

test_that("uploads are copied into the project folder and listed", {
  quiet_ui()
  d <- withr::local_tempdir()
  src <- tone_wav(file.path(d, "dropped.wav"), 5)
  out <- file.path(d, "proj")
  shiny::testServer(pam_label_app(out_dir = out), {
    session$setInputs(out_dir = out)
    session$setInputs(upload = data.frame(name = "dropped.wav", datapath = src, size = file.size(src),
                                          type = "audio/wav"))
    expect_equal(rv$recs$name, "dropped.wav")
    expect_true(file.exists(file.path(out, "_uploads", "dropped.wav")))
    expect_match(output$rec_list$html, "dropped.wav", fixed = TRUE)
    # not audio: refused
    txt <- file.path(d, "notes.txt")
    writeLines("x", txt)
    session$setInputs(upload = data.frame(name = "notes.txt", datapath = txt, size = 1, type = "text/plain"))
    expect_equal(nrow(rv$recs), 1L)
  })
})

test_that("rows without a species show blank fields and an empty table cell", {
  quiet_ui()
  d <- withr::local_tempdir()
  tone_wav(file.path(d, "a.wav"), 10)
  ann <- pam_label_table(data.frame(file = "a.wav", start_s = 1, end_s = 2, low_hz = 1000, high_hz = 3000))
  shiny::testServer(pam_label_app(files = file.path(d, "a.wav"), annotations = ann, out_dir = file.path(d, "p")), {
    session$setInputs(window_s = 30)
    session$setInputs(out_dir = file.path(d, "p"), window_s = 10)
    session$setInputs(pick_box = list(id = rv$ann$id, ctrl = FALSE, shift = FALSE, t = 1))
    expect_equal(rv$sel, rv$ann$id)
    expect_false(grepl(">NA<", output$box_table$html, fixed = TRUE))
  })
})

test_that("tick steps adapt to the range", {
  ts <- pam_lab_time_steps()
  expect_equal(pam_lab_nice_step(30, ts, 9), 5)
  expect_equal(pam_lab_nice_step(3, ts, 9), 0.5)
  expect_equal(pam_lab_nice_step(0.6, ts, 9), 0.05)
  expect_equal(pam_lab_nice_step(300, ts, 9), 30)
  expect_equal(pam_lab_nice_step(3600, ts, 9), 300)
  fs <- pam_lab_freq_steps()
  expect_equal(pam_lab_nice_step(12000, fs, 7), 2000)
  expect_equal(pam_lab_nice_step(2000, fs, 7), 250)
  expect_equal(pam_lab_nice_step(8000, fs, 7), 1000)
  expect_equal(pam_lab_nice_step(NA, fs), fs[1])
})

test_that("ticks fall on round numbers and minor ticks sit between", {
  tk <- pam_lab_ticks(0, 30, 5, 5L)
  expect_equal(tk$major, seq(0, 30, 5))
  expect_equal(length(tk$minor), 6 * 4 - 0)     # 4 minors between each of 6 gaps, none on the majors
  expect_false(any(tk$minor %in% tk$major))
  tk <- pam_lab_ticks(1000, 3000, 250, 5L)
  expect_equal(tk$major[1], 1000)
  expect_equal(tail(tk$major, 1), 3000)
  tk <- pam_lab_ticks(100.2, 103, 0.5, 5L)
  expect_equal(tk$major[1], 100.5)
  expect_equal(length(pam_lab_ticks(0, 1, 5, 1L)$major), 1L)
  expect_length(pam_lab_ticks(0.1, 0.2, 5, 1L)$major, 0L)
  expect_equal(pam_lab_minor_per(5, pam_lab_time_steps()), 5L)
  expect_equal(pam_lab_minor_per(60, pam_lab_time_steps()), 4L)
  expect_equal(pam_lab_minor_per(500, pam_lab_freq_steps()), 5L)
  expect_equal(pam_lab_minor_per(2000, pam_lab_freq_steps()), 4L)
})

test_that("frequency labels are in kHz with decimals only when needed", {
  expect_equal(pam_lab_fmt_khz(c(0, 2000, 4000), 2000), c("0", "2", "4"))
  expect_equal(pam_lab_fmt_khz(c(500, 1000, 1500), 500), c("0.5", "1.0", "1.5"))
  expect_equal(pam_lab_fmt_khz(c(1000, 1250, 1500), 250), c("1.00", "1.25", "1.50"))
  expect_equal(pam_lab_fmt_khz(c(1000, 1100), 100), c("1.0", "1.1"))
})

test_that("time labels are seconds, then m:ss, then h:mm:ss", {
  expect_equal(pam_lab_time_mode(0, 30), "s")
  expect_equal(pam_lab_time_mode(59, 89), "s")
  expect_equal(pam_lab_time_mode(60, 90), "ms")
  expect_equal(pam_lab_time_mode(3000, 3600), "hms")
  expect_equal(pam_lab_fmt_time(c(0, 5, 10), 5, "s"), c("0", "5", "10"))
  expect_equal(pam_lab_fmt_time(c(0, 0.5, 1), 0.5, "s"), c("0.0", "0.5", "1.0"))
  expect_equal(pam_lab_fmt_time(c(60, 90, 125), 5, "ms"), c("1:00", "1:30", "2:05"))
  expect_equal(pam_lab_fmt_time(c(100, 100.5), 0.5, "ms"), c("1:40.0", "1:40.5"))
  expect_equal(pam_lab_fmt_time(c(3600, 3665, 7325), 5, "hms"), c("1:00:00", "1:01:05", "2:02:05"))
  expect_equal(pam_lab_fmt_time(0.25, 0.05, "s"), "0.25")
})

test_that("box tags are nudged apart and show the chosen text", {
  expect_equal(pam_lab_tag_levels(c(0, 10, 20), c(5, 5, 5)), c(0L, 0L, 0L))
  expect_equal(pam_lab_tag_levels(c(0, 2, 4), c(5, 5, 5)), c(0L, 1L, 2L))
  expect_equal(pam_lab_tag_levels(c(4, 0, 2), c(5, 5, 5)), c(2L, 0L, 1L))
  expect_equal(pam_lab_tag_levels(c(0, 1, 2, 3, 4, 5), rep(10, 6), max_levels = 3L)[1:3], 0:2)
  expect_equal(pam_lab_tag_levels(c(0, 6), c(5, 5)), c(0L, 0L))     # a tag may start where another ends
  expect_equal(pam_lab_tag_levels(numeric(), numeric()), integer())
  b <- pam_label_table(data.frame(file = "a.wav", start_s = 1:3, end_s = 2:4,
                                  common_name = c("Wren", NA, NA),
                                  scientific_name = c(NA, "Parus major", NA)))
  expect_equal(pam_lab_tag_text(b, 1:3, "species"), c("Wren", "Parus major", ""))
  expect_equal(pam_lab_tag_text(b, 1:3, "number"), c("1", "2", "3"))
  expect_equal(pam_lab_tag_text(b, 1:3, "both"), c("1: Wren", "2: Parus major", "3"))
  long <- pam_label_table(data.frame(file = "a.wav", start_s = 1, end_s = 2, common_name = strrep("x", 50)))
  expect_equal(nchar(pam_lab_tag_text(long, 1, "species")), 31L)
})

test_that("a species always gets the same colour-blind-safe colour", {
  cl <- pam_lab_species_colour(c("Wren", "wren ", "Robin", NA, "Wren"))
  expect_equal(cl[1], cl[2])
  expect_equal(cl[1], cl[5])
  expect_true(all(grepl("^#[0-9A-F]{6}$", cl)))
  expect_equal(pam_lab_species_colour("Great Tit"), pam_lab_species_colour(c("a", "Great Tit"))[2])
  expect_false(any(pam_lab_species_colour(c("a", "b", "c", "d", "e", "f", "g", "h")) %in% c("#FFFFFF", "#000000")))
})

test_that("the spectrogram plot draws axes, tags and a grid, in every label mode", {
  d <- withr::local_tempdir()
  p <- tone_wav(file.path(d, "t.wav"), 130)
  sp <- pam_lab_spectrogram(p, 100, 103, nfft = 512, max_hz = 6000)
  ann <- pam_label_table(data.frame(file = "t.wav", start_s = c(100.5, 101, 120), end_s = c(101.5, 102.5, 125),
                                    low_hz = c(1000, 1200, 2000), high_hz = c(3000, 5500, 3000),
                                    common_name = c("Wren", "Robin", "Wren")))
  for (mode in c("species", "number", "both")) {
    gp <- pam_lab_spec_plot(sp, ann, ann$id[1], label_text = mode, show_grid = TRUE, f_lim = c(500, 4000))
    expect_s3_class(gp, "ggplot")
    tf <- tempfile(fileext = ".png")
    ggplot2::ggsave(tf, gp, width = 6, height = 3, dpi = 60)
    expect_true(file.size(tf) > 1000)
  }
  gp <- pam_lab_spec_plot(sp, ann, character(), show_labels = FALSE, dark = TRUE)
  expect_s3_class(gp, "ggplot")
  expect_equal(gp$labels$x, "Time (m:ss)")
  expect_equal(gp$labels$y, "Frequency (kHz)")
  gp <- pam_lab_spec_plot(sp, ann, character(), titles = list(freq = "Frecuencia (kHz)"))
  expect_equal(gp$labels$y, "Frecuencia (kHz)")
  sp0 <- pam_lab_spectrogram(p, 0, 5, nfft = 512, max_hz = 6000)
  expect_equal(pam_lab_spec_plot(sp0, ann, character())$labels$x, "Time (s)")
  # the overview strip shows labels too
  expect_s3_class(pam_lab_overview_plot(ann, 130, c(100, 103)), "ggplot")
})

test_that("the span box echoing a value the app set does not undo a zoom", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 200, sr = 8000)
  out <- file.path(d, "p")
  shiny::testServer(pam_label_app(files = rec, out_dir = out), {
    session$setInputs(out_dir = out, window_s = 30, nfft = 512, max_hz = 3000)
    session$setInputs(t_zoom_out = 1)
    session$setInputs(t_zoom_out = 2)
    expect_equal(rv$span, 120)
    session$setInputs(window_s = 60)     # the browser echoes the first value late
    expect_equal(rv$span, 120)
    session$setInputs(window_s = 120)
    expect_equal(rv$span, 120)
    session$setInputs(window_s = 45)     # a value typed by the user is honoured
    expect_equal(rv$span, 45)
  })
})

test_that("the target view leaves a visible box alone and otherwise centres it", {
  tv <- function(s, e, lo = NA, hi = NA, tview = c(0, 30), fview = c(0, 8000), d = 600, top = 8000) {
    pam_lab_target_view(s, e, lo, hi, tview, fview, d, top)
  }
  r <- tv(10, 12, 1000, 2000)
  expect_false(r$moved)
  expect_equal(r$t, c(0, 30))
  expect_equal(r$f, c(0, 8000))
  expect_false(tv(0, 30)$moved)                       # exactly the view
  # to the right and to the left: centred, same width
  r <- tv(100, 104)
  expect_true(r$moved)
  expect_equal(r$t, c(87, 117))
  r <- tv(200, 204, tview = c(300, 330))
  expect_equal(r$t, c(187, 217))
  # near the start and the end of the recording: clamped
  expect_equal(tv(1, 2, tview = c(100, 130))$t, c(0, 30))
  expect_equal(tv(598, 599, tview = c(0, 30))$t, c(570, 600))
  # a box wider than the view widens it, with a margin, within the cap
  r <- tv(100, 160)
  expect_equal(diff(r$t), 60 + 2 * 6)
  expect_equal(mean(r$t), 130)
  expect_equal(diff(tv(0, 500, d = 3600)$t), 300)
  expect_equal(tv(0, 500, d = 100)$t, c(0, 100))
  # frequency outside the view: moved to centre it; wider than the view: widened; no frequency: untouched
  r <- tv(10, 12, 5000, 6000, fview = c(0, 2000))
  expect_true(r$moved)
  expect_equal(r$t, c(0, 30))
  expect_equal(r$f, c(4500, 6500))
  r <- tv(10, 12, 7500, 7900, fview = c(0, 2000))
  expect_equal(r$f, c(6000, 8000))
  r <- tv(10, 12, 500, 6500, fview = c(1000, 3000))
  expect_equal(diff(r$f), 6000 + 1200)
  expect_false(tv(10, 12, NA, NA, fview = c(1000, 3000))$moved)
})

test_that("selecting a box from the table, with N/B, or after undo jumps to it", {
  quiet_ui()
  d <- withr::local_tempdir()
  a <- tone_wav(file.path(d, "a.wav"), 300)
  b <- tone_wav(file.path(d, "b.wav"), 120)
  ann <- pam_label_table(data.frame(
    file = c("a.wav", "a.wav", "a.wav", "b.wav"), start_s = c(5, 150, 280, 40), end_s = c(7, 154, 284, 45),
    low_hz = c(1000, 2000, 1000, 3000), high_hz = c(2000, 3000, 2000, 4000), common_name = "Wren"))
  out <- file.path(d, "p")
  shiny::testServer(pam_label_app(files = c(a, b), annotations = ann, out_dir = out), {
    session$setInputs(out_dir = out, window_s = 30, mode = "select", nfft = 512, max_hz = 6000)
    ids <- rv$ann$id
    expect_equal(win_bounds(), c(0, 30))
    # a box already in view: no movement
    session$setInputs(pick_box = list(id = ids[1], ctrl = FALSE, shift = FALSE, t = 1))
    expect_equal(win_bounds(), c(0, 30))
    # a box further on: centred, zoom kept
    session$setInputs(pick_box = list(id = ids[2], ctrl = FALSE, shift = FALSE, t = 2))
    expect_equal(win_bounds(), c(137, 167))
    expect_equal(rv$span, 30)
    # near the end of the file: clamped
    session$setInputs(pick_box = list(id = ids[3], ctrl = FALSE, shift = FALSE, t = 3))
    expect_equal(win_bounds(), c(267, 297))     # centred on 282; the file ends at 300
    # a box of another recording: the recording changes too
    session$setInputs(pick_box = list(id = ids[4], ctrl = FALSE, shift = FALSE, t = 4))
    expect_equal(current_name(), "b.wav")
    expect_equal(win_bounds(), c(27.5, 57.5))
    # N and B step through the boxes of the recording and follow them
    session$setInputs(key = list(key = "b", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 1))
    expect_equal(rv$sel, ids[4])
    session$setInputs(pick_box = list(id = ids[1], ctrl = FALSE, shift = FALSE, t = 5))   # back to a.wav
    expect_equal(current_name(), "a.wav")
    session$setInputs(key = list(key = "n", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 2))
    expect_equal(rv$sel, ids[2])
    expect_equal(win_bounds(), c(137, 167))
    # moving the view away and editing the box times brings the view back to it
    rv$t0 <- 0
    session$setInputs(ed_start = 152, ed_end = 156, ed_low = 2000, ed_high = 3000, ed_species = "Wren",
                      ed_sci = "")
    session$setInputs(save_box = 1)
    expect_equal(win_bounds(), c(139, 169))
    # a move by dragging a box that is in view does not shift the view
    session$setInputs(box_drag = list(kind = "move", id = ids[2], start = 153, end = 157, low = 2000,
                                      high = 3000, t = 1))
    expect_equal(win_bounds(), c(139, 169))
    # undo of an edit moves the view to the restored box
    rv$t0 <- 0
    session$setInputs(undo = 1)
    expect_equal(win_bounds(), c(139, 169))   # the restored box (152 to 156) is centred
    # a box above the frequency view adjusts the frequency view
    session$setInputs(f_zoom_in = 1)
    rv$f0 <- 0
    rv$f1 <- 1500
    session$setInputs(pick_box = list(id = ids[3], ctrl = FALSE, shift = FALSE, t = 6))
    expect_gte(rv$f1, 2000)
    expect_lte(rv$f0, 1000)
  })
})

test_that("play box writes the box and gives a new address for every play", {
  quiet_ui()
  d <- withr::local_tempdir()
  rec <- tone_wav(file.path(d, "rec1.wav"), 60)
  ann <- pam_label_table(data.frame(file = "rec1.wav", start_s = c(10, 30), end_s = c(12, 33),
                                    low_hz = 1000, high_hz = 3000, common_name = "Wren"))
  out <- file.path(d, "p")
  shiny::testServer(pam_label_app(files = rec, annotations = ann, out_dir = out), {
    session$setInputs(out_dir = out, window_s = 30, mode = "select", nfft = 512, max_hz = 6000)
    # nothing selected: nothing to play
    session$setInputs(play_box = 1)
    expect_null(rv$audio)
    ids <- rv$ann$id
    session$setInputs(pick_box = list(id = ids[1], ctrl = FALSE, shift = FALSE, t = 1))
    session$setInputs(play_box = 2)
    first <- rv$audio
    f1 <- file.path(session_dir, first$file)
    expect_true(file.exists(f1))
    w <- tuneR::readWave(f1)
    expect_equal(w@samp.rate, 16000)
    expect_equal(w@bit, 16)
    expect_equal(length(w@left) / w@samp.rate, 2.2, tolerance = 0.001)   # box plus 0.1 s each side
    expect_equal(first$start, 9.9)
    expect_equal(first$end, 12.1)
    # a second box: a new file and a new address, the old file is removed
    session$setInputs(pick_box = list(id = ids[2], ctrl = FALSE, shift = FALSE, t = 2))
    session$setInputs(key = list(key = "p", ctrl = FALSE, shift = FALSE, alt = FALSE, t = 1))
    second <- rv$audio
    expect_false(identical(first$src, second$src))
    expect_equal(length(tuneR::readWave(file.path(session_dir, second$file))@left) / 16000, 3.2, tolerance = 0.001)
    expect_false(file.exists(f1))
    # the same box again still gets its own address
    session$setInputs(play_box = 3)
    expect_false(identical(second$src, rv$audio$src))
    # the page has a single audio element, not a second one with the same id as an output

  })
})

test_that("the training app expression names the folder", {
  e <- pam_lab_train_expr("E:/clips")
  expect_match(e, "pamline::pam_train_app(data_dir = \"E:/clips\")", fixed = TRUE)
  expect_match(e, "launch.browser = TRUE", fixed = TRUE)
  expect_silent(parse(text = e))
  expect_silent(parse(text = pam_lab_train_expr("C:/odd \"name\"/clips")))
})

test_that("the project folder may come from the project root of a config", {
  quiet_ui()
  cfg <- list(paths = list(project_root = file.path(tempdir(), "proj_root")))
  shiny::testServer(pam_label_app(cfg = cfg), {
    expect_equal(out_path(), file.path(tempdir(), "proj_root", "label_project"))
  })
  shiny::testServer(pam_label_app(), {
    expect_null(out_path())
  })
})

test_that("after cutting clips the app can open the training tool on that folder", {
  quiet_ui()
  seen <- new.env()
  seen$dir <- NULL
  seen$ok <- TRUE
  local_mocked_bindings(pam_lab_launch_training = function(data_dir) {
    seen$dir <- data_dir
    if (!seen$ok) stop("no Rscript")
    TRUE
  })
  d <- withr::local_tempdir()
  tone_wav(file.path(d, "a.wav"), 30)
  ann <- pam_label_table(data.frame(file = "a.wav", start_s = c(4, 14), end_s = c(5, 15), low_hz = 1000,
                                    high_hz = 3000, common_name = c("Wren", "Robin")))
  out <- file.path(d, "proj")
  shiny::testServer(pam_label_app(files = file.path(d, "a.wav"), annotations = ann, out_dir = out), {
    clips_out <- file.path(d, "training")
    session$setInputs(out_dir = out, cl_mode = "annotation", cl_len = 3, cl_naming = "label",
                      cl_noise = FALSE, cl_test = 0, cl_out = clips_out)
    # nothing to train on before the clips exist
    session$setInputs(train_now = 1)
    expect_null(seen$dir)
    session$setInputs(cl_run = 1)
    expect_match(output$clips_report$html, "train_now", fixed = TRUE)
    expect_match(output$clips_report$html, "pam_train_app(data_dir", fixed = TRUE)
    session$setInputs(train_now = 2)
    expect_equal(seen$dir, clips_out)
    # a failed start is reported, not raised
    seen$ok <- FALSE
    expect_no_error(session$setInputs(train_now = 3))
  })
})
