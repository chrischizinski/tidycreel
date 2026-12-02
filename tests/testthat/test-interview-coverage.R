# check_interview_coverage() (GH #709).
#
# A catch total is counted effort x interview rate, and it is right only if the
# interviewed trips can represent the fishing the counts measured. The
# estimators check that across strata (#373, #691); nothing checked it within
# a stratum, so a morning-only interview plan on a lake with an evening bite
# passed every check while its rate described morning trips only.
#
# What these tests hold the function to:
# - it finds that gap, in both layers, and sizes it as a share of counted effort;
# - the plan layer can say "not interviewable" only from the plan, and says
#   NA -- never "covered" -- without it;
# - the data layer compares interviewed fishing TIME (Hoenig et al. 1997), not
#   the number of interviews;
# - anything it cannot see is NA: a block with no count, a stratum whose
#   interviews carry no clock time.

quiet <- function(expr) suppressWarnings(suppressMessages(expr))

# Ten-day calendar, four sampled days. Counts hourly 06:00-20:00 at the given
# density; every interviewed trip fishes [trip_hour, trip_hour + hours).
ic_design <- function(density = function(h) ifelse(h < 12, 10, 30),
                      count_hours = 6:20, trip_hours = c(6.5, 7, 8), hours = 3,
                      timed = TRUE) {
  cal <- data.frame(date = as.Date("2024-06-03") + 0:9, day_type = "weekday")
  days <- cal$date[c(1, 3, 6, 8)]
  counts <- data.frame(
    date = rep(days, each = length(count_hours)), day_type = "weekday",
    count_time = rep(sprintf("%02d:00", count_hours), length(days)),
    anglers = rep(density(count_hours), length(days))
  )
  start <- as.POSIXct(paste(rep(days, each = length(trip_hours)), "00:00"), tz = "UTC") +
    rep(trip_hours, length(days)) * 3600
  iv <- data.frame(
    date = rep(days, each = length(trip_hours)), day_type = "weekday",
    catch = 1, hours = hours, status = "complete",
    trip_start = start, interview_time = start + hours * 3600
  )
  d <- quiet(creel_design(cal, date = date, strata = day_type))
  d <- quiet(add_counts(d, counts, count_col = anglers, count_time_col = count_time))
  if (timed) {
    quiet(add_interviews(d, iv,
      catch = catch, effort = hours, trip_status = status,
      trip_start = trip_start, interview_time = interview_time
    ))
  } else {
    quiet(add_interviews(d, iv, catch = catch, effort = hours, trip_status = status, trip_duration = hours))
  }
}

block_row <- function(tbl, start) tbl[tbl$block_start == start, , drop = FALSE]

test_that("the blog's case: morning-only interviews leave the afternoon and evening as a data gap", {
  r <- check_interview_coverage(ic_design())
  d <- r$data
  # Trips fish 06:30-11:00 at the latest; every counted block from 11:00 on has
  # anglers and no interviewed fishing.
  expect_true(all(block_row(d, "11:00")$gap, block_row(d, "15:00")$gap, block_row(d, "20:00")$gap))
  expect_false(block_row(d, "08:00")$gap)
  # Its size: counted effort in those blocks over all counted effort. Hourly
  # counts, density 10 before noon and 30 after: 11:00 is 10, 12:00-20:00 is
  # 9 x 30, against 6 x 10 + 9 x 30.
  expect_equal(r$summary$effort_share_in_data_gaps, (10 + 9 * 30) / (6 * 10 + 9 * 30))
})

test_that("interviewed fishing is measured in hours fished in each block, not interviews", {
  d <- check_interview_coverage(ic_design(trip_hours = 6.5, hours = 3))$data
  # Four trips, each 06:30-09:30: half an hour in the 06:00 and 09:00 blocks.
  expect_equal(block_row(d, "06:00")$interviewed_hours, 4 * 0.5)
  expect_equal(block_row(d, "07:00")$interviewed_hours, 4 * 1)
  expect_equal(block_row(d, "09:00")$interviewed_hours, 4 * 0.5)
  # Each block is touched by all four trips; only the hours tell them apart.
  expect_identical(block_row(d, "06:00")$n_interviews, block_row(d, "07:00")$n_interviews)
  expect_equal(sum(d$interviewed_share, na.rm = TRUE), 1)
  expect_equal(block_row(d, "06:00")$interviewed_share, 0.5 / 3)
})

test_that("a morning-only interview plan makes the rest of the fishing day not interviewable", {
  r <- check_interview_coverage(
    ic_design(),
    periods = data.frame(start_time = "06:00", end_time = "12:00"),
    fishing_hours = c("06:00", "21:00")
  )
  p <- r$plan
  expect_true(block_row(p, "08:00")$interviewable)
  expect_false(block_row(p, "12:00")$interviewable)
  expect_false(block_row(p, "20:00")$interviewable)
  # Outside the fishing day there is no trip to cover: NA, not FALSE.
  expect_true(is.na(block_row(p, "23:00")$interviewable))
  expect_false(block_row(p, "23:00")$in_fishing_day)
  expect_equal(r$summary$fishing_hours_not_interviewable, 9)
  expect_equal(r$summary$effort_share_not_interviewable, (9 * 30) / (6 * 10 + 9 * 30))

  full <- check_interview_coverage(
    ic_design(),
    periods = data.frame(start_time = c("06:00", "13:30"), end_time = c("13:30", "21:00")),
    fishing_hours = c("06:00", "21:00")
  )
  expect_equal(full$summary$fishing_hours_not_interviewable, 0)
  expect_equal(full$summary$effort_share_not_interviewable, 0)
})

test_that("a survey whose interviews cover the day has no gaps", {
  r <- check_interview_coverage(ic_design(trip_hours = c(6, 9, 12, 15, 18), hours = 3))
  counted <- !is.na(r$data$mean_count)
  expect_false(any(r$data$gap[counted]))
  expect_equal(r$summary$effort_share_in_data_gaps, 0)
})

test_that("interviews with no clock time leave the data layer unknown, never covered", {
  r <- check_interview_coverage(ic_design(timed = FALSE))
  expect_identical(r$summary$n_no_clock_time, 12L)
  counted <- !is.na(r$data$mean_count)
  expect_true(all(is.na(r$data$gap[counted])))
  expect_true(is.na(r$summary$effort_share_in_data_gaps))
})

test_that("without periods and fishing hours the plan layer is NA, never covered", {
  r <- check_interview_coverage(ic_design())
  expect_true(all(is.na(r$plan$interviewable)))
  expect_true(is.na(r$summary$fishing_hours_not_interviewable))
  expect_true(is.na(r$summary$effort_share_not_interviewable))
  # One without the other is still no plan.
  r2 <- check_interview_coverage(ic_design(), periods = data.frame(start_time = "06:00", end_time = "12:00"))
  expect_true(all(is.na(r2$plan$interviewable)))
})

test_that("a block with no count has unknown effort: NA, not zero and not a gap", {
  d <- check_interview_coverage(ic_design(count_hours = c(8, 19)))$data
  nine <- block_row(d, "09:00")
  expect_true(is.na(nine$mean_count))
  expect_identical(nine$n_count_obs, 0L)
  expect_true(is.na(nine$gap))
  expect_true(is.na(nine$effort_share))
  # Shares are of counted effort only.
  expect_equal(sum(d$effort_share, na.rm = TRUE), 1)
  expect_true(block_row(d, "19:00")$gap)
})

test_that("a night creel's blocks run on the survey-day clock, past midnight", {
  cal <- data.frame(date = as.Date("2024-06-03") + 0:9, day_type = "weekday")
  days <- cal$date[c(1, 3, 6, 8)]
  # Counts at 20:00 and at 02:00 the next calendar morning, the same survey day.
  counts <- data.frame(
    day_type = "weekday",
    count_time = as.POSIXct(c(rbind(paste(days, "20:00"), paste(days + 1, "02:00"))), tz = "UTC"),
    anglers = rep(c(12, 20), length(days))
  )
  # Dated by calendar day, as a crew records them; the design maps each to its
  # survey day from day_start.
  counts$date <- as.Date(counts$count_time, tz = "UTC")
  start <- as.POSIXct(paste(days, "19:00"), tz = "UTC")
  iv <- data.frame(
    day_type = "weekday", catch = 1, hours = 3, status = "complete",
    trip_start = start, interview_time = start + 3 * 3600
  )
  iv$date <- as.Date(iv$interview_time, tz = "UTC")
  d <- quiet(creel_design(cal, date = date, strata = day_type, day_start = "12:00", tz = "UTC"))
  d <- quiet(add_counts(d, counts, count_col = anglers, count_time_col = count_time))
  d <- quiet(add_interviews(d, iv,
    catch = catch, effort = hours, trip_status = status,
    trip_start = trip_start, interview_time = interview_time
  ))
  r <- check_interview_coverage(
    d,
    periods = data.frame(start_time = "18:00", end_time = "23:00"),
    fishing_hours = c("18:00", "06:00")
  )
  # The survey day starts at 12:00, so its blocks start there.
  expect_identical(r$data$block_start[1], "12:00")
  expect_true(block_row(r$data, "02:00")$gap)
  expect_false(block_row(r$data, "20:00")$gap)
  expect_false(block_row(r$plan, "02:00")$interviewable)
  expect_true(block_row(r$plan, "02:00")$in_fishing_day)
  expect_equal(r$summary$fishing_hours_not_interviewable, 7)
})

test_that("a trip that began before the survey day is clipped at its start, not wrapped to its end", {
  # Started 23:00 the previous evening, interviewed 01:00: on a day design that
  # is one hour of fishing in the 00:00 block of the interview's day. Anchoring
  # on the start would put it at 23:00 and clip it to nothing.
  d <- ic_design(trip_hours = -1, hours = 2)
  r <- check_interview_coverage(d)
  expect_equal(block_row(r$data, "00:00")$interviewed_hours, 4 * 1)
  expect_equal(block_row(r$data, "23:00")$interviewed_hours, 0)
})

test_that("designs whose interviews cannot be timed against counts are refused", {
  d <- quiet(build_br_design_for_tests(n_sites = 3, n_days = 6, n_interviews = 30, seed = 1))
  expect_error(check_interview_coverage(d), class = "creel_error_coverage_unsupported")
  expect_error(check_interview_coverage(d), class = "creel_error")
  expect_error(check_interview_coverage(list()), class = "creel_error_invalid_input")
  expect_error(check_interview_coverage(ic_design(), block = 0), class = "creel_error_invalid_input")
})

test_that("plan inputs are checked, not guessed", {
  expect_error(
    check_interview_coverage(ic_design(), periods = data.frame(start_time = "6am", end_time = "12:00"), fishing_hours = c("06:00", "21:00")),
    class = "creel_error_coverage_input"
  )
  expect_error(
    check_interview_coverage(ic_design(), periods = data.frame(from = "06:00"), fishing_hours = c("06:00", "21:00")),
    class = "creel_error_coverage_input"
  )
  # A stratum the table does not cover is refused rather than assumed covered.
  expect_error(
    check_interview_coverage(
      ic_design(),
      periods = data.frame(day_type = "weekend", start_time = "06:00", end_time = "12:00"),
      fishing_hours = c("06:00", "21:00")
    ),
    class = "creel_error_coverage_input"
  )
})

test_that("the periods table generate_schedule() takes is accepted as it is", {
  per <- data.frame(
    period_id = 1:2, start_time = c("06:00", "14:00"), end_time = c("14:00", "21:00"), hours = c(8, 7)
  )
  r <- check_interview_coverage(ic_design(), periods = per, fishing_hours = c("06:00", "21:00"))
  expect_equal(r$summary$fishing_hours_not_interviewable, 0)
  expect_null(r$plan_by_date)
})

test_that("a misspelt stratum column is refused, not applied to every stratum", {
  expect_error(
    check_interview_coverage(
      ic_design(),
      periods = data.frame(daytype = "weekday", start_time = "06:00", end_time = "12:00"),
      fishing_hours = c("06:00", "21:00")
    ),
    class = "creel_error_coverage_input"
  )
  # The bare c(start, end) form is for fishing_hours only.
  expect_error(
    check_interview_coverage(ic_design(), periods = c("06:00", "12:00"), fishing_hours = c("06:00", "21:00")),
    class = "creel_error_coverage_input"
  )
})

test_that("a malformed plan input is refused even when the other is missing", {
  expect_error(
    check_interview_coverage(ic_design(), periods = data.frame(start_time = "6am", end_time = "12:00")),
    class = "creel_error_coverage_input"
  )
  expect_error(
    check_interview_coverage(ic_design(), fishing_hours = c("21:00", "06:00x")),
    class = "creel_error_coverage_input"
  )
})

test_that("a period touching a block only outside the fishing day covers nothing; edge blocks count in-day minutes", {
  # Fishing 06:00-21:30; a clerk only 21:30-23:00. The 21:00 block holds 30
  # minutes of fishing, none of it overlapped by the period.
  r <- check_interview_coverage(
    ic_design(),
    periods = data.frame(start_time = "21:30", end_time = "23:00"),
    fishing_hours = c("06:00", "21:30")
  )
  expect_false(block_row(r$plan, "21:00")$interviewable)
  expect_true(block_row(r$plan, "21:00")$in_fishing_day)
  # 15 whole hours plus the half hour of the 21:00 block, not 16.
  expect_equal(r$summary$fishing_hours_not_interviewable, 15.5)
})

test_that("use_trips: a block fished only by incomplete trips is a gap for the complete-trip rate", {
  d <- ic_design(trip_hours = c(6.5, 15), hours = 3)
  late <- as.numeric(format(d$interviews[[d$trip_start_col]], "%H")) >= 12
  d$interviews[[d$trip_status_col]][late] <- "incomplete"
  complete <- check_interview_coverage(d)
  all <- check_interview_coverage(d, use_trips = "all")
  expect_true(block_row(complete$data, "16:00")$gap)
  expect_false(block_row(all$data, "16:00")$gap)
  expect_identical(complete$summary$n_interviews, 4L)
  expect_identical(all$summary$n_interviews, 8L)
})

test_that("the printed report names both layers and says unknown, not covered", {
  out <- format(check_interview_coverage(ic_design(timed = FALSE)))
  expect_true(any(grepl("Data: unknown", out, fixed = TRUE)))
  expect_true(any(grepl("Plan: unknown hours", out, fixed = TRUE)))
  expect_true(any(grepl("12 interview(s) carry no clock time", out, fixed = TRUE)))
})

# Periods that vary by date (GH #712). daylight_shifts() gives each date its
# own shift times, so a block can be interviewable on some dates of a stratum
# and not on others. A trip on a date whose plan leaves its block uncovered had
# zero probability of selection; averaging over the dates would hide that.

ic_dates <- as.Date("2024-06-03") + 0:9 # ic_design()'s calendar

# AM 06:00-14:00 every date; PM 14:00 to `pm_end[d]`.
dated_periods <- function(pm_end) {
  data.frame(
    date = rep(ic_dates, each = 2), period_id = rep(1:2, 10),
    start_time = rep(c("06:00", "14:00"), 10),
    end_time = as.vector(rbind("14:00", pm_end))
  )
}

test_that("a block uncovered on some dates is not interviewable, with the share and the dates", {
  # The PM shift ends at 21:00 on the first five dates, 19:00 on the last five.
  r <- check_interview_coverage(
    ic_design(),
    periods = dated_periods(rep(c("21:00", "19:00"), each = 5)),
    fishing_hours = c("06:00", "21:00")
  )
  for (b in c("19:00", "20:00")) {
    expect_false(block_row(r$plan, b)$interviewable)
    expect_equal(block_row(r$plan, b)$share_dates_not_interviewable, 0.5)
  }
  expect_true(block_row(r$plan, "18:00")$interviewable)
  expect_equal(block_row(r$plan, "18:00")$share_dates_not_interviewable, 0)
  expect_identical(unique(r$plan$n_dates), 10L)
  # Which dates: the last five, and only those.
  by_date <- block_row(r$plan_by_date, "19:00")
  expect_identical(nrow(r$plan_by_date), 10L * 24L)
  expect_identical(by_date$date[by_date$interviewable %in% FALSE], ic_dates[6:10])
  # Two hours lost on half the dates: one hour per date on average.
  expect_equal(r$summary$fishing_hours_not_interviewable, 1)
  # Counted effort: 10 anglers x 6 morning blocks + 30 x 9 afternoon blocks =
  # 330 block-units; the 19:00 and 20:00 blocks hold 60, uncovered on half the
  # dates.
  expect_equal(r$summary$effort_share_not_interviewable, 30 / 330)
})

test_that("one uncovered date is enough: the gap is not averaged away", {
  r <- check_interview_coverage(
    ic_design(),
    periods = dated_periods(c(rep("21:00", 9), "20:00")),
    fishing_hours = c("06:00", "21:00")
  )
  expect_false(block_row(r$plan, "20:00")$interviewable)
  expect_equal(block_row(r$plan, "20:00")$share_dates_not_interviewable, 0.1)
  expect_equal(r$summary$fishing_hours_not_interviewable, 0.1)
})

test_that("a dated table with the same times every date reports what the undated table does", {
  fixed <- data.frame(period_id = 1:2, start_time = c("06:00", "14:00"), end_time = c("14:00", "19:00"))
  undated <- check_interview_coverage(ic_design(), periods = fixed, fishing_hours = c("06:00", "21:00"))
  dated <- check_interview_coverage(
    ic_design(),
    periods = dated_periods(rep("19:00", 10)), fishing_hours = c("06:00", "21:00")
  )
  expect_equal(dated$plan, undated$plan)
  expect_equal(dated$summary, undated$summary)
  expect_null(undated$plan_by_date)
  expect_false(is.null(dated$plan_by_date))
  # A dated table alone, with no fishing day, is still no plan: NA, not rows.
  alone <- check_interview_coverage(ic_design(), periods = dated_periods(rep("19:00", 10)))
  expect_null(alone$plan_by_date)
  expect_true(all(is.na(alone$plan$interviewable)))
})

test_that("fishing hours may vary by date too", {
  # Clerks 06:00-20:00 every day; anglers fish to 21:00 on the first three dates.
  fh <- data.frame(date = ic_dates, start_time = "06:00", end_time = rep(c("21:00", "20:00"), c(3, 7)))
  r <- check_interview_coverage(
    ic_design(),
    periods = data.frame(start_time = "06:00", end_time = "20:00"), fishing_hours = fh
  )
  expect_false(block_row(r$plan, "20:00")$interviewable)
  expect_true(block_row(r$plan, "20:00")$in_fishing_day)
  # Uncovered on every date it is fished: the share is of those dates, so its
  # counted effort (30 of 330 block-units) is not discounted by the dates the
  # block is outside the fishing day.
  expect_equal(block_row(r$plan, "20:00")$share_dates_not_interviewable, 1)
  expect_equal(r$summary$effort_share_not_interviewable, 30 / 330)
  # Hours: one hour on three of ten dates.
  expect_equal(r$summary$fishing_hours_not_interviewable, 0.3)
  # On the other dates the block is outside the fishing day, not covered.
  late <- block_row(r$plan_by_date, "20:00")
  expect_identical(late$in_fishing_day, rep(c(TRUE, FALSE), c(3, 7)))
  expect_identical(late$interviewable, rep(c(FALSE, NA), c(3, 7)))
})

test_that("a dated table must cover every calendar date; other dates are ignored", {
  per <- dated_periods(rep("21:00", 10))
  expect_error(
    check_interview_coverage(ic_design(), periods = per[per$date != ic_dates[4], ], fishing_hours = c("06:00", "21:00")),
    "2024-06-06",
    class = "creel_error_coverage_input"
  )
  extra <- rbind(per, data.frame(date = as.Date("2025-01-01"), period_id = 1, start_time = "06:00", end_time = "07:00"))
  expect_equal(
    check_interview_coverage(ic_design(), periods = extra, fishing_hours = c("06:00", "21:00"))$plan,
    check_interview_coverage(ic_design(), periods = per, fishing_hours = c("06:00", "21:00"))$plan
  )
  # Ignored means not checked either: a bad time on an unused date is no error.
  junk <- rbind(per, data.frame(date = as.Date("2025-01-01"), period_id = 1, start_time = "6am", end_time = "07:00"))
  expect_no_error(check_interview_coverage(ic_design(), periods = junk, fishing_hours = c("06:00", "21:00")))
  bad <- per
  bad$date[1] <- NA
  expect_error(
    check_interview_coverage(ic_design(), periods = bad, fishing_hours = c("06:00", "21:00")),
    class = "creel_error_coverage_input"
  )
})

test_that("daylight_shifts() output is accepted as it is", {
  shifts <- daylight_shifts(ic_dates, lat = 40.699, lon = -99.083, tz = "America/Chicago")
  r <- check_interview_coverage(ic_design(), periods = shifts, fishing_hours = c("05:00", "22:00"))
  expect_identical(nrow(r$plan_by_date), 10L * 24L)
  # Sunrise ~06:00 and sunset ~21:00 local: the 05:00 block is fished before
  # the AM shift starts on every date.
  expect_false(block_row(r$plan, "05:00")$interviewable)
  expect_equal(block_row(r$plan, "05:00")$share_dates_not_interviewable, 1)
})

# Two lakes surveyed on the same dates: strata share calendar dates.
ic_two_lakes <- function() {
  cal <- data.frame(date = rep(ic_dates, 2), day_type = "weekday", lake = rep(c("A", "B"), each = 10))
  days <- ic_dates[c(1, 3)]
  counts <- data.frame(
    date = rep(days, 2), day_type = "weekday", lake = rep(c("A", "B"), each = 2),
    count_time = "10:00", anglers = 5
  )
  start <- as.POSIXct(paste(rep(days, 2), "09:00"), tz = "UTC")
  iv <- data.frame(
    date = rep(days, 2), day_type = "weekday", lake = rep(c("A", "B"), each = 2),
    catch = 1, hours = 2, status = "complete", trip_start = start, interview_time = start + 7200
  )
  d <- quiet(creel_design(cal, date = date, strata = c(day_type, lake)))
  d <- quiet(add_counts(d, counts, count_col = anglers, count_time_col = count_time))
  quiet(add_interviews(d, iv,
    catch = catch, effort = hours, trip_status = status,
    trip_start = trip_start, interview_time = interview_time
  ))
}

test_that("a dated table missing a stratum names the stratum, not dates it does cover", {
  per <- data.frame(date = ic_dates, lake = "A", start_time = "06:00", end_time = "21:00")
  err <- expect_error(
    check_interview_coverage(ic_two_lakes(), periods = per, fishing_hours = c("06:00", "21:00")),
    class = "creel_error_coverage_input"
  )
  expect_match(conditionMessage(err), "no row for some strata")
  expect_match(conditionMessage(err), "weekday / B")
})

test_that("a date missing from two strata is one missing date, with both strata named", {
  per <- data.frame(date = ic_dates[-4], start_time = "06:00", end_time = "21:00")
  err <- expect_error(
    check_interview_coverage(ic_two_lakes(), periods = per, fishing_hours = c("06:00", "21:00")),
    class = "creel_error_coverage_input"
  )
  msg <- cli::ansi_strip(conditionMessage(err))
  expect_match(msg, "no row for 1 calendar date ")
  expect_match(msg, "weekday / A")
  expect_match(msg, "weekday / B")
})

test_that("a stratum named `date` stays a stratum and is not duplicated", {
  cal <- data.frame(survey_day = ic_dates, date = "june")
  counts <- data.frame(survey_day = ic_dates[1:2], date = "june", count_time = "10:00", anglers = 5)
  start <- as.POSIXct(paste(ic_dates[1:2], "09:00"), tz = "UTC")
  iv <- data.frame(
    survey_day = ic_dates[1:2], date = "june", catch = 1, hours = 2, status = "complete",
    trip_start = start, interview_time = start + 7200
  )
  d <- quiet(creel_design(cal, date = survey_day, strata = date))
  d <- quiet(add_counts(d, counts, count_col = anglers, count_time_col = count_time))
  d <- quiet(add_interviews(d, iv,
    catch = catch, effort = hours, trip_status = status,
    trip_start = trip_start, interview_time = interview_time
  ))
  r <- check_interview_coverage(
    d,
    periods = data.frame(date = "june", start_time = "06:00", end_time = "12:00"),
    fishing_hours = c("06:00", "21:00")
  )
  expect_identical(sum(names(r$plan) == "date"), 1L)
  expect_false(any(grepl("^date\\.", names(r$plan))))
  expect_identical(unique(r$plan$date), "june")
  expect_null(r$plan_by_date)
})

test_that("the printed plan hours say they are a per-date mean when the plan varies by date", {
  r <- check_interview_coverage(
    ic_design(),
    periods = dated_periods(rep(c("21:00", "19:00"), each = 5)), fishing_hours = c("06:00", "21:00")
  )
  expect_true(any(grepl("Plan: 1 h of the fishing day not interviewable per date, on average,", format(r), fixed = TRUE)))
  undated <- check_interview_coverage(
    ic_design(),
    periods = data.frame(start_time = "06:00", end_time = "19:00"), fishing_hours = c("06:00", "21:00")
  )
  expect_false(any(grepl("per date", format(undated), fixed = TRUE)))
})
