#' Resolve fishing effort from timestamps or self-reported time
#'
#' @description
#' Computes fishing effort (hours) for each interview row using a conditional
#' rule: if the \code{time_fished} column is present and non-NA for a row, use
#' that value (angler self-reported hours, e.g. after a break); otherwise
#' compute from timestamps as
#' \code{difftime(interview_time, trip_start, units = "hours")}.
#'
#' This function can be called standalone on raw data before entering the
#' \code{\link{add_interviews}} workflow, or used to preprocess a column that
#' will be passed as the \code{effort} argument to \code{add_interviews()}.
#'
#' @param data A data frame containing the interview records.
#' @param trip_start Tidy selector for the trip start timestamp column (POSIXct).
#' @param interview_time Tidy selector for the interview timestamp column (POSIXct).
#' @param time_fished Optional tidy selector for a self-reported hours column.
#'   When a row has a non-NA value here, it overrides the timestamp calculation.
#'   Default is \code{NULL} (always compute from timestamps).
#'
#' @return The input data frame with an added \code{.effort} column (numeric,
#'   hours). Existing columns are preserved.
#'
#' @examples
#' trips <- data.frame(
#'   trip_start     = as.POSIXct(c("2024-06-01 08:00:00", "2024-06-01 09:15:00")),
#'   interview_time = as.POSIXct(c("2024-06-01 10:30:00", "2024-06-01 12:00:00"))
#' )
#' compute_effort(trips, trip_start, interview_time)
#'
#' @seealso [compute_angler_effort()], [add_interviews()]
#' @family "Survey Design"
#' @export
compute_effort <- function(data, trip_start, interview_time, time_fished = NULL) {
  ts_quo <- rlang::enquo(trip_start)
  it_quo <- rlang::enquo(interview_time)
  tf_quo <- rlang::enquo(time_fished)

  ts_col <- names(tidyselect::eval_select(ts_quo, data))
  it_col <- names(tidyselect::eval_select(it_quo, data))

  ts_vals <- data[[ts_col]]
  it_vals <- data[[it_col]]
  ts_effort <- as.numeric(difftime(it_vals, ts_vals, units = "hours"))

  if (!rlang::quo_is_null(tf_quo)) {
    tf_col <- names(tidyselect::eval_select(tf_quo, data))
    tf_vals <- data[[tf_col]]
    data[[".effort"]] <- ifelse(!is.na(tf_vals), tf_vals, ts_effort)
  } else {
    data[[".effort"]] <- ts_effort
  }
  data
}

#' Normalize fishing effort to angler-hours
#'
#' @description
#' Multiplies per-trip effort (hours) by party size (number of anglers) to
#' produce angler-hours. This converts party-level effort records to
#' individual-angler units, which are required for CPUE and harvest-rate
#' computations.
#'
#' This function can be called standalone on a raw data frame or is called
#' internally by \code{\link{add_interviews}} when constructing the design object.
#'
#' @param data A data frame containing the interview records.
#' @param effort Tidy selector for the effort column (numeric, hours per trip).
#' @param n_anglers Number of anglers in the party. Either a bare column name
#'   (e.g. \code{n_anglers = party_size}) or a single positive number stating a
#'   constant party size (e.g. \code{n_anglers = 1} for individual-level
#'   interviews). A number, written out or held in a variable, is read as a
#'   party size, **not** as a tidyselect column position; a variable holding a
#'   column name selects that column. Values must be positive and finite.
#'
#' @return The input data frame with an added \code{.angler_effort} column
#'   (numeric, angler-hours). Existing columns are preserved.
#'
#' @examples
#' parties <- data.frame(effort = c(2.0, 3.0), n_anglers = c(2L, 3L))
#' compute_angler_effort(parties, effort, n_anglers)
#'
#' @seealso [compute_effort()], [add_interviews()]
#' @family "Survey Design"
#' @export
compute_angler_effort <- function(data, effort, n_anglers) {
  e_quo <- rlang::enquo(effort)
  na_quo <- rlang::enquo(n_anglers)

  e_col <- names(tidyselect::eval_select(e_quo, data))

  # Same contract as add_interviews(): a number, literal or in a variable, is
  # a party size, not a tidyselect column position (GH #471).
  na <- resolve_n_anglers(na_quo, data)
  if (!is.null(na$value)) {
    validate_party_size(na$value, "n_anglers", allow_missing = FALSE)
    data[[".angler_effort"]] <- data[[e_col]] * na$value
    return(data)
  }

  na_col <- na$col
  validate_party_size(data[[na_col]], paste0("n_anglers (column ", na_col, ")"))

  data[[".angler_effort"]] <- data[[e_col]] * data[[na_col]]
  data
}

# Resolve an `n_anglers` argument to a constant party size or a column.
#
# Returns list(value = <number>) or list(col = <column name>).
#
# Column or number is decided from the expression, never by handing a number to
# tidyselect, which reads a whole number as a column POSITION: `n_anglers = 1`
# once selected column 1, and `n <- 2; n_anglers = n` still did (GH #471), so a
# variable holding a party size silently made the second column the multiplier.
# The rule is the one #464 set for `p_period`:
#   - an expression naming a column of `data` is that column (data masking: a
#     column wins over a variable of the same name);
#   - otherwise the expression is evaluated: a number is the party size, and a
#     string naming a column is that column;
#   - anything else (a tidyselect helper such as all_of()) goes to tidyselect.
# Unary minus needs no special case: `-2` evaluates to -2, which the party-size
# check refuses as a party of no anglers, instead of tidyselect reading it as
# "every column except the second".
resolve_n_anglers <- function(quo, data, call = rlang::caller_env()) {
  expr <- rlang::quo_get_expr(quo)
  names_a_column <- (is.symbol(expr) || is.character(expr)) && length(expr) == 1L &&
    as.character(expr) %in% names(data)
  if (!names_a_column) {
    evaluated <- tryCatch(rlang::eval_tidy(quo), error = function(e) e)
    if (is.numeric(evaluated)) {
      if (length(evaluated) != 1L) {
        creel_abort(c(
          "{.arg n_anglers} must be a column or a single number.",
          "x" = "Got a numeric vector of length {length(evaluated)}.",
          "i" = "A number is a party size for every interview, never a column position."
        ), class = c("creel_error_invalid_input", "creel_error"), call = call)
      }
      return(list(value = evaluated))
    }
    if (is.character(evaluated) && length(evaluated) == 1L && evaluated %in% names(data)) {
      return(list(col = evaluated))
    }
  }
  list(col = resolve_single_col(quo, data, "n_anglers", call)) # nolint: object_usage_linter
}

# Validate a party size, whether stated as a constant or read from a column.
#
# `.angler_effort` is derived once and stored, after which it is an anonymous
# numeric column that ~37 call sites across 6 files read as angler-hours. Nothing
# downstream can tell hours x party-size from hours x anything-else, so the only
# place a wrong multiplier can be caught is here, at construction.
#
# A shape guard alone would not be enough: `n_anglers = catch_kept` names a real
# column and would pass any check on the argument's form. Checking the values is
# what catches the whole class -- in the reproduction for audit finding 16 the
# resolved column held a zero, i.e. a party of no anglers.
validate_party_size <- function(x, arg_name, call = rlang::caller_env(),
                                allow_missing = TRUE) {
  if (!is.numeric(x)) {
    creel_abort(
      c(
        "{.arg {arg_name}} must be numeric, not {.cls {class(x)[1]}}.",
        "i" = "Pass a bare column name, or a single number for a constant party size."
      ),
      call = call
    )
  }

  missing_vals <- is.na(x)
  if (any(missing_vals) && !allow_missing) {
    # A column may legitimately have gaps; a stated constant may not.
    creel_abort(
      "{.arg {arg_name}} must be a positive party size, not {.val {NA}}.",
      call = call
    )
  }
  invalid <- !missing_vals & (!is.finite(x) | x <= 0)
  if (any(invalid)) {
    creel_abort(
      c(
        "{.arg {arg_name}} must be a positive party size.",
        "x" = "Found {sum(invalid)} value{?s} that {?is/are} zero, negative, or non-finite.",
        "i" = "A party of zero anglers would silently zero out that interview's effort."
      ),
      call = call
    )
  }

  if (any(missing_vals)) {
    creel_warn(
      c(
        "{.arg {arg_name}} has {sum(missing_vals)} missing value{?s}.",
        "i" = "Those interviews get {.val NA} angler-hours and drop out of rate estimates."
      ),
      call = call,
      class = c("creel_warning_party_size_missing", "creel_warning")
    )
  }

  fractional <- !missing_vals & is.finite(x) & x != round(x)
  if (any(fractional)) {
    creel_warn(
      c(
        "{.arg {arg_name}} has {sum(fractional)} non-integer value{?s}.",
        "i" = "Party sizes are counts of anglers; a fractional value suggests a wrong column."
      ),
      call = call,
      class = c("creel_warning_party_size_fractional", "creel_warning")
    )
  }

  invisible(x)
}

# Valid survey types accepted by creel_design()
VALID_SURVEY_TYPES <- c("instantaneous", "bus_route", "ice", "camera", "aerial") # nolint: object_name_linter

#' Create a creel survey design
#'
#' @description
#' Constructs a `creel_design` object from calendar data with tidy column
#' selection. This is the entry point for all creel survey analysis workflows.
#' The design object stores the survey structure (date, strata, optional site),
#' validates input data (Tier 1 validation), and serves as the foundation for
#' adding count data and estimating effort.
#'
#' For bus-route surveys with nonuniform site selection probabilities, use
#' `survey_type = "bus_route"` and supply a `sampling_frame` data frame
#' specifying sites, circuits, and their sampling probabilities.
#'
#' @param calendar A data frame containing calendar data with date and strata
#'   columns. Must have at least one Date column and one character/factor column
#'   (validated via internal schema check).
#' @param date Tidy selector for the date column. Must select exactly one
#'   column of class Date. Accepts bare column names or tidyselect helpers
#'   (e.g., `starts_with("date")`).
#' @param strata Tidy selector for strata columns. Can select one or more
#'   columns of class character or factor. Accepts bare column names or
#'   tidyselect helpers (e.g., `c(day_type, season)` or `starts_with("day")`).
#' @param site Optional tidy selector for a site column. For instantaneous
#'   designs, selects from `calendar`. For bus-route designs
#'   (`survey_type = "bus_route"`), selects the site ID column from
#'   `sampling_frame`. Must select exactly one column of class character or
#'   factor. Default is `NULL` (single-site survey for instantaneous designs;
#'   required for bus-route designs).
#' @param design_type Character string specifying the survey design type.
#'   Default is `"instantaneous"`. Kept for backward compatibility; use
#'   `survey_type` for new code.
#' @param survey_type Character string specifying the survey type. Default
#'   inherits from `design_type` (`"instantaneous"`). Use `"bus_route"` for
#'   nonuniform probability bus-route surveys (BUSRT-06, BUSRT-07). Both
#'   `survey_type` and `design_type` refer to the same concept; `survey_type`
#'   is the canonical parameter for new designs.
#' @param sampling_frame Data frame with site, circuit, and probability columns.
#'   Required when `survey_type = "bus_route"`. Each row represents one
#'   site-circuit sampling unit with its inclusion probability components
#'   (`p_site` and `p_period`).
#' @param p_site Tidy selector for the site sampling probability column in
#'   `sampling_frame`: the probability that a pass of the circuit selects
#'   the site. Values must be in `(0, 1]` and must sum to `1.0` within each
#'   circuit (tolerance 1e-6). For a bus route on which the clerk visits every
#'   site on every pass, give `wait_time` and `circuit_time` instead. A
#'   bus-route design needs one of the two.
#' @param p_period Tidy selector for the period sampling probability column in
#'   `sampling_frame`, OR a scalar numeric value in `(0, 1]` that applies
#'   globally to all rows. Required when `survey_type = "bus_route"`.
#' @param circuit Optional tidy selector for the circuit ID column in
#'   `sampling_frame`. A circuit is a route x period combination. If omitted,
#'   all rows are treated as belonging to a single unnamed circuit
#'   (`".default"`). Required only for multi-circuit designs.
#' @param effort_type Character string specifying the type of effort measured
#'   in ice fishing surveys. Required when `survey_type = "ice"`. Must be one
#'   of `"time_on_ice"` (total hours the angler was on the ice) or
#'   `"active_fishing_time"` (hours actively fishing, excluding travel/setup).
#'   The value controls the column name in `estimate_effort()` output:
#'   `total_effort_hr_on_ice` or `total_effort_hr_active`.
#' @param camera_mode Character string specifying the camera sub-mode.
#'   Required when `survey_type = "camera"`. Must be one of `"counter"`
#'   (camera records a daily ingress total) or `"ingress_egress"` (camera
#'   records individual arrival/departure timestamps, which should be
#'   preprocessed with `preprocess_camera_timestamps()` before calling
#'   `add_counts()`).
#' @param h_open Positive numeric scalar specifying the number of hours the
#'   fishery is open per day. Required when `survey_type = "aerial"`. Used as
#'   the expansion factor in the aerial effort estimator:
#'   \eqn{\hat{E} = N_{obs} \times h_{open} / v}.
#' @param visibility_correction Detection probability for the aerial count:
#'   the proportion of anglers present that are detected from the aircraft, as
#'   a numeric scalar in `(0, 1]`. **Required** when `survey_type = "aerial"`;
#'   pass the string `"none"` to state explicitly that no visibility correction
#'   is applied. Used only when `survey_type = "aerial"`. A value of 0.85 means
#'   85% of anglers are detected; the effort estimate is scaled up by
#'   \eqn{1 / 0.85}.
#'
#'   **This is the reciprocal of the ratio published by field studies.** The
#'   standard ground-truthing method reports \eqn{r} = (ground count) /
#'   (aerial count), which is **greater than 1** whenever the aircraft
#'   undercounts: Smucker et al. (2010) report \eqn{r = 2.69} for shore
#'   anglers. `visibility_correction` is a *probability*, so convert with
#'   \eqn{v = 1 / r} — \eqn{r = 2.69} becomes
#'   `visibility_correction = 1 / 2.69 = 0.372`. The estimator divides by
#'   \eqn{v}, which scales effort up by \eqn{1 / 0.372 = 2.69} as intended.
#'   Passing the published \eqn{r} directly is rejected by the `(0, 1]` check.
#' @param visibility_se Optional positive numeric scalar: the standard error of
#'   `visibility_correction`, on the same detection-probability scale. Used
#'   only when `survey_type = "aerial"`. `visibility_correction` is estimated
#'   from paired air–ground counts, not known, and the standard field method
#'   reports its SE as routine output (Smucker et al. 2010, equations 6 and 7);
#'   supplying it here propagates that uncertainty into the effort SE (GH
#'   #135). All-or-none: `visibility_se` requires a numeric
#'   `visibility_correction`, and cannot be combined with `"none"`.
#'
#'   To convert an SE published on the ground-truthing-ratio scale, use the
#'   delta method for a reciprocal: \eqn{SE(v) = SE(r) / r^2}.
#'
#'   When omitted, the correction is treated as supplied without a measured
#'   uncertainty and the component is reported as absent — never as zero, which
#'   would be indistinguishable from having propagated it.
#'
#'   Note the three distinct claims, which the package keeps separate:
#'   \describe{
#'     \item{`visibility_correction = "none"`}{No correction was studied. The
#'       point estimate divides by 1 and `visibility_se` is `NA`, so the
#'       reported SE is `NA` — the uncertainty is unpropagated, not zero.}
#'     \item{`visibility_correction = v` alone}{A correction was measured but
#'       its SE was not supplied. The component is reported as absent.}
#'     \item{`visibility_correction = v, visibility_se = 0`}{The correction is
#'       asserted to be known exactly. This is the only way to obtain a
#'       numeric SE with no visibility uncertainty, and it must be stated
#'       deliberately — e.g. `visibility_correction = 1, visibility_se = 0` for
#'       a fishery where every angler is genuinely detectable.}
#'   }
#' @param angler_ratio The proportion of the people recorded in the aerial
#'   count that are anglers, as a numeric scalar in `(0, 1]`. **Required** when
#'   `survey_type = "aerial"`; pass the string `"none"` to state explicitly
#'   that no such correction is applied.
#'
#'   An aerial count column is a **raw observer count**, and observers cannot
#'   reliably tell anglers from non-anglers from the air. Smucker et al. (2010)
#'   apply an angler-to-people ratio of 0.404 alongside their visibility
#'   correction; omitting it overstates shore effort by roughly 2.5x. The two
#'   corrections push in **opposite** directions (0.404 down, 2.69 up), so
#'   applying only the visibility correction is not conservative — it is biased
#'   in the direction of the correction that was kept (GH #158).
#'
#'   If the count column already records anglers rather than people, say so
#'   with `angler_ratio = 1, angler_ratio_se = 0`, which asserts the ratio is
#'   known exactly. That is a claim about how the data were recorded, and only
#'   the surveyor can make it.
#'
#'   For a count of **boats** rather than people, do not use this argument:
#'   expand the boat count to anglers with [derive_angler_count()] before
#'   [add_counts()], which attaches the party-size multiplier and its standard
#'   error as expansion carrier columns that the estimator reads.
#' @param angler_ratio_se Optional positive numeric scalar: the standard error
#'   of `angler_ratio`. All-or-none — it requires a numeric `angler_ratio` and
#'   cannot be combined with `"none"`. Like the visibility correction, the
#'   angler-to-people ratio is estimated from ground observation and is a
#'   **shared** multiplier, so its contribution enters once at the total.
#'   Omitted means the component is reported as absent, never as zero.
#' @param open_start Optional non-negative numeric scalar specifying the
#'   hour of day (decimal, 24-hour clock) when the fishery opens. Used only
#'   when `survey_type = "aerial"` and only by [estimate_effort_aerial_glmm()]
#'   to anchor the numerical integration window. If `NULL` (default), the
#'   GLMM estimator derives the window start from the earliest observed flight
#'   time minus 0.5 hours, with an informational message. Supplying
#'   `open_start` fixes the window across surveys for consistent comparisons.
#'   Example: `open_start = 5.5` means fishing begins at 5:30 AM.
#' @param day_start Clock time (`"HH:MM"`) at which a survey day begins, for
#'   night creels whose shifts cross midnight. `NULL` (default) takes it from
#'   the calendar's `day_start` column, which [generate_schedule()] writes;
#'   without the column the survey day is the calendar day. Given both, they
#'   must agree. With a `day_start` other than `"00:00"` the design is a
#'   **night design**: [add_counts()] and [add_interviews()] then need each
#'   record's calendar date and clock time, and map a record timed before
#'   `day_start` to the night that began the previous date (a 00:45 count on
#'   Apr 4 belongs to the night of Apr 3). Only `survey_type =
#'   "instantaneous"` supports night designs.
#'
#'   A night creel tidycreel is not told about cannot always be detected: a
#'   calendar with no `day_start` and no shift times, given counts dated by
#'   calendar day, is read as a day design, and each night is split across two
#'   dates. Declare the night with `day_start`.
#' @param night_date Which date labels a night. Only `"start"` (the date the
#'   night begins, as field staff say it and as [generate_schedule()] dates
#'   it) is supported.
#' @param tz Time zone of the water, one name from [OlsonNames()]. Required
#'   for night designs; defaults to `getOption("tidycreel.tz")`, never to the
#'   computer's own zone. Shift lengths across a daylight-saving change, and
#'   record times given as POSIXct, are read in it.
#'
#' @param wait_time,circuit_time Tidy selectors for two columns of
#'   `sampling_frame`, used together in place of `p_site` on a bus route
#'   where the clerk visits every site on every pass (Robson and Jones 1989).
#'   `wait_time` is the scheduled wait at the site. `circuit_time` is the time
#'   to complete the whole circuit, travel included, and is constant within a
#'   circuit. Both must be in the same unit. The site's weight is then
#'   `p_site = wait_time / circuit_time`: the share of the circuit during
#'   which a party at that site can be seen. These shares add up to less
#'   than 1 when the route has travel time, and the total wait must not
#'   exceed the circuit time. This is the weighting in Pollock et al. (1994,
#'   eq. 15.10). Encoding the waits as shares of the total wait, so that they
#'   add up to 1, would understate the totals by the travelling fraction of
#'   the circuit.
#' @param sampled Bus-route and ice designs only. Tidy selector for a
#'   logical column of `calendar` that is `TRUE` on every day that was
#'   worked, including days on which nobody was found fishing, and `FALSE`
#'   on the rest. It is the register of sampled days that
#'   `target = "stratum_total"` and `"period_total"` divide by: the
#'   interviews cannot supply it, because a worked day with no anglers leaves
#'   no interview. Without it, those targets stop. An interview dated on a
#'   day marked `FALSE` stops `add_interviews()` (GH #591).
#' @param interview_sampled Tidy selector for a logical column of `calendar`
#'   that is `TRUE` on every day interviews were scheduled and `FALSE` on the
#'   rest, for a survey that draws its interview days separately from its
#'   count days (GH #628) -- for example aerial counts on two random weekdays
#'   a week and access interviews on three. [add_interviews()] then checks
#'   interviews against these days instead of the count days: an interview on
#'   a day marked `FALSE` is refused, and one on a day with no count is
#'   accepted. Counts are checked against the count days as before.
#'
#'   The catch rate is estimated per stratum from the interviews and
#'   multiplied by the stratum's effort, so the two need only come from the
#'   same strata, not the same days (Pollock et al. 1994, complemented
#'   surveys). Both must still be probability samples of the stratum's days:
#'   a rate from days chosen for good fishing describes those days. The
#'   variance of the product treats effort and rate as independent, which
#'   separate draws satisfy. Within a stratum every interview has the same
#'   weight, so the rate assumes each angler trip had the same chance of being
#'   interviewed; the register says which days were drawn, not with what
#'   probability. Not for bus-route or ice designs, where the
#'   interviews are the effort data; use `sampled` there.
#' @return A `creel_design` S3 object (list) with components:
#'   \item{calendar}{The original calendar data frame}
#'   \item{date_col}{Character name of the date column}
#'   \item{strata_cols}{Character vector of strata column names}
#'   \item{site_col}{Character name of site column, or NULL}
#'   \item{design_type}{Character design type}
#'   \item{counts}{NULL (populated by `add_counts()` in future)}
#'   \item{survey}{NULL (populated internally during estimation)}
#'   \item{bus_route}{List with resolved sampling frame data and column
#'     mappings, or NULL for non-bus-route designs. Contains:
#'     `$data` (sampling frame with `.pi_i` column added),
#'     `$site_col`, `$circuit_col`, `$p_site_col`, `$p_period_col`,
#'     `$pi_i_col` (always `".pi_i"`).}
#'
#' @section Tier 1 Validation:
#' The constructor performs fail-fast validation:
#' - Date column is class Date (not character, numeric, POSIXct)
#' - Date column contains no NA values
#' - Strata columns are character or factor (not numeric, logical)
#' - Strata columns contain no NA values: a day with an unknown stratum
#'   belongs to no stratum's population of days
#' - Site column (if provided) is character or factor
#' - (bus_route only) All `p_site` and `p_period` values are in `(0, 1]`
#' - (bus_route only) `p_site` values sum to 1.0 within each circuit
#'   (tolerance 1e-6); or, with `wait_time` and `circuit_time`, waits are
#'   positive, the circuit time is constant within each circuit, and the
#'   waits within a circuit add up to no more than its circuit time
#' - (bus_route only) `p_period` values are constant within each circuit
#'   (tolerance 1e-10)
#'
#' @references
#' Jones, C. M., & Pollock, K. H. (2012). Recreational angler survey methods:
#' estimation of effort, harvest, and released catch. In A. V. Zale,
#' D. L. Parrish, & T. M. Sutton (Eds.), *Fisheries Techniques* (3rd ed.,
#' pp. 883--919). American Fisheries Society. Eq. 19.4 and 19.5 (pp.
#' 911--912) are the Horvitz--Thompson totals the estimators use, with
#' \eqn{\pi_i} "the total probability that the ith sampling unit is included
#' in the sample".
#'
#' Pollock, K. H., Jones, C. M., & Brown, T. L. (1994). *Angler survey methods
#' and their applications in fisheries management*. American Fisheries
#' Society Special Publication 25. Section 15.5.3, eq. 15.10--15.11: the
#' bus-route estimator, with each site weighted by its wait over the circuit
#' time.
#'
#' Robson, D., & Jones, C. M. (1989). The theoretical basis of an access site
#' angler survey design. *Biometrics*, 45, 83--98. \doi{10.2307/2532036}
#'
#' @examples
#' # Basic design with single stratum
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03")),
#'   day_type = c("weekday", "weekend", "weekend")
#' )
#' design <- creel_design(calendar, date = date, strata = day_type)
#'
#' # Multiple strata
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02")),
#'   day_type = c("weekday", "weekend"),
#'   season = c("summer", "summer")
#' )
#' design <- creel_design(calendar, date = date, strata = c(day_type, season))
#'
#' # With site column for multi-site survey
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02")),
#'   day_type = c("weekday", "weekend"),
#'   lake = c("lake_a", "lake_b")
#' )
#' design <- creel_design(calendar, date = date, strata = day_type, site = lake)
#'
#' # Using tidyselect helpers
#' calendar <- data.frame(
#'   survey_date = as.Date(c("2024-06-01", "2024-06-02")),
#'   day_type = c("weekday", "weekend"),
#'   day_period = c("morning", "evening")
#' )
#' design <- creel_design(
#'   calendar,
#'   date = starts_with("survey"),
#'   strata = starts_with("day")
#' )
#'
#' # Bus-route design with scalar p_period
#' calendar_br <- data.frame(
#'   date = as.Date("2024-06-01"),
#'   day_type = "weekday"
#' )
#' sf <- data.frame(
#'   site = c("A", "B", "C"),
#'   p_site = c(0.3, 0.4, 0.3),
#'   p_period = 0.5
#' )
#' design_br <- creel_design(
#'   calendar_br,
#'   date = date,
#'   strata = day_type,
#'   survey_type = "bus_route",
#'   sampling_frame = sf,
#'   site = site,
#'   p_site = p_site,
#'   p_period = p_period
#' )
#'
#' # Bus route that visits every site on each pass: a 360-minute circuit with
#' # 195 minutes of waits, so each site's weight is its wait / 360
#' sf_wait <- data.frame(
#'   site = c("A", "B", "C", "D", "E"),
#'   wait = c(30, 30, 15, 60, 60),
#'   circuit_minutes = 360
#' )
#' design_wait <- creel_design(
#'   calendar_br,
#'   date = date,
#'   strata = day_type,
#'   survey_type = "bus_route",
#'   sampling_frame = sf_wait,
#'   site = site,
#'   wait_time = wait,
#'   circuit_time = circuit_minutes,
#'   p_period = 0.5
#' )
#'
#' @family "Survey Design"
#' @export
creel_design <- function(
  calendar,
  date,
  strata,
  site = NULL,
  design_type = "instantaneous",
  survey_type = design_type,
  sampling_frame = NULL,
  p_site = NULL,
  p_period = NULL,
  circuit = NULL,
  effort_type = NULL,
  camera_mode = NULL,
  h_open = NULL,
  visibility_correction = NULL,
  visibility_se = NULL,
  angler_ratio = NULL,
  angler_ratio_se = NULL,
  open_start = NULL,
  day_start = NULL,
  night_date = "start",
  tz = NULL,
  # Appended so that existing positional calls bind as before (GH #539).
  wait_time = NULL,
  circuit_time = NULL,
  sampled = NULL,
  interview_sampled = NULL
) {
  # A grouped input would carry its grouping into every dplyr step that reads
  # the stored table (GH #441).
  calendar <- ungroup_input(calendar)
  refuse_nonsyntactic_names(calendar, "calendar")
  sampling_frame <- ungroup_input(sampling_frame)
  refuse_nonsyntactic_names(sampling_frame, "sampling_frame")
  # Recorded as a step for write_design() (GH #438): the calendar as given and
  # the arguments the caller supplied.
  step_supplied <- supplied_arg_names(match.call(), "calendar") # nolint: object_usage_linter
  step_calendar <- calendar

  # A survey day that does not start at midnight (night creels, GH #407) is
  # named by the calendar's day_start column or the argument, which is carried
  # into the calendar so there is one source to read.
  calendar <- apply_day_start_arg(calendar, day_start) # nolint: object_usage_linter

  # 1. Structural validation (Phase 1 validator)
  validate_calendar_schema(calendar) # nolint: object_usage_linter

  # A night design: counts and interviews are mapped to the night they belong
  # to when they are added (GH #407).
  night <- resolve_night_design(calendar, survey_type, night_date, tz) # nolint: object_usage_linter

  # 2. Resolve tidy selectors to column names
  date_col <- resolve_single_col(
    rlang::enquo(date),
    calendar,
    "date",
    rlang::caller_env()
  )

  strata_cols <- resolve_multi_cols(
    rlang::enquo(strata),
    calendar,
    "strata",
    rlang::caller_env()
  )

  site_col <- NULL
  site_quo <- rlang::enquo(site)
  if (!identical(survey_type, "bus_route") && !rlang::quo_is_null(site_quo)) {
    site_col <- resolve_single_col(
      site_quo,
      calendar,
      "site",
      rlang::caller_env()
    )
  }

  # --- Enum guard: reject unknown survey types ---
  if (!survey_type %in% VALID_SURVEY_TYPES) {
    creel_abort(
      c(
        "{.arg survey_type} {.val {survey_type}} is not recognized.",
        "x" = "Unknown survey type: {.val {survey_type}}.",
        "i" = "Valid types are: {.val {VALID_SURVEY_TYPES}}."
      ),
      class = "creel_error_invalid_survey_type"
    )
  }

  # Frame settings as resolved, for the design step (#438): a selector is
  # recorded as the column it chose, and p_period as its column or its number.
  frame_step <- list()

  # wait_time and circuit_time weight bus-route sites; on any other survey type
  # they would be dropped without effect, so they are refused.
  wait_quo <- rlang::enquo(wait_time)
  circuit_time_quo <- rlang::enquo(circuit_time)
  if (!identical(survey_type, "bus_route") &&
        (!rlang::quo_is_null(wait_quo) || !rlang::quo_is_null(circuit_time_quo))) {
    creel_abort(
      c(
        "{.arg wait_time} and {.arg circuit_time} apply only when {.arg survey_type} is {.val bus_route}.",
        "x" = "{.arg survey_type} is {.val {survey_type}}."
      ),
      class = "creel_error_invalid_input"
    )
  }

  # --- Bus-Route branch ---
  bus_route <- NULL
  if (identical(survey_type, "bus_route")) {
    if (is.null(sampling_frame) || !is.data.frame(sampling_frame)) {
      creel_abort(
        c(
          "{.arg sampling_frame} must be a data frame when {.arg survey_type} is {.val bus_route}.",
          "i" = "Provide a data frame with site, probability, and optional circuit columns."
        ),
        class = "creel_error_invalid_input"
      )
    }

    # The site's weight comes either as a selection probability (p_site) or,
    # on a route that visits every site each pass, as wait / circuit time
    # (Robson & Jones 1989; Pollock et al. 1994, eq. 15.10). Shares of the
    # circuit sum to less than 1 when the route has travel time, so they
    # cannot be squeezed into p_site's sum-to-1 rule (GH #539).
    p_site_quo <- rlang::enquo(p_site)
    by_wait <- !rlang::quo_is_null(wait_quo) || !rlang::quo_is_null(circuit_time_quo)
    if (by_wait && !rlang::quo_is_null(p_site_quo)) {
      creel_abort(
        c(
          "Supply either {.arg p_site} or {.arg wait_time} and {.arg circuit_time}, not both.",
          "i" = "With {.arg wait_time} and {.arg circuit_time}, the site's weight is wait / circuit time."
        ),
        class = "creel_error_invalid_input"
      )
    }
    if (by_wait && (rlang::quo_is_null(wait_quo) || rlang::quo_is_null(circuit_time_quo))) {
      creel_abort(
        c(
          "{.arg wait_time} and {.arg circuit_time} must be supplied together.",
          "i" = "The site's weight is wait / circuit time; one without the other has no weight."
        ),
        class = "creel_error_invalid_input"
      )
    }
    if (!by_wait && rlang::quo_is_null(p_site_quo)) {
      creel_abort(
        c(
          "{.arg p_site} is required when {.arg survey_type} is {.val bus_route}.",
          "i" = "Specify the column in {.arg sampling_frame} that holds site sampling probabilities.",
          "i" = paste(
            "On a route that visits every site each pass, give {.arg wait_time} and",
            "{.arg circuit_time} instead."
          )
        ),
        class = "creel_error_invalid_input"
      )
    }
    wait_time_col <- NULL
    circuit_time_col <- NULL
    if (by_wait) {
      wait_time_col <- resolve_single_col(wait_quo, sampling_frame, "wait_time", rlang::caller_env())
      circuit_time_col <- resolve_single_col(
        circuit_time_quo, sampling_frame, "circuit_time", rlang::caller_env()
      )
      p_site_col <- ".p_site"
    } else {
      p_site_col <- resolve_single_col(p_site_quo, sampling_frame, "p_site", rlang::caller_env())
    }

    # Resolve site column in sampling_frame (tidy selector, required for bus_route)
    site_frame_col <- NULL
    if (!rlang::quo_is_null(site_quo)) {
      site_frame_col <- resolve_single_col(site_quo, sampling_frame, "site", rlang::caller_env())
    } else {
      creel_abort(
        c(
          "{.arg site} is required when {.arg survey_type} is {.val bus_route}.",
          "i" = "Specify the column in {.arg sampling_frame} that identifies sites."
        ),
        class = "creel_error_invalid_input"
      )
    }

    # Resolve circuit column (optional; if omitted, default to single circuit ".circuit")
    circuit_col <- NULL
    circuit_quo <- rlang::enquo(circuit)
    if (!rlang::quo_is_null(circuit_quo)) {
      circuit_col <- resolve_single_col(circuit_quo, sampling_frame, "circuit", rlang::caller_env())
    }

    # Resolve p_period: either a column in sampling_frame OR a scalar numeric argument
    p_period_quo <- rlang::enquo(p_period)
    if (!rlang::quo_is_null(p_period_quo)) {
      pp <- resolve_frame_p_period(p_period_quo, sampling_frame, rlang::caller_env())
      p_period_col <- pp$col
      p_period_scalar <- pp$value
    } else {
      creel_abort(
        c(
          "{.arg p_period} is required when {.arg survey_type} is {.val bus_route}.",
          "i" = "Supply a column name from {.arg sampling_frame} or a scalar numeric in (0, 1]."
        ),
        class = "creel_error_invalid_input"
      )
    }

    frame_step <- list(site = site_frame_col, p_site = if (by_wait) NULL else p_site_col,
                       circuit = circuit_col,
                       p_period = if (is.null(p_period_scalar)) p_period_col else p_period_scalar,
                       wait_time = wait_time_col, circuit_time = circuit_time_col)

    # Build internal bus_route data frame with standardized column names
    br_df <- sampling_frame

    # Add default circuit column if omitted
    if (is.null(circuit_col)) {
      br_df[[".circuit"]] <- ".default"
      circuit_col <- ".circuit"
    }

    # Add p_period column if scalar was provided
    if (!is.null(p_period_scalar)) {
      br_df[[".p_period"]] <- p_period_scalar
      p_period_col <- ".p_period"
    }

    # The share of the circuit spent at the site. Values that are not positive
    # numbers are refused in validate_creel_design(), before this is used.
    if (by_wait) {
      waits <- br_df[[wait_time_col]]
      circuit_times <- br_df[[circuit_time_col]]
      br_df[[".p_site"]] <- if (is.numeric(waits) && is.numeric(circuit_times)) {
        waits / circuit_times
      } else {
        NA_real_
      }
    }

    # Compute pi_i = p_site * p_period
    br_df[[".pi_i"]] <- br_df[[p_site_col]] * br_df[[p_period_col]]

    # Store resolved column mappings alongside the data
    bus_route <- list(
      data = br_df,
      site_col = site_frame_col,
      circuit_col = circuit_col,
      p_site_col = p_site_col,
      p_period_col = p_period_col,
      pi_i_col = ".pi_i",
      wait_time_col = wait_time_col,
      circuit_time_col = circuit_time_col
    )
  }

  # --- Ice branch ---
  ice <- NULL
  if (identical(survey_type, "ice")) {
    # (a) Validate effort_type: required, must be one of the two valid values
    valid_ice_effort_types <- c("time_on_ice", "active_fishing_time")
    if (is.null(effort_type) || !effort_type %in% valid_ice_effort_types) {
      creel_abort(c(
        "{.arg effort_type} is required for {.val ice} survey designs.",
        "x" = if (is.null(effort_type)) {
          "No {.arg effort_type} supplied."
        } else {
          "Unknown {.arg effort_type}: {.val {effort_type}}."
        },
        "i" = "Valid values: {.val {valid_ice_effort_types}}."
      ))
    }

    # (b) If sampling_frame is supplied, validate all p_site == 1.0 (floating-point safe)
    # Resolve p_site column: use tidy selector if provided, otherwise look for "p_site" by name
    if (!is.null(sampling_frame) && is.data.frame(sampling_frame)) {
      p_site_quo_ice <- rlang::enquo(p_site)
      p_site_col_ice <- NULL
      if (!rlang::quo_is_null(p_site_quo_ice)) {
        p_site_col_ice <- resolve_single_col(
          p_site_quo_ice,
          sampling_frame,
          "p_site",
          rlang::caller_env()
        )
      } else if ("p_site" %in% names(sampling_frame)) {
        p_site_col_ice <- "p_site"
      }
      frame_step$p_site <- p_site_col_ice
      if (!is.null(p_site_col_ice)) {
        p_site_vals_ice <- sampling_frame[[p_site_col_ice]]
        bad <- which(abs(p_site_vals_ice - 1.0) > 1e-9) # nolint: object_usage_linter
        if (length(bad) > 0) {
          creel_abort(c(
            "All {.field p_site} values must equal 1.0 for ice surveys (p_site is fixed at 1).",
            "x" = "{length(bad)} value{?s} not equal to 1.0 at row{?s} {bad}.",
            "i" = "Ice surveys assume all sites are sampled with certainty (p_site = 1.0)."
          ))
        }
      }
    }

    # Resolve p_period for ice: scalar numeric or column in sampling_frame
    p_period_ice_col <- NULL
    p_period_ice_scalar <- NULL
    p_period_quo_ice <- rlang::enquo(p_period)
    if (!rlang::quo_is_null(p_period_quo_ice)) {
      frame_ice <- if (is.data.frame(sampling_frame)) sampling_frame else NULL
      pp <- resolve_frame_p_period(p_period_quo_ice, frame_ice, rlang::caller_env())
      p_period_ice_col <- pp$col
      p_period_ice_scalar <- pp$value
      frame_step$p_period <- if (is.null(pp$value)) pp$col else pp$value
    }

    # (c) Build a synthetic bus_route slot so add_interviews() can join .pi_i
    # For ice: p_site = 1.0, so pi_i = p_site * p_period = p_period
    # We use a single synthetic site (".ice_site") and circuit (".default")
    if (!is.null(sampling_frame) && is.data.frame(sampling_frame)) {
      # Build from sampling_frame: resolve site column (optional for ice)
      ice_sf <- sampling_frame
      ice_sf[[".circuit"]] <- ".default"
      circuit_col_ice <- ".circuit"

      # Resolve site col if provided (optional for ice)
      site_frame_col_ice <- NULL
      if (!rlang::quo_is_null(site_quo)) {
        tryCatch(
          {
            site_frame_col_ice <- resolve_single_col(
              site_quo,
              sampling_frame,
              "site",
              rlang::caller_env()
            )
          },
          error = function(e) NULL
        )
      }
      if (is.null(site_frame_col_ice)) {
        ice_sf[[".ice_site"]] <- seq_len(nrow(ice_sf))
        site_frame_col_ice <- ".ice_site"
      }

      # Add p_period column if scalar
      if (!is.null(p_period_ice_scalar)) {
        ice_sf[[".p_period"]] <- p_period_ice_scalar
        p_period_ice_col <- ".p_period"
      }

      # Compute pi_i = 1.0 * p_period = p_period
      ice_sf[[".pi_i"]] <- ice_sf[[p_period_ice_col]]

      bus_route <- list(
        data = ice_sf,
        site_col = site_frame_col_ice,
        circuit_col = circuit_col_ice,
        p_site_col = NULL,
        p_period_col = p_period_ice_col,
        pi_i_col = ".pi_i"
      )
    } else {
      # No sampling_frame: build single-site synthetic bus_route frame
      p_period_val <- if (!is.null(p_period_ice_scalar)) p_period_ice_scalar else 1.0
      ice_sf <- data.frame(
        .ice_site = ".all",
        .circuit = ".default",
        .p_period = p_period_val,
        .pi_i = p_period_val,
        stringsAsFactors = FALSE
      )
      bus_route <- list(
        data = ice_sf,
        site_col = ".ice_site",
        circuit_col = ".circuit",
        p_site_col = NULL,
        p_period_col = ".p_period",
        pi_i_col = ".pi_i"
      )
    }

    # (d) Build ice slot
    ice <- list(
      survey_type = "ice",
      effort_type = effort_type,
      p_period_col = if (!is.null(p_period_ice_col)) p_period_ice_col else ".p_period",
      pi_i_col = ".pi_i"
    )
    if (!is.null(p_period_ice_scalar)) {
      ice$p_period_scalar <- p_period_ice_scalar
    }
  }

  # --- Camera branch ---
  camera <- NULL
  if (identical(survey_type, "camera")) {
    valid_camera_modes <- c("counter", "ingress_egress")
    if (is.null(camera_mode) || !camera_mode %in% valid_camera_modes) {
      creel_abort(c(
        "{.arg camera_mode} is required for {.val camera} survey designs.",
        "x" = if (is.null(camera_mode)) {
          "No {.arg camera_mode} supplied."
        } else {
          "Unknown {.arg camera_mode}: {.val {camera_mode}}."
        },
        "i" = "Valid values: {.val {valid_camera_modes}}."
      ))
    }
    camera <- list(survey_type = "camera", camera_mode = camera_mode)
  }

  # --- Aerial branch ---
  aerial <- NULL
  if (identical(survey_type, "aerial")) {
    # h_open validation: required positive numeric scalar
    if (is.null(h_open) || !is.numeric(h_open) || length(h_open) != 1L || h_open <= 0) {
      creel_abort(c(
        "{.arg h_open} is required for {.val aerial} survey designs.",
        "x" = if (is.null(h_open)) {
          "No {.arg h_open} supplied."
        } else {
          "Invalid {.arg h_open}: {.val {h_open}}. Must be a positive numeric scalar."
        },
        "i" = "Example: {.code h_open = 14}"
      ))
    }
    # Both aerial corrections are shared multipliers estimated from data, so
    # they validate identically; see validate_shared_multiplier() for why each
    # is required rather than silently defaulted (GH #135, #158).
    vis <- validate_shared_multiplier( # nolint: object_usage_linter
      value = visibility_correction,
      se = visibility_se,
      value_arg = "visibility_correction",
      se_arg = "visibility_se",
      required_class = "creel_error_visibility_correction_required",
      se_class = "creel_error_visibility_se_without_correction",
      required_hint = c(
        "x" = "It was previously defaulted to {.val 1}, which silently asserted that every angler was detected.",
        "i" = "Supply the detection probability as a number in (0, 1] - e.g. {.code visibility_correction = 0.372}.",
        "i" = "For a published ground-truthing ratio {.var r} (ground/aerial, > 1), pass {.code 1 / r}."
      ),
      # The `> 1` case is where a reader of the source paper lands: published
      # ground-truthing ratios are ratios, not probabilities, and exceed 1
      # exactly when the correction matters (GH #157).
      above_one_hint = c(
        "i" = paste0(
          "Values above 1 usually mean a published ground-truthing ratio ",
          "{.var r} = ground/aerial was passed directly."
        ),
        "i" = "{.arg visibility_correction} is a detection probability: pass {.code 1 / r} instead.",
        "i" = "Smucker et al. (2010) report {.var r} = 2.69 for shore anglers, i.e. {.code 1 / 2.69 = 0.372}."
      ),
      se_hint = c(
        "i" = "It is the standard error of {.arg visibility_correction}, on the same (0, 1] probability scale.",
        "i" = "For an SE published on the ratio scale, convert with {.code se_r / r^2}."
      )
    )

    ang <- validate_shared_multiplier( # nolint: object_usage_linter
      value = angler_ratio,
      se = angler_ratio_se,
      value_arg = "angler_ratio",
      se_arg = "angler_ratio_se",
      required_class = "creel_error_angler_ratio_required",
      se_class = "creel_error_angler_ratio_se_without_ratio",
      required_hint = c(
        "x" = "An aerial count is a raw observer count; nothing in it distinguishes anglers from other people.",
        "i" = "Supply the angler-to-people ratio as a number in (0, 1] - Smucker et al. (2010) use {.val 0.404}.",
        "i" = paste0(
          "If the count column already records anglers, say so with ",
          "{.code angler_ratio = 1, angler_ratio_se = 0}."
        ),
        "i" = "For a count of boats, expand it with {.fn derive_angler_count} before {.fn add_counts} instead."
      ),
      above_one_hint = c(
        "i" = "{.arg angler_ratio} is a proportion of counted people, so it cannot exceed 1."
      ),
      se_hint = c(
        "i" = "It is the standard error of {.arg angler_ratio}, on the same (0, 1] proportion scale."
      )
    )
    # open_start validation: optional, must be non-negative numeric scalar if supplied
    if (
      !is.null(open_start) &&
        (!is.numeric(open_start) || length(open_start) != 1L || open_start < 0)
    ) {
      creel_abort(c(
        "{.arg open_start} must be a single non-negative number (decimal hours).",
        "x" = "Supplied value {.val {open_start}} is invalid.",
        "i" = "Example: {.code open_start = 5.5} means fishing begins at 5:30 AM."
      ))
    }
    # Normalise the opt-out to the numbers the estimators consume, so no
    # downstream site has to re-interpret the string.
    #
    # The point estimate divides by 1 (no correction), and the SE component is
    # NA rather than 0 or absent: opting out still leaves the correction's
    # uncertainty unpropagated, and NA is the package's mark for uncertainty it
    # cannot measure. A 0 here would claim the multiplier is known exactly,
    # which is the defect this argument group exists to close (GH #135); an
    # absent component would claim the correction does not apply at all, which
    # is the camera raw path's situation, not this one (GH #141).
    aerial <- list(
      survey_type = "aerial",
      h_open = h_open,
      visibility_correction = vis$value,
      visibility_se = vis$se,
      visibility_declared = vis$declared,
      angler_ratio = ang$value,
      angler_ratio_se = ang$se,
      angler_ratio_declared = ang$declared,
      open_start = open_start
    )
  }

  # 3. Construct and validate
  design <- new_creel_design(
    calendar = calendar,
    date_col = date_col,
    strata_cols = strata_cols,
    site_col = site_col,
    design_type = survey_type,
    bus_route = bus_route,
    ice = ice,
    camera = camera,
    aerial = aerial
  )
  design$night <- night
  design$sampled_col <- resolve_sampled_register( # nolint: object_usage_linter
    rlang::enquo(sampled), calendar, survey_type, rlang::caller_env()
  )
  design$interview_sampled_col <- resolve_interview_register( # nolint: object_usage_linter
    rlang::enquo(interview_sampled), calendar, survey_type, rlang::caller_env()
  )
  # A night design's zone is recorded even when it came from the tidycreel.tz
  # option, so the bundle does not depend on the session that reads it.
  if (!is.null(night)) step_supplied <- union(step_supplied, "tz")
  design <- record_step( # nolint: object_usage_linter
    design, "creel_design",
    list(date = date_col, strata = strata_cols,
         site = if (is.null(frame_step$site)) site_col else frame_step$site,
         p_site = frame_step$p_site, circuit = frame_step$circuit,
         p_period = frame_step$p_period,
         wait_time = frame_step$wait_time, circuit_time = frame_step$circuit_time,
         effort_type = effort_type,
         design_type = survey_type, survey_type = survey_type,
         day_start = day_start, night_date = night_date,
         tz = if (is.null(night)) tz else night$tz,
         camera_mode = camera_mode, h_open = h_open,
         visibility_correction = visibility_correction, visibility_se = visibility_se,
         angler_ratio = angler_ratio, angler_ratio_se = angler_ratio_se,
         open_start = open_start, sampled = design$sampled_col,
         interview_sampled = design$interview_sampled_col),
    step_supplied, "calendar", step_calendar,
    extra = list(sampling_frame = sampling_frame)
  )
  validate_creel_design(design)
}

#' Resolve the register of interview days (GH #628)
#'
#' A survey that draws interview days separately from count days says which
#' days were interview days. The catch-rate stage uses no day counts -- its
#' interviews are equal-probability draws within the stratum -- so the
#' register only says which days an interview may come from.
#'
#' @keywords internal
#' @noRd
resolve_interview_register <- function(quo, calendar, survey_type, call) {
  if (rlang::quo_is_null(quo)) {
    return(NULL)
  }
  if (survey_type %in% c("bus_route", "ice")) {
    creel_abort(
      c(
        "{.arg interview_sampled} does not apply to {.val {survey_type}} designs.",
        "i" = "Their interviews are the effort data, so interview days are the sampled \\
               days; name them with {.arg sampled}."
      ),
      class = "creel_error_interview_register",
      call = call
    )
  }
  col <- resolve_single_col(quo, calendar, "interview_sampled", call)
  # These names already mark the COUNT days (calendar_worked_rows()), so the
  # interview register would be read as the count register too.
  if (col %in% c("sampled", "p_period", "period_id")) {
    creel_abort(
      c(
        "{.arg interview_sampled} cannot be the {.field {col}} column.",
        "x" = "{.field {col}} already marks the days counts were taken.",
        "i" = "Put the interview days in a column of their own, e.g. {.field interviewed}."
      ),
      class = "creel_error_interview_register",
      call = call
    )
  }
  x <- calendar[[col]]
  if (!is.logical(x) || anyNA(x)) {
    creel_abort(
      c(
        "{.arg interview_sampled} must name a logical calendar column with no missing values.",
        "x" = "{.field {col}} is {.cls {class(x)[1]}}{if (anyNA(x)) ' with missing values' else ''}.",
        "i" = "Mark each calendar day {.val {TRUE}} if interviews were scheduled and \\
               {.val {FALSE}} if not."
      ),
      class = "creel_error_interview_register",
      call = call
    )
  }
  if (!any(x)) {
    creel_abort(
      "{.arg interview_sampled} marks no calendar day as an interview day.",
      class = "creel_error_interview_register",
      call = call
    )
  }
  col
}

#' Resolve the register of sampled days (GH #591)
#'
#' Bus-route and ice interviews are the only record of which days were
#' worked, so a worked day on which nobody fished leaves no trace in them.
#' Expanding to a stratum or period total needs n_h, the days sampled per
#' stratum, including those empty ones: counting only the days with
#' interviews averages over the fished days and inflates the season total.
#' The register is a logical calendar column naming every sampled day.
#'
#' @return The column name, or `NULL` when `sampled` was not given.
#' @keywords internal
#' @noRd
resolve_sampled_register <- function(sampled_quo, calendar, survey_type, call) {
  if (rlang::quo_is_null(sampled_quo)) {
    return(NULL)
  }
  if (!survey_type %in% c("bus_route", "ice")) {
    creel_abort(
      c(
        "{.arg sampled} applies to bus-route and ice designs only.",
        "i" = "Other designs take their sampled days from the counts \\
               ({.fn add_counts})."
      ),
      class = "creel_error_sampled_register",
      call = call
    )
  }
  col <- resolve_single_col(sampled_quo, calendar, "sampled", call)
  x <- calendar[[col]]
  if (!is.logical(x) || anyNA(x)) {
    creel_abort(
      c(
        "{.arg sampled} must name a logical calendar column with no missing values.",
        "x" = "{.field {col}} is {.cls {class(x)[1]}}{if (anyNA(x)) ' with missing values' else ''}.",
        "i" = "Mark each calendar day {.val {TRUE}} if it was worked and \\
               {.val {FALSE}} if not; an unknown day cannot be counted either way."
      ),
      class = "creel_error_sampled_register",
      call = call
    )
  }
  if (!any(x)) {
    creel_abort(
      "{.arg sampled} marks no calendar day as sampled.",
      class = "creel_error_sampled_register",
      call = call
    )
  }
  col
}

#' Refuse table rows whose section was never registered (SEC-01)
#'
#' One check for both attach orders: `add_counts()` or `add_interviews()` after
#' `add_sections()`, and `add_sections()` after either (#595, #597). An unregistered section is for the
#' caller to resolve; it is never dropped or registered on their behalf.
#'
#' @param data The table holding a section column (counts or interviews).
#' @param sections Data frame of registered sections.
#' @param section_col Name of the section column in both tables.
#' @param what Noun phrase naming `data` in the message.
#' @param hint Final advice line; may use cli markup.
#'
#' @return `NULL`, invisibly. Aborts when `data` holds an unregistered section.
#'
#' @keywords internal
#' @noRd
check_sections_registered <- function(data, sections, section_col, what, hint) {
  if (!section_col %in% names(data)) {
    return(invisible(NULL))
  }
  valid_sections <- sections[[section_col]]
  bad_vals <- setdiff(unique(data[[section_col]]), valid_sections)
  if (length(bad_vals) > 0) {
    creel_abort(c(
      "{what} contains {length(bad_vals)} unregistered section value{?s}.",
      "x" = "{length(bad_vals)} unknown section{?s}: {.val {bad_vals}}.",
      "i" = "Registered sections: {.val {valid_sections}}.",
      "i" = hint
    ))
  }
  invisible(NULL)
}

#' Low-level creel_design constructor
#'
#' Internal constructor that creates the creel_design structure with type
#' checking only. Does not perform semantic validation. Use [creel_design()]
#' for user-facing construction.
#'
#' @param calendar Data frame with calendar data
#' @param date_col Character name of date column
#' @param strata_cols Character vector of strata column names
#' @param site_col Character name of site column, or NULL
#' @param design_type Character design type
#' @param bus_route Named list with resolved sampling frame and column mappings
#'   for bus-route designs. NULL for non-bus-route designs.
#'
#' @return A creel_design object (list with class attribute)
#'
#' @keywords internal
#' @noRd
new_creel_design <- function(
  calendar,
  date_col,
  strata_cols,
  site_col = NULL,
  design_type = "instantaneous",
  bus_route = NULL,
  ice = NULL,
  camera = NULL,
  aerial = NULL
) {
  stopifnot(is.data.frame(calendar))
  stopifnot(is.character(date_col), length(date_col) == 1)
  stopifnot(is.character(strata_cols), length(strata_cols) >= 1)
  stopifnot(is.null(site_col) || (is.character(site_col) && length(site_col) == 1))
  stopifnot(is.character(design_type), length(design_type) == 1)
  stopifnot(is.null(bus_route) || is.list(bus_route))
  stopifnot(is.null(ice) || is.list(ice))
  stopifnot(is.null(camera) || is.list(camera))
  stopifnot(is.null(aerial) || is.list(aerial))

  structure(
    list(
      calendar = calendar,
      date_col = date_col,
      strata_cols = strata_cols,
      site_col = site_col,
      design_type = design_type,
      counts = NULL,
      survey = NULL,
      bus_route = bus_route, # NULL for non-bus_route designs
      ice = ice, # NULL for non-ice designs
      camera = camera, # NULL for non-camera designs
      aerial = aerial, # NULL for non-aerial designs
      sections = NULL,
      section_col = NULL
    ),
    class = "creel_design"
  )
}

#' Validate creel_design object (Tier 1)
#'
#' Performs semantic validation on a creel_design object. Checks that the
#' user-specified columns have appropriate types and values for creel survey
#' analysis.
#'
#' @param x A creel_design object
#'
#' @return Invisibly returns the input object on success. Aborts with
#'   informative cli error message on validation failure.
#'
#' @keywords internal
#' @noRd
validate_creel_design <- function(x) {
  cal <- x$calendar

  # Tier 1: Date column is actually Date class
  if (!inherits(cal[[x$date_col]], "Date")) {
    creel_abort(c(
      "Column {.var {x$date_col}} must be of class {.cls Date}.",
      "x" = "Column {.var {x$date_col}} is {.cls {class(cal[[x$date_col]])[1]}}.",
      "i" = "Convert with {.code as.Date()}."
    ))
  }

  # Tier 1: Date column has no NA values
  if (anyNA(cal[[x$date_col]])) {
    creel_abort(
      c(
        "Column {.var {x$date_col}} must not contain {.val NA} values.",
        "i" = "Remove or impute missing dates before creating a design."
      ),
      class = "creel_error_schema_validation"
    )
  }

  # Tier 1: Strata columns exist and are character/factor
  for (col in x$strata_cols) {
    if (!is.character(cal[[col]]) && !is.factor(cal[[col]])) {
      creel_abort(c(
        "Strata column {.var {col}} must be character or factor.",
        "x" = "Column {.var {col}} is {.cls {class(cal[[col]])[1]}}."
      ))
    }
  }

  # Tier 1: every calendar day has a known stratum. A day with an NA stratum
  # belongs to no stratum, so it has no N_h to be counted in; it used to be
  # accepted here and refused much later with advice to sample it (GH #442).
  # An unknown stratum is for the surveyor to resolve, not to drop.
  na_strata <- x$strata_cols[vapply(x$strata_cols, function(col) anyNA(cal[[col]]), logical(1))]
  if (length(na_strata) > 0L) {
    na_days <- unique(cal[[x$date_col]][Reduce(`|`, lapply(na_strata, function(col) is.na(cal[[col]])))])
    n_na <- length(na_days) # nolint: object_usage_linter
    shown <- format(utils::head(sort(na_days), 5)) # nolint: object_usage_linter
    creel_abort(
      c(
        "Every calendar day must have a known stratum.",
        "x" = "{n_na} calendar {cli::qty(n_na)}day{?s} {?has/have} a missing value in \\
               {.field {na_strata}}: {shown}{if (n_na > 5) ', ...' else ''}.",
        "i" = "Assign each day to a stratum, or remove days outside the survey \\
               period from the calendar."
      ),
      class = "creel_error_strata_missing"
    )
  }

  # Tier 1: Site column (if provided) is character/factor
  if (!is.null(x$site_col)) {
    if (!is.character(cal[[x$site_col]]) && !is.factor(cal[[x$site_col]])) {
      creel_abort(c(
        "Site column {.var {x$site_col}} must be character or factor.",
        "x" = "Column {.var {x$site_col}} is {.cls {class(cal[[x$site_col]])[1]}}."
      ))
    }
  }

  # Tier 1: Bus-Route probability validation (skip for ice — p_site is always 1.0)
  if (!is.null(x$bus_route) && !identical(x$design_type, "ice")) {
    br <- x$bus_route$data
    p_site_col <- x$bus_route$p_site_col
    p_period_col <- x$bus_route$p_period_col
    circuit_col <- x$bus_route$circuit_col
    wait_time_col <- x$bus_route$wait_time_col
    circuit_time_col <- x$bus_route$circuit_time_col
    by_wait <- !is.null(wait_time_col)

    # Wait-time weighting (GH #539): checked on the inputs, so a bad wait is
    # reported as a wait rather than as the p_site it became.
    if (by_wait) {
      for (col in c(wait_time_col, circuit_time_col)) {
        vals <- br[[col]]
        if (!is.numeric(vals) || any(is.na(vals) | vals <= 0)) {
          bad <- if (is.numeric(vals)) which(is.na(vals) | vals <= 0) else seq_along(vals) # nolint: object_usage_linter
          creel_abort(
            c(
              "{.field {col}} must hold positive numbers.",
              "x" = "{length(bad)} value{?s} not a positive number at row{?s} {bad}.",
              "i" = "{.arg wait_time} and {.arg circuit_time} are durations in the same unit."
            ),
            class = "creel_error_invalid_input"
          )
        }
      }
      for (circ in unique(br[[circuit_col]])) {
        circ_rows <- br[[circuit_col]] == circ
        ct <- br[[circuit_time_col]][circ_rows]
        if (max(ct) - min(ct) > 1e-10) {
          creel_abort(
            c(
              "{.field {circuit_time_col}} must be constant within each circuit.",
              "x" = "Circuit {.val {circ}} has circuit times {.val {unique(ct)}}.",
              "i" = "The circuit time is the time to complete the whole circuit, travel included."
            ),
            class = "creel_error_invalid_input"
          )
        }
        total_wait <- sum(br[[wait_time_col]][circ_rows])
        if (total_wait > ct[[1]] * (1 + 1e-6)) {
          creel_abort(
            c(
              "The waits in a circuit cannot add up to more than its circuit time.",
              "x" = "Circuit {.val {circ}}: total wait {total_wait}, circuit time {ct[[1]]}.",
              "i" = "The circuit time includes every wait and the travel between sites."
            ),
            class = "creel_error_invalid_input"
          )
        }
      }
    }

    # All p_site values must be in (0, 1]
    p_site_vals <- br[[p_site_col]]
    if (any(is.na(p_site_vals)) || any(p_site_vals <= 0) || any(p_site_vals > 1)) {
      bad <- which(is.na(p_site_vals) | p_site_vals <= 0 | p_site_vals > 1) # nolint: object_usage_linter
      creel_abort(
        c(
          "All {.field p_site} values must be in the range (0, 1].",
          "x" = "{length(bad)} value{?s} out of range at row{?s} {bad}.",
          "i" = "Sampling probabilities must be positive and at most 1.0."
        ),
        class = "creel_error_invalid_input"
      )
    }

    # All p_period values must be in (0, 1]
    p_period_vals <- br[[p_period_col]]
    if (any(is.na(p_period_vals)) || any(p_period_vals <= 0) || any(p_period_vals > 1)) {
      bad <- which(is.na(p_period_vals) | p_period_vals <= 0 | p_period_vals > 1) # nolint: object_usage_linter
      creel_abort(
        c(
          "All {.field p_period} values must be in the range (0, 1].",
          "x" = "{length(bad)} value{?s} out of range at row{?s} {bad}.",
          "i" = "Sampling probabilities must be positive and at most 1.0."
        ),
        class = "creel_error_invalid_input"
      )
    }

    # p_site values must sum to 1.0 per circuit (tolerance 1e-6). Shares of the
    # circuit from wait times sum to less than 1 when there is travel, and were
    # checked against the circuit time above.
    circuits <- unique(br[[circuit_col]])
    for (circ in if (by_wait) character() else circuits) {
      circ_rows <- br[[circuit_col]] == circ
      circ_sum <- sum(br[[p_site_col]][circ_rows])
      if (abs(circ_sum - 1.0) > 1e-6) {
        creel_abort(
          c(
            "{.field p_site} values must sum to 1.0 within each circuit.",
            "x" = "Circuit {.val {circ}}: sum = {round(circ_sum, 8)} (tolerance 1e-6).",
            "i" = "Adjust {.field p_site} values so they sum to exactly 1.0 per circuit."
          ),
          class = "creel_error_invalid_input"
        )
      }
    }

    # p_period must be uniform within each circuit
    for (circ in circuits) {
      circ_rows <- br[[circuit_col]] == circ
      circ_p_period <- br[[p_period_col]][circ_rows]
      circ_range <- max(circ_p_period) - min(circ_p_period) # nolint: object_usage_linter
      if (circ_range > 1e-10) {
        p_min <- round(min(circ_p_period), 8) # nolint: object_usage_linter
        p_max <- round(max(circ_p_period), 8) # nolint: object_usage_linter
        creel_abort(
          c(
            "p_period must be constant within each circuit.",
            "x" = "Circuit {.val {circ}} has differing {.field p_period} values (min={p_min}, max={p_max}).",
            "i" = "p_period is the probability of selecting the circuit's sampling period; it should not vary by site."
          ),
          class = "creel_error_invalid_input"
        )
      }
    }

    # Defensive: pi_i values must be in (0, 1] after computation
    pi_i_col <- x$bus_route$pi_i_col
    pi_i_vals <- br[[pi_i_col]]
    if (any(is.na(pi_i_vals)) || any(pi_i_vals <= 0) || any(pi_i_vals > 1)) {
      bad <- which(is.na(pi_i_vals) | pi_i_vals <= 0 | pi_i_vals > 1) # nolint: object_usage_linter
      creel_abort(
        c(
          "Computed inclusion probabilities ({.field .pi_i}) must be in the range (0, 1].",
          "x" = "{length(bad)} value{?s} out of range at row{?s} {bad}.",
          "i" = "pi_i = p_site * p_period must be a valid probability."
        ),
        class = "creel_error_invalid_input"
      )
    }
  }

  invisible(x)
}

#' Drop any dplyr grouping from a table the design will store
#'
#' Internal (GH #441). A grouped or rowwise tibble keeps its grouping when
#' stored, and every later dplyr step on it (`distinct()`, `count()`, joins)
#' then works within groups: counts grouped by a non-stratum column inflated
#' expanded effort 4.3-fold, and a grouped calendar reported a census (SE 0),
#' with no message. Applied once at each entry point, so no consumer needs its
#' own copy. Anything that is not a data frame is returned unchanged for the
#' caller's own validation to reject.
#'
#' @keywords internal
#' @noRd
ungroup_input <- function(x) {
  if (inherits(x, c("grouped_df", "rowwise_df"))) dplyr::ungroup(x) else x
}

#' Refuse column names that are not syntactic R names
#'
#' Internal (GH #674). The estimators build model formulas from column names
#' -- strata, counts, catch, effort, `by` groups -- and a name such as
#' `day type` or `angler count` does not parse in one: every rate, total and
#' grouped effort stopped with an R parse error ("unexpected symbol"), while a
#' few paths (a single strata column for effort, GH #422; the aerial GLMM, GH
#' #400) happened to work. One rule replaces that patchwork: a data frame
#' handed to `creel_design()` or an `add_*()` function may not carry a
#' non-syntactic column name, whether or not the design uses the column, since
#' any column can later be named in `by`. Checked against `make.names()`, so
#' spaces, leading digits or underscores, punctuation, reserved words and empty
#' names are all refused. Anything that is not a data frame is left for the
#' caller's own validation.
#'
#' @param x The data frame as supplied.
#' @param arg Its argument name, for the message.
#' @keywords internal
#' @noRd
refuse_nonsyntactic_names <- function(x, arg, call = rlang::caller_env()) {
  if (!is.data.frame(x)) {
    return(invisible(NULL))
  }
  nms <- names(x)
  nms[is.na(nms)] <- ""
  # A header that is not valid text in this locale (a Windows-1252 file read as
  # UTF-8, say) makes make.names() itself fail; say what happened instead.
  undecodable <- !validEnc(nms)
  if (any(undecodable)) {
    creel_abort(
      c(
        "{.arg {arg}} has {cli::qty(sum(undecodable))}{?a column name/column names} that {?is/are} not valid text in this locale's encoding.",
        "i" = "Re-read the file with its encoding declared, for example \\
               {.code read.csv(file, fileEncoding = \"latin1\")}, then rename any non-syntactic columns."
      ),
      class = "creel_error_nonsyntactic_names",
      call = call
    )
  }
  # The repair suggested is the one the message recommends, over the whole
  # header with unique = TRUE, so it cannot collide with a column already there.
  repaired <- make.names(nms, unique = TRUE)
  is_bad <- nms != make.names(nms)
  if (!any(is_bad)) {
    return(invisible(NULL))
  }
  bad <- nms[is_bad]
  shown <- ifelse(bad == "", "<empty>", bad) # nolint: object_usage_linter
  suggested <- repaired[is_bad] # nolint: object_usage_linter
  creel_abort(
    c(
      "{.arg {arg}} has {cli::qty(length(bad))}{?a column name/column names} that {?is/are} not {?a/} syntactic R name{?s}: {.val {shown}}.",
      "x" = "tidycreel builds model formulas from column names, and such a name does not parse in one.",
      "i" = "Rename {cli::qty(length(bad))}{?it/them} first, for example to {.val {suggested}}: \\
             {.code names(x) <- make.names(names(x), unique = TRUE)} or {.code janitor::clean_names()}.",
      "i" = "For files read with fixed column names, map them with {.fn creel_schema}."
    ),
    class = "creel_error_nonsyntactic_names",
    call = call
  )
}

#' Resolve single column from tidy selector
#'
#' Internal helper to resolve a tidy selector expression to exactly one column
#' name. Used for date and site parameters.
#'
#' @param expr Quosure containing the tidy selector expression
#' @param data Data frame to select from
#' @param arg_name Name of the argument (for error messages)
#' @param error_call Calling environment for error reporting
#'
#' @return Character scalar with the selected column name
#'
#' @keywords internal
#' @noRd
# Normalise an identifier column to character.
#
# An interview, catch or length uid is a LABEL, not a quantity: nothing is ever
# summed, averaged or compared by magnitude on it. What it must do is join, and
# a join key whose type depends on where the data came from does not reliably
# join. The CSV reader infers a bare integer column as numeric while a JSON API
# serves the same ids as strings, so the same survey reached the design with a
# numeric uid from one backend and a character uid from the other (GH #345).
#
# NOT `as.character()`. R renders a numeric 100000 as "1e+05", so a naive
# coercion silently rewrites every id at or above 1e5 -- in the join key, which
# is the one column where a corrupted value cannot be noticed by looking at a
# total. `format(scientific = FALSE)` is no better: it appends ".0" to whole
# numbers. `sprintf("%.0f", ...)` is exact for every whole value R can hold.
#
# A non-whole numeric is left to `as.character()`: it is not an id anyone
# intended, and silently truncating the fractional part would invent a match.
#' @noRd
as_uid_character <- function(x) {
  if (is.character(x)) {
    return(x)
  }
  if (is.factor(x)) {
    return(as.character(x))
  }
  if (is.numeric(x)) {
    finite <- !is.na(x) & is.finite(x)
    if (all(x[finite] == trunc(x[finite]))) {
      out <- rep(NA_character_, length(x))
      out[finite] <- sprintf("%.0f", x[finite])
      # A non-finite numeric is not an id; keep whatever it renders as rather
      # than turning it into NA and inventing a missing key.
      odd <- !is.na(x) & !finite
      if (any(odd)) out[odd] <- as.character(x[odd])
      return(out)
    }
  }
  as.character(x)
}

# Refuse catch/length/age rows whose interview id is not in the design.
#
# The `*_uid` argument names the column of the CHILD table that holds the
# INTERVIEW id, but reads like a per-row id -- and tidycreel.connect creates
# per-row `catch_uid` / `length_uid` columns, so passing one fails here (GH
# #374). When the passed column has a distinct value on every row, say so as a
# conditional hint: a real interview-id column usually repeats, but not when
# every interview has one row, so distinct values are a clue, not proof.
# The values listed are capped: a per-row id leaves thousands unmatched.
#' @noRd
abort_unmatched_uid <- function(unmatched, ids, arg, col, what, call = rlang::caller_env()) {
  n <- length(unmatched)
  shown <- utils::head(unmatched, 5L)
  per_row <- length(ids) > 1L && !anyDuplicated(ids)
  creel_abort(
    c(
      "{n} interview ID{?s} in {what} data not found in design interviews:",
      # Each id referenced by index, never pasted into the template: an id
      # holding braces would otherwise be read as cli markup.
      stats::setNames(
        paste0("{.val {shown[", seq_along(shown), "]}}"),
        rep("x", length(shown))
      ),
      if (n > length(shown)) c(" " = "... and {n - length(shown)} more."),
      "i" = "Every {what} row must reference an interview in the design.",
      if (per_row) {
        c("i" = paste0(
          "{.arg {arg}} names the column holding each row's INTERVIEW id. ",
          "{.field {col}} has a different value on every row: if it is a ",
          "per-row id, pass the column that holds the interview id instead."
        ))
      }
    ),
    class = "creel_error_invalid_input",
    call = call
  )
}

resolve_single_col <- function(expr, data, arg_name, error_call = rlang::caller_env()) {
  loc <- tidyselect::eval_select(
    expr,
    data = data,
    allow_rename = FALSE,
    allow_empty = FALSE,
    error_call = error_call
  )
  if (length(loc) != 1) {
    creel_abort(
      "{.arg {arg_name}} must select exactly one column, not {length(loc)}.",
      call = error_call
    )
  }
  names(loc)
}

#' Resolve multiple columns from tidy selector
#'
#' Internal helper to resolve a tidy selector expression to one or more column
#' names. Used for strata parameter.
#'
#' @param expr Quosure containing the tidy selector expression
#' @param data Data frame to select from
#' @param arg_name Name of the argument (for error messages)
#' @param error_call Calling environment for error reporting
#'
#' @return Character vector with selected column names
#'
#' @keywords internal
#' @noRd
resolve_multi_cols <- function(expr, data, arg_name, error_call = rlang::caller_env()) {
  loc <- tidyselect::eval_select(
    expr,
    data = data,
    allow_rename = FALSE,
    allow_empty = FALSE,
    error_call = error_call
  )
  names(loc)
}

#' Resolve the count variable in a counts table
#'
#' Internal helper. Returns the name of the numeric column holding angler
#' counts. When `count_col` is supplied it is validated and returned unchanged;
#' otherwise the numeric columns that are not design metadata are collected and
#' the single remaining candidate is returned.
#'
#' Two or more candidates is an error, not a positional pick. Column order in a
#' counts table carries no meaning, so taking the first candidate silently
#' expands whatever happens to sit leftmost -- a row index, a daylight-hours
#' column -- into a number reported as "Total Effort" with no warning.
#'
#' @param counts Data frame of count data
#' @param excluded Character vector of design metadata column names
#' @param count_col Character name of the count column, or NULL to infer
#' @param error_call Calling environment for error reporting
#'
#' @return Character scalar column name
#'
#' @keywords internal
#' @noRd
resolve_count_col <- function(
  counts,
  excluded,
  count_col = NULL,
  error_call = rlang::caller_env()
) {
  # Numeric columns that prep_counts_daily_effort() emits alongside the effort
  # column. They are part of that function's fixed output contract, never the
  # count, so they must not make the preferred prep -> add_counts() pipeline
  # look ambiguous. A user whose count column really is named one of these can
  # still say so with count_col, which skips this list entirely.
  excluded <- c(
    excluded,
    "correction_factor",
    "n_counts",
    "within_day_var",
    # The count before period-length scaling, kept by add_counts() (GH #732).
    observed_count_col(), # nolint: object_usage_linter
    # Written by derive_angler_count() to carry the party-size variance
    # component. The numeric ones sit beside the count, so without this they
    # would make an otherwise unambiguous table look ambiguous.
    expansion_carrier_cols() # nolint: object_usage_linter
  )

  numeric_cols <- names(counts)[vapply(counts, is.numeric, logical(1L))]

  if (!is.null(count_col)) {
    if (!count_col %in% names(counts)) {
      creel_abort(
        c(
          "Count column {.field {count_col}} not found in count data.",
          "i" = "Available columns: {.field {names(counts)}}"
        ),
        call = error_call
      )
    }
    if (!count_col %in% numeric_cols) {
      creel_abort(
        c(
          "Count column {.field {count_col}} must be numeric.",
          "x" = "{.field {count_col}} is {.cls {class(counts[[count_col]])[1]}}."
        ),
        call = error_call
      )
    }
    return(count_col)
  }

  candidates <- setdiff(numeric_cols, excluded)

  if (length(candidates) == 0L) {
    creel_abort(
      c(
        "No count variable found in count data.",
        "x" = "Count data must have at least one numeric column.",
        "i" = "Numeric columns found: {.field {numeric_cols}}",
        "i" = "Design metadata columns: {.field {excluded}}"
      ),
      call = error_call
    )
  }

  if (length(candidates) > 1L) {
    creel_abort(
      c(
        "Cannot tell which column holds the angler counts.",
        "x" = "{length(candidates)} numeric columns are candidates: {.field {candidates}}.",
        "i" = "Name the count column: {.code add_counts(design, counts, count_col = <col>)}.",
        "i" = "Column order is not used to choose -- picking one would risk expanding the wrong variable into effort."
      ),
      call = error_call
    )
  }

  candidates
}

#' Read a supplied within-day variance from the counts table
#'
#' The `prep_counts_*()` functions emit `within_day_var` (a per-PSU sum of
#' squares, already scaled into `daily_effort^2` units) and `n_counts` (k_d).
#' Both columns were previously written and never read, so the within-day
#' component was silently dropped and the reported SE omitted it (GH #109).
#'
#' Returns the same shape `aggregate_within_day()` produces -- key columns plus
#' `ss_d` and `k_d` -- so both seams feed one slot and one consumer.
#'
#' @param counts Data frame of count data
#' @param psu Character name of the PSU column
#' @param strata_cols Character vector of strata column names
#' @param count_time_col_name Resolved count-time column name, or NULL
#' @param call Calling environment for conditions
#'
#' @return A data frame with key columns + `ss_d` + `k_d`, or NULL
#'
#' @keywords internal
#' @noRd
read_supplied_within_day_var <- function(
  counts,
  key_cols,
  count_time_col_name,
  call = rlang::caller_env()
) {
  has_ss <- "within_day_var" %in% names(counts)
  has_k <- "n_counts" %in% names(counts)

  if (!has_ss) {
    return(NULL)
  }

  if (!has_k) {
    creel_abort(
      c(
        "A {.field within_day_var} column requires an {.field n_counts} column.",
        "x" = "The within-day variance component needs the per-PSU count as well \\
               as the sum of squares.",
        "i" = "Both are produced together by {.fn prep_counts_daily_effort} and \\
               {.fn prep_counts_boat_party}."
      ),
      call = call
    )
  }

  # Two sources for one component would double-count it.
  if (!is.null(count_time_col_name)) {
    creel_abort(
      c(
        "Within-day variance supplied twice.",
        "x" = "{.arg count_time_col} computes it from the raw counts, and the \\
               counts table already carries a {.field within_day_var} column.",
        "i" = "Drop {.arg count_time_col}, or drop the {.field within_day_var} \\
               and {.field n_counts} columns."
      ),
      call = call
    )
  }

  missing_keys <- setdiff(key_cols, names(counts))
  if (length(missing_keys) > 0) {
    creel_abort(
      c(
        "Cannot key the supplied within-day variance.",
        "x" = "Column{?s} {.val {missing_keys}} {?is/are} not in the counts table."
      ),
      call = call
    )
  }

  # An unknown component cannot be accepted here, because the consumer cannot
  # tell it apart from an absent one. `compute_within_day_var_contribution()`
  # left-joins this table onto the counts and reads a missing `ss_d` as "this
  # PSU had a single count, so its within-day term is zero" -- true for a PSU
  # that is absent from the table, and false for one that is present with an
  # unknown sum of squares. Three PSUs supplied as NA took se_within from 26.46
  # to 23.45 and the reported SE from 29.56 to 26.90, with no warning: a
  # variance of zero and a variance that never propagated are not the same
  # claim, and the second is the one the rules forbid (GH #317).
  bad_ss <- which(is.na(counts[["within_day_var"]]))
  bad_k <- which(is.na(counts[["n_counts"]]))
  if (length(bad_ss) > 0L || length(bad_k) > 0L) {
    creel_abort(
      c(
        "Supplied within-day variance has missing values.",
        # Only the columns that actually carry an NA are named. Reporting both
        # every time produced "n_counts in 0", which reads as a second problem.
        "x" = "{.val {NA}} in {.field {c('within_day_var', 'n_counts')[
                 c(length(bad_ss) > 0L, length(bad_k) > 0L)]}}
               ({cli::qty(length(bad_ss) + length(bad_k))}{length(bad_ss) +
                 length(bad_k)} value{?s}).",
        "i" = "An unknown sum of squares is not a zero one, and this table
               cannot carry the difference.",
        "i" = "Fill the missing values, or drop those rows so the units are
               absent rather than unknown."
      ),
      class = "creel_error_na_within_day_var",
      call = call
    )
  }

  out <- counts[key_cols]
  out$ss_d <- counts[["within_day_var"]]
  out$k_d <- counts[["n_counts"]]
  out
}

#' The columns that identify one sampling unit in a counts table
#'
#' Internal helper. Four places in `add_counts()` need to know what "the same
#' unit" means -- duplicate detection, within-day aggregation, the supplied
#' within-day-variance key, and the party-size constancy check -- and they had
#' drifted into three different answers, none of which included the section
#' (GH #155). Owning it here is the point: a key written one way and read
#' another is how a day sampled in two sections came to be treated as one unit.
#'
#' The unit is the PSU (the day, unless `psu` was overridden) crossed with
#' every column that distinguishes places or periods within it: the strata, the
#' section, and the site. **Period is a stratum** in this package -- the
#' documented pattern is `strata = c(day_type, day_period)` -- so it enters
#' through `strata_cols` rather than a slot of its own.
#'
#' Deliberately *not* included: the count time. Repeated counts within one unit
#' are the ordinary field pattern, and they are what `count_time_col` averages
#' into that unit while keeping their spread as the within-day variance. Adding
#' the time to the key would make every count its own unit and erase that
#' component entirely.
#'
#' Restricted to columns actually present in `counts`, so a design that
#' registers a section but supplies counts without one keys exactly as it did
#' before.
#'
#' @param design A `creel_design`
#' @param psu Character name of the resolved PSU column
#' @param counts Data frame of count data
#' @param unit_cols Optional character vector naming the sampling unit
#'   explicitly. When supplied it is used verbatim, because only the surveyor
#'   knows which columns distinguish one unit from another -- inference can only
#'   see dimensions the *design* declares, and a counts table may carry others
#'   (GH #162).
#'
#' @return Character vector of column names, PSU first
#'
#' @keywords internal
#' @noRd
psu_key_cols <- function(design, psu, counts, unit_cols = NULL) {
  if (!is.null(unit_cols)) {
    return(unit_cols)
  }
  candidates <- unique(c(
    psu,
    design$strata_cols,
    design$section_col,
    design$site_col
  ))
  intersect(candidates, names(counts))
}

#' The columns `design$within_day_var` is keyed by
#'
#' Read off the table itself rather than rebuilt from the design, so a consumer
#' cannot key a join more narrowly than `add_counts()` keyed the table (GH #227).
#' The table is keyed with `psu_key_cols()`, which includes the section, the site,
#' or whatever `unit_cols` named; every reconstruction of that key elsewhere is a
#' chance to drop one of them, and dropping one is silent -- the join still runs,
#' and returns more rows than it was given rather than fewer.
#'
#' @param wdv A within-day variance table: key columns plus `ss_d` and `k_d`.
#'
#' @return Character vector of key column names.
#'
#' @keywords internal
#' @noRd
within_day_key_cols <- function(wdv) {
  setdiff(names(wdv), c("ss_d", "k_d"))
}


#' Check that one PSU carries one party-size estimate
#'
#' Internal helper. Aggregation collapses each PSU to a single row and takes the
#' first value for every column it does not average, so a standard error or
#' group that varied within a day would be silently resolved to whichever row
#' sorted first. That is a malformed input rather than something to paper over:
#' a day cannot have been expanded by two different estimates at once.
#'
#' @param counts Data frame of count data, before aggregation
#' @param key_cols Character vector of PSU + strata columns
#' @param call Calling environment for conditions
#'
#' @return `NULL`, invisibly. Called for its side effect.
#'
#' @keywords internal
#' @noRd
check_expansion_constant_per_psu <- function(counts, key_cols, call = rlang::caller_env()) { # nolint: object_length_linter, line_length_linter
  key <- do.call(paste, c(counts[key_cols], sep = ""))
  for (col in c("expansion_se", "expansion_group")) {
    n_distinct <- tapply(counts[[col]], key, function(x) length(unique(x)))
    if (any(n_distinct > 1L, na.rm = TRUE)) {
      bad <- names(n_distinct)[!is.na(n_distinct) & n_distinct > 1L] # nolint: object_usage_linter
      creel_abort(
        c(
          "{.field {col}} varies within a single PSU.",
          "x" = "{length(bad)} PSU{?s} carr{?ies/y} more than one value.",
          "i" = "One day is expanded by one party-size estimate, so its standard \\
                 error and group must be constant across that day's counts.",
          "i" = "This usually means the counts table was built from two different \\
                 {.fn derive_angler_count} calls."
        ),
        call = call
      )
    }
  }
  invisible(NULL)
}

# Column or number, decided from the expression (GH #463, #466), for both
# p_period resolvers: creel_design() reads it against the sampling frame,
# add_counts() against the counts. Never by trying tidyselect first: tidyselect
# reads a whole number as a column POSITION, so `p_period = 1` selected the
# first column. Accepts a column by name or string, a tidyselect helper
# (all_of(), any_of(), ...), a variable holding a column name, or one number.
# Returns list(col, value), exactly one of them non-NULL. `table` is NULL when
# there is no table, and then only a number is possible.
resolve_p_period_source <- function(p_period_quo, table, table_arg, error_class, call) {
  # tidyselect's own errors carry no class; the caller's is added, with
  # tidyselect's message kept as the cause.
  select_col <- function() {
    tryCatch(
      resolve_single_col(p_period_quo, table, "p_period", call),
      error = function(e) {
        creel_abort(
          "{.arg p_period} must be a column of {.arg {table_arg}} or a single number in (0, 1].",
          class = error_class, call = call, parent = e
        )
      }
    )
  }
  expr <- rlang::quo_get_expr(p_period_quo)
  names_a_column <- !is.null(table) && (is.symbol(expr) || is.character(expr)) &&
    length(expr) == 1L && as.character(expr) %in% names(table)
  # A tidyselect helper is known by the namespace of its function, not its
  # name; evaluating one outside a selection is deprecated, so it goes straight
  # to tidyselect.
  is_selector <- !is.null(table) && rlang::is_call(expr) && identical(tryCatch(
    environmentName(environment(rlang::eval_tidy(expr[[1]], env = rlang::quo_get_env(p_period_quo)))),
    error = function(e) ""
  ), "tidyselect")
  if (names_a_column || is_selector) {
    return(list(col = select_col(), value = NULL))
  }
  evaluated <- tryCatch(rlang::eval_tidy(p_period_quo), error = function(e) e)
  if (is.numeric(evaluated)) {
    # Any number, of any length, is a probability and never a position.
    if (length(evaluated) != 1L) {
      creel_abort(
        c("{.arg p_period} must be a column of {.arg {table_arg}} or a single number in (0, 1].",
          "x" = "Got a numeric vector of length {length(evaluated)}."),
        class = error_class, call = call
      )
    }
    return(list(col = NULL, value = evaluated))
  }
  if (is.character(evaluated) && length(evaluated) == 1L) {
    # A variable holding a column name.
    if (is.null(table) || !evaluated %in% names(table)) {
      creel_abort(
        c("{.arg p_period} must be a column of {.arg {table_arg}} or a single number in (0, 1].",
          "x" = "{.val {evaluated}} is not a column of {.arg {table_arg}}."),
        class = error_class, call = call
      )
    }
    return(list(col = evaluated, value = NULL))
  }
  if (!is.null(table)) {
    # Anything else -- an expression that failed to evaluate, or a value that
    # is neither a number nor a name: tidyselect resolves it or says why.
    # Never reached by a number, so a number is never a column position.
    return(list(col = select_col(), value = NULL))
  }
  creel_abort(
    c(if (is.null(table)) {
      "{.arg p_period} must be a single number in (0, 1] when there is no {.arg {table_arg}}."
    } else {
      "{.arg p_period} must be a column of {.arg {table_arg}} or a single number in (0, 1]."
    },
      "x" = if (inherits(evaluated, "error")) conditionMessage(evaluated) else
        "Got {.cls {class(evaluated)[1]}} of length {length(evaluated)}."),
    class = error_class, call = call
  )
}

# p_period of a bus-route or ice design: a column of the sampling frame, or one
# number (#463). `frame` is NULL when there is no sampling frame.
resolve_frame_p_period <- function(p_period_quo, frame, call) {
  src <- resolve_p_period_source(p_period_quo, frame, "sampling_frame",
                                 "creel_error_invalid_input", call)
  col <- src$col
  value <- src$value
  vals <- if (is.null(col)) value else frame[[col]]
  if (!is.numeric(vals) || any(is.na(vals) | vals <= 0 | vals > 1)) {
    creel_abort(
      c(
        "{.arg p_period} must be in (0, 1].",
        "x" = if (is.null(col)) "Got {.val {value}}." else "Column {.field {col}} has values outside (0, 1].",
        "i" = "It is the probability that the sampled period was selected."
      ),
      class = "creel_error_invalid_input",
      call = call
    )
  }
  list(col = col, value = value)
}

#' Resolve the period selection probability for add_counts()
#'
#' Internal (GH #368). `p_period` is the probability that the counted period
#' (shift) was the one worked on that sampled day: either a single number or a
#' column of `counts`, in (0, 1]. It needs a period length to divide, and is
#' refused where the design already carries the period term itself.
#'
#' @return `NULL` when `p_period` is absent, otherwise a numeric vector with one
#'   value per count row and a `"source"` attribute (the number, or the column
#'   name) for the design to record.
#'
#' @keywords internal
#' @noRd
resolve_count_p_period <- function(p_period_quo, counts, design, period_length_col_name,
                                   period_vals = NULL, counts_are_effort = FALSE,
                                   call = rlang::caller_env()) {
  # A schedule drawn with shifts (generate_schedule(), read_schedule()) carries
  # each sampled day's probability and shift window in the calendar (GH #385).
  # Prepared daily effort (prep_counts_daily_effort()) has its count-side
  # corrections resolved already, and has no period length to divide.
  sched <- if (counts_are_effort) NULL else schedule_shift_lookup(design, counts, call = call)
  if (rlang::quo_is_null(p_period_quo)) {
    if (is.null(sched)) {
      return(NULL)
    }
    return(apply_schedule_p_period(sched, NULL, counts, design, period_length_col_name,
                                   period_vals, call))
  }
  if (identical(design$design_type, "bus_route")) {
    creel_abort(
      c(
        "{.arg p_period} cannot be given to {.fn add_counts} on a bus-route design.",
        "i" = "A bus-route design declares {.arg p_period} in {.fn creel_design}."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }
  if (identical(design$design_type, "aerial")) {
    creel_abort(
      c(
        "{.arg p_period} cannot be used with an aerial design.",
        "i" = "An aerial design expands by {.field h_open}, not a period length."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }
  if (is.null(period_length_col_name)) {
    creel_abort(
      c(
        "{.arg p_period} needs {.arg period_length_col}.",
        "x" = "Daily effort is the mean count x the period length / {.arg p_period}; \\
               without the length there is nothing to divide.",
        "i" = "Supply the length in hours of the period each count was randomised within."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }

  # Column or number is decided from the expression, not by trying tidyselect
  # first: tidyselect reads a bare whole number as a column POSITION, so
  # `p_period = 1` selected the first column (the date) instead of meaning
  # "the period was certain to be worked".
  # One rule with creel_design(): see resolve_p_period_source() (GH #466).
  src <- resolve_p_period_source(p_period_quo, counts, "counts",
                                 "creel_error_p_period_invalid", call)
  col <- src$col
  if (!is.null(col)) {
    vals <- counts[[col]]
    source <- col
  } else {
    source <- src$value
    vals <- rep(src$value, nrow(counts))
  }

  bad <- !is.numeric(vals) | is.na(vals) | !is.finite(vals) | vals <= 0 | vals > 1
  if (any(bad)) {
    creel_abort(
      c(
        "{.arg p_period} must be in (0, 1] for every count.",
        "x" = "{sum(bad)} count{?s} {?has/have} a missing or out-of-range probability.",
        "i" = "A period with no known selection probability cannot be expanded to the day."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }
  if (!is.null(sched)) {
    return(apply_schedule_p_period(sched, structure(vals, source = source), counts, design,
                                   period_length_col_name, period_vals, call))
  }
  p_period_checks(vals, col, counts, design, period_length_col_name, call)
  structure(as.numeric(vals), source = source)
}

#' Checks shared by every source of p_period
#'
#' Internal (GH #368). Run on the per-count probabilities whether they came from
#' the argument or the schedule.
#'
#' @keywords internal
#' @noRd
p_period_checks <- function(vals, col, counts, design, period_length_col_name, call) {
  # With p_period supplied, the period length is the real clock length of one
  # shift, which cannot exceed a day. A longer value is almost always a length
  # already divided by p (the workaround from before p_period existed), which
  # would now be divided again and double every effort and total. Without
  # p_period a length over 24 h is legitimate (T_d / p under the workaround), so
  # this applies only here. It catches a doubled length whenever it passes 24 h;
  # a doubled length under 24 (a 7 h shift entered as 14) needs the declared
  # shift window to be caught (#426).
  long <- counts[[period_length_col_name]] > 24
  if (any(long, na.rm = TRUE)) {
    creel_abort(
      c(
        "{.field {period_length_col_name}} is longer than 24 hours on {sum(long, na.rm = TRUE)} \\
         count{?s}, with {.arg p_period} supplied.",
        "x" = "With {.arg p_period}, the period length must be the real length of one shift, \\
               which cannot exceed a day. Largest value: {max(counts[[period_length_col_name]])} h.",
        "i" = "A length already divided by the probability (shift hours / p) would be divided \\
               again, applying the probability twice. Supply the real shift hours."
      ),
      class = "creel_error_p_period_applied_twice",
      call = call
    )
  }

  # One draw per sampled day (per section, where the day is split into them):
  # every count on that day shares the period it was drawn from, so they share
  # its probability.
  day_cols <- intersect(c(design$date_col, design$section_col), names(counts))
  if (!is.null(col) && length(day_cols) > 0L) {
    n_p <- tapply(vals, interaction(counts[day_cols], drop = TRUE, sep = "\u001f"),
                  function(v) length(unique(v)))
    if (any(n_p > 1L)) {
      creel_abort(
        c(
          "{.arg p_period} varies within {sum(n_p > 1L)} sampled day{?s}.",
          "x" = "The counts on one day come from one drawn period, so they share its probability.",
          "i" = "Check {.field {col}}, or split days that carry counts from more than one period."
        ),
        class = "creel_error_p_period_invalid",
        call = call
      )
    }
  }

  # Averaged over sampled days, T_d / p estimates the total length of all the
  # shifts -- the counted fishing day -- which cannot exceed 24 h. A single day
  # can legitimately pass 24 (an unequal or rarely drawn shift: 20 h at p = 0.5
  # stands for 40 h that day), so this is checked on the average, not per row,
  # and warns rather than refuses: unequal shifts and an unlucky run of draws
  # can push a valid design's average over 24 by chance. Its job is the common
  # doubling a 24 h row check cannot see: two 7 h shifts entered as 14 average
  # 28 h instead of 14 (GH #368).
  unit_cols <- intersect(c(design$date_col, design$section_col), names(counts))
  if (length(unit_cols) > 0L) {
    unit_key <- interaction(counts[unit_cols], drop = TRUE, sep = "\u001f")
    per_day <- tapply(counts[[period_length_col_name]] / vals, unit_key, mean)
    by_part <- if (!is.null(design$section_col) && design$section_col %in% names(counts)) {
      # Character, not the column as supplied: a factor keeps the levels of
      # sections with no counts, and tapply() returns NA for them, which would
      # warn on correct data and hide a real overrun behind max(NA).
      part_of_day <- as.character(counts[[design$section_col]])[match(names(per_day), as.character(unit_key))]
      tapply(per_day, part_of_day, mean)
    } else {
      c(all = mean(per_day))
    }
    over <- by_part[by_part > 24]
    if (length(over) > 0L) {
      where <- if (identical(names(over), "all")) { # nolint: object_usage_linter
        ""
      } else {
        paste0(" (", paste0(names(over), collapse = ", "), ")")
      }
      creel_warn(
        c(
          "The counted shifts cover {round(max(over), 1)} hours a day on average{where}, more than a day.",
          "x" = "Averaged over sampled days, {.field {period_length_col_name}} / {.arg p_period} \\
                 estimates the total length of the shifts, which cannot exceed 24 hours.",
          "i" = "Check that {.field {period_length_col_name}} holds the real shift hours, not hours \\
                 already divided by the probability, which would apply it twice.",
          "i" = "Unequal shifts drawn unevenly can pass 24 by chance; if so, this can be ignored."
        ),
        class = c("creel_warning_p_period_coverage", "creel_warning")
      )
    }
  }
  invisible(NULL)
}

#' Each counted day's shift probability and window, from the calendar
#'
#' Internal (GH #385). A schedule drawn with shifts carries `p_period` on every
#' worked row and, when shift times were given, `shift_start` / `shift_end`.
#' Returns `NULL` when the calendar declares no shift sampling (no `p_period`
#' column, or every probability 1 with no shift times), otherwise one entry per
#' sampled date: its probability and the total hours of its worked shifts.
#'
#' @keywords internal
#' @noRd
schedule_shift_lookup <- function(design, counts, call = rlang::caller_env()) {
  # These designs carry the period term in creel_design() or expand by h_open.
  if (design$design_type %in% c("bus_route", "ice", "aerial")) {
    return(NULL)
  }
  cal <- design$calendar
  date_col <- design$date_col
  if (!"p_period" %in% names(cal) || !date_col %in% names(counts)) {
    return(NULL)
  }
  has_window <- all(c("shift_start", "shift_end") %in% names(cal))
  if (!has_window && !any(cal$p_period < 1, na.rm = TRUE)) {
    return(NULL)
  }

  worked <- !is.na(cal$p_period)
  if ("period_id" %in% names(cal)) worked <- worked & !is.na(cal$period_id)
  cal <- cal[worked, , drop = FALSE]

  p_cal <- cal$p_period
  bad_p <- !is.numeric(p_cal) | !is.finite(p_cal) | p_cal <= 0 | p_cal > 1
  if (any(bad_p)) {
    creel_abort(
      c(
        "The schedule's {.field p_period} must be in (0, 1] on every worked shift.",
        "x" = "{sum(bad_p)} worked row{?s} {?has/have} an out-of-range probability."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }

  # One entry per sampled day -- per section too, when the calendar gives each
  # section its own row -- and one row per worked shift: a schedule with count
  # times attached repeats each shift once per count window, and summing those
  # rows would multiply the window by the number of counts.
  key_cols <- date_col
  if (!is.null(design$section_col) && design$section_col %in% names(cal) &&
        design$section_col %in% names(counts)) {
    key_cols <- c(key_cols, design$section_col)
  }
  shift_cols <- intersect(c("period_id", "p_period", "shift_start", "shift_end"), names(cal))
  # A night's shift length is its real elapsed time (GH #407), which the
  # schedule may carry as shift_hours.
  if (!is.null(design$night)) shift_cols <- intersect(c(shift_cols, "shift_hours"), names(cal))
  cal <- unique(cal[c(key_cols, shift_cols)])
  day <- unit_label(cal[key_cols])

  n_p <- tapply(cal$p_period, day, function(v) length(unique(v)))
  if (any(n_p > 1L)) {
    bad <- names(n_p)[n_p > 1L] # nolint: object_usage_linter
    creel_abort(
      c(
        "The schedule gives more than one {.field p_period} on {length(bad)} day{?s}: {.val {bad}}.",
        "x" = "The counts on one day are expanded by one probability, the chance that \\
               the day's worked shifts were the ones drawn.",
        "i" = "Check the schedule's {.field p_period} column for those days."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }
  p <- tapply(cal$p_period, day, `[`, 1L)

  window <- NULL
  if (has_window && !is.null(design$night)) {
    # Night design: shifts may cross midnight, and a night across a
    # daylight-saving change is an hour longer or shorter than its clock times.
    window <- tapply(night_shift_hours(cal, date_col, design$night, call = call), day, sum) # nolint: object_usage_linter
  } else if (has_window) {
    start <- vapply(as.character(cal$shift_start), function(t) {
      if (is.na(t)) NA_real_ else parse_hhmm_to_min(t) # nolint: object_usage_linter
    }, numeric(1), USE.NAMES = FALSE)
    end <- vapply(as.character(cal$shift_end), function(t) {
      if (is.na(t)) NA_real_ else parse_hhmm_to_min(t) # nolint: object_usage_linter
    }, numeric(1), USE.NAMES = FALSE)
    # A shift ending at or before it starts crosses midnight. On a day design
    # its length and the date of its counts are undefined: refused rather than
    # guessed. Night designs take the branch above (#407).
    crosses <- !is.na(start) & !is.na(end) & end <= start
    if (any(crosses)) {
      bad <- unique(day[crosses]) # nolint: object_usage_linter
      creel_abort(
        c(
          "The schedule has a shift that crosses midnight on {length(bad)} day{?s}: {.val {bad}}.",
          "x" = "Shifts that end at or before they start cross midnight, and this design's \\
                 survey day is the calendar day.",
          "i" = "For a night creel, declare the survey day with {.code creel_design(day_start = )}."
        ),
        class = "creel_error_period_length_window",
        call = call
      )
    }
    # A day's window is the total length of its worked shifts: with two of
    # three 5 h shifts worked at p = 2/3, daily effort is the mean count x 10 h
    # / (2/3), so the period length to compare with is 10.
    window <- tapply((end - start) / 60, day, sum)
  }
  list(key_cols = key_cols, days = names(p), p = as.numeric(p),
       window = if (is.null(window)) NULL else as.numeric(window[names(p)]))
}

#' A readable key for a sampled day (and section)
#'
#' @keywords internal
#' @noRd
unit_label <- function(df) {
  do.call(paste, c(lapply(df, as.character), sep = " / "))
}

#' The calendar at the level an interview is matched to it
#'
#' A calendar may hold several rows per date: a schedule with more than one
#' shift a day, used as the calendar, repeats each day once per shift (#385).
#' Joined row for row, every interview matched every shift of its day and was
#' stored once per row, so n doubled and the SE shrank by about sqrt(2) with
#' nothing reported (GH #447). An interview that names no shift belongs to the
#' day, so it is matched to one row per joining key: the columns that describe
#' the day are kept, and the columns that differ within it (the shift's own) are
#' left out, since they have no single value to give the interview.
#'
#' A design stratum that differs within the key cannot be left out the same
#' way: the interview would lose its stratum. That is refused.
#'
#' @keywords internal
#' @noRd
interview_day_calendar <- function(design, key_cols, call = rlang::caller_env()) {
  cal <- design$calendar
  key <- group_key(cal, key_cols) # nolint: object_usage_linter
  if (!anyDuplicated(key)) {
    return(cal)
  }
  rows <- split(seq_len(nrow(cal)), key)
  constant <- vapply(setdiff(names(cal), key_cols), function(nm) {
    all(vapply(rows, function(idx) length(unique(cal[[nm]][idx])) == 1L, logical(1)))
  }, logical(1))
  varying <- names(constant)[!constant]
  bad_strata <- intersect(design$strata_cols, varying)
  if (length(bad_strata) > 0L) {
    creel_abort(
      c(
        "The calendar gives more than one value of {.field {bad_strata}} for the same \\
         {.field {key_cols}}, and the interviews do not say which.",
        "x" = "An interview would belong to every stratum on its date.",
        "i" = "Add {.field {bad_strata}} to the interviews, so that each interview \\
               names its stratum."
      ),
      class = "creel_error_interview_calendar_ambiguous",
      call = call
    )
  }
  cal <- cal[c(key_cols, names(constant)[constant])]
  cal[!duplicated(key), , drop = FALSE]
}

#' Refuse records whose date or stratum the calendar does not have
#'
#' The calendar is the population of days: N_h is counted from it. A count or
#' interview row carries its own date and strata, and these were used as given,
#' never looked up. A count dated outside the calendar became a sampled day the
#' population does not contain -- 12 such weekday counts gave n_h = 20 against
#' N_h = 10 and moved the effort estimate from 151 to 511 -- and a record whose
#' stratum disagrees with the calendar's for its date was estimated in the
#' stratum it named (a Monday labelled "weekend": SE 6.30 -> 13.53). Neither
#' warned (GH #449).
#'
#' Only the strata the records carry are compared; a record with a missing date
#' or stratum is left to the tier-1 checks, which report missing values.
#'
#' @param records Count or interview data.
#' @param date_col The records' date column.
#' @param what `"count"` or `"interview"`, for the messages.
#' @keywords internal
#' @noRd
check_records_against_calendar <- function(records, design, date_col, what,
                                           call = rlang::caller_env()) {
  cal <- design$calendar
  strata <- intersect(design$strata_cols, names(records))
  if (!date_col %in% names(records) || nrow(records) == 0L) {
    return(invisible(NULL))
  }
  rec_date <- as.character(records[[date_col]])
  known <- !is.na(rec_date)
  for (s in strata) known <- known & !is.na(records[[s]])
  cal_date <- as.character(cal[[design$date_col]])

  outside <- known & !rec_date %in% cal_date
  if (any(outside)) {
    bad <- unique(rec_date[outside]) # nolint: object_usage_linter
    creel_abort(
      c(
        "{sum(outside)} {what} {cli::qty(sum(outside))}row{?s} {?is/are} dated outside the \\
         design calendar: \\
         {.val {utils::head(bad, 5)}}{if (length(bad) > 5) ', ...' else ''}.",
        "x" = "The calendar is the population of survey days. A day it does not \\
               contain cannot be weighted against it.",
        "i" = "Add the {cli::qty(length(bad))}day{?s} to the calendar, or correct the \\
               {what} {cli::qty(length(bad))}date{?s}."
      ),
      class = "creel_error_record_outside_calendar",
      call = call
    )
  }
  # A record on a day the register says was not worked contradicts it: either
  # the day was worked and the register understates n_h, or the record is
  # misdated (GH #591).
  sampled_col <- design$sampled_col
  if (!is.null(sampled_col)) {
    worked <- cal_date[cal[[sampled_col]]]
    unworked <- known & !rec_date %in% worked
    if (any(unworked)) {
      bad <- unique(rec_date[unworked]) # nolint: object_usage_linter
      creel_abort(
        c(
          "{sum(unworked)} {what} {cli::qty(sum(unworked))}row{?s} {?is/are} dated on a day \\
           the calendar's {.field {sampled_col}} column marks as not sampled: \\
           {.val {utils::head(bad, 5)}}{if (length(bad) > 5) ', ...' else ''}.",
          "x" = "Expansion divides by the number of sampled days, so a worked day \\
                 missing from the register inflates every expanded total.",
          "i" = "Mark the {cli::qty(length(bad))}day{?s} as sampled, or correct the \\
                 {what} {cli::qty(length(bad))}date{?s}."
        ),
        class = c("creel_error_sampled_register", "creel_error_record_unworked_day"),
        call = call
      )
    }
  }

  if (length(strata) == 0L) {
    return(invisible(NULL))
  }
  rec_key <- group_key( # nolint: object_usage_linter
    data.frame(.date = rec_date, records[strata], check.names = FALSE),
    c(".date", strata)
  )
  cal_key <- group_key( # nolint: object_usage_linter
    data.frame(.date = cal_date, cal[strata], check.names = FALSE),
    c(".date", strata)
  )
  mismatch <- known & !rec_key %in% cal_key
  if (any(mismatch)) {
    first <- !duplicated(rec_key) & mismatch
    shown <- utils::head(which(first), 5)
    lines <- vapply(shown, function(i) {
      on_cal <- cal[cal_date == rec_date[i], strata, drop = FALSE]
      sprintf(
        "%s: %s row says %s, calendar says %s",
        rec_date[i], what,
        unit_label(records[i, strata, drop = FALSE]),
        paste(unique(unit_label(on_cal)), collapse = " or ")
      )
    }, character(1))
    # Labels are data: braces in them would be read as cli markup.
    lines <- gsub("}", "}}", gsub("{", "{{", lines, fixed = TRUE), fixed = TRUE)
    creel_abort(
      c(
        "{sum(mismatch)} {what} {cli::qty(sum(mismatch))}row{?s} {?has/have} a stratum \\
         the calendar does not give {?its/their} date.",
        stats::setNames(lines, rep("x", length(lines))),
        "i" = "A record is estimated in the stratum it names, so a wrong label moves it \\
               to another stratum's estimate. Correct the {what} rows or the calendar."
      ),
      class = "creel_error_record_strata_mismatch",
      call = call
    )
  }
  invisible(NULL)
}

#' Apply the schedule's shift probability to the counts
#'
#' Internal (GH #385). Every counted day must have a probability in the
#' schedule; an explicit `p_period` must agree with it; and the period length
#' must equal the day's worked window, so the probability is applied once.
#'
#' @keywords internal
#' @noRd
apply_schedule_p_period <- function(sched, user_vals, counts, design, period_length_col_name,
                                    period_vals, call) {
  count_day <- unit_label(counts[sched$key_cols])
  idx <- match(count_day, sched$days)
  vals <- sched$p[idx]

  if (anyNA(vals)) {
    bad <- unique(count_day[is.na(vals)]) # nolint: object_usage_linter
    creel_abort(
      c(
        "Counts on {length(bad)} day{?s} the schedule did not sample: {.val {bad}}.",
        "x" = "The schedule declares shift sampling, but gives no shift or {.field p_period} \\
               for a day with counts, so they cannot be expanded to the day.",
        "i" = "Add the day's worked shift and its {.field p_period} to the schedule."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }

  if (!is.null(user_vals)) {
    differ <- abs(as.numeric(user_vals) - vals) > 1e-8
    if (any(differ)) {
      bad <- unique(count_day[differ]) # nolint: object_usage_linter
      creel_abort(
        c(
          "{.arg p_period} disagrees with the schedule on {length(bad)} day{?s}: {.val {bad}}.",
          "x" = "The schedule in the design calendar already gives each day's \\
                 {.field p_period}; two different probabilities for one draw mean one is wrong.",
          "i" = "Drop the {.arg p_period} argument to use the schedule, or correct the schedule."
        ),
        class = "creel_error_p_period_invalid",
        call = call
      )
    }
  }

  if (is.null(period_length_col_name)) {
    if (all(vals == 1)) {
      return(NULL)
    }
    creel_abort(
      c(
        "The schedule samples shifts, so {.fn add_counts} needs {.arg period_length_col}.",
        "x" = "Daily effort is the mean count x the period length / {.field p_period}; \\
               without the length there is nothing to divide.",
        "i" = "Supply the length in hours of the shift each day's counts were made in."
      ),
      class = "creel_error_p_period_invalid",
      call = call
    )
  }

  # The period length is the real length of the day's worked shifts. A length
  # already divided by p (the workaround from before p_period existed) would be
  # divided again here and double every effort and total (GH #368, #426).
  # Tolerance 0.01 h (36 s) allows lengths typed to two decimals.
  if (!is.null(sched$window)) {
    window <- sched$window[idx]
    off <- abs(period_vals - window) > 0.01
    if (any(off)) {
      twice <- off & vals < 1 & abs(period_vals - window / vals) <= 0.01
      bad <- unique(count_day[off]) # nolint: object_usage_linter
      if (any(twice)) {
        creel_abort(
          c(
            "{.field {period_length_col_name}} is the shift window / {.field p_period} \\
             on {length(bad)} day{?s}: {.val {bad}}.",
            "x" = "The probability is taken from the schedule, so a length already divided \\
                   by it would apply it twice and double effort.",
            "i" = "Supply the real hours of the day's worked shifts."
          ),
          class = "creel_error_p_period_applied_twice",
          call = call
        )
      }
      first <- which(off)[1] # nolint: object_usage_linter
      creel_abort(
        c(
          "{.field {period_length_col_name}} disagrees with the schedule's shift window \\
           on {length(bad)} day{?s}: {.val {bad}}.",
          "x" = "On {.val {count_day[first]}} the length is {period_vals[first]} h; \\
                 the worked shifts cover {round(window[first], 2)} h.",
          "i" = "The period length must be the real hours of the day's worked shifts."
        ),
        class = "creel_error_period_length_window",
        call = call
      )
    }
  }

  p_period_checks(vals, NULL, counts, design, period_length_col_name, call)
  source <- if (is.null(user_vals)) structure("p_period", from_schedule = TRUE) else attr(user_vals, "source")
  structure(vals, source = source)
}

#' Attach count data to a creel design
#'
#' @description
#' Attaches count-side effort data to a creel_design object and constructs the
#' internal survey design object eagerly. The preferred workflow is to
#' standardize raw count-process data into sampled-day effort rows with
#' [prep_counts_daily_effort()] (or another `prep_counts_*()` helper) before
#' calling `add_counts()`. This keeps survey-specific count reconstruction logic
#' out of the core estimator path.
#'
#' Compatibility paths for raw-ish count inputs remain supported: `add_counts()`
#' can still aggregate multiple within-day observations via `count_time_col` and
#' can still compute progressive-count daily effort from `circuit_time` and
#' `period_length_col`. Eager construction catches design errors at add_counts()
#' time when users have context about what data they are adding.
#'
#' `period_length_col` applies to instantaneous counts as well as progressive
#' ones. An instantaneous count is a snapshot of the anglers present at one
#' moment, so it becomes effort only once multiplied by the period it was
#' randomised within; supply that column and the estimate is in angler-hours.
#'
#' @param design A creel_design object (created with [creel_design()])
#' @param counts Data frame containing count-side effort data. Preferred input:
#'   sampled-day effort rows that already have a Date column matching the
#'   design's date_col, all strata columns from the design's strata_cols, at
#'   least one numeric effort column, and a PSU column (specified via `psu`,
#'   defaults to date_col). Use [prep_counts_daily_effort()] to build this form
#'   from raw source data.
#'
#'   Compatibility input paths remain available for raw-ish count workflows with
#'   multiple within-day observations or progressive counts.
#' @param count_col Tidy selector for the numeric column holding the angler
#'   counts. Defaults to NULL, in which case the column is inferred as the only
#'   numeric column that is not design metadata (date, strata, PSU, section,
#'   count-time, or period-length). If more than one numeric column qualifies,
#'   `add_counts()` aborts and lists the candidates rather than choosing by
#'   position — name the column here to resolve it. The resolved name is stored
#'   on the design and used by every downstream estimator.
#' @param psu Character string naming the PSU (Primary Sampling Unit) column
#'   in the count data. Defaults to NULL, which uses the design's date_col as
#'   the PSU (day-as-PSU is the most common creel design). A custom PSU column
#'   must still identify a day (a day id, for example): the expanded effort
#'   targets count population days on the calendar, so they refuse a PSU that
#'   puts several PSUs on one date. Units inside a day -- sites, effort types --
#'   belong in `unit_cols`, which sums them into the day before expanding. A
#'   site-day PSU drawn from a site-by-day frame is not supported for count
#'   designs (GH #442).
#' @param count_time_col Tidy selector for a column that identifies distinct
#'   sub-PSU count observations (e.g., `count_time_col = count_time` where
#'   count_time contains "am" / "pm"). When supplied, multiple rows per PSU are
#'   aggregated to a single PSU-level mean (C-bar_d) and within-day variance
#'   components (SS_d, K_d) are stored in `design$within_day_var`. When NULL
#'   (default), a single row per PSU is expected; duplicate PSU rows emit a
#'   CNT-06 warning.
#' @param count_type Character string specifying the count method. Must be
#'   `"instantaneous"` (default) or `"progressive"`. When `"progressive"`,
#'   `circuit_time` and `period_length_col` are required.
#' @param circuit_time Numeric. Circuit duration \eqn{\tau} in hours — the time
#'   required to complete one roving count circuit of the water body. Required
#'   when `count_type = "progressive"` (CNT-05). Used to compute
#'   \eqn{\kappa = T_d / \tau} and \eqn{\hat{E}_d = C \times \tau \times \kappa}.
#'   Ignored (with a warning) when
#'   `count_type = "instantaneous"`.
#' @param period_length_col Tidy selector for the column containing T_d — the
#'   length in hours of the period each count was randomised within. Required
#'   when `count_type = "progressive"` (CNT-05), optional but strongly
#'   recommended when `count_type = "instantaneous"`. Values must be positive
#'   and finite. The column is dropped from `design$counts` after Ê_d is
#'   computed (it must not be passed to `estimate_effort()` as a count
#'   variable). The count as observed is kept in `.count_observed`, so
#'   [combine_estimates()] can recognise one count series attached under two
#'   period lengths (GH #732).
#' @param unit_cols Optional character vector naming the columns that together
#'   identify one sampling unit. When omitted, the unit is inferred from the
#'   design: the PSU column plus any strata, section, and site columns.
#'
#'   Supply it when the counts table carries a dimension the design does not
#'   declare. The commonest case is `effort_type`, which
#'   [prep_counts_daily_effort()] emits: bank and boat counts on the same day
#'   are two units, not one day counted twice. Inference cannot see such a
#'   column, so it would treat those rows as repeats — warning about them
#'   without `count_time_col`, and averaging across them with it (GH #162).
#'
#'   You are not required to guess when this matters. If aggregation would
#'   collapse rows that differ in an undeclared column, `add_counts()` aborts
#'   and names the column rather than silently taking its first value.
#'
#'   For instantaneous counts, supplying this is what makes the estimate
#'   angler-hours. A count is a snapshot of how many anglers were present at one
#'   moment; effort is that count times the period it was randomised within,
#'   \eqn{\hat{E}_d = \bar{C}_d \times T_d} (Hoenig et al. 1993). Without it,
#'   `estimate_effort()`
#'   expands the counts to the season and returns them unmultiplied, and warns
#'   once per design that it has done so.
#'
#'   Not accepted on aerial designs, which carry their period length as
#'   `h_open` and scale the count by `h_open / v` when estimating. Supplying
#'   both would apply time twice, so this errors rather than choosing one.
#'
#'   T_d is a property of the survey protocol — the period set by regulation,
#'   access hours, or field practice. It is not astronomical daylight.
#'   [day_length()] is for simulation and planning; do not feed it here as a
#'   substitute for the period actually surveyed.
#'
#'   The multiplication happens per PSU, before aggregation. Converting after
#'   the fact computes \eqn{\bar{C} \times \bar{T}} where the target is the mean
#'   of \eqn{C \times T}; the two
#'   differ by Cov(C, T), which is positive in practice because anglers fish
#'   more on long days, so the collapsed form biases low.
#' @param allow_invalid Logical flag for validation behavior. If FALSE (default),
#'   validation failures abort with detailed error messages. If TRUE, validation
#'   failures generate warnings and attach counts anyway (use with caution).
#' @param p_period The probability that the counted period (shift) was the one
#'   worked on that sampled day: a single number, or a column of `counts`, in
#'   (0, 1]. For a design that draws one of two shifts per sampled day at
#'   random, `p_period = 0.5`. Daily effort is then the mean count x the period
#'   length / `p_period` (Horvitz-Thompson over the shift draw), and the same
#'   factor reaches the within-day variance and the party-size expansion term.
#'   Requires `period_length_col`, which must hold the real length of the
#'   shift, not a length already divided by the probability: that would apply
#'   the probability twice and double the effort. A length over 24 hours is
#'   refused for that reason, and a warning is given when the length /
#'   `p_period`, averaged over sampled days, passes 24 hours (the shifts would
#'   then cover more than a day). A column must be
#'   constant within each sampled day. Not used on aerial designs (which expand
#'   by `h_open`) or bus-route designs (which declare `p_period` in
#'   [creel_design()]). `NULL` (default) means every period of the day was
#'   eligible to be counted, as before -- unless the design calendar is a
#'   schedule that samples shifts (see below).
#'
#'   **Shift schedules.** When the design calendar comes from
#'   [generate_schedule()] or [read_schedule()] with shifts drawn (a
#'   `p_period` column below 1, or `shift_start` / `shift_end`), `add_counts()`
#'   reads each counted day's `p_period` from it, so the argument can be left
#'   out. If it is given it must agree with the schedule. Counts on a day the
#'   schedule gives no worked shift are refused. When the schedule has shift
#'   times, `period_length_col` must equal the total hours of the day's worked
#'   shifts (to 0.01 h); a length equal to that window / `p_period` is refused
#'   as applying the probability twice. Shifts that cross midnight are refused
#'   until #407. When `count_time_col` holds clock times (`"HH:MM"` or
#'   POSIXct), a count timed more than 15 minutes outside every worked shift
#'   of its day is refused (GH #426): it would be expanded by the probability
#'   of a shift it was not taken in. `allow_invalid = TRUE` attaches it with a
#'   warning (`creel_warning_count_outside_shift`). A `count_time_col` of
#'   labels rather than clock times is not checked.
#'
#' @param missing_count What to do with count rows whose count is `NA`.
#'   `"keep"` (default) keeps them: an unknown count is not a zero, so the
#'   effort estimate is `NA`, and a warning names the rows (camera designs
#'   report them at estimation instead). `"exclude"` drops them, says how many,
#'   and keeps them in `design$excluded_counts`; use it when the rows are
#'   placeholders for counts that were not made. Excluding treats those counts
#'   as missing at random within their day: the day keeps its other counts, and
#'   a day left with none is no longer a sampled day (GH #561).
#' @return A new creel_design object (list) with components:
#'   \item{calendar}{Original calendar data frame}
#'   \item{date_col}{Character name of date column}
#'   \item{strata_cols}{Character vector of strata column names}
#'   \item{site_col}{Character name of site column, or NULL}
#'   \item{design_type}{Character design type}
#'   \item{counts}{The count data frame (newly attached)}
#'   \item{psu_col}{Character name of PSU column}
#'   \item{survey}{Internal survey.design2 object (newly constructed)}
#'   \item{validation}{creel_validation object with Tier 1 results}
#'   \item{excluded_counts}{Count rows dropped by `missing_count = "exclude"`,
#'     or NULL}
#'
#' @section Immutability:
#' add_counts() follows functional programming patterns and returns a new
#' creel_design object. The original design object is not modified. This
#' prevents accidental data loss and makes the workflow explicit:
#' `design2 <- add_counts(design, counts)` not `add_counts(design, counts)`
#'
#' @section Validation:
#' add_counts() performs Tier 1 validation:
#' - Count data schema (Date column, numeric column) via validate_count_schema()
#' - Design column presence (date_col, strata_cols, PSU in count data)
#' - No NA values in design-critical columns (date, strata, PSU)
#' - Survey construction (catches lonely PSU errors, stratification issues)
#'
#' @section Party-size expansion carriers:
#' [derive_angler_count()] attaches `expansion_basis`, `expansion_se`,
#' `expansion_group`, and `expansion_of` to the counts table so the party-size
#' sampling error can reach the effort standard error. The four are written
#' together and must travel together: `add_counts()` aborts on a table carrying
#' only some of them, since that state can only come from partial deletion and
#' would otherwise drop the variance component while leaving an `expansion_se`
#' visible in the data.
#'
#' `add_counts()` also aborts when `count_col` is not the column named in
#' `expansion_of`. The basis is d(count)/d(party_size), so a count transformed
#' after `derive_angler_count()` no longer matches the basis carried beside it,
#' and the variance component would come out understated by exactly the scale
#' factor while still reading as propagated. Supply the untransformed count and
#' `period_length_col`, which scales the count and the basis together.
#'
#' Dropping all four — which an ordinary `select()` will do — is
#' indistinguishable here from counts that never had them, and is silent.
#'
#' @section PSU Specification:
#' Per user decision (clarified 2026-02-08), PSU is specified only in add_counts(),
#' not in creel_design() constructor. PSU is only meaningful when count data is
#' present, making add_counts() the correct abstraction boundary. This design
#' allows the same creel_design calendar to be used with different PSU structures.
#'
#' @examples
#' # Preferred workflow: standardize sampled-day effort before attachment
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design <- creel_design(calendar, date = date, strata = day_type)
#'
#' raw_counts <- data.frame(
#'   sample_date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend"),
#'   effort_kind = c("bank", "bank", "bank", "bank"),
#'   effort_value = c(15, 23, 45, 52)
#' )
#'
#' counts_ready <- prep_counts_daily_effort(
#'   raw_counts,
#'   date = sample_date,
#'   strata = day_type,
#'   effort_type = effort_kind,
#'   daily_effort = effort_value
#' )
#'
#' design_with_counts <- add_counts(design, counts_ready)
#' print(design_with_counts)
#'
#' # Compatibility path: raw count rows with a custom PSU column (a day id)
#' counts_with_day_psu <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend"),
#'   day_id = paste0("day_", 1:4),
#'   count = c(15, 23, 45, 52)
#' )
#'
#' design2 <- add_counts(design, counts_with_day_psu, psu = "day_id")
#'
#' # Compatibility path: multiple counts per day (within-day variance via count_time_col)
#' # Two circuits per day: "am" and "pm"
#' calendar2 <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design3 <- creel_design(calendar2, date = date, strata = day_type)
#'
#' multi_counts <- data.frame(
#'   date = as.Date(rep(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04"), each = 2)),
#'   day_type = rep(c("weekday", "weekday", "weekend", "weekend"), each = 2),
#'   count_time = rep(c("am", "pm"), 4),
#'   n_anglers = c(12, 18, 20, 26, 40, 50, 48, 56)
#' )
#' design_multi <- add_counts(design3, multi_counts,
#'   count_time_col = count_time # nolint: object_usage_linter
#' )
#'
#' # Compatibility path: progressive count type (Ê_d = C x circuit_time x kappa)
#' calendar3 <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design4 <- creel_design(calendar3, date = date, strata = day_type)
#'
#' prog_counts <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend"),
#'   n_anglers = c(15L, 23L, 45L, 52L),
#'   shift_hours = rep(8, 4)
#' )
#' design_prog <- add_counts(
#'   design4, prog_counts,
#'   count_type = "progressive",
#'   circuit_time = 2,
#'   period_length_col = shift_hours # nolint: object_usage_linter
#' )
#'
#' @family "Survey Design"
#' @export
add_counts <- function(
  design,
  counts,
  count_col = NULL,
  psu = NULL,
  count_time_col = NULL,
  count_type = "instantaneous",
  circuit_time = NULL,
  period_length_col = NULL,
  unit_cols = NULL,
  allow_invalid = FALSE,
  p_period = NULL,
  missing_count = c("keep", "exclude")
) {
  counts <- ungroup_input(counts) # GH #441
  refuse_nonsyntactic_names(counts, "counts")
  step_supplied <- supplied_arg_names(match.call(), c("design", "counts")) # nolint: object_usage_linter
  step_counts <- counts
  # Validate design is creel_design
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Check counts not already attached
  if (!is.null(design$counts)) {
    creel_abort(c(
      "Counts already attached to design.",
      "x" = "The design object already has count data in the {.field $counts} slot.",
      "i" = "Create a new design with {.fn creel_design} to attach different counts.",
      "i" = "Use immutable workflow: {.code design2 <- add_counts(design, counts)}"
    ))
  }

  # Validate count data schema (Date column, numeric column)
  validate_count_schema(counts) # nolint: object_usage_linter

  # Read before any transformation: aggregate_within_day() rebuilds the table
  # with rbind(), which drops attributes.
  counts_from_prep_seam <- counts_are_effort(counts) # nolint: object_usage_linter

  # Guard: validate section values against registered sections (SEC-01)
  if (!is.null(design[["sections"]]) && !is.null(design[["section_col"]])) {
    check_sections_registered(
      counts, design[["sections"]], design[["section_col"]],
      what = "Count data",
      hint = "Check for typos or register the section with {.fn add_sections}."
    )
  }

  # Set PSU column (default to date_col for day-as-PSU)
  if (is.null(psu)) {
    psu <- design$date_col
  }

  # Night design (GH #407): each count moves to the night it belongs to before
  # anything keys on its date -- the shift lookup below, the calendar check,
  # the PSU and the within-day key all read the date column.
  count_calendar_dates <- NULL
  if (!is.null(design$night)) {
    if (!identical(psu, design$date_col)) {
      creel_abort(
        c(
          "On a night design the PSU must be the survey day ({.field {design$date_col}}).",
          "x" = "{.arg psu} is {.field {psu}}, which the mapping to nights does not move."
        ),
        class = "creel_error_night_design_unsupported"
      )
    }
    if (counts_from_prep_seam) {
      creel_abort(
        c(
          "Prepared daily effort cannot be added to a night design.",
          "x" = "Its days were formed before the counts were mapped to nights."
        ),
        class = "creel_error_night_design_unsupported"
      )
    }
    night_time_quo <- rlang::enquo(count_time_col)
    night_time_col <- if (rlang::quo_is_null(night_time_quo)) {
      NULL
    } else {
      names(tidyselect::eval_select(night_time_quo, data = counts, error_call = rlang::current_env()))
    }
    survey_dates <- night_survey_dates( # nolint: object_usage_linter
      counts[[design$date_col]],
      if (is.null(night_time_col)) NULL else counts[[night_time_col]],
      design$night, "count", "count_time_col",
      call = rlang::current_env()
    )
    # The calendar date varies within a night, so it cannot ride on the counts
    # through the within-day aggregation; it is kept beside them instead.
    count_calendar_dates <- data.frame(
      survey_date = survey_dates,
      count_time = counts[[night_time_col]],
      calendar_date = counts[[design$date_col]]
    )
    counts[[design$date_col]] <- survey_dates
  }

  # Validate count_type
  valid_count_types <- c("instantaneous", "progressive")
  if (!count_type %in% valid_count_types) {
    creel_abort(c(
      "{.arg count_type} must be {.or {.val {valid_count_types}}}.",
      "x" = "Got {.val {count_type}}."
    ))
  }
  # Resolve period_length_col tidy selector to character name (or NULL)
  # Uses the same enquo() + quo_is_null() pattern as count_time_col below.
  period_length_col_quo <- rlang::enquo(period_length_col)
  period_length_col_name <- if (rlang::quo_is_null(period_length_col_quo)) {
    NULL
  } else {
    period_length_col_sel <- tidyselect::eval_select(
      period_length_col_quo,
      data = counts,
      error_call = rlang::current_env()
    )
    names(period_length_col_sel)
  }

  # `.count_observed` is written here, from the count, when T_d scales it
  # (GH #732). One arriving with the data -- a table taken from another design,
  # or a column named so -- would be read as this design's observations.
  if (observed_count_col() %in% names(counts)) { # nolint: object_usage_linter
    creel_abort(c(
      "{.arg counts} has a column named {.field {observed_count_col()}}, which {.fn add_counts} reserves.",
      "i" = "It holds a design's counts before period-length scaling. Drop it, or rename it, and attach again."
    ), class = "creel_error_invalid_input")
  }

  # T_d is validated wherever it is supplied, not only on the progressive path.
  # Instantaneous designs accept it too (finding 13): the count is a snapshot of
  # anglers present, and effort is that count times the period it was randomised
  # within. Before this, supplying period_length_col on an instantaneous design
  # was accepted, recorded on the design, and then silently discarded.
  period_vals <- if (is.null(period_length_col_name)) {
    NULL
  } else {
    counts[[period_length_col_name]]
  }
  if (!is.null(period_vals) && (any(!is.finite(period_vals)) || any(period_vals <= 0))) {
    creel_abort(c(
      "{.field {period_length_col_name}} must contain positive finite values (hours).",
      "x" = "Found {sum(period_vals <= 0 | !is.finite(period_vals))} non-positive or non-finite value(s)."
    ))
  }

  # Aerial designs already carry their period length as h_open, a required slot
  # on the aerial design, and estimate_effort_aerial() scales the count by
  # h_open/v. Applying T_d here as well multiplies by time twice (finding 21):
  # the result is angler-hour-hours, and the unit spine would label it
  # angler-hours. Two sources for one quantity is the defect, so refuse rather
  # than silently pick one — a caller who supplied both has a wrong model of
  # which term the estimator applies, and a silent choice would preserve it.
  if (!is.null(period_length_col_name) && identical(design$design_type, "aerial")) {
    creel_abort(
      c(
        "{.arg period_length_col} cannot be used with an aerial design.",
        "x" = "{.field h_open} already supplies the period length, so time would apply twice.",
        "i" = "Set the period length with {.arg h_open} in {.fn creel_design} instead."
      ),
      class = "creel_error_aerial_period_length"
    )
  }

  # The probability that the counted period (shift) was the one worked that day
  # (GH #368). A common roving design draws ONE of two shifts per sampled day at
  # p = 0.5 and counts only inside it; daily effort is then the Horvitz-Thompson
  # expansion C_bar x T_d / p. With no argument for p, passing the true shift
  # length gave half the effort, silently, and the workaround hid p inside a
  # column documented as a length.
  p_period_vals <- resolve_count_p_period(
    rlang::enquo(p_period),
    counts = counts,
    design = design,
    period_length_col_name = period_length_col_name,
    period_vals = period_vals,
    counts_are_effort = counts_from_prep_seam,
    call = rlang::current_env()
  )
  # Folded into the period length here, on the counts as supplied and before
  # anything reshapes them, so every later use of T_d -- the count, the
  # within-day sums of squares (T_d^2), the raw occasions and the expansion
  # basis -- carries T_d / p and none can be expanded by the length alone. The
  # progressive guard below compares the REAL shift length (`period_vals`,
  # captured above) with circuit_time.
  if (!is.null(p_period_vals)) {
    counts[[period_length_col_name]] <- counts[[period_length_col_name]] / p_period_vals
  }

  # Progressive-specific validation (CNT-03, CNT-05)
  if (count_type == "progressive") {
    # Guard: circuit_time required (CNT-05)
    if (is.null(circuit_time)) {
      creel_abort(c(
        "{.arg circuit_time} is required when {.code count_type = 'progressive'}.",
        "i" = "{.arg circuit_time} (\u03c4) is the time in hours to complete one circuit.",
        "i" = "Example: {.code add_counts(design, counts, count_type = 'progressive', circuit_time = 2, ...)}"
      ))
    }
    if (!is.numeric(circuit_time) || length(circuit_time) != 1L || circuit_time <= 0) {
      creel_abort(c(
        "{.arg circuit_time} must be a single positive number (hours).",
        "x" = "Got {.val {circuit_time}}."
      ))
    }
    # Guard: period_length_col required (CNT-05)
    if (is.null(period_length_col_name)) {
      creel_abort(c(
        "{.arg period_length_col} is required when {.code count_type = 'progressive'}.",
        "i" = "{.arg period_length_col} identifies the column with shift duration T_d (hours).",
        "i" = "Example: add_counts(design, counts, count_type = 'progressive', circuit_time = 2, period_length_col = <col>)" # nolint: line_length_linter
      ))
    }
    # T_d < tau means no circuit completes within the shift, so the count cannot be a
    # progressive count of it and Hoenig et al. (1993) eq. 3 does not apply: its
    # K = T_d/tau counts whole tau-blocks in the day, which requires K >= 1. This was
    # a warning that then returned a number anyway. It aborts because
    # generate_progressive_start() already refuses the same design, so the only way to
    # reach here is a hand-built schedule -- the case with no other guard in front of it.
    if (any(period_vals < circuit_time)) {
      n_short <- sum(period_vals < circuit_time) # nolint: object_usage_linter
      creel_abort(
        c(
          "{n_short} day{?s} {?has/have} a shift shorter than {.arg circuit_time} ({circuit_time} hours).",
          "x" = "No full circuit fits the shift, so the count is not a progressive count of it.",
          "i" = "Check that {.field {period_length_col_name}} and {.arg circuit_time} are both in hours.",
          "i" = "Schedule progressive counts with {.fn generate_progressive_start}, which enforces this."
        ),
        class = "creel_error_circuit_exceeds_shift"
      )
    }
  }
  if (count_type == "instantaneous" && !is.null(circuit_time)) {
    creel_warn(c(
      "{.arg circuit_time} is ignored when {.code count_type = 'instantaneous'}.",
      "i" = "Only used with {.val progressive} count type."
    ),
    class = c("creel_warning_circuit_time_ignored", "creel_warning")
    )
  }

  # Resolve count_time_col tidy selector to character name (or NULL)
  count_time_col_quo <- rlang::enquo(count_time_col)
  count_time_col_name <- if (rlang::quo_is_null(count_time_col_quo)) {
    NULL
  } else {
    count_time_col_sel <- tidyselect::eval_select(
      count_time_col_quo,
      data = counts,
      error_call = rlang::current_env()
    )
    names(count_time_col_sel)
  }

  # Resolve the count variable once, here, so an ambiguous counts table fails at
  # attach time rather than being resolved by position in each estimator (CNT-11)
  count_col_quo <- rlang::enquo(count_col)
  count_col_name <- if (rlang::quo_is_null(count_col_quo)) {
    NULL
  } else {
    resolve_single_col(count_col_quo, counts, "count_col")
  }
  count_col_name <- resolve_count_col(
    counts = counts,
    excluded = c(
      psu,
      design$strata_cols,
      design$date_col,
      design$section_col,
      count_time_col_name,
      period_length_col_name
    ),
    count_col = count_col_name
  )

  # Validate counts structure (Tier 1)
  validation <- validate_counts_tier1(counts, design, psu, allow_invalid) # nolint: object_usage_linter
  check_records_against_calendar(counts, design, design$date_col, "count") # GH #449
  if (!is.null(design$night)) {
    check_night_records_worked(counts, design, design$date_col, "count") # nolint: object_usage_linter
  }
  # GH #426: a count is expanded by the probability of the shift it was taken
  # in, so a count timed outside every worked shift of its day would be
  # expanded as if it had been drawn.
  # A row with no count is a placeholder, not a count taken at that time; it is
  # left to missing_count.
  counted <- counts[!is.na(counts[[count_col_name]]), , drop = FALSE]
  off_shift <- shift_window_outside( # nolint: object_usage_linter
    counted, if (is.null(count_time_col_name)) NULL else counted[[count_time_col_name]],
    design, design$date_col, "count", "count_time_col"
  )
  if (!is.null(off_shift) && length(off_shift$rows) > 0L) {
    n_off <- length(off_shift$rows) # nolint: object_usage_linter
    first <- off_shift$rows[1]
    first_day <- off_shift$key[first]
    msg <- c(
      "{n_off} count{?s} {?is/are} timed outside every worked shift of {?its/their} day \\
       (by more than 15 minutes).",
      "x" = "First: {.val {off_shift$label[first]}}; worked that day: \\
             {.val {off_shift$windows[[first_day]]}}.",
      "i" = "A count is expanded by the probability of the shift it was taken in; one taken \\
             outside the drawn shift would be expanded as if it had been drawn.",
      "i" = "Check the count times and dates, or the schedule's {.field shift_start} / \\
             {.field shift_end}."
    )
    if (isTRUE(allow_invalid)) {
      creel_warn(msg, class = c("creel_warning_count_outside_shift", "creel_warning")) # nolint: object_usage_linter
    } else {
      creel_abort(
        c(msg, "i" = "{.code allow_invalid = TRUE} attaches them with a warning."),
        class = c("creel_error_count_outside_shift", "creel_error_invalid_input")
      )
    }
  }

  # Unknown counts (GH #561): reported by default, or set aside on request.
  # After the checks above, which never read the count itself, so an excluded
  # row is still held to a valid date, stratum and PSU.
  missing_count <- match.arg(missing_count)
  na_split <- split_na_counts(
    counts, count_col_name, design$date_col, count_time_col_name, missing_count,
    design$design_type, label_cols = c(design$section_col, psu)
  )
  counts <- na_split$kept

  # One definition of "the same sampling unit" for every check below. These had
  # drifted into three different keys, none carrying the section, so a day
  # sampled in two sections read as one unit: the counts were averaged across
  # the sections, one section's rows vanished into the other's label, and the
  # within-day variance measured the gap between places rather than the spread
  # within a day (GH #155).
  # `unit_cols`, when given, is used verbatim: only the surveyor knows which
  # columns distinguish one sampling unit from another. Inference sees only the
  # dimensions the design declares, which is why it missed `section` (#155) and
  # then `effort_type` (#162).
  if (!is.null(unit_cols)) {
    if (!is.character(unit_cols) || length(unit_cols) == 0L || anyNA(unit_cols)) {
      creel_abort(c(
        "{.arg unit_cols} must be a non-empty character vector of column names.",
        "x" = "Got {.cls {class(unit_cols)[1]}} of length {length(unit_cols)}."
      ))
    }
    missing_unit <- setdiff(unit_cols, names(counts)) # nolint: object_usage_linter
    if (length(missing_unit) > 0L) {
      creel_abort(c(
        "{.arg unit_cols} names {cli::qty(length(missing_unit))}{?a column/columns} \\
         not present in {.arg counts}.",
        "x" = "Missing: {.field {missing_unit}}.",
        "i" = "Available: {.field {names(counts)}}."
      ))
    }
    # A sampling unit lies inside a PSU, so its key must name the PSU. Without
    # it, the same site on two different days reads as one unit (GH #442).
    if (!psu %in% unit_cols) {
      creel_abort(
        c(
          "{.arg unit_cols} must include the PSU column {.field {psu}}.",
          "x" = "Got {.field {unit_cols}}: the same unit on two different days \\
                 would read as one sampling unit.",
          "i" = "{.arg unit_cols} replaces the whole key: \\
                 {.code unit_cols = c({paste0('\"', unique(c(psu, unit_cols)), '\"', collapse = ', ')})}."
        ),
        class = "creel_error_invalid_input"
      )
    }
  }
  unit_key_cols <- psu_key_cols(design, psu, counts, unit_cols) # nolint: object_usage_linter

  # CNT-08: refuse rows that are identical in every column (GH #152). Checked
  # before CNT-06 because it is the stronger statement about the same table, and
  # unlike CNT-06 it does not depend on the key being right: a repeat that
  # differs in no column carries nothing that could distinguish two sampling
  # units, whatever the key happens to be.
  detect_duplicate_rows(counts) # nolint: object_usage_linter

  # CNT-06: warn about duplicate PSU rows when no count_time_col says what
  # separates them. The refusal lives in estimate_effort(), where the summing
  # happens -- an estimator that never sums them, like the aerial GLMM, is
  # entitled to them (GH #193). This fires here so the report lands next to the
  # call that introduced the rows.
  if (is.null(count_time_col_name)) {
    detect_duplicate_psus(counts, unit_key_cols) # nolint: object_usage_linter
  }

  # Within-day variance supplied as columns by the prep_counts_* seam. Both
  # columns were written to the prep output and never read here, so a user who
  # supplied them through the documented preferred pipeline got an SE with the
  # entire within-day component missing -- biased downward (GH #109).
  supplied_wdv <- read_supplied_within_day_var(
    # nolint: object_usage_linter
    counts,
    unit_key_cols,
    count_time_col_name
  )

  # Party-size expansion carried as columns by derive_angler_count(). Read
  # before aggregation, which is where the per-row link between the count and
  # its derivative has to be preserved.
  expansion_carriers <- expansion_carrier_cols() # nolint: object_usage_linter
  present_carriers <- intersect(expansion_carriers, names(counts))
  has_expansion <- length(present_carriers) == length(expansion_carriers)
  # A proper nonempty subset cannot be produced by derive_angler_count(), which
  # writes all three or none, so it can only come from partial deletion. Unlike
  # the fully-dropped case (#124) that is detectable here, and treating it as
  # "no carriers" leaves an expansion_se visibly in the table while the variance
  # component silently goes missing (#132).
  if (length(present_carriers) > 0L && !has_expansion) {
    missing_carriers <- setdiff(expansion_carriers, present_carriers)
    creel_abort(
      c(
        "{.arg counts} carries an incomplete party-size expansion set.",
        "x" = "Present: {.field {present_carriers}}.",
        "x" = "Missing: {.field {missing_carriers}}.",
        "i" = paste(
          "The carrier columns are written together by",
          "{.fn derive_angler_count} and must travel together; keeping only",
          "some of them would drop the party-size variance component without",
          "any other sign."
        ),
        "i" = paste(
          "Carry {.field {missing_carriers}} through whatever step dropped",
          "{cli::qty(missing_carriers)}{?it/them}, or drop",
          "{.field {present_carriers}} as well and re-derive with",
          "{.fn derive_angler_count}, which refuses to overwrite carriers that",
          "are still present."
        )
      ),
      class = "creel_error_partial_expansion_carriers"
    )
  }
  # The basis is d(count)/d(party_size), so it is only meaningful in the units of
  # the column it was differentiated for. A transformation the caller applies
  # between derive_angler_count() and here scales the count and leaves the basis
  # behind, and the variance component then comes out understated by exactly the
  # scale factor while staying present and non-NULL -- it reads as propagated.
  # Refusing is the only option available: nothing here can recover the
  # transformation that was applied (GH #131).
  if (has_expansion) {
    derived_for <- unique(as.character(counts[["expansion_of"]]))
    if (length(derived_for) != 1L || !identical(derived_for, count_col_name)) {
      creel_abort(
        c(
          "{.arg counts} carries a party-size expansion derived for a different column.",
          "x" = "{.field expansion_basis} was derived for \\
                 {.field {derived_for}}; the count column is {.field {count_col_name}}.",
          "i" = paste(
            "{.field expansion_basis} is d(count)/d(party_size), so scaling the",
            "count without scaling the basis understates the party-size",
            "variance component by exactly the scale factor."
          ),
          "i" = paste(
            "Pass the per-day count to {.fn add_counts} with",
            "{.arg period_length_col}, which scales the count and the basis",
            "together, instead of multiplying the count beforehand."
          ),
          # The guard cannot tell a correct hand-rescale from an incorrect one:
          # `expansion_of` records a column name, not a scale factor, so both
          # arrive here identically and both are refused. Saying so keeps the
          # message from describing a mistake the caller may not have made --
          # ten chapters of the companion book hit this with arithmetic that
          # was right (GH #148).
          "i" = paste(
            "This is also reached when the basis {.emph was} rescaled",
            "correctly alongside the count: {.field expansion_of} records a",
            "column name rather than a scale factor, so the two cases are",
            "indistinguishable here. {.arg period_length_col} is the supported",
            "way to state the rescaling."
          )
        ),
        class = "creel_error_expansion_basis_desync"
      )
    }
    check_expansion_constant_per_psu(counts, unit_key_cols) # nolint: object_usage_linter
  }

  # Aggregate multiple counts per day to single PSU-level rows
  within_day_var <- NULL
  within_day_counts <- NULL
  if (!is.null(count_time_col_name)) {
    key_cols <- unit_key_cols
    count_var <- count_col_name

    # The per-occasion counts are kept as well as their sums of squares (GH #373).
    # A sum of squares per unit cannot be combined across units: bank and boat
    # anglers tallied at the same count move together, and the variance of their
    # sum needs the cross-products the per-unit table threw away. With the raw
    # occasions kept, the consumer can add units up at each occasion first.
    within_day_counts <- counts[c(key_cols, count_time_col_name, count_var)]
    names(within_day_counts)[length(key_cols) + 1:2] <- c(".count_time", ".value")

    agg_result <- aggregate_within_day( # nolint: object_usage_linter
      counts = counts,
      psu_col = psu,
      count_var = count_var,
      count_time_col = count_time_col_name,
      key_cols = key_cols,
      # The basis is d(count)/d(party_size), so it must collapse to a per-day
      # mean exactly as the count does. Left at its first value it would be the
      # derivative of a count that no longer exists.
      mean_vars = if (has_expansion) "expansion_basis" else character(),
      # A day is imputed if any of its sub-counts was, so the flag has to
      # collapse with any(); left at its first value an aggregated day whose
      # first count was observed would report itself as fully observed and the
      # camera estimator's warning would never fire (#137).
      any_vars = if (".imputed" %in% names(counts)) ".imputed" else character(),
      call = rlang::current_env()
    )
    counts <- agg_result$aggregated
    within_day_var <- agg_result$within_day_var
  } else if (!is.null(supplied_wdv)) {
    within_day_var <- supplied_wdv
  }

  # For multi-count PSUs: ss_d is in count² units from aggregate_within_day(), but
  # compute_within_day_var_contribution() must operate in effort² units
  # (Ê_d,k = C_k × T_d). Scale ss_d by T_d² per PSU before period_length_col is
  # dropped. Applies to both count types, since both now multiply through by T_d.
  if (!is.null(period_length_col_name) && !is.null(within_day_var)) {
    # Matched on the full unit key, not `psu` alone (GH #227). match() on the
    # date returns the first row carrying it, so every section of a date was
    # scaled by whichever section sorted first. The scaling is T_d^2, so a 12 h
    # period applied to a 6 h section overstated its within-day variance
    # fourfold, silently.
    wdv_key_cols <- within_day_key_cols(within_day_var) # nolint: object_usage_linter
    td_vals <- counts[[period_length_col_name]][
      match(
        do.call(paste, c(within_day_var[wdv_key_cols], sep = "\u001f")),
        do.call(paste, c(counts[wdv_key_cols], sep = "\u001f"))
      )
    ]
    within_day_var$ss_d <- within_day_var$ss_d * td_vals^2
    # The raw occasions go into the same effort units as the sums of squares
    # built from them, by the same unit's T_d (GH #373).
    if (!is.null(within_day_counts)) {
      td_occ <- counts[[period_length_col_name]][
        match(
          group_key(within_day_counts, wdv_key_cols), # nolint: object_usage_linter
          group_key(counts, wdv_key_cols) # nolint: object_usage_linter
        )
      ]
      within_day_counts$.value <- within_day_counts$.value * td_occ
    }
  }

  # Scale the expansion basis by T_d for the same reason ss_d is scaled above:
  # both count paths below multiply the count through by T_d (τ cancels out of
  # the progressive form), so the derivative has to be carried into effort units
  # alongside it or the variance component would be in count² units against an
  # effort² estimate. Done here because both paths drop period_length_col.
  if (!is.null(period_length_col_name) && has_expansion) {
    counts[["expansion_basis"]] <- counts[["expansion_basis"]] *
      counts[[period_length_col_name]]
  }

  # The counts as observed, before T_d (or tau x kappa) turns them into effort.
  # The scaling drops T_d, so without this column the observations could not be
  # recovered, and combine_estimates() could not tell one count series attached
  # under two period lengths from two independent series (GH #732).
  if (!is.null(period_length_col_name)) {
    counts[[observed_count_col()]] <- counts[[count_col_name]] # nolint: object_usage_linter
  }

  # Compute progressive daily effort Ê_d = C × τ × κ (EFF-02)
  if (count_type == "progressive") {
    counts <- compute_progressive_effort(
      # nolint: object_usage_linter
      counts = counts,
      count_var = count_col_name,
      period_length_col = period_length_col_name,
      circuit_time = circuit_time
    )
  } else if (!is.null(period_length_col_name)) {
    # Instantaneous with T_d supplied: Ê_d = C̄_d × T_d, applied per PSU (finding 13)
    counts <- apply_period_length( # nolint: object_usage_linter
      counts = counts,
      count_var = count_col_name,
      period_length_col = period_length_col_name
    )
  }

  # Copy design and add counts + PSU
  new_design <- design
  new_design$counts <- counts
  new_design$psu_col <- psu

  # Store new slots before survey construction
  new_design$count_type <- count_type
  new_design$count_col <- count_col_name
  new_design$count_time_col <- count_time_col_name
  new_design$within_day_var <- within_day_var
  new_design$within_day_counts <- within_day_counts
  new_design$count_calendar_dates <- count_calendar_dates
  new_design$n_counts_per_psu <- if (!is.null(within_day_var)) {
    within_day_var$k_d
  } else {
    NULL
  }
  new_design$circuit_time <- circuit_time
  new_design$period_length_col <- period_length_col_name
  # Which column `.count_observed` holds the observations of: an estimator may
  # later point count_col at another, unscaled column (camera intercept_col).
  new_design$count_observed_of <- if (is.null(period_length_col_name)) NULL else count_col_name
  # Recorded as supplied (a single number, or the name of a counts column) so
  # the design says which probability its daily effort was expanded by (GH #368).
  new_design$p_period <- if (is.null(p_period_vals)) NULL else attr(p_period_vals, "source")
  # NULL, not a zero-variance placeholder, when no party-size standard error was
  # supplied. The estimators test for NULL to decide whether the component
  # exists at all, which is what keeps an unpropagated SE distinguishable from a
  # propagated one that happened to come out at zero.
  new_design$expansion <- if (has_expansion) {
    list(
      basis_col = "expansion_basis",
      se_col = "expansion_se",
      group_col = "expansion_group",
      # Which party-size estimate the counts were expanded by (GH #585). NULL
      # when the counts predate the column or it was dropped: the estimates then
      # record that provenance as unknown, never as "no shared estimate".
      id_col = if (expansion_id_col() %in% names(counts)) expansion_id_col() else NULL # nolint: object_usage_linter
    )
  } else {
    NULL
  }
  new_design$counts_are_effort <- counts_from_prep_seam

  # The count side is angler-hours exactly when this function did the
  # multiplication that produces them. A bare count column with no T_d may be an
  # instantaneous head count or effort the caller already expanded, and nothing
  # here can tell the two apart, so the honest answer is that the unit is
  # unknown rather than a guess at "angler-days". An aerial count is the other
  # known case: creel_design() requires h_open, and every aerial effort path
  # multiplies the count by it, so the effort is angler-hours. Left NA there,
  # the totals reported an unknown unit for the effort estimate_effort() calls
  # angler-hours (GH #478).
  new_design$effort_unit <- if (!is.null(period_length_col_name) ||
    identical(design$design_type, "aerial")) {
    "angler-hours"
  } else {
    NA_character_
  }

  # How the sampling unit was declared, kept so estimate_effort() can rebuild
  # the same key. Validated here and then forgotten, the design could not tell
  # a declared multi-column unit from an undeclared repeat, and the estimate-time
  # guard would refuse every unit_cols caller (GH #162, #193).
  new_design$unit_cols <- unit_cols

  # Construct survey design eagerly
  new_design$survey <- construct_survey_design(new_design) # nolint: object_usage_linter

  # Store validation results
  new_design$validation <- validation

  new_design$excluded_counts <- na_split$excluded

  # Preserve class
  class(new_design) <- "creel_design"
  check_design_columns(new_design) # GH #594

  warn_calendar_is_census(new_design)

  record_step( # nolint: object_usage_linter
    new_design, "add_counts",
    list(count_col = count_col_name, psu = psu, count_time_col = count_time_col_name,
         count_type = count_type, circuit_time = circuit_time,
         period_length_col = period_length_col_name, unit_cols = unit_cols,
         allow_invalid = allow_invalid,
         p_period = if (is.null(p_period_vals)) NULL else as.vector(attr(p_period_vals, "source")),
         missing_count = missing_count),
    step_supplied, "counts", step_counts
  )
}

#' Register spatial sections for a creel survey design
#'
#' @description
#' Attaches a sections registry to a `creel_design` object. Once sections are
#' registered, all subsequent calls to [add_counts()] and [add_interviews()]
#' validate that every row's section value matches a registered section name.
#' Unrecognised section values abort with an informative error identifying the
#' bad values and listing valid options.
#'
#' `add_sections()` is optional for single-section surveys. Call it when your
#' survey covers multiple named sections and you want early detection of
#' mislabelled data (e.g. "NRTH" instead of "NORTH").
#'
#' Sections are refused on aerial, bus-route and ice designs: no estimator
#' splits those designs by section, so the sections would be silently ignored.
#'
#' @param design A `creel_design` object (created with [creel_design()]).
#' @param sections A data frame with one row per section. Must contain the
#'   column identified by `section_col`. Optional metadata columns are
#'   identified by `description_col`, `area_col`, and `shoreline_col`.
#' @param section_col Tidy selector for the column in `sections` that holds
#'   section names or IDs. Must be character or factor. No duplicate values
#'   are permitted.
#' @param description_col Optional tidy selector for a free-text description
#'   column (e.g. "North inlet", "Main basin"). Stored for reporting only.
#' @param area_col Optional tidy selector for a surface area column (numeric,
#'   ha). All values must be strictly positive. Stored now; used in v0.8.0
#'   aerial survey estimation.
#' @param shoreline_col Optional tidy selector for a shoreline length column
#'   (numeric, km). All values must be strictly positive. Stored now; used
#'   in v0.8.0 aerial survey estimation.
#' @param shared_count_times Logical. `FALSE` (default) treats the sections'
#'   within-day sampling errors as independent. Set `TRUE` only when the
#'   sections' counts were taken at the **same randomly drawn count times**, so
#'   that a `count_time` label means the same moment in every section. The lake
#'   total's within-day SE then adds, to the sections' own components, each
#'   pair's within-day covariance over the days both were counted, which keeps
#'   the covariance between sections that rise and fall together through the
#'   day. Requires `count_time_col` in
#'   [add_counts()]. Never inferred from matching labels: one clerk driving a
#'   circuit counts "am" in each section at a different moment, and pairing those
#'   would be a modelling choice the data cannot confirm. Not supported
#'   together with count units finer than the section (`unit_cols` beyond the
#'   section), or when the section is also one of the design's strata; both
#'   combinations are refused. See the section below.
#'
#' @return A new `creel_design` object with `$sections` and `$section_col`
#'   populated. The input `design` is not modified.
#'
#' @section Validation performed by downstream functions:
#' After `add_sections()` is called, [add_counts()] and [add_interviews()]
#' check that every row's section value is present in
#' `design$sections[[design$section_col]]`. An unrecognised value produces a
#' `cli_abort()` naming the bad values and listing valid section names.
#'
#' @section Shared count times and the lake total's within-day SE:
#' A section's within-day SE is the second-stage sampling error of the count
#' times drawn within its sampled days. Two sections have independent errors when
#' their times were drawn independently, and correlated errors when the same
#' drawn times were used in both -- both rise on a busy afternoon and fall on a
#' quiet morning together. The lake total's `se_within` is a sum over sections,
#' so it needs the covariance in the second case and not in the first. Which
#' case holds is a fact about how the counts were scheduled, so it is declared
#' with `shared_count_times` and never read off the labels.
#'
#' With `shared_count_times = TRUE`, the per-section rows are unchanged; only
#' the `.lake_total` row's `se_within` (and so its `se`) changes. A day on which
#' the sections were not counted at the same known occasions cannot be paired and
#' is added as independent, with a message saying so, and so is a day only one
#' of them was counted on: sections whose sampled days differ covary on the days
#' they share and nowhere else (GH #527). The catch, harvest and release totals
#' add the same covariance to their lake rows.
#'
#' @section How sections are named in results:
#' Every sectioned estimate reports its sections in a column named after
#' `section_col`, as a design declaring `strata = day_type` reports a `day_type`
#' column. Register sections under `reach` and the result's first column is
#' `reach`, so it joins back to your own section table by name. Read it as
#' `est[[design$section_col]]` rather than assuming a fixed name (#282).
#'
#' The lake-wide aggregate row, where requested, is a *value* in that same
#' column -- the reserved name `.lake_total` -- not a separate column.
#'
#' @seealso [creel_design()], [add_counts()], [add_interviews()]
#'
#' @examples
#' cal <- data.frame(
#'   date = as.Date(c(
#'     "2024-06-01", "2024-06-02",
#'     "2024-06-03", "2024-06-04"
#'   )),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design <- creel_design(cal, date = date, strata = day_type)
#'
#' my_sections <- data.frame(
#'   section      = c("North Inlet", "Main Basin", "South Outlet"),
#'   description  = c("Tributary inlet", "Open water", "Dam outlet"),
#'   area_ha      = c(45.0, 820.0, 12.0),
#'   shoreline_km = c(8.2, 62.1, 3.4)
#' )
#'
#' design2 <- add_sections(design, my_sections,
#'   section_col     = section,
#'   description_col = description,
#'   area_col        = area_ha,
#'   shoreline_col   = shoreline_km
#' )
#'
#' @family "Survey Design"
#' @export
add_sections <- function(
  design,
  sections,
  section_col,
  description_col = NULL,
  area_col = NULL,
  shoreline_col = NULL,
  shared_count_times = FALSE
) {
  sections <- ungroup_input(sections) # GH #441
  refuse_nonsyntactic_names(sections, "sections")
  step_supplied <- supplied_arg_names(match.call(), c("design", "sections")) # nolint: object_usage_linter
  step_sections <- sections
  # Guard: design must be creel_design
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard: sections not already registered (immutability)
  if (!is.null(design[["sections"]])) {
    creel_abort(c(
      "Sections already registered on this design.",
      "x" = "The design object already has sections in the {.field $sections} slot.",
      "i" = "Create a new design with {.fn creel_design} to register different sections.",
      "i" = "Use immutable workflow: {.code design2 <- add_sections(design, sections, ...)}"
    ))
  }

  # Guard: an aerial design has no sectioned estimator. estimate_effort()
  # returned the pooled aerial estimate and ignored the sections, while the
  # totals estimated each section and summed their visibility and angler-ratio
  # terms as if independent, though one a and v scale every section (GH #470).
  if (identical(design$design_type, "aerial")) {
    creel_abort(
      c(
        "Sections are not supported on aerial designs.",
        "x" = "Aerial effort is estimated for the whole water body; no estimator \\
               splits it by section.",
        "i" = "Estimate the aerial design without sections."
      ),
      class = "creel_error_dispatch_unsupported"
    )
  }

  # Guard: the same for bus-route and ice designs (GH #638). Every estimator
  # dispatches them before its section branch, and the bus-route estimators
  # never read the sections, so registered sections were dropped from every
  # estimate with no message: the user asked for sections and got lake totals.
  if (isTRUE(design$design_type %in% c("bus_route", "ice"))) {
    design_label <- if (identical(design$design_type, "ice")) "ice" else "bus-route" # nolint: object_usage_linter
    creel_abort(
      c(
        "Sections are not supported on {design_label} designs.",
        "x" = "The {design_label} estimators work by site; none splits the \\
               estimate by section, so the sections would be ignored.",
        "i" = "Estimate the {design_label} design without sections."
      ),
      class = "creel_error_dispatch_unsupported"
    )
  }

  # Guard: sections must be a data frame
  if (!is.data.frame(sections)) {
    creel_abort(c(
      "{.arg sections} must be a data frame.",
      "x" = "{.arg sections} is {.cls {class(sections)[1]}}.",
      "i" = "Supply a data frame with one row per section."
    ))
  }

  # Resolve section_col (required)
  section_col_name <- resolve_single_col(
    rlang::enquo(section_col),
    sections,
    "section_col",
    rlang::caller_env()
  )

  # Validate section_col is character or factor
  sec_vals <- sections[[section_col_name]]
  if (!is.character(sec_vals) && !is.factor(sec_vals)) {
    creel_abort(c(
      "Section column {.field {section_col_name}} must be character or factor.",
      "x" = "Got {.cls {class(sec_vals)[1]}}."
    ))
  }

  # Validate no duplicate section names
  dupes <- unique(sec_vals[duplicated(sec_vals)])
  if (length(dupes) > 0) {
    creel_abort(c(
      "Section names must be unique; found {length(dupes)} duplicate value{?s}.",
      "x" = "{length(dupes)} duplicate{?s}: {.val {dupes}}.",
      "i" = "Each section must appear exactly once in {.arg sections}."
    ))
  }

  # Resolve optional description_col
  desc_col_quo <- rlang::enquo(description_col)
  section_description_col <- if (rlang::quo_is_null(desc_col_quo)) {
    NULL
  } else {
    resolve_single_col(desc_col_quo, sections, "description_col", rlang::caller_env())
  }

  # Resolve optional area_col and validate values
  area_col_quo <- rlang::enquo(area_col)
  section_area_col <- if (rlang::quo_is_null(area_col_quo)) {
    NULL
  } else {
    col <- resolve_single_col(area_col_quo, sections, "area_col", rlang::caller_env())
    vals <- sections[[col]]
    if (!is.numeric(vals) || any(!is.finite(vals)) || any(vals <= 0)) {
      creel_abort(c(
        "{.field {col}} must contain positive finite numeric values (ha).",
        "x" = "Found {sum(!is.finite(vals) | vals <= 0)} non-positive or non-finite value(s)."
      ))
    }
    col
  }

  # Resolve optional shoreline_col and validate values
  shoreline_col_quo <- rlang::enquo(shoreline_col)
  section_shoreline_col <- if (rlang::quo_is_null(shoreline_col_quo)) {
    NULL
  } else {
    col <- resolve_single_col(
      shoreline_col_quo,
      sections,
      "shoreline_col",
      rlang::caller_env()
    )
    vals <- sections[[col]]
    if (!is.numeric(vals) || any(!is.finite(vals)) || any(vals <= 0)) {
      creel_abort(c(
        "{.field {col}} must contain positive finite numeric values (km).",
        "x" = "Found {sum(!is.finite(vals) | vals <= 0)} non-positive or non-finite value(s)."
      ))
    }
    col
  }

  # The declaration changes a variance, so it must be a plain yes or no.
  if (!is.logical(shared_count_times) || length(shared_count_times) != 1L || is.na(shared_count_times)) {
    creel_abort(c(
      "{.arg shared_count_times} must be {.code TRUE} or {.code FALSE}.",
      "x" = "Got {.obj_type_friendly {shared_count_times}}."
    ))
  }

  # The reverse order of the SEC-01 guard in add_counts(): counts attached
  # first. Without this a section nobody registered has no row of its own but
  # is still summed into the lake total.
  if (!is.null(design[["counts"]])) {
    check_sections_registered(
      design[["counts"]], sections, section_col_name,
      what = "The count data already attached to the design",
      hint = "Register the section in {.arg sections}, or correct the counts and rebuild the design with {.fn creel_design} and {.fn add_counts}."
    )
  }
  # The same for interviews (#597). Sectioned estimators split the interviews
  # by section, so an interview whose section is not registered belongs to no
  # row and is dropped from every rate and total without a word. Interviews set
  # aside as refused or with no trip status are checked too: add_interviews()
  # checks every row it is given when the sections come first, and both orders
  # must refuse the same designs.
  attached_interviews <- list(
    design[["interviews"]], design[["refused_interviews"]], design[["excluded_interviews"]]
  )
  for (iv in attached_interviews[!vapply(attached_interviews, is.null, logical(1))]) {
    check_sections_registered(
      iv, sections, section_col_name,
      what = "The interview data already attached to the design",
      hint = "Register the section in {.arg sections}, or correct the interviews and rebuild the design with {.fn creel_design} and {.fn add_interviews}."
    )
  }

  # Build new design with sections populated
  new_design <- design
  new_design$shared_count_times <- shared_count_times
  new_design$sections <- sections
  new_design$section_col <- section_col_name
  new_design$section_description_col <- section_description_col
  new_design$section_area_col <- section_area_col
  new_design$section_shoreline_col <- section_shoreline_col
  check_design_columns(new_design) # GH #594

  record_step( # nolint: object_usage_linter
    new_design, "add_sections",
    list(section_col = section_col_name, description_col = section_description_col,
         area_col = section_area_col, shoreline_col = section_shoreline_col,
         shared_count_times = shared_count_times),
    step_supplied, "sections", step_sections
  )
}

#' Attach interview data to a creel design
#'
#' @description
#' Attaches interview-side trip data (catch, effort, and optionally harvest per
#' fishing trip) to a creel_design object and constructs the internal interview
#' survey design object eagerly. The preferred workflow is to standardize raw
#' interview exports into canonical trip rows with [prep_interviews_trips()]
#' before calling `add_interviews()`, and to standardize species-level catch
#' detail with [prep_interview_catch()] before calling `add_catch()`.
#'
#' `add_interviews()` still supports direct attachment of raw-ish interview data
#' with tidy selectors for catch, effort, and trip metadata. This keeps current
#' workflows working while making the prep-helper seam explicit.
#'
#' @param design A creel_design object (created with [creel_design()])
#' @param interviews Data frame containing interview data. Must have:
#'   - A Date column matching the design's date_col
#'   - Numeric catch column (total fish caught per trip)
#'   - Numeric effort column (fishing time per trip, e.g., hours)
#'   - Character trip status column ("complete" or "incomplete")
#'   - Optional numeric harvest column (fish kept per trip)
#'   - Optional numeric trip duration column (hours) OR trip_start + interview_time columns (POSIXct)
#' @param catch Tidy selector for total catch column (required). Use bare column
#'   names (e.g., `catch = catch_total`) or tidyselect helpers.
#' @param effort Tidy selector for fishing effort column (required, e.g.,
#'   `effort = hours_fished`). Should represent time spent fishing per trip.
#' @param harvest Tidy selector for harvest (kept fish) column (optional,
#'   default NULL). If provided, will be validated for consistency (harvest <= catch).
#' @param trip_status Tidy selector for trip completion status column (required).
#'   Must contain "complete" or "incomplete" (case-insensitive). This is essential
#'   for downstream incomplete trip estimators.
#' @param trip_duration Tidy selector for trip duration column in hours (optional,
#'   default NULL). Provide either trip_duration OR trip_start + interview_time,
#'   not both; on a night design `interview_time` may accompany it (see
#'   `interview_time`). Duration values must be positive and >= 1/60 hours
#'   (1 minute).
#' @param trip_start Tidy selector for trip start time column (optional, default NULL).
#'   Must be POSIXct or POSIXlt. Requires interview_time to calculate duration.
#'   Use when duration needs to be calculated from timestamps.
#' @param interview_time Tidy selector for interview time column (optional, default NULL).
#'   Must be POSIXct or POSIXlt. Requires trip_start to calculate duration.
#'   Duration is calculated as interview_time - trip_start in hours.
#'   On a night design (see `day_start` in [creel_design()]) it is required,
#'   because it places each interview on its night, and it may be given
#'   without `trip_start` or together with `trip_duration`: a recorded
#'   duration (for instance one the angler corrected for a break) is then
#'   used as given, not recomputed from the clock.
#'   When the design calendar carries shift times (`shift_start`,
#'   `shift_end`), an interview timed more than 15 minutes outside every
#'   worked shift of its day gives a warning,
#'   `creel_warning_interview_outside_shift` (GH #426). It is kept: interviews
#'   only have to come from the same stratum as the counts, so this is fine
#'   when interviews are sampled separately. Check that they cover the hours
#'   effort was counted, since a catch rate from other hours does not describe
#'   them if fishing changes through the day.
#' @param n_counted Tidy selector for the count of all anglers observed at the
#'   site during the sampling period (required for bus-route designs, ignored
#'   for other designs). Values must be non-negative integers. Must satisfy
#'   n_counted >= n_interviewed.
#' @param n_interviewed Tidy selector for the count of anglers actually
#'   interviewed at the site (required for bus-route designs, ignored for
#'   other designs). Values of 0 are valid (no anglers came off the water).
#' @param angler_type Tidy selector for angler type column (optional, default
#'   NULL). Use bare column names (e.g., `angler_type = angler_type`). Common
#'   values are "bank" and "boat". Values are not validated; downstream summary
#'   functions use this field. Use exactly "bank" and "boat" for those types:
#'   [mean_party_size()] and `derive_angler_count(by_type = TRUE)` match them.
#'   A coded source can declare its codes with [creel_schema()] `value_maps`.
#' @param angler_method Tidy selector for angler method column (optional, default
#'   NULL). Use bare column names (e.g., `angler_method = method_code`). Records
#'   the fishing technique employed (e.g., "fly", "spin", "bait").
#' @param species_sought Tidy selector for species sought column (optional, default
#'   NULL). Use bare column names (e.g., `species_sought = target_species`).
#'   Records the species the angler was targeting during the interview.
#' @param n_anglers Number of anglers in the party. Either a bare column name
#'   (e.g. \code{n_anglers = party_size}) or a single positive number stating a
#'   constant party size (e.g. \code{n_anglers = 1} when every interview is one
#'   angler). A number, written out or held in a variable, is read as a party
#'   size, **not** as a tidyselect column position, so \code{n_anglers = 1}
#'   means one angler per party rather than "column 1"; a variable holding a
#'   column name selects that column. Values must be positive and finite; missing and
#'   non-integer values warn.
#'
#'   When omitted, effort is left un-normalised and a \code{cli_warn()} message
#'   states the assumption. In that case the rate estimators return quantities
#'   per *party*-hour, and the product totals warn when they multiply one by
#'   count-derived angler-hours. Pass \code{n_anglers = 1} to state that the
#'   interviews really are one angler each; that is a declaration, not a default,
#'   and it silences the warning.
#' @param refused Tidy selector for the refused interview flag column (optional,
#'   default NULL). Use bare column names (e.g., `refused = refused_flag`).
#'   Values must be logical (TRUE/FALSE) or coercible to it (0/1 included); an
#'   `NA` flag stops `add_interviews()`, since whether that party refused is
#'   unknown. A refused party's catch and
#'   effort are unknown, not zero, so refused interviews are set aside: no rate
#'   or total uses them, their rows in [add_catch()], [add_lengths()] and
#'   [add_ages()] data are dropped with a count, and [summarize_refusals()]
#'   still counts them. Not yet supported on bus-route and ice designs, where a
#'   refused party is counted but not interviewed.
#' @param date_col Character name of date column in interviews (default NULL,
#'   which uses the design's date_col). Specify explicitly if interview data
#'   uses a different date column name than the design calendar.
#' @param interview_type Character: "access" (complete trips at access point)
#'   or "roving" (incomplete trips during fishing). Default is "access". When
#'   set to "roving", estimation functions automatically default to using all
#'   interviews (complete + incomplete) via the mean-of-ratios (MOR) estimator
#'   rather than restricting to complete trips. Override the auto-routing by
#'   passing \code{use_trips} or \code{estimator} explicitly.
#' @param missing_trip_status What to do with interviews whose trip status is
#'   `NA`. `"refuse"` (default) stops and names them: without a status an
#'   interview belongs to neither the complete- nor the incomplete-trip
#'   estimator. `"exclude"` sets them aside with a message, keeps them in
#'   `design$excluded_interviews`, and drops their rows from later
#'   [add_catch()], [add_lengths()] and [add_ages()] data. Excluding treats the
#'   missing statuses as unrelated to catch. Not yet supported on bus-route and
#'   ice designs (GH #561).
#' @param allow_invalid Logical flag for validation behavior. If FALSE (default),
#'   validation failures abort with detailed error messages. If TRUE, validation
#'   failures generate warnings and attach interviews anyway (use with caution).
#'
#' @return A new creel_design object (list) with components:
#'   \item{calendar}{Original calendar data frame}
#'   \item{date_col}{Character name of date column}
#'   \item{strata_cols}{Character vector of strata column names}
#'   \item{site_col}{Character name of site column, or NULL}
#'   \item{design_type}{Character design type}
#'   \item{counts}{Count data frame (if previously attached, or NULL)}
#'   \item{interviews}{The interview data frame (newly attached)}
#'   \item{catch_col}{Character name of catch column}
#'   \item{effort_col}{Character name of effort column}
#'   \item{harvest_col}{Character name of harvest column, or NULL}
#'   \item{trip_status_col}{Character name of trip status column}
#'   \item{trip_duration_col}{Character name of trip duration column, or NULL}
#'   \item{trip_start_col}{Character name of trip start time column, or NULL}
#'   \item{interview_time_col}{Character name of interview time column, or NULL}
#'   \item{interview_type}{Character interview type}
#'   \item{interview_survey}{Internal survey.design2 object (newly constructed)}
#'   \item{validation}{creel_validation object with Tier 1 results}
#'   \item{refused_interviews}{Interviews set aside as refused (`refused =`),
#'     or NULL}
#'   \item{excluded_interviews}{Interviews set aside for having no trip status
#'     (`missing_trip_status = "exclude"`), or NULL}
#'
#' @section Immutability:
#' add_interviews() follows functional programming patterns and returns a new
#' creel_design object. The original design object is not modified. This
#' prevents accidental data loss and makes the workflow explicit:
#' `design2 <- add_interviews(design, interviews, ...)` not `add_interviews(design, interviews, ...)`
#'
#' @section Validation:
#' add_interviews() performs Tier 1 validation:
#' - Interview data schema (Date column, numeric columns) via validate_interview_schema()
#' - Design column presence (date_col exists in interview data)
#' - No NA values in date column
#' - Interview dates exist in design calendar
#' - Interview dates fall on days the calendar marks as worked, when it marks
#'   them (a `p_period`, `period_id` or `sampled` column, as
#'   `generate_schedule(include_all = TRUE)` writes): an interview on a day the
#'   schedule did not draw is refused with class
#'   `creel_error_interview_unsampled_day`
#' - Catch and effort columns exist and are numeric
#' - Harvest column exists and is numeric (if provided)
#' - Harvest <= catch consistency (if harvest provided)
#' - Trip status valid ("complete" or "incomplete", case-insensitive)
#' - Trip status has no NA values
#' - Trip duration/time inputs are mutually exclusive (error if both provided)
#' - Trip duration is positive, >= 1 minute, warns if > 48 hours
#' - Trip start + interview_time are POSIXct/POSIXlt, calculate valid duration
#' - Interview survey construction (catches stratification issues)
#'
#' @section Calendar Integration:
#' Interview dates are automatically linked to the design calendar via date
#' matching. Strata from the calendar are inherited by the interview data,
#' enabling stratified estimation of catch rates.
#'
#' @examples
#' # Preferred workflow: standardize interview rows before attachment
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design <- creel_design(calendar, date = date, strata = day_type)
#'
#' raw_interviews <- data.frame(
#'   survey_date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   catch_total = c(5, 3, 7, 2),
#'   hours_fished = c(2.0, 2.5, 3.0, 1.5),
#'   trip_status = c("complete", "complete", "incomplete", "complete"),
#'   trip_duration = c(2.0, 2.5, 1.5, 1.5),
#'   interview_id = 1:4
#' )
#'
#' interviews_ready <- prep_interviews_trips(
#'   raw_interviews,
#'   date = survey_date,
#'   interview_uid = interview_id,
#'   effort_hours = hours_fished,
#'   trip_status = trip_status,
#'   trip_duration = trip_duration,
#'   catch_total = catch_total
#' )
#'
#' design_with_interviews <- add_interviews(
#'   design, interviews_ready,
#'   catch = catch_total,
#'   effort = effort_hours,
#'   trip_status = trip_status,
#'   trip_duration = trip_duration
#' )
#' print(design_with_interviews)
#'
#' # Compatibility path: direct attachment with harvest column and timestamps
#' interviews2 <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   catch_total = c(5, 3, 7, 2),
#'   catch_kept = c(2, 1, 5, 2),
#'   hours_fished = c(2.0, 2.5, 3.0, 1.5),
#'   trip_status = c("complete", "incomplete", "complete", "complete"),
#'   trip_start = as.POSIXct(c(
#'     "2024-06-01 08:00", "2024-06-02 09:00",
#'     "2024-06-03 07:00", "2024-06-04 10:00"
#'   )),
#'   interview_time = as.POSIXct(c(
#'     "2024-06-01 10:00", "2024-06-02 11:30",
#'     "2024-06-03 10:00", "2024-06-04 11:30"
#'   ))
#' )
#'
#' design2 <- add_interviews(
#'   design, interviews2,
#'   catch = catch_total,
#'   effort = hours_fished,
#'   harvest = catch_kept,
#'   trip_status = trip_status,
#'   trip_start = trip_start,
#'   interview_time = interview_time
#' )
#'
#' @family "Survey Design"
#' @export
add_interviews <- function(
  design,
  interviews,
  catch,
  effort,
  harvest = NULL,
  trip_status,
  trip_duration = NULL,
  trip_start = NULL,
  interview_time = NULL,
  n_counted = NULL,
  n_interviewed = NULL,
  angler_type = NULL,
  angler_method = NULL,
  species_sought = NULL,
  n_anglers = 1L,
  refused = NULL,
  date_col = NULL,
  interview_type = c("access", "roving"),
  allow_invalid = FALSE,
  missing_trip_status = c("refuse", "exclude")
) {
  interviews <- ungroup_input(interviews) # GH #441
  refuse_nonsyntactic_names(interviews, "interviews")
  step_supplied <- supplied_arg_names(match.call(), c("design", "interviews")) # nolint: object_usage_linter
  step_interviews <- interviews
  # Capture missing status before any default resolution
  n_anglers_missing <- missing(n_anglers)

  # Validate design is creel_design
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Check interviews not already attached
  if (!is.null(design$interviews)) {
    creel_abort(c(
      "Interviews already attached to design.",
      "x" = "The design object already has interview data in the {.field $interviews} slot.",
      "i" = "Create a new design with {.fn creel_design} to attach different interviews.",
      "i" = "Use immutable workflow: {.code design2 <- add_interviews(design, interviews, ...)}"
    ))
  }

  # Validate interview data schema (Date column, numeric column)
  validate_interview_schema(interviews) # nolint: object_usage_linter

  # Guard: validate section values against registered sections (SEC-01)
  if (!is.null(design[["sections"]]) && !is.null(design[["section_col"]])) {
    check_sections_registered(
      interviews, design[["sections"]], design[["section_col"]],
      what = "Interview data",
      hint = "Check for typos or register the section with {.fn add_sections}."
    )
  }

  # Resolve tidy selectors
  catch_col <- resolve_single_col(
    rlang::enquo(catch),
    interviews,
    "catch",
    rlang::caller_env()
  )

  effort_col <- resolve_single_col(
    rlang::enquo(effort),
    interviews,
    "effort",
    rlang::caller_env()
  )

  # Resolve harvest column (optional)
  harvest_col <- NULL
  harvest_quo <- rlang::enquo(harvest)
  if (!rlang::quo_is_null(harvest_quo)) {
    harvest_col <- resolve_single_col(
      harvest_quo,
      interviews,
      "harvest",
      rlang::caller_env()
    )
  }

  # Resolve trip_status column (required)
  trip_status_col <- resolve_single_col(
    rlang::enquo(trip_status),
    interviews,
    "trip_status",
    rlang::caller_env()
  )

  # Resolve trip duration input method
  trip_duration_col <- NULL
  # Whether the duration column below is one this function computed, as opposed
  # to one the caller supplied. The name alone cannot answer that: a caller may
  # supply a column of their own literally named ".trip_duration_hrs" (GH #259
  # shows dot-named user columns are real), and treating theirs as internal
  # would refuse it as a grouping variable.
  trip_duration_derived <- FALSE
  trip_start_col <- NULL
  interview_time_col <- NULL

  trip_duration_quo <- rlang::enquo(trip_duration)
  trip_start_quo <- rlang::enquo(trip_start)
  interview_time_quo <- rlang::enquo(interview_time)

  if (!rlang::quo_is_null(trip_duration_quo)) {
    trip_duration_col <- resolve_single_col(
      trip_duration_quo,
      interviews,
      "trip_duration",
      rlang::caller_env()
    )
  }

  if (!rlang::quo_is_null(trip_start_quo)) {
    trip_start_col <- resolve_single_col(
      trip_start_quo,
      interviews,
      "trip_start",
      rlang::caller_env()
    )
  }

  if (!rlang::quo_is_null(interview_time_quo)) {
    interview_time_col <- resolve_single_col(
      interview_time_quo,
      interviews,
      "interview_time",
      rlang::caller_env()
    )
  }

  # Resolve n_counted column (optional; required for bus_route)
  n_counted_col <- NULL
  n_counted_quo <- rlang::enquo(n_counted)
  if (!rlang::quo_is_null(n_counted_quo)) {
    n_counted_col <- resolve_single_col(
      n_counted_quo,
      interviews,
      "n_counted",
      rlang::caller_env()
    )
  }

  # Resolve n_interviewed column (optional; required for bus_route)
  n_interviewed_col <- NULL
  n_interviewed_quo <- rlang::enquo(n_interviewed)
  if (!rlang::quo_is_null(n_interviewed_quo)) {
    n_interviewed_col <- resolve_single_col(
      n_interviewed_quo,
      interviews,
      "n_interviewed",
      rlang::caller_env()
    )
  }

  # Resolve angler_type column (optional)
  angler_type_col <- NULL
  angler_type_quo <- rlang::enquo(angler_type)
  if (!rlang::quo_is_null(angler_type_quo)) {
    angler_type_col <- resolve_single_col(
      angler_type_quo,
      interviews,
      "angler_type",
      rlang::caller_env()
    )
  }

  # Resolve angler_method column (optional)
  angler_method_col <- NULL
  angler_method_quo <- rlang::enquo(angler_method)
  if (!rlang::quo_is_null(angler_method_quo)) {
    angler_method_col <- resolve_single_col(
      angler_method_quo,
      interviews,
      "angler_method",
      rlang::caller_env()
    )
  }

  # Resolve species_sought column (optional)
  species_sought_col <- NULL
  species_sought_quo <- rlang::enquo(species_sought)
  if (!rlang::quo_is_null(species_sought_quo)) {
    species_sought_col <- resolve_single_col(
      species_sought_quo,
      interviews,
      "species_sought",
      rlang::caller_env()
    )
  }

  # Resolve n_anglers, which is either a constant party size or a column.
  #
  # A number is a party size, not a tidyselect position. Reading it as a
  # position -- the tidyselect default, and what this did before -- meant
  # `n_anglers = 1L`, the value in this function's own signature, silently
  # selected column 1 and multiplied effort by whatever it held; a variable
  # holding the number still did until GH #471.
  n_anglers_col <- NULL
  n_anglers_const <- NULL
  if (!n_anglers_missing) {
    n_anglers_quo <- rlang::enquo(n_anglers)
    n_anglers_res <- if (rlang::quo_is_null(n_anglers_quo)) {
      list()
    } else {
      resolve_n_anglers(n_anglers_quo, interviews, rlang::caller_env())
    }
    if (!is.null(n_anglers_res$value)) {
      validate_party_size(
        n_anglers_res$value,
        "n_anglers",
        rlang::caller_env(),
        allow_missing = FALSE
      )
      n_anglers_const <- n_anglers_res$value
    } else if (!is.null(n_anglers_res$col)) {
      n_anglers_col <- n_anglers_res$col
      validate_party_size(
        interviews[[n_anglers_col]],
        paste0("n_anglers (column ", n_anglers_col, ")"),
        rlang::caller_env()
      )
    }
  }

  # Resolve refused column (optional)
  refused_col <- NULL
  refused_quo <- rlang::enquo(refused)
  if (!rlang::quo_is_null(refused_quo)) {
    refused_col <- resolve_single_col(
      refused_quo,
      interviews,
      "refused",
      rlang::caller_env()
    )
  }

  # Set date_col (default to design$date_col)
  if (is.null(date_col)) {
    date_col <- design$date_col
  }

  # Captured here, once every argument is resolved and before any is rewritten
  # (trip_duration_col becomes a derived column below), for write_design().
  step_args <- list(
    catch = catch_col, effort = effort_col, harvest = harvest_col, trip_status = trip_status_col,
    trip_duration = trip_duration_col, trip_start = trip_start_col, interview_time = interview_time_col,
    n_counted = n_counted_col, n_interviewed = n_interviewed_col, angler_type = angler_type_col,
    angler_method = angler_method_col, species_sought = species_sought_col,
    n_anglers = if (!is.null(n_anglers_col)) n_anglers_col else n_anglers_const,
    refused = refused_col, date_col = date_col, interview_type = interview_type,
    allow_invalid = allow_invalid, missing_trip_status = missing_trip_status[1]
  )

  # Night design (GH #407): each interview moves to the night it belongs to,
  # by its interview time, before it is checked against or joined to the
  # calendar. The calendar date is kept beside it.
  if (!is.null(design$night)) {
    if ("calendar_date" %in% names(interviews)) {
      creel_abort(
        c(
          "{.arg interviews} already has a {.field calendar_date} column.",
          "i" = "On a night design it is written by {.fn add_interviews}; rename the existing one."
        ),
        class = "creel_error_night_design_unsupported"
      )
    }
    survey_dates <- night_survey_dates( # nolint: object_usage_linter
      interviews[[date_col]],
      if (is.null(interview_time_col)) NULL else interviews[[interview_time_col]],
      design$night, "interview", "interview_time",
      call = rlang::current_env()
    )
    interviews$calendar_date <- interviews[[date_col]]
    interviews[[date_col]] <- survey_dates
  }

  # Match interview_type
  interview_type <- match.arg(interview_type)

  # Refused interviews (GH #557): the party declined, so its catch and effort
  # are unknown, not zero. They are set aside here, before any check reads catch
  # or effort, and kept on the design for the refusal tables. Every estimator
  # reads design$interviews, so none of them sees a refusal.
  refused_rows <- NULL
  if (!is.null(refused_col)) {
    parts <- split_refused_interviews(interviews, refused_col, design)
    interviews <- parts$accepted
    refused_rows <- parts$refused
    # A refusal skips the catch and effort checks, not the date: a refused
    # row with no date or one outside the calendar would vanish from the
    # refusal tables.
    if (nrow(refused_rows) > 0L) {
      if (anyNA(refused_rows[[date_col]])) {
        creel_abort(
          c(
            "{sum(is.na(refused_rows[[date_col]]))} refused interview{?s} {?has/have} no {.field {date_col}}.",
            "i" = "A refusal is counted by date in {.fn summarize_refusals}; record its date."
          ),
          class = "creel_error_refused_no_date"
        )
      }
      check_records_against_calendar(refused_rows, design, date_col, "interview") # GH #449
      check_interviews_worked(refused_rows, design, date_col, "refused interview") # GH #630
    }
  }

  # Interviews with no trip status (GH #561): unknown whether the trip was
  # complete, so neither rate estimator can use them. Refused by default (the
  # trip-metadata check below names them); missing_trip_status = "exclude"
  # sets them aside here, before any check reads catch or effort, and keeps
  # them on the design.
  missing_trip_status <- match.arg(missing_trip_status)
  excluded_rows <- NULL
  if (identical(missing_trip_status, "exclude")) {
    parts <- split_no_trip_status(interviews, trip_status_col, design)
    interviews <- parts$kept
    excluded_rows <- parts$excluded
    if (!is.null(excluded_rows)) {
      check_records_against_calendar(excluded_rows, design, date_col, "interview") # GH #449
      check_interviews_worked(excluded_rows, design, date_col, "excluded interview") # GH #630
    }
  }

  # Validate interviews structure (Tier 1)
  validation <- validate_interviews_tier1(
    interviews,
    design,
    catch_col,
    effort_col,
    harvest_col,
    date_col,
    allow_invalid
  ) # nolint: object_usage_linter
  check_records_against_calendar(interviews, design, date_col, "interview") # GH #449
  check_interviews_worked(interviews, design, date_col) # GH #454

  # Validate trip metadata
  validate_trip_metadata(
    interviews,
    trip_status_col,
    trip_duration_col,
    trip_start_col,
    interview_time_col,
    night = !is.null(design$night)
  ) # nolint: object_usage_linter
  # GH #426: interviews only have to share the stratum with the counts, so an
  # interview outside the drawn shift is not an error. It is worth a look:
  # if catch rates change through the day, a rate from other hours does not
  # describe the hours effort was counted.
  # Interview days declared as a separate draw (GH #628): the counts' shift
  # says nothing about when interviews should have been taken.
  off_shift <- if (!is.null(design$interview_sampled_col)) NULL else shift_window_outside( # nolint: object_usage_linter
    interviews, if (is.null(interview_time_col)) NULL else interviews[[interview_time_col]],
    design, date_col, "interview", "interview_time"
  )
  if (!is.null(off_shift) && length(off_shift$rows) > 0L) {
    n_off <- length(off_shift$rows) # nolint: object_usage_linter
    first <- off_shift$rows[1]
    first_day <- off_shift$key[first]
    creel_warn(
      c(
        "{n_off} of {nrow(interviews)} {cli::qty(n_off)}interview{?s} {?was/were} taken outside the drawn \\
         shift of {?its/their} day (by more than 15 minutes).",
        "i" = "First: {.val {off_shift$label[first]}}; worked that day: \\
               {.val {off_shift$windows[[first_day]]}}.",
        "i" = "Fine if interviews are sampled separately from counts; check that they cover \\
               the hours effort was counted."
      ),
      class = c("creel_warning_interview_outside_shift", "creel_warning")
    )
  }

  # Tier 3: Bus-route specific validation (skip site/circuit checks for ice)
  if (!is.null(design$bus_route) && !identical(design$design_type, "ice")) {
    validate_br_interviews_tier3(
      interviews = interviews,
      design = design,
      n_counted_col = n_counted_col,
      n_interviewed_col = n_interviewed_col
    )
  }

  # Tier 3: Ice-specific validation — n_counted and n_interviewed required
  if (identical(design$design_type, "ice")) {
    validate_ice_interviews_tier3(
      n_counted_col = n_counted_col,
      n_interviewed_col = n_interviewed_col
    )
  }

  # Calculate duration if needed (from trip_start + interview_time)
  if (!is.null(trip_start_col) && !is.null(interview_time_col) && is.null(trip_duration_col)) {
    interviews[[".trip_duration_hrs"]] <- as.numeric(
      difftime(interviews[[interview_time_col]], interviews[[trip_start_col]], units = "hours")
    )
    trip_duration_col <- ".trip_duration_hrs"
    trip_duration_derived <- TRUE
  }

  # Normalize trip_status to lowercase
  interviews[[trip_status_col]] <- tolower(interviews[[trip_status_col]])

  # Join interviews with calendar on date + any shared strata columns.
  # Using only date causes row duplication when multiple sites/strata share a date.
  shared_strata <- intersect(design$strata_cols, colnames(interviews))
  cal_join_by <- c(
    stats::setNames(design$date_col, date_col),
    stats::setNames(shared_strata, shared_strata)
  )
  interviews_joined <- dplyr::left_join(
    interviews,
    interview_day_calendar(design, unname(cal_join_by)),
    by = cal_join_by,
    suffix = c("", "_cal")
  )

  # Bus-route / ice: attach pi_i and compute expansion factor
  if (!is.null(design$bus_route)) {
    br <- design$bus_route
    pi_i_col <- br$pi_i_col

    if (identical(design$design_type, "ice")) {
      # Ice: p_site = 1.0 always; pi_i = p_period (scalar or per-row from sampling frame)
      # If ice has a scalar p_period, assign it uniformly; otherwise join from sampling frame
      if (!is.null(design$ice$p_period_scalar)) {
        interviews_joined[[pi_i_col]] <- design$ice$p_period_scalar
      } else {
        # Ice with a real sampling_frame: join .pi_i by the ice site column
        site_col_ice <- br$site_col
        circuit_col_ice <- br$circuit_col
        sf_lookup_ice <- br$data[, c(site_col_ice, circuit_col_ice, pi_i_col)]
        interviews_joined <- dplyr::left_join(
          interviews_joined,
          sf_lookup_ice,
          by = stats::setNames(
            c(site_col_ice, circuit_col_ice),
            c(site_col_ice, circuit_col_ice)
          )
        )
        unmatched_ice <- is.na(interviews_joined[[pi_i_col]])
        if (any(unmatched_ice)) {
          interviews_joined[[pi_i_col]][unmatched_ice] <- design$ice$p_period_scalar
        }
      }
    } else {
      # Standard bus-route: join pi_i from sampling frame by site + circuit
      site_col <- br$site_col
      circuit_col <- br$circuit_col

      # Extract site/circuit/pi_i lookup from sampling frame
      sf_lookup <- br$data[, c(site_col, circuit_col, pi_i_col)]

      # Join pi_i to interview rows; unmatched rows will have NA in .pi_i
      interviews_joined <- dplyr::left_join(
        interviews_joined,
        sf_lookup,
        by = stats::setNames(
          c(site_col, circuit_col),
          c(site_col, circuit_col)
        )
      )

      # Error if any interview row could not be matched (NA in .pi_i after join)
      unmatched <- is.na(interviews_joined[[pi_i_col]])
      if (any(unmatched)) {
        bad_rows <- interviews_joined[unmatched, c(site_col, circuit_col), drop = FALSE]
        bad_combos <- unique(paste0(bad_rows[[site_col]], " / ", bad_rows[[circuit_col]])) # nolint: object_usage_linter
        creel_abort(c(
          "Interview site+circuit combinations not found in sampling frame:",
          stats::setNames(paste0("{.val ", bad_combos, "}"), rep("x", length(bad_combos))),
          "i" = "Check that interview site and circuit values match the sampling frame exactly.",
          "i" = "Sampling frame has {.val {nrow(br$data)}} site-circuit row{?s}."
        ))
      }
    }

    # Compute expansion factor: n_counted / n_interviewed
    # n_interviewed = 0 treated as NA expansion (zero-interview observation; no expansion defined)
    if (!is.null(n_counted_col) && !is.null(n_interviewed_col)) {
      nc <- interviews_joined[[n_counted_col]]
      ni <- interviews_joined[[n_interviewed_col]]
      interviews_joined[[".expansion"]] <- ifelse(ni == 0L, NA_real_, nc / ni)

      # Warn when n_counted > 0 and n_interviewed = 0 (anglers seen but none interviewed)
      partial_zero <- nc > 0 & ni == 0
      if (any(partial_zero, na.rm = TRUE)) {
        n_partial <- sum(partial_zero, na.rm = TRUE) # nolint: object_usage_linter
        creel_warn(c(
          "!" = "{n_partial} observation{?s} ha{?s/ve} n_counted > 0 but n_interviewed = 0.",
          "i" = "Anglers were counted but none interviewed, so their effort and catch are unknown.",
          "i" = "Expansion factor (.expansion) is NA for these rows; bus-route totals refuse them."
        ),
        class = c("creel_warning_counted_not_interviewed", "creel_warning")
        )
      }
    }
  }

  # Copy design and add interview fields
  new_design <- design
  new_design$interviews <- interviews_joined
  new_design$catch_col <- catch_col
  new_design$effort_col <- effort_col
  new_design$harvest_col <- harvest_col
  new_design$interview_type <- interview_type
  new_design$trip_status_col <- trip_status_col
  new_design$trip_duration_col <- trip_duration_col
  new_design$trip_duration_derived <- trip_duration_derived
  new_design$trip_start_col <- trip_start_col
  new_design$interview_time_col <- interview_time_col
  # The interviews' own date column, which a rate's variance clusters on
  # (GH #661); it need not share the calendar's name.
  new_design$interview_date_col <- date_col

  # Warn -- not inform -- when n_anglers was not explicitly provided. The
  # assumption is a statistical claim about the data, not a note about defaults:
  # every party of two or more makes .angler_effort party-hours while
  # count-derived effort stays angler-hours, so CPUE/HPUE denominators are wrong
  # by the mean party size with no error and a believable number (GH #126).
  if (n_anglers_missing) {
    creel_warn(c(
      "!" = "No {.arg n_anglers} provided \u2014 assuming 1 angler per interview.",
      "i" = paste(
        "Pass {.code n_anglers = <column>} to use actual party sizes",
        "for angler-hour normalization."
      ),
      "i" = paste(
        "If the interviews really are one angler each, pass",
        "{.code n_anglers = 1} to state that and silence this warning."
      )
    ),
    class = c("creel_warning_no_party_size", "creel_warning")
    )
  }

  # Compute angler effort (effort x n_anglers) -- always set for downstream functions
  if (!is.null(n_anglers_col)) {
    new_design$interviews[[".angler_effort"]] <-
      new_design$interviews[[effort_col]] * new_design$interviews[[n_anglers_col]]
  } else if (!is.null(n_anglers_const)) {
    # Constant party size: the caller stated it rather than supplying a column
    new_design$interviews[[".angler_effort"]] <-
      new_design$interviews[[effort_col]] * n_anglers_const
  } else {
    # n_anglers omitted -- angler_effort equals raw effort (party-hours)
    new_design$interviews[[".angler_effort"]] <- new_design$interviews[[effort_col]]
  }
  new_design$angler_effort_col <- ".angler_effort"

  # Record whether .angler_effort was actually normalised by a per-interview
  # party size. Without it, .angler_effort is party-hours while count-derived
  # effort is angler-hours, and no downstream function could previously tell the
  # two apart -- angler_effort_col is ".angler_effort" either way (see the
  # warning in warn_party_hours_product()).
  # A stated constant counts as supplied: "every party is one angler" makes
  # .angler_effort genuine angler-hours, so the product totals must not warn.
  new_design$n_anglers_supplied <- !is.null(n_anglers_col) || !is.null(n_anglers_const)

  # Construct interview survey eagerly
  new_design$interview_survey <- construct_interview_survey(new_design) # nolint: object_usage_linter

  # Store validation results
  new_design$validation <- validation

  # Warn for Tier 2 data quality issues
  warn_tier2_interview_issues(new_design) # nolint: object_usage_linter

  # Trip status summary
  status_table <- table(tolower(new_design$interviews[[trip_status_col]]))
  n_complete <- as.integer(status_table["complete"])
  n_incomplete <- as.integer(status_table["incomplete"])
  if (is.na(n_complete)) {
    n_complete <- 0L
  }
  if (is.na(n_incomplete)) {
    n_incomplete <- 0L
  }
  n_total <- n_complete + n_incomplete
  pct_complete <- round(100 * n_complete / n_total, 0) # nolint: object_usage_linter
  pct_incomplete <- round(100 * n_incomplete / n_total, 0) # nolint: object_usage_linter
  cli::cli_inform(c(
    # nolint: line_length_linter
    "i" = "Added {n_total} interview{?s}: {n_complete} complete ({pct_complete}%), {n_incomplete} incomplete ({pct_incomplete}%)" # nolint: line_length_linter
  ))

  # Store bus-route enumeration column names
  new_design$n_counted_col <- n_counted_col
  new_design$n_interviewed_col <- n_interviewed_col

  # Store extended interview fields
  new_design$angler_type_col <- angler_type_col
  new_design$angler_method_col <- angler_method_col
  new_design$species_sought_col <- species_sought_col
  new_design$n_anglers_col <- n_anglers_col
  new_design$refused_col <- refused_col
  new_design$refused_interviews <- refused_rows
  new_design$excluded_interviews <- excluded_rows

  # Preserve class
  class(new_design) <- "creel_design"
  check_design_columns(new_design) # GH #594

  record_step( # nolint: object_usage_linter
    new_design, "add_interviews", step_args, step_supplied, "interviews", step_interviews
  )
}

#' Format a creel_design object
#'
#' @param x A creel_design object
#' @param ... Additional arguments (ignored)
#'
#' @return A character vector with the formatted output
#'
#' @export
format.creel_design <- function(x, ...) {
  cli::cli_format_method({
    cli::cli_h1("Creel Survey Design")
    cli::cli_text("Type: {.val {x$design_type}}")
    cli::cli_text("Date column: {.field {x$date_col}}")
    cli::cli_text("Strata: {.field {paste(x$strata_cols, collapse = ', ')}}")
    if (!is.null(x$site_col)) {
      cli::cli_text("Site column: {.field {x$site_col}}")
    }
    # The night convention decides each record's day, stratum and season
    # membership, so it is shown wherever the design is (GH #407).
    if (!is.null(x$night)) {
      cli::cli_text(
        "Night creel: survey days start {x$night$day_start}; nights dated by start \\
         (before midnight); time zone {.val {x$night$tz}}"
      )
    }

    n_days <- nrow(x$calendar) # nolint: object_usage_linter
    date_range <- range(x$calendar[[x$date_col]]) # nolint: object_usage_linter
    cli::cli_text("Calendar: {.val {n_days}} day{?s} ({date_range[1]} to {date_range[2]})")

    # Strata summary
    for (col in x$strata_cols) {
      levels <- unique(x$calendar[[col]]) # nolint: object_usage_linter
      cli::cli_text("  {.field {col}}: {.val {length(levels)}} level{?s}")
    }

    has_counts <- !is.null(x$counts) # nolint: object_usage_linter
    has_survey <- !is.null(x$survey) # nolint: object_usage_linter
    if (has_counts) {
      n_counts <- nrow(x$counts) # nolint: object_usage_linter
      psu_col <- x$psu_col # nolint: object_usage_linter
      cli::cli_text("Counts: {.val {n_counts}} observation{?s}")
      cli::cli_text("  PSU column: {.field {psu_col}}")
      # Printed unconditionally, both of them. The count column's invisibility
      # is much of why the bank-angler omission survived, and a table whose
      # party-size carriers were dropped by an ordinary select() is
      # indistinguishable from one that never had them -- so the only place the
      # loss can still be surfaced is here, where the user can act on it (#124).
      if (!is.null(x$count_col)) {
        cli::cli_text("  Count column: {.field {x$count_col}}")
      }
      party_size_display <- if (is.null(x$expansion)) { # nolint: object_usage_linter
        "not carried"
      } else {
        n_groups <- length(unique(x$counts[[x$expansion$group_col]])) # nolint: object_usage_linter
        cli::format_inline("carried ({n_groups} group{?s})")
      }
      cli::cli_text("  Party-size term: {party_size_display}")
      if (!is.null(x$count_time_col)) {
        cli::cli_text("  Count time column: {.field {x$count_time_col}}")
      }
      if (!is.null(x$p_period)) {
        # The probability daily effort was expanded by, so the shift design is
        # visible in every printed design (GH #368).
        p_period_display <- if (isTRUE(attr(x$p_period, "from_schedule"))) { # nolint: object_usage_linter
          "from the schedule (calendar column `p_period`)"
        } else if (is.character(x$p_period)) {
          paste0("column `", x$p_period, "`")
        } else {
          format(x$p_period)
        }
        cli::cli_text("  Period selection probability: {p_period_display}")
      }
      if (!is.null(x$count_type)) {
        cli::cli_text("  Count type: {.val {x$count_type}}")
      }
      if (!is.null(x$circuit_time)) {
        cli::cli_text("  Circuit time (\u03c4): {x$circuit_time} hours")
      }
      if (has_survey) {
        survey_class <- class(x$survey)[1] # nolint: object_usage_linter
        cli::cli_text("  Survey: {.cls {survey_class}} (constructed)")
      }
    } else {
      cli::cli_text("Counts: {.val none}")
    }

    has_interviews <- !is.null(x$interviews) # nolint: object_usage_linter
    if (has_interviews) {
      n_interviews <- nrow(x$interviews) # nolint: object_usage_linter
      interview_type <- x$interview_type # nolint: object_usage_linter
      catch_col <- x$catch_col # nolint: object_usage_linter
      effort_col <- x$effort_col # nolint: object_usage_linter
      cli::cli_text("Interviews: {.val {n_interviews}} observation{?s}")
      cli::cli_text("  Type: {.val {interview_type}}")
      cli::cli_text("  Catch: {.field {catch_col}}")
      cli::cli_text("  Effort: {.field {effort_col}}")
      if (!is.null(x$harvest_col)) {
        harvest_col <- x$harvest_col # nolint: object_usage_linter
        cli::cli_text("  Harvest: {.field {harvest_col}}")
      }
      if (!is.null(x$trip_status_col)) {
        trip_status_col <- x$trip_status_col # nolint: object_usage_linter
        status_table <- table(tolower(x$interviews[[trip_status_col]])) # nolint: object_usage_linter
        n_complete <- as.integer(status_table["complete"]) # nolint: object_usage_linter
        n_incomplete <- as.integer(status_table["incomplete"]) # nolint: object_usage_linter
        if (is.na(n_complete)) {
          n_complete <- 0L
        }
        if (is.na(n_incomplete)) {
          n_incomplete <- 0L
        }
        cli::cli_text("  Trip status: {n_complete} complete, {n_incomplete} incomplete")
      }
      if (!is.null(x$angler_type_col)) {
        angler_type_col <- x$angler_type_col # nolint: object_usage_linter
        cli::cli_text("  Angler type: {.field {angler_type_col}}")
      }
      if (!is.null(x$angler_method_col)) {
        angler_method_col <- x$angler_method_col # nolint: object_usage_linter
        cli::cli_text("  Angler method: {.field {angler_method_col}}")
      }
      if (!is.null(x$species_sought_col)) {
        species_sought_col <- x$species_sought_col # nolint: object_usage_linter
        cli::cli_text("  Species sought: {.field {species_sought_col}}")
      }
      if (!is.null(x$n_anglers_col)) {
        n_anglers_col <- x$n_anglers_col # nolint: object_usage_linter
        cli::cli_text("  Party size: {.field {n_anglers_col}}")
      }
      if (!is.null(x$refused_col)) {
        refused_col <- x$refused_col # nolint: object_usage_linter
        cli::cli_text("  Refused: {.field {refused_col}}")
      }
      if (!is.null(x$interview_survey)) {
        interview_survey_class <- class(x$interview_survey)[1] # nolint: object_usage_linter
        cli::cli_text("  Survey: {.cls {interview_survey_class}} (constructed)")
      }
    } else {
      cli::cli_text("Interviews: {.val none}")
    }

    # Catch Data section
    has_catch <- !is.null(x[["catch"]]) # nolint: object_usage_linter
    if (has_catch) {
      n_catch_rows <- nrow(x$catch) # nolint: object_usage_linter
      n_catch_species <- length(unique(x$catch[[x$catch_species_col]])) # nolint: object_usage_linter
      type_counts <- table(x$catch[[x$catch_type_col]])
      type_parts <- paste0(names(type_counts), ": ", as.integer(type_counts)) # nolint: object_usage_linter
      cli::cli_text(
        "Catch Data: {.val {n_catch_rows}} row{?s}, {.val {n_catch_species}} species"
      )
      cli::cli_text("  {paste(type_parts, collapse = ', ')}")
    }

    # Length Data section
    has_lengths <- !is.null(x[["lengths"]]) # nolint: object_usage_linter
    if (has_lengths) {
      n_length_rows <- nrow(x[["lengths"]]) # nolint: object_usage_linter
      n_length_species <- length(unique(x[["lengths"]][[x$lengths_species_col]])) # nolint: object_usage_linter
      harvest_len_rows <- x[["lengths"]][x[["lengths"]][[x$lengths_type_col]] == "harvest", ]
      release_len_rows <- x[["lengths"]][x[["lengths"]][[x$lengths_type_col]] == "release", ]
      n_harvest <- nrow(harvest_len_rows) # nolint: object_usage_linter
      n_release <- nrow(release_len_rows) # nolint: object_usage_linter
      numeric_lengths <- suppressWarnings(as.numeric(harvest_len_rows[[x$lengths_length_col]]))
      rel_fmt <- if (!is.null(x$lengths_release_format)) x$lengths_release_format else "individual"
      if (rel_fmt == "individual" && nrow(release_len_rows) > 0) {
        rel_lengths <- suppressWarnings(as.numeric(release_len_rows[[x$lengths_length_col]]))
        numeric_lengths <- c(numeric_lengths, rel_lengths[!is.na(rel_lengths)])
      }
      len_min <- min(numeric_lengths, na.rm = TRUE) # nolint: object_usage_linter
      len_max <- max(numeric_lengths, na.rm = TRUE) # nolint: object_usage_linter
      cli::cli_text(
        "Length Data: {.val {n_length_rows}} row{?s}, {.val {n_length_species}} species, length: {len_min}\u2013{len_max} mm" # nolint: line_length_linter
      )
      cli::cli_text("  harvest: {n_harvest} individual")
      if (n_release > 0) {
        cli::cli_text("  release: {n_release} {rel_fmt}")
      } else {
        cli::cli_text("  release: none")
      }
    }

    # Sections block
    has_sections <- !is.null(x[["sections"]]) # nolint: object_usage_linter
    if (has_sections) {
      n_sections <- nrow(x[["sections"]]) # nolint: object_usage_linter
      sec_col <- x[["section_col"]] # nolint: object_usage_linter
      sec_names <- x[["sections"]][[sec_col]] # nolint: object_usage_linter
      cli::cli_text("Sections: {.val {n_sections}} registered")
      for (i in seq_len(n_sections)) {
        nm <- sec_names[i] # nolint: object_usage_linter
        meta_parts <- character(0)
        if (!is.null(x[["section_area_col"]])) {
          area_val <- x[["sections"]][[x[["section_area_col"]]]][i] # nolint: object_usage_linter
          meta_parts <- c(meta_parts, paste0(round(area_val, 1), " ha"))
        }
        if (!is.null(x[["section_shoreline_col"]])) {
          sl_val <- x[["sections"]][[x[["section_shoreline_col"]]]][i] # nolint: object_usage_linter
          meta_parts <- c(meta_parts, paste0(round(sl_val, 1), " km shoreline"))
        }
        if (!is.null(x[["section_description_col"]])) {
          desc_val <- x[["sections"]][[x[["section_description_col"]]]][i] # nolint: object_usage_linter
          meta_parts <- c(meta_parts, desc_val)
        }
        if (length(meta_parts) > 0) {
          meta_str <- paste(meta_parts, collapse = ", ") # nolint: object_usage_linter
          cli::cli_text("  {.field {nm}} ({meta_str})")
        } else {
          cli::cli_text("  {.field {nm}}")
        }
      }
    } else {
      cli::cli_text("Sections: {.val none}")
    }

    # Bus-Route section
    if (!is.null(x$ice)) {
      cli::cli_h2("Ice Fishing Design")
      cli::cli_text("Effort type: {.field {x$ice$effort_type}}")
      if (!is.null(x$ice$p_period_scalar)) {
        cli::cli_text("p_period (global): {.val {x$ice$p_period_scalar}}")
      } else {
        cli::cli_text("p_period column: {.field {x$ice$p_period_col}}")
      }
    }

    if (!is.null(x$camera)) {
      cli::cli_h2("Camera Survey Design")
      cli::cli_text("Camera mode: {.val {x$camera$camera_mode}}")
    }

    if (!is.null(x$aerial)) {
      cli::cli_h2("Aerial Survey Design")
      cli::cli_text("Hours open (h_open): {.field {x$aerial$h_open}}")
      if (identical(x$aerial$visibility_declared, "none")) {
        # Printed rather than omitted: an opt-out is a stated modelling claim,
        # and it is the reason the reported SE will be NA.
        cli::cli_text("Visibility correction: {.val none} (declared; SE is {.val NA})")
      } else if (!is.null(x$aerial$visibility_correction)) {
        cli::cli_text("Visibility correction: {.field {x$aerial$visibility_correction}}")
        if (!is.null(x$aerial$visibility_se)) {
          cli::cli_text("Visibility SE: {.field {x$aerial$visibility_se}}")
        }
      }
      if (identical(x$aerial$angler_ratio_declared, "none")) {
        cli::cli_text("Angler-to-people ratio: {.val none} (declared; SE is {.val NA})")
      } else if (!is.null(x$aerial$angler_ratio)) {
        cli::cli_text("Angler-to-people ratio: {.field {x$aerial$angler_ratio}}")
        if (!is.null(x$aerial$angler_ratio_se)) {
          cli::cli_text("Angler ratio SE: {.field {x$aerial$angler_ratio_se}}")
        }
      }
    }

    if (!is.null(x$bus_route) && !identical(x$design_type, "ice")) {
      br <- x$bus_route$data
      site_col <- x$bus_route$site_col # nolint: object_usage_linter
      circ_col <- x$bus_route$circuit_col # nolint: object_usage_linter
      ps_col <- x$bus_route$p_site_col # nolint: object_usage_linter
      pp_col <- x$bus_route$p_period_col # nolint: object_usage_linter
      pi_col <- x$bus_route$pi_i_col # nolint: object_usage_linter
      n_sites <- length(unique(br[[site_col]])) # nolint: object_usage_linter
      n_circs <- length(unique(br[[circ_col]])) # nolint: object_usage_linter
      cli::cli_h2("Bus-Route Design")
      cli::cli_text("Sites: {.val {n_sites}}, Circuits: {.val {n_circs}}")
      cli::cli_text("Sampling probabilities (pi_i = p_site * p_period):")
      # Display table rows — site | circuit | p_site | p_period | pi_i
      # Show at most 10 rows to avoid overwhelming output; indicate truncation
      max_rows <- min(nrow(br), 10L)
      for (i in seq_len(max_rows)) {
        site_val <- br[[site_col]][i] # nolint: object_usage_linter
        circ_val <- br[[circ_col]][i] # nolint: object_usage_linter
        ps_val <- round(br[[ps_col]][i], 4) # nolint: object_usage_linter
        pp_val <- round(br[[pp_col]][i], 4) # nolint: object_usage_linter
        pi_val <- round(br[[pi_col]][i], 4) # nolint: object_usage_linter
        cli::cli_text(
          "  {.field {site_val}} [{circ_val}]: p_site={ps_val}, p_period={pp_val}, pi_i={pi_val}"
        )
      }
      if (nrow(br) > 10L) {
        remaining <- nrow(br) - 10L # nolint: object_usage_linter
        cli::cli_text("  ... and {remaining} more row{?s}")
      }

      # Enumeration Counts section (only if interviews are attached with counts)
      if (!is.null(x$interviews) && !is.null(x$n_counted_col) && !is.null(x$n_interviewed_col)) {
        nc_col <- x$n_counted_col
        ni_col <- x$n_interviewed_col
        site_col_br <- x$bus_route$site_col
        circ_col_br <- x$bus_route$circuit_col
        ivw <- x$interviews

        cli::cli_h2("Enumeration Counts")
        cli::cli_text(
          "(n_counted observed, n_interviewed interviewed, expansion = n_counted/n_interviewed)"
        )

        # Summarize by site + circuit: sum n_counted, sum n_interviewed
        grp_keys <- c(site_col_br, circ_col_br)
        agg_nc <- stats::aggregate(
          ivw[[nc_col]],
          by = ivw[grp_keys],
          FUN = sum,
          na.rm = TRUE
        )
        agg_ni <- stats::aggregate(
          ivw[[ni_col]],
          by = ivw[grp_keys],
          FUN = sum,
          na.rm = TRUE
        )
        names(agg_nc)[length(agg_nc)] <- "nc_sum"
        names(agg_ni)[length(agg_ni)] <- "ni_sum"
        enum_summary <- merge(agg_nc, agg_ni, by = grp_keys)
        enum_summary$expansion <- ifelse(
          enum_summary$ni_sum == 0,
          NA_real_,
          enum_summary$nc_sum / enum_summary$ni_sum
        )

        max_rows_enum <- min(nrow(enum_summary), 10L)
        for (i in seq_len(max_rows_enum)) {
          sv <- enum_summary[[site_col_br]][i] # nolint: object_usage_linter
          cv <- enum_summary[[circ_col_br]][i] # nolint: object_usage_linter
          nc <- enum_summary$nc_sum[i] # nolint: object_usage_linter
          ni <- enum_summary$ni_sum[i] # nolint: object_usage_linter
          exp_val <- if (is.na(enum_summary$expansion[i])) {
            # nolint: object_usage_linter
            "NA (0 interviewed)"
          } else {
            round(enum_summary$expansion[i], 2)
          }
          cli::cli_text(
            "  {.field {sv}} [{cv}]: counted={nc}, interviewed={ni}, expansion={exp_val}"
          )
        }
        if (nrow(enum_summary) > 10L) {
          remaining_enum <- nrow(enum_summary) - 10L # nolint: object_usage_linter
          cli::cli_text("  ... and {remaining_enum} more row{?s}")
        }
      }
    }
  })
}

#' Print a creel_design object
#'
#' @param x A creel_design object
#' @param ... Additional arguments passed to [format.creel_design()]
#'
#' @return Invisibly returns the input object
#'
#' @export
print.creel_design <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

#' Extract the sampling frame from a bus-route creel design
#'
#' @description
#' Returns the sampling frame data frame stored in a bus-route `creel_design`
#' object. The data frame contains the user's original columns plus a
#' precomputed `.pi_i` column (pi_i = p_site * p_period). Aborts with an
#' informative error for non-bus-route designs.
#'
#' @param design A `creel_design` object with `design_type = "bus_route"`.
#'
#' @return A data frame: the `sampling_frame` as stored in the design, with
#'   the addition of a `.pi_i` column and (if circuit was omitted) a
#'   `.circuit` column.
#'
#' @examples
#' sf <- data.frame(
#'   site     = c("A", "B", "C"),
#'   p_site   = c(0.3, 0.4, 0.3),
#'   p_period = 0.5
#' )
#' calendar <- data.frame(
#'   date     = as.Date("2024-06-01"),
#'   day_type = "weekday"
#' )
#' design <- creel_design(calendar,
#'   date = date,
#'   strata = day_type,
#'   survey_type = "bus_route",
#'   sampling_frame = sf,
#'   site = site,
#'   p_site = p_site,
#'   p_period = p_period
#' )
#' get_sampling_frame(design)
#'
#' @family "Bus-Route Helpers"
#' @export
get_sampling_frame <- function(design) {
  if (!inherits(design, "creel_design")) {
    creel_abort(
      c(
        "{.arg design} must be a {.cls creel_design} object.",
        "x" = "{.arg design} is {.cls {class(design)[1]}}.",
        "i" = "Create a design with {.fn creel_design}."
      ),
      class = "creel_error_invalid_input"
    )
  }
  if (is.null(design$bus_route)) {
    creel_abort(
      c(
        "{.fn get_sampling_frame} is only available for bus-route designs.",
        "x" = "This design has {.field design_type} = {.val {design$design_type}}.",
        "i" = "Create a bus-route design with {.code creel_design(..., survey_type = 'bus_route')}."
      ),
      class = "creel_error_invalid_input"
    )
  }
  design$bus_route$data
}

#' Get inclusion probabilities from a bus-route design
#'
#' Returns the computed inclusion probabilities
#' (\eqn{\pi_i = p_{\text{site}} \times p_{\text{period}}}) for each
#' site-circuit combination in a bus-route creel design. The inclusion
#' probability represents the two-stage sampling probability: the probability
#' that a particular site is visited during a particular sampling period,
#' combining both the site selection probability within the circuit and the
#' circuit (period) selection probability.
#'
#' @param design A [creel_design()] object created with
#'   `survey_type = "bus_route"`.
#'
#' @return A data frame with three columns: the site identifier column, the
#'   circuit identifier column, and `.pi_i` (the computed inclusion
#'   probability \eqn{\pi_i = p_{\text{site}} \times p_{\text{period}}} for
#'   each site-circuit unit). Column names for site and circuit match the
#'   resolved column names from the original sampling frame (or `.circuit`
#'   for designs without an explicit circuit column).
#'
#' @references
#' Jones, C. M., & Pollock, K. H. (2012). Recreational angler survey methods:
#' estimation of effort, harvest, and released catch. In A. V. Zale,
#' D. L. Parrish, & T. M. Sutton (Eds.), *Fisheries Techniques* (3rd ed.,
#' pp. 883--919). American Fisheries Society. \eqn{\pi_i} as used in
#' Eq. 19.4 and 19.5.
#'
#' @seealso [creel_design()], [get_sampling_frame()]
#'
#' @examples
#' sf <- data.frame(
#'   site = c("A", "B", "C"),
#'   p_site = c(0.3, 0.4, 0.3),
#'   p_period = rep(0.5, 3),
#'   stringsAsFactors = FALSE
#' )
#' cal <- data.frame(
#'   date = as.Date("2024-06-01"),
#'   day_type = "weekday",
#'   stringsAsFactors = FALSE
#' )
#' design <- creel_design(cal,
#'   date = date, strata = day_type,
#'   survey_type = "bus_route", sampling_frame = sf,
#'   site = site, p_site = p_site, p_period = p_period
#' )
#' get_inclusion_probs(design)
#'
#' @family "Bus-Route Helpers"
#' @export
get_inclusion_probs <- function(design) {
  if (!inherits(design, "creel_design")) {
    creel_abort(
      c(
        "{.arg design} must be a {.cls creel_design} object.",
        "x" = "{.arg design} is {.cls {class(design)[1]}}.",
        "i" = "Create a design with {.fn creel_design}."
      ),
      class = "creel_error_invalid_input"
    )
  }
  if (is.null(design$bus_route)) {
    creel_abort(
      c(
        "{.fn get_inclusion_probs} is only available for bus-route designs.",
        "x" = "This design has {.field design_type} = {.val {design$design_type}}.",
        "i" = "Create a bus-route design with {.code creel_design(..., survey_type = 'bus_route')}."
      ),
      class = "creel_error_invalid_input"
    )
  }
  br <- design$bus_route
  br$data[, c(br$site_col, br$circuit_col, br$pi_i_col)]
}

#' Get enumeration counts from a bus-route creel design with interviews
#'
#' @description
#' Returns the enumeration count data (observed and interviewed angler counts,
#' and the expansion factor) for each interview record in a bus-route
#' \code{creel_design} with interviews attached via \code{\link{add_interviews}}.
#'
#' The expansion factor \eqn{n\_counted / n\_interviewed} accounts for anglers
#' present at a site who were not interviewed. It is used during bus-route
#' effort and harvest estimation (Jones & Pollock (2012) Eq. 19.4 and 19.5).
#'
#' @param design A \code{creel_design} object with \code{design_type = "bus_route"}
#'   and interview data attached via \code{\link{add_interviews}}.
#'
#' @return A data frame with the site identifier column, the circuit identifier
#'   column, \code{n_counted} (resolved column name), \code{n_interviewed}
#'   (resolved column name), and \code{.expansion} (n_counted / n_interviewed,
#'   NA when n_interviewed = 0).
#'
#' @references
#' Jones, C. M., & Pollock, K. H. (2012). Recreational angler survey methods:
#' estimation of effort, harvest, and released catch. In A. V. Zale, D. L. Parrish,
#' & T. M. Sutton (Eds.), \emph{Fisheries Techniques} (3rd ed., pp. 883--919).
#' American Fisheries Society. Enumeration expansion factor used in Eq. 19.4
#' and 19.5 for bus-route effort and harvest estimation.
#'
#' @seealso [creel_design()], [add_interviews()], [get_sampling_frame()],
#'   [get_inclusion_probs()]
#'
#' @examples
#' cal <- data.frame(
#'   date = as.Date(c("2024-06-03", "2024-06-04", "2024-06-05", "2024-06-06")),
#'   day_type = "weekday"
#' )
#' sf <- data.frame(
#'   site = c("A", "B"),
#'   circuit = c("am", "am"),
#'   p_site = c(0.6, 0.4),
#'   p_period = rep(0.5, 2)
#' )
#' design_br <- creel_design(
#'   cal,
#'   date = date, strata = day_type,
#'   survey_type = "bus_route", sampling_frame = sf,
#'   site = site, circuit = circuit,
#'   p_site = p_site, p_period = p_period
#' )
#' interviews <- data.frame(
#'   date = as.Date(c("2024-06-03", "2024-06-04")),
#'   site = c("A", "B"), circuit = c("am", "am"),
#'   catch_total = c(3L, 2L), hours_fished = c(2.0, 1.5),
#'   trip_status = c("complete", "complete"),
#'   trip_duration = c(2.0, 1.5),
#'   n_counted = c(5L, 4L), n_interviewed = c(3L, 2L)
#' )
#' design2 <- add_interviews(
#'   design_br, interviews,
#'   catch = catch_total, effort = hours_fished,
#'   trip_status = trip_status, trip_duration = trip_duration,
#'   n_counted = n_counted, n_interviewed = n_interviewed
#' )
#' get_enumeration_counts(design2)
#'
#' @family "Bus-Route Helpers"
#' @export
get_enumeration_counts <- function(design) {
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }
  if (is.null(design$bus_route)) {
    creel_abort(c(
      "{.fn get_enumeration_counts} is only available for bus-route designs.",
      "x" = "This design has {.field design_type} = {.val {design$design_type}}.",
      "i" = "Create a bus-route design with {.code creel_design(..., survey_type = 'bus_route')}."
    ))
  }
  if (is.null(design$interviews)) {
    hint_msg <- "Call {.fn add_interviews} with {.arg n_counted}" # nolint: object_usage_linter
    creel_abort(c(
      "{.fn get_enumeration_counts} requires interview data.",
      "x" = "No interviews found in design.",
      "i" = "{hint_msg} and {.arg n_interviewed} before accessing enumeration counts."
    ))
  }
  if (is.null(design$n_counted_col) || is.null(design$n_interviewed_col)) {
    creel_abort(c(
      "{.fn get_enumeration_counts} requires enumeration columns.",
      "x" = "Interviews were attached without {.arg n_counted} or {.arg n_interviewed}.",
      "i" = "Re-attach interviews using {.fn add_interviews} with {.arg n_counted} and {.arg n_interviewed} specified."
    ))
  }

  br <- design$bus_route
  site_col <- br$site_col
  circuit_col <- br$circuit_col
  nc_col <- design$n_counted_col
  ni_col <- design$n_interviewed_col

  design$interviews[, c(site_col, circuit_col, nc_col, ni_col, ".expansion")]
}

#' Summarize a creel_design object
#'
#' @param object A creel_design object
#' @param ... Additional arguments passed to [print.creel_design()]
#'
#' @return Invisibly returns the input object
#'
#' @keywords internal
#' @export
summary.creel_design <- function(object, ...) {
  print(object, ...)
  invisible(object)
}

#' Summarize trip metadata for interview data
#'
#' Provides a diagnostic summary of trip completion status and duration
#' statistics for interview data attached to a creel design. Useful for
#' inspecting data quality before estimation.
#'
#' @param design A creel_design object with interviews attached via
#'   [add_interviews()].
#'
#' @return A list (class "creel_trip_summary") with components:
#'   \describe{
#'     \item{n_total}{Total number of interviews}
#'     \item{n_complete}{Number of complete trip interviews}
#'     \item{n_incomplete}{Number of incomplete trip interviews}
#'     \item{pct_complete}{Percentage of complete trips}
#'     \item{pct_incomplete}{Percentage of incomplete trips}
#'     \item{duration_stats}{Data frame with duration statistics by trip
#'       status, or `NULL` when the interviews carry no trip duration (neither
#'       `trip_duration` nor `trip_start` + `interview_time` was given to
#'       [add_interviews()])}
#'   }
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total,
#'   effort = hours_fished,
#'   harvest = catch_kept,
#'   trip_status = trip_status,
#'   trip_duration = trip_duration
#' )
#' summary <- summarize_trips(design)
#' print(summary)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_trips <- function(design) {
  # Validate design is creel_design
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Validate interviews are attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Validate trip metadata exists
  if (is.null(design$trip_status_col)) {
    creel_abort(c(
      "No trip metadata found.",
      "x" = "Did you provide {.arg trip_status} in {.fn add_interviews}?"
    ))
  }

  # Extract trip metadata
  trip_status <- design$interviews[[design$trip_status_col]]
  # A trip duration is optional in add_interviews() (neither `trip_duration` nor
  # `trip_start` + `interview_time` given), so the column may not exist. Reading
  # it with `[[NULL]]` crashed in base R's get1index (GH #372). The counts do not
  # need it; the duration statistics are reported as not recorded, never as 0.
  has_duration <- !is.null(design$trip_duration_col)
  trip_duration <- if (has_duration) design$interviews[[design$trip_duration_col]] else NULL

  # Compute counts
  status_table <- table(trip_status)
  n_complete <- as.integer(status_table["complete"])
  n_incomplete <- as.integer(status_table["incomplete"])
  if (is.na(n_complete)) {
    n_complete <- 0L
  }
  if (is.na(n_incomplete)) {
    n_incomplete <- 0L
  }
  n_total <- n_complete + n_incomplete

  # Compute percentages
  pct_complete <- round(100 * n_complete / n_total, 1)
  pct_incomplete <- round(100 * n_incomplete / n_total, 1)

  # Compute duration statistics by trip status
  duration_stats <- data.frame(
    status = character(),
    n = integer(),
    min = numeric(),
    median = numeric(),
    mean = numeric(),
    max = numeric(),
    sd = numeric(),
    stringsAsFactors = FALSE
  )

  for (status_val in c("complete", "incomplete")) {
    status_mask <- trip_status == status_val
    if (has_duration && sum(status_mask) > 0) {
      durations <- trip_duration[status_mask]
      duration_stats <- rbind(
        duration_stats,
        data.frame(
          status = status_val,
          n = sum(status_mask),
          min = round(min(durations, na.rm = TRUE), 2),
          median = round(stats::median(durations, na.rm = TRUE), 2),
          mean = round(mean(durations, na.rm = TRUE), 2),
          max = round(max(durations, na.rm = TRUE), 2),
          sd = round(stats::sd(durations, na.rm = TRUE), 2),
          stringsAsFactors = FALSE
        )
      )
    }
  }

  # Return list with class
  result <- list(
    n_total = n_total,
    n_complete = n_complete,
    n_incomplete = n_incomplete,
    pct_complete = pct_complete,
    pct_incomplete = pct_incomplete,
    duration_stats = if (has_duration) duration_stats else NULL
  )
  class(result) <- "creel_trip_summary"
  result
}

#' @export
format.creel_trip_summary <- function(x, ...) {
  lines <- character()
  lines <- c(lines, cli::format_inline("Trip Status Summary"))
  lines <- c(lines, cli::format_inline(""))
  lines <- c(lines, cli::format_inline("Total interviews: {x$n_total}"))
  lines <- c(lines, cli::format_inline("  Complete:   {x$n_complete} ({x$pct_complete}%)"))
  lines <- c(lines, cli::format_inline("  Incomplete: {x$n_incomplete} ({x$pct_incomplete}%)"))
  lines <- c(lines, cli::format_inline(""))
  if (is.null(x$duration_stats)) {
    return(c(lines, cli::format_inline("Duration: not recorded (no trip duration given to {.fn add_interviews}).")))
  }
  lines <- c(lines, cli::format_inline("Duration (hours) by status:"))
  # Format duration_stats table
  for (i in seq_len(nrow(x$duration_stats))) {
    row <- x$duration_stats[i, ] # nolint: object_usage_linter
    lines <- c(
      lines,
      cli::format_inline(
        "  {row$status}: min={row$min}, median={row$median}, mean={row$mean}, max={row$max}"
      )
    )
  }
  lines
}

#' @export
print.creel_trip_summary <- function(x, ...) {
  writeLines(format(x, ...))
  invisible(x)
}

#' Validate bus-route interview data structure (Tier 3)
#'
#' Internal validator for bus-route-specific requirements in interview data.
#' Checks that enumeration columns are provided, that interview data has the
#' join key columns (site and circuit), and that n_counted >= n_interviewed
#' for all rows. These are Tier 3 checks - bus-route specific, fire
#' immediately at add_interviews() time.
#'
#' @param interviews Data frame containing interview data
#' @param design A creel_design object with bus_route slot populated
#' @param n_counted_col Character name of n_counted column, or NULL
#' @param n_interviewed_col Character name of n_interviewed column, or NULL
#'
#' @return invisible(NULL) on success; aborts on validation failure
#'
#' @keywords internal
#' @noRd
validate_br_interviews_tier3 <- function(interviews, design, n_counted_col, n_interviewed_col) {
  collection <- checkmate::makeAssertCollection()
  br <- design$bus_route
  site_col <- br$site_col
  circuit_col <- br$circuit_col

  # Check 1: n_counted and n_interviewed must both be provided for bus-route
  if (is.null(n_counted_col)) {
    collection$push(
      paste0(
        "n_counted is required for bus-route designs. ",
        "Specify the column containing the count of all observed anglers."
      )
    )
  }
  if (is.null(n_interviewed_col)) {
    collection$push(
      paste0(
        "n_interviewed is required for bus-route designs. ",
        "Specify the column containing the count of anglers interviewed."
      )
    )
  }

  # Check 2: site join key must exist in interview data
  if (!site_col %in% names(interviews)) {
    collection$push(sprintf(
      "Interview data missing site column '%s' required for probability join.",
      site_col
    ))
  }

  # Check 3: circuit join key must exist in interview data
  if (!circuit_col %in% names(interviews)) {
    collection$push(sprintf(
      "Interview data missing circuit column '%s' required for probability join.",
      circuit_col
    ))
  }

  if (!collection$isEmpty()) {
    msgs <- collection$getMessages() # nolint: object_usage_linter
    creel_abort(c(
      "Bus-route interview validation failed (Tier 3):",
      stats::setNames(paste0("{.var ", msgs, "}"), rep("x", length(msgs))),
      "i" = "Bus-route designs require enumeration counts and join key columns."
    ))
  }

  # Check 4: n_counted >= n_interviewed for all rows (only if both cols exist)
  if (!is.null(n_counted_col) && !is.null(n_interviewed_col)) {
    nc <- interviews[[n_counted_col]]
    ni <- interviews[[n_interviewed_col]]

    # Check both are numeric/integer
    if (!is.numeric(nc)) {
      creel_abort(c(
        "n_counted column must be numeric.",
        "x" = "Column {.field {n_counted_col}} is {.cls {class(nc)[1]}}."
      ))
    }
    if (!is.numeric(ni)) {
      creel_abort(c(
        "n_interviewed column must be numeric.",
        "x" = "Column {.field {n_interviewed_col}} is {.cls {class(ni)[1]}}."
      ))
    }

    # Check no negative values
    n_neg_counted <- sum(nc < 0, na.rm = TRUE)
    if (n_neg_counted > 0) {
      creel_abort(c(
        "n_counted contains negative values.",
        "x" = "{n_neg_counted} row{?s} ha{?s/ve} n_counted < 0.",
        "i" = "Count of observed anglers must be non-negative."
      ))
    }
    n_neg_interviewed <- sum(ni < 0, na.rm = TRUE)
    if (n_neg_interviewed > 0) {
      creel_abort(c(
        "n_interviewed contains negative values.",
        "x" = "{n_neg_interviewed} row{?s} ha{?s/ve} n_interviewed < 0.",
        "i" = "Count of interviewed anglers must be non-negative."
      ))
    }

    # Check n_counted >= n_interviewed (ignore NA rows)
    valid_rows <- !is.na(nc) & !is.na(ni)
    violations <- sum(nc[valid_rows] < ni[valid_rows])
    if (violations > 0) {
      creel_abort(c(
        "n_counted must be >= n_interviewed for all rows.",
        "x" = "{violations} row{?s} ha{?s/ve} n_counted < n_interviewed.",
        "i" = "Cannot interview more anglers than were counted at the site.",
        "i" = "The expansion factor (n_counted / n_interviewed) must be >= 1."
      ))
    }
  }

  invisible(NULL)
}


#' Validate interview data for ice designs (Tier 3)
#'
#' Checks that n_counted and n_interviewed columns are both provided for an
#' ice design. Site/circuit join-key checks are skipped (ice has no sampling
#' frame join requirement).
#'
#' @param n_counted_col Character name of n_counted column, or NULL
#' @param n_interviewed_col Character name of n_interviewed column, or NULL
#'
#' @return invisible(NULL) on success; aborts on validation failure
#'
#' @keywords internal
#' @noRd
validate_ice_interviews_tier3 <- function(n_counted_col, n_interviewed_col) {
  collection <- checkmate::makeAssertCollection()

  if (is.null(n_counted_col)) {
    collection$push(
      paste0(
        "n_counted is required for ice designs. ",
        "Specify the column containing the count of all observed anglers."
      )
    )
  }
  if (is.null(n_interviewed_col)) {
    collection$push(
      paste0(
        "n_interviewed is required for ice designs. ",
        "Specify the column containing the count of anglers interviewed."
      )
    )
  }

  if (!collection$isEmpty()) {
    msgs <- collection$getMessages() # nolint: object_usage_linter
    creel_abort(c(
      "Ice design interview validation failed (Tier 3):",
      stats::setNames(paste0("{.var ", msgs, "}"), rep("x", length(msgs))),
      "i" = "Ice designs require enumeration counts to compute the expansion factor."
    ))
  }

  invisible(NULL)
}


#' Attach species-level catch data to a creel design
#'
#' Attaches a long-format data frame of species-level catch data to a
#' \code{creel_design} object. Each row in \code{data} represents a
#' species-catch-type combination for a single interview. Data is
#' validated at attach time and stored on the design for use by downstream
#' summary and estimation functions.
#'
#' @param design A \code{creel_design} object created by \code{\link{creel_design}}.
#' @param data A data frame in long format: one row per species per catch type per interview.
#' @param catch_uid <\link[tidyselect]{tidyselect}> Column in \code{data}
#'   holding the INTERVIEW id each catch row belongs to (the catch-side join
#'   key), not a per-row catch id. It repeats when an interview has several
#'   catch rows.
#' @param interview_uid <\link[tidyselect]{tidyselect}> Column in
#'   \code{design$interviews} containing the matching interview IDs.
#' @param species <\link[tidyselect]{tidyselect}> Column in \code{data} containing
#'   species names or codes.
#' @param count <\link[tidyselect]{tidyselect}> Column in \code{data} containing
#'   fish counts (non-negative integer or numeric).
#' @param catch_type <\link[tidyselect]{tidyselect}> Column in \code{data} containing
#'   catch fate: one of \code{"caught"}, \code{"harvested"}, or \code{"released"}.
#'   Values are normalized to lowercase before validation.
#'
#' @details
#' \strong{Catch type model:} Each species-interview row carries one of three
#' catch types. \code{"caught"} is the total; \code{"harvested"} and
#' \code{"released"} are subsets. A \code{"caught"} row is optional — when
#' absent, total catch is inferred as \code{harvested + released}. When a
#' \code{"caught"} row is present, \code{caught >= harvested + released} is
#' enforced (CATCH-04).
#'
#' \strong{Interview ID validation:} Every interview ID appearing in \code{data}
#' must appear in \code{design$interviews[[interview_uid]]}. Interviews with no
#' catch rows are valid (anglers who caught nothing need not appear in catch
#' data).
#'
#' \strong{Counts must be known (CATCH-07):} \code{count} may not contain
#' \code{NA}. A \emph{missing row} carries a definite meaning here — none of
#' that disposition, or, for a \code{"caught"} row, derive the total from
#' \code{harvested + released} — so a row that is present but carries an
#' unknown count is silently read as that same definite thing rather than as an
#' unknown. Fill the missing counts, or drop those rows; note that dropping
#' states something, since a dropped \code{"caught"} row changes how the total
#' is derived rather than setting it to zero. Aborts with class
#' \code{creel_error_na_catch_count}.
#'
#' \strong{Species must be known:} \code{species} may not contain \code{NA}.
#' Species groupings enumerate the species present, so a fish with no species
#' would count in the all-species totals and in no species' total, and the
#' species rows would not add up. Give those rows a label such as
#' \code{"unidentified"} (reported as its own species) or drop them. Aborts
#' with class \code{creel_error_na_catch_species} (GH #588).
#'
#' \strong{Immutability:} Returns a new \code{creel_design} — the input is not
#' modified. Calling \code{add_catch()} on a design that already has
#' \code{$catch} is an error.
#'
#' @return A new \code{creel_design} object with \code{$catch} and associated
#'   \code{$catch_*_col} fields attached.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_catch)
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, trip_duration = trip_duration
#' )
#' design <- add_catch(design, example_catch,
#'   catch_uid = interview_id,
#'   interview_uid = interview_id,
#'   species = species,
#'   count = count,
#'   catch_type = catch_type
#' )
#' print(design)
#'
#' @family "Survey Design"
#' @export
add_catch <- function(design, data, catch_uid, interview_uid, species, count, catch_type) {
  data <- ungroup_input(data) # GH #441
  refuse_nonsyntactic_names(data, "data")
  step_supplied <- supplied_arg_names(match.call(), c("design", "data")) # nolint: object_usage_linter
  step_data <- data
  # Guard: must be a creel_design
  if (!inherits(design, "creel_design")) {
    creel_abort(
      "{.arg design} must be a {.cls creel_design} object."
    )
  }

  # Guard: immutability — catch already attached
  # Use [[ for exact matching (avoids partial match of $catch against $catch_col etc.)
  if (!is.null(design[["catch"]])) {
    creel_abort(c(
      "This design already has catch data attached.",
      "i" = "Use immutable workflow: {.code design2 <- add_catch(design, data, ...)}"
    ))
  }

  # Guard: interviews must exist before catch
  if (is.null(design$interviews)) {
    creel_abort(c(
      "Interviews must be attached before catch data.",
      "i" = "Call {.fn add_interviews} first, then {.fn add_catch}."
    ))
  }

  # Resolve tidy selectors
  catch_uid_col <- resolve_single_col(
    rlang::enquo(catch_uid),
    data,
    "catch_uid",
    rlang::caller_env()
  )
  interview_uid_col <- resolve_single_col(
    rlang::enquo(interview_uid),
    design$interviews,
    "interview_uid",
    rlang::caller_env()
  )
  data <- drop_refused_records(data, catch_uid_col, design, interview_uid_col, "catch") # GH #557
  species_col <- resolve_single_col(
    rlang::enquo(species),
    data,
    "species",
    rlang::caller_env()
  )
  count_col <- resolve_single_col(
    rlang::enquo(count),
    data,
    "count",
    rlang::caller_env()
  )
  catch_type_col <- resolve_single_col(
    rlang::enquo(catch_type),
    data,
    "catch_type",
    rlang::caller_env()
  )

  # Normalize catch_type to lowercase
  data[[catch_type_col]] <- tolower(data[[catch_type_col]])

  # Validate catch_type values
  valid_types <- c("caught", "harvested", "released")
  bad_types <- setdiff(unique(data[[catch_type_col]]), valid_types)
  if (length(bad_types) > 0) {
    creel_abort(c(
      "Invalid {.field catch_type} value{?s}: {.val {bad_types}}",
      "i" = "Accepted values: {.val {valid_types}}"
    ))
  }

  # Refuse an unknown count (CATCH-07, GH #324).
  #
  # `add_catch()` documents that an angler who caught none of a species need not
  # appear in the table at all, so a MISSING ROW carries a definite meaning:
  # none of that disposition, or -- for a `caught` row -- derive the total from
  # harvested + released. Either way the meaning is definite, so a row PRESENT
  # with an unknown count is silently read as that same definite thing, and
  # nothing downstream could tell the two apart: the
  # summaries left-join the catch table onto the interviews and fill the join
  # miss with zero, which swallowed the NA with it. Changing one harvested count
  # from 5 to NA moved `summarize_hws_rates()` from 0.2332 to 0.16829 -- the
  # same number a genuine zero produces, byte for byte, with no error and no
  # warning.
  #
  # Refused here rather than repaired downstream, for the same reason #322
  # refuses an NA `within_day_var`: the consumers' reading of a join miss is
  # correct exactly when the table carries no unknowns, so this is the one place
  # that can make it true. It also removes two accidents in CATCH-04 below --
  # an unknown harvested count was zeroed by the `sub_total` fill and so passed
  # the check, while an unknown caught count made `caught_total < sub_total`
  # evaluate to NA, and `combined[NA, ]` yields a PHANTOM all-NA row that
  # aborted naming the pair {.val NA/NA}.
  bad_counts <- which(is.na(data[[count_col]]))
  if (length(bad_counts) > 0L) {
    bad_pairs <- unique(paste0( # nolint: object_usage_linter
      data[[catch_uid_col]][bad_counts], "/", data[[species_col]][bad_counts]
    ))
    creel_abort(
      c(
        "{.field {count_col}} has missing values.",
        "x" = "{.val {NA}} in {length(bad_counts)} catch row{?s}
               ({cli::qty(length(bad_pairs))}pair{?s} {.val {bad_pairs}}).",
        "i" = "An unknown count is not a zero one. An ABSENT row carries a
               definite meaning here, so a row PRESENT with an unknown count
               is silently read as that same definite meaning.",
        "i" = "Fill the missing counts, or drop those rows -- but note that
               dropping states something. A dropped {.val harvested} or
               {.val released} row means none of that disposition; a dropped
               {.val caught} row makes total catch derive from harvested +
               released instead."
      ),
      class = "creel_error_na_catch_count",
      call = rlang::caller_env()
    )
  }

  # Refuse an unknown species (GH #588). Every species grouping enumerates
  # species with sort(unique()), which drops NA, so these fish entered the
  # all-species totals and no species row: the species totals stopped adding up
  # to the total, with no error and no warning. Which species they were is the
  # user's to resolve, not the package's to drop.
  bad_species <- which(is.na(data[[species_col]]))
  if (length(bad_species) > 0L) {
    bad_ids <- unique(data[[catch_uid_col]][bad_species]) # nolint: object_usage_linter
    creel_abort(
      c(
        "{.field {species_col}} has missing values.",
        "x" = "{.val {NA}} in {length(bad_species)} catch row{?s}
               ({cli::qty(length(bad_ids))}interview{?s} {.val {bad_ids}}).",
        "i" = "A fish of unknown species would count in the all-species
               totals and in no species' total.",
        "i" = "Give those rows a label such as {.val unidentified}, which is
               then reported as its own species, or drop them on purpose."
      ),
      class = "creel_error_na_catch_species",
      call = rlang::caller_env()
    )
  }


  # Both sides of the join are normalised to character before anything compares
  # them. A uid is a label, and a join key whose type depends on the backend it
  # came from does not reliably join -- see as_uid_character() (GH #345).
  data[[catch_uid_col]] <- as_uid_character(data[[catch_uid_col]])
  design$interviews[[interview_uid_col]] <-
    as_uid_character(design$interviews[[interview_uid_col]])

  # Validate interview ID join (CATCH-02)
  catch_ids <- unique(data[[catch_uid_col]])
  interview_ids <- design$interviews[[interview_uid_col]]
  unmatched <- setdiff(catch_ids, interview_ids)
  if (length(unmatched) > 0) {
    abort_unmatched_uid(unmatched, data[[catch_uid_col]], "catch_uid", catch_uid_col, "catch")
  }

  # Validate caught >= harvested + released per species-interview (CATCH-04)
  caught_rows <- data[data[[catch_type_col]] == "caught", ]
  if (nrow(caught_rows) > 0) {
    sub_rows <- data[data[[catch_type_col]] %in% c("harvested", "released"), ]
    if (nrow(sub_rows) > 0) {
      sub_keys <- list(uid = sub_rows[[catch_uid_col]], species = sub_rows[[species_col]])
      sub_agg <- stats::aggregate(sub_rows[[count_col]], by = sub_keys, FUN = sum)
      names(sub_agg)[3] <- "sub_total"
      # Number of distinct disposition types recorded per pair, used below to
      # tell a full partition apart from partial recording.
      sub_types <- stats::aggregate(
        sub_rows[[catch_type_col]],
        by = sub_keys,
        FUN = function(x) length(unique(x))
      )
      names(sub_types)[3] <- "n_types"
      sub_agg <- merge(sub_agg, sub_types, by = c("uid", "species"))
    } else {
      sub_agg <- data.frame(
        uid = character(0), species = character(0),
        sub_total = numeric(0), n_types = integer(0)
      )
    }
    caught_agg <- stats::aggregate(
      caught_rows[[count_col]],
      by = list(uid = caught_rows[[catch_uid_col]], species = caught_rows[[species_col]]),
      FUN = sum
    )
    names(caught_agg)[3] <- "caught_total"
    combined <- merge(caught_agg, sub_agg, by = c("uid", "species"), all.x = TRUE)
    # Recorded before the NA fill: TRUE only where both harvested and released
    # were recorded, i.e. a full partition was attempted.
    full_partition <- !is.na(combined$n_types) & combined$n_types == 2L
    combined$sub_total[is.na(combined$sub_total)] <- 0L
    violations <- combined[combined$caught_total < combined$sub_total, ]
    if (nrow(violations) > 0) {
      bad_pairs <- paste0(violations$uid, "/", violations$species) # nolint: object_usage_linter
      creel_abort(c(
        "Harvest + release exceeds catch for {nrow(violations)} species-interview pair{?s}:",
        stats::setNames(
          paste0("{.val ", bad_pairs, "}"),
          rep("x", length(bad_pairs))
        ),
        "i" = paste0(
          "caught must be >= harvested + released for each species-interview combination."
        )
      ))
    }

    # Advisory: a full partition that under-accounts for catch (CATCH-06).
    # The reverse direction aborts above. Only pairs recording BOTH harvested
    # and released are checked: partial recording (one disposition type, or
    # none) is common and legitimate in real creel data, so warning on it
    # would be noise.
    unreconciled <- combined[full_partition & combined$caught_total > combined$sub_total, ]
    if (nrow(unreconciled) > 0) {
      n_unrec <- nrow(unreconciled) # nolint: object_usage_linter
      unrec_pairs <- paste0(unreconciled$uid, "/", unreconciled$species) # nolint: object_usage_linter
      creel_warn(c(
        "!" = paste0(
          "harvested + released is less than caught for {n_unrec} ",
          "species-interview pair{?s}:"
        ),
        stats::setNames(
          paste0("{.val ", unrec_pairs, "}"),
          rep("*", length(unrec_pairs))
        ),
        "i" = paste0(
          "This is advisory. Fish with no recorded disposition are legitimate, ",
          "but a partition that does not sum to {.val caught} may indicate ",
          "dropped rows."
        ),
        "i" = paste0(
          "{.val caught} rows are the per-species total; {.val harvested} and ",
          "{.val released} partition it. Summing {.field count} across all ",
          "{.field catch_type} values double-counts."
        )
      ),
      class = c("creel_warning_catch_unreconciled", "creel_warning")
      )
    }
  }

  # Consistency check against interview-level catch_col (warning only)
  if (!is.null(design$catch_col) && design$catch_col %in% names(design$interviews)) {
    caught_only <- data[data[[catch_type_col]] == "caught", ]
    if (nrow(caught_only) > 0) {
      totals_from_catch <- stats::aggregate(
        caught_only[[count_col]],
        by = list(uid = caught_only[[catch_uid_col]]),
        FUN = sum
      )
    } else {
      sub_data <- data[data[[catch_type_col]] %in% c("harvested", "released"), ]
      totals_from_catch <- stats::aggregate(
        sub_data[[count_col]],
        by = list(uid = sub_data[[catch_uid_col]]),
        FUN = sum
      )
    }
    names(totals_from_catch)[2] <- "catch_implied"
    intv_totals <- design$interviews[, c(interview_uid_col, design$catch_col), drop = FALSE]
    names(intv_totals) <- c("uid", "catch_intv")
    check <- merge(totals_from_catch, intv_totals, by = "uid", all.x = TRUE)
    diverged <- check[!is.na(check$catch_intv) & check$catch_implied != check$catch_intv, ]
    if (nrow(diverged) > 0) {
      n_div <- nrow(diverged) # nolint: object_usage_linter
      creel_warn(c(
        "!" = paste0(
          "Catch totals in catch data diverge from interview-level ",
          "{.field {design$catch_col}} for {n_div} interview{?s}."
        ),
        "i" = paste0(
          "This is advisory. Real creel data may differ legitimately ",
          "(partial species recording)."
        )
      ),
      class = c("creel_warning_catch_totals_diverge", "creel_warning")
      )
    }
  }

  # Build new design and store (immutable copy)
  new_design <- design
  new_design$catch <- data
  new_design$catch_uid_col <- catch_uid_col
  new_design$catch_interview_uid_col <- interview_uid_col
  new_design$catch_species_col <- species_col
  new_design$catch_count_col <- count_col
  new_design$catch_type_col <- catch_type_col
  class(new_design) <- "creel_design"
  check_design_columns(new_design) # GH #594
  record_step( # nolint: object_usage_linter
    new_design, "add_catch",
    list(catch_uid = catch_uid_col, interview_uid = interview_uid_col, species = species_col,
         count = count_col, catch_type = catch_type_col),
    step_supplied, "catch", step_data
  )
}

#' Attach fish length frequency data to a creel design
#'
#' Attaches a long-format data frame of fish length measurements to a
#' \code{creel_design} object. Supports both individual measurements (harvest)
#' and binned counts (release). Data is validated at attach time and stored
#' on the design for use by downstream summary and estimation functions.
#'
#' @param design A \code{creel_design} object created by \code{\link{creel_design}}.
#' @param data A data frame in long format: one row per fish measurement or
#'   length bin per species per interview.
#' @param length_uid <\link[tidyselect]{tidyselect}> Column in \code{data}
#'   holding the INTERVIEW id each length row belongs to (the length-side join
#'   key), not a per-row id. It repeats when an interview has several length
#'   rows.
#' @param interview_uid <\link[tidyselect]{tidyselect}> Column in
#'   \code{design$interviews} containing the matching interview IDs.
#' @param species <\link[tidyselect]{tidyselect}> Column in \code{data}
#'   containing species names or codes.
#' @param length <\link[tidyselect]{tidyselect}> Column in \code{data}
#'   containing length values. For harvest rows (when
#'   \code{release_format = "individual"}), must be numeric (mm). For release
#'   rows when \code{release_format = "binned"}, may be a character bin label
#'   such as \code{"300-350"}.
#' @param length_type <\link[tidyselect]{tidyselect}> Column in \code{data}
#'   containing the measurement fate: one of \code{"harvest"} or
#'   \code{"release"}. Values are normalized to lowercase before validation.
#' @param count <\link[tidyselect]{tidyselect}> Optional. Column in \code{data}
#'   containing fish counts for binned release rows. Required when
#'   \code{release_format = "binned"} and release rows are present. Harvest
#'   rows should have \code{NA} in this column. Omit (or pass \code{NULL})
#'   when all length data are individual measurements.
#' @param release_format Character scalar: \code{"individual"} (default) or
#'   \code{"binned"}. Controls how release rows are validated and how the
#'   length range is computed for display.
#' @param release_bin_unit Character scalar: the unit of binned release
#'   labels, one of \code{"mm"} (default), \code{"cm"} or \code{"inch"}. Only
#'   used when \code{release_format = "binned"}. Harvest lengths are always mm;
#'   release bins are converted to mm before they are combined with them.
#' @param release_bin_width Optional positive number, in
#'   \code{release_bin_unit}: the width of a bin whose label is a single value
#'   (an inch group such as \code{"12"}). Such a label is read as the bin's
#'   LOWER bound -- \code{"12"} with width 1 is 12.0 to under 13 inches, the
#'   usual inch group for lengths truncated to the inch below. A label of the
#'   form \code{"lower-upper"} carries its own bounds and needs no width. If
#'   your agency rounds to the nearest inch instead, give \code{"lower-upper"}
#'   labels (\code{"11.5-12.5"}).
#'
#' @details
#' \strong{Mixed column type footgun:} The \code{length} column may contain
#' both numeric values (harvest rows) and character bin labels (release rows).
#' R will coerce the entire column to character when mixing types in a
#' \code{data.frame}. \code{add_lengths()} validates harvest row lengths by
#' subsetting to harvest rows first, then attempting \code{as.numeric()}
#' coercion, to avoid errors from the mixed-type column.
#'
#' \strong{Interview ID validation:} Every interview ID appearing in \code{data}
#' must appear in \code{design$interviews[[interview_uid]]}. Interviews with no
#' length rows are valid.
#'
#' \strong{Immutability:} Returns a new \code{creel_design} — the input is not
#' modified. Calling \code{add_lengths()} on a design that already has
#' \code{$lengths} is an error.
#'
#' @return A new \code{creel_design} object with \code{$lengths} and associated
#'   \code{$lengths_*_col} fields attached.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_lengths)
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, trip_duration = trip_duration
#' )
#' design <- add_lengths(design, example_lengths,
#'   length_uid = interview_id,
#'   interview_uid = interview_id,
#'   species = species,
#'   length = length,
#'   length_type = length_type,
#'   count = count,
#'   release_format = "binned"
#' )
#' print(design)
#'
#' @family "Survey Design"
#' @export
add_lengths <- function(
  design,
  data,
  length_uid,
  interview_uid,
  species,
  length,
  length_type,
  count = NULL,
  release_format = "individual",
  release_bin_unit = "mm",
  release_bin_width = NULL
) {
  data <- ungroup_input(data) # GH #441
  refuse_nonsyntactic_names(data, "data")
  step_supplied <- supplied_arg_names(match.call(), c("design", "data")) # nolint: object_usage_linter
  step_data <- data
  # Guard: must be a creel_design
  if (!inherits(design, "creel_design")) {
    creel_abort("{.arg design} must be a {.cls creel_design} object.")
  }

  # Guard: immutability — use [[ to avoid partial matching $lengths_uid_col etc.
  if (!is.null(design[["lengths"]])) {
    creel_abort(c(
      "This design already has length data attached.",
      "i" = "Use immutable workflow: {.code design2 <- add_lengths(design, data, ...)}"
    ))
  }

  # Guard: interviews must exist first
  if (is.null(design$interviews)) {
    creel_abort(c(
      "Interviews must be attached before length data.",
      "i" = "Call {.fn add_interviews} before {.fn add_lengths}."
    ))
  }

  # Validate release_format
  valid_formats <- c("individual", "binned")
  if (!release_format %in% valid_formats) {
    creel_abort(c(
      "Invalid {.arg release_format}: {.val {release_format}}",
      "i" = "Accepted values: {.val {valid_formats}}"
    ))
  }

  # Validate the release bin unit and width (GH #372). Both describe binned
  # release labels only, so they are refused with individual lengths rather
  # than silently ignored. `base::length()` throughout: this function has an
  # argument named `length`, and a bare `length(...)` call here would force
  # that promise and leave enquo(length) below with a function, not a column.
  valid_units <- names(length_unit_to_mm()) # nolint: object_usage_linter
  unit_ok <- is.character(release_bin_unit) && base::length(release_bin_unit) == 1L &&
    release_bin_unit %in% valid_units
  if (!unit_ok) {
    creel_abort(c(
      "Invalid {.arg release_bin_unit}: {.val {release_bin_unit}}",
      "i" = "Accepted values: {.val {valid_units}}"
    ))
  }
  width_ok <- is.null(release_bin_width) ||
    (is.numeric(release_bin_width) && base::length(release_bin_width) == 1L &&
       is.finite(release_bin_width) && release_bin_width > 0)
  if (!width_ok) {
    creel_abort(c(
      "{.arg release_bin_width} must be a single finite positive number.",
      "x" = "Got {.val {release_bin_width}}."
    ))
  }
  if (release_format != "binned" && (release_bin_unit != "mm" || !is.null(release_bin_width))) {
    creel_abort(c(
      "{.arg release_bin_unit} and {.arg release_bin_width} describe binned release lengths.",
      "x" = "{.arg release_format} is {.val {release_format}}.",
      "i" = "Use {.code release_format = \"binned\"}, or drop these arguments."
    ))
  }

  # Resolve tidy selectors
  length_uid_col <- resolve_single_col(
    rlang::enquo(length_uid),
    data,
    "length_uid",
    rlang::caller_env()
  )
  interview_uid_col <- resolve_single_col(
    rlang::enquo(interview_uid),
    design$interviews,
    "interview_uid",
    rlang::caller_env()
  )
  data <- drop_refused_records(data, length_uid_col, design, interview_uid_col, "length") # GH #557
  species_col <- resolve_single_col(
    rlang::enquo(species),
    data,
    "species",
    rlang::caller_env()
  )
  length_col <- resolve_single_col(
    rlang::enquo(length),
    data,
    "length",
    rlang::caller_env()
  )
  type_col <- resolve_single_col(
    rlang::enquo(length_type),
    data,
    "length_type",
    rlang::caller_env()
  )

  # Handle optional count argument — check enexpr BEFORE enquo
  count_supplied <- !is.null(rlang::enexpr(count))
  if (count_supplied) {
    count_col <- resolve_single_col(rlang::enquo(count), data, "count", rlang::caller_env())
  } else {
    count_col <- NULL
  }

  # Normalize length_type to lowercase silently
  data[[type_col]] <- tolower(data[[type_col]])

  # base::length() is qualified everywhere below, and must stay that way: the
  # argument `length` is a promise in this frame, and an unqualified length()
  # call makes R force it while searching for a function of that name. Passing
  # any column not itself named `length` -- length_mm and length_bin, the two
  # names the fetch layer produces -- then aborted with "object not found"
  # before this function did anything. Every example passed `length = length`,
  # which resolves to base::length and hid it (GH #127).
  valid_types <- c("harvest", "release")
  bad_types <- setdiff(unique(data[[type_col]]), valid_types)
  if (base::length(bad_types) > 0) {
    creel_abort(c(
      "Invalid {.field length_type} value{?s}: {.val {bad_types}}",
      "i" = "Accepted values: {.val {valid_types}}"
    ))
  }


  # Both sides of the join are normalised to character before anything compares
  # them. A uid is a label, and a join key whose type depends on the backend it
  # came from does not reliably join -- see as_uid_character() (GH #345).
  data[[length_uid_col]] <- as_uid_character(data[[length_uid_col]])
  design$interviews[[interview_uid_col]] <-
    as_uid_character(design$interviews[[interview_uid_col]])

  # Validate interview ID join (LEN-03)
  length_ids <- unique(data[[length_uid_col]])
  interview_ids <- design$interviews[[interview_uid_col]]
  unmatched <- setdiff(length_ids, interview_ids)
  n_unmatched <- base::length(unmatched)
  if (n_unmatched > 0) {
    abort_unmatched_uid(unmatched, data[[length_uid_col]], "length_uid", length_uid_col, "length")
  }

  # Validate harvest length values (LEN-04) — subset first to avoid mixed-type coercion
  harvest_rows <- data[data[[type_col]] == "harvest", ]
  if (nrow(harvest_rows) > 0) {
    harvest_lengths <- suppressWarnings(as.numeric(harvest_rows[[length_col]]))
    if (any(is.na(harvest_lengths))) {
      creel_abort(c(
        "Harvest {.field length} values must be numeric (mm).",
        "i" = "Non-numeric or NA length found in harvest rows."
      ))
    }
    if (any(harvest_lengths <= 0)) {
      creel_abort(c(
        "Harvest {.field length} values must be positive.",
        "i" = "All harvest lengths must be > 0 mm."
      ))
    }
  }

  # Validate release rows (LEN-04)
  release_rows <- data[data[[type_col]] == "release", ]
  if (nrow(release_rows) > 0 && release_format == "binned") {
    if (is.null(count_col)) {
      creel_abort(c(
        "{.arg count} is required when {.arg release_format} is {.val \"binned\"} and release rows are present.",
        "i" = "Supply the column containing per-bin fish counts."
      ))
    }
    release_counts <- release_rows[[count_col]]
    if (any(is.na(release_counts))) {
      creel_abort(c(
        "Release {.field count} values must not be NA.",
        "i" = "Every release row must have a positive count; non-integer values warn."
      ))
    }
    if (any(as.numeric(release_counts) <= 0)) {
      creel_abort(c(
        "Release {.field count} values must be positive.",
        "i" = "All release row counts must be > 0."
      ))
    }
    # A binned count is a number of fish, so a fractional value is the same
    # category error the party-size validator warns about above. The NA message
    # used to claim "a positive integer count" with no code behind it — finding
    # 26. Warn rather than abort: the party-size precedent treats a fractional
    # count as a wrong-column signal, not as invalid data.
    count_nums <- suppressWarnings(as.numeric(release_counts))
    fractional <- !is.na(count_nums) & count_nums != round(count_nums)
    if (any(fractional)) {
      creel_warn(c(
        "Release {.field count} has {sum(fractional)} non-integer value{?s}.",
        "i" = "Binned release counts are counts of fish; a fractional value suggests a wrong column."
      ),
      class = c("creel_warning_release_count_fractional", "creel_warning")
      )
    }
  }
  if (nrow(release_rows) > 0 && release_format == "individual") {
    release_lengths <- suppressWarnings(as.numeric(release_rows[[length_col]]))
    if (any(is.na(release_lengths))) {
      creel_abort(c(
        "Release {.field length} values must be numeric when {.arg release_format} is {.val \"individual\"}.",
        "i" = "Non-numeric or NA length found in release rows."
      ))
    }
    if (any(release_lengths <= 0)) {
      creel_abort(c(
        "Release {.field length} values must be positive when {.arg release_format} is {.val \"individual\"}.",
        "i" = "All release lengths must be > 0 mm."
      ))
    }
  }

  # Build new design (immutable copy)
  new_design <- design
  new_design$lengths <- data
  new_design$lengths_uid_col <- length_uid_col
  new_design$lengths_interview_uid_col <- interview_uid_col
  new_design$lengths_species_col <- species_col
  new_design$lengths_length_col <- length_col
  new_design$lengths_type_col <- type_col
  new_design$lengths_count_col <- count_col
  new_design$lengths_release_format <- release_format
  new_design$lengths_release_bin_unit <- release_bin_unit
  new_design$lengths_release_bin_width <- release_bin_width
  class(new_design) <- "creel_design"
  check_design_columns(new_design) # GH #594
  record_step( # nolint: object_usage_linter
    new_design, "add_lengths",
    list(length_uid = length_uid_col, interview_uid = interview_uid_col, species = species_col,
         length = length_col, length_type = type_col, count = count_col,
         release_format = release_format, release_bin_unit = release_bin_unit,
         release_bin_width = release_bin_width),
    step_supplied, "lengths", step_data
  )
}

# Age data attachment ----

#' Attach age data to a creel design
#'
#' @description
#' `add_ages()` attaches a data frame of individual fish age records (from
#' scale, fin ray, or otolith samples) to a `creel_design` object.  The age
#' data are linked to interviews via a shared identifier, analogous to
#' [add_lengths()].
#'
#' @param design A `creel_design` object with interviews attached.
#' @param data A data frame of age records. One row per aged fish.
#' @param age_uid Unquoted column in `data` — the column that holds the
#'   interview identifier, linking each age record to its interview (the
#'   foreign key; analogous to `length_uid` in [add_lengths()]), not a
#'   per-fish id. It repeats when an interview has several fish aged.
#' @param interview_uid Unquoted column in `design$interviews` — the interview
#'   identifier column in the design, used as the join target.
#' @param species Unquoted column in `data` — species name or code.
#' @param age Unquoted column in `data` — estimated age (integer or numeric).
#' @param age_type Unquoted column in `data` — fate of the fish:
#'   `"harvest"` or `"release"`.
#'
#' @return A `creel_design` object with age data attached in `design$ages`
#'   and associated column-name slots.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_ages)
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status
#' )
#' design <- add_ages(design, example_ages,
#'   age_uid       = interview_id,
#'   interview_uid = interview_id,
#'   species       = species,
#'   age           = age,
#'   age_type      = age_type
#' )
#' head(design$ages)
#'
#' @seealso [add_lengths()]
#' @export
add_ages <- function(design, data, age_uid, interview_uid, species, age, age_type) {
  data <- ungroup_input(data) # GH #441
  refuse_nonsyntactic_names(data, "data")
  step_supplied <- supplied_arg_names(match.call(), c("design", "data")) # nolint: object_usage_linter
  step_data <- data
  if (!inherits(design, "creel_design")) {
    creel_abort("{.arg design} must be a {.cls creel_design} object.")
  }
  if (!is.null(design[["ages"]])) {
    creel_abort(c(
      "This design already has age data attached.",
      "i" = "Use immutable workflow: {.code design2 <- add_ages(design, data, ...)}"
    ))
  }
  if (is.null(design$interviews)) {
    creel_abort(c(
      "Interviews must be attached before age data.",
      "i" = "Call {.fn add_interviews} before {.fn add_ages}."
    ))
  }

  age_uid_col <- resolve_single_col(
    rlang::enquo(age_uid),
    data,
    "age_uid",
    rlang::caller_env()
  )
  interview_uid_col <- resolve_single_col(
    rlang::enquo(interview_uid),
    design$interviews,
    "interview_uid",
    rlang::caller_env()
  )
  data <- drop_refused_records(data, age_uid_col, design, interview_uid_col, "age") # GH #557
  species_col <- resolve_single_col(
    rlang::enquo(species),
    data,
    "species",
    rlang::caller_env()
  )
  age_col <- resolve_single_col(
    rlang::enquo(age),
    data,
    "age",
    rlang::caller_env()
  )
  type_col <- resolve_single_col(
    rlang::enquo(age_type),
    data,
    "age_type",
    rlang::caller_env()
  )

  data[[type_col]] <- tolower(data[[type_col]])
  valid_types <- c("harvest", "release")
  bad_types <- setdiff(unique(data[[type_col]]), valid_types)
  if (length(bad_types) > 0) {
    creel_abort(c(
      "Invalid {.field age_type} value{?s}: {.val {bad_types}}",
      "i" = "Accepted values: {.val {valid_types}}"
    ))
  }


  # Both sides of the join are normalised to character before anything compares
  # them. A uid is a label, and a join key whose type depends on the backend it
  # came from does not reliably join -- see as_uid_character() (GH #345).
  data[[age_uid_col]] <- as_uid_character(data[[age_uid_col]])
  design$interviews[[interview_uid_col]] <-
    as_uid_character(design$interviews[[interview_uid_col]])

  age_ids <- unique(data[[age_uid_col]])
  interview_ids <- design$interviews[[interview_uid_col]]
  unmatched <- setdiff(age_ids, interview_ids)
  if (length(unmatched) > 0) {
    abort_unmatched_uid(unmatched, data[[age_uid_col]], "age_uid", age_uid_col, "age")
  }

  age_vals <- suppressWarnings(as.numeric(data[[age_col]]))
  if (any(is.na(age_vals))) {
    creel_abort(c(
      "{.field age} values must be numeric.",
      "i" = "Non-numeric or NA age found in age data."
    ))
  }
  if (any(age_vals < 0)) {
    creel_abort(c(
      "{.field age} values must be non-negative.",
      "i" = "Negative age found in age data."
    ))
  }

  new_design <- design
  new_design$ages <- data
  new_design$ages_uid_col <- age_uid_col
  new_design$ages_interview_uid_col <- interview_uid_col
  new_design$ages_species_col <- species_col
  new_design$ages_age_col <- age_col
  new_design$ages_type_col <- type_col
  class(new_design) <- "creel_design"
  check_design_columns(new_design) # GH #594
  record_step( # nolint: object_usage_linter
    new_design, "add_ages",
    list(age_uid = age_uid_col, interview_uid = interview_uid_col, species = species_col,
         age = age_col, age_type = type_col),
    step_supplied, "ages", step_data
  )
}

# Camera preprocessing ----

#' Preprocess camera ingress-egress timestamps to daily effort hours
#'
#' @title Preprocess camera ingress-egress timestamps
#'
#' @description
#' Converts paired ingress and egress POSIXct timestamps into a data frame of
#' daily angler-effort hours, suitable for passing to \code{\link{add_counts}}.
#' Duration for each pair is computed as
#' \code{difftime(egress_col, ingress_col, units = "hours")}. Pairs where
#' egress precedes ingress (negative duration) are flagged with
#' \code{\link[cli]{cli_warn}} and excluded from the daily sum (set to
#' \code{NA}).
#'
#' @param timestamps A data frame containing the ingress-egress records.
#' @param date_col Tidy selector for the date column (Date or POSIXct).
#' @param ingress_col Tidy selector for the ingress timestamp column (POSIXct).
#' @param egress_col Tidy selector for the egress timestamp column (POSIXct).
#'
#' @return A data frame with columns \code{date} and \code{daily_effort_hours}
#'   (one row per unique date, effort hours summed across all valid pairs for
#'   that date).
#'
#' @examples
#' # Camera timestamps: one row per angler arrival/departure pair.
#' ts <- data.frame(
#'   survey_date  = rep(as.Date(c("2024-06-01", "2024-06-02")), each = 2L),
#'   ingress_time = as.POSIXct(
#'     c("2024-06-01 06:00:00", "2024-06-01 09:00:00",
#'       "2024-06-02 07:00:00", "2024-06-02 10:30:00"), tz = "UTC"
#'   ),
#'   egress_time = as.POSIXct(
#'     c("2024-06-01 08:00:00", "2024-06-01 11:00:00",
#'       "2024-06-02 09:00:00", "2024-06-02 13:00:00"), tz = "UTC"
#'   )
#' )
#' preprocess_camera_timestamps(ts, date_col = "survey_date",
#'                              ingress_col = "ingress_time",
#'                              egress_col = "egress_time")
#'
#' @family "Camera Survey"
#' @export
preprocess_camera_timestamps <- function(timestamps, date_col, ingress_col, egress_col) {
  if (!is.data.frame(timestamps)) {
    creel_abort(c(
      "{.arg timestamps} must be a data frame.",
      "x" = "Got {.cls {class(timestamps)[1]}}."
    ))
  }

  date_name <- rlang::as_name(rlang::enquo(date_col))
  ingress_name <- rlang::as_name(rlang::enquo(ingress_col))
  egress_name <- rlang::as_name(rlang::enquo(egress_col))

  missing_cols <- setdiff(
    c(date_name, ingress_name, egress_name),
    names(timestamps)
  )
  if (length(missing_cols) > 0L) {
    creel_abort(c(
      "Required columns not found in {.arg timestamps}.",
      "x" = "Missing: {.field {missing_cols}}."
    ))
  }

  duration_hours <- as.numeric(
    difftime(timestamps[[egress_name]], timestamps[[ingress_name]], units = "hours")
  )

  neg <- !is.na(duration_hours) & duration_hours < 0
  if (any(neg, na.rm = TRUE)) {
    n_neg <- sum(neg) # nolint: object_usage_linter
    creel_warn(c(
      "{n_neg} ingress-egress pair{?s} had negative duration and {?was/were} excluded.",
      "i" = "Negative durations occur when egress precedes ingress.",
      "i" = "Affected rows have been set to {.val NA} and excluded from the daily sum."
    ),
    class = c("creel_warning_camera_negative_duration", "creel_warning")
    )
    duration_hours[neg] <- NA_real_
  }

  agg <- stats::aggregate(
    duration_hours ~ date,
    data = data.frame(
      date = timestamps[[date_name]],
      duration_hours = duration_hours
    ),
    FUN = function(x) sum(x, na.rm = TRUE)
  )
  names(agg) <- c("date", "daily_effort_hours")
  agg
}

#' Report or set aside count rows whose count is NA (GH #561)
#'
#' An NA count is unknown, not zero. Kept (the default), it stays a sampled
#' observation and makes the effort estimate NA -- the same rule camera designs
#' follow (#215), where a missing count is not a deleted row. Excluding it is a
#' different, legitimate analysis, so it is the caller's explicit choice.
#'
#' @return A list: `kept` rows, and `excluded` rows (NULL when none).
#' @keywords internal
#' @noRd
split_na_counts <- function(counts, count_col, date_col, time_col, missing_count, design_type,
                            label_cols = NULL) {
  na <- is.na(counts[[count_col]])
  if (!any(na)) {
    return(list(kept = counts, excluded = NULL))
  }
  where <- format(counts[[date_col]][na])
  if (!is.null(time_col)) where <- paste(where, counts[[time_col]][na])
  # a date and time can repeat across sections and sites, so name those too
  for (lc in intersect(setdiff(label_cols, date_col), names(counts))) {
    where <- paste(where, counts[[lc]][na])
  }
  shown <- utils::head(unique(where), 5) # nolint: object_usage_linter
  more <- if (length(unique(where)) > 5) ", ..." else "" # nolint: object_usage_linter
  n_na <- sum(na) # nolint: object_usage_linter
  if (identical(missing_count, "exclude")) {
    creel_inform(c(
      "i" = "Excluded {n_na} count row{?s} with an unknown ({.val {NA}}) count: {.val {shown}}{more}.",
      " " = "They are kept in {.field design$excluded_counts}."
    ), class = c("creel_message_na_counts_excluded", "creel_message"))
    return(list(kept = counts[!na, , drop = FALSE], excluded = counts[na, , drop = FALSE]))
  }
  # Camera designs report the gap at estimation, with the camera status (#215).
  if (!identical(design_type, "camera")) {
    creel_warn(c(
      "{n_na} count{?s} in {.field {count_col}} {?is/are} {.val {NA}}: {.val {shown}}{more}.",
      "i" = "An unknown count is not a zero, so the effort estimate will be {.val {NA}}.",
      "i" = "Fill the counts, or pass {.code missing_count = \"exclude\"} if those rows
             are placeholders for counts that were not made."
    ), class = c("creel_warning_na_counts", "creel_warning"))
  }
  list(kept = counts, excluded = NULL)
}

#' Set refused interviews aside (GH #557)
#'
#' A refused interview's catch and effort are unknown. Excluding it from rates
#' and counting it is the rule for unknowns; scoring it as a trip with whatever
#' its catch column holds (usually 0) biases every rate toward zero.
#'
#' @param interviews The interview table.
#' @param refused_col Name of the refused flag column.
#' @param design The design the interviews join.
#' @return A list: `accepted` and `refused` tables, the flag stored as logical.
#' @keywords internal
#' @noRd
split_refused_interviews <- function(interviews, refused_col, design, call = rlang::caller_env()) {
  raw <- interviews[[refused_col]]
  flag <- if (is.logical(raw)) raw else suppressWarnings(as.logical(raw))
  # as.logical() reads "1"/"0" as NA, so numeric-looking text goes through numbers
  if (!is.logical(raw) && is.character(raw)) {
    num <- suppressWarnings(as.numeric(raw))
    flag[is.na(flag) & !is.na(num)] <- as.logical(num[is.na(flag) & !is.na(num)])
  }
  bad <- !is.na(raw) & is.na(flag)
  if (any(bad)) {
    creel_abort(
      c(
        "{.arg refused} column {.field {refused_col}} holds values that are not TRUE/FALSE:
         {.val {unique(raw[bad])}}.",
        "i" = "Recode it to logical, or map it with {.fn creel_schema}."
      ),
      class = "creel_error_refused_not_logical",
      call = call
    )
  }
  if (anyNA(flag)) {
    creel_abort(
      c(
        "{.arg refused} column {.field {refused_col}} is {.val {NA}} on {sum(is.na(flag))} interview{?s}.",
        "x" = "Whether these parties refused is unknown, so neither their catch nor their absence can be assumed.",
        "i" = "Record each as TRUE or FALSE before attaching the interviews."
      ),
      class = "creel_error_refused_na",
      call = call
    )
  }
  interviews[[refused_col]] <- flag
  if (any(flag) && !is.null(design$bus_route)) {
    creel_abort(
      c(
        "{sum(flag)} interview{?s} {?is/are} marked refused on a {design$design_type} design.",
        "x" = "On a bus-route or ice design a refused party is counted but not interviewed,
               and its row may carry the site's count, so it cannot simply be set aside.",
        "i" = "Not supported yet (GH #557): remove refused rows and reflect them in
               {.arg n_interviewed}."
      ),
      class = "creel_error_refused_bus_route",
      call = call
    )
  }
  if (all(flag)) {
    creel_abort(
      c(
        "Every interview ({length(flag)}) is marked refused.",
        "i" = "A refused interview has unknown catch and effort, so nothing is left to estimate from."
      ),
      class = "creel_error_all_refused",
      call = call
    )
  }
  if (any(flag)) {
    creel_inform(c(
      "i" = "Set aside {sum(flag)} refused interview{?s} of {length(flag)}.",
      " " = "A refusal's catch and effort are unknown, so no estimate uses refused
             interviews; {.fn summarize_refusals} still counts them."
    ), class = c("creel_message_refused_interviews_set_aside", "creel_message"))
  }
  list(
    accepted = interviews[!flag, , drop = FALSE],
    refused = interviews[flag, , drop = FALSE]
  )
}

#' Drop the catch, length or age rows of refused interviews (GH #557)
#'
#' Refused interviews are set aside by [add_interviews()], so their records
#' reference no interview in the design. Their catch is unknown, not zero: the
#' rows are dropped with a count rather than refused as unmatched.
#'
#' @keywords internal
#' @noRd
drop_refused_records <- function(data, uid_col, design, interview_uid_col, what) {
  # Interviews set aside by add_interviews(): refusals (GH #557) and, on
  # request, those with no trip status (GH #561). Their records reference no
  # interview in the design and are dropped with a count per reason.
  sources <- list(
    list(rows = design$refused_interviews, refused = TRUE),
    list(rows = design$excluded_interviews, refused = FALSE)
  )
  rec <- as_uid_character(data[[uid_col]])
  drop <- rep(FALSE, length(rec))
  for (src in sources) {
    rows <- src$rows
    if (is.null(rows) || nrow(rows) == 0L || !interview_uid_col %in% names(rows)) next
    hit <- !drop & rec %in% as_uid_character(rows[[interview_uid_col]])
    if (any(hit)) {
      n_rows <- sum(hit) # nolint: object_usage_linter
      n_iv <- length(unique(rec[hit])) # nolint: object_usage_linter
      # Classes are written out per reason: the warning catalogue is checked
      # from the literal class = c(...) at each call.
      if (src$refused) {
        creel_inform(c(
          "i" = "Dropped {n_rows} {what} {cli::qty(n_rows)}row{?s} from {n_iv} refused interview{?s}.",
          " " = "A refusal's {what} is unknown, so it is not used."
        ), class = c("creel_message_refused_records_dropped", "creel_message"))
      } else {
        creel_inform(c(
          "i" = "Dropped {n_rows} {what} {cli::qty(n_rows)}row{?s} from {n_iv}
                 {cli::qty(n_iv)}interview{?s} with no trip status.",
          " " = "Those interviews were set aside, so their {what} is not used."
        ), class = c("creel_message_no_trip_status_records_dropped", "creel_message"))
      }
    }
    drop <- drop | hit
  }
  if (length(drop) && all(drop)) {
    creel_abort(
      c(
        "Every {what} row ({length(drop)}) belongs to an interview that was set aside.",
        "i" = "Refused interviews and interviews with no trip status are not used, so there is nothing to attach."
      ),
      class = "creel_error_all_records_refused",
      call = rlang::caller_env()
    )
  }
  data[!drop, , drop = FALSE]
}

#' Set aside interviews with no trip status, on request (GH #561)
#'
#' A trip status says which rate estimator an interview belongs to; without it
#' the interview fits neither. Refusing is the default (validate_trip_metadata()
#' names the rows); this is the explicit, counted way through.
#'
#' @return A list: `kept` rows, and `excluded` rows (NULL when none).
#' @keywords internal
#' @noRd
split_no_trip_status <- function(interviews, trip_status_col, design, call = rlang::caller_env()) {
  none <- is.na(interviews[[trip_status_col]])
  if (!any(none)) {
    return(list(kept = interviews, excluded = NULL))
  }
  if (!is.null(design$bus_route)) {
    creel_abort(
      c(
        "{sum(none)} interview{?s} {?has/have} no trip status on a {design$design_type} design.",
        "x" = "On a bus-route or ice design an interview row may carry the site's count, so it
               cannot simply be set aside.",
        "i" = "Not supported yet (GH #561): record the trip status, or remove the rows and
               reflect them in {.arg n_interviewed}."
      ),
      class = "creel_error_no_trip_status_bus_route",
      call = call
    )
  }
  if (all(none)) {
    creel_abort(
      "Every interview ({length(none)}) has no trip status; nothing is left to estimate from.",
      class = "creel_error_all_no_trip_status",
      call = call
    )
  }
  n_none <- sum(none) # nolint: object_usage_linter
  creel_inform(c(
    "i" = "Excluded {n_none} interview{?s} of {length(none)} with no trip status.",
    " " = "Kept in {.field design$excluded_interviews}; no estimate uses them."
  ), class = c("creel_message_no_trip_status_excluded", "creel_message"))
  list(kept = interviews[!none, , drop = FALSE], excluded = interviews[none, , drop = FALSE])
}

#' Warn when every calendar day of every stratum has a count
#'
#' Internal (GH #584). The calendar is the population of days: N_h is counted
#' from it. A calendar built from the sampled dates makes every stratum a
#' census, and the season total (`target = "period_total"`, the default since
#' #487) silently returns the effort of those days alone. Nothing else catches
#' it -- #449 refuses counts outside the calendar, not a calendar too small.
#'
#' Only the all-strata case warns: one census stratum (a fully sampled holiday)
#' is usually deliberate. Bus-route and ice designs are skipped, as their
#' sampled days come from the `sampled` register, not from the counts; so are
#' camera designs, which no estimator expands by the calendar
#' (`estimate_effort()` refuses them and `est_effort_camera()` calibrates the
#' counted days).
#'
#' @param design A creel_design with counts attached.
#' @return `invisible(NULL)`.
#' @keywords internal
#' @noRd
warn_calendar_is_census <- function(design) {
  if (design$design_type %in% c("bus_route", "ice", "camera")) {
    return(invisible(NULL))
  }
  strata_cols <- design$strata_cols %||% character(0)
  date_col <- design$date_col
  pop <- stratum_population_days(design$calendar, strata_cols, date_col) # nolint: object_usage_linter
  counted <- design$counts |>
    dplyr::distinct(dplyr::across(dplyr::all_of(c(strata_cols, date_col)))) |>
    dplyr::count(dplyr::across(dplyr::all_of(strata_cols)), name = ".n_counted")
  cells <- dplyr::left_join(pop, counted, by = strata_cols)
  if (anyNA(cells$.n_counted) || any(cells$.n_counted < cells$.N_avail)) {
    return(invisible(NULL))
  }
  n_days <- sum(cells$.N_avail) # nolint: object_usage_linter
  creel_warn(
    c(
      "Every calendar day has a count: all {n_days} day{?s} of the calendar \
       {?was/were} sampled.",
      "!" = "Expanded totals ({.code target = \"period_total\"}, the default) are \
             then census totals of these days only.",
      "i" = "If the calendar was built from the sampled dates, rebuild it with every \
             day of the season, e.g. with {.fn creel_calendar}."
    ),
    class = c("creel_warning_calendar_is_census", "creel_warning")
  )
  invisible(NULL)
}
