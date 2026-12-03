# check_interview_weighting() ------------------------------------------------

#' Check whether interviews are self-weighting within each day
#'
#' Compares, day by day, how many interviews were taken with how many anglers
#' were counted, and flags strata where a catch rate computed with equal
#' interview weights may be biased.
#'
#' @param design A [creel_design()] with counts attached by [add_counts()] and
#'   interviews attached by [add_interviews()].
#' @param cv_threshold Coefficient of variation of the interview fraction
#'   across a stratum's days above which the fraction counts as uneven.
#'   Default `0.5`.
#' @param z_threshold How many standard errors the two rates must differ by
#'   before a stratum is flagged. Default `2`.
#' @param warn Logical. Warn when any stratum is flagged. Default `TRUE`.
#'
#' @details
#' Within a stratum, every interview gets the same weight. The catch rate is
#' then a ratio of totals over the stratum only if the interviews are
#' self-weighting within the day: either every angler present is interviewed,
#' or the number of interviews on a day is proportional to the number of
#' anglers fishing it. Clerks often take a fixed number of interviews a day
#' instead, so a busy day counts for no more than a quiet one. When the catch
#' rate is also related to how busy the day is, the equal-weight rate is
#' biased (Lohr 2022, sec. 7.2.2): in a simulation with ten interviews a day
#' and lower rates on crowded days, by about 20 percent. Either condition
#' alone gives about no bias.
#'
#' For each stratum this function computes, over the days that have both
#' interviews and counts:
#' \itemize{
#'   \item the interview fraction \eqn{f_d = m_d / M_d}, interviews taken
#'     over the day's mean count, standing in for the anglers present;
#'   \item the equal-weight rate \eqn{\hat{R} = \sum_d c_d / \sum_d e_d},
#'     the form the estimators use, with \eqn{c_d} and \eqn{e_d} the day's
#'     interviewed catch and effort, and its standard error with days as
#'     clusters;
#'   \item the two-stage rate \eqn{\hat{R}_w = \sum_d w_d c_d / \sum_d w_d
#'     e_d} with \eqn{w_d = M_d / m_d}, the second-stage weight of Lohr (2022,
#'     secs. 5.3 and 6.4) with the count standing in for the anglers present.
#' }
#' A stratum is flagged when the interview fraction is uneven
#' (`cv_fraction > cv_threshold`) and the two rates differ by more than
#' `z_threshold` standard errors of their difference. The two rates come from
#' the same days, so the difference's SE is taken from its per-day
#' linearisation with days as clusters, \eqn{u_d = (c_d - \hat{R} e_d) / \sum
#' e - w_d (c_d - \hat{R}_w e_d) / \sum w e}, not from the SE of either rate,
#' which also carries the day-to-day variation they share. This is a screen,
#' not a test: the count is a proxy for the anglers present, and the weights
#' are treated as known. A flag says the equal-weight rate
#' depends on how interviews were spread over busy and quiet days; it does not
#' estimate the bias exactly.
#'
#' In 200 simulated seasons of 15 days, with 10 to 150 anglers a day, the
#' screen flagged 86 percent of seasons with ten interviews a day and lower
#' rates on crowded days (a bias of about 20 percent), 7 percent of seasons
#' with ten interviews a day and the same rate every day, and none with
#' interviews proportional to the anglers present.
#'
#' The rate checked is the complete-trip ratio of means: interviews are
#' complete trips when the design records trip status, with a catch and a
#' positive effort. A mean-of-ratios rate, the default for roving designs, or
#' one over all trips is a different estimator on a different sample, and this
#' check says nothing direct about it. Days with interviews but no count, or a
#' count of zero, give no weight and are counted in `n_days_uncounted`.
#'
#' @return A data frame with one row per stratum that has usable interviews:
#' \describe{
#'   \item{strata columns}{The stratum.}
#'   \item{`n_days`}{Days with both interviews and counts.}
#'   \item{`n_days_uncounted`}{Days with interviews but no count, or a count
#'     of zero.}
#'   \item{`n_interviews`}{Interviews on the compared days.}
#'   \item{`cv_fraction`}{CV of the interview fraction across those days.}
#'   \item{`rate`, `rate_se`}{The equal-weight catch rate and its SE.}
#'   \item{`rate_weighted`}{The rate with second-stage weights.}
#'   \item{`difference_se`}{SE of `rate - rate_weighted`.}
#'   \item{`relative_difference`}{`(rate - rate_weighted) / rate_weighted`;
#'     `NA` when `rate_weighted` is zero.}
#'   \item{`flagged`}{`TRUE` when both conditions above hold.}
#' }
#'
#' @references
#' Lohr, S.L. 2022. Sampling: Design and Analysis, 3rd ed. CRC Press, Boca
#' Raton, FL.
#'
#' @seealso [estimate_catch_rate()], [check_interview_coverage()]
#' @family "Reporting & Diagnostics"
#' @export
#'
#' @examples
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_counts(design, example_counts)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, trip_status = trip_status
#' )
#' check_interview_weighting(design)
check_interview_weighting <- function(design, cv_threshold = 0.5, z_threshold = 2, warn = TRUE) {
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}."
    ))
  }
  checkmate::assert_number(cv_threshold, lower = 0, finite = TRUE)
  checkmate::assert_number(z_threshold, lower = 0, finite = TRUE)
  checkmate::assert_flag(warn)
  if (is.null(design$counts) || is.null(design$count_col)) {
    creel_abort(c(
      "{.arg design} has no counts to compare the interviews with.",
      "i" = "Attach them with {.fn add_counts}."
    ))
  }
  if (is.null(design$interviews) || is.null(design$catch_col) ||
        is.null(design$angler_effort_col)) {
    creel_abort(c(
      "{.arg design} has no interviews with catch and effort.",
      "i" = "Attach them with {.fn add_interviews}."
    ))
  }

  date_col <- design$date_col
  strata <- design$strata_cols %||% character(0)

  # Each day's anglers present, by its mean count, within its stratum: a
  # calendar may hold several strata on one date. Sections are counted
  # separately, so a day's count is the sum of its sections' means.
  counts <- design$counts
  cnt <- counts[[design$count_col]]
  ok <- !is.na(cnt)
  count_strata <- intersect(strata, names(counts))
  key_cols <- c(date_col, count_strata, intersect(design$section_col %||% character(0), names(counts)))
  per_unit <- stats::aggregate(
    list(count = cnt[ok]),
    by = lapply(counts[ok, key_cols, drop = FALSE], as.character),
    FUN = mean
  )
  unit_day <- per_unit[[date_col]]
  if (length(count_strata) > 0L) {
    unit_day <- paste(unit_day, group_key(per_unit, count_strata), sep = "\u001e") # nolint: object_usage_linter
  }
  day_count <- tapply(per_unit$count, unit_day, sum)

  # The interviews a catch rate uses.
  iv <- design$interviews
  y <- iv[[design$catch_col]]
  x <- iv[[design$angler_effort_col]]
  keep <- !is.na(y) & !is.na(x) & x > 0
  if (!is.null(design$trip_status_col)) {
    keep <- keep & iv[[design$trip_status_col]] %in% "complete"
  }
  iv <- iv[keep, , drop = FALSE]
  if (nrow(iv) == 0L) {
    creel_abort(c(
      "{.arg design} has no interviews a catch rate uses.",
      "i" = "Interviews need a catch, a positive effort and, when the design records \\
             trip status, a complete trip."
    ))
  }
  # The interviews' own date column (add_interviews(date_col =) may name it
  # apart from the calendar's), matched to the count of the same stratum.
  day <- as.character(iv[[interview_psu_col(design, iv)]]) # nolint: object_usage_linter
  h <- if (length(strata) > 0L) group_key(iv, strata) else rep("all", nrow(iv)) # nolint: object_usage_linter
  if (length(count_strata) > 0L) {
    day <- paste(day, group_key(iv, count_strata), sep = "\u001e") # nolint: object_usage_linter
  }

  rows <- lapply(unique(h), function(g) {
    in_g <- h == g
    d_all <- day[in_g]
    m <- tapply(rep(1, sum(in_g)), d_all, sum)
    cs <- tapply(iv[[design$catch_col]][in_g], d_all, sum)
    es <- tapply(iv[[design$angler_effort_col]][in_g], d_all, sum)
    big_m <- day_count[names(m)]
    counted <- !is.na(big_m) & big_m > 0
    m <- m[counted]
    cs <- cs[counted]
    es <- es[counted]
    big_m <- big_m[counted]
    n_d <- length(m)

    rate <- sum(cs) / sum(es)
    # Days as clusters, with replacement: the linearised ratio's SE.
    z <- cs - rate * es
    rate_se <- if (n_d >= 2L) sqrt(n_d / (n_d - 1) * sum(z^2)) / sum(es) else NA_real_
    w <- big_m / m
    rate_w <- sum(w * cs) / sum(w * es)
    # The difference of the two ratios, linearised per day: both come from the
    # same days, so most of the day-to-day variation cancels.
    u <- z / sum(es) - w * (cs - rate_w * es) / sum(w * es)
    diff_se <- if (n_d >= 2L) sqrt(n_d / (n_d - 1) * sum((u - mean(u))^2)) else NA_real_
    f <- m / big_m
    cv_f <- if (n_d >= 2L) stats::sd(f) / mean(f) else NA_real_
    flagged <- isTRUE(cv_f > cv_threshold) &&
      isTRUE(abs(rate - rate_w) > z_threshold * diff_se)

    out <- iv[which(in_g)[1L], strata, drop = FALSE]
    cbind(out, data.frame(
      n_days = n_d,
      n_days_uncounted = sum(!counted),
      n_interviews = as.integer(sum(m)),
      cv_fraction = unname(cv_f),
      rate = rate,
      rate_se = rate_se,
      rate_weighted = unname(rate_w),
      difference_se = unname(diff_se),
      relative_difference = if (rate_w > 0) unname((rate - rate_w) / rate_w) else NA_real_,
      flagged = flagged,
      stringsAsFactors = FALSE
    ), row.names = NULL)
  })
  result <- do.call(rbind, rows)
  rownames(result) <- NULL

  if (warn && any(result$flagged)) {
    bad <- result[result$flagged, , drop = FALSE]
    labels <- if (length(strata) > 0L) group_key(bad, strata) else "all" # nolint: object_usage_linter
    labels <- gsub("\u001f", " / ", labels, fixed = TRUE)
    creel_warn(
      c(
        "!" = "Interviews are not self-weighting within the day in {length(labels)} stratum/strata.",
        "x" = "Interviews per angler counted vary across days, and the catch rate \\
               changes when busy days are weighted up: {.val {labels}}.",
        "i" = "The estimators weight every interview in a stratum equally, so \\
               their rate leans toward heavily interviewed days (Lohr 2022, \\
               sec. 7.2.2). Take interviews in proportion to anglers present. \\
               See {.code ?check_interview_weighting}."
      ),
      class = c("creel_warning_interview_weighting", "creel_warning")
    )
  }
  result
}
