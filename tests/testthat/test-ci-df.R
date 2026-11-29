# Every creel_estimates records, per row, the degrees of freedom of the
# reference distribution its confidence interval was built on (GH #585 PR 1).
#
# Why it matters: a sum or difference of independent estimates
# (combine_estimates() / compare_estimates(), #585 PR 3) builds its interval on
# Satterthwaite df, df = (sum v_i)^2 / sum(v_i^2 / df_i), which needs each
# part's own df_i. Recomputing it later is not an option -- the estimators use
# different rules (#705) -- so the df has to be recorded where the interval is
# built, and it has to be the df the interval actually used. A recorded df that
# disagrees with the interval would give a combined interval with the wrong
# coverage and no error.
#
# The central check is therefore on the interval itself, not on a constant:
# for a symmetric, unclamped row, (ci_upper - estimate) / se is the critical
# value, and it must equal qt(1 - alpha / 2, ci_df) (qnorm when ci_df = Inf).
# Recording a different df than the one used fails it.

# Rows where the upper bound is a plain estimate + z * se.
expect_interval_uses_ci_df <- function(x, conf_level = 0.95) {
  expect_s3_class(x, "creel_estimates")
  est <- x$estimates
  expect_length(x$ci_df, nrow(est))
  ok <- !is.na(est$se) & est$se > 0 & is.finite(est$ci_upper) &
    is.finite(est$estimate) & !is.na(x$ci_df)
  expect_true(any(ok), label = "at least one row with a checkable interval")
  z_implied <- (est$ci_upper[ok] - est$estimate[ok]) / est$se[ok]
  z_recorded <- stats::qt(1 - (1 - conf_level) / 2, df = x$ci_df[ok])
  expect_equal(z_implied, z_recorded, tolerance = 1e-8)
  invisible(x)
}

quiet <- function(expr) suppressWarnings(suppressMessages(expr))

ms_design <- function() {
  quiet(build_multistrata_multispecies_design_for_tests(n_days = 40, n_interviews = 200, seed = 1))
}

# --- constructor contract ---------------------------------------------------

test_that("the constructor refuses to build an estimate without its CI df", {
  est <- tibble::tibble(estimate = 1, se = 0.1, ci_lower = 0.8, ci_upper = 1.2, n = 10L)
  expect_error(new_creel_estimates(est), "ci_df")
  expect_error(new_creel_estimates(est, ci_df = "9"), "ci_df must be numeric")
  expect_error(new_creel_estimates(est, ci_df = -1), "non-negative")
  two <- rbind(est, est)
  expect_error(new_creel_estimates(two, ci_df = c(1, 2, 3)), "one per row")
})

test_that("one df is recycled to every row; Inf, NA and 0 are kept as given", {
  est <- tibble::tibble(estimate = 1:3, se = 0.1, ci_lower = 0, ci_upper = 4, n = 10L)
  expect_identical(new_creel_estimates(est, ci_df = 9)$ci_df, c(9, 9, 9))
  x <- new_creel_estimates(est, ci_df = c(Inf, NA_real_, 0))
  expect_identical(x$ci_df, c(Inf, NA_real_, 0))
  # Not a column: printing and the tibble's shape are unchanged.
  expect_false("ci_df" %in% names(x$estimates))
})

test_that("a row with no interval records no df, whatever its estimator uses", {
  # An unknown estimate has NA bounds; a finite df beside it would let a later
  # combination treat the unavailable row as having a reference distribution.
  est <- tibble::tibble(
    estimate = c(1, NA), se = c(0.1, NA), ci_lower = c(0.8, NA), ci_upper = c(1.2, NA), n = 10L
  )
  expect_identical(new_creel_estimates(est, ci_df = 9)$ci_df, c(9, NA_real_))
})

# --- instantaneous design: effort, rates, totals ------------------------------

test_that("effort records the design df its t interval used, ungrouped and grouped", {
  d <- ms_design()
  e <- quiet(estimate_effort(d))
  expect_interval_uses_ci_df(e)
  expect_true(is.finite(e$ci_df))
  g <- quiet(estimate_effort(d, by = day_type))
  expect_interval_uses_ci_df(g)
  # Each group is a domain with fewer days than the design (#705 item 6,
  # decided 2026-11-25); the exact values are pinned in the rate test below.
  expect_true(all(g$ci_df < e$ci_df))
})

test_that("rates use t on the interview design's df, or Satterthwaite when pooled (GH #705)", {
  # Interviews come from a few dozen days, so a rate's interval is Student's t
  # on interview days minus strata (Cochran 1977, sec. 5.4; Lumley 2010,
  # sec. 5.2), not the normal quantile it used to be. A grouped row is a
  # domain and counts only its own days and strata, as
  # survey::degf(subset(...)) does (decision on #705, 2026-11-25).
  d <- ms_design()
  isvy <- d$interview_survey
  df_int <- as.numeric(survey::degf(isvy))
  types <- c("weekday", "weekend")
  df_int_h <- vapply(types, function(h) as.numeric(survey::degf(subset(isvy, day_type == h))), numeric(1))
  df_eff_h <- vapply(types, function(h) as.numeric(survey::degf(subset(d$survey, day_type == h))), numeric(1))
  expect_true(all(df_int_h < df_int)) # the rule has to bite on this fixture

  # Grouped by the stratum: nothing pooled, so each row its stratum's
  # interview df -- for the regression slope too, which is not svyglm()'s
  # residual df.
  for (by_stratum in list(
    quiet(estimate_catch_rate(d, by = day_type)),
    quiet(estimate_catch_rate(d, by = day_type, estimator = "regression")),
    quiet(estimate_catch_rate(d, by = day_type, estimator = "mor", use_trips = "complete")),
    quiet(estimate_catch_rate(d, by = day_type, variance = "bootstrap"))
  )) {
    expect_interval_uses_ci_df(by_stratum)
    expect_identical(by_stratum$ci_df, unname(df_int_h[as.character(by_stratum$estimates$day_type)]))
  }

  # Grouped effort is the same rule on the count design (row 6).
  eff <- quiet(estimate_effort(d, by = day_type))
  expect_interval_uses_ci_df(eff)
  expect_identical(eff$ci_df, unname(df_eff_h[as.character(eff$estimates$day_type)]))

  # Pooled across strata, each stratum's effort weight adds a term with that
  # stratum's count df; Satterthwaite's df lies between the smallest term's df
  # and their sum (Cochran 1977, eq. 5.16).
  for (x in list(
    quiet(estimate_catch_rate(d)),
    quiet(estimate_catch_rate(d, by = species)),
    quiet(estimate_harvest_rate(d)),
    # The fixture has complete trips only; MOR runs on them when asked, and
    # reaches the separate creel_estimates_mor constructor.
    quiet(estimate_catch_rate(d, estimator = "mor", use_trips = "complete")),
    quiet(estimate_catch_rate(d, estimator = "regression"))
  )) {
    expect_interval_uses_ci_df(x)
    # The df lives in the slot only. An attribute left on the table made two
    # tables with equal columns compare unequal once the dfs differed.
    expect_null(attr(x$estimates, "ci_df"))
    expect_true(all(is.finite(x$ci_df)))
    expect_true(all(x$ci_df >= min(df_int_h, df_eff_h) - 1e-8))
    expect_true(all(x$ci_df <= sum(df_int_h) + df_int + sum(df_eff_h) + 1e-8))
  }
})

# Satterthwaite's df for a product total, written from the definition
# (Cochran 1977, eq. 5.16) rather than read back from the estimator: per
# stratum, a rate term E_h^2 Var(R_h) on the rate's df and an effort term
# R_h^2 Var(E_h) on the effort's df. Whatever else the reported variance holds
# (Goodman's cross-term, calibration) is on the effort side (decision on #705,
# 2026-11-28), so the effort terms are scaled to fill it.
hand_product_df <- function(total_var, E, vE, dfE, R, vR, dfR) {
  rate_terms <- E^2 * vR
  effort_terms <- R^2 * vE
  effort_terms <- effort_terms * (total_var - sum(rate_terms)) / sum(effort_terms)
  total_var^2 / (sum(rate_terms^2 / dfR) + sum(effort_terms^2 / dfE))
}

test_that("an ungrouped total takes Satterthwaite df over its strata's effort and rate terms (GH #705)", {
  d <- ms_design()
  tot <- quiet(estimate_total_catch(d))
  expect_interval_uses_ci_df(tot)
  e <- quiet(estimate_effort(d, by = day_type))
  r <- quiet(estimate_catch_rate(d, by = day_type))
  m <- match(e$estimates$day_type, r$estimates$day_type)
  expected <- hand_product_df(
    tot$estimates$se^2,
    e$estimates$estimate, e$estimates$se^2, e$ci_df,
    r$estimates$estimate[m], r$estimates$se[m]^2, r$ci_df[m]
  )
  expect_equal(tot$ci_df, expected, tolerance = 1e-8)
  # Between the smallest part's df and their sum, as Satterthwaite's must be;
  # not the old interviews-minus-strata count, which is far larger here.
  expect_gte(tot$ci_df, min(e$ci_df, r$ci_df))
  expect_lte(tot$ci_df, sum(e$ci_df, r$ci_df))
  expect_false(isTRUE(all.equal(tot$ci_df, sum(r$estimates$n) - nrow(r$estimates))))
})

test_that("grouped and species totals carry each row's own Satterthwaite df, row-aligned", {
  d <- ms_design()
  g <- quiet(estimate_total_catch(d, by = day_type))
  expect_interval_uses_ci_df(g)
  # Each group is one stratum here: two terms, the stratum's effort and rate.
  e <- quiet(estimate_effort(d, by = day_type))
  r <- quiet(estimate_catch_rate(d, by = day_type))
  for (k in seq_len(nrow(g$estimates))) {
    ie <- match(g$estimates$day_type[[k]], e$estimates$day_type)
    ir <- match(g$estimates$day_type[[k]], r$estimates$day_type)
    expect_equal(
      g$ci_df[[k]],
      hand_product_df(
        g$estimates$se[[k]]^2,
        e$estimates$estimate[[ie]], e$estimates$se[[ie]]^2, e$ci_df[[ie]],
        r$estimates$estimate[[ir]], r$estimates$se[[ir]]^2, r$ci_df[[ir]]
      ),
      tolerance = 1e-8
    )
  }
  sp <- quiet(estimate_total_catch(d, by = c(species, day_type)))
  expect_interval_uses_ci_df(sp)
  expect_true(all(sp$ci_df >= min(e$ci_df) - 1e-8 & sp$ci_df <= max(e$ci_df) + max(r$ci_df) + 1e-8))
  expect_interval_uses_ci_df(quiet(estimate_total_harvest(d)))
  # The fixture records no releases, so the release total is a known zero:
  # variance known to be 0 needs no small-sample correction, df Inf -- never
  # NA, which would say the df is unknown.
  rel <- quiet(estimate_total_release(d))
  expect_length(rel$ci_df, nrow(rel$estimates))
  expect_true(all(rel$estimates$se == 0))
  expect_true(all(rel$ci_df == Inf))
})

test_that("an aerial calibration term takes effort's df, so the total keeps its interval (GH #705)", {
  # The visibility and angler-ratio SEs are user-supplied with no sample size.
  # Decision on #705 (2026-11-28): they sit on the effort side and take its df,
  # as effort's own interval treats them -- not NA, which would leave every
  # calibrated total without an interval while its effort had one.
  cal <- data.frame(
    date = as.Date("2024-06-01") + 0:13,
    day_type = rep(c("weekday", "weekday", "weekday", "weekday", "weekday", "weekend", "weekend"), 2)
  )
  sampled <- cal[c(1, 2, 3, 4, 6, 7, 8, 9, 10, 13, 14), ]
  withr::local_seed(705)
  iv <- data.frame(
    date = rep(sampled$date, each = 4), day_type = rep(sampled$day_type, each = 4),
    hours_fished = stats::runif(44, 1, 5), trip_status = "complete"
  )
  iv$catch_total <- stats::rpois(44, 0.6 * iv$hours_fished)
  aerial <- function(v_se, a_se) {
    d <- creel_design(
      cal,
      date = date, strata = day_type, survey_type = "aerial",
      visibility_correction = 0.9, visibility_se = v_se,
      angler_ratio = 1, angler_ratio_se = a_se, h_open = 14
    )
    d <- quiet(add_counts(d, data.frame(sampled, n_anglers = c(22, 18, 30, 25, 45, 38, 19, 24, 27, 51, 40))))
    quiet(add_interviews(d, iv, catch = catch_total, effort = hours_fished, trip_status = trip_status))
  }
  d <- aerial(0.05, 0.03)
  tot <- quiet(estimate_total_catch(d))
  expect_true(is.finite(tot$ci_df) && tot$ci_df > 0)
  expect_interval_uses_ci_df(tot)
  # The calibration is shared by the strata and enters the total once; the
  # effort side is split by the strata's sampling variance alone, which is the
  # effort SE of the same design with the calibration declared exact.
  e <- quiet(estimate_effort(aerial(0, 0), by = day_type))
  r <- quiet(estimate_catch_rate(d, by = day_type))
  m <- match(e$estimates$day_type, r$estimates$day_type)
  expect_equal(
    tot$ci_df,
    hand_product_df(
      tot$estimates$se^2,
      e$estimates$estimate, e$estimates$se^2, e$ci_df,
      r$estimates$estimate[m], r$estimates$se[m]^2, r$ci_df[m]
    ),
    tolerance = 1e-8
  )
})

test_that("a calibration term left over when effort is exact skips cells with no df", {
  # Effort known exactly in both strata (SE 0) and a calibration term of 4
  # left on the effort side. The second stratum is a known-zero cell with no
  # rate row, so no df: handing it half the term would make the total's df
  # unknown. It goes to the stratum whose df is known. Satterthwaite by hand:
  # 5^2 / (1^2 / 10 + 4^2 / 8).
  expect_equal(
    product_total_df(5, c(1, 0), c(10, NA), c(0, 0), c(8, NA)),
    25 / (1 / 10 + 16 / 8)
  )
  # No stratum with a known effort df: the share has nowhere to go.
  expect_identical(product_total_df(5, 1, 10, 0, NA_real_), NA_real_)
  # An unknown variance (a section's SE NA) gives an unknown df, not an error.
  expect_identical(product_total_df(NA_real_, 1, 10, 1, 8), NA_real_)
})

# --- sections ---------------------------------------------------------------

test_that("sectioned effort and totals record each section's df and the lake row's", {
  withr::local_seed(705)
  d <- quiet(make_sectioned_species_design())
  e <- quiet(estimate_effort(d))
  expect_interval_uses_ci_df(e)
  tot <- quiet(estimate_total_catch(d))
  expect_interval_uses_ci_df(tot)
  sec <- tot$estimates$section != ".lake_total"
  lake <- !sec
  expect_true(any(lake))
  # The lake row: Satterthwaite over every section's stratum terms (GH #705).
  # Each section's pieces come from that section's data as an unsectioned
  # design, so the formula is written independently of the sectioned code.
  # The sections share count days, so the lake variance carries a
  # cross-section effort covariance: that is effort-side and must take
  # effort's df, not be spread over the rate terms too (Codex, #705 part 2).
  cal <- d$calendar[c("date", "day_type")]
  rate_v <- rate_df <- eff_v <- eff_df <- numeric(0)
  for (s in setdiff(tot$estimates$section, ".lake_total")) {
    ds <- quiet(add_counts(
      creel_design(cal, date = date, strata = day_type),
      d$counts[d$counts$section == s, c("date", "day_type", "effort_hours")]
    ))
    ds <- quiet(add_interviews(ds, d$interviews[d$interviews$section == s, ],
      catch = catch_total, effort = hours_fished, harvest = catch_kept,
      n_anglers = n_anglers, trip_status = trip_status, trip_duration = trip_duration
    ))
    # The section's row is this design's total.
    expect_equal(quiet(estimate_total_catch(ds))$estimates$estimate, tot$estimates$estimate[tot$estimates$section == s])
    e <- quiet(estimate_effort(ds, by = day_type))
    r <- quiet(cpue_for_stratum_product(ds, "day_type", "taylor", 0.95)) # no per-group floor
    m <- match(e$estimates$day_type, r$estimates$day_type)
    rate_v <- c(rate_v, e$estimates$estimate^2 * r$estimates$se[m]^2)
    rate_df <- c(rate_df, r$ci_df[m])
    eff_v <- c(eff_v, r$estimates$estimate[m]^2 * e$estimates$se^2)
    eff_df <- c(eff_df, e$ci_df)
  }
  lake_var <- tot$estimates$se[lake]^2
  eff_v <- eff_v * (lake_var - sum(rate_v)) / sum(eff_v)
  expect_equal(tot$ci_df[lake], lake_var^2 / (sum(rate_v^2 / rate_df) + sum(eff_v^2 / eff_df)), tolerance = 1e-8)
  expect_lt(tot$ci_df[lake], sum(tot$ci_df[sec])) # not the old sum of dfs
  r <- quiet(estimate_catch_rate(d))
  expect_interval_uses_ci_df(r)
})

# --- bus-route --------------------------------------------------------------

test_that("bus-route effort, rates and totals use t on sampled days minus strata (GH #705)", {
  d <- quiet(add_br_register(build_br_design_for_tests(n_sites = 4, n_days = 12, n_interviews = 80, seed = 3)))
  # 12 sampled days (the PSUs) in 2 day-type strata.
  for (x in list(
    quiet(estimate_effort(d)),
    quiet(estimate_catch_rate(d)),
    quiet(estimate_total_catch(d))
  )) {
    expect_interval_uses_ci_df(x)
    expect_identical(x$ci_df, rep(10, nrow(x$estimates)))
  }
  # Grouped by day type, each row is its own domain: that type's sampled days
  # minus its one stratum.
  days <- unique(d$interviews[c(d$date_col, "day_type")])
  per_type <- table(days$day_type) - 1
  for (x in list(
    quiet(estimate_effort(d, by = day_type)),
    quiet(estimate_catch_rate(d, by = day_type)),
    quiet(estimate_total_catch(d, by = day_type))
  )) {
    expect_interval_uses_ci_df(x)
    expect_identical(x$ci_df, as.numeric(per_type[as.character(x$estimates$day_type)]))
  }
})

# --- estimators on summary inputs --------------------------------------------

test_that("mark-recapture records the df of the interval it built, or NA", {
  delta <- estimate_angler_n(M = 100, n = 80, m = 20, ci_method = "delta")
  expect_interval_uses_ci_df(delta)
  expect_identical(delta$ci_df, 19)
  # The logit interval is asymmetric and uses the normal quantile.
  expect_identical(estimate_angler_n(M = 100, n = 80, m = 20)$ci_df, Inf)

  # Schnabel with sum(m) < 50 inverts a Poisson: no df describes it, and a
  # later combination must not be handed one (decision 2026-11-24).
  small <- quiet(estimate_angler_n(
    M = c(0L, 47L, 91L, 131L), n = rep(50L, 4L), m = c(0L, 4L, 6L, 8L), method = "schnabel"
  ))
  expect_identical(small$ci_df, NA_real_)
  big <- quiet(estimate_angler_n(
    M = c(0L, 80L, 140L, 190L), n = rep(100L, 4L), m = c(0L, 15L, 20L, 25L), method = "schnabel"
  ))
  # occasions - 1, not recaptures - 1 (finding 29).
  expect_identical(big$ci_df, 3)
})

test_that("stratified exploitation: n_h - 1 per stratum, Satterthwaite over strata overall (GH #705)", {
  strata_df <- data.frame(
    stratum = c("weekday", "weekend"), T_h = c(120L, 80L), C_h = c(280, 170),
    se_C_h = c(28, 22), n_h = c(110L, 70L), m_h = c(9L, 6L)
  )
  x <- estimate_exploitation_rate(strata = strata_df, by = "stratum")
  expect_interval_uses_ci_df(x)
  expect_identical(x$ci_df[1:2], c(109, 69))
  # The strata are independent samples, each on its own df (Cochran 1977,
  # eq. 5.16): pooling them as sum(n_h) - H = 178 overstates the df.
  v <- strata_df$T_h^2 * x$estimates$se[1:2]^2
  expect_equal(x$ci_df[3], sum(v)^2 / sum(v^2 / c(109, 69)))
  expect_lt(x$ci_df[3], 178)
})

# --- angler trips: effort and trip length, Satterthwaite (GH #705) ----------

trips_example <- function() {
  d <- creel_design(example_calendar, date = date, strata = day_type)
  d <- quiet(add_counts(d, example_counts))
  quiet(add_interviews(d, example_interviews,
    catch = catch_total, effort = hours_fished, harvest = catch_kept,
    trip_status = trip_status, trip_duration = trip_duration
  ))
}

test_that("grouped trips: each row and .overall take Satterthwaite df over effort and trip length (GH #705)", {
  d <- trips_example()
  e <- quiet(estimate_effort(d, by = day_type))
  x <- quiet(estimate_angler_trips(e, d))
  expect_interval_uses_ci_df(x)

  # Trip length by day type, from the complete trips on their own days.
  iv <- d$interviews
  iv$num <- iv$trip_duration
  s <- suppressWarnings(survey::svydesign(ids = ~date, strata = ~day_type, data = iv))
  cs <- subset(s, trip_status == "complete")
  r <- survey::svyby(~num, ~day_type, cs, survey::svymean)
  L <- r$num
  se_L <- survey::SE(r)
  df_L <- vapply(r$day_type, function(g) {
    as.numeric(survey::degf(subset(s, trip_status == "complete" & day_type == g)))
  }, numeric(1))
  E <- e$estimates$estimate
  v_e <- e$estimates$se^2 / L^2
  v_l <- E^2 * se_L^2 / L^4
  row_df <- (v_e + v_l)^2 / (v_e^2 / e$ci_df + v_l^2 / df_L)
  expect_equal(x$ci_df[1:2], unname(row_df))
  # The weekend's 3 count days and 3 complete-trip days now limit its
  # interval; the old rule gave every row the whole interview survey's df.
  expect_lt(x$ci_df[2], as.numeric(survey::degf(d$interview_survey)))

  # .overall: day types share no day, so four independent terms.
  v <- c(v_e, v_l)
  expect_equal(x$ci_df[3], sum(v)^2 / sum(v^2 / c(e$ci_df, df_L)))
  # Both bounds of .overall come from its own df, not a row's.
  o <- x$estimates[3, ]
  expect_equal(o$estimate - o$ci_lower, stats::qt(0.975, x$ci_df[3]) * o$se)
})

test_that("trip length's df counts only days with a complete trip (GH #705)", {
  # One stratum, and one day whose only trips are incomplete: that day is in
  # the interview survey but contributes nothing to the mean trip length.
  wk <- example_calendar[example_calendar$day_type == "weekday", ]
  cnt <- example_counts[example_counts$date %in% wk$date, ]
  iv <- example_interviews[example_interviews$date %in% wk$date, ]
  iv$trip_status[iv$date == as.Date("2024-06-05")] <- "incomplete"
  d <- creel_design(wk, date = date, strata = day_type)
  d <- quiet(add_counts(d, cnt))
  d <- quiet(add_interviews(d, iv,
    catch = catch_total, effort = hours_fished, harvest = catch_kept,
    trip_status = trip_status, trip_duration = trip_duration
  ))
  e <- quiet(estimate_effort(d))
  x <- quiet(estimate_angler_trips(e, d))
  expect_interval_uses_ci_df(x)
  tl <- trip_length_estimates(d, e)
  days_complete <- length(unique(iv$date[iv$trip_status == "complete"]))
  expect_equal(tl$table$df_L, days_complete - 1)
  expect_lt(tl$table$df_L, as.numeric(survey::degf(d$interview_survey)))
})

test_that("trips from an effort with no recorded df report an unknown df, not a guess (GH #705)", {
  d <- trips_example()
  e <- quiet(estimate_effort(d, by = day_type))
  e$ci_df <- NULL
  x <- quiet(estimate_angler_trips(e, d))
  expect_true(all(is.na(x$ci_df)))
  expect_true(all(is.na(x$estimates$ci_lower)))
})

test_that("groups sharing a sampled day are joined into one term, transitively (GH #705)", {
  # a-b share day 2 and b-c share day 3, so a and c are joined through b,
  # though they share no day themselves; d stands alone.
  comp <- shared_day_components(list(a = 1:2, b = 2:3, c = 3:4, d = 9))
  expect_identical(length(unique(comp[1:3])), 1L)
  expect_false(comp[[4]] %in% comp[1:3])
})

test_that("Schumacher harvest takes N's s - 2 df, not s - 1 (GH #705)", {
  nn <- c(100, 120, 90, 110, 95)
  mm <- c(0, 8, 11, 14, 19)
  n_hat <- estimate_angler_n(M = c(0, cumsum(nn)[-5]), n = nn, m = mm, method = "schumacher")
  h <- quiet(estimate_mr_harvest(angler_n = n_hat, harvest_rate = 0.35))
  expect_interval_uses_ci_df(h)
  expect_identical(h$ci_df, n_hat$ci_df)
})

test_that("a reporting-rate-only variance is not given infinite df (GH #705)", {
  # Every tagged fish inspected was a recovery and C is known exactly, so the
  # strata carry no variance; the reporting rate's SE is the whole of it, and
  # it recorded no df. It rides on the strata's, never on Inf.
  strata_df <- data.frame(
    stratum = c("a", "b"), T_h = c(100L, 80L), C_h = c(50, 40),
    se_C_h = c(0, 0), n_h = c(10L, 6L), m_h = c(10L, 6L)
  )
  x <- quiet(estimate_exploitation_rate(
    strata = strata_df, reporting_rate = 0.8, reporting_rate_se = 0.05
  ))
  expect_gt(x$estimates$se[3], 0)
  expect_true(is.finite(x$ci_df[3]))
  expect_equal(x$ci_df[3], (1 + 1)^2 / (1 / 9 + 1 / 5))
})

test_that("exploitation from a creel_estimates C uses C's df with the recoveries' (GH #705)", {
  d <- ms_design()
  h <- quiet(estimate_total_harvest(d, target = "period_total"))
  x <- quiet(estimate_exploitation_rate(T = 1000, C = h, n = 400, m = 20))
  expect_interval_uses_ci_df(x)
  # Satterthwaite's df lies between the smaller part's and the parts' sum;
  # the bare-number path, which knows no df for C, stays on n - 1 = 399.
  expect_gte(x$ci_df, min(399, h$ci_df))
  expect_lte(x$ci_df, 399 + h$ci_df)
  expect_false(isTRUE(all.equal(x$ci_df, 399)))
})

# --- guard: no constructor call can omit it ---------------------------------

test_that("every constructor call in R/ passes ci_df", {
  r_dir <- testthat::test_path("..", "..", "R")
  skip_if_not(dir.exists(r_dir), "package source not available (installed copy)")
  missing <- character(0)
  for (f in list.files(r_dir, pattern = "[.]R$", full.names = TRUE)) {
    exprs <- parse(f, keep.source = TRUE)
    pd <- utils::getParseData(exprs)
    calls <- pd[pd$token == "SYMBOL_FUNCTION_CALL" &
      pd$text %in% c("new_creel_estimates", "new_creel_estimates_mor"), ]
    for (i in seq_len(nrow(calls))) {
      expr_id <- pd$parent[pd$id == pd$parent[pd$id == calls$id[i]]]
      args <- pd$text[pd$parent == expr_id & pd$token == "SYMBOL_SUB"]
      if (!"ci_df" %in% args) missing <- c(missing, paste0(basename(f), ":", calls$line1[i]))
    }
  }
  expect_identical(missing, character(0))
})

test_that("no estimate carries its df on the table as well as in the slot (GH #705)", {
  # Species rows record their df as an attribute until the constructor takes
  # it. Left on the table, it made a harvest and a catch table with equal
  # columns compare unequal once rates had different dfs.
  d <- make_sectioned_species_design()
  for (x in list(
    quiet(estimate_catch_rate(d, by = species)),
    quiet(estimate_harvest_rate(d, by = species)),
    quiet(estimate_total_catch(d, by = species)),
    quiet(estimate_total_harvest(d, by = species)),
    quiet(estimate_total_release(d, by = species)),
    quiet(estimate_catch_rate(ms_design(), by = species)),
    quiet(estimate_catch_rate(ms_design(), by = species, estimator = "mor", use_trips = "complete"))
  )) {
    expect_null(attr(x$estimates, "ci_df"))
  }
})

test_that("a group with df 0 has NA bounds and one warning, not NaN or Inf (GH #705)", {
  # A gear met on one weekday and one weekend day: 2 days minus 2 strata is 0
  # df, so there is no t distribution to read. Its estimate and SE stand; its
  # bounds are NA and a warning names it, once (decision on #705, 2026-11-25).
  data("example_calendar", package = "tidycreel")
  data("example_counts", package = "tidycreel")
  data("example_interviews", package = "tidycreel")
  iv <- example_interviews
  cal <- example_calendar
  wd <- cal$date[cal$day_type == "weekday" & cal$date %in% iv$date][1]
  we <- cal$date[cal$day_type == "weekend" & cal$date %in% iv$date][1]
  extra <- iv[rep(1, 12), ]
  extra$date <- rep(c(wd, we), 6)
  # Catches that vary, so the group's SE is a real one: copies of one trip
  # gave a constant ratio and an SE of rounding noise, exactly 0 on some
  # platforms, where Satterthwaite rightly reports Inf df.
  extra$catch_total <- c(0, 3, 1, 5, 2, 4, 6, 1, 3, 0, 2, 7)
  iv <- rbind(iv, extra)
  iv$gear <- "common"
  iv$gear[(nrow(iv) - 11):nrow(iv)] <- "rare"
  d <- creel_design(cal, date = date, strata = day_type) # nolint: object_usage_linter
  d <- quiet(add_counts(d, example_counts)) # nolint: object_usage_linter
  d <- quiet(add_interviews( # nolint: object_usage_linter
    d, iv,
    catch = catch_total, effort = hours_fished, # nolint: object_usage_linter
    trip_status = trip_status, trip_duration = trip_duration # nolint: object_usage_linter
  ))

  n_warn <- 0L
  r <- withCallingHandlers(
    suppressMessages(estimate_catch_rate(d, by = gear, use_trips = "all")),
    creel_warning_zero_df_interval = function(w) {
      n_warn <<- n_warn + 1L
      expect_match(conditionMessage(w), "gear=rare")
    },
    warning = function(w) invokeRestart("muffleWarning")
  )
  expect_identical(n_warn, 1L)
  rare <- r$estimates$gear == "rare"
  expect_true(is.finite(r$estimates$estimate[rare]) && r$estimates$se[rare] > 1e-6)
  expect_true(is.na(r$estimates$ci_lower[rare]) && is.na(r$estimates$ci_upper[rare]))
  expect_false(is.nan(r$estimates$ci_lower[rare]))
  # The other group keeps its interval.
  expect_true(all(is.finite(c(r$estimates$ci_lower[!rare], r$estimates$ci_upper[!rare]))))
})
