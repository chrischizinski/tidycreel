# Camera effort: target label and combinability (GH #716) ---------------------
#
# Camera effort used to leave `effort_target` NULL and keep neither its
# calibration interviews nor (on the imputation path) its counts, so
# combine_estimates() could not check two camera estimates for shared data and
# refused them all. These tests pin what replaced that: the target every camera
# path actually computes, a stamp of the calibration interviews, and the
# observed counts on the imputation result -- each of which a refusal below
# depends on.

# Each seed is its own lake on its own dates, so no count row of one can match
# another's by coincidence -- such a match is warned, not refused, and is not
# what these tests are about.
cec_counts <- function(seed, n_days = 20L, outage_frac = 0) {
  set.seed(seed)
  dates <- as.Date("2024-06-01") + 100L * (seed - 1L) + seq_len(n_days) - 1L
  day_type <- rep(c("weekday", "weekend"), length.out = n_days)
  counts <- as.integer(stats::rpois(n_days, lambda = 30) + seed)
  status <- rep("operational", n_days)
  n_out <- as.integer(round(outage_frac * n_days))
  if (n_out > 0L) {
    out <- c(
      head(which(day_type == "weekday"), ceiling(n_out / 2)),
      head(which(day_type == "weekend"), floor(n_out / 2))
    )
    status[out] <- "battery_failure"
    counts[out] <- NA_integer_
  }
  data.frame(
    date = dates, day_type = day_type, ingress_count = counts,
    camera_status = status, stringsAsFactors = FALSE
  )
}

cec_interviews <- function(counts, seed) {
  set.seed(seed)
  days <- counts[, c("date", "day_type")]
  do.call(rbind, lapply(seq_len(nrow(days)), function(i) {
    data.frame(
      date = rep(days$date[i], 3L),
      day_type = rep(days$day_type[i], 3L),
      hours_fished = stats::runif(3L, 1.5, 5),
      party_size = rep(1L, 3L),
      stringsAsFactors = FALSE
    )
  }))
}

cec_design <- function(counts) {
  cal <- unique(counts[, c("date", "day_type")])
  creel_design(cal, date = date, strata = day_type, survey_type = "camera", camera_mode = "counter")
}

cec_ratio <- function(counts, interviews) {
  suppressWarnings(est_effort_camera(
    suppressWarnings(add_counts(cec_design(counts), counts)),
    interviews = interviews, n_anglers = "party_size"
  ))
}

cec_raw <- function(counts) {
  suppressWarnings(est_effort_camera(
    suppressWarnings(add_counts(cec_design(counts), counts)),
    calibration = "none", h_open = 12
  ))
}

cec_mi <- function(counts, interviews, seed = 1L) {
  set.seed(seed)
  imps <- suppressWarnings(impute_camera_counts(
    counts, count_col = "ingress_count", strata_col = "day_type", m = 3L
  ))
  suppressWarnings(est_effort_camera_mi(
    cec_design(counts), imps, interviews = interviews, n_anglers = "party_size"
  ))
}

test_that("CEC-01 every camera path records the sampled-days target it computes", {
  counts <- cec_counts(1L)
  ints <- cec_interviews(counts, 11L)
  # The estimators build their survey design with
  # get_effort_target_design(design, "sampled_days"). A NULL label read as "no
  # target", which says nothing about which days the effort covers.
  expect_identical(cec_ratio(counts, ints)$effort_target, "sampled_days")
  expect_identical(cec_raw(counts)$effort_target, "sampled_days")
  mi <- cec_mi(cec_counts(1L, outage_frac = 0.3), ints)
  expect_identical(mi$effort_target, "sampled_days")
})

test_that("CEC-02 the calibration stamp follows the interviews, not the stratum label", {
  counts <- cec_counts(1L)
  ints <- cec_interviews(counts, 11L)
  a <- cec_ratio(counts, ints)$provenance$camera_calibration
  # One stamp per stratum.
  expect_length(a, 2L)

  # The same interviews filed under other labels are the same calibration
  # data: relabelling must not make a shared calibration look independent.
  relabel <- function(df) {
    df$day_type <- ifelse(df$day_type == "weekday", "wd", "we")
    df
  }
  expect_setequal(cec_ratio(relabel(counts), relabel(ints))$provenance$camera_calibration, a)

  # Other interviews are other data.
  b <- cec_ratio(counts, cec_interviews(counts, 22L))$provenance$camera_calibration
  expect_length(intersect(a, b), 0L)

  # The raw path estimates no calibration, so it has nothing to stamp.
  expect_null(cec_raw(counts)$provenance$camera_calibration)
})

test_that("CEC-03 independent camera estimates combine as a sum of independent parts", {
  ca <- cec_counts(1L)
  cb <- cec_counts(2L)
  a <- cec_ratio(ca, cec_interviews(ca, 11L))
  b <- cec_ratio(cb, cec_interviews(cb, 22L))
  ab <- combine_estimates(a, b)

  expect_identical(ab$method, "combined-effort")
  expect_identical(ab$effort_target, "sampled_days")
  expect_equal(ab$estimates$estimate, a$estimates$estimate + b$estimates$estimate)
  # Independence is what licenses adding the variances.
  expect_equal(ab$estimates$se, sqrt(a$estimates$se^2 + b$estimates$se^2))
  expect_equal(
    ab$se_components$calibration,
    sqrt(a$se_components$calibration^2 + b$se_components$calibration^2)
  )

  d <- compare_estimates(a, b)
  expect_equal(d$difference, a$estimates$estimate - b$estimates$estimate)
  expect_equal(d$se, ab$estimates$se)
})

test_that("CEC-04 parts calibrated from the same interviews are refused", {
  ca <- cec_counts(1L)
  # The same days -- interviews pair with counts by date -- but other counts,
  # so no count row is shared and only the calibration ties the two together.
  # Its error enters both estimates, so their variances do not add.
  cb <- ca
  cb$ingress_count <- ca$ingress_count + 500L
  ints <- cec_interviews(ca, 11L)
  a <- cec_ratio(ca, ints)
  b <- cec_ratio(cb, ints)
  expect_error(combine_estimates(a, b), class = "creel_error_combine_shared_camera_calibration")
  expect_error(compare_estimates(a, b), class = "creel_error_combine_shared_camera_calibration")
})

test_that("CEC-05 parts estimated from the same counts are refused", {
  ca <- cec_counts(1L)
  a <- cec_ratio(ca, cec_interviews(ca, 11L))
  b <- cec_ratio(ca, cec_interviews(ca, 22L))
  expect_error(combine_estimates(a, b), class = "creel_error_combine_shared_counts")
})

test_that("CEC-06 the imputation path keeps its observed counts, so shared counts are caught", {
  ca <- cec_counts(1L, outage_frac = 0.3)
  mi <- cec_mi(ca, cec_interviews(ca, 11L))

  # The design carries exactly the observed rows: the ones every imputation
  # shares. Imputed rows would differ between two runs on the same data and
  # hide the sharing.
  observed <- ca[!is.na(ca$ingress_count), ]
  expect_identical(nrow(mi$design$counts), nrow(observed))
  expect_false(anyNA(mi$design$counts$ingress_count))

  # Two imputation runs of one count series, calibrated separately: the
  # observed counts are common to both, so the estimates are not independent.
  # Before #716 the MI design had no counts and this combined silently.
  mi_again <- cec_mi(ca, cec_interviews(ca, 22L), seed = 2L)
  expect_error(combine_estimates(mi, mi_again), class = "creel_error_combine_shared_counts")

  # The same series estimated once without imputation shares them as well.
  filled <- ca
  filled$ingress_count[is.na(filled$ingress_count)] <- 30L
  ratio <- cec_ratio(filled, cec_interviews(ca, 33L))
  expect_error(combine_estimates(mi, ratio), class = "creel_error_combine_shared_counts")

  # Imputation runs of different lakes combine, with Rubin's df carried into
  # the Satterthwaite df rather than lost.
  cb <- cec_counts(2L, outage_frac = 0.3)
  other <- cec_mi(cb, cec_interviews(cb, 44L))
  both <- combine_estimates(mi, other)
  expect_equal(both$estimates$estimate, mi$estimates$estimate + other$estimates$estimate)
  expect_equal(both$estimates$se, sqrt(mi$estimates$se^2 + other$estimates$se^2))
  expect_false(is.na(both$ci_df))
})

test_that("CEC-07 combining an uncalibrated part gives an unknown SE, never zero", {
  ca <- cec_counts(1L)
  cb <- cec_counts(2L)
  raw <- cec_raw(ca)
  expect_true(is.na(raw$estimates$se))
  ab <- combine_estimates(raw, cec_raw(cb))
  # The declared calibration's uncertainty is unmeasured in both parts; a sum
  # of unknowns is unknown, and a 0 would read as an exact total.
  expect_true(is.na(ab$estimates$se))
  expect_equal(ab$estimates$estimate, raw$estimates$estimate + cec_raw(cb)$estimates$estimate)
})

test_that("CEC-08 the imputation path carries its calibration stamp", {
  ca <- cec_counts(1L, outage_frac = 0.3)
  ints <- cec_interviews(ca, 11L)
  mi <- cec_mi(ca, ints)
  # Every completed series is calibrated by the same interviews, so the pooled
  # estimate carries their stamp, not a stamp per imputation.
  expect_length(mi$provenance$camera_calibration, 2L)

  # Same days and interviews, other counts: only the calibration is shared.
  cb <- ca
  cb$ingress_count <- ifelse(is.na(ca$ingress_count), 30L, ca$ingress_count + 500L)
  ratio <- cec_ratio(cb, ints)
  expect_error(combine_estimates(mi, ratio), class = "creel_error_combine_shared_camera_calibration")
})
