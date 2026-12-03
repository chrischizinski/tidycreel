# Compositions on the season scale (GH #696) ----
#
# A length or age distribution was built from the pooled interviews and scaled
# onto the INTERVIEWED catch. Every interview in the pool counted alike, so a
# stratum interviewed out of proportion to how much it was fished pulled the
# distribution toward its own fish: on the #696 fixture the mean length was
# 333.8 mm against a catch-weighted 419.2. Each stratum's measured composition
# is now scaled onto that stratum's season catch, E_h * Y_h / X_h, and the
# strata summed.
#
# The references below are computed by hand from the interview columns and
# estimate_effort(), not through the composition code.

# Weekdays are fished 100 h a day and interviewed 12 times; weekends 500 h and
# 3 times. Weekday fish are small (300 mm), weekend fish large (450 mm).
season_composition_design <- function(n_wd = 12L, n_we = 3L, measure_weekend = TRUE) {
  cal <- data.frame(date = as.Date("2024-05-01") + 0:41)
  cal$day_type <- ifelse(seq_len(42) %% 7 %in% c(0, 6), "weekend", "weekday")
  samp <- c(which(cal$day_type == "weekday")[1:10], which(cal$day_type == "weekend")[1:8])
  s <- cal[samp, ]
  we <- s$day_type == "weekend"
  counts <- data.frame(
    date = s$date, day_type = s$day_type,
    effort_hours = ifelse(we, 500, 100) + stats::rnorm(nrow(s), 0, 10)
  )
  m <- ifelse(we, n_we, n_wd)
  iv <- data.frame(date = rep(s$date, m), day_type = rep(s$day_type, m))
  iv$hours_fished <- round(stats::runif(nrow(iv), 1, 5), 2)
  iv$catch_kept <- stats::rpois(nrow(iv), 0.5 * iv$hours_fished)
  iv$catch_total <- iv$catch_kept
  iv$trip_status <- "complete"
  iv$interview_id <- seq_len(nrow(iv))
  k <- iv$catch_kept
  lens <- data.frame(
    interview_id = rep(iv$interview_id, k), species = "walleye",
    length_type = "harvest", day_type = rep(iv$day_type, k)
  )
  lens$length <- round(stats::rnorm(nrow(lens), ifelse(lens$day_type == "weekend", 450, 300), 30))
  if (!measure_weekend) lens <- lens[lens$day_type != "weekend", , drop = FALSE]
  lens$length <- as.character(lens$length)
  q <- function(x) suppressWarnings(suppressMessages(x))
  d <- creel_design(cal, date = date, strata = day_type) # nolint: object_usage_linter
  d <- q(add_counts(d, counts)) # nolint: object_usage_linter
  d <- q(add_interviews( # nolint: object_usage_linter
    d, iv,
    catch = catch_total, harvest = catch_kept, effort = hours_fished, trip_status = trip_status
  ))
  q(add_lengths( # nolint: object_usage_linter
    d, lens[, c("interview_id", "species", "length_type", "length")],
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type
  ))
}

# Each stratum's season harvest, T_h = E_h * Y_h / X_h, by hand.
hand_stratum_harvest <- function(d) {
  eff <- suppressWarnings(suppressMessages(estimate_effort(d, by = day_type)))$estimates # nolint: object_usage_linter
  iv <- d$interviews
  vapply(c("weekday", "weekend"), function(h) {
    i <- iv$day_type == h
    eff$estimate[eff$day_type == h] * sum(iv$catch_kept[i]) / sum(iv$hours_fished[i])
  }, numeric(1))
}

test_that("SEASON-01 (#696): mean length weights each stratum by its season catch", {
  withr::local_seed(6961)
  d <- season_composition_design()
  ld <- suppressWarnings(est_length_distribution(d, type = "harvest", bin_width = 1))
  ml <- est_mean_length(ld)

  # Bin midpoints of 1-mm bins: integer length + 0.5.
  lens <- d$lengths
  lens$day_type <- d$interviews$day_type[match(lens$interview_id, d$interviews$interview_id)]
  stratum_mean <- tapply(as.numeric(lens$length) + 0.5, lens$day_type, mean)
  t_h <- hand_stratum_harvest(d)
  catch_weighted <- sum(t_h * stratum_mean[names(t_h)]) / sum(t_h)
  pooled <- mean(as.numeric(lens$length) + 0.5)

  expect_equal(ml$mean_length, catch_weighted, tolerance = 1e-8)
  # The pooled interviews' mean -- what #310 reported -- is far below it: the
  # small weekday fish were interviewed four times as heavily.
  expect_gt(ml$mean_length - pooled, 30)
})

test_that("SEASON-02 (#696): the distribution sums to the harvest total", {
  withr::local_seed(6962)
  d <- season_composition_design()
  ld <- suppressWarnings(est_length_distribution(d, type = "harvest", bin_width = 10))
  tot <- suppressWarnings(suppressMessages(estimate_total_harvest(
    d,
    by = day_type, estimator = "ratio-of-means", use_trips = "complete"
  )))$estimates
  # Not the interviewed harvest: the season's, the figure the totals report.
  expect_equal(sum(ld$estimate), sum(tot$estimate), tolerance = 1e-8)
  expect_equal(sum(ld$estimate), sum(hand_stratum_harvest(d)), tolerance = 1e-8)
  expect_equal(attr(ld, "reported_total"), sum(ld$estimate), tolerance = 1e-8)
  expect_equal(attr(ld, "unmeasured_total")[[".all"]], 0)
})

test_that("SEASON-03 (#696): a stratum with catch but no measured fish is left out and named", {
  withr::local_seed(6963)
  d <- season_composition_design(measure_weekend = FALSE)
  expect_warning(
    ld <- est_length_distribution(d, type = "harvest", bin_width = 10),
    "weekend",
    class = "creel_warning_composition_unmeasured_strata"
  )
  t_h <- hand_stratum_harvest(d)
  # The weekend's fish have no measured composition: left out, not borrowed
  # from the weekdays and not counted as zero.
  expect_equal(sum(ld$estimate), t_h[["weekday"]], tolerance = 1e-8)
  expect_equal(attr(ld, "unmeasured_total")[[".all"]], t_h[["weekend"]], tolerance = 1e-8)
})

test_that("SEASON-04 (#696): a design without counts is refused, not scaled onto interviews", {
  withr::local_seed(6964)
  d <- season_composition_design()
  d$counts <- NULL
  expect_error(
    est_length_distribution(d, type = "harvest"),
    class = "creel_error_composition_needs_total"
  )
})

test_that("SEASON-05 (#696): the effort's uncertainty reaches the SEs", {
  withr::local_seed(6965)
  d <- season_composition_design()
  ld <- suppressWarnings(est_length_distribution(d, type = "harvest", bin_width = 50))
  # The same design with the counts' covariance switched off: the same point
  # estimates, so the difference in the total's variance is the effort term.
  local({
    testthat::local_mocked_bindings(
      effort_rows_vcov = function(effort, se_E) matrix(0, length(se_E), length(se_E))
    )
    ld0 <<- suppressWarnings(est_length_distribution(d, type = "harvest", bin_width = 50))
  })
  v <- sum(attr(ld, "bin_vcov")[[1]])
  v0 <- sum(attr(ld0, "bin_vcov")[[1]])
  eff <- suppressWarnings(suppressMessages(estimate_effort(d, by = day_type)))$estimates # nolint: object_usage_linter
  t_h <- hand_stratum_harvest(d)
  i <- match(names(t_h), eff$day_type)
  # d(total) / dE_h = T_h / E_h, strata independent.
  expect_gt(v, v0)
  expect_equal(v - v0, sum((t_h / eff$estimate[i])^2 * eff$se[i]^2), tolerance = 1e-8)
})

test_that("SEASON-06 (#696): a fished stratum with no complete trips is refused, not read as zero", {
  # Its catch rate is unknown. Skipping it would report its fish as none.
  withr::local_seed(6966)
  d <- season_composition_design(measure_weekend = FALSE)
  d$interviews$trip_status[d$interviews$day_type == "weekend"] <- "incomplete"
  expect_error(
    suppressWarnings(est_length_distribution(d, type = "harvest")),
    "weekend",
    class = "creel_error_composition_needs_total"
  )
})

test_that("SEASON-07 (#696): a sectioned design sums to the lake's harvest total", {
  # Each section's counts give its own effort; the cells are section x stratum.
  q <- function(x) suppressWarnings(suppressMessages(x))
  withr::local_seed(6967)
  d <- creel_design(example_sections_calendar, date = date, strata = day_type) # nolint: object_usage_linter
  d <- add_sections(d, data.frame(section = c("North", "Central", "South")), section_col = section) # nolint: object_usage_linter
  d <- q(add_counts(d, example_sections_counts)) # nolint: object_usage_linter
  iv <- example_sections_interviews
  iv$interview_id <- seq_len(nrow(iv))
  d <- q(add_interviews( # nolint: object_usage_linter
    d, iv,
    catch = catch_total, harvest = catch_kept, effort = hours_fished,
    trip_status = trip_status, trip_duration = trip_duration, n_anglers = 1
  ))
  k <- iv$catch_kept
  lens <- data.frame(
    interview_id = rep(iv$interview_id, k), species = "walleye", length_type = "harvest",
    length = as.character(round(stats::rnorm(sum(k), 400, 40)))
  )
  d <- q(add_lengths( # nolint: object_usage_linter
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type
  ))
  ld <- q(est_length_distribution(d, type = "harvest", bin_width = 50))
  tot <- q(estimate_total_harvest(d, estimator = "ratio-of-means", use_trips = "complete"))$estimates
  expect_equal(sum(ld$estimate), tot$estimate[tot$section == ".lake_total"], tolerance = 1e-8)
})

test_that("SEASON-08 (#696): bus-route designs are refused by name", {
  withr::local_seed(6968)
  d <- season_composition_design()
  d$design_type <- "bus_route"
  expect_error(
    est_length_distribution(d, type = "harvest"),
    "bus_route",
    class = "creel_error_composition_needs_total"
  )
})

test_that("SEASON-09 (#696): a party-hour rate meeting angler effort warns, as the totals do", {
  withr::local_seed(6969)
  d <- season_composition_design()
  expect_warning(
    est_length_distribution(d, type = "harvest"),
    "party",
    class = "creel_warning_unit_mismatch"
  )
})

test_that("SEASON-10 (#696): a stratum the group never uses cannot poison its SEs", {
  # The weekend measured nothing and is left out; an unknown effort SE there
  # must not turn every weekday SE into NA.
  withr::local_seed(6970)
  d <- season_composition_design(measure_weekend = FALSE)
  testthat::local_mocked_bindings(
    effort_rows_vcov = function(effort, se_E) {
      v <- diag(se_E^2, nrow = length(se_E))
      v[effort$estimates$day_type == "weekend", ] <- NA
      v[, effort$estimates$day_type == "weekend"] <- NA
      v
    }
  )
  ld <- suppressWarnings(est_length_distribution(d, type = "harvest", bin_width = 50))
  expect_true(all(is.finite(ld$se)))
})
