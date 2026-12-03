#' Stratified sample size under proportional allocation
#'
#' Internal. The arithmetic behind [creel_n_effort()] and [creel_n_camera()],
#' which are the same computation reached through two vocabularies: sampling
#' days for angler contact, and camera-days for a camera deployment. They were
#' separate copies of this body until #295, at which point they had already
#' drifted once -- #234 removed a warning that existed in the camera copy only
#' and left the two byte-identical. Keeping one implementation is what stops a
#' future fix landing in one twin and not the other, a failure mode this package
#' has hit repeatedly with the three near-twin `creel-estimates-total-*.R`
#' files.
#'
#' Argument validation lives here too, so both entry points refuse the same
#' inputs with the same messages. The checkmate assertions name the argument
#' (`N_h`, `ybar_h`, ...), and those names are identical in both entry points
#' and here, so the messages callers see are unchanged by the extraction.
#'
#' @inheritParams creel_n_effort
#'
#' @return A named integer vector: one element per stratum, plus `total` and
#'   `allocated`. See [creel_n_effort()] for what those two mean and why both
#'   are reported.
#'
#' @keywords internal
#' @noRd
stratified_n_proportional <- function(
  cv_target,
  N_h, # nolint: object_name_linter
  ybar_h, # nolint: object_name_linter
  s2_h # nolint: object_name_linter
) {
  # nolint: object_name_linter
  checkmate::assert_number(cv_target, lower = 1e-6, upper = 1.0)
  checkmate::assert_numeric(N_h, lower = 1, min.len = 1, names = "named") # nolint: object_name_linter
  checkmate::assert_numeric(ybar_h, lower = 0, len = length(N_h)) # nolint: object_name_linter
  checkmate::assert_numeric(s2_h, lower = 0, len = length(N_h)) # nolint: object_name_linter

  E_total <- sum(N_h * ybar_h) # nolint: object_name_linter
  V_0 <- (cv_target * E_total)^2 # nolint: object_name_linter
  s_h <- sqrt(s2_h) # nolint: object_name_linter

  # Cochran (1977) eq. 5.25 -- FPC omitted (intentional; see @details)
  numerator <- sum(N_h * s_h)^2 # nolint: object_name_linter
  denominator <- V_0 + sum(N_h * s2_h) # nolint: object_name_linter
  n_total <- ceiling(numerator / denominator)

  # Proportional allocation per stratum
  w_h <- N_h / sum(N_h) # nolint: object_name_linter
  n_h <- ceiling(n_total * w_h) # nolint: object_name_linter
  names(n_h) <- names(N_h) # nolint: object_name_linter

  storage.mode(n_h) <- "integer" # nolint: object_name_linter
  storage.mode(n_total) <- "integer"

  # Two different quantities, both wanted, so both are named (GH #195).
  # `total` is Cochran's n, solved from the variance equation before allocation.
  # `allocated` is what actually gets sampled: each stratum is ceiling-ed on its
  # own, so the parts sum to as much as k-1 more than n for k strata. Reporting
  # only `total` beside per-stratum rows invited it to be read as their sum,
  # which it is not, and under-books the survey by the difference.
  n_allocated <- sum(n_h)
  storage.mode(n_allocated) <- "integer"

  c(n_h, total = n_total, allocated = n_allocated) # nolint: object_name_linter
}


#' Calculate sampling days required to achieve a target CV on effort
#'
#' Uses the stratified sample size formula from McCormick & Quist (2017) to
#' determine how many sampling days are needed to achieve a target coefficient of
#' variation on the effort estimate, given pilot variance estimates per day-type
#' stratum.
#'
#' @param cv_target Numeric scalar. Target coefficient of variation for the
#'   effort estimate (e.g., 0.20 for 20 percent). Must be in (0, 1].
#' @param N_h Named numeric vector. Total available days per stratum (e.g.,
#'   `c(weekday = 65, weekend = 28)`). Values must be >= 1.
#' @param ybar_h Numeric vector of same length as `N_h`. Pilot mean effort per
#'   day per stratum (e.g., angler-hours per day). Values must be >= 0.
#' @param s2_h Numeric vector of same length as `N_h`. Pilot variance of
#'   effort per day per stratum. Values must be >= 0.
#'
#' @details
#' Implements Cochran (1977) equation 5.25 under proportional allocation, as
#' applied to creel surveys by McCormick & Quist (2017). The finite-population
#' correction (FPC) factor is intentionally omitted (standard practice for
#' pre-season planning where the goal is to determine how many days to sample,
#' not to assess precision of a completed survey).
#'
#' The per-stratum sample sizes `n_h` are computed from the total `n_total`
#' under proportional allocation: `n_h = ceiling(n_total * N_h / sum(N_h))`.
#' Because each stratum is ceiling-ed independently, `sum(n_h)` may exceed
#' `n_total`.
#'
#' @return A named integer vector. Elements named after strata in `N_h` give the
#'   sampling days required per stratum; element `"total"` gives Cochran's
#'   overall sample size *before* proportional allocation, and `"allocated"`
#'   the sum of the per-stratum values actually returned.
#'
#'   `"allocated"` is the number of sampling days the returned allocation
#'   commits to, and is the one to budget against. It is greater than or equal
#'   to `"total"`: each stratum is rounded up independently, so the parts can
#'   sum to as much as `k - 1` more than the unallocated optimum for `k`
#'   strata. Rounding up is deliberate -- it keeps every stratum at or better
#'   than its share of `cv_target`.
#'
#' @references
#' McCormick, J.L. and Quist, M.C. 2017. Sample size estimation for on-site
#' creel surveys. North American Journal of Fisheries Management 37:970-983.
#' \doi{10.1080/02755947.2017.1342723}
#'
#' Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York.
#'
#' @family "Planning & Sample Size"
#' @export
#'
#' @examples
#' # Two-stratum weekday/weekend example
#' creel_n_effort(
#'   cv_target = 0.20,
#'   N_h = c(weekday = 65, weekend = 28),
#'   ybar_h = c(50, 60),
#'   s2_h = c(400, 500)
#' )
creel_n_effort <- function(cv_target, N_h, ybar_h, s2_h) {
  stratified_n_proportional(
    cv_target = cv_target,
    N_h = N_h, # nolint: object_name_linter
    ybar_h = ybar_h, # nolint: object_name_linter
    s2_h = s2_h # nolint: object_name_linter
  )
}


#' Calculate sampling days required under Neyman-optimal allocation
#'
#' Determines how many sampling days are needed to achieve a target coefficient
#' of variation on the effort estimate, then allocates those days across strata
#' using Neyman (optimal) allocation. Unlike [creel_n_effort()], which distributes
#' days proportionally to stratum size, this function concentrates days in strata
#' with higher between-day variance, minimising total days for a given precision.
#'
#' @param cv_target Numeric scalar. Target coefficient of variation for the
#'   effort estimate (e.g., 0.20 for 20 percent). Must be in (0, 1].
#' @param N_h Named numeric vector. Total available days per stratum (e.g.,
#'   `c(weekday = 65, weekend = 28)`). Values must be >= 1.
#' @param ybar_h Numeric vector of same length as `N_h`. Pilot mean effort per
#'   day per stratum (e.g., angler-hours per day). Values must be >= 0.
#' @param s2_h Numeric vector of same length as `N_h`. Pilot variance of
#'   effort per day per stratum. Values must be >= 0.
#' @param cost_ratio Numeric scalar or named numeric vector of same length as
#'   `N_h`. Relative cost of sampling one day in each stratum. Default `1`
#'   (equal costs). When costs differ across strata, days are preferentially
#'   allocated to cheaper, high-variance strata. Values must be > 0.
#'
#' @details
#' **Total sample size** uses the cost-generalised Cochran (1977) formula
#' (eq. 5.25 / 5.34 with finite-population correction):
#'
#' \deqn{n = \left\lceil \frac{A \cdot C}{V_0 + \sum_h N_h s_h^2}
#'   \right\rceil}
#'
#' where \eqn{A = \sum_h N_h s_h / \sqrt{c_h}},
#' \eqn{C = \sum_h N_h s_h \sqrt{c_h}},
#' \eqn{V_0 = (CV_{target} \cdot \hat{E})^2}, \eqn{\hat{E} = \sum_h N_h
#' \bar{y}_h}, and \eqn{s_h = \sqrt{s_h^2}}. When all \eqn{c_h = 1}
#' (equal costs) this reduces to \eqn{(\sum_h N_h s_h)^2 / (V_0 + \sum_h N_h
#' s_h^2)}, which gives the same `n_total` as [creel_n_effort()] (per-stratum
#' allocation differs: Neyman uses \eqn{n_h \propto N_h s_h} vs proportional
#' \eqn{n_h \propto N_h}).
#'
#' **Per-stratum allocation** uses the cost-adjusted Neyman formula (Cochran
#' 1977 eq. 5.30):
#'
#' \deqn{n_h = \left\lceil n \cdot
#'   \frac{N_h s_h / \sqrt{c_h}}{\sum_h N_h s_h / \sqrt{c_h}} \right\rceil}
#'
#' where \eqn{c_h} is the relative sampling cost for stratum \eqn{h}. With
#' equal costs (\code{cost_ratio = 1}), this reduces to the standard Neyman
#' formula \eqn{n_h \propto N_h s_h}.
#'
#' Because each stratum is ceiling-ed independently, `sum(n_h)` may slightly
#' exceed `n_total`.
#'
#' @return A named integer vector. Elements named after strata in `N_h` give the
#'   optimal sampling days per stratum; element `"total"` gives Cochran's
#'   overall sample size *before* allocation, and `"allocated"` the sum of the
#'   per-stratum values actually returned. Budget against `"allocated"`; see
#'   [creel_n_effort()] for why the two differ.
#'
#' @references
#' Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York.
#'
#' McCormick, J.L. and Quist, M.C. 2017. Sample size estimation for on-site
#' creel surveys. North American Journal of Fisheries Management 37:970-983.
#' \doi{10.1080/02755947.2017.1342723}
#'
#' @family "Planning & Sample Size"
#' @seealso [creel_n_effort()] for proportional allocation,
#'   [reallocate_strata()] to re-allocate a fixed day budget.
#' @export
#'
#' @examples
#' # Two-stratum weekday/weekend example
#' optimal_n(
#'   cv_target = 0.20,
#'   N_h   = c(weekday = 65, weekend = 28),
#'   ybar_h = c(50, 60),
#'   s2_h   = c(400, 500)
#' )
#'
#' # Weekend sampling costs twice as much -- shift days toward weekdays
#' optimal_n(
#'   cv_target  = 0.20,
#'   N_h        = c(weekday = 65, weekend = 28),
#'   ybar_h     = c(50, 60),
#'   s2_h       = c(400, 500),
#'   cost_ratio = c(weekday = 1, weekend = 2)
#' )
optimal_n <- function(cv_target, N_h, ybar_h, s2_h, cost_ratio = 1) {
  # nolint: object_name_linter
  checkmate::assert_number(cv_target, lower = 1e-6, upper = 1.0)
  checkmate::assert_numeric(N_h, lower = 1, min.len = 1, names = "named") # nolint: object_name_linter
  checkmate::assert_numeric(ybar_h, lower = 0, len = length(N_h)) # nolint: object_name_linter
  checkmate::assert_numeric(s2_h, lower = 0, len = length(N_h)) # nolint: object_name_linter
  checkmate::assert_numeric(cost_ratio, lower = 1e-6, any.missing = FALSE)
  if (length(cost_ratio) == 1L) {
    cost_ratio <- rep(cost_ratio, length(N_h))
  }
  checkmate::assert_numeric(cost_ratio, lower = 1e-6, len = length(N_h), any.missing = FALSE)

  # Reorder named cost_ratio to match N_h strata order; unnamed stays positional.
  if (!is.null(names(cost_ratio))) {
    cost_ratio <- cost_ratio[names(N_h)] # nolint: object_name_linter
    if (anyNA(cost_ratio)) {
      creel_abort(
        "{.arg cost_ratio} names must match strata names in {.arg N_h}."
      )
    }
  }

  # nolint start: object_name_linter
  E_total <- sum(N_h * ybar_h)
  if (E_total <= 0) {
    creel_abort(
      "sum(N_h * ybar_h) must be > 0; CV of a zero total is undefined."
    )
  }
  if (sum(s2_h) == 0) {
    creel_abort(
      "All {.arg s2_h} are zero; no variance to allocate. Provide at least one s2_h > 0."
    )
  }

  V_0 <- (cv_target * E_total)^2
  s_h <- sqrt(s2_h)

  # Cochran (1977) eq. 5.25/5.34 with FPC -- equal costs reduces to creel_n_effort n_total
  A <- sum(N_h * s_h / sqrt(cost_ratio))
  C_cost <- sum(N_h * s_h * sqrt(cost_ratio))
  denominator <- V_0 + sum(N_h * s2_h)
  n_total <- max(ceiling(A * C_cost / denominator), 1L)

  # Neyman allocation with optional cost adjustment (Cochran eq. 5.24 / 5.30)
  neyman_w <- N_h * s_h / sqrt(cost_ratio)
  n_h <- ceiling(n_total * neyman_w / sum(neyman_w))
  names(n_h) <- names(N_h)

  storage.mode(n_h) <- "integer"
  # nolint end: object_name_linter
  storage.mode(n_total) <- "integer"

  # See creel_n_effort(): `total` is Cochran's n before allocation, `allocated`
  # is the sum of the independently ceiling-ed strata (GH #195).
  n_allocated <- sum(n_h)
  storage.mode(n_allocated) <- "integer"

  c(n_h, total = n_total, allocated = n_allocated) # nolint: object_name_linter
}


#' Calculate interviews required to achieve a target CV on CPUE
#'
#' Determines the number of interviews needed to achieve a target coefficient of
#' variation on a CPUE (catch-per-unit-effort) ratio estimate, using the
#' ratio-estimator variance approximation from Cochran (1977).
#'
#' @param cv_catch Numeric scalar. Pilot coefficient of variation of catch per
#'   interview (the numerator of the CPUE ratio). Must be > 0.
#' @param cv_effort Numeric scalar. Pilot coefficient of variation of effort per
#'   interview (the denominator of the CPUE ratio). Must be > 0.
#' @param rho Numeric scalar. Pilot correlation between catch and effort per
#'   interview. Must be in \[-1, 1\]. Default is 0 (conservative; over-estimates
#'   required n when catch and effort are positively correlated).
#' @param cv_target Numeric scalar. Target coefficient of variation for the CPUE
#'   estimate. Must be in (0, 1].
#' @param deff Numeric scalar (> 0). Design effect of the catch rate: the
#'   factor by which its variance exceeds that of a simple random sample of the
#'   same number of interviews. Default 1, which is optimistic; see Details.
#'
#' @details
#' Implements the ratio-estimator variance approximation from Cochran (1977,
#' Chapter 6) parameterised in terms of coefficients of variation rather than
#' raw variances, which is more natural for pre-season planning:
#'
#' \deqn{n = \left\lceil \frac{CV_{catch}^2 + CV_{effort}^2
#'   - 2 \rho \cdot CV_{catch} \cdot CV_{effort}}{CV_{target}^2} \right\rceil}
#'
#' Setting `rho = 0` (the default) is conservative: it over-estimates the
#' required sample size when catch and effort are positively correlated. Users
#' with pilot data should supply the observed correlation to obtain a less
#' conservative estimate.
#'
#' The result is floored at 1L to ensure at least one interview is recommended.
#'
#' **Interviews are clustered on days**
#'
#' The formula treats every interview as an independent draw. The catch rate
#' [estimate_catch_rate()] reports is not one: its variance is computed with
#' the sampled day as the cluster, so interviews on one day count for less
#' when catch rates vary from day to day. `deff` multiplies the required
#' number of interviews by the design effect (Lohr 2022, sec. 7.4; Lumley
#' 2010, sec. 1.1.4):
#' \deqn{n = \left\lceil \textit{deff} \cdot \frac{CV_{catch}^2 +
#'   CV_{effort}^2 - 2 \rho \cdot CV_{catch} \cdot CV_{effort}}{CV_{target}^2}
#'   \right\rceil}
#' With `deff = 1` the plan promises more precision than the estimate will
#' report whenever rates vary between days. [creel_deff_cpue()] measures
#' `deff`, together with `cv_catch`, `cv_effort` and `rho`, from a pilot or
#' earlier season's design. A design effect holds for the number of
#' interviews per day it was measured at: taking more interviews on the same
#' days raises it.
#'
#' @return An integer scalar (>= 1): number of interviews required.
#'
#' @references
#' Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York. Chapter 6
#' (ratio estimator variance approximation).
#'
#' Lohr, S.L. 2022. Sampling: Design and Analysis, 3rd ed. CRC Press, Boca
#' Raton, FL. Section 7.4 (design effects).
#'
#' Lumley, T. 2010. Complex Surveys: A Guide to Analysis Using R. Wiley,
#' Hoboken, NJ. Section 1.1.4.
#'
#' @family "Planning & Sample Size"
#' @export
#'
#' @examples
#' # rho = 0 (conservative, no pilot correlation data)
#' creel_n_cpue(cv_catch = 0.8, cv_effort = 0.5, rho = 0, cv_target = 0.20)
#'
#' # With known positive correlation (smaller n)
#' creel_n_cpue(cv_catch = 0.8, cv_effort = 0.5, rho = 0.5, cv_target = 0.20)
#'
#' # Interviews clustered on days, with a design effect of 2 (GH #699)
#' creel_n_cpue(cv_catch = 0.8, cv_effort = 0.5, rho = 0.5, cv_target = 0.20, deff = 2)
creel_n_cpue <- function(cv_catch, cv_effort, rho = 0, cv_target, deff = 1) {
  checkmate::assert_number(cv_catch, lower = 1e-6)
  checkmate::assert_number(cv_effort, lower = 1e-6)
  checkmate::assert_number(rho, lower = -1.0, upper = 1.0)
  checkmate::assert_number(cv_target, lower = 1e-6, upper = 1.0)
  checkmate::assert_number(deff, lower = 1e-6, finite = TRUE)

  # Cochran (1977) ratio estimator variance approximation, solved for n, and
  # inflated by the design effect of day-clustered interviews (GH #699).
  numerator <- cv_catch^2 + cv_effort^2 - 2 * rho * cv_catch * cv_effort
  n <- ceiling(deff * numerator / cv_target^2)
  n <- max(n, 1L)

  storage.mode(n) <- "integer"
  n
}


#' Calculate camera-days required to achieve a target CV
#'
#' Uses the stratified sample size formula from Cochran (1977) to determine how
#' many camera-days are needed to achieve a target coefficient of variation on
#' the camera-effort estimate, given pilot mean and variance estimates per
#' day-type stratum.
#'
#' @param cv_target Numeric scalar. Target coefficient of variation for the
#'   camera-effort estimate (e.g., 0.20 for 20 percent). Must be in (0, 1].
#' @param N_h Named numeric vector. Total available days per stratum (e.g.,
#'   `c(weekday = 65, weekend = 28)`). Values must be >= 1.
#' @param ybar_h Numeric vector of same length as `N_h`. Pilot mean camera
#'   count per day per stratum. Values must be >= 0.
#' @param s2_h Numeric vector of same length as `N_h`. Pilot variance of
#'   camera counts per day per stratum. Values must be >= 0.
#'
#' @details
#' Implements Cochran (1977) equation 5.25 under proportional allocation. The
#' finite-population correction (FPC) factor is intentionally omitted (standard
#' practice for pre-season planning where the goal is to determine how many days
#' to deploy cameras, not to assess precision of a completed survey).
#'
#' The per-stratum sample sizes `n_h` are computed from the total `n_total`
#' under proportional allocation: `n_h = ceiling(n_total * N_h / sum(N_h))`.
#' Because each stratum is ceiling-ed independently, `sum(n_h)` may exceed
#' `n_total`.
#'
#' **Feltz-Middaugh (2025) empirical benchmark.** That study reports the
#' camera-day schedules at which a low-frequency time-lapse deployment
#' performed acceptably. Its two headline scenarios are, per **month**:
#' - *well-performing* (under 20 percent error in at least 80 percent of
#'   simulations): 12 weekdays and 7 weekend days, both at 1 count/day;
#' - *best-performing* (under 10 percent error in at least 80 percent of
#'   simulations): 18 weekdays at 2 counts/day and 8 weekend days at
#'   4 counts/day.
#'
#' These are reported here as design context, not applied as a check. The
#' function cannot judge a computed `n_h` against them: `N_h` is the whole
#' survey period rather than a month, nothing here knows the counts per day
#' the schedule assumes, the error bands are fixed by the study rather than
#' taken from `cv_target`, and the simulations measured boat-trailer counts on
#' six Arkansas reservoirs, whereas `ybar_h` and `s2_h` are whatever the caller
#' piloted. Compare against them by hand, after converting to the same units.
#'
#' Earlier versions warned when `n_h` fell below 12 or 7, choosing which
#' benchmark to apply by matching the substring `"weekday"` or `"weekend"` in
#' the stratum name. That comparison was between a period-scale allocation and
#' a per-month recommendation, so it under-fired by roughly the number of
#' months in the survey (#234). No sample size ever changed: the check only
#' ever emitted a warning.
#'
#' @return A named integer vector. Elements named after strata in `N_h` give the
#'   camera-days required per stratum; element `"total"` gives Cochran's
#'   overall sample size *before* proportional allocation, and `"allocated"`
#'   the sum of the per-stratum values actually returned. Budget against
#'   `"allocated"`; see [creel_n_effort()] for why the two differ.
#'
#' @references
#' Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York.
#'
#' Feltz, C.J. and Middaugh, C.R. 2025. Improving efficiency of estimating
#' angler effort using low-frequency time-lapse camera data. North American
#' Journal of Fisheries Management 45:322-332.
#'
#' @seealso [creel_n_effort()] for the equivalent function for angler-contact
#'   sampling days.
#'
#' @family "Planning & Sample Size"
#' @export
#'
#' @examples
#' # Two-stratum weekday/weekend example
#' creel_n_camera(
#'   cv_target = 0.20,
#'   N_h = c(weekday = 65, weekend = 28),
#'   ybar_h = c(15, 20),
#'   s2_h = c(625, 900)
#' )
creel_n_camera <- function(cv_target, N_h, ybar_h, s2_h) {
  stratified_n_proportional(
    cv_target = cv_target,
    N_h = N_h, # nolint: object_name_linter
    ybar_h = ybar_h, # nolint: object_name_linter
    s2_h = s2_h # nolint: object_name_linter
  )
}


#' Estimate statistical power to detect a change in CPUE between seasons
#'
#' Calculates the probability of detecting a fractional change in CPUE given a
#' target sample size per season, a historical CV, and a significance level.
#' Uses a two-sample normal approximation with equal group sizes.
#'
#' @param n Integerish scalar (>= 1). Number of interviews per season.
#' @param cv_historical Numeric scalar (> 0). Per-interview coefficient of
#'   variation of CPUE from historical or pilot data: the spread of the ratio
#'   estimator's per-interview residual, \eqn{\sqrt{CV_{catch}^2 +
#'   CV_{effort}^2 - 2 \rho CV_{catch} CV_{effort}}} in [creel_n_cpue()]'s
#'   terms. Not the CV of individual catch/effort ratios, which differs when
#'   effort varies, and not the CV of a season's estimate, which already
#'   divides by the sample size.
#' @param delta_pct Numeric scalar (> 0). Fractional change to detect, expressed
#'   as a proportion — e.g., 0.20 for a 20 percent change. Note: this is a
#'   fraction, not a percentage point.
#' @param alpha Numeric scalar in (0, 0.5]. Type I error rate. Default is 0.05.
#' @param alternative Character. Either `"two.sided"` (default) or `"one.sided"`.
#' @param deff Numeric scalar (> 0). Design effect of each season's catch rate,
#'   as in [creel_n_cpue()]. Default 1, which is optimistic when rates vary
#'   between days; [creel_deff_cpue()] measures it.
#'
#' @details
#' Implements the two-sample normal approximation for power under equal group
#' sizes, parameterised in terms of the CV:
#'
#' \deqn{ncp = |\delta| \cdot \sqrt{n / (2 \cdot \textit{deff})} \, / \, CV_{historical}}
#'
#' For `alternative = "two.sided"`:
#' \deqn{power = \Phi(ncp - z_{\alpha/2}) + \Phi(-ncp - z_{\alpha/2})}
#'
#' For `alternative = "one.sided"`:
#' \deqn{power = \Phi(ncp - z_{\alpha})}
#'
#' where `delta` is the fractional effect size (`delta_pct`), `n` is the number
#' of interviews per season, and `CV_historical` is the pilot CV of CPUE.
#'
#' A message is given when `delta_pct > 5` because values greater than 5 are
#' almost certainly input in percentage-point form rather than fractional form
#' (e.g., 20 instead of 0.20).
#'
#' @return A numeric scalar in (0, 1): estimated statistical power.
#'
#' @references
#' Cohen, J. 1988. Statistical Power Analysis for the Behavioral Sciences, 2nd
#' ed. Lawrence Erlbaum Associates, Hillsdale, NJ.
#'
#' @family "Planning & Sample Size"
#' @export
#'
#' @examples
#' # Two-sided power at n = 100, CV = 0.5, 20 percent change
#' creel_power(n = 100, cv_historical = 0.5, delta_pct = 0.20)
#'
#' # One-sided test (higher power for same inputs)
#' creel_power(n = 100, cv_historical = 0.5, delta_pct = 0.20, alternative = "one.sided")
creel_power <- function(
  n,
  cv_historical,
  delta_pct,
  alpha = 0.05, # nolint: object_name_linter
  alternative = c("two.sided", "one.sided"),
  deff = 1
) {
  checkmate::assert_integerish(n, lower = 1, len = 1)
  checkmate::assert_number(cv_historical, lower = 1e-6) # nolint: object_name_linter
  checkmate::assert_number(delta_pct, lower = 1e-6)
  checkmate::assert_number(alpha, lower = 1e-6, upper = 0.5)
  checkmate::assert_number(deff, lower = 1e-6, finite = TRUE)
  alternative <- match.arg(alternative)

  if (delta_pct > 5) {
    creel_inform(
      "delta_pct > 5 is unusually large; did you mean {delta_pct / 100}?",
      class = c("creel_message_large_delta_pct", "creel_message")
    )
  }

  # Each season's n interviews carry the information of n / deff independent
  # ones (GH #699).
  ncp <- abs(delta_pct) * sqrt(n / (2 * deff)) / cv_historical # nolint: object_name_linter

  if (alternative == "two.sided") {
    z_crit <- stats::qnorm(1 - alpha / 2)
    power <- stats::pnorm(ncp - z_crit) + stats::pnorm(-ncp - z_crit)
  } else {
    z_crit <- stats::qnorm(1 - alpha)
    power <- stats::pnorm(ncp - z_crit)
  }

  power
}


#' Compute the expected CV achievable with a known sample size
#'
#' Calculates the coefficient of variation attainable given a fixed sample size,
#' acting as the algebraic inverse of [creel_n_effort()] (when `type = "effort"`)
#' or [creel_n_cpue()] (when `type = "cpue"`).
#'
#' @param type Character. Either `"effort"` or `"cpue"`. Selects the formula
#'   branch and required additional arguments.
#' @param n Integerish scalar (>= 1). Available sample size (sampling days for
#'   `"effort"`, interviews for `"cpue"`).
#' @param ... Additional arguments passed to the relevant branch:
#'
#'   **For `type = "effort"`:**
#'   - `N_h` — Named numeric vector; total available days per stratum (>= 1).
#'   - `ybar_h` — Numeric vector; pilot mean effort per day per stratum (>= 0).
#'   - `s2_h` — Numeric vector; pilot variance of effort per day per stratum (>= 0).
#'
#'   **For `type = "cpue"`:**
#'   - `cv_catch` — Numeric scalar; pilot CV of catch per interview (> 0).
#'   - `cv_effort` — Numeric scalar; pilot CV of effort per interview (> 0).
#'   - `rho` — Numeric scalar; pilot correlation between catch and effort, in
#'     \[-1, 1\]. Default is 0.
#'   - `deff` — Numeric scalar; design effect, as in [creel_n_cpue()]. Default
#'     1.
#'
#' @details
#' **Effort branch** (`type = "effort"`):
#' \deqn{CV = \frac{\sqrt{N \sum_h N_h s_h^2 / n}}{\sum_h N_h \bar{y}_h}}
#' where \eqn{N = \sum_h N_h}.
#'
#' This is the inverse of the Cochran (1977) stratified sample-size formula
#' implemented in [creel_n_effort()].
#'
#' **CPUE branch** (`type = "cpue"`):
#' \deqn{CV = \sqrt{\textit{deff} \cdot (CV_{catch}^2 + CV_{effort}^2
#'   - 2\rho \cdot CV_{catch} \cdot CV_{effort}) / n}}
#'
#' This is the inverse of the ratio-estimator formula implemented in
#' [creel_n_cpue()].
#'
#' Because [creel_n_effort()] and [creel_n_cpue()] apply `ceiling()`, the
#' round-trip property is `cv_from_n(type, n = creel_n_*(cv, ...), ...) <= cv`
#' (the recovered CV is at or below the target).
#'
#' @return A numeric scalar (> 0): the expected CV achievable at sample size `n`.
#'
#' @seealso [creel_n_effort()], [creel_n_cpue()]
#'
#' @references
#' Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York.
#'
#' @family "Planning & Sample Size"
#' @export
#'
#' @examples
#' # Effort round-trip
#' n_days <- creel_n_effort(0.20,
#'   N_h = c(weekday = 65, weekend = 28),
#'   ybar_h = c(50, 60), s2_h = c(400, 500)
#' )
#' cv_from_n("effort",
#'   n = n_days[["total"]],
#'   N_h = c(weekday = 65, weekend = 28),
#'   ybar_h = c(50, 60), s2_h = c(400, 500)
#' )
#'
#' # CPUE round-trip
#' n_int <- creel_n_cpue(cv_catch = 0.8, cv_effort = 0.5, rho = 0, cv_target = 0.20)
#' cv_from_n("cpue", n = n_int, cv_catch = 0.8, cv_effort = 0.5, rho = 0)
cv_from_n <- function(type = c("effort", "cpue"), n, ...) {
  type <- match.arg(type)
  checkmate::assert_integerish(n, lower = 1, len = 1)

  dots <- list(...)

  if (type == "effort") {
    N_h <- dots[["N_h"]] # nolint: object_name_linter
    ybar_h <- dots[["ybar_h"]] # nolint: object_name_linter
    s2_h <- dots[["s2_h"]] # nolint: object_name_linter

    checkmate::assert_numeric(N_h, lower = 1, min.len = 1, names = "named") # nolint: object_name_linter
    checkmate::assert_numeric(ybar_h, lower = 0, len = length(N_h)) # nolint: object_name_linter
    checkmate::assert_numeric(s2_h, lower = 0, len = length(N_h)) # nolint: object_name_linter

    E_total <- sum(N_h * ybar_h) # nolint: object_name_linter
    cv <- sqrt(sum(N_h) * sum(N_h * s2_h) / n) / E_total # nolint: object_name_linter
  } else {
    cv_catch <- dots[["cv_catch"]]
    cv_effort <- dots[["cv_effort"]]
    rho <- if (is.null(dots[["rho"]])) 0 else dots[["rho"]]
    deff <- if (is.null(dots[["deff"]])) 1 else dots[["deff"]]

    checkmate::assert_number(cv_catch, lower = 1e-6)
    checkmate::assert_number(cv_effort, lower = 1e-6)
    checkmate::assert_number(rho, lower = -1.0, upper = 1.0)
    checkmate::assert_number(deff, lower = 1e-6, finite = TRUE)

    cv <- sqrt(deff * (cv_catch^2 + cv_effort^2 - 2 * rho * cv_catch * cv_effort) / n)
  }

  cv
}


#' Measure a catch rate's design effect and planning inputs from a design
#'
#' Measures, from a pilot or earlier season's design, the inputs
#' [creel_n_cpue()], [cv_from_n()] and [creel_power()] plan with:
#' `cv_catch`, `cv_effort` and `rho` from the interviews, and `deff`, the
#' design effect of the catch rate [estimate_catch_rate()] reports.
#'
#' @param design A [creel_design()] with interviews attached by
#'   [add_interviews()].
#' @param variance Variance method passed to [estimate_catch_rate()].
#'   Default `"taylor"`.
#'
#' @details
#' The planners treat interviews as independent draws, so a catch rate's
#' variance is \eqn{R^2 (CV_{catch}^2 + CV_{effort}^2 - 2 \rho CV_{catch}
#' CV_{effort}) / n} (Cochran 1977, ch. 6). [estimate_catch_rate()] instead
#' clusters interviews on the sampled day (GH #661). `deff` is the ratio of
#' the two variances, both computed on the same interviews:
#' \deqn{\textit{deff} = \widehat{SE}(\hat{R})^2 \Big/ \frac{\hat{R}^2
#'   (CV_{catch}^2 + CV_{effort}^2 - 2 \rho CV_{catch} CV_{effort})}{n}}
#' So `creel_n_cpue(cv_catch, cv_effort, rho, cv_target, deff = deff)` asks
#' for the number of interviews at which the estimator's own CV reaches the
#' target, rather than the number at which independent interviews would.
#'
#' The rate is the ratio of means over complete trips, the form the planning
#' formula describes: [estimate_catch_rate()] is called with
#' `estimator = "ratio-of-means"` and, when the design records trip status,
#' `use_trips = "complete"`.
#'
#' Each stratum is measured on its own. A rate pooled across strata also
#' carries the variance of each stratum's effort (GH #691), which comes from
#' the counts and does not shrink as interviews are added, so it is no part of
#' a per-interview design effect.
#'
#' Bus-route and ice designs are refused: their rates weight each site visit by
#' its inclusion probability, which the planning formula does not describe.
#'
#' A design effect belongs to the number of interviews per day it was
#' measured at (`interviews_per_day`): in a cluster sample it grows with the
#' cluster size (Lohr 2022, sec. 5.4). Use it to plan a season that takes
#' about as many interviews per day over more or fewer days. Taking more
#' interviews on the same days buys less than the plan says.
#'
#' @return A data frame with one row per stratum:
#' \describe{
#'   \item{strata columns}{The stratum, when the design has strata.}
#'   \item{`estimate`, `se`}{The catch rate and its standard error from
#'     [estimate_catch_rate()].}
#'   \item{`n`}{Interviews the rate used.}
#'   \item{`n_days`}{Days those interviews came from.}
#'   \item{`interviews_per_day`}{`n / n_days`.}
#'   \item{`cv_catch`, `cv_effort`, `rho`}{Per-interview CVs of catch and
#'     effort, and their correlation, over the same interviews.}
#'   \item{`deff`}{The design effect.}
#' }
#'
#' @references
#' Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York.
#'
#' Lohr, S.L. 2022. Sampling: Design and Analysis, 3rd ed. CRC Press, Boca
#' Raton, FL. Sections 5.4 and 7.4.
#'
#' @seealso [creel_n_cpue()], [creel_power()], [cv_from_n()]
#' @family "Planning & Sample Size"
#' @export
#'
#' @examples
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_counts(design, example_counts)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, trip_status = trip_status
#' )
#' # A pilot this small (17 complete trips) warns; a real pilot has more.
#' pilot <- suppressWarnings(creel_deff_cpue(design))
#' pilot
#' creel_n_cpue(pilot$cv_catch, pilot$cv_effort, pilot$rho,
#'   cv_target = 0.20, deff = pilot$deff
#' )
creel_deff_cpue <- function(design, variance = "taylor") {
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}."
    ))
  }
  if (is.null(design$interviews) || is.null(design$catch_col) ||
        is.null(design$angler_effort_col)) {
    creel_abort(c(
      "{.arg design} has no interviews with catch and effort.",
      "i" = "Attach them with {.fn add_interviews}."
    ))
  }
  if (isTRUE(design$design_type %in% c("bus_route", "ice"))) {
    creel_abort(c(
      "{.fn creel_deff_cpue} measures interviews clustered on sampled days.",
      "x" = "A {.val {design$design_type}} design weights each site visit by \\
             its inclusion probability, which the planning formula does not describe."
    ))
  }
  has_status <- !is.null(design$trip_status_col)
  strata <- design$strata_cols %||% character(0)
  # Each stratum on its own. A rate pooled across strata carries the effort
  # term from the counts (GH #691), which more interviews do not shrink; it
  # must not be folded into a per-interview design effect.
  rate_args <- list(design, variance = variance, estimator = "ratio-of-means")
  if (has_status) rate_args$use_trips <- "complete"
  if (length(strata) > 0L) rate_args$by <- dplyr::all_of(strata)
  est <- do.call(estimate_catch_rate, rate_args)$estimates # nolint: object_usage_linter

  # The interviews the rate used: complete trips with a catch and a positive
  # effort, as estimate_catch_rate() selects them.
  iv <- design$interviews
  keep <- !is.na(iv[[design$catch_col]]) & !is.na(iv[[design$angler_effort_col]]) &
    iv[[design$angler_effort_col]] > 0
  if (has_status) keep <- keep & iv[[design$trip_status_col]] %in% "complete"
  iv <- iv[keep, , drop = FALSE]
  day_col <- interview_psu_col(design, iv) # nolint: object_usage_linter
  iv_key <- if (length(strata) > 0L) group_key(iv, strata) else rep("", nrow(iv)) # nolint: object_usage_linter
  est_key <- if (length(strata) > 0L) group_key(est, strata) else rep("", nrow(est)) # nolint: object_usage_linter

  rows <- lapply(seq_len(nrow(est)), function(i) {
    in_h <- iv_key == est_key[i]
    y <- as.numeric(iv[[design$catch_col]][in_h])
    x <- as.numeric(iv[[design$angler_effort_col]][in_h])
    n <- length(y)
    if (n != est$n[i]) {
      creel_abort(c(
        "Could not match the interviews the catch rate used.",
        "x" = "{.fn estimate_catch_rate} used {est$n[i]}; {n} were selected here."
      ))
    }
    # Independent interviews' variance of the ratio, in the residual form
    # (Cochran 1977, eq. 6.13): equal to R^2 (CV_c^2 + CV_e^2 - 2 rho CV_c
    # CV_e) / n, and defined when catch or effort is constant.
    r <- sum(y) / sum(x)
    v_srs <- sum((y - r * x)^2) / (n - 1) / (n * mean(x)^2)
    if (!is.finite(v_srs) || v_srs <= 0) {
      creel_abort(c(
        "The catch rate has no variation between interviews to compare with.",
        "x" = "Every interview's catch is the same multiple of its effort, \\
               or there are too few interviews."
      ))
    }
    sd_y <- stats::sd(y)
    sd_x <- stats::sd(x)
    # No spread in one of them: their covariance is zero, so is rho's term.
    rho <- if (sd_y > 0 && sd_x > 0) stats::cor(y, x) else 0
    n_days <- if (is.null(day_col)) NA_integer_ else length(unique(iv[[day_col]][in_h]))
    data.frame(
      estimate = est$estimate[i],
      se = est$se[i],
      n = n,
      n_days = n_days,
      interviews_per_day = n / n_days,
      cv_catch = sd_y / mean(y),
      cv_effort = sd_x / mean(x),
      rho = rho,
      deff = est$se[i]^2 / v_srs,
      stringsAsFactors = FALSE
    )
  })
  out <- do.call(rbind, rows)
  if (length(strata) > 0L) {
    out <- cbind(as.data.frame(est[, strata, drop = FALSE]), out)
  }
  rownames(out) <- NULL
  out
}
