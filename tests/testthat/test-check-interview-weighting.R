# GH #698: every interview in a stratum gets the same weight, so the rate is a
# ratio of totals only if interviews are self-weighting within the day. A fixed
# number of interviews a day, with lower rates on crowded days, biases it.

# One stratum, `n_days` sampled days with 10-150 trips each. Busy days (> 80
# trips) fish at 0.2 fish/hour, quiet days at 0.6. `per_day` gives each day's
# number of interviews from its trips.
weighting_season <- function(per_day, n_days = 15L, busy_rate = 0.2) {
  trips <- sample(10:150, n_days, replace = TRUE)
  cal <- data.frame(date = as.Date("2024-05-01") + seq_len(n_days) - 1L, day_type = "all")
  counts <- data.frame(date = cal$date, day_type = "all", anglers = trips)
  m <- per_day(trips)
  rate <- ifelse(trips > 80, busy_rate, 0.6)
  iv <- data.frame(
    date = rep(cal$date, m),
    hours_fished = round(stats::runif(sum(m), 1, 5), 2)
  )
  iv$catch_total <- stats::rpois(nrow(iv), rep(rate, m) * iv$hours_fished)
  iv$trip_status <- "complete"
  d <- creel_design(cal, date = date, strata = day_type) # nolint: object_usage_linter
  d <- suppressWarnings(suppressMessages(add_counts(d, counts))) # nolint: object_usage_linter
  suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    d, iv,
    catch = catch_total, effort = hours_fished, trip_status = trip_status
  )))
}

test_that("fixed interviews a day with a crowding-related rate are flagged (GH #698)", {
  withr::local_seed(6981)
  d <- weighting_season(function(trips) rep(10L, length(trips)))
  expect_warning(
    res <- check_interview_weighting(d),
    class = "creel_warning_interview_weighting"
  )
  expect_true(res$flagged)
  expect_gt(res$cv_fraction, 0.5)
  # Busy days are under-interviewed and fish worse, so the equal-weight rate
  # is too high.
  expect_gt(res$relative_difference, 0.1)
  # Both conditions are needed: with the evenness threshold above the
  # stratum's CV, the same difference is not flagged.
  res2 <- check_interview_weighting(d, cv_threshold = res$cv_fraction + 0.1, warn = FALSE)
  expect_false(res2$flagged)
  # And with the SE threshold above the difference, neither.
  z <- abs(res$rate - res$rate_weighted) / res$difference_se
  expect_false(check_interview_weighting(d, z_threshold = z + 0.1, warn = FALSE)$flagged)
})

test_that("interviews proportional to anglers are not flagged (GH #698)", {
  withr::local_seed(6982)
  d <- weighting_season(function(trips) pmax(1L, round(trips / 8)))
  expect_no_warning(res <- check_interview_weighting(d))
  expect_false(res$flagged)
  expect_lt(res$cv_fraction, 0.5)
})

test_that("uneven interviews without a crowding effect are not flagged (GH #698)", {
  # Either condition alone gives about no bias: the rate is the same every day.
  withr::local_seed(6983)
  d <- weighting_season(function(trips) rep(10L, length(trips)), busy_rate = 0.6)
  expect_no_warning(res <- check_interview_weighting(d))
  expect_false(res$flagged)
  expect_gt(res$cv_fraction, 0.5)
})

test_that("the two rates are computed as documented", {
  withr::local_seed(6984)
  d <- weighting_season(function(trips) rep(10L, length(trips)))
  res <- check_interview_weighting(d, warn = FALSE)
  iv <- d$interviews
  by_day <- split(iv, as.character(iv$date))
  cs <- vapply(by_day, function(x) sum(x$catch_total), numeric(1))
  es <- vapply(by_day, function(x) sum(x$hours_fished), numeric(1))
  m <- vapply(by_day, nrow, integer(1))
  big_m <- d$counts$anglers[match(names(by_day), as.character(d$counts$date))]
  expect_equal(res$rate, sum(cs) / sum(es))
  expect_equal(res$rate_weighted, sum(big_m / m * cs) / sum(big_m / m * es))
  expect_identical(res$n_days, 15L)
  expect_identical(res$n_interviews, 150L)
})

test_that("days with interviews but no counts are left out and counted", {
  withr::local_seed(6985)
  d <- weighting_season(function(trips) rep(10L, length(trips)))
  d$counts <- d$counts[-(1:3), , drop = FALSE]
  res <- check_interview_weighting(d, warn = FALSE)
  expect_identical(res$n_days, 12L)
  expect_identical(res$n_days_uncounted, 3L)
})

test_that("check_interview_weighting() refuses a design it cannot check", {
  expect_error(check_interview_weighting(list()), class = "creel_error")
  cal <- data.frame(date = as.Date("2024-05-01") + 0:3, day_type = "all")
  expect_error(
    check_interview_weighting(creel_design(cal, date = date, strata = day_type)),
    class = "creel_error"
  )
})

test_that("interviews dated in their own column are matched to counts", {
  # add_interviews(date_col =) may name the interview date apart from the
  # calendar's; the check must read the interviews' column.
  withr::local_seed(6986)
  d <- weighting_season(function(trips) rep(10L, length(trips)))
  iv <- d$interviews
  names(iv)[names(iv) == "date"] <- "visit_date"
  iv <- iv[, c("visit_date", "hours_fished", "catch_total", "trip_status")]
  d2 <- creel_design(d$calendar, date = date, strata = day_type) # nolint: object_usage_linter
  d2 <- suppressWarnings(suppressMessages(add_counts(d2, d$counts))) # nolint: object_usage_linter
  d2 <- suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    d2, iv,
    catch = catch_total, effort = hours_fished, trip_status = trip_status,
    date_col = "visit_date"
  )))
  a <- check_interview_weighting(d, warn = FALSE)
  b <- check_interview_weighting(d2, warn = FALSE)
  expect_equal(b$rate_weighted, a$rate_weighted)
  expect_identical(b$n_days, 15L)
})

test_that("strata sharing a date are compared with their own counts", {
  # Two sites surveyed on the same days: each site's interviews are weighted
  # by that site's count, not the day's pooled count.
  withr::local_seed(6987)
  days <- as.Date("2024-05-01") + 0:11
  cal <- data.frame(date = rep(days, 2), site = rep(c("a", "b"), each = 12))
  cnt_a <- sample(10:150, 12)
  counts <- data.frame(date = rep(days, 2), site = rep(c("a", "b"), each = 12), anglers = c(cnt_a, rep(50, 12)))
  iv <- data.frame(date = rep(days, 2 * 10), site = rep(rep(c("a", "b"), each = 12), 10))
  iv$hours_fished <- round(stats::runif(nrow(iv), 1, 5), 2)
  iv$catch_total <- stats::rpois(nrow(iv), iv$hours_fished)
  iv$trip_status <- "complete"
  d <- creel_design(cal, date = date, strata = site) # nolint: object_usage_linter
  d <- suppressWarnings(suppressMessages(add_counts(d, counts))) # nolint: object_usage_linter
  d <- suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    d, iv,
    catch = catch_total, effort = hours_fished, trip_status = trip_status
  )))
  res <- check_interview_weighting(d, warn = FALSE)
  b <- res[res$site == "b", ]
  # Site b's count is the same every day, so its weights are equal: the two
  # rates agree. Pooling site a's counts in would make them differ.
  expect_equal(b$rate_weighted, b$rate)
  expect_equal(b$cv_fraction, 0)
})

test_that("a zero weighted rate gives NA, not NaN, for the relative difference", {
  withr::local_seed(6988)
  d <- weighting_season(function(trips) rep(10L, length(trips)))
  d$interviews$catch_total <- 0L
  res <- check_interview_weighting(d, warn = FALSE)
  expect_identical(res$relative_difference, NA_real_)
})
