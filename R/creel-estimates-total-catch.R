# Total Catch Estimation Functions ----

#' Estimate total catch by combining effort and CPUE
#'
#' Computes total catch estimates by multiplying effort × CPUE with variance
#' propagation via the delta method. Requires a creel design with both count
#' data (for effort estimation) and interview data (for CPUE estimation).
#'
#' @param design A creel_design object with both counts (via
#'   \code{\link{add_counts}}) and interviews (via \code{\link{add_interviews}})
#'   attached. Both count and interview survey objects must exist.
#' @param by Optional tidy selector for grouping variables. When specified,
#'   must match across both effort and CPUE estimates (same calendar strata
#'   or interview variables). Accepts bare column names, multiple columns, or
#'   tidyselect helpers.
#'
#'   Two kinds of column are not groupings and are refused: the interview id
#'   registered by [add_catch()], which holds one value per interview and so
#'   leaves no within-group variance to estimate, and columns the package
#'   derived rather than the user supplying, such as `.angler_effort`. A
#'   wildcard selector drops the derived columns silently; naming one is an
#'   error. A column of your own is never treated as derived, whatever it is
#'   called.
#' @param variance Character string specifying variance estimation method:
#'   "taylor" (default), "bootstrap", or "jackknife". Applied to BOTH effort
#'   and CPUE estimation, then combined via delta method.
#' @param conf_level Numeric confidence level (default: 0.95)
#' @param target Character string specifying the effort domain supplied to
#'   [estimate_effort()]. Options are `"period_total"` (default since
#'   9.0.0, the season total), `"stratum_total"`, or `"sampled_days"` (the
#'   total over the sampled days only). This controls which effort domain
#'   is multiplied by CPUE so total catch stays aligned with the requested
#'   temporal target.
#'   Bus-route and ice designs expand to the other two only with the
#'   calendar's register of sampled days (`creel_design(sampled = )`), as
#'   [estimate_effort()] does (GH #591).
#' @param use_trips Character. Which interviews contribute to CPUE:
#'   `"complete"` uses only completed trips, `"all"` includes incomplete ones.
#'   Default `NULL` means "not specified", which resolves to `"complete"` --
#'   except on a roving design, where it resolves with `estimator` as described
#'   below. Under ratio-of-means, an incomplete trip reports catch-so-far
#'   against effort-so-far, so `"all"` biases the rate downward; under
#'   mean-of-ratios that pooling is the intended estimator rather than a bias.
#' @param estimator Character. Rate estimator used for the CPUE component:
#'   `"ratio-of-means"` (a ratio of totals), `"mor"` (mean of per-interview
#'   ratios), or `"mortr"` (`"mor"` with truncation made mandatory). Default
#'   `NULL` means "not specified". When `use_trips` and `estimator` are *both*
#'   unspecified and the design was built with
#'   `add_interviews(interview_type = "roving")`, the pair resolves to all-trip
#'   truncated MOR, matching what [estimate_catch_rate()] chooses for the same
#'   design; otherwise the pair resolves to complete-trip ratio-of-means.
#'   Specifying either one suppresses the auto-route. Bus-route and ice designs
#'   never auto-route and accept only `"ratio-of-means"`, because their total is
#'   a ratio of Horvitz-Thompson totals with no mean-of-ratios form.
#' @param truncate_at Numeric minimum trip duration in hours for MOR, or `NULL`
#'   to disable truncation. Default 0.5 (30 minutes) per Hoenig et al. (1997),
#'   who recommend the truncated mean of ratios for the roving catch rate
#'   "and hence total catch". Truncation is not a tuning knob: the untruncated
#'   mean-of-ratios estimator has infinite variance. Ignored under
#'   ratio-of-means. Requires a trip duration column on the design; without one
#'   a warning is raised and no truncation is applied. An interview whose
#'   duration is missing cannot be shown to meet the threshold, so it is
#'   excluded and reported separately from the trips excluded as too short --
#'   a missing-data loss and a truncation decision are not the same event.
#' @param aggregate_sections Logical. When the design was created with
#'   \code{\link{add_sections}}, should a \code{.lake_total} row be appended
#'   that sums the per-section estimates? Default \code{TRUE}. Set to
#'   \code{FALSE} to return only the per-section rows without the lake total.
#' @param missing_sections Character(1). Action when a registered section is
#'   absent from either count data or interview data: \code{"warn"} (default)
#'   inserts an NA row with \code{data_available = FALSE}, \code{"error"}
#'   raises a hard error.
#' @param verbose Logical. If TRUE, prints an informational message identifying
#'   which estimator path was used. Default FALSE.
#' @param ci_method character. \code{"delta"} (default) returns only
#'   delta-method CIs. \code{"bootstrap"} additionally returns
#'   \code{ci_lo_boot}/\code{ci_hi_boot} using survey bootstrap resampling.
#'   Only applies to bus-route/ice designs.
#' @param product_variance character. Variance formula for the product
#'   \eqn{E \times C}. \code{"goodman"} (default) uses Goodman's (1960)
#'   unbiased estimator \eqn{E^2 Var(C) + C^2 Var(E) - Var(E)Var(C)}; the
#'   cross-term is subtracted because substituting estimates for the unknown
#'   means leaves the two-term plug-in biased upward. \code{"first_order"}
#'   omits it (classical two-term delta method), which is conservative.
#'   Both assume \eqn{E} and \eqn{C} are independently estimated. When both
#'   components are so imprecise that the subtraction would give a
#'   non-positive variance, the first-order value is used as a floor.
#' @param ci_type character. Shape of the confidence interval.
#'   \code{"symmetric"} (default) gives the standard \eqn{\hat\theta \pm z
#'   \cdot SE} interval clamped at zero. \code{"log"} applies a
#'   log-transform so the CI stays positive:
#'   \eqn{[\hat\theta e^{-z SE/\hat\theta},\; \hat\theta e^{z SE/\hat\theta}]}.
#' @param missing_rate character. What to do when a stratum (or stratum x
#'   \code{by} cell) has effort but no rate -- no interviews, or only trips
#'   the rate cannot use. Its catch is unknown, not zero.
#'   \code{"error"} (default) stops and names the cells and their share of
#'   effort. \code{"exclude"} reports the total over the covered cells only,
#'   warns, gives a \code{by} group with no covered cell an \code{NA} row, and
#'   records what it left out in \code{excluded_strata} on the result. Not
#'   available for bus-route and ice designs, whose totals have no per-stratum
#'   product (GH #373). A cell whose effort is a known zero (estimate and SE
#'   both 0) is not counted as missing: its product is 0 for any rate. An
#'   ungrouped total on a sectioned design pools one rate across each section's
#'   strata, so an uncovered stratum there is refused under either setting; use
#'   \code{by} on the stratum column to get the covered cells and the
#'   \code{"exclude"} record.
#'
#'
#' @section Why there is no `targeted` argument:
#'
#' The rate functions accept `targeted = FALSE`, which restricts the domain to
#' the interviews that recorded some of the species being estimated. The totals
#' deliberately do not, because a total is a rate multiplied by an effort base
#' and the two would no longer describe the same set of trips.
#'
#' A targeted rate is conditional on having recorded the species; total effort
#' is not. Multiplying one by the other applies a conditional rate to an
#' unconditional base. On the package's own example data one species' rate is
#' 0.48 fish/hr over all 50 trips and 2.00 fish/hr over the 12 that caught it,
#' so expanding the targeted rate by total effort returns roughly 223 fish
#' where 30 were actually caught.
#'
#' The domain-consistent product — the targeted rate times the effort of the
#' trips that recorded the species — is well defined in the sample but cannot
#' be expanded: it needs the season-wide effort of species-catching trips,
#' which no creel design observes.
#'
#' So a targeted **rate** is available and a targeted **total** is not, and
#' that is a property of the estimand rather than a gap in the implementation
#' (GH #307).
#' @param rate_groups Optional data frame pooling catch rates more coarsely
#'   than effort (GH #389). Key columns are every one of the design's strata
#'   columns and, optionally, `angler_type` (an `NA` key maps the cell whose
#'   type is unknown); exactly one other column names each cell's rate
#'   group. Each effort cell is multiplied by the rate estimated from every trip
#'   in its group -- bank anglers pooled over a season block while boat rates
#'   stay monthly, say. Every effort cell and every interview must fall in a
#'   group, every row must match a cell, and each group must meet the usual
#'   10-trip floor; anything else stops. The variance treats a group's rate as
#'   one shared estimate across its cells and carries the covariance of cells
#'   counted on the same days (bank and boat on one drive), and of group
#'   rates interviewed on the same days, which share those days' conditions
#'   (GH #664). The result's
#'   `rate_groups` element holds the map and each group's rate, SE and `n`.
#'   Standard count designs only: bus-route, ice, aerial, camera and sectioned
#'   designs stop, as does `missing_rate = "exclude"`. With
#'   `by = species`, each species gets its own rate per group, zero-filled
#'   over every trip in the group (a species no one in the group caught has a
#'   rate of 0), and the `rate_groups` rates carry a species column.
#'   A group's rate pools its strata's interviews with equal weights, which
#'   assumes the strata share one rate: when they do not, the rate leans toward
#'   the strata interviewed most heavily, not those fished most. A warning
#'   (class `creel_warning_rate_group_heterogeneous`) says so when the
#'   strata's rates differ (a Wald test, p < 0.05) and the group's rate is
#'   more than 10 percent from the effort-weighted one, \eqn{\sum_h E_h R_h /
#'   \sum_h E_h} (GH #697). Split such a group.
#' @return A creel_estimates S3 object with method = "product-total-catch".
#'   The \code{estimator} component records the rate estimator this total is a
#'   product of, as you asked for it: \code{method} names the product form and
#'   is the same string whichever estimator produced it.
#'   For bus-route and ice designs, returns a bus-route HT estimate with
#'   method = "ht-total-catch" and a "site_contributions" attribute.
#'   For sectioned designs, returns per-section rows plus (by default) a
#'   \code{.lake_total} row. The lake-wide total is computed as
#'   \code{sum(TC_i)} over sections, never as \code{E_total * CPUE_pooled}.
#'
#'   For sectioned designs the per-section rows carry
#'   \code{prop_of_lake_total}, the section's share of the lake-wide total, and
#'   \code{se_prop_of_lake_total}, its standard error. The share is a ratio
#'   whose numerator is one of its own denominator's terms, and whose numerator
#'   and denominator are each products of an effort and a rate estimated from
#'   different designs, so the error is derived by delta method from the same
#'   section variances and covariance the \code{.lake_total} row's own standard
#'   error is built from. The \code{.lake_total} row reports
#'   \code{se_prop_of_lake_total = 0}: its share of itself is exactly 1 by
#'   construction and was never estimated. A section with no data reports
#'   \code{NA} for both. If no section has an estimate, the
#'   \code{.lake_total} row is \code{NA} throughout, with
#'   \code{data_available = FALSE}: the lake total is unknown, not 0. Neither
#'   column is produced on the grouped path.
#'
#' @details
#' Total catch is computed as Effort × CPUE. Variance is propagated using the
#' delta method, which accounts for uncertainty in both estimates. The formula
#' for independent estimates is approximately:
#'
#' \deqn{Var(E \times C) \approx E^2 \cdot Var(C) + C^2 \cdot Var(E)}
#'
#' Variance is computed via a stratified delta-method sum in
#' \code{compute_stratum_product_sum()}, not via \code{survey::svycontrast()}.
#'
#' \strong{Sectioned designs:}
#' When \code{\link{add_sections}} has been called on the design, each section
#' is estimated independently using its own count survey (via
#' \code{rebuild_counts_survey}) and interview survey (via
#' \code{rebuild_interview_survey}). The lake-wide total is the arithmetic sum
#' \code{sum(TC_i)}, not
#' \code{E_total * CPUE_pooled}. The lake-wide SE adds, to the sections' own
#' variances, the covariance of their effort: sections counted on the same days
#' share a day effect, so their effort totals move together. That term is
#' \code{2 * sum_h R_ih R_jh Cov(E_ih, E_jh)} over pairs of sections and strata,
#' estimated from the days both sections were counted; sections never counted
#' on the same day add nothing (GH #414). Rates come from each section's own interviews
#' and are treated as independent across sections. Sections declared with
#' \code{add_sections(shared_count_times = TRUE)} also add the within-day
#' covariance of their counts, the term the effort lake row carries for them.
#'
#' \code{by = <species>} is supported on a sectioned design: catch is
#' apportioned against each section's own whole effort, giving one row per
#' section per species. As with any other grouping, the sectioned result then
#' carries no \code{.lake_total} row and no \code{prop_of_lake_total}.
#'
#' \strong{Design compatibility requirements:}
#' \itemize{
#'   \item Count data must be attached via \code{add_counts()} for effort estimation
#'   \item Interview data must be attached via \code{add_interviews()} for CPUE estimation
#'   \item Grouped estimation requires identical grouping variables for both estimates
#'   \item Calendar stratification must be shared between counts and interviews
#' }
#'
#' @section What the pooled total assumes:
#' Effort comes from the counts, so a total can only be broken down by an
#' attribute the counts classify. When a domain appears in the interviews but not
#' in the counts, the only available total is \code{E_total * rate_pooled},
#' where the pooled rate is a ratio of means weighted by the \emph{interview
#' sample's} composition over that domain. Had the domain been classified in the
#' counts it would be a stratum and the total would be
#' \code{sum(E_h * rate_h)}, which is unbiased whatever the interview
#' composition happens to be.
#'
#' The two agree only when the interview sample's effort composition matches the
#' true effort composition, and interview selection is not proportional to
#' effort by construction of the standard designs. Access interviews intercept
#' completed trips, over-representing anglers who must return to a fixed point:
#' Malvestuto (1996) notes that it is \dQuote{usually impossible to sample all
#' angler types proportional to their level of effort}, a particular problem for
#' bank anglers who may be \dQuote{widely dispersed along the shoreline and not
#' associated with well-defined access sites}. Roving interviews are
#' length-biased toward longer trips. So the mix differs by design rather than by
#' accident, and where levels differ in rate the pooled total inherits that
#' difference.
#'
#' None of this is verifiable from within the data, because the counts carry no
#' composition to compare against. Where it is detectable -- the interviews hold
#' an unclassified categorical domain and the crude rate differs materially
#' across its levels -- a warning of class
#' \code{creel_warning_pooled_domain_mix} is raised. It flags a risk, not a
#' defect. Classifying the domain in the count data is what removes the
#' assumption.
#'
#' @examples
#' library(tidycreel)
#' data(example_calendar)
#' data(example_counts)
#' data(example_interviews)
#'
#' # Create design with both counts and interviews
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_counts(design, example_counts)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, n_anglers = n_anglers,
#'   trip_status = trip_status, trip_duration = trip_duration
#' )
#'
#' # Estimate total catch
#' total_catch <- estimate_total_catch(design)
#' print(total_catch)
#'
#' # Compare components
#' effort_est <- estimate_effort(design)
#' cpue_est <- estimate_catch_rate(design)
#' # The total is close to, but not exactly, effort times CPUE
#' c(
#'   total = total_catch$estimates$estimate,
#'   effort_x_cpue = effort_est$estimates$estimate * cpue_est$estimates$estimate
#' )
#'
#' # Grouped estimation needs at least 10 interviews per group, so check
#' # the sample sizes before grouping
#' table(design$interviews$day_type)
#'
#' # Verbose dispatch message (shows which estimator was used for bus-route designs)
#' result_verbose <- estimate_total_catch(design, verbose = TRUE)
#'
#' @seealso \code{\link{estimate_effort}}, \code{\link{estimate_catch_rate}}
#' @family "Estimation"
#' @section Unit of the total:
#'
#' The reported `unit` is derived from the two factors, never declared. A
#' total is `"fish"` only when a per-angler-hour rate multiplies an effort in
#' angler-hours; anything else reports `NA_character_`, meaning unknown.
#'
#' Two ways to fail to cancel:
#'
#' * **The effort unit is unknown.** `design$effort_unit` is `NA` whenever
#'   `add_counts()` received no `period_length_col`, because a bare count
#'   column may be an instantaneous head count or effort the caller already
#'   expanded, and nothing can tell the two apart. Unknown times known is
#'   unknown. Supply `period_length_col` to make the total's unit derivable.
#'   An aerial design is the exception: it refuses `period_length_col`, but
#'   `h_open` is its period length, so its effort is recorded as angler-hours
#'   and its totals are `"fish"` (GH #478, #474).
#' * **The denominators disagree.** A rate per party-hour times an effort in
#'   angler-hours is not a count of fish. Pass `n_anglers` to
#'   [add_interviews()] so the rate is per angler-hour.
#'
#' The estimate itself is unaffected in both cases -- only the label changes.
#' Until version 5.2.0 the unit was the literal `"fish"` regardless of either
#' factor (GH #213).
#'
#' @export
estimate_total_catch <- function(
  design,
  by = NULL,
  variance = "taylor",
  conf_level = 0.95,
  target = c("period_total", "stratum_total", "sampled_days"),
  use_trips = NULL,
  estimator = NULL,
  truncate_at = 0.5,
  aggregate_sections = TRUE,
  missing_sections = "warn",
  verbose = FALSE,
  ci_method = c("delta", "bootstrap"),
  product_variance = c("goodman", "first_order"),
  ci_type = c("symmetric", "log"),
  missing_rate = c("error", "exclude"),
  rate_groups = NULL
) {
  # Capture by parameter BEFORE validation
  by_quo <- rlang::enquo(by)
  target <- match.arg(target)
  ci_method <- match.arg(ci_method)
  product_variance <- match.arg(product_variance)
  ci_type <- match.arg(ci_type)
  missing_rate <- match.arg(missing_rate)
  if (!is.null(rate_groups)) {
    refuse_rate_groups_design(design, missing_rate) # nolint: object_usage_linter
  }

  # Validate variance parameter
  valid_methods <- c("taylor", "bootstrap", "jackknife")
  if (!variance %in% valid_methods) {
    creel_abort(c(
      "Invalid variance method: {.val {variance}}",
      "x" = "Must be one of: {.val {valid_methods}}",
      "i" = "Default is {.val taylor} (Taylor linearization)"
    ))
  }

  # Validate input is creel_design
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # A column the design names must still be in its table (GH #594).
  check_design_columns(design) # nolint: object_usage_linter

  # Resolved once, before any dispatch, and by the same rule estimate_catch_rate()
  # uses -- so a roving design's total and its own rate function cannot disagree
  # about which estimator the design calls for (GH #268). Resolution precedes the
  # bus-route branch so an explicit `use_trips = "all"` still reaches the refusal
  # below; the auto-route itself is gated off those design types inside the
  # resolver rather than undone here.
  rate_spec <- resolve_total_rate_spec( # nolint: object_usage_linter
    design,
    metric = "catch",
    use_trips = use_trips,
    estimator = estimator,
    truncate_at = truncate_at
  )
  use_trips <- rate_spec$use_trips
  estimator <- rate_spec$estimator
  truncate_at <- rate_spec$truncate_at

  if (verbose && rate_spec$roving_auto) {
    cli::cli_inform(c(
      "i" = paste(
        "Roving design: total catch built from all trips via truncated MOR",
        "[auto] (Hoenig et al. 1997)."
      ),
      " " = paste(
        "Override with {.code use_trips = \"complete\"} or",
        "{.code estimator = \"ratio-of-means\"} for access-point estimation;",
        "naming either one suppresses the routing."
      )
    ))
  }

  # Before any dispatch: the bus-route/ice branch below never reads `target`,
  # so refusing after it let a period-total request return a sampled-days
  # total (GH #520), as the aerial path did through the effort helpers (#518).
  refuse_unexpandable_target(design, target) # nolint: object_usage_linter

  # Bus-route / ice dispatch (before standard survey NULL check)
  if (!is.null(design$design_type) && design$design_type %in% c("bus_route", "ice")) {
    # Read by br_build_estimates(), as total_estimator is (GH #591).
    design$total_target <- target
    # Refused rather than ignored (GH #266): these designs build a
    # Horvitz-Thompson total with no per-stratum effort x rate product, so
    # there is no cell to exclude and the argument would be inert.
    if (identical(missing_rate, "exclude")) {
      creel_abort(c(
        "{.code missing_rate = \"exclude\"} does not apply to {.val {design$design_type}} designs.",
        "x" = "Their totals are Horvitz-Thompson sums, not per-stratum effort x rate products."
      ))
    }
    # These designs estimate a completed-trip total; "all" has no estimator here.
    # See br_complete_trips_only() for why an uncompleted trip breaks the HT sum
    # in two directions at once.
    if (identical(use_trips, "all")) {
      creel_abort(c(
        "{.code use_trips = \"all\"} is not available for {.val {design$design_type}} designs.",
        "x" = paste(
          "{.val {design$design_type}} designs estimate a completed-trip",
          "Horvitz-Thompson total; an uncompleted trip contributes",
          "catch-so-far under the inclusion probability of a completed one."
        ),
        "i" = paste(
          "Incomplete trips support a rate, not a total; see",
          "{.code estimate_catch_rate(use_trips = \"incomplete\")}."
        )
      ))
    }
    # Refused rather than ignored: the bus-route path builds a ratio of
    # Horvitz-Thompson totals and has no MOR form, so accepting the argument and
    # silently estimating something else is the defect class this work removes.
    if (!identical(estimator, "ratio-of-means")) {
      creel_abort(c(
        "{.code estimator = \"mor\"} is not available for {.val {design$design_type}} designs.",
        "x" = paste(
          "{.val {design$design_type}} totals are a ratio of Horvitz-Thompson",
          "totals (Jones & Pollock 2012, Eq. 19.5); there is no mean-of-ratios",
          "form of that total."
        ),
        "i" = paste(
          "For the mean-of-ratios rate on this design, see",
          "{.code estimate_catch_rate(use_trips = \"incomplete\")}."
        )
      ))
    }
    if (verbose) {
      cli::cli_inform(c(
        "i" = "Using bus-route estimator (Jones & Pollock 2012, Eq. 19.5)"
      ))
    }
    # Resolved against interviews *plus* the species column: eval_select() on the
    # interviews alone aborts on `by = species`, which is a grouping this
    # estimator supports on every other design type (finding 19).
    by_info_br <- resolve_species_by(by_quo, design) # nolint: object_usage_linter
    by_vars_br <- by_info_br$interview_vars

    if (!is.null(by_info_br$species_var)) {
      if (is.null(design[["catch"]])) {
        creel_abort(c(
          "Species-level total catch requires catch data.",
          "x" = "Call {.fn add_catch} before using species grouping in {.fn estimate_total_catch}."
        ))
      }

      return(estimate_total_species_br( # nolint: object_usage_linter
        design,
        species_col = by_info_br$species_var,
        interview_by_vars = by_vars_br,
        variance_method = variance,
        conf_level = conf_level,
        quantity = "catch",
        ci_method = ci_method
      ))
    }

    return(estimate_total_catch_br(
      # nolint: object_usage_linter
      design,
      by_vars_br,
      variance,
      conf_level,
      verbose = FALSE,
      ci_method = ci_method
    ))
  }

  # Camera designs reach here with a count of arrivals where effort belongs, and
  # this function multiplies it by a rate per angler-hour (GH #214). Raised here
  # as well as in estimate_effort() because the totals call
  # estimate_effort_total() directly and never hear that refusal. First in the
  # block, so the camera case aborts instead of warning on its way out.
  refuse_camera_design(design, "estimate_total_catch") # nolint: object_usage_linter

  # Effort x rate from here on: flag a party-hour rate meeting angler-hour effort
  warn_party_hours_product(design) # nolint: object_usage_linter
  check_product_units(design) # nolint: object_usage_linter
  # Totals call estimate_effort_total() directly, bypassing estimate_effort(),
  # so the finding-13 warning has to be raised here too or this path never
  # hears that the count column had no T_d applied.
  warn_missing_period_length(design) # nolint: object_usage_linter

  # One trip filter for every path below. Passing use_trips down each branch
  # instead left it dropped at the species and section call sites, where the
  # argument was accepted and inert (GH #266). Applied *before* the pooled-domain
  # warning so that warning describes the interviews the estimate is actually
  # built from: with the filter after it, `use_trips = "complete"` reported a
  # rate spread, and per-level rates, drawn from the incomplete trips it had
  # just excluded.
  design <- filter_interviews_use_trips(design, use_trips, metric = "catch") # nolint: object_usage_linter

  # Truncation is part of the MOR estimator, not a tuning knob: untruncated MOR
  # has infinite variance (Hoenig et al. 1997). Applied here for the same reason
  # as the trip filter -- estimate_cpue_total() averages the ratios of whatever
  # interviews the design carries and never truncates for itself, so every path
  # below has to receive an already-truncated design or none of them truncate.
  design <- truncate_interviews_for_mor(design, estimator, truncate_at, use_trips) # nolint: object_usage_linter

  # Carried on the design rather than threaded through the ungrouped, grouped,
  # species and sectioned internals. Threading a resolved value into each branch
  # is precisely what let `use_trips` be dropped at two call sites (GH #266);
  # one slot set before dispatch cannot be dropped at a call site that forgets to
  # pass it, only at one that forgets to read it -- and there is one reader.
  # A list slot on the design, like design$mor_truncate_at, not a data-frame
  # attribute: rebuild_interview_survey() replaces $interviews and preserves it.
  design$total_estimator <- estimator

  # The request itself, alongside the normalised value. `resolve_total_rate_spec()`
  # turns "mortr" into "mor" plus a threshold, and that is not invertible here:
  # "mor" with the default threshold resolves to the same pair, so without this
  # the returned total could not say which it had been given (GH #275). Read
  # back through reported_estimator(), never tested on directly.
  design$total_mortr <- rate_spec$mortr

  # A cell with effort and no rate has an unknown catch. Refused by default,
  # excluded only on request, and recorded either way it is excluded (GH #373).
  # Set once here, like total_estimator, so no path can drop it.
  design <- set_missing_rate_policy(design, missing_rate) # nolint: object_usage_linter

  # A domain the counts never classified forces the pooled product form,
  # whose weighting comes from the interview mix rather than the effort mix
  # (GH #242). Raised before the section dispatch so both paths hear it.
  warn_pooled_domain_mix(design, "estimate_total_catch") # nolint: object_usage_linter

  # Rates pooled by rate group (GH #389): its own product, because the stratum
  # product treats every cell's rate as independent of every other's.
  if (!is.null(rate_groups)) {
    return(total_with_rate_groups( # nolint: object_usage_linter
      design, by_quo, rate_groups, "catch", variance, conf_level, target,
      product_variance, ci_type
    ))
  }

  # Section dispatch guard (v0.7.0+ — only fires when add_sections() was called)
  if (!is.null(design[["sections"]])) {
    return(attach_excluded_strata( # nolint: object_usage_linter
      estimate_total_catch_sections(
        # nolint: object_usage_linter
        design,
        by_quo,
        variance,
        conf_level,
        aggregate_sections,
        missing_sections,
        target = target,
        product_variance = product_variance,
        ci_type = ci_type
      ),
      design
    ))
  }

  # Validate design compatibility (counts AND interviews required)
  validate_design_compatibility(design) # nolint: object_usage_linter

  # Detect species-level grouping
  by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter

  if (!is.null(by_info$species_var)) {
    if (is.null(design[["catch"]])) {
      creel_abort(c(
        "Species-level total catch requires catch data.",
        "x" = "Call {.fn add_catch} before using species grouping in {.fn estimate_total_catch}."
      ))
    }
    validate_total_rate_floor(design, by_info$interview_vars, type = "cpue") # nolint: object_usage_linter
    estimates_df <- estimate_total_catch_species(
      # nolint: object_usage_linter
      design,
      species_col = by_info$species_var,
      interview_by_vars = by_info$interview_vars,
      variance_method = variance,
      conf_level = conf_level,
      target = target,
      product_variance = product_variance,
      ci_type = ci_type
    )
    return(attach_excluded_strata( # nolint: object_usage_linter
      new_creel_estimates( # nolint: object_usage_linter
        # nolint: object_usage_linter
        estimates = tibble::as_tibble(estimates_df),
        method = "product-total-catch",
        variance_method = variance,
        design = design,
        conf_level = conf_level,
        by_vars = by_info$all_vars,
        effort_target = target,
        estimator = reported_estimator(design), # nolint: object_usage_linter
        unit = product_total_unit(rate_unit(design), design$effort_unit), # nolint: object_usage_linter
        ci_df = attr(estimates_df, "ci_df"),
        se_expansion = attr(estimates_df, "se_expansion")
      ),
      design
    ))
  }

  # Standard (non-species) routing
  if (rlang::quo_is_null(by_quo)) {
    # Ungrouped estimation
    return(attach_excluded_strata( # nolint: object_usage_linter
      estimate_total_catch_ungrouped(
        design,
        variance,
        conf_level,
        target = target,
        product_variance = product_variance,
        ci_type = ci_type
      ),
      design
    )) # nolint: object_usage_linter
  } else {
    # Grouped estimation
    # Resolve by parameter to column names
    by_vars <- eval_select_count_by( # nolint: object_usage_linter
      by_quo,
      design,
      species_route = TRUE,
      error_call = rlang::caller_env()
    )

    # Validate grouping compatibility
    validate_by_vars_in_interviews(design, by_vars) # nolint: object_usage_linter
    # The rate this total multiplies refuses a group under 10 trips; so does the total (GH #377).
    validate_total_rate_floor(design, by_vars, type = "cpue") # nolint: object_usage_linter

    return(attach_excluded_strata( # nolint: object_usage_linter
      estimate_total_catch_grouped(
        design,
        by_vars,
        variance,
        conf_level,
        target = target,
        product_variance = product_variance,
        ci_type = ci_type
      ),
      design
    )) # nolint: object_usage_linter
  }
}

#' CPUE helper for the stratified-sum product path
#'
#' Calls estimate_cpue_total() or estimate_cpue_grouped() directly, which avoids
#' NSE complexity while preserving the same n= counts as the public API. Called
#' from estimate_total_catch_ungrouped() and estimate_total_catch_grouped().
#' Trip filtering happens once in estimate_total_catch(), before dispatch, so
#' every path shares it (GH #266) -- this helper sees a design already
#' restricted to the requested trip set.
#'
#' @param design A creel_design object.
#' @param by_vars Character vector of grouping column names (may be length-0).
#' @param variance_method Character. Variance estimation method.
#' @param conf_level Numeric confidence level.
#'
#' @return A creel_estimates object.
#'
#' @keywords internal
#' @noRd
cpue_for_stratum_product <- function(
  design,
  by_vars,
  variance_method,
  conf_level,
  covmat = FALSE
) {
  # The one reader of the estimator estimate_total_catch() resolved before
  # dispatch. Defaults to ratio-of-means so the internals stay callable on a
  # design that never went through that resolution.
  estimator <- design$total_estimator %||% "ratio-of-means"
  if (length(by_vars) == 0L) {
    estimate_cpue_total(design, variance_method, conf_level, estimator) # nolint: object_usage_linter
  } else {
    estimate_cpue_grouped(design, by_vars, variance_method, conf_level, estimator, covmat = covmat) # nolint: object_usage_linter
  }
}

#' Ungrouped total catch estimation (stratified-sum product estimator)
#'
#' Uses compute_stratum_product_sum() with per-stratum effort and CPUE so that
#' for multi-strata designs the result equals sum(per-species estimates).
#' When strata_cols is empty (no strata), reduces to the simple delta-method
#' product (the length-0 branch of compute_stratum_product_sum).
#'
#' @keywords internal
#' @noRd
estimate_total_catch_ungrouped <- function(
  design,
  variance_method,
  conf_level,
  target = "sampled_days",
  product_variance = "goodman",
  ci_type = "symmetric"
) {
  strata_cols <- design$strata_cols %||% character(0)

  # Per-stratum effort
  if (length(strata_cols) == 0L) {
    effort_result <- estimate_effort_total(design, variance_method, conf_level, target = target) # nolint: object_usage_linter
  } else {
    effort_result <- estimate_effort_grouped(
      design,
      strata_cols,
      variance_method,
      conf_level,
      target = target
    ) # nolint: object_usage_linter
  }
  effort_df <- effort_result$estimates

  cpue_result <- cpue_for_stratum_product(
    # nolint: object_usage_linter
    design,
    strata_cols,
    variance_method,
    conf_level
  )
  cpue_df <- cpue_result$estimates

  warn_thin_rate_cells(design, strata_cols, "estimate_total_catch") # nolint: object_usage_linter
  check_missing_rate_strata(design, effort_df, cpue_df, strata_cols, "estimate_total_catch") # nolint: object_usage_linter

  # Stratified-sum product estimator: sum(E_h * CPUE_h) across strata h
  estimates_df <- compute_stratum_product_sum( # nolint: object_usage_linter
    # nolint: object_usage_linter
    effort_df = effort_df,
    rate_df = cpue_df,
    stratum_by_vars = strata_cols,
    interview_by_vars = NULL,
    conf_level = conf_level,
    rate_suffix = "cpue",
    product_variance = product_variance,
    ci_type = ci_type,
    expansion_se = named_expansion_se(effort_result, strata_cols), # nolint: object_usage_linter
    expansion_structure = expansion_group_structure(design), # nolint: object_usage_linter
    expansion_decomposition = named_expansion_decomposition(effort_result, strata_cols), # nolint: object_usage_linter
    calibration_rel_var = effort_result$aerial_calibration_rel_var,
    effort_ci_df = effort_result$ci_df,
    rate_ci_df = cpue_result$ci_df
  )

  result <- new_creel_estimates( # nolint: object_usage_linter
    estimates = tibble::as_tibble(estimates_df),
    method = "product-total-catch",
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = NULL,
    effort_target = target,
    estimator = reported_estimator(design), # nolint: object_usage_linter
    unit = product_total_unit(rate_unit(design), design$effort_unit), # nolint: object_usage_linter
    ci_df = attr(estimates_df, "ci_df"),
    se_expansion = attr(estimates_df, "se_expansion"),
    # One row, so one entry: the product-scale decomposition a sectioned lake
    # total combines across sections (GH #409).
    expansion_decomposition = if (is.null(attr(estimates_df, "expansion_decomposition"))) {
      NULL
    } else {
      list(attr(estimates_df, "expansion_decomposition"))
    }
  )
  # Per-stratum effort and rate, for the sectioned lake row's cross-section
  # covariance (GH #414).
  attr(result, "stratum_cells") <- stratum_cells(effort_df, cpue_df, strata_cols) # nolint: object_usage_linter
  # Its rate and effort terms, for the lake row's df (GH #705).
  attr(result, "df_terms") <- attr(estimates_df, "df_terms")
  result
}

#' Grouped total catch estimation (stratified-sum product estimator)
#'
#' Diagnosis: the old implementation called estimate_effort(by = by_vars) and
#' estimate_catch_rate(by = by_vars), grouping only by the user's by_vars. For
#' multi-strata designs where by_vars does not include strata_cols, this is a
#' combined-ratio bug: pooled-stratum effort * pooled-stratum CPUE instead of
#' sum(E_h * CPUE_h). Fixed by using stratum_by_vars = union(strata_cols, by_vars)
#' for per-stratum products, then summing within by_vars groups.
#'
#' @keywords internal
#' @noRd
estimate_total_catch_grouped <- function(
  design,
  by_vars,
  variance_method,
  conf_level,
  target = "sampled_days",
  product_variance = "goodman",
  ci_type = "symmetric"
) {
  strata_cols <- design$strata_cols %||% character(0)
  # Union of calendar strata and user grouping: ensures per-stratum products
  stratum_by_vars <- unique(c(strata_cols, by_vars))

  # Per-stratum effort grouped by union of strata and user vars
  effort_result <- estimate_effort_grouped(
    design,
    stratum_by_vars,
    variance_method,
    conf_level,
    target = target
  ) # nolint: object_usage_linter
  effort_df <- effort_result$estimates

  cpue_result <- cpue_for_stratum_product(
    # nolint: object_usage_linter
    design,
    stratum_by_vars,
    variance_method,
    conf_level
  )
  cpue_df <- cpue_result$estimates

  warn_thin_rate_cells(design, stratum_by_vars, "estimate_total_catch(by=)") # nolint: object_usage_linter
  check_missing_rate_strata(design, effort_df, cpue_df, stratum_by_vars, "estimate_total_catch(by=)") # nolint: object_usage_linter

  # Stratified-sum within each by_vars group
  estimates_df <- compute_stratum_product_sum( # nolint: object_usage_linter
    # nolint: object_usage_linter
    effort_df = effort_df,
    rate_df = cpue_df,
    stratum_by_vars = stratum_by_vars,
    interview_by_vars = if (length(by_vars) > 0L) by_vars else NULL,
    conf_level = conf_level,
    rate_suffix = "cpue",
    product_variance = product_variance,
    ci_type = ci_type,
    expansion_se = named_expansion_se(effort_result, stratum_by_vars), # nolint: object_usage_linter
    expansion_structure = expansion_group_structure(design), # nolint: object_usage_linter
    expansion_decomposition = named_expansion_decomposition(effort_result, stratum_by_vars), # nolint: object_usage_linter
    calibration_rel_var = effort_result$aerial_calibration_rel_var,
    effort_ci_df = effort_result$ci_df,
    rate_ci_df = cpue_result$ci_df
  )

  new_creel_estimates( # nolint: object_usage_linter
    estimates = tibble::as_tibble(estimates_df),
    method = "product-total-catch",
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = by_vars,
    effort_target = target,
    estimator = reported_estimator(design), # nolint: object_usage_linter
    unit = product_total_unit(rate_unit(design), design$effort_unit), # nolint: object_usage_linter
    ci_df = attr(estimates_df, "ci_df"),
    se_expansion = attr(estimates_df, "se_expansion")
  )
}

#' Species-level total catch estimation (stratum-sum product estimator)
#'
#' Implements the statistically correct stratified estimator: per-stratum CPUE
#' times per-stratum effort, summed across strata (McCormick & Meyer 2024,
#' Rasmussen et al. 1998). When no strata are defined, reduces to the simple
#' pooled delta-method product.
#'
#' @keywords internal
#' @noRd
estimate_total_catch_species <- function(
  design,
  species_col,
  interview_by_vars,
  variance_method,
  conf_level,
  target = "sampled_days",
  product_variance = "goodman",
  ci_type = "symmetric"
) {
  strata_cols <- design$strata_cols %||% character(0)
  stratum_by_vars <- unique(c(strata_cols, interview_by_vars))

  # Per-stratum species CPUE (grouped by strata + interview grouping vars)
  rate_by <- if (length(stratum_by_vars) > 0L) stratum_by_vars else NULL
  all_rate_df <- estimate_cpue_species(
    # nolint: object_usage_linter
    design,
    species_col = species_col,
    interview_by_vars = rate_by,
    variance_method = variance_method,
    conf_level = conf_level,
    estimator = design$total_estimator %||% "ratio-of-means",
    # Off because this call estimates per stratum x `by` cell, and the rate's own floor
    # would refuse cells the caller never asked about. The groups they did ask for
    # go through validate_total_rate_floor() (GH #377); the cells are reported, as a
    # warning, by warn_thin_rate_cells() (GH #417).
    validate = FALSE
  )

  # Per-stratum effort (grouped by same vars)
  if (length(stratum_by_vars) == 0L) {
    effort_result <- estimate_effort_total(design, variance_method, conf_level, target = target) # nolint: object_usage_linter
  } else {
    effort_result <- estimate_effort_grouped(
      design,
      stratum_by_vars,
      variance_method,
      conf_level,
      target = target
    ) # nolint: object_usage_linter
  }
  effort_df <- effort_result$estimates

  warn_thin_rate_cells(design, stratum_by_vars, "species total catch") # nolint: object_usage_linter
  check_missing_rate_strata(
    # nolint: object_usage_linter
    design = design,
    effort_df = effort_df,
    rate_df = all_rate_df[, setdiff(names(all_rate_df), species_col), drop = FALSE],
    stratum_by_vars = stratum_by_vars,
    context = "species total catch"
  )

  all_species <- sort(unique(design[["catch"]][[species_col]]))
  results_list <- vector("list", length(all_species))
  se_exp_list <- vector("list", length(all_species))
  df_list <- vector("list", length(all_species))

  for (i in seq_along(all_species)) {
    sp <- all_species[[i]]
    rate_sp_df <- all_rate_df[all_rate_df[[species_col]] == sp, , drop = FALSE]
    rate_no_sp <- rate_sp_df[, setdiff(names(rate_sp_df), species_col), drop = FALSE]

    sp_result <- compute_stratum_product_sum( # nolint: object_usage_linter
      # nolint: object_usage_linter
      effort_df = effort_df,
      rate_df = rate_no_sp,
      stratum_by_vars = stratum_by_vars,
      interview_by_vars = interview_by_vars,
      conf_level = conf_level,
      rate_suffix = "cpue",
      product_variance = product_variance,
      ci_type = ci_type,
      expansion_se = named_expansion_se(effort_result, stratum_by_vars), # nolint: object_usage_linter
      expansion_structure = expansion_group_structure(design), # nolint: object_usage_linter
      expansion_decomposition = named_expansion_decomposition(effort_result, stratum_by_vars), # nolint: object_usage_linter
      calibration_rel_var = effort_result$aerial_calibration_rel_var,
      effort_ci_df = effort_result$ci_df,
      rate_ci_df = attr(all_rate_df, "ci_df")[all_rate_df[[species_col]] == sp]
    )

    # Read off the product result before anything subsets it. The ungrouped
    # branch of compute_stratum_product_sum() returns a base data.frame, and
    # `[.data.frame` keeps only names, row.names and class -- so the column
    # reorder below silently dropped the component while the standard error it
    # describes stayed inside `se` (GH #259).
    se_exp_list[[i]] <- attr(sp_result, "se_expansion")
    df_list[[i]] <- attr(sp_result, "ci_df")

    sp_result[[species_col]] <- sp
    sp_result <- sp_result[c(species_col, setdiff(names(sp_result), species_col))]
    results_list[[i]] <- sp_result
  }

  out <- do.call(rbind, results_list)
  # rbind() drops attributes, so the component has to be rebuilt from the pieces
  # in the same row order rather than assumed to survive the bind -- the same
  # reason the expansion carriers are columns and not attributes. The pieces are
  # the values captured in the loop, not the attributes of the reordered frames,
  # which no longer carry them.
  se_exp <- se_exp_list
  if (!all(vapply(se_exp, is.null, logical(1L)))) {
    attr(out, "se_expansion") <- unlist(se_exp, use.names = FALSE)
  }
  # Rebuilt from the pieces for the same reason (GH #585).
  attr(out, "ci_df") <- unlist(df_list, use.names = FALSE)
  out
}

#' Per-section total catch estimation (product estimator)
#'
#' @keywords internal
#' @noRd
estimate_total_catch_sections <- function(
  design,
  by_quo,
  variance_method, # nolint: object_length_linter
  conf_level,
  aggregate_sections,
  missing_sections,
  target = "sampled_days",
  product_variance = "goodman",
  ci_type = "symmetric"
) {
  section_col <- design[["section_col"]]
  registered_sections <- design$sections[[section_col]]
  present_count_sections <- unique(design$counts[[section_col]])
  present_interview_sections <- unique(design$interviews[[section_col]])
  absent_sections <- setdiff(
    registered_sections,
    intersect(present_count_sections, present_interview_sections)
  )

  # A section with counts but no usable interviews has effort and no rate: its
  # catch is unknown, which is missing_rate's question, not missing_sections'
  # (GH #373). Refused by default; recorded under "exclude". It still gets the
  # NA row below, but is not reported as "not found".
  no_rate_sections <- check_section_missing_rate( # nolint: object_usage_linter
    design,
    no_rate_sections = intersect(
      setdiff(present_count_sections, present_interview_sections),
      registered_sections
    ),
    section_col = section_col,
    variance_method = variance_method,
    conf_level = conf_level,
    target = target,
    context = "estimate_total_catch (section)"
  )
  not_found_sections <- setdiff(absent_sections, no_rate_sections)

  # Handle missing sections
  if (length(not_found_sections) > 0) {
    n_absent <- length(not_found_sections) # nolint: object_usage_linter
    if (missing_sections == "error") {
      creel_abort(c(
        "{n_absent} missing section(s) in count or interview data.",
        "x" = "Section(s) not found: {.val {not_found_sections}}",
        "i" = "All registered sections must have both count and interview data, or use {.arg missing_sections = 'warn'}." # nolint: line_length_linter
      ))
    } else {
      creel_warn(c(
        "{n_absent} missing section(s) in count or interview data.",
        "!" = "Section(s) not found: {.val {not_found_sections}}",
        "i" = "Inserting NA row(s) with {.field data_available = FALSE}."
      ),
      class = c("creel_warning_missing_sections", "creel_warning")
      )
    }
  }

  # Resolve by= ONCE before the section loop. Species is split out first: the
  # public function returns into this branch before resolve_species_by() runs,
  # so a species selector has to be recognised here or it never reaches species
  # apportionment at all (GH #255).
  species_var <- NULL
  if (rlang::quo_is_null(by_quo)) {
    by_vars <- NULL
  } else {
    by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter
    species_var <- by_info$species_var
    if (is.null(species_var)) {
      by_vars <- eval_select_count_by( # nolint: object_usage_linter
        by_quo,
        design,
        species_route = TRUE,
        error_call = rlang::caller_env()
      )
    } else {
      # Species rides on whole effort, but anything grouped alongside it still
      # splits effort and so must be count-observable, exactly as it is without
      # sections. Raised through the same refusal rather than a second wording.
      by_vars <- by_info$interview_vars
      unobservable <- setdiff(by_vars %||% character(0), names(design[["counts"]]))
      if (length(unobservable) > 0L) {
        abort_count_unobservable_names( # nolint: object_usage_linter
          unobservable,
          design,
          species_route = FALSE,
          error_call = rlang::caller_env()
        )
      }
    }
  }

  # A sectioned result is already one row per section, so naming the section
  # column in by= asks for a split that has happened. Without this it reached
  # tibble::add_column() and failed on a duplicated column name.
  refuse_section_in_by(by_vars, design, error_call = rlang::caller_env()) # nolint: object_usage_linter

  # Same floor as the unsectioned total, on the whole design's interviews as the rate has them (GH #377).
  validate_total_rate_floor(design, by_vars, type = "cpue") # nolint: object_usage_linter

  # Species is a grouping: like the grouped path, it yields per-section rows and
  # no lake row or share. Both gates below key off this rather than `by_vars`,
  # which is NULL for a species-only call and would otherwise sum across species
  # into a meaningless lake total.
  is_grouped <- !is.null(by_vars) || !is.null(species_var)

  section_rows <- vector("list", length(registered_sections))
  names(section_rows) <- registered_sections

  # A party-size estimate shared across sections is one random quantity common
  # to all of them, so aggregating to the lake row needs each section's rate and
  # expansion component, not only its standard error (GH #145).
  sec_rate <- stats::setNames(
    rep(NA_real_, length(registered_sections)),
    registered_sections
  )
  sec_expansion_se <- vector("list", length(registered_sections))
  names(sec_expansion_se) <- registered_sections
  sec_decomposition <- vector("list", length(registered_sections))
  names(sec_decomposition) <- registered_sections
  sec_ci_df <- vector("list", length(registered_sections))
  sec_df_terms <- list()
  names(sec_ci_df) <- registered_sections
  # Every section row's interval df, in row order, for the result's ci_df
  # (GH #585). sec_ci_df above is the ungrouped subset the lake row sums.
  sec_row_df <- vector("list", length(registered_sections))
  names(sec_row_df) <- registered_sections
  sec_cells <- vector("list", length(registered_sections))
  names(sec_cells) <- registered_sections
  # Components for the branches whose sections contribute several rows -- one
  # vector per section rather than one scalar, because a grouped or species
  # result carries a component per row of its own.
  sec_row_expansion <- vector("list", length(registered_sections))
  names(sec_row_expansion) <- registered_sections

  for (sec in registered_sections) {
    if (sec %in% absent_sections) {
      na_row <- tibble::tibble(
        !!section_col := sec,
        estimate = NA_real_,
        se = NA_real_,
        ci_lower = NA_real_,
        ci_upper = NA_real_,
        n = 0L,
        # No lake-share columns here. This placeholder is built whatever the
        # grouping, so hard-coding them made bind_rows() give a grouped result
        # share columns it is not supposed to carry. The ungrouped path assigns
        # both after the bind, so its rows still get them.
        data_available = FALSE
      )
      section_rows[[sec]] <- na_row
      sec_row_df[[sec]] <- NA_real_
    } else {
      # Build per-section designs — dual rebuild for product estimators.
      # Remove sections slot so the sub-design does not re-trigger section dispatch.
      sec_counts_design <- suppressWarnings(rebuild_counts_survey(design, sec)) # nolint: object_usage_linter
      sec_counts_design[["sections"]] <- NULL
      filtered_interviews <- design$interviews[design$interviews[[section_col]] == sec, ]
      sec_design <- rebuild_interview_survey(sec_counts_design, filtered_interviews, section = sec) # nolint: object_usage_linter

      if (!is.null(species_var)) {
        # Species path: whole-effort apportionment inside this section. The
        # per-section design carries the full catch table, but the join is onto
        # this section's interviews, so the counts stay section-correct.
        sp_df <- estimate_total_catch_species( # nolint: object_usage_linter
          sec_design,
          species_col = species_var,
          interview_by_vars = by_vars,
          variance_method = variance_method,
          conf_level = conf_level,
          target = target,
          product_variance = product_variance,
          ci_type = ci_type
        )
        sp_tbl <- tibble::as_tibble(structure(sp_df, ci_df = NULL)) # the df is in sec_row_df
        row_df <- tibble::add_column(sp_tbl, !!section_col := sec, .before = 1)
        row_df$data_available <- TRUE
        sec_row_expansion[[sec]] <- attr(sp_df, "se_expansion")
        sec_row_df[[sec]] <- attr(sp_df, "ci_df")
        section_rows[[sec]] <- row_df
      } else if (!is.null(by_vars)) {
        # Grouped path: delegates to existing grouped helper
        result <- estimate_total_catch_grouped(
          # nolint: object_usage_linter
          sec_design,
          by_vars,
          variance_method,
          conf_level,
          target = target,
          # Both were dropped here, so section rows ignored them (GH #704).
          product_variance = product_variance,
          ci_type = ci_type
        )
        row_df <- tibble::add_column(result$estimates, !!section_col := sec, .before = 1)
        row_df$data_available <- TRUE
        # The grouped helper reports a component per row of its own result, and
        # only `result$estimates` was being kept -- so a sectioned grouped total
        # reported no component while its `se` carried the term (GH #260).
        sec_row_expansion[[sec]] <- result$se_expansion
        sec_row_df[[sec]] <- result$ci_df
        section_rows[[sec]] <- row_df
      } else {
        # Ungrouped path: call internal helpers directly to bypass sample-size validation
        # An uncovered stratum is refused here first, with the section named
        # (GH #373).
        check_section_stratum_coverage( # nolint: object_usage_linter
          sec_design,
          rate_fun = cpue_for_stratum_product,
          variance_method = variance_method,
          conf_level = conf_level,
          target = target,
          section = sec,
          context = "estimate_total_catch (section)"
        )
        # Stratified sum, sum_h(E_h x rate_h), the estimator every other total
        # path uses -- the non-sectioned total, the sectioned `by =` path and the
        # species path. This branch used to multiply the section's whole effort
        # by one rate pooled across its strata, a combined ratio, so a section's
        # total and the sum of its `by = <strata>` rows disagreed (South harvest
        # +3.3%, release -4.1% on the sectioned fixture; GH #409). The helper also
        # warns for a section x stratum rate cell under 10 trips (#417).
        sec_result <- estimate_total_catch_ungrouped( # nolint: object_usage_linter
          sec_design,
          variance_method,
          conf_level,
          target = target,
          product_variance = product_variance,
          ci_type = ci_type
        )
        sec_row <- sec_result$estimates
        # A stratified sum has no single rate. The lake helpers only ever use
        # `rate` to scale a section's expansion terms, so those arrive already on
        # the product scale -- each stratum weighted by its own rate -- and the
        # scale applied to them is 1.
        sec_rate[[sec]] <- 1
        sec_cells[[sec]] <- attr(sec_result, "stratum_cells")
        sec_expansion_se[[sec]] <- sec_result$se_expansion
        sec_decomposition[[sec]] <- sec_result$expansion_decomposition
        sec_ci_df[[sec]] <- sec_result$ci_df
        sec_df_terms[[sec]] <- attr(sec_result, "df_terms")
        sec_row_df[[sec]] <- sec_result$ci_df
        section_rows[[sec]] <- tibble::tibble(
          !!section_col := sec,
          estimate = sec_row$estimate,
          se = sec_row$se,
          ci_lower = sec_row$ci_lower,
          ci_upper = sec_row$ci_upper,
          n = sec_row$n,
          prop_of_lake_total = NA_real_,
          se_prop_of_lake_total = NA_real_,
          data_available = TRUE
        )
      }
    }
  }

  result_df <- dplyr::bind_rows(section_rows)
  row_ci_df <- unlist(sec_row_df[registered_sections], use.names = FALSE)

  # Compute prop_of_lake_total (ungrouped path only; denominator = sum(TC_i))
  if (!is_grouped) {
    present_rows <- result_df[!is.na(result_df$estimate), ]
    lake_sum <- sum(present_rows$estimate)
    result_df$prop_of_lake_total <- result_df$estimate / lake_sum
  }

  # Row-aligned party-size component. Each section's own row is a single total,
  # so it carries just its own contribution; the lake row's combined one is
  # appended with the row below.
  expansion_vec <- section_expansion_vector(sec_expansion_se) # nolint: object_usage_linter
  decomposition_list <- section_decomposition_list(sec_decomposition) # nolint: object_usage_linter
  se_expansion <- if (is.null(expansion_vec)) NULL else unname(abs(sec_rate * expansion_vec))
  # `new_creel_estimates()` requires one entry per row of `estimates`, NULL
  # exactly when `se_expansion` is. A component was reported with no
  # decomposition behind it, so `se_expansion` was recoverable from nothing and
  # a combination over a wider partition had no group index to work from
  # (GH #238).
  #
  # Scaled by the section's own rate for the same reason `se_expansion` is:
  # these are contributions to a product total, which keeps the per-row identity
  # sqrt(sum(decomposition^2)) == se_expansion true on the reported scale.
  expansion_decomposition <- if (is.null(expansion_vec)) {
    NULL
  } else if (is.null(decomposition_list)) {
    # Unreachable while every path that returns a component also attaches its
    # decomposition. Written as a fill rather than a branch to NULL so the entry
    # count stays aligned to the rows whatever arrives.
    vector("list", length(expansion_vec))
  } else {
    unname(Map(
      function(d, r) if (is.null(d)) NULL else d * r,
      decomposition_list,
      as.numeric(sec_rate)
    ))
  }

  # Neither the species branch nor the grouped one fills the per-section scalars
  # above: both hand back several rows per section, each carrying its own
  # component already (GH #259, GH #260). Rebuilt here against each section's own
  # row count, in the order bind_rows() bound them, so the alignment holds
  # without a carrier column: a column named for an internal quantity can
  # collide with a user's own grouping variable, and did -- `by = c(<species>,
  # .se_expansion)` had its grouping column consumed and returned unlabelled
  # duplicate rows.
  if (!all(vapply(sec_row_expansion, is.null, logical(1L)))) {
    se_expansion <- unlist(
      lapply(registered_sections, function(sec) {
        component <- sec_row_expansion[[sec]]
        if (is.null(component)) {
          rep(NA_real_, nrow(section_rows[[sec]]))
        } else {
          component
        }
      }),
      use.names = FALSE
    )
  }

  # Standard error of prop_of_lake_total (ungrouped path only, GH #243). The
  # combination is hoisted out of the lake row below so both come from the one
  # call: the proportion's denominator variance is then literally the variance
  # the lake row reports, and an unresolvable geometry warns once, not twice.
  lake <- NULL
  if (!is_grouped) {
    present_rows <- result_df[!is.na(result_df$estimate), ]
    present <- as.character(present_rows[[section_col]])
    effort_cross <- section_effort_cross_covariance( # nolint: object_usage_linter
      design, target, sec_cells[present]
    )
    lake <- combine_section_variances( # nolint: object_usage_linter
      design,
      section_var = present_rows$se^2,
      rate = sec_rate[present],
      expansion_se = expansion_vec[present],
      decomposition = decomposition_list[present],
      effort_cross = effort_cross
    )
    result_df$se_prop_of_lake_total <- NA_real_
    result_df$se_prop_of_lake_total[!is.na(result_df$estimate)] <-
      section_prop_of_lake_se( # nolint: object_usage_linter
        section_est = present_rows$estimate,
        section_var = present_rows$se^2,
        lake_var = lake$se^2,
        cross = section_cross_covariance( # nolint: object_usage_linter
          rate = sec_rate[present],
          expansion_se = expansion_vec[present],
          structure = expansion_group_structure(design, design[["section_col"]]), # nolint: object_usage_linter
          decomposition = decomposition_list[present],
          n = nrow(present_rows)
        ) + rowSums(effort_cross)
      )
  }

  # Append .lake_total row if requested (ungrouped path only)
  if (aggregate_sections && !is_grouped) {
    present_rows <- result_df[!is.na(result_df$estimate), ]
    lake_est <- sum(present_rows$estimate)

    present <- as.character(present_rows[[section_col]])
    lake_se <- lake$se
    if (!is.null(se_expansion)) {
      se_expansion <- c(se_expansion, lake$component %||% NA_real_)
    }
    if (!is.null(expansion_decomposition)) {
      # Keyed by party-size group rather than by section -- the groups summed
      # across the sections -- which is exactly what a wider combination needs.
      expansion_decomposition <- c(
        expansion_decomposition,
        list(combine_section_decompositions( # nolint: object_usage_linter
          sec_rate[present],
          decomposition_list[present]
        ))
      )
    }

    # CI for the lake total: Satterthwaite over every section's rate and
    # effort terms (GH #705), by the rule product_total_df() applies within a
    # section. The cross-section covariance -- shared count days, shared party
    # sizes -- is effort-side and takes effort's df, as within a section.
    lake_terms <- sec_df_terms[present]
    df_lake <- if (length(present) > 0L && !any(vapply(lake_terms, is.null, logical(1L)))) {
      part <- function(name) unlist(lapply(lake_terms, `[[`, name), use.names = FALSE)
      product_total_df( # nolint: object_usage_linter
        lake_se^2, part("var_rate"), part("df_rate"), part("var_effort"), part("df_effort")
      )
    } else {
      NA_real_ # a section's terms unknown: no df for the lake row either
    }
    t_crit <- design_t_crit(lake_se, conf_level, df_lake, ".lake_total") # nolint: object_usage_linter
    lake_ci_lower <- if (ci_type == "log" && lake_est > 0) {
      lake_est * exp(-t_crit * lake_se / lake_est)
    } else {
      pmax(0, lake_est - t_crit * lake_se)
    }
    lake_ci_upper <- if (ci_type == "log" && lake_est > 0) {
      lake_est * exp(t_crit * lake_se / lake_est)
    } else {
      lake_est + t_crit * lake_se
    }

    # No section has an estimate: the lake total is unknown, not the 0 that
    # sum() of nothing gives, and its share of itself is not defined (GH #637).
    no_lake <- nrow(present_rows) == 0L
    if (no_lake) {
      lake_est <- lake_se <- lake_ci_lower <- lake_ci_upper <- NA_real_
      if (!is.null(se_expansion)) {
        se_expansion[length(se_expansion)] <- NA_real_
      }
    }

    lake_row <- tibble::tibble(
      !!section_col := ".lake_total",
      estimate = lake_est,
      se = lake_se,
      ci_lower = lake_ci_lower,
      ci_upper = lake_ci_upper,
      n = nrow(present_rows),
      prop_of_lake_total = if (no_lake) NA_real_ else 1.0,
      se_prop_of_lake_total = if (no_lake) NA_real_ else 0,
      data_available = !no_lake
    )
    result_df <- dplyr::bind_rows(result_df, lake_row)
    row_ci_df <- c(row_ci_df, if (no_lake) NA_real_ else df_lake)
  }

  new_creel_estimates( # nolint: object_usage_linter
    estimates = result_df,
    method = "product-total-catch-sections",
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    # Species is a grouping variable of the result and belongs in by_vars, or
    # the reported metadata would describe rows it does not account for.
    by_vars = c(section_col, species_var, by_vars),
    effort_target = target,
    estimator = reported_estimator(design), # nolint: object_usage_linter
    unit = product_total_unit(rate_unit(design), design$effort_unit), # nolint: object_usage_linter
    se_expansion = se_expansion,
    expansion_decomposition = expansion_decomposition,
    ci_df = row_ci_df
  )
}
