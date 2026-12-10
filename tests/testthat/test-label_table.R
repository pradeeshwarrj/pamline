make_tbl <- function() {
  pam_label_table(data.frame(
    file = c("a.wav", "a.wav", "b.wav"),
    start_s = c(1, 5, 2), end_s = c(2, 6.5, 3),
    low_hz = c(1000, 1500, 2000), high_hz = c(4000, 5000, 6000),
    common_name = c("Great Tit", "Blackbird", "Great Tit"),
    stringsAsFactors = FALSE
  ))
}

test_that("pam_label_table builds the canonical columns and types", {
  t0 <- pam_label_table()
  expect_equal(names(t0), pam_label_columns())
  expect_equal(nrow(t0), 0L)

  t1 <- make_tbl()
  expect_s3_class(t1, "data.table")
  expect_equal(names(t1), pam_label_columns())
  expect_type(t1$start_s, "double")
  expect_type(t1$notes, "character")
  expect_true(all(is.na(t1$scientific_name)))
  expect_false(anyDuplicated(t1$id) > 0)
})

test_that("pam_label_table coerces types, keeps extras and does not alter input", {
  df <- data.frame(file = "a.wav", start_s = "1.5", end_s = "x", extra1 = 7,
                   stringsAsFactors = TRUE)
  t1 <- pam_label_table(df)
  expect_equal(t1$start_s, 1.5)
  expect_true(is.na(t1$end_s))
  expect_equal(names(t1), c(pam_label_columns(), "extra1"))
  expect_true(is.factor(df$file))
  expect_error(pam_label_table("nope"), "data frame")
})

test_that("ids are stable, kept when present and unique for identical rows", {
  a <- make_tbl()
  b <- make_tbl()
  expect_identical(a$id, b$id)
  keep <- pam_label_table(data.frame(file = "a.wav", start_s = 1, end_s = 2, id = "mine"))
  expect_equal(keep$id, "mine")
  dup <- pam_label_table(data.frame(file = c("a.wav", "a.wav"), start_s = 1, end_s = 2))
  expect_equal(length(unique(dup$id)), 2L)
  # ids do not depend on row order
  rev_ids <- pam_label_table(a[3:1, ])$id
  expect_setequal(rev_ids, a$id)
})

test_that("pam_label_check finds time and frequency problems", {
  tbl <- pam_label_table(data.frame(
    file = c("a.wav", "a.wav", "a.wav", "a.wav", NA),
    start_s = c(1, 8, -1, 2, 1), end_s = c(2, 7, 3, NA, 2),
    low_hz = c(1000, 1000, 5000, 1000, -5), high_hz = c(4000, 4000, 2000, 4000, 100)
  ))
  chk <- pam_label_check(tbl)
  expect_named(chk, c("row", "severity", "problem"))
  has <- function(r, txt) any(chk$row == r & grepl(txt, chk$problem, fixed = TRUE), na.rm = TRUE)
  expect_false(any(chk$row == 1L, na.rm = TRUE))
  expect_true(has(2L, "start is not before end"))
  expect_true(has(3L, "negative time"))
  expect_true(has(3L, "low frequency is not below high frequency"))
  expect_true(has(4L, "missing start or end time"))
  expect_true(has(5L, "missing file name"))
  expect_true(has(5L, "negative frequency"))
  expect_true(all(chk$severity == "ERROR"))
})

test_that("pam_label_check finds a clean table clean", {
  chk <- pam_label_check(make_tbl())
  expect_equal(nrow(chk), 0L)
  expect_named(chk, c("row", "severity", "problem"))
})

test_that("pam_label_check handles durations and species", {
  tbl <- make_tbl()
  chk <- pam_label_check(tbl, durations = c(a.wav = 6, b.wav = 10))
  expect_equal(chk$row, 2L)
  expect_match(chk$problem, "beyond the end")
  df <- data.frame(file = c("A", "b"), duration_s = c(100, 2))
  chk2 <- pam_label_check(tbl, durations = df)
  expect_equal(chk2$row, 3L)
  expect_error(pam_label_check(tbl, durations = c(1, 2)), "named")

  sp <- pam_label_check(tbl, species = c("great tit", "Eurasian Wren"))
  expect_equal(sp$row, 2L)
  expect_equal(sp$severity, "WARN")
})

test_that("pam_label_check matches audio and reports unmatched audio", {
  d <- file.path(tempdir(), "label_check_audio")
  dir.create(d, showWarnings = FALSE)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  file.create(file.path(d, c("A.WAV", "c.flac")))
  tbl <- pam_label_table(data.frame(file = c("a", "b.wav"), start_s = 1, end_s = 2))
  chk <- pam_label_check(tbl, audio_dir = d)
  expect_true(any(chk$row == 2L & grepl("not found", chk$problem)))
  expect_false(any(chk$row == 1L, na.rm = TRUE))
  expect_true(any(is.na(chk$row) & chk$severity == "INFO" & grepl("c.flac", chk$problem)))
  expect_error(pam_label_check(tbl, audio_dir = file.path(d, "nope")), "does not exist")
})

test_that("pam_label_merge merges by id and replaces by recording", {
  old <- make_tbl()
  new <- pam_label_table(data.frame(
    file = c("a.wav", "a.wav"), start_s = c(1, 9), end_s = c(2, 10),
    low_hz = c(1000, 3000), high_hz = c(4000, 5000),
    common_name = c("Great Tit", "Robin")
  ))
  m <- pam_label_merge(old, new)
  # the row with the same file/times/species id is not duplicated
  expect_equal(nrow(m), nrow(old) + 1L)
  expect_true("Robin" %in% m$common_name)
  r <- pam_label_merge(old, new, mode = "replace")
  expect_equal(sort(r$common_name), sort(c("Great Tit", "Robin", "Great Tit")))
  expect_equal(sum(r$file == "b.wav"), 1L)
  expect_equal(sum(r$file == "a.wav"), 2L)
  expect_equal(nrow(pam_label_merge(pam_label_table(), old)), 3L)
})

test_that("pam_label_summary counts per species and file", {
  s <- pam_label_summary(make_tbl())
  expect_named(s, c("by_species", "by_file"))
  expect_equal(s$by_species$species[1], "Great Tit")
  expect_equal(s$by_species$n[1], 2L)
  expect_equal(s$by_species$n_files[1], 2L)
  expect_equal(s$by_species$total_s[1], 2)
  expect_equal(s$by_file$n[s$by_file$file == "a.wav"], 2L)
  e <- pam_label_summary(pam_label_table())
  expect_equal(nrow(e$by_species), 0L)
})

test_that("pam_label_class_name builds folder-safe names", {
  expect_equal(pam_label_class_name("Common Chaffinch", "Fringilla coelebs"),
               "Fringilla coelebs_Common Chaffinch")
  expect_equal(pam_label_class_name("Common Chaffinch", "Fringilla coelebs", style = "scientific"),
               "Fringilla coelebs")
  expect_equal(pam_label_class_name("Great Tit", "Parus major", style = "common"), "Great Tit")
  expect_equal(pam_label_class_name("Great Tit", NA), "Great Tit")
  expect_equal(pam_label_class_name(NA, "Parus major", style = "common"), "Parus major")
  expect_true(is.na(pam_label_class_name(NA, NA)))
  expect_equal(pam_label_class_name(c("A", "B"), c("a a", "b b")),
               c("a a_A", "b b_B"))
})

test_that("pam_label_class_name is Windows-safe", {
  expect_equal(pam_label_class_name("a/b: c?|d*", NA), "ab cd")
  expect_equal(pam_label_class_name("Bird name. ", NA), "Bird name")
  expect_equal(pam_label_class_name("Bird...", NA), "Bird")
  expect_equal(pam_label_class_name("CON", NA), "CON_")
  expect_equal(pam_label_class_name("nul", NA), "nul_")
  expect_equal(pam_label_class_name("COM1", NA), "COM1_")
  expect_equal(pam_label_class_name("Aux.txt", NA), "Aux.txt_")
  expect_equal(pam_label_class_name("COM10", NA), "COM10")
  expect_equal(pam_label_class_name("snake_case name", NA), "snake case name")
  long <- pam_label_class_name(strrep("x", 300), NA)
  expect_equal(nchar(long), 100L)
  expect_equal(nchar(pam_label_class_name(strrep("y", 300), NA, max_chars = 20)), 20L)
  expect_equal(pam_label_class_name("tab\there", NA), "tab here")
  expect_true(is.na(pam_label_class_name("???", NA)))
})
