# GH #699: the CPUE planners treated interviews as independent, while the rate
# estimate_catch_rate() reports clusters them on the day. With catch rates that
# vary from day to day, a plan built on independent interviews promised a CV
# the estimator then did not report.

# A season of `n_days` sampled days with `m` interviews each. Every day has its
# own catch rate (lognormal around 1 fish/hour), so interviews on one day are
# alike: the day effect the estimator's clustering accounts for.
deff_season <- function(n_days, m, day_sd = 0.6) {
  cal <- data.frame(
    date = as.Date("2024-01-01") + seq_len(n_days) - 1L,
    day_type = "all",
    stringsAsFactors = FALSE
  )
  day_rate <- stats::rlnorm(n_days, -day_sd^2 / 2, day_sd)
  iv <- data.frame(
    date = rep(cal$date, each = m),
    hours_fished = round(stats::rgamma(n_days * m, shape = 4, rate = 1.5), 2) + 0.25
  )
  iv$catch_total <- stats::rpois(nrow(iv), rep(day_rate, each = m) * iv$hours_fished)
  iv$trip_status <- "complete"
  d <- creel_design(cal, date = date, strata = day_type) # nolint: object_usage_linter
  suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    d, iv,
    catch = catch_total, effort = hours_fished, trip_status = trip_status
  )))
}

reported_cv <- function(design) {
  est <- suppressWarnings(suppressMessages(estimate_catch_rate(design)))$estimates
  est$se / est$estimate
}

test_that("creel_deff_cpue() returns the planners' inputs and the design effect", {
  withr::local_seed(6991)
  d <- deff_season(20L, 8L)
  pilot <- creel_deff_cpue(d)
  expect_named(pilot, c(
    "day_type", "estimate", "se", "n", "n_days", "interviews_per_day",
    "cv_catch", "cv_effort", "rho", "deff"
  ))
  expect_identical(pilot$n, 160L)
  expect_identical(pilot$n_days, 20L)
  expect_equal(pilot$interviews_per_day, 8)
  # Rates vary by day, so interviews on one day are alike: deff well above 1.
  expect_gt(pilot$deff, 1.5)
  # The denominator is the independent-interview variance of the planning
  # formula, computed here from the CVs directly rather than from the residual
  # form the function uses.
  iv <- d$interviews
  y <- iv$catch_total
  x <- iv$hours_fished
  cvc <- stats::sd(y) / mean(y)
  cve <- stats::sd(x) / mean(x)
  v_plan <- pilot$estimate^2 * (cvc^2 + cve^2 - 2 * stats::cor(y, x) * cvc * cve) / length(y)
  expect_equal(pilot$deff, pilot$se^2 / v_plan, tolerance = 1e-10)
})

test_that("a plan with the measured deff reaches the target CV; deff = 1 misses (GH #699)", {
  withr::local_seed(6992)
  m <- 8L
  pilot <- creel_deff_cpue(deff_season(20L, m))
  target <- 0.10
  plan <- function(deff) {
    creel_n_cpue(pilot$cv_catch, pilot$cv_effort, pilot$rho, cv_target = target, deff = deff)
  }
  n_deff <- plan(pilot$deff)
  n_one <- plan(1)
  expect_gt(n_deff, n_one)

  # Run each plan as a season at the pilot's interviews per day, and average
  # the CV the estimator reports.
  season_cv <- function(n) {
    mean(vapply(seq_len(12L), function(i) {
      reported_cv(deff_season(ceiling(n / m), m))
    }, numeric(1)))
  }
  cv_deff <- season_cv(n_deff)
  cv_one <- season_cv(n_one)
  expect_lt(abs(cv_deff / target - 1), 0.2)
  # The independent-interview plan promises the target and misses it.
  expect_gt(cv_one / target, 1.25)
})

test_that("deff scales the planners consistently (GH #699)", {
  base <- creel_n_cpue(0.8, 0.5, 0.5, cv_target = 0.2)
  expect_identical(creel_n_cpue(0.8, 0.5, 0.5, cv_target = 0.2, deff = 1), base)
  # deff 2: twice the variance per interview, so about twice the interviews.
  expect_identical(
    creel_n_cpue(0.8, 0.5, 0.5, cv_target = 0.2, deff = 2),
    as.integer(ceiling(2 * (0.8^2 + 0.5^2 - 2 * 0.5 * 0.8 * 0.5) / 0.2^2))
  )
  expect_equal(
    cv_from_n("cpue", n = 50, cv_catch = 0.8, cv_effort = 0.5, rho = 0.5, deff = 2),
    sqrt(2) * cv_from_n("cpue", n = 50, cv_catch = 0.8, cv_effort = 0.5, rho = 0.5)
  )
  # Power: n interviews with design effect 2 have the power of n / 2.
  expect_equal(
    creel_power(n = 200, cv_historical = 0.5, delta_pct = 0.2, deff = 2),
    creel_power(n = 100, cv_historical = 0.5, delta_pct = 0.2)
  )
  pc <- power_creel("cpue_n", target_rse = 0.2, cv_catch = 0.8, cv_effort = 0.5, rho = 0.5, deff = 2)
  expect_identical(pc$n_required, creel_n_cpue(0.8, 0.5, 0.5, cv_target = 0.2, deff = 2))
  expect_identical(pc$deff, 2)
  pp <- power_creel("power", n = 200, cv_historical = 0.5, delta_pct = 0.2, deff = 2)
  expect_equal(pp$power, creel_power(n = 100, cv_historical = 0.5, delta_pct = 0.2))
  expect_error(creel_n_cpue(0.8, 0.5, 0, cv_target = 0.2, deff = 0))
})

test_that("each stratum gets its own row, without the pooled effort term", {
  # A pooled rate adds each stratum's effort variance from the counts, which
  # more interviews do not shrink, so it is no part of a design effect.
  withr::local_seed(6993)
  d <- deff_season(20L, 6L)
  iv <- d$interviews
  cal <- d$calendar
  cal$day_type <- rep(c("a", "b"), length.out = nrow(cal))
  iv$day_type <- cal$day_type[match(iv$date, cal$date)]
  iv <- iv[, c("date", "day_type", "hours_fished", "catch_total", "trip_status")]
  d2 <- creel_design(cal, date = date, strata = day_type) # nolint: object_usage_linter
  d2 <- suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    d2, iv,
    catch = catch_total, effort = hours_fished, trip_status = trip_status
  )))
  pilot <- creel_deff_cpue(d2)
  expect_identical(pilot$day_type, c("a", "b"))
  expect_identical(pilot$n_days, c(10L, 10L))
  rate <- suppressWarnings(suppressMessages(estimate_catch_rate(d2, by = day_type)))$estimates
  expect_equal(pilot$se, rate$se)
})

test_that("constant effort gives a design effect, not NA", {
  withr::local_seed(6994)
  d <- deff_season(15L, 6L)
  d$interviews$hours_fished <- 3
  d <- suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    creel_design(d$calendar, date = date, strata = day_type), d$interviews,
    catch = catch_total, effort = hours_fished, trip_status = trip_status
  )))
  pilot <- creel_deff_cpue(d)
  expect_identical(pilot$cv_effort, 0)
  expect_identical(pilot$rho, 0)
  expect_true(is.finite(pilot$deff))
})

test_that("creel_deff_cpue() refuses what it cannot measure", {
  expect_error(creel_deff_cpue(list()), class = "creel_error")
  cal <- data.frame(date = as.Date("2024-01-01") + 0:3, day_type = "all")
  expect_error(creel_deff_cpue(creel_design(cal, date = date, strata = day_type)), class = "creel_error")
})
