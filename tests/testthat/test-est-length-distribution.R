# Tests for est_length_distribution() in R/creel-estimates-length.R

# Fixtures ----

make_design_with_lengths_for_est <- function() {
  # nolint: object_length_linter
  data(example_calendar, package = "tidycreel")
  data(example_interviews, package = "tidycreel")
  data(example_lengths, package = "tidycreel")
  data(example_catch, package = "tidycreel")

  d <- suppressWarnings(
    add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)) # nolint: object_usage_linter
  )
  d <- suppressWarnings(add_interviews(
    d,
    example_interviews, # nolint: object_usage_linter
    catch = catch_total, # nolint: object_usage_linter
    effort = hours_fished, # nolint: object_usage_linter
    harvest = catch_kept, # nolint: object_usage_linter
    trip_status = trip_status # nolint: object_usage_linter
  ))
  # #310: the distribution is now rescaled onto the REPORTED catch, so a
  # species grouping needs that species' own total. Only add_catch() supplies
  # it -- the interview-level column is not species-resolved.
  d <- suppressWarnings(add_catch(
    d,
    example_catch, # nolint: object_usage_linter
    catch_uid = interview_id, # nolint: object_usage_linter
    interview_uid = interview_id, # nolint: object_usage_linter
    species = species, # nolint: object_usage_linter
    count = count, # nolint: object_usage_linter
    catch_type = catch_type # nolint: object_usage_linter
  ))
  add_lengths(
    d,
    example_lengths, # nolint: object_usage_linter
    length_uid = interview_id, # nolint: object_usage_linter
    interview_uid = interview_id, # nolint: object_usage_linter
    species = species, # nolint: object_usage_linter
    length = length, # nolint: object_usage_linter
    length_type = length_type, # nolint: object_usage_linter
    count = count, # nolint: object_usage_linter
    release_format = "binned"
  )
}

make_design_no_lengths_for_est <- function() {
  # nolint: object_length_linter
  data(example_calendar, package = "tidycreel")
  data(example_interviews, package = "tidycreel")

  d <- suppressWarnings(
    add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)) # nolint: object_usage_linter
  )
  suppressWarnings(add_interviews(
    d,
    example_interviews, # nolint: object_usage_linter
    catch = catch_total, # nolint: object_usage_linter
    effort = hours_fished, # nolint: object_usage_linter
    harvest = catch_kept, # nolint: object_usage_linter
    trip_status = trip_status # nolint: object_usage_linter
  ))
}

# Guard tests ----

test_that("est_length_distribution() errors when design is not creel_design", {
  expect_error(
    est_length_distribution(list()),
    "must be a"
  )
})

test_that("est_length_distribution() errors when no lengths attached", {
  expect_error(
    est_length_distribution(make_design_no_lengths_for_est()),
    "No length data found"
  )
})

test_that("est_length_distribution() errors when bin_width is not positive", {
  d <- make_design_with_lengths_for_est()
  expect_error(est_length_distribution(d, bin_width = 0), "positive")
  expect_error(est_length_distribution(d, bin_width = -10), "positive")
  expect_error(est_length_distribution(d, bin_width = "25"), "positive")
})

test_that("est_length_distribution() errors on missing length_col", {
  d <- make_design_with_lengths_for_est()
  expect_error(
    est_length_distribution(d, length_col = "length_mm"),
    "not found"
  )
})

# Output structure tests ----

test_that("est_length_distribution() returns classed data.frame", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d)
  expect_s3_class(result, "creel_length_distribution")
  expect_s3_class(result, "data.frame")
})

test_that("est_length_distribution() returns expected columns", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "catch")
  expect_true(all(
    c(
      "length_bin",
      "bin_lower",
      "bin_upper",
      "estimate",
      "se",
      "ci_lower",
      "ci_upper",
      "percent",
      "cumulative_percent",
      "n"
    ) %in%
      names(result)
  ))
})

test_that("est_length_distribution() length_bin is ordered", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "harvest")
  expect_true(is.ordered(result[["length_bin"]]))
})

test_that("est_length_distribution() stores metadata attrs", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "release", bin_width = 25)
  expect_equal(attr(result, "type"), "release")
  expect_equal(attr(result, "bin_width"), 25)
  expect_equal(attr(result, "variance_method"), "taylor")
})

# Estimation behavior tests ----

test_that("ungrouped catch estimate sums to expected total fish count for example data", {
  # #310: the totals describe the REPORTED catch, not the measured subsample.
  # Pinned against the design's own reported total rather than a constant, so
  # the test states the two-phase identity instead of restating an output.
  # Before #310 this summed to 37 -- the number of measured fish.
  d <- make_design_with_lengths_for_est()
  result <- suppressWarnings(est_length_distribution(d, type = "catch"))
  # GH #696: the season's catch, each stratum's effort times its rate, not the
  # interviewed catch (127). Strata that caught fish but measured none are
  # left out and reported.
  season <- season_catch_total(d, d$interviews[[d$catch_col]])
  expect_equal(composition_covered(result), season, tolerance = 1e-8)
  expect_gt(season, 127)
})

test_that("ungrouped harvest estimate sums to expected total harvest fish count", {
  # Before #310 this summed to 14, the measured harvest fish.
  d <- make_design_with_lengths_for_est()
  result <- suppressWarnings(est_length_distribution(d, type = "harvest"))
  season <- season_catch_total(d, d$interviews[[d$harvest_col]])
  expect_equal(composition_covered(result), season, tolerance = 1e-8)
  # Both day types measured harvested fish, so nothing is left out.
  expect_equal(sum(result[["estimate"]]), season, tolerance = 1e-8)
})

test_that("ungrouped release estimate sums to expected expanded release fish count", {
  # Release has no interview column; the catch model implies it as
  # caught - harvested. Before #310 this summed to 23, the measured releases.
  d <- make_design_with_lengths_for_est()
  result <- suppressWarnings(est_length_distribution(d, type = "release"))
  season <- season_catch_total(
    d,
    d$interviews[[d$catch_col]] - d$interviews[[d$harvest_col]]
  )
  expect_equal(composition_covered(result), season, tolerance = 1e-8)
  # No weekend release was measured: its releases are left out, not zero.
  expect_gt(attr(result, "unmeasured_total")[[".all"]], 0)
})

test_that("grouped species estimate returns expected species totals", {
  d <- make_design_with_lengths_for_est()
  # A species group can only be scaled by that species' own reported total,
  # which lives in the catch table -- the interview column is not
  # species-resolved. Pinned against that table directly.
  result <- suppressWarnings(est_length_distribution(d, type = "catch", by = species)) # nolint: object_usage_linter
  for (sp in unique(result[[d$catch_species_col]])) {
    expect_equal(
      composition_covered(result, result[["species"]] == sp, sp),
      season_catch_total(d, species_reported_vector(d, sp, "catch")),
      tolerance = 1e-8
    )
  }
  caught <- d[["catch"]][d[["catch"]][[d$catch_type_col]] == "caught", , drop = FALSE]
  reported <- tapply(caught[[d$catch_count_col]], caught[[d$catch_species_col]], sum)
  # Before #310 these were the measured counts: walleye 13, bass 13, panfish 11.
  # 33 until #569 gave every example interview catch rows.
  expect_equal(as.numeric(reported[["walleye"]]), 36)
})

test_that("grouped output includes by variable and keeps percent near 100 within group", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "catch", by = species, bin_width = 25) # nolint: object_usage_linter
  expect_true("species" %in% names(result))
  for (sp in unique(result$species)) {
    sub <- result[result$species == sp, ]
    expect_equal(sum(sub$percent), 100, tolerance = 0.1)
  }
})

test_that("cumulative_percent is non-decreasing within species", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "harvest", by = species, bin_width = 25) # nolint: object_usage_linter
  for (sp in unique(result$species)) {
    sub <- result[result$species == sp, ]
    diffs <- diff(sub$cumulative_percent)
    expect_true(all(diffs >= -1e-10))
  }
})

test_that("standard errors are non-negative", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "catch", by = species) # nolint: object_usage_linter
  expect_true(all(result$se >= 0))
})

# autoplot tests ----

skip_if_not_installed("ggplot2")

test_that("autoplot() returns a ggplot object for ungrouped length distribution", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "catch", bin_width = 25)
  p <- ggplot2::autoplot(result)
  expect_s3_class(p, "ggplot")
})

test_that("autoplot() returns a ggplot object for grouped length distribution", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "catch", by = species, bin_width = 25) # nolint: object_usage_linter
  p <- ggplot2::autoplot(result)
  expect_s3_class(p, "ggplot")
})

test_that("autoplot() renders without error for length distribution", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "harvest", by = species, bin_width = 25) # nolint: object_usage_linter
  p <- ggplot2::autoplot(result)
  expect_no_error(ggplot2::ggplot_build(p))
})

test_that("autoplot() uses histogram-style columns for length distribution", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "catch", bin_width = 25)
  p <- ggplot2::autoplot(result)
  built <- ggplot2::ggplot_build(p)
  expect_true("xmin" %in% names(built$data[[1L]]))
  expect_true("xmax" %in% names(built$data[[1L]]))
})

test_that("autoplot() accepts a title argument for length distribution", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "release", bin_width = 25)
  p <- ggplot2::autoplot(result, title = "Release Size Structure")
  expect_equal(p$labels$title, "Release Size Structure")
})

test_that("autoplot() accepts theme = 'creel' for length distribution", {
  d <- make_design_with_lengths_for_est()
  result <- est_length_distribution(d, type = "catch", by = species, bin_width = 25) # nolint: object_usage_linter
  p <- ggplot2::autoplot(result, theme = "creel")
  expect_s3_class(p, "ggplot")
  expect_no_error(ggplot2::ggplot_build(p))
})

# Percent accumulation and the meaning of n (GH #313) ---------------------------
#
# `cumulative_percent` used to be `cumsum()` of the already-rounded `percent`
# column, so each bin's rounding error was carried into every later bin and the
# final entry drifted off 100 -- 99.9 on this fixture. The existing coverage
# asserted `sum(percent)` to `tolerance = 0.1`, which is wider than the drift it
# was meant to catch, so the defect sat under a green test.

test_that("EST-LD-13 (#313): cumulative_percent accumulates unrounded shares", {
  d <- suppressWarnings(suppressMessages(make_design_with_lengths_for_est()))
  result <- suppressWarnings(
    est_length_distribution(d, type = "catch", by = species, bin_width = 25)
  )

  for (sp in unique(result$species)) {
    sub <- result[result$species == sp, , drop = FALSE]

    # The share of a group's own total must reach 100 exactly, not approximately.
    expect_identical(sub$cumulative_percent[nrow(sub)], 100)

    # And it must be non-decreasing, since it is a cumulative share.
    expect_true(all(diff(sub$cumulative_percent) >= 0))
  }
})

test_that("EST-LD-14 (#313): accumulating the rounded column would drift off 100", {
  d <- suppressWarnings(suppressMessages(make_design_with_lengths_for_est()))
  result <- suppressWarnings(
    est_length_distribution(d, type = "harvest", bin_width = 25)
  )

  # This is the mutant the fix kills, pinned explicitly: on this fixture the old
  # implementation's value and the new one differ, so a revert cannot pass. If a
  # future fixture makes these equal the test is no longer discriminating and
  # should be re-pointed at one where they are not.
  old_behaviour <- cumsum(result$percent)
  expect_false(
    isTRUE(all.equal(old_behaviour[length(old_behaviour)], 100))
  )
  expect_identical(result$cumulative_percent[nrow(result)], 100)
})

test_that("EST-LD-15 (#313): n counts interviews with a measured fish, not fish", {
  d <- suppressWarnings(suppressMessages(make_design_with_lengths_for_est()))
  result <- suppressWarnings(
    est_length_distribution(d, type = "harvest", bin_width = 25)
  )

  # `n` is documented as the number of interviews contributing at least one
  # measured fish to the group. Two consequences a reader relies on: it is
  # constant across the group's bins, and it is not the fish count.
  expect_identical(length(unique(result$n)), 1L)

  lengths_data <- d$lengths
  harvest_rows <- lengths_data[lengths_data[[d$lengths_type_col]] == "harvest", , drop = FALSE]
  n_interviews <- length(unique(harvest_rows[[d$lengths_interview_uid_col]]))
  expect_identical(unique(result$n), n_interviews)

  # The distinction that makes the column worth documenting: more fish were
  # measured than there were interviews to measure them in.
  expect_gt(nrow(harvest_rows), n_interviews)
})

# Two-phase rescaling onto the reported catch (GH #310) -------------------------
#
# Lengths are measured on a SUBSAMPLE of the catch. Expanding that subsample
# through the interview design estimated "total fish that happened to get
# measured" -- 14 against a reported harvest of 77 on this fixture -- and
# est_biomass() then called the result total biomass. The estimator is now
# two-phase: bin proportion among measured fish, scaled by the design-estimated
# reported total.

test_that("EST-LD-16 (#310): measuring each fish twice does not change the totals", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")
  data("example_catch", package = "tidycreel")

  build <- function(lengths_df) {
    d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
    d <- suppressWarnings(suppressMessages(add_interviews(
      d, example_interviews,
      catch = catch_total, effort = hours_fished,
      harvest = catch_kept, trip_status = trip_status
    )))
    d <- suppressWarnings(add_catch(
      d, example_catch,
      catch_uid = interview_id, interview_uid = interview_id,
      species = species, count = count, catch_type = catch_type
    ))
    suppressWarnings(add_lengths(
      d, lengths_df,
      length_uid = interview_id, interview_uid = interview_id,
      species = species, length = length, length_type = length_type,
      count = count, release_format = "binned"
    ))
  }

  # The sampling design, the interview weights and the true harvest are all
  # identical between these two. ONLY the measurement effort differs.
  once <- build(example_lengths)
  twice <- build(example_lengths[rep(seq_len(nrow(example_lengths)), 2), ])

  ld1 <- suppressWarnings(est_length_distribution(once, type = "harvest", bin_width = 25))
  ld2 <- suppressWarnings(est_length_distribution(twice, type = "harvest", bin_width = 25))

  # This is the whole point of #310. Before the fix these doubled -- and
  # est_biomass() doubled with them, reporting twice the fish because someone
  # measured twice as many of the same fish.
  expect_equal(sum(ld1$estimate), sum(ld2$estimate), tolerance = 1e-8)

  b1 <- est_biomass(ld1, a = 0.0088, b = 3.1)
  b2 <- est_biomass(ld2, a = 0.0088, b = 3.1)
  expect_equal(b1$biomass_estimate, b2$biomass_estimate, tolerance = 1e-8)

  # The shape was always right and must stay right.
  expect_equal(
    est_mean_length(ld1)$mean_length,
    est_mean_length(ld2)$mean_length,
    tolerance = 1e-8
  )
})

test_that("EST-LD-17 (#310): the totals reconcile with the design's reported total", {
  d <- make_design_with_lengths_for_est()
  ld <- suppressWarnings(est_length_distribution(d, type = "harvest", bin_width = 25))

  # The reconciliation the audit found missing: the distribution's total and the
  # design's own harvest total must estimate the same quantity.
  expect_equal(
    sum(ld$estimate),
    season_catch_total(d, d$interviews[[d$harvest_col]]),
    tolerance = 1e-8
  )

  # The scale factor is recorded rather than left to be inferred: the season
  # harvest (GH #696), no longer the interviewed 77.
  expect_equal(attr(ld, "measured_total"), 14)
  expect_equal(attr(ld, "reported_total"), sum(ld$estimate), tolerance = 1e-8)
})

test_that("EST-LD-18 (#310): rescaling warns, and says by how much", {
  d <- make_design_with_lengths_for_est()

  # Silence here would be the defect in a new form: the totals are built from a
  # subsample and the caller has to know that.
  expect_warning(
    est_length_distribution(d, type = "harvest", bin_width = 25),
    class = "creel_warn_two_phase_rescale"
  )
  expect_warning(
    est_length_distribution(d, type = "harvest", bin_width = 25),
    "season's estimated catch"
  )
})

test_that("EST-LD-19 (#310): refuses when no reported total is available", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")

  # No `harvest =` on this design, so there is nothing to scale a harvest
  # distribution to. Refusing is the point: the alternative is a total on a
  # measured-fish basis, which is exactly what #310 removed.
  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, example_interviews,
    catch = catch_total, effort = hours_fished, trip_status = trip_status
  )))
  d <- suppressWarnings(add_lengths(
    d, example_lengths,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  expect_error(
    est_length_distribution(d, type = "harvest", bin_width = 25),
    class = "creel_error_no_rescale_total"
  )
})

test_that("EST-LD-20 (#310): a grouped request's parts sum back to the whole", {
  d <- make_design_with_lengths_for_est()

  # Ensemble review finding. The first implementation handed EVERY group the
  # whole fishery's reported total, because the total column was the raw
  # interview column with no group restriction. by = length_type then returned
  # 127 for each of two groups against a reported catch of 127 -- the parts
  # summed to twice the whole, silently.
  #
  # length_type lives only in the lengths table, so it cannot restrict a
  # per-interview total at all. Refusing is the correct answer; the wrong one
  # was scaling by the whole.
  expect_error(
    suppressWarnings(est_length_distribution(d, type = "catch", by = length_type, bin_width = 25)),
    class = "creel_error_ungroupable_rescale"
  )

  # A species grouping CAN be restricted, via the catch table, and must
  # decompose exactly.
  ld <- suppressWarnings(est_length_distribution(d, type = "catch", by = species, bin_width = 25))
  species_seen <- unique(ld[[d$catch_species_col]])
  expect_equal(
    sum(ld$estimate) + sum(attr(ld, "unmeasured_total")),
    sum(vapply(
      species_seen,
      function(sp) season_catch_total(d, species_reported_vector(d, sp, "catch")),
      numeric(1)
    )),
    tolerance = 1e-8
  )
})

test_that("EST-LD-21 (#310): a species with no 'caught' row falls back per species", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")
  data("example_catch", package = "tidycreel")

  # Ensemble review finding. add_catch() makes a "caught" row optional --
  # absent, catch is harvested + released. That fallback was applied by testing
  # the WHOLE table, so one species having caught rows suppressed it for every
  # other species, which then scaled to a reported total of zero and reported
  # zero fish with no warning. Drop walleye's caught rows to make that concrete
  # while other species keep theirs.
  ct <- example_catch
  ct <- ct[!(ct$species == "walleye" & ct$catch_type == "caught"), , drop = FALSE]
  expect_true(any(ct$catch_type == "caught"))
  expect_true(any(ct$species == "walleye"))

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, example_interviews,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(add_catch(
    d, ct,
    catch_uid = interview_id, interview_uid = interview_id,
    species = species, count = count, catch_type = catch_type
  ))
  d <- suppressWarnings(add_lengths(
    d, example_lengths,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  ld <- suppressWarnings(est_length_distribution(d, type = "catch", by = species, bin_width = 25))
  walleye <- composition_covered(ld, ld$species == "walleye", "walleye")

  # Not zero, and equal to the season total of walleye's harvested + released,
  # per interview.
  wal <- ct[ct$species == "walleye" & ct$catch_type %in% c("harvested", "released"), ]
  per_iv <- tapply(wal$count, wal$interview_id, sum)
  vec <- per_iv[as.character(d$interviews$interview_id)]
  vec[is.na(vec)] <- 0
  expect_gt(walleye, 0)
  expect_equal(walleye, season_catch_total(d, vec), tolerance = 1e-8)
})

test_that("EST-LD-22 (#310): a species with no reported rows is refused, not scaled to zero", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")
  data("example_catch", package = "tidycreel")

  # Copilot review finding. Returning a reported total of 0 for a species that
  # has measured fish but no catch rows reports "no fish of this species" with
  # the same confidence as a real estimate -- the exact silent-wrong-number
  # failure #310 exists to remove, reintroduced by a defensive branch.
  ct <- example_catch[example_catch$species != "walleye", , drop = FALSE]
  expect_true(any(example_lengths$species == "walleye"))

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, example_interviews,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(add_catch(
    d, ct,
    catch_uid = interview_id, interview_uid = interview_id,
    species = species, count = count, catch_type = catch_type
  ))
  d <- suppressWarnings(add_lengths(
    d, example_lengths,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  expect_error(
    suppressWarnings(est_length_distribution(d, type = "catch", by = species, bin_width = 25)),
    class = "creel_error_no_rescale_total"
  )
})

test_that("EST-LD-23 (#310): a missing reported count is refused, not read as zero", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")

  # Copilot review finding. An NA reported count is an unknown, not a zero --
  # the distinction the project rules single out. It also could not be cleared
  # by the group mask, because NA * FALSE is NA, so one missing value outside
  # the group returned NA estimates for the whole group.
  iv <- example_interviews
  iv$catch_kept[3] <- NA

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, iv,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(add_lengths(
    d, example_lengths,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  expect_error(
    suppressWarnings(est_length_distribution(d, type = "harvest", bin_width = 25)),
    class = "creel_error_na_rescale_total"
  )
})

test_that("EST-LD-24 (#310): a rounding-level negative variance clamps rather than going NA", {
  # Copilot review finding, exercised directly on the helper: a quadratic form
  # in a PSD matrix is non-negative in exact arithmetic, so a -1e-12 is noise
  # and must not turn a valid SE into NA. A materially negative value still
  # does, because that means the covariance is not PSD and a zero SE would be
  # indistinguishable from uncertainty that never propagated.
  meas <- c(4, 6)
  total <- 20
  v_ok <- matrix(c(1, 0, 0, 0, 1, 0, 0, 0, 4), nrow = 3)
  out <- tidycreel:::two_phase_rescale(meas, total, v_ok)
  expect_true(all(is.finite(out$se)))
  expect_equal(sum(out$estimate), total, tolerance = 1e-8)

  # Nudge the matrix so the quadratic form lands just below zero.
  v_noise <- v_ok
  v_noise[1, 1] <- v_noise[1, 1] - 1e-13
  expect_true(all(is.finite(tidycreel:::two_phase_rescale(meas, total, v_noise)$se)))

  # A genuinely indefinite covariance must still refuse to report an SE.
  v_bad <- matrix(c(-1e6, 0, 0, 0, -1e6, 0, 0, 0, -1e6), nrow = 3)
  expect_true(all(is.na(tidycreel:::two_phase_rescale(meas, total, v_bad)$se)))
})

test_that("EST-LD-25 (#310): factor species columns with different levels still match", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")
  data("example_catch", package = "tidycreel")

  # Copilot review finding. The catch table and the length table are attached
  # separately, so their species columns can easily be factors with different
  # level sets. `Ops.factor` does not return NA there -- it errors outright with
  # "level sets of factors are different" -- so a species filter comparing them
  # directly took the whole call down.
  ct <- example_catch
  ct$species <- factor(ct$species)
  lens <- example_lengths
  lens$species <- factor(lens$species, levels = c(sort(unique(lens$species)), "pike"))
  expect_false(identical(levels(ct$species), levels(lens$species)))

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, example_interviews,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(add_catch(
    d, ct,
    catch_uid = interview_id, interview_uid = interview_id,
    species = species, count = count, catch_type = catch_type
  ))
  d <- suppressWarnings(add_lengths(
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  ld <- suppressWarnings(est_length_distribution(d, type = "catch", by = species, bin_width = 25))
  est <- tapply(ld$estimate, as.character(ld$species), sum)

  # Each species still scales to its own season total, not to an error and
  # not to zero.
  for (sp in names(est)) {
    expect_equal(
      composition_covered(ld, as.character(ld$species) == sp, sp),
      season_catch_total(d, species_reported_vector(d, sp, "catch")),
      tolerance = 1e-8
    )
  }
  expect_gt(as.numeric(est[["walleye"]]), 0)
})

test_that("EST-LD-26 (#310): an NA grouping value keeps its own interviews", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")

  # Copilot review finding, and the third instance of this PR's recurring
  # class. `x == NA` is NA for every row; blanket-converting that to FALSE
  # emptied the group, so an NA group reported a total of 0 and its whole
  # distribution came back as zero fish, silently.
  #
  # The grouping column has to live in BOTH frames: `by=` resolves against the
  # lengths table, and the reported total is restricted using the interviews.
  iv <- example_interviews
  iv$gear <- ifelse(seq_len(nrow(iv)) %% 2 == 0, "boat", NA_character_)
  lens <- example_lengths
  lens$gear <- iv$gear[match(lens$interview_id, iv$interview_id)]
  expect_true(anyNA(lens$gear))

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, iv,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(add_lengths(
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  ld <- suppressWarnings(est_length_distribution(d, type = "harvest", by = gear, bin_width = 25))
  na_rows <- ld[is.na(ld$gear), , drop = FALSE]
  skip_if(nrow(na_rows) == 0L, "fixture produced no NA gear group")

  # The NA group's total is the harvest reported by the interviews whose gear
  # is itself NA -- not zero.
  expect_equal(
    composition_covered(ld, is.na(ld$gear), group_key(na_rows[1, , drop = FALSE], "gear")), # nolint: object_usage_linter
    season_catch_total(d, ifelse(is.na(iv$gear), iv$catch_kept, 0)),
    tolerance = 1e-8
  )
  expect_gt(sum(na_rows$estimate), 0)
})

test_that("EST-LD-27 (#310): a bad interview OUTSIDE the group does not abort the request", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")

  # Fourth-round review finding, and the fourth instance of this PR's recurring
  # class. The missing-count check ran on the FULL interview vector before the
  # group mask was applied, so one interview outside the requested group aborted
  # a request whose own interviews were all valid -- a refusal naming a row that
  # is not in the data the caller asked about.
  #
  # The fixture makes that the only possible reading: every interview with a
  # measured fish is "bank", so "bank" is the only group the request produces,
  # and the NA sits on interview 3, which has no measured fish at all.
  measured <- sort(unique(example_lengths$interview_id))
  iv <- example_interviews
  iv$gear <- ifelse(iv$interview_id %in% measured, "bank", "boat")
  expect_false(3 %in% measured)
  iv$catch_kept[iv$interview_id == 3] <- NA

  lens <- example_lengths
  lens$gear <- "bank"

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, iv,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(add_lengths(
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  ld <- suppressWarnings(
    est_length_distribution(d, type = "harvest", by = gear, bin_width = 25)
  )
  expect_setequal(unique(ld$gear), "bank")

  # And it scales onto the bank interviews' own reported harvest -- the NA is
  # excluded because its interview is out of group, not because NA became 0.
  expect_equal(
    composition_covered(ld, key = "bank"),
    season_catch_total(d, ifelse(iv$gear == "bank", iv$catch_kept, 0)),
    tolerance = 1e-8
  )
  expect_gt(sum(ld$estimate), 0)
})

test_that("EST-LD-28 (#310): an out-of-group harvest > catch does not abort a release request", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")

  # Same finding, the release branch's other validation. Implied release is
  # caught - harvested, and a negative one is contradictory data -- but only
  # when it belongs to the group being estimated.
  measured <- sort(unique(example_lengths$interview_id))
  iv <- example_interviews
  iv$gear <- ifelse(iv$interview_id %in% measured, "bank", "boat")
  iv$catch_kept[iv$interview_id == 3] <- iv$catch_total[iv$interview_id == 3] + 5

  lens <- example_lengths
  lens$gear <- "bank"

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  # harvest > catch is a Tier-1 validation failure, so the row only reaches the
  # design with allow_invalid = TRUE. That is the point: the estimator must
  # still decide for itself which interviews its own request depends on.
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, iv,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status,
    allow_invalid = TRUE
  )))
  d <- suppressWarnings(add_lengths(
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  ld <- suppressWarnings(
    est_length_distribution(d, type = "release", by = gear, bin_width = 25)
  )
  expect_equal(
    composition_covered(ld, key = "bank"),
    season_catch_total(
      d, ifelse(iv$gear == "bank", iv$catch_total - iv$catch_kept, 0)
    ),
    tolerance = 1e-8
  )
  expect_gt(sum(ld$estimate), 0)
})

test_that("EST-LD-29 (#310): an in-group bad interview is still refused", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")

  # The other half of the same fix: restricting the check must not weaken it.
  # Here the NA sits on interview 1, which HAS measured fish and so is in the
  # requested group -- the refusal has to survive.
  #
  # This one deliberately passes against the pre-fix code too; it is an
  # anti-regression test, not a discriminating one, and its partner EST-LD-27 is
  # the discriminating half. It is not decorative: replacing the in-group
  # `anyNA(in_group)` condition with FALSE fails this test, so a later narrowing
  # that drops the refusal altogether cannot leave the suite green.
  measured <- sort(unique(example_lengths$interview_id))
  iv <- example_interviews
  iv$gear <- ifelse(iv$interview_id %in% measured, "bank", "boat")
  expect_true(1 %in% measured)
  iv$catch_kept[iv$interview_id == 1] <- NA

  lens <- example_lengths
  lens$gear <- "bank"

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, iv,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(add_lengths(
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  expect_error(
    suppressWarnings(
      est_length_distribution(d, type = "harvest", by = gear, bin_width = 25)
    ),
    class = "creel_error_na_rescale_total"
  )
})

test_that("EST-LD-30 (#317): the reported total derives per species-interview pair", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")
  data("example_catch", package = "tidycreel")

  # add_catch() documents the catch-type model per SPECIES-INTERVIEW pair: a
  # "caught" row is that pair's total and is optional, and when absent the pair's
  # catch is harvested + released (#318). The rescaling path decided that once
  # per species instead, so one pair recording a caught row made every other pair
  # for that species read as a catch of ZERO -- and the distribution was scaled
  # onto the understated total with no warning.

  # The fixture can only discriminate if BOTH kinds of pair exist for the same
  # species. Asserted, not assumed: if example_catch ever records caught rows
  # uniformly this test would pass against the old rule too (cf. #282, #318).
  pairs <- split(example_catch, list(example_catch$interview_id, example_catch$species),
                 drop = TRUE)
  has_caught <- vapply(pairs, function(g) any(g$catch_type == "caught"), logical(1))
  species_of <- vapply(pairs, function(g) as.character(g$species[1]), character(1))
  expect_true(any(has_caught[species_of == "walleye"]))
  expect_true(any(!has_caught[species_of == "walleye"]))

  # `gear` must exist in BOTH tables: by= resolves against the lengths table,
  # and the reported total can only be restricted by an interview attribute.
  iv <- example_interviews
  iv$gear <- iv$angler_type
  lens <- merge(example_lengths, iv[, c("interview_id", "gear")],
                by = "interview_id", all.x = TRUE)

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, iv,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(suppressMessages(add_catch(
    d, example_catch,
    catch_uid = interview_id, interview_uid = interview_id,
    species = species, count = count, catch_type = catch_type
  )))
  d <- suppressWarnings(add_lengths(
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  res <- suppressWarnings(suppressMessages(
    est_length_distribution(d, type = "catch", by = c(species, gear), bin_width = 25)
  ))
  # Each species x gear group covers the season total of that group's
  # per-pair reported catch (GH #696). The old per-table rule counted only the
  # "caught" rows, which gives different per-interview counts and so
  # different season totals -- what makes the test discriminating.
  iv_gear <- d$interviews$gear
  for (sp in c("panfish", "walleye", "bass")) {
    for (g in c("bank", "boat")) {
      rows <- as.character(res$species) == sp & as.character(res$gear) == g
      if (!any(rows)) next
      key <- group_key(data.frame(species = sp, gear = g), c("species", "gear")) # nolint: object_usage_linter
      expect_equal(
        composition_covered(res, rows, key),
        season_catch_total(d, species_reported_vector(d, sp, "catch") * (iv_gear %in% g)),
        tolerance = 1e-8
      )
    }
  }
})

test_that("EST-LD-31 (#317): refuses per group, not per species", {
  data("example_calendar", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  data("example_lengths", package = "tidycreel")
  data("example_catch", package = "tidycreel")

  # A group with measured fish but no reported rows of its OWN was scaled onto a
  # total of zero, because the refusal asked whether the SPECIES had rows
  # anywhere in the catch table. Walleye keeps its boat rows here, so a
  # species-wide test cannot see the bank group as empty.
  iv <- example_interviews
  iv$gear <- iv$angler_type
  bank_ids <- iv$interview_id[iv$gear == "bank"]
  catch2 <- example_catch[!(example_catch$species == "walleye" &
                              example_catch$interview_id %in% bank_ids), , drop = FALSE]
  lens <- merge(example_lengths, iv[, c("interview_id", "gear")],
                by = "interview_id", all.x = TRUE)

  # The probe only reaches the branch if the empty group still has measured fish.
  expect_true(any(lens$species == "walleye" & lens$gear == "bank"))
  expect_true(any(catch2$species == "walleye"))

  d <- suppressMessages(add_rate_counts(creel_design(example_calendar, date = date, strata = day_type)))
  d <- suppressWarnings(suppressMessages(add_interviews(
    d, iv,
    catch = catch_total, effort = hours_fished,
    harvest = catch_kept, trip_status = trip_status
  )))
  d <- suppressWarnings(suppressMessages(add_catch(
    d, catch2,
    catch_uid = interview_id, interview_uid = interview_id,
    species = species, count = count, catch_type = catch_type
  )))
  d <- suppressWarnings(add_lengths(
    d, lens,
    length_uid = interview_id, interview_uid = interview_id,
    species = species, length = length, length_type = length_type,
    count = count, release_format = "binned"
  ))

  expect_error(
    suppressWarnings(suppressMessages(
      est_length_distribution(d, type = "catch", by = c(species, gear), bin_width = 25)
    )),
    class = "creel_error_no_rescale_total"
  )
  # The message names the group, not just the species: "no reported catch for
  # walleye" would read as a claim about a fishery that reports 27 walleye.
  expect_error(
    suppressWarnings(suppressMessages(
      est_length_distribution(d, type = "catch", by = c(species, gear), bin_width = 25)
    )),
    "gear = bank"
  )
})
