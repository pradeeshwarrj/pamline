# Weighted precision: every species x band stands for its pool size

wt_bands <- c(0.3, 0.5, 0.7, 1.0)

# a pool where low scores are mostly wrong and high scores mostly right
wt_pool <- function(seed = 1, n_rec = 60L) {
  withr::local_seed(seed)
  mk <- function(sp, n) {
    conf <- stats::runif(n, 0.3, 1)
    data.table::data.table(
      rel = sprintf("G0001/r%03d.wav", sample.int(n_rec, n, replace = TRUE)),
      scientific_name = sp, confidence = conf, start_time = seq_len(n) * 3,
      truth = stats::runif(n) < stats::plogis(-4 + 8 * conf))
  }
  p <- rbind(mk("Myophonus horsfieldii", 1500), mk("Eumyias albicaudatus", 300),
             mk("Ocyceros griseus", 25))
  p[, event_id := paste(rel, scientific_name, start_time, sep = "|")]
  p[]
}

wt_judge <- function(s) {
  s <- data.table::copy(s)
  s[, `:=`(verdict = ifelse(truth, "correct", "incorrect"), true_species = "")]
  s[]
}

test_that("weights are the pool events each sample stands for, and add up to the pool", {
  pool <- wt_pool()
  smp <- pam_validation_sample(pool, "stratified", bands = wt_bands, n_per_cell = 10)
  w <- pam_validation_weights(smp, pool, wt_bands)
  expect_equal(w$weight, w$n_pool / w$n_drawn)
  expect_equal(w$inclusion_prob, 1 / w$weight)
  expect_equal(sum(w$weight), nrow(pool))
  expect_true(all(w$design_known))
  expect_equal(w$n_stratum, w$n_pool)
})

test_that("rounds drawn at different rates are taken together", {
  pool <- wt_pool()
  a <- pam_validation_sample(pool, "stratified", bands = wt_bands, n_per_cell = 5)
  b <- pam_validation_sample(pool, "random", bands = wt_bands, n = 100, seed = 2,
                             exclude_ids = a$event_id)
  both <- rbind(a, b)
  expect_equal(anyDuplicated(both$event_id), 0L)
  w <- pam_validation_weights(both, pool, wt_bands)
  expect_equal(sum(w$weight), nrow(pool))
  # drawing everything gives weight 1
  all_w <- pam_validation_weights(pool, pool, wt_bands)
  expect_true(all(all_w$weight == 1))
})

test_that("a changed pool or an unknown event marks the weight as not trusted", {
  pool <- wt_pool()
  smp <- pam_validation_sample(pool, "stratified", bands = wt_bands, n_per_cell = 5)
  smaller <- pool[!(scientific_name == "Myophonus horsfieldii" & confidence < 0.5 &
                      !event_id %in% smp$event_id)]
  w <- pam_validation_weights(smp, smaller, wt_bands)
  hit <- smp$scientific_name == "Myophonus horsfieldii" & smp$confidence < 0.5
  expect_equal(w$design_known, !hit)
  gone <- pam_validation_weights(smp, pool[event_id != smp$event_id[1]], wt_bands)
  expect_false(gone$design_known[1])
  # sample files from before 1.4.0 have no n_stratum
  old <- pam_validation_weights(smp[, !"n_stratum"], pool, wt_bands)
  expect_true(all(old$design_known))
})

test_that("an event outside the bands gets no weight", {
  pool <- wt_pool()
  smp <- pam_validation_sample(pool, "random", bands = wt_bands, n = 5)
  smp[1, confidence := 0.1]
  w <- pam_validation_weights(smp, pool, wt_bands)
  expect_true(is.na(w$weight[1]))
  expect_false(w$design_known[1])
})

test_that("the weighted estimate is the pool-size weighting of the strata, with an interval around it", {
  pool <- wt_pool()
  val <- wt_judge(pam_validation_sample(pool, "stratified", bands = wt_bands, n_per_cell = 20))
  m <- pam_validation_metrics(val, pool, wt_bands, n_boot = 200)
  all_sp <- m$thresholds[scientific_name == "ALL" & min_confidence == 0.3]
  by_hand <- m$cells[, sum(n_pool * precision) / sum(n_pool)]
  expect_equal(all_sp$precision_est, by_hand)
  expect_lt(all_sp$ci_low, by_hand)
  expect_gt(all_sp$ci_high, by_hand)
  expect_equal(all_sp$n_judged, nrow(val))
  expect_lt(all_sp$n_eff, nrow(val))      # unequal weights are worth fewer clips
  expect_equal(m, pam_validation_metrics(val, pool, wt_bands, n_boot = 200))   # same seed, same interval
  expect_true(all(c("precision_weighted", "weighted_low", "weighted_high") %in% names(m$by_source)))
  expect_equal(m$by_source$precision_weighted, by_hand)
})

test_that("a few clips, all correct, still give a wide interval", {
  j <- data.table::data.table(cell = "a", n_pool = 500L, ok = TRUE, rec = c("r1", "r2", "r3"))
  est <- pam_weighted_precision(j)
  expect_equal(est$precision_est, 1)
  expect_lt(est$ci_low, 0.5)
  none <- pam_weighted_precision(j[0])
  expect_true(is.na(none$precision_est))
  expect_equal(none$n_judged, 0L)
})

test_that("clips that share recordings give a wider interval than independent clips", {
  ok <- rep(c(TRUE, FALSE), c(60, 40))
  indep <- data.table::data.table(cell = "a", n_pool = 5000L, ok = ok, rec = seq_along(ok))
  shared <- data.table::copy(indep)[, rec := rep(1:10, each = 10)]
  a <- pam_weighted_precision(indep); b <- pam_weighted_precision(shared)
  expect_equal(a$precision_est, b$precision_est)
  expect_gt(b$ci_high - b$ci_low, 1.5 * (a$ci_high - a$ci_low))
})

test_that("the weighted estimate is unbiased and its interval covers the truth, the raw share is not", {
  skip_on_cran()
  pool <- wt_pool(n_rec = 400L)
  truth <- mean(pool$truth)
  res <- data.table::rbindlist(lapply(seq_len(200), function(i) {
    s <- pam_validation_sample(pool, "stratified", bands = wt_bands, n_per_cell = 25, seed = i)
    s[, `:=`(cell = paste(scientific_name, band), ok = truth, rec = rel)]
    s[, n_pool := n_stratum]
    e <- pam_weighted_precision(s, n_boot = 200L, seed = i)
    e[, raw := mean(s$ok)][]
  }))
  expect_lt(abs(mean(res$precision_est) - truth), 0.01)
  expect_gt(mean(res$ci_low <= truth & res$ci_high >= truth), 0.93)
  top <- pool[confidence >= 0.7, mean(truth)]
  expect_gt(top - truth, 0.1)             # reviewing top scores only would flatter the model
})
