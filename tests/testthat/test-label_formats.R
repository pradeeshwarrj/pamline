fx <- function(...) testthat::test_path("fixtures", "label", ...)

write_bytes <- function(text, ext = ".txt", bom = FALSE, crlf = FALSE, name = NULL) {
  p <- if (is.null(name)) tempfile(fileext = ext) else file.path(tempdir(), name)
  if (crlf) text <- gsub("\n", "\r\n", text, fixed = TRUE)
  raw <- charToRaw(enc2utf8(text))
  if (bom) raw <- c(as.raw(c(0xEF, 0xBB, 0xBF)), raw)
  writeBin(raw, p)
  p
}

test_that("pam_label_detect_format recognises each fixture", {
  r <- pam_label_detect_format(fx("site1_rec1_selections.txt"))
  expect_equal(r$format, "raven")
  expect_match(r$reason, "Begin Time")
  expect_equal(pam_label_detect_format(fx("raven_multifile.txt"))$format, "raven")
  expect_equal(pam_label_detect_format(fx("audacity_freq.txt"))$format, "audacity")
  expect_equal(pam_label_detect_format(fx("audacity_timeonly.txt"))$format, "audacity")
  expect_equal(pam_label_detect_format(fx("example.TextGrid"))$format, "textgrid")
  expect_equal(pam_label_detect_format(fx("generic.csv"))$format, "csv_generic")
  empty <- write_bytes("")
  expect_equal(pam_label_detect_format(empty)$format, "csv_generic")
  expect_match(pam_label_detect_format(empty)$reason, "empty")
  expect_error(pam_label_detect_format(file.path(tempdir(), "no_such_file.txt")), "not found")
})

test_that("a Raven table is read into the canonical table", {
  tbl <- pam_label_read(fx("site1_rec1_selections.txt"))
  expect_equal(names(tbl)[seq_along(pam_label_columns())], pam_label_columns())
  expect_equal(nrow(tbl), 3L)
  expect_equal(unique(tbl$file), "site1_rec1")
  expect_equal(tbl$start_s, c(1.5, 7.25, 12))
  expect_equal(tbl$end_s, c(2.4, 8.1, 12.6))
  expect_equal(tbl$low_hz[3], 3000)
  expect_equal(tbl$high_hz[3], 7000.5)
  expect_equal(tbl$common_name, c("Great Tit", "Blackbird", "Eurasian Wren"))
  expect_equal(tbl$confidence, c(0.9, 0.8, 0.65))
  expect_equal(tbl$notes, c("clear song", NA, "faint"))
  expect_equal(unique(tbl$source), "site1_rec1_selections.txt")
  expect_false("Selection" %in% names(tbl))
  rep <- attr(tbl, "import_report")
  expect_equal(rep$rows_read, 3L)
  expect_equal(rep$format, "raven")
  expect_equal(rep$n_flagged, 0L)
  expect_equal(length(rep$unmatched_files), 0L)
})

test_that("the file argument overrides the name taken from the table", {
  tbl <- pam_label_read(fx("site1_rec1_selections.txt"), file = "other_name.wav")
  expect_equal(unique(tbl$file), "other_name.wav")
})

test_that("the recording name drops selection-table suffixes", {
  stem <- pam_label_stem_from_table
  expect_equal(stem("x/rec1_selections.txt"), "rec1")
  expect_equal(stem("x/rec1.selections.txt"), "rec1")
  expect_equal(stem("x/rec1.Table.1.selections.txt"), "rec1")
  expect_equal(stem("x/rec1.labels.txt"), "rec1")
  expect_equal(stem("x/rec1_labels.txt"), "rec1")
  expect_equal(stem("x/plain.txt"), "plain")
})

test_that("Raven Begin File and File Offset are honoured", {
  tbl <- pam_label_read(fx("raven_multifile.txt"))
  expect_equal(tbl$file, c("site1_rec1.wav", "site1_rec2.wav"))
  expect_equal(tbl$start_s, c(10, 10))
  expect_equal(tbl$end_s, c(11.5, 11))
  expect_equal(tbl$common_name, c("Great Tit", "Blackbird"))
  expect_equal(tbl$annotator, c("AB", "AB"))
  expect_false("File Offset (s)" %in% names(tbl))
})

test_that("Raven unknown columns are kept as extras", {
  p <- write_bytes(paste0(
    "Selection\tView\tChannel\tBegin Time (s)\tEnd Time (s)\tLow Freq (Hz)\tHigh Freq (Hz)\tAnnotation\tDelta Time (s)\tid\n",
    "1\tSpectrogram 1\t1\t1\t2\t100\t200\tWren\t1.0\tmyid\n"), name = "extras_selections.txt")
  tbl <- pam_label_read(p)
  expect_equal(tbl$common_name, "Wren")
  expect_equal(tbl[["Delta Time (s)"]], "1.0")
  expect_equal(tbl$id, "myid")
  expect_equal(names(tbl)[ncol(tbl)], "Delta Time (s)")
})

test_that("a Raven table without frequency columns is flagged", {
  p <- write_bytes("Begin Time (s)\tEnd Time (s)\tspecies\n1\t2\tWren\n", name = "nofreq_selections.txt")
  tbl <- pam_label_read(p)
  rep <- attr(tbl, "import_report")
  expect_equal(rep$n_flagged, 1L)
  expect_match(rep$flags$problem, "no frequency range")
  expect_true(is.na(tbl$low_hz))
})

test_that("Raven round trip keeps every field", {
  tbl <- pam_label_table(data.frame(
    file = c("rec1.wav", "rec1.wav", "rec2.flac"),
    start_s = c(1.123456, 5, 2), end_s = c(2.5, 6.25, 3.5),
    low_hz = c(2000, NA, 1000.5), high_hz = c(6000, NA, 3000),
    common_name = c("Great Tit", "Blackbird", "Great Tit"),
    scientific_name = c("Parus major", "Turdus merula", NA),
    sound_type = c("song", NA, "call"), sex = c("m", NA, NA),
    life_stage = NA, confidence = c(0.9, NA, 0.5),
    notes = c("a note", NA, "tab\there"), annotator = "AB",
    stringsAsFactors = FALSE
  ))
  tbl$habitat <- c("wood", "wood", "field")
  p <- file.path(tempdir(), "roundtrip_all.txt")
  pam_label_write(tbl, p, format = "raven")
  back <- pam_label_read(p)
  expect_equal(back$file, tbl$file)
  expect_equal(back$start_s, tbl$start_s)
  expect_equal(back$end_s, tbl$end_s)
  expect_equal(back$low_hz, tbl$low_hz)
  expect_equal(back$high_hz, tbl$high_hz)
  expect_equal(back$common_name, tbl$common_name)
  expect_equal(back$scientific_name, tbl$scientific_name)
  expect_equal(back$sound_type, tbl$sound_type)
  expect_equal(back$confidence, tbl$confidence)
  expect_equal(back$notes, c("a note", NA, "tab here"))
  expect_equal(back$id, tbl$id)
  expect_equal(back$habitat, tbl$habitat)
  hdr <- strsplit(readLines(p, n = 1L), "\t")[[1L]]
  expect_equal(hdr[1:9], c("Selection", "View", "Channel", "Begin Time (s)", "End Time (s)",
                           "Low Freq (Hz)", "High Freq (Hz)", "Begin File", "File Offset (s)"))
  expect_equal(pam_label_detect_format(p)$format, "raven")
})

test_that("Raven by_file writes one table per recording that reads back", {
  tbl <- pam_label_table(data.frame(
    file = c("rec1.wav", "rec2.wav", "rec1.wav"), start_s = c(1, 2, 3), end_s = c(2, 3, 4),
    low_hz = 1000, high_hz = 2000, common_name = "Wren"))
  d <- file.path(tempdir(), "raven_by_file")
  out <- pam_label_write(tbl, d, format = "raven", by_file = TRUE)
  expect_equal(sort(basename(out)), c("rec1.selections.txt", "rec2.selections.txt"))
  r1 <- pam_label_read(file.path(d, "rec1.selections.txt"))
  expect_equal(nrow(r1), 2L)
  expect_equal(unique(r1$file), "rec1.wav")
})

test_that("Audacity labels with frequency lines are read", {
  tbl <- pam_label_read(fx("audacity_freq.txt"), file = "rec1.wav")
  expect_equal(nrow(tbl), 2L)
  expect_equal(tbl$start_s, c(1.5, 7.25))
  expect_equal(tbl$end_s, c(2.4, 8.1))
  expect_equal(tbl$low_hz, c(2000, 1500))
  expect_equal(tbl$high_hz, c(6000, 4000))
  expect_equal(tbl$common_name, c("Great Tit", "Blackbird"))
  expect_equal(unique(tbl$file), "rec1.wav")
  expect_equal(attr(tbl, "import_report")$n_flagged, 0L)
  expect_equal(attr(tbl, "import_report")$format, "audacity")
})

test_that("Audacity time-only labels get NA frequencies and are flagged", {
  tbl <- pam_label_read(fx("audacity_timeonly.txt"))
  expect_equal(nrow(tbl), 3L)
  expect_true(all(is.na(tbl$low_hz[1:2])))
  expect_equal(tbl$low_hz[3], 2500)
  rep <- attr(tbl, "import_report")
  expect_equal(rep$n_flagged, 2L)
  expect_true(any(grepl("time-only", rep$flags$problem)))
  expect_true(any(rep$flags$row == 2L & grepl("point label", rep$flags$problem)))
})

test_that("Audacity write and read round trip, one file per recording", {
  tbl <- pam_label_table(data.frame(
    file = c("rec1.wav", "rec1.wav", "rec2.wav"), start_s = c(1.5, 4, 2),
    end_s = c(2.5, 5, 3), low_hz = c(1000, NA, 500), high_hz = c(5000, NA, 900),
    common_name = c("Wren", "Robin", "Wren")))
  d <- file.path(tempdir(), "aud_out")
  out <- pam_label_write(tbl, d, format = "audacity")
  expect_equal(sort(basename(out)), c("rec1.labels.txt", "rec2.labels.txt"))
  lines <- readLines(file.path(d, "rec1.labels.txt"))
  expect_equal(length(lines), 3L)
  expect_true(startsWith(lines[2], "\\"))
  r1 <- pam_label_read(file.path(d, "rec1.labels.txt"))
  expect_equal(unique(r1$file), "rec1")
  expect_equal(r1$low_hz, c(1000, NA))
  expect_equal(r1$common_name, c("Wren", "Robin"))
  expect_equal(attr(r1, "import_report")$n_flagged, 1L)
})

test_that("malformed numbers are kept as NA and reported", {
  p <- write_bytes(paste0(
    "Selection\tView\tChannel\tBegin Time (s)\tEnd Time (s)\tLow Freq (Hz)\tHigh Freq (Hz)\tspecies\n",
    "1\tS\t1\t1.0\t2.0\t100\t200\tWren\n",
    "2\tS\t1\tabc\t3.0\t100\t200\tWren\n",
    "3\tS\t1\t4.0\t5.0\t1,5\t200\tWren\n"), name = "bad_selections.txt")
  tbl <- pam_label_read(p)
  expect_equal(nrow(tbl), 3L)
  expect_true(is.na(tbl$start_s[2]))
  expect_true(is.na(tbl$low_hz[3]))
  rep <- attr(tbl, "import_report")
  expect_equal(rep$n_flagged, 2L)
  expect_true(any(rep$flags$row == 2L & grepl("abc", rep$flags$problem)))
  expect_true(any(rep$flags$row == 3L & grepl("1,5", rep$flags$problem)))
  # Audacity too
  a <- write_bytes("1.0\t2.0\tWren\nx\t3.0\tRobin\n", name = "bad_labels.txt")
  ta <- pam_label_read(a, format = "audacity")
  expect_equal(nrow(ta), 2L)
  expect_true(is.na(ta$start_s[2]))
  expect_true(any(grepl("malformed start", attr(ta, "import_report")$flags$problem)))
})

test_that("odd and repeated headers are handled", {
  p <- write_bytes(paste0(
    " Begin Time (s) \tEnd Time (s)\t\tAnnotation\tAnnotation\tLow Freq (Hz)\tHigh Freq (Hz)\n",
    "1\t2\tz\tWren\tfirst\t100\t200\n"), name = "odd_selections.txt")
  tbl <- pam_label_read(p)
  expect_equal(tbl$common_name, "Wren")
  expect_equal(tbl$start_s, 1)
  expect_equal(tbl$V3, "z")
  expect_equal(tbl$Annotation_1, "first")
  rep <- attr(tbl, "import_report")
  expect_true(any(grepl("repeated column name 'Annotation'", rep$flags$problem)))
})

test_that("a BOM and CRLF line ends do not matter", {
  txt <- "Begin Time (s)\tEnd Time (s)\tLow Freq (Hz)\tHigh Freq (Hz)\tspecies\n1\t2\t100\t200\tWren\n"
  plain <- pam_label_read(write_bytes(txt, name = "plain_selections.txt"))
  bom <- pam_label_read(write_bytes(txt, bom = TRUE, crlf = TRUE, name = "bom_selections.txt"))
  expect_equal(bom$start_s, 1)
  expect_equal(bom$common_name, "Wren")
  expect_equal(attr(bom, "import_report")$format, "raven")
  expect_equal(plain$end_s, bom$end_s)
  aud <- pam_label_read(write_bytes("1.0\t2.0\tWren\n", bom = TRUE, crlf = TRUE, name = "bomcr_labels.txt"))
  expect_equal(aud$common_name, "Wren")
  expect_equal(attr(aud, "import_report")$format, "audacity")
})

test_that("empty and header-only files give an empty table with a report", {
  e <- pam_label_read(write_bytes("", name = "empty_selections.txt"))
  expect_equal(nrow(e), 0L)
  expect_equal(names(e), pam_label_columns())
  expect_equal(attr(e, "import_report")$rows_read, 0L)
  h <- pam_label_read(write_bytes("Begin Time (s)\tEnd Time (s)\n", name = "hdr_selections.txt"))
  expect_equal(nrow(h), 0L)
  expect_equal(attr(h, "import_report")$format, "raven")
  a <- pam_label_read(write_bytes("\n\n", name = "blank_labels.txt"), format = "audacity")
  expect_equal(nrow(a), 0L)
})

test_that("generic tables are read through a column mapping", {
  unmapped <- write_bytes("t0,t1,what\n1,2,Wren\n", name = "unmapped.csv")
  expect_error(pam_label_read(unmapped), "start and end")
  expect_equal(pam_label_read(unmapped, columns = c(start_s = "t0", end_s = "t1",
                                                     common_name = "what"))$end_s, 2)
  auto <- pam_label_read(fx("generic.csv"))
  expect_equal(auto$start_s, c(1.5, 3))
  tbl <- pam_label_read(fx("generic.csv"), columns = c(
    file = "Recording", start_s = "Start", end_s = "End",
    common_name = "Species", confidence = "Conf"))
  expect_equal(tbl$file, c("site1_rec1.wav", "site1_rec2.wav"))
  expect_equal(tbl$start_s, c(1.5, 3))
  expect_equal(tbl$common_name, c("Great Tit", "Blackbird"))
  expect_equal(tbl$confidence, c(0.9, 0.7))
  expect_equal(attr(tbl, "import_report")$format, "csv_generic")
  expect_error(pam_label_read(fx("generic.csv"), columns = c(start_s = "Nope", end_s = "End")),
               "not found")
  expect_error(pam_label_read(fx("generic.csv"), columns = c(bogus = "Start")), "Unknown canonical")
  expect_error(pam_label_read(fx("generic.csv"), columns = c("Start")), "named")
})

test_that("generic tables are auto-detected with canonical names, any delimiter", {
  csv <- file.path(tempdir(), "canon.csv")
  tbl <- pam_label_table(data.frame(file = "a.wav", start_s = 1, end_s = 2,
                                    common_name = "Wren", notes = "a, b"))
  pam_label_write(tbl, csv, format = "csv")
  back <- pam_label_read(csv)
  expect_equal(back$notes, "a, b")
  expect_equal(back$id, tbl$id)
  semi <- write_bytes("start;end;species\n1,5;2\n", name = "semi.csv")
  s <- pam_label_read(semi, format = "csv")
  expect_true(is.na(s$start_s)) # "1,5" is not a number: flagged
  expect_equal(attr(s, "import_report")$n_flagged, 1L)
  semi2 <- write_bytes("start;end;species\n1.5;2;Wren\n", name = "semi2.csv")
  s2 <- pam_label_read(semi2, format = "csv")
  expect_equal(s2$start_s, 1.5)
  expect_equal(s2$common_name, "Wren")
})

test_that("TextGrid files are detected but not read yet", {
  expect_error(pam_label_read(fx("example.TextGrid")), "TextGrid")
})

test_that("files are matched to audio and unmatched rows are flagged, never dropped", {
  d <- file.path(tempdir(), "label_audio_match")
  dir.create(file.path(d, "sub"), recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(d, recursive = TRUE), add = TRUE)
  file.create(file.path(d, "SITE1_REC1.WAV"), file.path(d, "sub", "site1_rec2.flac"))
  tbl <- pam_label_read(fx("raven_multifile.txt"), audio_dir = d)
  expect_equal(nrow(tbl), 2L)
  expect_equal(tbl$file, c("SITE1_REC1.WAV", "sub/site1_rec2.flac"))
  expect_equal(attr(tbl, "import_report")$n_flagged, 0L)

  # extension optional on the annotation side
  t2 <- pam_label_read(fx("site1_rec1_selections.txt"), audio_dir = d)
  expect_equal(unique(t2$file), "SITE1_REC1.WAV")

  # unmatched recording
  t3 <- pam_label_read(fx("site1_rec1_selections.txt"), file = "missing.wav", audio_dir = d)
  expect_equal(nrow(t3), 3L)
  expect_equal(unique(t3$file), "missing.wav")
  rep <- attr(t3, "import_report")
  expect_equal(rep$unmatched_files, "missing.wav")
  expect_equal(rep$n_flagged, 3L)
  expect_match(rep$flags$problem[1], "no audio file matches")
  expect_error(pam_label_read(fx("site1_rec1_selections.txt"), audio_dir = file.path(d, "zz")),
               "does not exist")
})

test_that("pam_label_write validates and creates folders", {
  tbl <- pam_label_table(data.frame(file = "a.wav", start_s = 1, end_s = 2, common_name = "Wren"))
  p <- file.path(tempdir(), "new_dir_xyz", "deep", "out.csv")
  expect_equal(pam_label_write(tbl, p, format = "csv"), p)
  expect_true(file.exists(p))
  expect_error(pam_label_write(tbl, p, format = "xlsx"), "should be one of")
  expect_error(pam_label_read(fx("generic.csv"), format = "xlsx"), "should be one of")
})
