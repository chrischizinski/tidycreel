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

# `every` = 1 pairs every count day with interviews. Then rho * sum(C) is
# sum(E) and the counts cancel, so imputed counts cannot move the estimate;
# a larger `every` leaves unpaired days for them to matter on.
cec_interviews <- function(counts, seed, every = 1L) {
  set.seed(seed)
  days <- counts[, c("date", "day_type")]
  days <- days[seq_len(nrow(days)) %% every == 0L, , drop = FALSE]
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
  # the Satterthwaite df rather than lost. Interviews on every third day leave
  # unpaired days, so the imputed counts move the estimate and Rubin's df is
  # finite -- with every day paired the counts cancel and the df is Inf, which
  # would let a lost df pass unseen.
  cb <- cec_counts(2L, outage_frac = 0.3)
  mi2 <- cec_mi(ca, cec_interviews(ca, 11L, every = 3L))
  other <- cec_mi(cb, cec_interviews(cb, 44L, every = 3L))
  expect_true(is.finite(mi2$ci_df) && is.finite(other$ci_df))
  both <- combine_estimates(mi2, other)
  v <- c(mi2$estimates$se^2, other$estimates$se^2)
  expect_equal(both$estimates$estimate, mi2$estimates$estimate + other$estimates$estimate)
  expect_equal(both$estimates$se, sqrt(sum(v)))
  expect_equal(both$ci_df, sum(v)^2 / sum(v^2 / c(mi2$ci_df, other$ci_df)))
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

test_that("CEC-09 camera estimates made before #716 are refused as of unknown provenance", {
  ca <- cec_counts(1L)
  cb <- cec_counts(2L)
  a <- cec_ratio(ca, cec_interviews(ca, 11L))
  b <- cec_ratio(cb, cec_interviews(cb, 22L))
  # A saved pre-#716 object: no target and no calibration stamp. Its
  # calibration would read as absent, not unknown, and pass unchecked.
  old <- b
  old$effort_target <- NULL
  old$provenance$camera_calibration <- NULL
  expect_error(combine_estimates(a, old), class = "creel_error_combine_provenance_unknown")
})

test_that("CEC-10 calibrated camera effort is refused beside interview-based effort", {
  ca <- cec_counts(1L)
  cam <- cec_ratio(ca, cec_interviews(ca, 11L))
  # Bus-route effort comes from interviews; the camera's calibration
  # interviews are kept only as a stamp, so the two cannot be checked for
  # being the same interviews.
  d <- build_br_design_for_tests(n_sites = 3, n_days = 6, n_interviews = 30, seed = 1) # nolint: object_usage_linter
  br <- suppressWarnings(suppressMessages(estimate_effort(d)))
  expect_error(compare_estimates(cam, br), class = "creel_error_combine_unsupported")
  expect_error(combine_estimates(br, cam), class = "creel_error_combine_unsupported")
})

test_that("CEC-11 shared counts are found in the column the estimate used", {
  ca <- cec_counts(1L)
  # The same intercept counts on the same days, under default count columns
  # that differ: the estimates both use `intercept_n`, so they share counts.
  ca$intercept_n <- ca$ingress_count
  cb <- ca
  cb$ingress_count <- ca$ingress_count + 500L
  fit <- function(counts, seed) {
    suppressWarnings(est_effort_camera(
      suppressWarnings(add_counts(cec_design(counts), counts, count_col = "ingress_count")),
      interviews = cec_interviews(counts, seed), n_anglers = "party_size",
      intercept_col = "intercept_n"
    ))
  }
  a <- fit(ca, 11L)
  b <- fit(cb, 22L)
  expect_identical(a$design$count_col, "intercept_n")
  expect_error(combine_estimates(a, b), class = "creel_error_combine_shared_counts")
})

test_that("CEC-12 different trips with the same daily totals are different calibrations", {
  ca <- cec_counts(1L)
  days <- ca[, c("date", "day_type")]
  trips <- function(hours) {
    do.call(rbind, lapply(seq_len(nrow(days)), function(i) {
      data.frame(
        date = days$date[i], day_type = days$day_type[i],
        hours_fished = hours, party_size = 1L, stringsAsFactors = FALSE
      )
    }))
  }
  # 1 + 3 and 2 + 2 hours: equal daily sums, so an equal ratio, but other
  # interviews. A stamp of daily sums would refuse two independent surveys.
  a <- cec_ratio(ca, trips(c(1, 3)))$provenance$camera_calibration
  b <- cec_ratio(ca, trips(c(2, 2)))$provenance$camera_calibration
  expect_length(intersect(a, b), 0L)
})

test_that("CEC-13 the same interviews under two party sizes are one calibration", {
  ca <- cec_counts(1L)
  cb <- ca
  cb$ingress_count <- ca$ingress_count + 500L
  ints <- cec_interviews(ca, 11L)
  fit <- function(counts, n) {
    suppressWarnings(est_effort_camera(
      suppressWarnings(add_counts(cec_design(counts), counts)),
      interviews = ints, n_anglers = n
    ))
  }
  # The party size scales the effort before the ratio, so a stamp of the
  # scaled values would make one interview set look like two -- and pass two
  # dependent estimates, both in angler-hours, as independent.
  a <- fit(ca, 1)
  b <- fit(cb, 2)
  expect_identical(a$unit, b$unit)
  expect_setequal(a$provenance$camera_calibration, b$provenance$camera_calibration)
  expect_error(combine_estimates(a, b), class = "creel_error_combine_shared_camera_calibration")

  # An effort column that happens to carry the internal name is overwritten by
  # the party-size step; the stamp must still see the recorded values.
  named <- ints
  names(named)[names(named) == "hours_fished"] <- ".angler_effort"
  fit_named <- function(counts, n) {
    suppressWarnings(est_effort_camera(
      suppressWarnings(add_counts(cec_design(counts), counts)),
      interviews = named, effort_col = ".angler_effort", n_anglers = n
    ))
  }
  expect_setequal(
    fit_named(ca, 1)$provenance$camera_calibration,
    fit_named(cb, 2)$provenance$camera_calibration
  )
})

test_that("CEC-14 calibrated camera effort is refused beside party-size-expanded effort", {
  ca <- cec_counts(1L)
  ints <- cec_interviews(ca, 11L)
  cam <- cec_ratio(ca, ints)

  # Ground boat counts on other days, expanded by a mean party size estimated
  # from the same interviews that calibrate the camera. The ground part keeps
  # only a party-size stamp and the camera only a calibration stamp, so the
  # shared interviews cannot be seen.
  mps <- mean_party_size(ints, party_size) # nolint: object_usage_linter
  boats <- data.frame(
    date = as.Date("2025-06-01") + 0:5,
    day_type = rep(c("weekday", "weekend"), 3),
    bank_anglers = c(3, 5, 2, 4, 8, 10),
    angler_boats = c(6, 2, 4, 8, 5, 5),
    stringsAsFactors = FALSE
  )
  derived <- derive_angler_count(boats, bank = bank_anglers, boat_count = angler_boats, party_size = mps) # nolint: object_usage_linter
  ground_design <- creel_design(boats[, c("date", "day_type")], date = date, strata = day_type) # nolint: object_usage_linter
  ground <- suppressWarnings(estimate_effort(suppressWarnings(add_counts(ground_design, derived, count_col = "angler_count")))) # nolint: object_usage_linter
  expect_false(is.null(ground$provenance$party_size))

  expect_error(combine_estimates(cam, ground), class = "creel_error_combine_unsupported")
  expect_error(compare_estimates(ground, cam), class = "creel_error_combine_unsupported")
})

test_that("CEC-15: camera counts attached with and without a period length are one series (GH #732)", {
  # The ratio cancels T_d, so the two estimates are in the same unit and were
  # summed as independent: stored counts 27, 38, 37 became 324, 456, 444.
  ca <- cec_counts(1)
  a <- cec_ratio(ca, cec_interviews(ca, 1, 3))
  cb <- ca
  cb$hrs <- 12
  b <- suppressWarnings(est_effort_camera(
    suppressWarnings(add_counts(cec_design(cb), cb, period_length_col = hrs)),
    interviews = cec_interviews(ca, 2, 3), n_anglers = "party_size"
  ))
  expect_error(combine_estimates(a, b), class = "creel_error_combine_shared_counts")
})

test_that("CEC-16: with intercept_col, the column compared is the one the estimate used, not the scaled one", {
  # add_counts() scales and records ingress_count; the estimate uses the
  # unscaled intercept_n. Comparing .count_observed (ingress_count) would pass
  # a shared intercept series as independent.
  ca <- cec_counts(1L)
  ca$intercept_n <- ca$ingress_count
  ca$hrs <- 12
  cb <- ca
  cb$ingress_count <- ca$ingress_count + 500L
  fit <- function(counts, seed) {
    suppressWarnings(est_effort_camera(
      suppressWarnings(add_counts(cec_design(counts), counts, count_col = "ingress_count", period_length_col = hrs)),
      interviews = cec_interviews(counts, seed), n_anglers = "party_size",
      intercept_col = "intercept_n"
    ))
  }
  a <- fit(ca, 11L)
  b <- fit(cb, 22L)
  expect_identical(a$design$count_observed_of, "ingress_count")
  expect_error(combine_estimates(a, b), class = "creel_error_combine_shared_counts")
  # And independent intercept series over one shared ingress series combine.
  cc <- ca
  cc$intercept_n <- ca$intercept_n + 700L
  expect_s3_class(suppressWarnings(combine_estimates(a, fit(cc, 33L))), "creel_estimates")
})

test_that("CEC-17: the imputation path takes the imputed column as the count (GH #730)", {
  # Two count columns, the imputed intercept_n and ingress_count: add_counts()
  # was left to guess which is the count and refused both as ambiguous.
  ca <- cec_counts(1L, outage_frac = 0.2)
  ca$intercept_n <- ca$ingress_count + 3L
  ints <- cec_interviews(ca, 11L, every = 3L)
  set.seed(1)
  imps <- suppressWarnings(impute_camera_counts(
    ca, count_col = "intercept_n", strata_col = "day_type", m = 3L
  ))
  mi <- suppressWarnings(est_effort_camera_mi(
    cec_design(ca), imps, interviews = ints, n_anglers = "party_size", intercept_col = "intercept_n"
  ))
  expect_s3_class(mi, "creel_estimates")
  expect_true(is.finite(mi$estimates$estimate))
  # The result says which column it estimated, so combine_estimates() compares
  # those counts: the same intercept series, estimated directly, is shared.
  expect_identical(mi$design$count_col, "intercept_n")
  direct <- suppressWarnings(est_effort_camera(
    suppressWarnings(add_counts(cec_design(ca), ca[!is.na(ca$intercept_n), ], count_col = "intercept_n")),
    interviews = cec_interviews(ca, 22L, every = 3L), n_anglers = "party_size", intercept_col = "intercept_n"
  ))
  expect_error(combine_estimates(mi, direct), class = "creel_error_combine_shared_counts")
})

test_that("CEC-18: when intercept_col is not the imputed column, the result names the one estimated", {
  # ingress_count is imputed; intercept_n, from another camera, is complete
  # and is what the estimate uses. The design the result keeps must say
  # intercept_n, or combine_estimates() compares the ingress rows instead.
  ca <- cec_counts(1L, outage_frac = 0.2)
  ca$intercept_n <- ifelse(is.na(ca$ingress_count), 30L, ca$ingress_count + 3L)
  ints <- cec_interviews(ca, 11L, every = 3L)
  set.seed(1)
  imps <- suppressWarnings(impute_camera_counts(
    ca, count_col = "ingress_count", strata_col = "day_type", m = 3L
  ))
  mi <- suppressWarnings(est_effort_camera_mi(
    cec_design(ca), imps, interviews = ints, n_anglers = "party_size", intercept_col = "intercept_n"
  ))
  expect_identical(mi$design$count_col, "intercept_n")
  # And the rows kept are intercept_n's own, every one of them: the outage
  # days belong to ingress_count, not to the column estimated.
  kept <- mi$design$counts
  expect_identical(nrow(kept), nrow(ca))
  expect_identical(kept$intercept_n[order(kept$date)], ca$intercept_n[order(ca$date)])
  # So a direct estimate on the same intercept series is found to share it.
  direct <- suppressWarnings(est_effort_camera(
    suppressWarnings(add_counts(cec_design(ca), ca, count_col = "intercept_n")),
    interviews = cec_interviews(ca, 22L, every = 3L), n_anglers = "party_size", intercept_col = "intercept_n"
  ))
  expect_error(combine_estimates(mi, direct), class = "creel_error_combine_shared_counts")
})
