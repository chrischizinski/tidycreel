# GH #697: a rate group pools its strata's interviews with equal weights. That
# is the user's declaration that the strata share one rate. When they do not,
# and were interviewed out of proportion to their effort, the pooled rate leans
# toward the heavily interviewed strata. The total then warns.

# Strata month x day_type; groups pool the two day types within a month.
# Weekends are fished 5x as hard as weekdays; `n_we` and `n_wd` are interviews
# per weekend and weekday day, `rate_we` and `rate_wd` the fish per hour.
het_design <- function(n_we, n_wd, rate_we, rate_wd) {
  cal <- data.frame(date = as.Date("2024-06-01") + 0:39)
  cal$month <- ifelse(cal$date < as.Date("2024-06-21"), "jun", "jul")
  cal$day_type <- rep(rep(c("weekday", "weekend"), each = 10), 2)
  samp <- cal[c(1:6, 11:16, 21:26, 31:36), ]
  we <- samp$day_type == "weekend"
  counts <- data.frame(samp[c("date", "month", "day_type")], effort_hours = ifelse(we, 500, 100))
  n_per <- ifelse(we, n_we, n_wd)
  rate <- ifelse(we, rate_we, rate_wd)
  iv <- do.call(rbind, lapply(seq_len(nrow(samp)), function(i) {
    data.frame(
      date = samp$date[i], hours_fished = 3,
      catch_total = stats::rpois(n_per[i], rate[i] * 3)
    )
  }))
  iv$trip_status <- "complete"
  d <- creel_design(cal, date = date, strata = c(month, day_type)) # nolint: object_usage_linter
  d <- suppressWarnings(suppressMessages(add_counts(d, counts))) # nolint: object_usage_linter
  suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    d, iv,
    catch = catch_total, effort = hours_fished, trip_status = trip_status
  )))
}

het_groups <- data.frame(
  month = c("jun", "jun", "jul", "jul"),
  day_type = c("weekday", "weekend", "weekday", "weekend"),
  rate_group = c("jun", "jun", "jul", "jul")
)

# The total's warnings of one class, every other condition muffled.
het_warnings <- function(d) {
  got <- character(0)
  withCallingHandlers(
    suppressMessages(estimate_total_catch(d, rate_groups = het_groups)),
    creel_warning_rate_group_heterogeneous = function(w) {
      got <<- c(got, conditionMessage(w))
      invokeRestart("muffleWarning")
    },
    warning = function(w) invokeRestart("muffleWarning")
  )
  got
}

test_that("strata with different rates, interviewed out of proportion, warn (GH #697)", {
  withr::local_seed(6971)
  d <- het_design(n_we = 2L, n_wd = 10L, rate_we = 2.0, rate_wd = 0.5)
  msg <- het_warnings(d)
  expect_length(msg, 1L)
  expect_match(msg, "jun")
  expect_match(msg, "jul")
  # The estimate itself is unchanged: the warning is a screen.
  q <- function(x) suppressWarnings(suppressMessages(x))
  a <- q(estimate_total_catch(d, rate_groups = het_groups))$estimates$estimate
  expect_true(is.finite(a))
})

test_that("strata sharing one rate do not warn, however unevenly interviewed (GH #697)", {
  withr::local_seed(6972)
  d <- het_design(n_we = 2L, n_wd = 10L, rate_we = 1.0, rate_wd = 1.0)
  expect_length(het_warnings(d), 0L)
})

test_that("different rates interviewed in proportion to effort do not warn (GH #697)", {
  # Then the interview-weighted rate is the effort-weighted one: no bias.
  withr::local_seed(6973)
  d <- het_design(n_we = 10L, n_wd = 2L, rate_we = 2.0, rate_wd = 0.5)
  expect_length(het_warnings(d), 0L)
})

test_that("both conditions are needed to warn (GH #697)", {
  withr::local_seed(6971)
  d <- het_design(n_we = 2L, n_wd = 10L, rate_we = 2.0, rate_wd = 0.5)
  spec <- resolve_rate_groups(d, het_groups) # nolint: object_usage_linter
  d <- attach_rate_groups(d, spec) # nolint: object_usage_linter
  screen <- function(...) {
    warn_rate_group_heterogeneity(d, "catch", "sampled_days", ...) # nolint: object_usage_linter
  }
  expect_warning(screen(), class = "creel_warning_rate_group_heterogeneous")
  # Rates that differ, but a shift within tolerance: no warning.
  expect_no_warning(screen(rel_tol = 10))
  # A shift, but rates not found to differ at this alpha: no warning.
  expect_no_warning(screen(alpha = 1e-300))
})

test_that("a stratum that caught nothing still enters the test (GH #697)", {
  # Its days-as-clusters variance about its own rate of 0 is 0; about the
  # common rate it is not, so the stratum is tested rather than dropped.
  withr::local_seed(6974)
  d <- het_design(n_we = 2L, n_wd = 10L, rate_we = 2.0, rate_wd = 0)
  expect_length(het_warnings(d), 1L)
})

test_that("the screen leaves the random number stream alone (GH #697)", {
  # Effort is a point estimate here; drawing bootstrap replicates for it would
  # change the total's own bootstrap SE under a fixed seed.
  withr::local_seed(6971)
  d <- het_design(n_we = 2L, n_wd = 10L, rate_we = 2.0, rate_wd = 0.5)
  d <- attach_rate_groups(d, resolve_rate_groups(d, het_groups)) # nolint: object_usage_linter
  set.seed(1)
  before <- .Random.seed
  suppressWarnings(warn_rate_group_heterogeneity(d, "catch", "sampled_days")) # nolint: object_usage_linter
  expect_identical(.Random.seed, before)
})

test_that("release is screened on the catch table's released fish (GH #697)", {
  # The interviews record no release (catch = harvest); the catch table
  # records released fish at rates that differ by day type. The release
  # total reads the catch table, so the screen must too.
  withr::local_seed(6975)
  d <- het_design(n_we = 2L, n_wd = 10L, rate_we = 2.0, rate_wd = 0.5)
  iv <- d$interviews
  iv$interview_id <- seq_len(nrow(iv))
  rate <- ifelse(iv$day_type == "weekend", 2.0, 0.5)
  rel <- stats::rpois(nrow(iv), rate * iv$hours_fished)
  catch_tbl <- data.frame(
    interview_id = iv$interview_id, species = "walleye",
    count = rel, catch_type = "released"
  )
  iv$harvest <- iv$catch_total
  iv <- iv[, c("date", "interview_id", "hours_fished", "catch_total", "harvest", "trip_status")]
  d2 <- creel_design(d$calendar, date = date, strata = c(month, day_type)) # nolint: object_usage_linter
  d2 <- suppressWarnings(suppressMessages(add_counts(d2, d$counts))) # nolint: object_usage_linter
  d2 <- suppressWarnings(suppressMessages(add_interviews( # nolint: object_usage_linter
    d2, iv,
    catch = catch_total, harvest = harvest, effort = hours_fished, trip_status = trip_status
  )))
  d2 <- suppressWarnings(suppressMessages(add_catch( # nolint: object_usage_linter
    d2, catch_tbl,
    catch_uid = interview_id, interview_uid = interview_id,
    species = species, count = count, catch_type = catch_type
  )))
  d2 <- attach_rate_groups(d2, resolve_rate_groups(d2, het_groups)) # nolint: object_usage_linter
  expect_warning(
    warn_rate_group_heterogeneity(d2, "release", "sampled_days"), # nolint: object_usage_linter
    "estimate_total_release",
    class = "creel_warning_rate_group_heterogeneous"
  )
})
