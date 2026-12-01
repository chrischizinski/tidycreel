# Interview-level unextrapolated summary functions (Phase 31, USUM-01 through USUM-08).
# All functions follow the three-guard pattern from creel-design.R.
# All return data.frame with class c("creel_summary_<type>", "data.frame").
# All percent values are rounded to 1 decimal; N columns are integer.
# Base R only: table(), aggregate(), merge(), cut(), format(). No dplyr.

# The label an unrecorded grouping value is REPORTED under.
#
# Matches summarize_by_zip() and summarize_by_county(), which have always named
# the absence rather than dropping it. The survey-weighted estimators use
# `<unknown>` instead, via group_value_labels() in survey-bridge.R -- the two
# conventions differ and that split is not resolved here (GH #333).
#' @noRd
unknown_group_label <- function() {
  "Unknown"
}

# The marker carried INTERNALLY for "this grouping value was not recorded".
#
# Deliberately not the display label. A dataset may legitimately contain a
# category literally named "Unknown" -- a sought species recorded as unknown by
# the interviewer is a real answer, not a missing one -- and code that decides
# missingness by comparing against the display label treats those real records
# as absent. On the shipped example data with `panfish` renamed to `Unknown` and
# no NA anywhere, that blanked real success counts to NA.
#
# A leading 0x01 cannot occur in any creel vocabulary, species name or angler
# type, so the marker never collides with data. It is replaced by the display
# label just before the result is returned.
#' @noRd
unknown_group_sentinel <- function() {
  "\u0001__unrecorded__"
}

# Mark an unrecorded grouping value so the record keeps its place in the table.
#
# `table()` (useNA = "no") and `stats::aggregate(by = )` both drop every record
# whose grouping value is NA -- silently, with no row and no count. An interview
# with no recorded angler type therefore left the summary entirely, and
# `sum(N)` quietly stopped equalling the number of interviews attached to the
# design. Worse, the groups that DID survive lost their own members: on the
# shipped example data, blanking 7 of 22 interviews took the table from 22
# accounted for to 15, removed two whole rows, and moved a reported rate from
# 0.393 to 0.762 (GH #333).
#
# This MARKS an absence; it does not impute a value. The interview is real and
# its grouping value is unknown, which is not the same as the interview not
# existing. The group's count is a real count of records whose grouping value
# was not recorded, and it must never be read as a category anyone selected.
#
# Complete data is returned untouched, type included: a `by` column that is a
# factor, an integer or a Date keeps its class when nothing is missing, so this
# cannot change an existing result.
#' @noRd
label_unknown_group <- function(x, column = NULL) {
  if (!anyNA(x)) {
    return(x)
  }
  if (any(as.character(x) == unknown_group_label(), na.rm = TRUE)) {
    where <- if (is.null(column)) "A grouping column" else column # nolint: object_usage_linter
    creel_warn(c(
      "{.field {where}} contains both unrecorded values \
       and the literal value {.val {unknown_group_label()}}.",
      "i" = "Both are reported in one {.val {unknown_group_label()}} row; the counts \
             are pooled and cannot be told apart in the output.",
      "i" = "Rename the recorded category if the two must stay separate."
    ),
    class = c("creel_warning_unknown_label_collision", "creel_warning")
    )
    # Pooled for real, not just in the label. Marking the absences with the
    # sentinel would keep them a separate group that merely PRINTS as
    # "Unknown", so one recorded and one unrecorded fish in the same bin came
    # out as two rows reading N = 1 and 50% each instead of one reading N = 2
    # and 100%. Two rows carrying the same group label and different numbers is
    # not a table anyone can read, and the warning above promises pooling.
    if (is.factor(x)) {
      x[is.na(x)] <- unknown_group_label()
      return(droplevels(x))
    }
    x <- as.character(x)
    x[is.na(x)] <- unknown_group_label()
    return(x)
  }
  if (is.factor(x)) {
    x <- factor(x, levels = c(levels(x), unknown_group_sentinel()))
    x[is.na(x)] <- unknown_group_sentinel()
    return(x)
  }
  x <- as.character(x)
  x[is.na(x)] <- unknown_group_sentinel()
  x
}

# Replace the internal marker with the reported label, preserving the column's
# type. Call once, on the finished result.
#' @noRd
show_unknown_group <- function(x) {
  if (is.factor(x)) {
    if (!unknown_group_sentinel() %in% levels(x)) {
      return(x)
    }
    levels(x)[levels(x) == unknown_group_sentinel()] <- unknown_group_label()
    return(x)
  }
  hit <- !is.na(x) & as.character(x) == unknown_group_sentinel()
  # Returned untouched when nothing is marked, because `x[FALSE] <- "Unknown"`
  # coerces the whole vector to character even though it selects no elements --
  # which silently turned an integer or Date `by` column into text on data that
  # had nothing missing at all.
  if (!any(hit)) {
    return(x)
  }
  x <- as.character(x)
  x[hit] <- unknown_group_label()
  x
}

# TRUE where a value was not recorded. Tests the marker, never the display
# label, so a real category named "Unknown" is not mistaken for an absence.
#' @noRd
is_unrecorded_group <- function(x) {
  !is.na(x) & as.character(x) == unknown_group_sentinel()
}

# Sort key putting the unrecorded group last, whatever it sorts as
# alphabetically. Call after show_unknown_group(), on the reported label.
#' @noRd
unknown_last <- function(x) {
  !is.na(x) & as.character(x) == unknown_group_label()
}

# Finish a CWS/HWS rate table: render the internal marker as the reported label
# and sort the unrecorded group last.
#
# It no longer blanks anything. GH #333 blanked the by-sought-species case here,
# because a group whose target was unrecorded was reporting a mean rate of
# exactly 0 from the upstream zero-fill. GH #336 removed the cause instead:
# those interviews are excluded from the rate and counted in
# `n_unknown_target`, so such a group arrives with N = 0 and is blanked by the
# general empty-group rule, whatever it is grouped by. A second blanking keyed
# to one particular column would now be a private copy of a rule that holds
# everywhere.
#' @noRd
finish_unknown_groups <- function(result, by_vars) {
  if (length(by_vars) == 0L) {
    return(result)
  }
  for (v in by_vars) {
    result[[v]] <- show_unknown_group(result[[v]])
  }
  ord <- c(
    lapply(by_vars, function(v) unknown_last(result[[v]])),
    lapply(by_vars, function(v) result[[v]])
  )
  # Interleave so each by-var's "unknown last" key sits immediately before the
  # value it orders, otherwise a second grouping column would outrank the first.
  ord <- unlist(
    lapply(seq_along(by_vars), function(i) list(ord[[i]], ord[[length(by_vars) + i]])),
    recursive = FALSE
  )
  result[do.call(order, ord), , drop = FALSE]
}

#' Tabulate refused vs accepted interviews by month
#'
#' Counts the number of refused and accepted interviews in each calendar
#' month. Refusals are recorded as \code{TRUE} in the refused column set
#' via \code{\link{add_interviews}}.
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw interview records without applying survey weighting by sampling
#' effort or effort stratum. For pressure-weighted extrapolated estimates, use
#' \code{\link{estimate_catch_rate}} or \code{\link{estimate_harvest_rate}}.
#'
#' @param design A \code{creel_design} object with interviews attached and
#'   \code{refused} column set via \code{add_interviews(refused = ...)}.
#'
#' @return A \code{data.frame} with class \code{c("creel_summary_refusals",
#'   "data.frame")} and columns: \code{month} (full month name),
#'   \code{participation} ("accepted" or "refused"), \code{N} (integer count),
#'   \code{percent} (numeric, rounded to 1 decimal, percent within month).
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, refused = refused
#' )
#' summarize_refusals(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_refusals <- function(design) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: refused column
  if (is.null(design$refused_col)) {
    creel_abort(c(
      "No refused column found in design.",
      "x" = "Did you provide {.arg refused} in {.fn add_interviews}?"
    ))
  }

  # add_interviews() sets refused interviews aside (GH #557); count both.
  cols <- c(design$date_col, design$refused_col)
  all_iv <- dplyr::bind_rows(design$interviews[cols], design$refused_interviews[cols])
  refused_vals <- as.logical(all_iv[[design$refused_col]])
  participation <- ifelse(refused_vals, "refused", "accepted")

  dates <- all_iv[[design$date_col]]
  month_chr <- format(dates, "%B")
  month_num <- format(dates, "%m")

  counts <- as.data.frame(
    table(month = month_chr, participation = participation),
    stringsAsFactors = FALSE
  )
  names(counts)[names(counts) == "Freq"] <- "N"
  counts$N <- as.integer(counts$N)

  sort_map <- unique(data.frame(
    month = month_chr,
    sort = month_num,
    stringsAsFactors = FALSE
  ))
  counts <- merge(counts, sort_map, by = "month")

  month_totals <- stats::aggregate(
    counts$N,
    by = list(month = counts$month),
    FUN = sum
  )
  names(month_totals)[2] <- "month_total"
  counts <- merge(counts, month_totals, by = "month")
  counts$percent <- round(100 * counts$N / counts$month_total, 1)

  counts <- counts[order(counts$sort, counts$participation), ]
  counts$sort <- NULL
  counts$month_total <- NULL
  row.names(counts) <- NULL

  class(counts) <- c("creel_summary_refusals", "data.frame")
  counts
}


#' Resolve the stratum column holding the day type
#'
#' Internal helper. Two reporting summaries group by "day type", but a stratum
#' has no canonical name in this package -- the caller names their own calendar
#' columns and `creel_design()` preserves the order they were declared in. So
#' `strata_cols[1]` is a declaration order, not a definition of day type: a
#' design declaring `strata = c(site, day_type)` put sites under a `day_type`
#' header with no warning (GH #221).
#'
#' Resolution order: an explicit `day_type_col`; then a stratum actually named
#' `day_type`; then the first stratum, with a message when there is more than one
#' so the assumption is visible at the point of use. A single-stratum design
#' resolves silently, because there is nothing to choose between -- unless the
#' inferred column's every value is confined to one month of the year and at
#' least two months each hold two or more values, which marks a composite
#' month x day-type stratum and aborts.
#'
#' @param design A `creel_design` object.
#' @param day_type_col Caller-supplied column name, or `NULL` to infer.
#' @param data The frame being tabulated (interviews or counts).
#' @param data_arg Where that frame lives, for the error message.
#' @param call Calling environment for condition reporting.
#'
#' @return A single column name.
#'
#' @keywords internal
#' @noRd
resolve_day_type_col <- function(design, day_type_col, data, data_arg,
                                 call = rlang::caller_env()) {
  strata <- design$strata_cols

  if (!is.null(day_type_col)) {
    ok <- is.character(day_type_col) &&
      length(day_type_col) == 1L &&
      nzchar(day_type_col)
    if (!ok) {
      creel_abort(
        "{.arg day_type_col} must be a single non-empty column name.",
        call = call
      )
    }
    col <- day_type_col
  } else if ("day_type" %in% strata) {
    col <- "day_type"
  } else {
    col <- strata[1L]
    if (length(strata) > 1L) {
      creel_inform(c(
        "Using stratum {.field {col}} as the day type.",
        "x" = paste(
          "The design declares {length(strata)} strata",
          "({.field {strata}}) and none is named {.field day_type}."
        ),
        "i" = "Pass {.arg day_type_col} to name the day type column."
      ), call = call,
      class = c("creel_message_day_type_from_stratum", "creel_message")
      )
    }
  }

  if (!col %in% names(data)) {
    creel_abort(c(
      "No {.field {col}} column found in {data_arg}.",
      "x" = "Column {.field {col}} is absent from {.code {data_arg}}.",
      "i" = "Pass {.arg day_type_col} to name the day type column."
    ), call = call)
  }

  # An INFERRED day type that is really a composite stratum (GH #372). A
  # stratum such as "04_weekday" encodes the month as well as the day type, so
  # each of its values occurs in one month only, where a real day type
  # (weekday, weekend) recurs every month. Taken as the day type it crossed with
  # month into a table of mostly structural zeros ("April, 05_weekday, 0") with
  # nothing to say so. Checked only when the column was inferred -- a column
  # the caller named, or one named day_type, is taken as stated -- and only
  # when the data span more than one month, since one month cannot tell the two
  # apart.
  #
  # Month of YEAR, not year-month: the table crosses on the month name, and a
  # composite "04_weekday" recurs every April of a multi-year creel. And at
  # least TWO months must each hold two or more values: a composite stratum
  # puts weekday and weekend in every month it covers, whereas a real day type
  # sampled sparsely (weekdays only in June; weekends, or weekends and
  # holidays, only in July) does not. Month incidence cannot separate every
  # sparse real day type from a composite, so this is a heuristic: a composite
  # too sparse to meet it is not detected (the old behaviour), and a real day
  # type contrived to meet it is refused loudly, with `day_type_col` as the
  # one-argument way through.
  inferred <- is.null(day_type_col) && !identical(col, "day_type")
  date_col <- design$date_col
  if (inferred && !is.null(date_col) && date_col %in% names(data)) {
    month <- format(as.Date(data[[date_col]]), "%m")
    vals <- as.character(data[[col]])
    ok <- !is.na(month) & !is.na(vals)
    pairs <- unique(data.frame(v = vals[ok], m = month[ok], stringsAsFactors = FALSE))
    confined <- length(unique(pairs$m)) > 1L && !any(duplicated(pairs$v))
    if (confined && sum(table(pairs$m) > 1L) >= 2L) {
      creel_abort(c(
        "Stratum {.field {col}} does not look like a day type.",
        "x" = paste(
          "Each of its {length(unique(pairs$v))} values occurs in one month only",
          "(e.g. {.val {utils::head(unique(pairs$v), 2)}}), so it appears to",
          "combine month and day type."
        ),
        "i" = "Pass {.arg day_type_col} to name the column that holds the day type."
      ), class = "creel_error_day_type_confined_to_month", call = call)
    }
  }

  col
}


#' Tabulate interviews by day type and month
#'
#' Counts the number of interviews in each day type stratum (e.g., weekday,
#' weekend) within each calendar month. The day type column is resolved from
#' the design's strata: a stratum named \code{day_type} when the design
#' declares one, otherwise the first stratum column, with a message when the
#' design declares more than one. Pass \code{day_type_col} to state the
#' column outright. An inferred column whose values each occur in a single
#' month of the year (a composite stratum such as \code{"04_weekday"}) is
#' refused when at least two months each hold two or more of its values, since
#' crossing it with month would produce a table of structural zeros. This is a
#' heuristic on which values occur in which months: pass \code{day_type_col}
#' to state the column outright.
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw interview records without applying survey weighting by sampling
#' effort or effort stratum. For pressure-weighted extrapolated estimates, use
#' \code{\link{estimate_catch_rate}} or \code{\link{estimate_harvest_rate}}.
#'
#' @param design A \code{creel_design} object with interviews attached.
#' @param day_type_col Name of the column holding the day type, as a single
#'   string. When \code{NULL} (the default) it is resolved from the design's
#'   strata as described above.
#'
#' @return A \code{data.frame} with class \code{c("creel_summary_day_type",
#'   "data.frame")} and columns: \code{month}, \code{day_type}, \code{N},
#'   \code{percent}.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status
#' )
#' summarize_by_day_type(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_by_day_type <- function(design, day_type_col = NULL) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: which stratum is the day type? strata_cols[1] is a declaration
  # order, not a definition (GH #221).
  strata_col <- resolve_day_type_col(
    design, day_type_col, design$interviews, "design$interviews"
  )
  day_type_vals <- design$interviews[[strata_col]]

  dates <- design$interviews[[design$date_col]]
  month_chr <- format(dates, "%B")
  month_num <- format(dates, "%m")

  counts <- as.data.frame(
    table(month = month_chr, day_type = day_type_vals),
    stringsAsFactors = FALSE
  )
  names(counts)[names(counts) == "Freq"] <- "N"
  counts$N <- as.integer(counts$N)

  sort_map <- unique(data.frame(
    month = month_chr,
    sort = month_num,
    stringsAsFactors = FALSE
  ))
  counts <- merge(counts, sort_map, by = "month")

  month_totals <- stats::aggregate(
    counts$N,
    by = list(month = counts$month),
    FUN = sum
  )
  names(month_totals)[2] <- "month_total"
  counts <- merge(counts, month_totals, by = "month")
  counts$percent <- round(100 * counts$N / counts$month_total, 1)

  counts <- counts[order(counts$sort, counts$day_type), ]
  counts$sort <- NULL
  counts$month_total <- NULL
  row.names(counts) <- NULL

  class(counts) <- c("creel_summary_day_type", "data.frame")
  counts
}


#' Tabulate interviews by angler type and month
#'
#' Counts the number of interviews for each angler type within each calendar
#' month. Angler type is taken from the column set via
#' \code{add_interviews(angler_type = ...)}.
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw interview records without applying survey weighting by sampling
#' effort or effort stratum. For pressure-weighted extrapolated estimates, use
#' \code{\link{estimate_catch_rate}} or \code{\link{estimate_harvest_rate}}.
#'
#' @param design A \code{creel_design} object with interviews attached and
#'   \code{angler_type} column set via \code{add_interviews(angler_type = ...)}.
#'
#' @section Unrecorded grouping values:
#' An interview whose grouping value was not recorded is reported under
#' \code{"Unknown"}, sorted last, rather than dropped. The interview is real and
#' its grouping value is missing, which is not the same as the interview not
#' existing, so \code{sum(N)} always equals the number of interviews attached to
#' the design. \code{"Unknown"} is a label for the absence, never a category
#' anyone selected. This matches \code{\link{summarize_by_zip}} and
#' \code{\link{summarize_by_county}}; the survey-weighted estimators use
#' \code{<unknown>} instead.
#'
#' A column holding both unrecorded values and the literal value
#' \code{"Unknown"} warns: the two are pooled into one row and cannot be told
#' apart in the output. Missingness is tracked internally, so a category
#' genuinely named \code{"Unknown"} keeps its own counts.
#'
#' @return A \code{data.frame} with class \code{c("creel_summary_angler_type",
#'   "data.frame")} and columns: \code{month}, \code{angler_type}, \code{N},
#'   \code{percent}.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, angler_type = angler_type
#' )
#' summarize_by_angler_type(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_by_angler_type <- function(design) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: angler_type column
  if (is.null(design$angler_type_col)) {
    creel_abort(c(
      "No angler_type column found in design.",
      "x" = "Did you provide {.arg angler_type} in {.fn add_interviews}?"
    ))
  }

  # Unrecorded angler type is reported as its own group rather than dropped.
  angler_type_vals <- label_unknown_group(
    design$interviews[[design$angler_type_col]], design$angler_type_col
  )

  dates <- design$interviews[[design$date_col]]
  month_chr <- format(dates, "%B")
  month_num <- format(dates, "%m")

  counts <- as.data.frame(
    table(month = month_chr, angler_type = angler_type_vals),
    stringsAsFactors = FALSE
  )
  names(counts)[names(counts) == "Freq"] <- "N"
  counts$N <- as.integer(counts$N)

  sort_map <- unique(data.frame(
    month = month_chr,
    sort = month_num,
    stringsAsFactors = FALSE
  ))
  counts <- merge(counts, sort_map, by = "month")

  month_totals <- stats::aggregate(
    counts$N,
    by = list(month = counts$month),
    FUN = sum
  )
  names(month_totals)[2] <- "month_total"
  counts <- merge(counts, month_totals, by = "month")
  counts$percent <- round(100 * counts$N / counts$month_total, 1)

  counts$angler_type <- show_unknown_group(counts$angler_type)
  counts <- counts[order(counts$sort, unknown_last(counts$angler_type), counts$angler_type), ]
  counts$sort <- NULL
  counts$month_total <- NULL
  row.names(counts) <- NULL

  class(counts) <- c("creel_summary_angler_type", "data.frame")
  counts
}


#' Tabulate interviews by fishing method and month
#'
#' Counts the number of interviews for each fishing method within each calendar
#' month. Method is taken from the column set via
#' \code{add_interviews(angler_method = ...)}.
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw interview records without applying survey weighting by sampling
#' effort or effort stratum. For pressure-weighted extrapolated estimates, use
#' \code{\link{estimate_catch_rate}} or \code{\link{estimate_harvest_rate}}.
#'
#' @param design A \code{creel_design} object with interviews attached and
#'   \code{angler_method} column set via
#'   \code{add_interviews(angler_method = ...)}.
#'
#' @section Unrecorded grouping values:
#' An interview whose grouping value was not recorded is reported under
#' \code{"Unknown"}, sorted last, rather than dropped. The interview is real and
#' its grouping value is missing, which is not the same as the interview not
#' existing, so \code{sum(N)} always equals the number of interviews attached to
#' the design. \code{"Unknown"} is a label for the absence, never a category
#' anyone selected. This matches \code{\link{summarize_by_zip}} and
#' \code{\link{summarize_by_county}}; the survey-weighted estimators use
#' \code{<unknown>} instead.
#'
#' A column holding both unrecorded values and the literal value
#' \code{"Unknown"} warns: the two are pooled into one row and cannot be told
#' apart in the output. Missingness is tracked internally, so a category
#' genuinely named \code{"Unknown"} keeps its own counts.
#'
#' @return A \code{data.frame} with class \code{c("creel_summary_method",
#'   "data.frame")} and columns: \code{month}, \code{method}, \code{N},
#'   \code{percent}.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, angler_method = angler_method
#' )
#' summarize_by_method(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_by_method <- function(design) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: angler_method column
  if (is.null(design$angler_method_col)) {
    creel_abort(c(
      "No angler_method column found in design.",
      "x" = "Did you provide {.arg angler_method} in {.fn add_interviews}?"
    ))
  }

  # Unrecorded method is reported as its own group rather than dropped.
  method_vals <- label_unknown_group(
    design$interviews[[design$angler_method_col]], design$angler_method_col
  )

  dates <- design$interviews[[design$date_col]]
  month_chr <- format(dates, "%B")
  month_num <- format(dates, "%m")

  counts <- as.data.frame(
    table(month = month_chr, method = method_vals),
    stringsAsFactors = FALSE
  )
  names(counts)[names(counts) == "Freq"] <- "N"
  counts$N <- as.integer(counts$N)

  sort_map <- unique(data.frame(
    month = month_chr,
    sort = month_num,
    stringsAsFactors = FALSE
  ))
  counts <- merge(counts, sort_map, by = "month")

  month_totals <- stats::aggregate(
    counts$N,
    by = list(month = counts$month),
    FUN = sum
  )
  names(month_totals)[2] <- "month_total"
  counts <- merge(counts, month_totals, by = "month")
  counts$percent <- round(100 * counts$N / counts$month_total, 1)

  counts$method <- show_unknown_group(counts$method)
  counts <- counts[order(counts$sort, unknown_last(counts$method), counts$method), ]
  counts$sort <- NULL
  counts$month_total <- NULL
  row.names(counts) <- NULL

  class(counts) <- c("creel_summary_method", "data.frame")
  counts
}


#' Tabulate interviews by species sought and month
#'
#' Counts the number of interviews for each species sought within each calendar
#' month. Species sought is taken from the column set via
#' \code{add_interviews(species_sought = ...)}.
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw interview records without applying survey weighting by sampling
#' effort or effort stratum. For pressure-weighted extrapolated estimates, use
#' \code{\link{estimate_catch_rate}} or \code{\link{estimate_harvest_rate}}.
#'
#' @param design A \code{creel_design} object with interviews attached and
#'   \code{species_sought} column set via
#'   \code{add_interviews(species_sought = ...)}.
#'
#' @section Unrecorded grouping values:
#' An interview whose grouping value was not recorded is reported under
#' \code{"Unknown"}, sorted last, rather than dropped. The interview is real and
#' its grouping value is missing, which is not the same as the interview not
#' existing, so \code{sum(N)} always equals the number of interviews attached to
#' the design. \code{"Unknown"} is a label for the absence, never a category
#' anyone selected. This matches \code{\link{summarize_by_zip}} and
#' \code{\link{summarize_by_county}}; the survey-weighted estimators use
#' \code{<unknown>} instead.
#'
#' A column holding both unrecorded values and the literal value
#' \code{"Unknown"} warns: the two are pooled into one row and cannot be told
#' apart in the output. Missingness is tracked internally, so a category
#' genuinely named \code{"Unknown"} keeps its own counts.
#'
#' @return A \code{data.frame} with class \code{c("creel_summary_species_sought",
#'   "data.frame")} and columns: \code{month}, \code{species}, \code{N},
#'   \code{percent}.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, species_sought = species_sought
#' )
#' summarize_by_species_sought(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_by_species_sought <- function(design) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: species_sought column
  if (is.null(design$species_sought_col)) {
    creel_abort(c(
      "No species_sought column found in design.",
      "x" = "Did you provide {.arg species_sought} in {.fn add_interviews}?"
    ))
  }

  # An unrecorded sought species is reported as its own group rather than
  # dropped: the interview happened, and what it was targeting is unknown.
  species_vals <- label_unknown_group(
    design$interviews[[design$species_sought_col]], design$species_sought_col
  )

  dates <- design$interviews[[design$date_col]]
  month_chr <- format(dates, "%B")
  month_num <- format(dates, "%m")

  counts <- as.data.frame(
    table(month = month_chr, species = species_vals),
    stringsAsFactors = FALSE
  )
  names(counts)[names(counts) == "Freq"] <- "N"
  counts$N <- as.integer(counts$N)

  sort_map <- unique(data.frame(
    month = month_chr,
    sort = month_num,
    stringsAsFactors = FALSE
  ))
  counts <- merge(counts, sort_map, by = "month")

  month_totals <- stats::aggregate(
    counts$N,
    by = list(month = counts$month),
    FUN = sum
  )
  names(month_totals)[2] <- "month_total"
  counts <- merge(counts, month_totals, by = "month")
  counts$percent <- round(100 * counts$N / counts$month_total, 1)

  counts$species <- show_unknown_group(counts$species)
  counts <- counts[order(counts$sort, unknown_last(counts$species), counts$species), ]
  counts$sort <- NULL
  counts$month_total <- NULL
  row.names(counts) <- NULL

  class(counts) <- c("creel_summary_species_sought", "data.frame")
  counts
}


#' Tabulate successful parties by angler type and species sought
#'
#' A party is "successful" when its total catch of the species it was seeking
#' (\code{species_sought}) is greater than zero. That total follows the model
#' \code{\link{add_catch}} documents: the pair's \code{"caught"} row when it has
#' one, and otherwise \code{harvested + released}, because a \code{"caught"} row
#' is optional. Returns counts of successful and total parties for each angler
#' type x species sought combination.
#'
#' A pair that records its own \code{"caught"} row keeps it even when that row
#' is zero — a recorded catch of none is data, not an absence, and does not fall
#' back to the dispositions.
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw interview records without applying survey weighting by sampling
#' effort or effort stratum. For pressure-weighted extrapolated estimates, use
#' \code{\link{estimate_catch_rate}} or \code{\link{estimate_harvest_rate}}.
#'
#' @param design A \code{creel_design} object with interviews attached
#'   (including \code{angler_type} and \code{species_sought} columns) and
#'   catch data attached via \code{\link{add_catch}}.
#'
#' @section Unrecorded grouping values:
#' An interview whose \code{angler_type} or \code{species_sought} was not
#' recorded is reported under \code{"Unknown"}, sorted last, rather than
#' dropped, so \code{sum(N_total)} always equals the number of interviews
#' attached to the design.
#'
#' The two are not equivalent. A party is successful when it caught some of the
#' species it \emph{sought}, so where the sought species is unrecorded there is
#' nothing to compare the catch against and success is \strong{not
#' determinable}: those rows report \code{NA} for \code{N_successful} and
#' \code{percent}, never \code{0}, which would assert that the parties failed.
#' An unrecorded \emph{angler type} leaves success perfectly determinable --
#' only the reporting group is unknown -- so those rows carry real counts. So
#' does a sought species genuinely \emph{recorded} as \code{"Unknown"}: that is
#' a real answer, not a missing one, and it keeps its own counts -- provided it
#' matches a catch species or is declared in \code{sought_species} (see below).
#'
#' @inheritParams summarize_cws_rates
#' @inheritSection summarize_cws_rates Sought values that match no catch species
#'
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_successful_parties", "data.frame")} and columns:
#'   \code{angler_type}, \code{species_sought}, \code{N_successful} (integer,
#'   \code{NA} where success is not determinable), \code{N_total} (integer),
#'   \code{percent} (numeric, 1 decimal, \code{NA} likewise).
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_catch)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, angler_type = angler_type,
#'   species_sought = species_sought
#' )
#' d <- add_catch(d, example_catch,
#'   catch_uid = interview_id, interview_uid = interview_id,
#'   species = species, count = count, catch_type = catch_type
#' )
#' summarize_successful_parties(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_successful_parties <- function(design, sought_species = NULL) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3a: angler_type column
  if (is.null(design$angler_type_col)) {
    creel_abort(c(
      "No angler_type column found in design.",
      "x" = "Did you provide {.arg angler_type} in {.fn add_interviews}?"
    ))
  }

  # Guard 3b: species_sought column
  if (is.null(design$species_sought_col)) {
    creel_abort(c(
      "No species_sought column found in design.",
      "x" = "Did you provide {.arg species_sought} in {.fn add_interviews}?"
    ))
  }

  # Guard 3c: catch data (double-bracket exact match — avoids partial match onto catch_col)
  if (is.null(design[["catch"]])) {
    creel_abort(c(
      "No catch data found in design.",
      "i" = "Attach species catch data with {.fn add_catch} before calling this function."
    ))
  }

  interviews <- design$interviews
  catch_data <- design[["catch"]]
  # The two sides of the catch key may be named differently (add_catch() takes
  # `catch_uid` and `interview_uid` separately), so each side is read with its
  # own name: catch rows by `uid_col`, interviews by `iuid_col` (GH #372).
  uid_col <- design$catch_uid_col
  species_col <- design$catch_species_col
  count_col <- design$catch_count_col
  type_col <- design$catch_type_col
  at_col <- design$angler_type_col
  ss_col <- design$species_sought_col
  iuid_col <- design$catch_interview_uid_col

  # A party is successful when it caught some of the species it SOUGHT, so the
  # quantity needed per interview is that pair's total catch of its own sought
  # species. `add_catch()` documents how that total is formed: the pair's
  # `caught` row when it has one, and otherwise `harvested + released`, because
  # a `caught` row is optional.
  #
  # This function read the rule off a `caught` row alone, with no fallback, so a
  # party that recorded only its dispositions was counted as UNSUCCESSFUL while
  # its own harvest was positive. Dropping the optional `caught` rows from the
  # shipped example data -- which the documentation says is legal, and which
  # leaves every harvested and released row untouched -- took the successful
  # party count from 6 to 0, every rate reading 0.0% (GH #329).
  #
  # `species_counts_per_interview()` is the package's one implementation of that
  # rule, and it applies the fallback per species-interview PAIR rather than per
  # species or per table, which is the grain GH #318 and GH #320 settled on.
  # Called once per sought species, since the species differs by interview.
  #
  # A sought value matching no catch species is refused unless declared, as in
  # the while-sought rates: undeclared, it could never succeed (GH #723).
  sought_map <- resolve_sought_species(
    sought_species, interviews[[ss_col]], catch_data[[species_col]],
    call = rlang::current_env()
  )
  sought_vals <- names(sought_map)
  successful_ids <- unlist(
    lapply(sought_vals, function(sp) {
      counts <- sought_value_counts(
        catch_data, sought_map[[match(sp, names(sought_map))]], "caught",
        uid_col = uid_col, species_col = species_col,
        type_col = type_col, count_col = count_col
      )
      # `> 0` as before: a pair whose total catch of its sought species is zero
      # is a real record of catching none, not a success.
      caught_any <- as.character(counts$uid[!is.na(counts$count) & counts$count > 0])
      # Restricted to the interviews that actually sought this species -- the
      # comparison the old `species == species_sought` filter made row by row.
      sought_this <- as.character(interviews[[iuid_col]][
        !is.na(interviews[[ss_col]]) & as.character(interviews[[ss_col]]) == sp
      ])
      intersect(caught_any, sought_this)
    }),
    use.names = FALSE
  )
  interviews$is_successful <- as.character(interviews[[iuid_col]]) %in% successful_ids

  # Both grouping columns are labelled before aggregating. `aggregate(by = )`
  # drops a row whose grouping value is NA, so an interview with no recorded
  # angler type or no recorded sought species left this table entirely -- out of
  # its own row AND out of `N_total`, which then stopped equalling the number of
  # interviews attached to the design (GH #333).
  interviews[[at_col]] <- label_unknown_group(interviews[[at_col]], at_col)
  interviews[[ss_col]] <- label_unknown_group(interviews[[ss_col]], ss_col)

  totals <- stats::aggregate(
    interviews[[iuid_col]],
    by = list(
      angler_type = interviews[[at_col]],
      species_sought = interviews[[ss_col]]
    ),
    FUN = length
  )
  names(totals)[3] <- "N_total"

  success_sub <- interviews[interviews$is_successful, ]
  if (nrow(success_sub) > 0) {
    successes <- stats::aggregate(
      success_sub[[iuid_col]],
      by = list(
        angler_type = success_sub[[at_col]],
        species_sought = success_sub[[ss_col]]
      ),
      FUN = length
    )
    names(successes)[3] <- "N_successful"
    result <- merge(totals, successes, by = c("angler_type", "species_sought"), all.x = TRUE)
  } else {
    result <- totals
    result$N_successful <- 0L
  }
  result$N_successful[is.na(result$N_successful)] <- 0L
  result$percent <- round(100 * result$N_successful / result$N_total, 1)
  result$N_successful <- as.integer(result$N_successful)
  result$N_total <- as.integer(result$N_total)

  # A party is successful when it caught some of the species it SOUGHT. Where
  # the sought species was not recorded, success cannot be determined -- which
  # is not the same as the party having caught none of it. Those rows report NA
  # rather than a 0 that would read as failure, and a percent of NA rather than
  # 0.0%. `N_total` still counts them, because the interviews are real.
  #
  # An unrecorded ANGLER TYPE is different and is NOT blanked here: success is
  # still determinable from the party's own catch, only the reporting group is
  # unknown.
  # Tested on the internal marker, never on the reported label: a sought species
  # legitimately recorded as "Unknown" is a real answer, and blanking it would
  # destroy counts that are perfectly determinable.
  undeterminable <- is_unrecorded_group(result$species_sought)
  result$N_successful[undeterminable] <- NA_integer_
  result$percent[undeterminable] <- NA_real_

  result$angler_type <- show_unknown_group(result$angler_type)
  result$species_sought <- show_unknown_group(result$species_sought)

  result <- result[order(
    unknown_last(result$angler_type), result$angler_type,
    unknown_last(result$species_sought), result$species_sought
  ), ]
  row.names(result) <- NULL

  class(result) <- c("creel_summary_successful_parties", "data.frame")
  result
}


#' Tabulate interviews by trip length bin
#'
#' Bins trip durations (in hours) into 1-hour intervals from 0 to 10 hours,
#' with a final bin for trips 10+ hours. Returns counts and percentages for
#' each bin.
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw interview records without applying survey weighting by sampling
#' effort or effort stratum. For pressure-weighted extrapolated estimates, use
#' \code{\link{estimate_catch_rate}} or \code{\link{estimate_harvest_rate}}.
#'
#' @param design A \code{creel_design} object with interviews attached and
#'   \code{trip_duration} column set via
#'   \code{add_interviews(trip_duration = ...)}.
#'
#' @return A \code{data.frame} with class \code{c("creel_summary_trip_length",
#'   "data.frame")} and columns: \code{trip_length_bin} (ordered factor),
#'   \code{N} (integer), \code{percent} (numeric, 1 decimal).
#'   Bins: "[0,1)", "[1,2)", ..., "[9,10)", "10+".
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, trip_duration = trip_duration
#' )
#' summarize_by_trip_length(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_by_trip_length <- function(design) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: trip_duration column
  if (is.null(design$trip_duration_col)) {
    creel_abort(c(
      "No trip_duration column found in design.",
      "x" = "Did you provide {.arg trip_duration} in {.fn add_interviews}?"
    ))
  }

  breaks <- c(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, Inf)
  labels <- c(
    "[0,1)",
    "[1,2)",
    "[2,3)",
    "[3,4)",
    "[4,5)",
    "[5,6)",
    "[6,7)",
    "[7,8)",
    "[8,9)",
    "[9,10)",
    "10+"
  )

  durations <- design$interviews[[design$trip_duration_col]]
  bins <- cut(durations, breaks = breaks, labels = labels, right = FALSE, include.lowest = TRUE)

  counts <- as.data.frame(table(trip_length_bin = bins), stringsAsFactors = FALSE)
  names(counts)[names(counts) == "Freq"] <- "N"
  counts$N <- as.integer(counts$N)
  counts$percent <- round(100 * counts$N / sum(counts$N), 1)
  counts$trip_length_bin <- factor(counts$trip_length_bin, levels = labels, ordered = TRUE)

  class(counts) <- c("creel_summary_trip_length", "data.frame")
  counts
}

#' Compute caught-while-sought (CWS) rates by group
#'
#' @description
#' Computes mean caught-while-sought rates (fish per angler-hour) for anglers
#' targeting each species. For each interview, the rate is:
#' \code{caught_count / angler_effort} where \code{caught_count} is the total
#' number of fish caught of the species the angler was seeking, and
#' \code{angler_effort} is angler-hours (effort x n_anglers, standardized at
#' design time by \code{\link{add_interviews}}).
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' computes a simple arithmetic mean over sampled interviews. It does NOT apply
#' survey weighting by sampling effort or effort stratum. For pressure-weighted
#' extrapolated estimates use \code{\link{estimate_catch_rate}}.
#'
#' Only the species the party was seeking is counted. Its catch follows the
#' model \code{\link{add_catch}} documents: the pair's \code{"caught"} row when
#' it has one, and otherwise \code{harvested + released}, because a
#' \code{"caught"} row is optional. Data that record only dispositions give the
#' same rates as data that also record the total.
#'
#' @param design A \code{creel_design} object with interviews attached via
#'   \code{\link{add_interviews}} (with \code{species_sought}) and species
#'   catch data attached via \code{\link{add_catch}}.
#' @section Unrecorded grouping values:
#' An interview whose value for a \code{by} column was not recorded is reported
#' under \code{"Unknown"}, sorted last, rather than dropped. Dropping it removed
#' the interview from the result entirely, so the remaining groups lost their
#' own members and their rates were computed on the survivors -- on the shipped
#' example data that moved one group's mean rate from 0.393 to 0.762 while the
#' table still looked complete.
#'
#' A group with no interview left to rate -- which happens when every one of its
#' members had an unrecorded target, see below -- reports \code{NA} for
#' \code{mean_rate}, \code{se} and the interval, and keeps its row rather than
#' disappearing.
#'
#' @section Interviews with an unrecorded sought species:
#' These are \strong{excluded} from the rate and counted in
#' \code{n_unknown_target}.
#'
#' The numerator counts fish of the species the party was targeting. With no
#' target recorded nothing in the catch table can match, so such an interview
#' falls through the join exactly as a party that caught none of its target
#' does, and it used to be scored the same way -- as a zero. That asserted these
#' parties caught none of something nobody recorded, and it dragged down every
#' group they belonged to: on the shipped example data, blanking the sought
#' species on 7 of 22 interviews took the boat group's mean rate from
#' \code{0.393} to \code{0.254} with \code{N} unchanged at 9.
#'
#' Excluding them makes the estimand \strong{the rate among parties with a
#' known target}. That equals the rate among all parties only if the target went
#' unrecorded independently of what was caught, which is an assumption about the
#' data rather than about the code -- so \code{n_unknown_target} is reported
#' beside every rate and a reader can judge it. A party that genuinely caught
#' none of a \emph{recorded} target is a real zero and still counts, per
#' \code{\link{add_catch}}.
#'
#' An interview whose \strong{effort} was not recorded is treated the same way
#' and counted in \code{n_unknown_effort}. A rate needs an effort to divide by,
#' and one unrecorded effort used to turn the whole group's mean into
#' \code{NA} while \code{N} went on counting it. The two counts are mutually
#' exclusive, target first, so an interview missing both is counted once.
#'
#' An effort that is not \strong{positive} cannot produce a rate either, and
#' those interviews are counted in \code{n_nonpositive_effort}. A zero is a
#' real record -- a party interviewed before it started fishing -- and a
#' negative one is a data error that \code{\link{add_interviews}} already warns
#' about; neither yields a rate. They used to be dropped with no trace at all,
#' so a table could report 20 of 22 interviews with nothing in it to say the
#' other two existed.
#'
#' \code{N} therefore counts the interviews that produced a rate, and the
#' accounting closes:
#'
#' \preformatted{N + n_unknown_target + n_unknown_effort + n_nonpositive_effort
#'   == interviews in the group}
#'
#' The three exclusion counts are mutually exclusive, in that precedence, so an
#' interview missing more than one thing is counted once.
#'
#' A column holding both unrecorded values and the literal value
#' \code{"Unknown"} warns: the two are pooled into one row and cannot be told
#' apart in the output.
#'
#' @section Sought values that match no catch species:
#' A recorded \code{species_sought} value that no row of the catch table
#' carries, of any fate, is \strong{refused}
#' (\code{creel_error_sought_unmatched}), naming the values. Such a value is
#' one of two things the catch table cannot tell apart: a label that can never
#' match (\code{"sunfish spp."}, \code{"anything"}, a \code{"Walleye"} /
#' \code{"walleye"} spelling split), whose while-sought quantity is undefined,
#' or a real species that no party caught, a true zero. Both used to be
#' filled with zero, so a group target's parties read as catching none of it (a
#' while-sought rate of exactly \code{0} with SE \code{0}, and no successful
#' party); reporting \code{NA} instead would erase the true zeros.
#'
#' Declare each value in \code{sought_species}: map a group to the species it
#' covers (each named once), whose counts are then summed per interview, or
#' map a species to itself to confirm that nobody caught it. A target that is
#' genuinely unknown
#' belongs as \code{NA} in the interview data, where it is excluded and
#' counted. The check uses every catch fate, so a party that caught its target
#' but harvested none still has a real harvest rate of zero.
#'
#' @param by Optional tidy selector for grouping columns from
#'   \code{design$interviews}. Common choices:
#'   \code{by = species_sought} (CWS-03),
#'   \code{by = c(month, species_sought)} (CWS-02),
#'   \code{by = c(month, angler_type, species_sought)} (CWS-01).
#'   When \code{NULL}, returns a single overall rate across all interviews.
#' @param conf_level Numeric confidence level for the t-interval.
#'   Default 0.95.
#'
#' @param sought_species Optional named list declaring \code{species_sought}
#'   values that match no species in the catch table. Each name is a sought
#'   value; each element is a character vector of the catch species it covers,
#'   e.g. \code{list(`sunfish spp.` = c("bluegill", "pumpkinseed"),
#'   muskellunge = "muskellunge")}. A name that no interview sought is refused.
#'   See the section on sought values that match no catch species.
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_cws_rates", "data.frame")} and columns:
#'   grouping columns (if any), \code{N} (integer, interviews per group that
#'   produced a rate), \code{n_unknown_target} (integer, interviews excluded
#'   because their sought species was not recorded), \code{n_unknown_effort}
#'   (integer, interviews excluded because their effort was not recorded),
#'   \code{n_nonpositive_effort} (integer, interviews excluded because their
#'   effort was zero or negative),
#'   \code{mean_rate} (numeric, mean fish/angler-hour, \code{NA} when
#'   \code{N} is 0), \code{se} (numeric, standard error), \code{ci_lower},
#'   \code{ci_upper} (t-interval; \code{ci_lower} is clamped at 0 because a
#'   rate cannot be negative).
#'
#' @seealso [summarize_hws_rates()], [estimate_catch_rate()]
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_catch)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, species_sought = species_sought
#' )
#' d <- add_catch(d, example_catch,
#'   catch_uid = interview_id, interview_uid = interview_id,
#'   species = species, count = count, catch_type = catch_type
#' )
#' summarize_cws_rates(d, by = species_sought)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_cws_rates <- function(design, by = NULL, conf_level = 0.95,
                                sought_species = NULL) {
  summarize_sought_rates(
    design, rlang::enquo(by), "caught", "creel_summary_cws_rates", conf_level,
    call = rlang::caller_env(), fn_env = rlang::current_env(),
    sought_species = sought_species
  )
}


# Per-interview count of the species each party SOUGHT, for one catch type.
# Shared by summarize_cws_rates() ("caught") and summarize_hws_rates()
# ("harvested").
#
# The count follows the model add_catch() documents, through
# species_counts_per_interview(), the package's one implementation of it: a
# pair's own "caught" row when it has one, otherwise harvested + released,
# decided per species-interview PAIR (GH #318, #320). CWS used to read the
# "caught" rows alone, so a party that recorded only its dispositions caught
# nothing: on an agency creel with no "caught" rows every CWS rate was 0 with an
# SE of 0, against 2.207 by hand (GH #372) -- #329's defect in a sibling. On the
# shipped example data, where 10 of 18 pairs carry no "caught" row, the CWS
# rates were understated too.
#
# Called once per sought species, since the species differs by interview, and
# restricted to the interviews that sought it. An interview whose sought species
# is unrecorded matches nothing here; summarize_rate_by_group() counts it in
# `n_unknown_target` (GH #336). `uid_col` names the interviews' key and
# `catch_uid_col` the catch table's; add_catch() lets the two differ.
#
# `sought_map` (from resolve_sought_species()) names the catch species each
# sought value covers: itself by default, or a declared group. A group's count
# is the per-interview sum over its species, each formed by the add_catch()
# rule on its own (GH #723).
#' @noRd
sought_target_counts <- function(interviews, catch_data, catch_type_val, uid_col,
                                 species_col, type_col, count_col, ss_col,
                                 catch_uid_col = uid_col, sought_map = NULL) {
  sought <- as.character(interviews[[ss_col]])
  sought_vals <- unique(sought[!is.na(sought)])
  if (is.null(sought_map)) {
    sought_map <- stats::setNames(as.list(sought_vals), sought_vals)
  }
  parts <- lapply(sought_vals, function(sp) {
    # By position: `[[` on a name cannot find an empty-string label.
    counts <- sought_value_counts(
      catch_data, sought_map[[match(sp, names(sought_map))]], catch_type_val,
      uid_col = catch_uid_col, species_col = species_col,
      type_col = type_col, count_col = count_col
    )
    seekers <- as.character(interviews[[uid_col]][!is.na(sought) & sought == sp])
    counts[as.character(counts$uid) %in% seekers, , drop = FALSE]
  })
  agg <- do.call(rbind, parts)
  if (is.null(agg) || nrow(agg) == 0L) {
    return(data.frame(.uid = character(0), .target_count = numeric(0)))
  }
  names(agg) <- c(".uid", ".target_count")
  agg
}

# Per-interview count of one fate summed over the catch species a sought value
# covers. One species is species_counts_per_interview() unchanged; a group sums
# its members per interview, after each member's own caught/derived rule.
#' @noRd
sought_value_counts <- function(catch_data, species_vals, catch_type_val,
                                uid_col, species_col, type_col, count_col) {
  per_species <- lapply(species_vals, function(sp) {
    species_counts_per_interview( # nolint: object_usage_linter
      catch_data, sp, catch_type_val,
      uid_col = uid_col, species_col = species_col,
      type_col = type_col, count_col = count_col
    )
  })
  counts <- do.call(rbind, per_species)
  if (length(species_vals) == 1L || nrow(counts) == 0L) {
    return(counts)
  }
  agg <- stats::aggregate(counts$count, by = list(uid = counts$uid), FUN = sum)
  names(agg) <- c("uid", "count")
  agg
}

# Which catch species each recorded sought value covers -- and a refusal for
# any value nothing can be said about (GH #723).
#
# A sought value that no catch row carries, of any fate, is one of two things
# the catch table cannot tell apart: a label that can never match ("sunfish
# spp.", "anything", a "Walleye"/"walleye" split), whose while-sought rate is
# undefined, or a real species no party caught, whose rate is a true zero. The
# join used to fill both with 0, so a group target read as a precise zero with
# SE 0. Reporting NA instead would wipe out the true zeros, so neither default
# is safe: the user declares each such value in `sought_species`, mapping a
# group to its species or a species to itself to confirm the zero.
#
# Checked against every fate, not the one being summarised: a walleye party
# that caught walleye but harvested none has a real HWS of zero.
#' @noRd
resolve_sought_species <- function(sought_species, sought, catch_species, call) {
  sought_vals <- unique(as.character(sought[!is.na(sought)]))
  if (!is.null(sought_species)) {
    keys <- names(sought_species)
    ok_values <- vapply(sought_species, function(v) {
      is.character(v) && length(v) > 0L && !anyNA(v) && all(nzchar(v)) &&
        anyDuplicated(v) == 0L
    }, logical(1))
    well_formed <- is.list(sought_species) && !is.null(keys) && all(nzchar(keys)) &&
      anyDuplicated(keys) == 0L && all(ok_values)
    if (!well_formed) {
      creel_abort(c(
        "{.arg sought_species} must be a named list of character vectors.",
        "x" = "Each element must name each catch species once, with no {.code NA}:
               a repeated species would be counted twice.",
        "i" = "Each name is a sought value; each element the catch species it covers,
               e.g. {.code list(`sunfish spp.` = c(\"bluegill\", \"pumpkinseed\"))}."
      ), class = "creel_error_invalid_input", call = call)
    }
    stray <- setdiff(keys, sought_vals)
    if (length(stray) > 0L) {
      creel_abort(c(
        "{.arg sought_species} names {length(stray)} value{?s} no interview sought.",
        "x" = "Not a sought value: {.val {stray}}.",
        "i" = "Names must match the {.field species_sought} values exactly."
      ), class = "creel_error_invalid_input", call = call)
    }
  }
  catch_vals <- unique(as.character(catch_species[!is.na(catch_species)]))
  unmatched <- setdiff(sought_vals, c(catch_vals, names(sought_species)))
  if (length(unmatched) > 0L) {
    creel_abort(c(
      "{length(unmatched)} sought value{?s} match{?es/} no species in the catch table.",
      "x" = "Unmatched: {.val {unmatched}}.",
      "i" = "A group label covers no species until it is mapped to them; a real
             species nobody caught is a true zero. The catch table cannot tell the
             two apart.",
      "i" = "Declare each in {.arg sought_species}: a group as
             {.code `sunfish spp.` = c(\"bluegill\", \"pumpkinseed\")}, a species
             nobody caught as {.code muskellunge = \"muskellunge\"}. A target that
             is really unknown belongs as {.code NA} in the interview data."
    ), class = "creel_error_sought_unmatched", call = call)
  }
  sought_map <- stats::setNames(as.list(sought_vals), sought_vals)
  sought_map[match(names(sought_species), sought_vals)] <- sought_species
  sought_map
}

# Turn per-interview target counts into a grouped rate table. Shared by
# summarize_cws_rates() and summarize_hws_rates(), which differ only in which
# catch type their caller filtered to.
#
# An interview whose SOUGHT SPECIES was never recorded is excluded from the rate
# and counted in `n_unknown_target` instead of being scored as a zero.
#
# Why it cannot stay a zero: the numerator counts fish of the species the party
# was targeting. With no target recorded, nothing in the catch table can match,
# so the interview falls through the join exactly as a party that caught none of
# its target does -- and the fill downstream turned both into 0. That asserted
# these parties caught none of something nobody recorded. Measured on the
# shipped example data, blanking the sought species on 7 of 22 interviews took
# the boat group's mean rate from 0.393 to 0.254 with N unchanged at 9: no row
# dropped, no group missing, no warning (GH #336).
#
# Why excluding is not automatically right either: the estimand becomes "rate
# among parties with a known target", which equals the rate among all parties
# only if the target went unrecorded independently of what was caught. That is
# an assumption about the data, not about the code, so `n_unknown_target` is
# reported beside every rate and the reader is left able to judge it.
#
# Counts come from EVERY interview and the rate only from the usable ones, so a
# group made entirely of unknown-target interviews still gets a row -- with
# N = 0 and an NA rate -- rather than vanishing, which is the failure GH #333
# had just finished fixing.
#' @noRd
summarize_rate_by_group <- function(interviews, agg, uid_col, ss_col, ae_col,
                                    by_vars, conf_level) {
  # Step 3: Join back to ALL interviews to preserve zeros
  interview_base <- interviews[, unique(c(uid_col, ss_col, ae_col, by_vars)), drop = FALSE]
  interview_base <- merge(
    interview_base,
    agg,
    by.x = uid_col,
    by.y = ".uid",
    all.x = TRUE
  )
  # Recorded BEFORE the fill below, which cannot tell the two join misses apart.
  unknown_target <- is.na(interview_base[[ss_col]])

  # An interview absent from the catch table caught none of the target: that is
  # what add_catch() documents, so the join miss is a real zero and not an
  # unknown. True only when the target IS recorded -- see `unknown_target`
  # above, which is why that mask is taken first (GH #317, GH #336).
  interview_base$.target_count[is.na(interview_base$.target_count)] <- 0

  # Step 4: an effort that is not positive cannot produce a rate.
  #
  # Zero is a real record -- a party interviewed before it started fishing --
  # and a negative one is a data error that add_interviews() already warns
  # about, as it does for negative catch. Either way there is no rate to be had,
  # so both are excluded and COUNTED rather than dropped without trace. Until
  # GH #339 these interviews vanished: a table could report 20 of 22 interviews
  # with nothing in it to say the other two existed.
  #
  # Kept in `interview_base` rather than subset away, so the counts below can
  # see them and the group they belong to cannot disappear with them.
  nonpositive_effort <- !is.na(interview_base[[ae_col]]) & interview_base[[ae_col]] <= 0

  # Step 5: Compute per-interview rate
  interview_base$.rate <- interview_base$.target_count / interview_base[[ae_col]]

  # Step 6: Group and compute summary statistics
  # `aggregate(by = )` drops a row whose grouping value is NA, so an interview
  # with no recorded value for a `by` column left the result entirely: the
  # groups that remained lost their own members and their rates were computed on
  # the survivors. Measured on the shipped example data, blanking 7 of 22
  # angler types moved the boat group's mean rate from 0.393 to 0.762 while the
  # table still looked complete (GH #333). The rate for an unrecorded GROUP is
  # itself determinable -- it comes from those interviews' own catch and effort
  # -- so the group is reported, not blanked.
  group_cols <- if (length(by_vars) > 0) {
    lapply(by_vars, function(v) label_unknown_group(interview_base[[v]], v))
  } else {
    list(rep("all", nrow(interview_base)))
  }
  names(group_cols) <- if (length(by_vars) > 0) by_vars else ".group"
  merge_by <- if (length(by_vars) > 0) by_vars else ".group"

  # An interview cannot produce a rate without an effort to divide by, and
  # add_interviews() permits effort to be unrecorded. A single such interview
  # used to turn the WHOLE group's mean into NA -- mean() of anything including
  # an NA rate is NA -- while N went on counting it. Same treatment as an
  # unrecorded target: excluded from the rate, counted where it can be seen.
  #
  # The exclusion categories are kept mutually exclusive, in a fixed precedence
  # -- unknown target, then unknown effort, then non-positive effort -- so the
  # four counts add back up to the group's interviews and an interview missing
  # more than one thing is counted once.
  unknown_effort <- is.na(interview_base[[ae_col]]) & !unknown_target
  nonpositive_effort <- nonpositive_effort & !unknown_target & !unknown_effort
  used <- !unknown_target & !unknown_effort & !nonpositive_effort

  # Counts over every interview, usable or not, so no group can disappear.
  count_agg <- stats::aggregate(
    data.frame(
      N                     = used,
      n_unknown_target      = unknown_target,
      n_unknown_effort      = unknown_effort,
      n_nonpositive_effort  = nonpositive_effort
    ),
    by  = group_cols,
    FUN = sum
  )

  if (any(used)) {
    used_groups <- lapply(group_cols, function(g) g[used])
    names(used_groups) <- names(group_cols)
    mean_agg <- stats::aggregate(interview_base$.rate[used], by = used_groups, FUN = mean)
    sd_agg   <- stats::aggregate(interview_base$.rate[used], by = used_groups, FUN = stats::sd)
    names(mean_agg)[ncol(mean_agg)] <- "mean_rate"
    names(sd_agg)[ncol(sd_agg)] <- "sd_rate"
    # all.x so a group with nothing usable keeps its row and reports NA.
    result <- merge(count_agg, mean_agg, by = merge_by, all.x = TRUE)
    result <- merge(result, sd_agg, by = merge_by, all.x = TRUE)
  } else {
    result <- count_agg
    result$mean_rate <- NA_real_
    result$sd_rate <- NA_real_
  }

  # Step 7: SE and CI via t-distribution
  result$se <- result$sd_rate / sqrt(result$N)
  t_crit <- stats::qt((1 + conf_level) / 2, df = pmax(result$N - 1, 1))
  # A rate is bounded below by zero; the symmetric t bound is not.
  result$ci_lower <- pmax(0, result$mean_rate - t_crit * result$se)
  result$ci_upper <- result$mean_rate + t_crit * result$se
  result$sd_rate <- NULL

  # A group with no usable interview has no rate of any kind. Blanked together
  # so an N of 0 cannot leave an se or an interval behind it.
  empty <- result$N == 0L
  if (any(empty)) {
    for (col in c("mean_rate", "se", "ci_lower", "ci_upper")) {
      result[[col]][empty] <- NA_real_
    }
  }

  # Drop .group column when no by variables
  if (length(by_vars) == 0) {
    result$.group <- NULL
  }

  result$N <- as.integer(result$N)
  result$n_unknown_target <- as.integer(result$n_unknown_target)
  result$n_unknown_effort <- as.integer(result$n_unknown_effort)
  result$n_nonpositive_effort <- as.integer(result$n_nonpositive_effort)

  result <- finish_unknown_groups(result, by_vars)
  row.names(result) <- NULL
  result
}

#' Compute harvested-while-sought (HWS) rates by group
#'
#' @description
#' Computes mean harvested-while-sought rates (fish per angler-hour) for
#' anglers targeting each species. For each interview, the rate is:
#' \code{harvested_count / angler_effort} where \code{harvested_count} is the
#' total number of fish harvested (kept) of the species the angler was seeking,
#' and \code{angler_effort} is angler-hours (effort x n_anglers, standardized
#' at design time by \code{\link{add_interviews}}).
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' computes a simple arithmetic mean over sampled interviews. It does NOT apply
#' survey weighting by sampling effort or effort stratum. For pressure-weighted
#' extrapolated estimates use \code{\link{estimate_harvest_rate}}.
#'
#' The catch filter ensures only species the angler was targeting are counted
#' (i.e., rows in \code{design$catch} where \code{catch_type == "harvested"}
#' and \code{species == species_sought}).
#'
#' @param design A \code{creel_design} object with interviews attached via
#'   \code{\link{add_interviews}} (with \code{species_sought}) and species
#'   catch data attached via \code{\link{add_catch}}.
#' @section Unrecorded grouping values:
#' An interview whose value for a \code{by} column was not recorded is reported
#' under \code{"Unknown"}, sorted last, rather than dropped. Dropping it removed
#' the interview from the result entirely, so the remaining groups lost their
#' own members and their rates were computed on the survivors -- on the shipped
#' example data that moved one group's mean rate from 0.393 to 0.762 while the
#' table still looked complete.
#'
#' A group with no interview left to rate -- which happens when every one of its
#' members had an unrecorded target, see below -- reports \code{NA} for
#' \code{mean_rate}, \code{se} and the interval, and keeps its row rather than
#' disappearing.
#'
#' @section Interviews with an unrecorded sought species:
#' These are \strong{excluded} from the rate and counted in
#' \code{n_unknown_target}.
#'
#' The numerator counts fish of the species the party was targeting. With no
#' target recorded nothing in the catch table can match, so such an interview
#' falls through the join exactly as a party that caught none of its target
#' does, and it used to be scored the same way -- as a zero. That asserted these
#' parties caught none of something nobody recorded, and it dragged down every
#' group they belonged to: on the shipped example data, blanking the sought
#' species on 7 of 22 interviews took the boat group's mean rate from
#' \code{0.393} to \code{0.254} with \code{N} unchanged at 9.
#'
#' Excluding them makes the estimand \strong{the rate among parties with a
#' known target}. That equals the rate among all parties only if the target went
#' unrecorded independently of what was caught, which is an assumption about the
#' data rather than about the code -- so \code{n_unknown_target} is reported
#' beside every rate and a reader can judge it. A party that genuinely caught
#' none of a \emph{recorded} target is a real zero and still counts, per
#' \code{\link{add_catch}}.
#'
#' An interview whose \strong{effort} was not recorded is treated the same way
#' and counted in \code{n_unknown_effort}. A rate needs an effort to divide by,
#' and one unrecorded effort used to turn the whole group's mean into
#' \code{NA} while \code{N} went on counting it. The two counts are mutually
#' exclusive, target first, so an interview missing both is counted once.
#'
#' An effort that is not \strong{positive} cannot produce a rate either, and
#' those interviews are counted in \code{n_nonpositive_effort}. A zero is a
#' real record -- a party interviewed before it started fishing -- and a
#' negative one is a data error that \code{\link{add_interviews}} already warns
#' about; neither yields a rate. They used to be dropped with no trace at all,
#' so a table could report 20 of 22 interviews with nothing in it to say the
#' other two existed.
#'
#' \code{N} therefore counts the interviews that produced a rate, and the
#' accounting closes:
#'
#' \preformatted{N + n_unknown_target + n_unknown_effort + n_nonpositive_effort
#'   == interviews in the group}
#'
#' The three exclusion counts are mutually exclusive, in that precedence, so an
#' interview missing more than one thing is counted once.
#'
#' A column holding both unrecorded values and the literal value
#' \code{"Unknown"} warns: the two are pooled into one row and cannot be told
#' apart in the output.
#'
#' @param by Optional tidy selector for grouping columns from
#'   \code{design$interviews}. Common choices:
#'   \code{by = species_sought} (HWS-03),
#'   \code{by = c(month, species_sought)} (HWS-02),
#'   \code{by = c(month, angler_type, species_sought)} (HWS-01).
#'   When \code{NULL}, returns a single overall rate across all interviews.
#' @param conf_level Numeric confidence level for the t-interval.
#'   Default 0.95.
#'
#' @inheritParams summarize_cws_rates
#' @inheritSection summarize_cws_rates Sought values that match no catch species
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_hws_rates", "data.frame")} and columns:
#'   grouping columns (if any), \code{N} (integer, interviews per group that
#'   produced a rate), \code{n_unknown_target} (integer, interviews excluded
#'   because their sought species was not recorded), \code{n_unknown_effort}
#'   (integer, interviews excluded because their effort was not recorded),
#'   \code{n_nonpositive_effort} (integer, interviews excluded because their
#'   effort was zero or negative),
#'   \code{mean_rate} (numeric, mean fish/angler-hour, \code{NA} when
#'   \code{N} is 0), \code{se} (numeric, standard error), \code{ci_lower},
#'   \code{ci_upper} (t-interval; \code{ci_lower} is clamped at 0 because a
#'   rate cannot be negative).
#'
#' @seealso [summarize_cws_rates()], [estimate_harvest_rate()]
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_catch)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, species_sought = species_sought
#' )
#' d <- add_catch(d, example_catch,
#'   catch_uid = interview_id, interview_uid = interview_id,
#'   species = species, count = count, catch_type = catch_type
#' )
#' summarize_hws_rates(d, by = species_sought)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_hws_rates <- function(design, by = NULL, conf_level = 0.95,
                                sought_species = NULL) {
  summarize_sought_rates(
    design, rlang::enquo(by), "harvested", "creel_summary_hws_rates", conf_level,
    call = rlang::caller_env(), fn_env = rlang::current_env(),
    sought_species = sought_species
  )
}

#' Compute released-while-sought (RWS) rates by group
#'
#' @description
#' Computes mean released-while-sought rates (fish per angler-hour) for anglers
#' targeting each species. For each interview, the rate is
#' \code{released_count / angler_effort}, where \code{released_count} is the
#' number of fish released of the species the angler was seeking and
#' \code{angler_effort} is angler-hours (effort x n_anglers, standardized at
#' design time by \code{\link{add_interviews}}). It completes the
#' while-sought trio with [summarize_cws_rates()] and [summarize_hws_rates()].
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' computes a simple arithmetic mean over sampled interviews. It does NOT apply
#' survey weighting by sampling effort or effort stratum. For pressure-weighted
#' extrapolated estimates use \code{\link{estimate_release_rate}}.
#'
#' Released fish are read from \code{"released"} rows in \code{design$catch},
#' exactly as [estimate_release_rate()] reads them: a pair with no released row
#' released none of that species. Where every pair records its catch as
#' harvested + released (the \code{"caught"} row left to be inferred), each
#' party's RWS rate is its CWS rate minus its HWS rate, and so are the group
#' means, since all three use the same interviews and exclusions.
#'
#' @param by Optional tidy selector for grouping columns from
#'   \code{design$interviews}, e.g. \code{by = species_sought} or
#'   \code{by = c(month, angler_type, species_sought)}. When \code{NULL},
#'   returns a single overall rate across all interviews.
#' @inheritParams summarize_hws_rates
#' @inheritSection summarize_hws_rates Unrecorded grouping values
#' @inheritSection summarize_hws_rates Interviews with an unrecorded sought species
#' @inheritSection summarize_cws_rates Sought values that match no catch species
#'
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_rws_rates", "data.frame")} and the same columns as
#'   [summarize_hws_rates()].
#'
#' @seealso [summarize_cws_rates()], [summarize_hws_rates()],
#'   [estimate_release_rate()]
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_catch)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status, species_sought = species_sought
#' )
#' d <- add_catch(d, example_catch,
#'   catch_uid = interview_id, interview_uid = interview_id,
#'   species = species, count = count, catch_type = catch_type
#' )
#' summarize_rws_rates(d, by = species_sought)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_rws_rates <- function(design, by = NULL, conf_level = 0.95,
                                sought_species = NULL) {
  summarize_sought_rates(
    design, rlang::enquo(by), "released", "creel_summary_rws_rates", conf_level,
    call = rlang::caller_env(), fn_env = rlang::current_env(),
    sought_species = sought_species
  )
}

# CWS, HWS and RWS differ only in the catch fate they count (#558). They held
# byte-identical copies of this body until RWS was added; one body now serves
# all three, so a seam fixed for one cannot survive in another.
# `call` is the user's frame (for tidyselect errors), `fn_env` the exported
# function's (so a guard names summarize_cws_rates(), not this helper).
#' @noRd
summarize_sought_rates <- function(design, by_quo, catch_type_val, cls, conf_level,
                                   call, fn_env, sought_species = NULL) {
  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ), call = fn_env)
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found in design.",
      "x" = "The design object has no interview data.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ), call = fn_env)
  }

  # Guard 3a: angler_effort_col
  if (is.null(design$angler_effort_col)) {
    creel_abort(c(
      "No angler_effort column found in design.",
      "x" = "This should be set automatically by {.fn add_interviews}.",
      "i" = "Re-attach interviews with {.fn add_interviews}."
    ), call = fn_env)
  }

  # Guard 3b: species_sought_col
  if (is.null(design$species_sought_col)) {
    creel_abort(c(
      "No species_sought column found in design.",
      "x" = "Did you provide {.arg species_sought} in {.fn add_interviews}?"
    ), call = fn_env)
  }

  # Guard 3c: catch data (double-bracket, exact match)
  if (is.null(design[["catch"]])) {
    creel_abort(c(
      "No catch data found in design.",
      "i" = "Attach species catch data with {.fn add_catch} before calling this function."
    ), call = fn_env)
  }

  # Extract field names from design
  interviews <- design$interviews
  catch_data <- design[["catch"]]
  uid_col <- design$catch_interview_uid_col
  species_col <- design$catch_species_col
  count_col <- design$catch_count_col
  type_col <- design$catch_type_col
  ss_col <- design$species_sought_col
  ae_col <- design$angler_effort_col

  # Step 1: Resolve by columns from interviews
  if (!rlang::quo_is_null(by_quo)) {
    by_cols <- tidyselect::eval_select(
      # nolint: object_usage_linter
      by_quo,
      data = interviews,
      allow_rename = FALSE,
      allow_empty = FALSE,
      error_call = call
    )
    by_vars <- screen_by_vars(
      names(by_cols), by_quo, interviews, design,
      error_call = call
    )
  } else {
    by_vars <- character(0)
  }

  # Step 2: each interview's count of the species it sought, of this fate.
  # Every sought value must name a catch species or be declared (GH #723).
  sought_map <- resolve_sought_species(
    sought_species, interviews[[ss_col]], catch_data[[species_col]],
    call = fn_env
  )
  agg <- sought_target_counts( # nolint: object_usage_linter
    interviews, catch_data, catch_type_val,
    uid_col = uid_col, species_col = species_col, type_col = type_col,
    count_col = count_col, ss_col = ss_col, catch_uid_col = design$catch_uid_col,
    sought_map = sought_map
  )

  # Steps 3-7 are identical for CWS and HWS -- the only difference between the
  # two is which catch type Step 2 filtered to -- so they live in one place. The
  # two used to hold byte-identical copies of this block, which is how a seam
  # fixed in one twin comes to survive in the other.
  result <- summarize_rate_by_group(
    interviews   = interviews,
    agg          = agg,
    uid_col      = uid_col,
    ss_col       = ss_col,
    ae_col       = ae_col,
    by_vars      = by_vars,
    conf_level   = conf_level
  )

  class(result) <- c(cls, "data.frame")
  result
}


#' Compute length frequency distribution from creel interview data
#'
#' @description
#' Computes length frequency distributions (count, percent, cumulative percent)
#' from fish length data attached via \code{\link{add_lengths}}.
#' Supports all fish (\code{type = "catch"}), harvested fish
#' (\code{type = "harvest"}), and released fish (\code{type = "release"}).
#'
#' @details
#' \strong{Interview-based summary, not pressure-weighted.} This function
#' tabulates raw length measurements from sampled interviews without applying
#' survey weighting by sampling effort or effort stratum. For pressure-weighted
#' extrapolated estimates use \code{\link{estimate_catch_rate}} or
#' \code{\link{estimate_harvest_rate}}.
#'
#' \strong{Pre-binned release format:} When length data was attached with
#' \code{release_format = "binned"}, release rows have character bin labels
#' (e.g., \code{"350-400"}) and a count column. This function parses each bin
#' label into a numeric midpoint and expands by count before applying
#' \code{bin_width} binning. This allows a consistent \code{bin_width} to be
#' applied to both individual and pre-binned data.
#'
#' @param design A \code{creel_design} object with length data attached via
#'   \code{\link{add_lengths}}.
#' @param type Character string specifying which fish to include. One of
#'   \code{"catch"} (all fish, harvest + release combined), \code{"harvest"}
#'   (kept fish only), or \code{"release"} (released fish only).
#'   Default \code{"catch"}.
#' @param by Optional tidy selector for grouping columns from
#'   \code{design$lengths}. Common choice: \code{by = species}.
#'   When \code{NULL}, returns a single overall distribution.
#' @param bin_width Positive numeric specifying the width of each length bin
#'   in the same units as the length data (typically mm). Default \code{1}.
#'
#' @return A \code{data.frame} with class
#' @section Unrecorded grouping values:
#' A length record whose value for a \code{by} column was not recorded is
#' reported under \code{"Unknown"}, sorted last, rather than dropped. Dropping
#' it removed the record from the distribution entirely, taking its weight with
#' it -- and a binned release row carries a \emph{count} rather than one fish,
#' so six dropped rows cost eleven fish on the shipped example data. The
#' ungrouped total was never affected, which is what kept this invisible.
#'
#' \code{"Unknown"} labels the absence; nothing is imputed and it is never a
#' category anyone recorded. \code{sum(N)} equals the number of fish the
#' lengths frame describes, grouped or not.
#'
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_length_freq", "data.frame")} and columns:
#'   grouping columns (if any), \code{length_bin} (ordered factor),
#'   \code{N} (integer, fish count per bin), \code{percent} (numeric,
#'   percent of group total), \code{cumulative_percent} (numeric, within group).
#'   Only bins with N > 0 are returned. Percent values are rounded to 1
#'   decimal place.
#'
#' @seealso [add_lengths()], [summarize_cws_rates()], [summarize_hws_rates()]
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_lengths)
#' d <- creel_design(example_calendar, date = date, strata = day_type)
#' d <- add_interviews(d, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status
#' )
#' d <- add_lengths(d, example_lengths,
#'   length_uid = interview_id, interview_uid = interview_id,
#'   species = species, length = length,
#'   length_type = length_type, count = count,
#'   release_format = "binned"
#' )
#' summarize_length_freq(d, type = "harvest", by = species, bin_width = 25)
#' summarize_length_freq(d, type = "release", by = species)
#' summarize_length_freq(d, type = "catch")
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_length_freq <- function(design, type = "catch", by = NULL, bin_width = 1) {
  by_quo <- rlang::enquo(by)

  # Guard 1: type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: lengths attached (double-bracket avoids partial match against lengths_*)
  if (is.null(design[["lengths"]])) {
    creel_abort(c(
      "No length data found in design.",
      "x" = "The design object has no length data.",
      "i" = "Attach length data with {.fn add_lengths}."
    ))
  }

  # Guard 3: bin_width validation
  if (!is.numeric(bin_width) || length(bin_width) != 1L || bin_width <= 0) {
    creel_abort(c(
      "{.arg bin_width} must be a single positive number.",
      "x" = "{.arg bin_width} is {.val {bin_width}}."
    ))
  }

  # Validate type argument
  type <- match.arg(type, choices = c("catch", "harvest", "release"))

  # Extract design fields
  lengths_data <- design$lengths
  length_col <- design$lengths_length_col
  type_col <- design$lengths_type_col
  count_col <- design$lengths_count_col
  rel_format <- design$lengths_release_format

  # Resolve by columns from lengths data
  if (!rlang::quo_is_null(by_quo)) {
    by_cols <- tidyselect::eval_select(
      by_quo,
      data = lengths_data,
      allow_rename = FALSE,
      allow_empty = FALSE,
      error_call = rlang::caller_env()
    )
    by_vars <- screen_by_vars(
      names(by_cols), by_quo, lengths_data, design,
      extra_key_cols = design$lengths_uid_col,
      error_call = rlang::caller_env()
    )
  } else {
    by_vars <- character(0)
  }

  # Filter to requested type
  if (type == "harvest") {
    lengths_data <- lengths_data[lengths_data[[type_col]] == "harvest", , drop = FALSE]
  } else if (type == "release") {
    lengths_data <- lengths_data[lengths_data[[type_col]] == "release", , drop = FALSE]
  }
  # type == "catch": use all rows

  if (nrow(lengths_data) == 0) {
    creel_abort(c(
      "No length data found for {.arg type} = {.val {type}}.",
      "i" = "Check that {.fn add_lengths} included rows of this type."
    ))
  }

  # Build numeric lengths + weights (accounting for binned release format)
  harvest_rows <- lengths_data[lengths_data[[type_col]] == "harvest", , drop = FALSE]
  release_rows <- lengths_data[lengths_data[[type_col]] == "release", , drop = FALSE]

  # Helper: build numeric_lengths and weights vectors plus corresponding by-group values
  build_records <- function(rows, is_binned_release) {
    if (nrow(rows) == 0) {
      out <- list(
        lengths = numeric(0),
        weights = integer(0)
      )
      for (v in by_vars) {
        out[[v]] <- character(0)
      }
      return(out)
    }

    if (is_binned_release) {
      # Parse bin labels to midpoints in mm; weight = count
      midpoints <- release_bin_midpoints_mm( # nolint: object_usage_linter
        rows[[length_col]],
        design$lengths_release_bin_unit %||% "mm",
        design$lengths_release_bin_width
      )
      counts <- as.integer(rows[[count_col]])
      # Expand: rep each midpoint by its count; repeat by-group values similarly
      lengths <- rep(midpoints, times = counts)
      weights <- rep(1L, times = length(lengths))
      out <- list(lengths = lengths, weights = weights)
      for (v in by_vars) {
        out[[v]] <- rep(rows[[v]], times = counts)
      }
    } else {
      # Individual format: one fish per row, weight = 1
      lengths <- as.numeric(rows[[length_col]])
      weights <- rep(1L, times = length(lengths))
      out <- list(lengths = lengths, weights = weights)
      for (v in by_vars) {
        out[[v]] <- rows[[v]]
      }
    }
    out
  }

  harvest_records <- build_records(harvest_rows, is_binned_release = FALSE)
  release_records <- build_records(
    release_rows,
    is_binned_release = (rel_format == "binned" && nrow(release_rows) > 0)
  )

  # Combine harvest and release record lists
  all_lengths <- c(harvest_records$lengths, release_records$lengths)
  all_weights <- c(harvest_records$weights, release_records$weights)
  group_lists <- list()
  for (v in by_vars) {
    group_lists[[v]] <- c(harvest_records[[v]], release_records[[v]])
  }

  # Validate all_lengths after parsing
  if (any(is.na(all_lengths))) {
    creel_abort(c(
      "Non-numeric length values found after parsing.",
      "i" = "Check that harvest lengths are numeric and bin labels are parseable."
    ))
  }

  # Apply cut() binning
  max_len <- ceiling(max(all_lengths) / bin_width) * bin_width
  breaks <- seq(0, max_len + bin_width, by = bin_width)
  labels <- paste0("[", breaks[-length(breaks)], ",", breaks[-1], ")")
  bins <- cut(all_lengths, breaks = breaks, labels = labels, right = FALSE, include.lowest = TRUE)

  # Build a data frame of all records
  records_df <- data.frame(
    .length_bin = as.character(bins),
    .lower = breaks[as.integer(bins)],
    .weight = all_weights,
    stringsAsFactors = FALSE
  )
  for (v in by_vars) {
    # `aggregate(by = )` drops every row whose grouping value is NA, so a length
    # record with no recorded value for a `by` column left the distribution
    # entirely -- taking its weight with it. Measured on the shipped example
    # data, blanking `species` on 6 of 20 length rows took the total from 37
    # fish to 26: more than six, because a binned release row carries a COUNT
    # rather than one fish. The ungrouped total was unaffected, which is what
    # kept this invisible (GH #337).
    records_df[[v]] <- label_unknown_group(group_lists[[v]], v)
  }

  # Aggregate: N = sum(weight) per (by_vars + .length_bin)
  agg_by <- c(by_vars, ".length_bin", ".lower")
  agg_groups <- lapply(agg_by, function(v) records_df[[v]])
  names(agg_groups) <- agg_by

  n_agg <- stats::aggregate(records_df$.weight, by = agg_groups, FUN = sum)
  names(n_agg)[ncol(n_agg)] <- "N"

  # Sort ascending within each group: by lower bound then by-vars, with the
  # unrecorded group last rather than wherever "Unknown" happens to sort.
  for (v in by_vars) {
    n_agg[[v]] <- show_unknown_group(n_agg[[v]])
  }
  sort_keys <- c(
    lapply(by_vars, function(v) unknown_last(n_agg[[v]])),
    lapply(by_vars, function(v) n_agg[[v]]),
    list(n_agg$.lower)
  )
  # Interleave each by-var's "unknown last" key with the value it orders, then
  # the bin's lower bound, so a second grouping column cannot outrank the first.
  ord <- unlist(
    lapply(seq_along(by_vars), function(i) list(sort_keys[[i]], sort_keys[[length(by_vars) + i]])),
    recursive = FALSE
  )
  ord <- c(ord, list(n_agg$.lower))
  n_agg <- n_agg[do.call(order, ord), , drop = FALSE]

  # Keep only non-zero bins
  n_agg <- n_agg[n_agg$N > 0, , drop = FALSE]

  # Restore ordered factor for length_bin
  occupied_labels <- unique(n_agg$.length_bin)
  # Order occupied labels by .lower bound
  lower_map <- unique(n_agg[, c(".length_bin", ".lower"), drop = FALSE])
  lower_map <- lower_map[order(lower_map$.lower), ]
  ordered_labs <- lower_map$.length_bin[lower_map$.length_bin %in% occupied_labels]
  n_agg$.length_bin <- factor(n_agg$.length_bin, levels = ordered_labs, ordered = TRUE)

  # Compute percent and cumulative_percent within each group
  if (length(by_vars) > 0) {
    group_key <- do.call(paste, c(lapply(by_vars, function(v) n_agg[[v]]), sep = "\x1f"))
  } else {
    group_key <- rep("all", nrow(n_agg))
  }
  group_totals <- tapply(n_agg$N, group_key, sum)
  n_agg$percent <- round(n_agg$N / group_totals[match(group_key, names(group_totals))] * 100, 1)

  # cumulative_percent: cumsum within each group key (for-loop avoids ordering subtlety)
  n_agg$cumulative_percent <- NA_real_
  for (gk in unique(group_key)) {
    idx <- which(group_key == gk)
    n_agg$cumulative_percent[idx] <- cumsum(n_agg$percent[idx])
  }

  # Rename .length_bin -> length_bin and drop internal columns
  n_agg$length_bin <- n_agg$.length_bin
  n_agg$.length_bin <- NULL
  n_agg$.lower <- NULL

  # Final column order: by_vars, length_bin, N, percent, cumulative_percent
  result <- n_agg[, c(by_vars, "length_bin", "N", "percent", "cumulative_percent"), drop = FALSE]
  result$N <- as.integer(result$N)
  row.names(result) <- NULL

  class(result) <- c("creel_summary_length_freq", "data.frame")
  result
}

# ---- summary.creel_estimates -------------------------------------------------

#' Summarise creel survey estimates as a formatted table
#'
#' @description
#' `summary.creel_estimates()` converts a `creel_estimates` object into a
#' `creel_summary` table with human-readable column names, suitable for
#' display or export.
#'
#' @param object A `creel_estimates` object returned by `estimate_effort()`,
#'   `estimate_catch_rate()`, `estimate_harvest_rate()`,
#'   `estimate_total_catch()`, or `estimate_total_harvest()`.
#' @param digits Integer number of significant digits for numeric columns
#'   (default: 4).
#' @param ... Additional arguments (currently ignored).
#'
#' @return A `creel_summary` S3 object (a list) with components:
#'   \item{table}{A `data.frame` with columns: any grouping variables,
#'     `Estimate`, `SE`, `CI Lower`, `CI Upper`, `N`.}
#'   \item{method}{Character string — the estimation method.}
#'   \item{variance_method}{Character string — the variance method.}
#'   \item{conf_level}{Numeric confidence level (e.g. 0.95).}
#'
#' @seealso [estimate_effort()], [estimate_catch_rate()],
#'   [estimate_harvest_rate()]
#'
#' @examples
#' data(example_calendar)
#' data(example_counts)
#' data(example_interviews)
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_counts(design, example_counts)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status
#' )
#'
#' est <- estimate_effort(design)
#' summary(est)
#' as.data.frame(summary(est))
#'
#' @family "Reporting & Diagnostics"
#' @export
summary.creel_estimates <- function(object, digits = 4L, ...) {
  est <- object$estimates

  # Identify group columns (everything except the estimate columns)
  est_cols <- c(
    "estimate",
    "se",
    "ci_lower",
    "ci_upper",
    "n",
    "se_between",
    "se_within"
  )
  group_cols <- setdiff(names(est), est_cols)

  # Build the human-readable table
  tbl <- data.frame(row.names = seq_len(nrow(est)))

  # Prepend group columns
  for (gc in group_cols) {
    tbl[[gc]] <- est[[gc]]
  }

  # Round numeric estimate columns
  fmt <- function(x) signif(x, digits = digits)
  tbl[["Estimate"]] <- fmt(est[["estimate"]])
  tbl[["SE"]] <- fmt(est[["se"]])
  tbl[["CI Lower"]] <- fmt(est[["ci_lower"]])
  tbl[["CI Upper"]] <- fmt(est[["ci_upper"]])
  tbl[["N"]] <- est[["n"]]

  new_creel_summary(
    table = tbl,
    method = object$method,
    variance_method = object$variance_method,
    conf_level = object$conf_level
  )
}

#' @noRd
new_creel_summary <- function(table, method, variance_method, conf_level) {
  structure(
    list(
      table = table,
      method = method,
      variance_method = variance_method,
      conf_level = conf_level
    ),
    class = "creel_summary"
  )
}


#' Tabulate boat composition by month and day type
#'
#' @description
#' Computes the percentage of boats that are angler boats from raw count data,
#' grouped by calendar month and day type. Formula:
#' \code{mean(angler_boats / (angler_boats + non_ang_boats))} per group. The
#' day type column is resolved from the design's strata: a stratum named
#' \code{day_type} when the design declares one, otherwise the first stratum
#' column, with a message when the design declares more than one. An inferred
#' column whose values each fall in one month of the year (a composite stratum
#' such as \code{"04_weekday"}) is refused when at least two months each hold
#' two or more of its values; pass \code{day_type_col} to name the day type.
#'
#' @details
#' Count-based summary, not interview-weighted. Rows where
#' \code{angler_boats + non_ang_boats == 0} are excluded from ratio computation.
#'
#' @param design A \code{creel_design} object with counts attached via
#'   \code{\link{add_counts}}.
#' @param schema A \code{creel_schema} object with \code{angler_boats_col} and
#'   \code{non_ang_boats_col} set.
#' @param day_type_col Name of the column holding the day type, as a single
#'   string. When \code{NULL} (the default) it is resolved from the design's
#'   strata as described above.
#'
#' @section Count events that yield no share:
#' A count event contributes an angler-boat share only when the boats were
#' counted and the total is positive. Both exclusions are real -- an unrecorded
#' count has no share to give, and a total of zero makes the ratio undefined
#' while a negative one is a data error -- and both used to happen with no trace
#' that the event had occurred.
#'
#' They are now counted in \code{n_unknown_boats} and
#' \code{n_nonpositive_boats}, and
#' the accounting closes:
#'
#' \preformatted{n_events + n_unknown_boats + n_nonpositive_boats
#'   == count events in that month and day type}
#'
#' A month and day type whose every event was excluded keeps its row, reporting
#' \code{NA} for \code{pct_angler_boats} rather than disappearing.
#'
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_boat_composition", "data.frame")} and columns:
#'   \code{month} (full month name), \code{day_type}, \code{n_events}
#'   (integer, count events that yielded a share), \code{n_unknown_boats}
#'   (integer, events excluded because a boat count was not recorded),
#'   \code{n_nonpositive_boats} (integer, events excluded because the boat
#'   total was zero or negative), \code{pct_angler_boats} (numeric, 1 decimal, \code{NA} when
#'   \code{n_events} is 0).
#'
#' @examples
#' counts_df <- data.frame(
#'   date         = as.Date(c("2024-05-01", "2024-05-04",
#'                            "2024-06-01", "2024-06-08")),
#'   day_type     = c("weekday", "weekend", "weekday", "weekend"),
#'   angler_boats = c(3L, 2L, 4L, 1L),
#'   non_ang_boats = c(1L, 2L, 1L, 3L),
#'   count        = c(10L, 12L, 9L, 8L)
#' )
#' cal <- data.frame(
#'   date     = counts_df$date,
#'   day_type = counts_df$day_type
#' )
#' d <- suppressWarnings(
#'   creel_design(cal, date = date, strata = day_type)
#' )
#' d <- suppressWarnings(
#'   add_counts(d, counts_df, count_col = count)
#' )
#' s <- creel_schema(
#'   survey_type    = "instantaneous",
#'   angler_boats_col  = "angler_boats",
#'   non_ang_boats_col = "non_ang_boats"
#' )
#' summarize_boat_composition(d, s)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_boat_composition <- function(design, schema, day_type_col = NULL) {
  # Guard 1: design type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: counts attached
  if (is.null(design$counts)) {
    creel_abort(c(
      "No count data found in design.",
      "x" = "The design object has no count data in the {.field $counts} slot.",
      "i" = "Attach counts with {.fn add_counts}."
    ))
  }

  # Guard 3a: angler_boats_col in schema
  if (is.null(schema$angler_boats_col)) {
    creel_abort(c(
      "No {.field angler_boats_col} found in schema.",
      "x" = "{.arg schema} has no {.field angler_boats_col} mapping.",
      "i" = "Set {.code angler_boats_col} in {.fn creel_schema}."
    ))
  }

  # Guard 3b: non_ang_boats_col in schema
  if (is.null(schema$non_ang_boats_col)) {
    creel_abort(c(
      "No {.field non_ang_boats_col} found in schema.",
      "x" = "{.arg schema} has no {.field non_ang_boats_col} mapping.",
      "i" = "Set {.code non_ang_boats_col} in {.fn creel_schema}."
    ))
  }

  ab_col <- schema$angler_boats_col
  nb_col <- schema$non_ang_boats_col

  counts <- design$counts

  # Extract dates and compute month labels
  dates <- counts[[design$date_col]]
  month_chr <- format(dates, "%B")
  month_num <- format(dates, "%m")

  # Which stratum is the day type? strata_cols[1] is a declaration order, not a
  # definition (GH #221).
  strata_col <- resolve_day_type_col(
    design, day_type_col, counts, "design$counts"
  )
  day_type <- counts[[strata_col]]

  ab <- counts[[ab_col]]
  nb <- counts[[nb_col]]
  total_boats <- ab + nb

  # A count event yields an angler-boat share only when the boats were counted
  # and some were present. Both exclusions are real, and both used to happen
  # invisibly.
  #
  # `keep <- (ab + nb) > 0` was the whole of it, and an NA in either column made
  # that comparison NA. An NA subscript does not drop a row -- it selects a
  # PHANTOM all-NA one (GH #324's shape) -- so the event survived the subset
  # with an NA month and an NA day type, and `aggregate(by = )` then dropped it
  # for having an NA grouping value. Two mechanisms chained, neither of them
  # visible: on a 12-day fixture, three unrecorded boat counts took the event
  # total to 9 and moved a reported share from 73.4% to 76.7% (GH #337).
  #
  # Nothing is subset away now. The counts are taken over every event and the
  # share only over the usable ones, so no month or day type can disappear with
  # the events it happened to contain.
  # `total_boats <= 0`, not `== 0`. A negative count is a data error, and with
  # `ab = -2, nb = 1` the total is -1 -- non-zero, so an equality test calls it
  # usable and it yields a share of 200%. The old `keep <- (ab + nb) > 0`
  # excluded it; restoring that test is what keeps an impossible percentage out
  # of the table.
  unknown_boats <- is.na(total_boats)
  nonpositive_boats <- !unknown_boats & total_boats <= 0
  usable <- !unknown_boats & !nonpositive_boats

  working <- data.frame(
    month = month_chr,
    month_num = month_num,
    day_type = day_type,
    ratio = ifelse(usable, ab / total_boats, NA_real_),
    usable = usable,
    unknown_boats = unknown_boats,
    nonpositive_boats = nonpositive_boats,
    stringsAsFactors = FALSE
  )

  group_by <- list(month = working$month, day_type = working$day_type)

  # Counts over every event, usable or not, so no group can disappear.
  agg_n <- stats::aggregate(
    data.frame(
      n_events        = working$usable,
      n_unknown_boats = working$unknown_boats,
      n_nonpositive_boats = working$nonpositive_boats
    ),
    by  = group_by,
    FUN = sum
  )

  usable_rows <- working[working$usable, , drop = FALSE]
  if (nrow(usable_rows) > 0L) {
    agg_mean <- stats::aggregate(
      usable_rows$ratio,
      by = list(month = usable_rows$month, day_type = usable_rows$day_type),
      FUN = mean
    )
    names(agg_mean)[names(agg_mean) == "x"] <- "mean_ratio"
    # all.x so a month/day-type whose every event was excluded keeps its row.
    result <- merge(agg_n, agg_mean, by = c("month", "day_type"), all.x = TRUE)
  } else {
    result <- agg_n
    result$mean_ratio <- NA_real_
  }

  # Convert to percent, round to 1 decimal
  result$pct_angler_boats <- round(result$mean_ratio * 100, 1)
  result$n_events <- as.integer(result$n_events)
  result$n_unknown_boats <- as.integer(result$n_unknown_boats)
  result$n_nonpositive_boats <- as.integer(result$n_nonpositive_boats)
  result$mean_ratio <- NULL

  # Merge sort key and order by month then day_type
  sort_map <- unique(data.frame(
    month = working$month,
    month_num = working$month_num,
    stringsAsFactors = FALSE
  ))
  result <- merge(result, sort_map, by = "month")
  result <- result[order(result$month_num, result$day_type), ]
  result$month_num <- NULL
  row.names(result) <- NULL

  class(result) <- c("creel_summary_boat_composition", "data.frame")
  result
}

#' @title Tabulate interviews by zip code of origin
#'
#' @description
#' Counts and computes the percent of interviews by angler zip code of origin.
#' NA zip codes appear as an explicit "Unknown" row. Percent denominator is
#' total interviews including NA rows.
#'
#' @param design A \code{creel_design} object with interviews attached via
#'   \code{\link{add_interviews}}.
#' @param zip_col Name of the interview column holding the angler zip code.
#'   Defaults to \code{"zip_code"}. Name whatever your source calls it -- no
#'   organisation's raw field name is assumed.
#'
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_zip", "data.frame")} and columns:
#'   \code{zip_code} (character), \code{n} (integer), \code{pct} (numeric,
#'   1 decimal). NA zip codes appear as \code{"Unknown"}. Percent denominator
#'   is total interviews including NA.
#'
#' @details
#' Interview-based summary, not pressure-weighted. NA zip codes appear as an
#' explicit "Unknown" row for data quality visibility. Sort order: "Unknown"
#' last; remaining rows sorted by \code{n} descending.
#'
#' @examples
#' data(example_calendar, package = "tidycreel")
#' data(example_interviews, package = "tidycreel")
#' example_interviews$zip_code <- rep_len(
#'   c("68502", "68502", NA, "68508", NA),
#'   nrow(example_interviews)
#' )
#' d <- suppressWarnings(
#'   creel_design(example_calendar, date = date, strata = day_type)
#' )
#' d <- suppressWarnings(
#'   add_interviews(d, example_interviews,
#'     catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'     trip_status = trip_status, trip_duration = trip_duration,
#'     angler_type = angler_type, angler_method = angler_method,
#'     species_sought = species_sought, n_anglers = n_anglers, refused = refused
#'   )
#' )
#' summarize_by_zip(d)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_by_zip <- function(design, zip_col = "zip_code") {
  # Guard 1: design type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found.",
      "x" = "The design object has no interviews in the {.field $interviews} slot.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: the named zip column is present
  if (!is.character(zip_col) || length(zip_col) != 1L || !nzchar(zip_col)) {
    creel_abort("{.arg zip_col} must be a single non-empty column name.")
  }
  if (!zip_col %in% names(design$interviews)) {
    creel_abort(c(
      "No {.field {zip_col}} column found in interviews.",
      "x" = "Column {.field {zip_col}} is absent from {.code design$interviews}.",
      "i" = "Name the zip code column with {.arg zip_col}."
    ))
  }

  zip_vals <- design$interviews[[zip_col]]
  total_n <- length(zip_vals)

  # Replace NA with "Unknown" before tabulating
  zip_vals[is.na(zip_vals)] <- "Unknown"

  counts_tbl <- as.data.frame(table(zip_code = zip_vals), stringsAsFactors = FALSE)
  names(counts_tbl)[names(counts_tbl) == "Freq"] <- "n"
  counts_tbl$n <- as.integer(counts_tbl$n)
  counts_tbl$pct <- round(100 * counts_tbl$n / total_n, 1)

  # Sort: Unknown last, remaining rows by n descending
  known <- counts_tbl[counts_tbl$zip_code != "Unknown", ]
  unknown <- counts_tbl[counts_tbl$zip_code == "Unknown", ]
  known <- known[order(-known$n), ]
  counts_tbl <- rbind(known, unknown)
  row.names(counts_tbl) <- NULL

  class(counts_tbl) <- c("creel_summary_zip", "data.frame")
  counts_tbl
}

#' @title Tabulate interviews by county of origin
#'
#' @description
#' Maps angler zip codes to a county and state, then counts and computes the
#' percent of interviews by county. NA or unmappable zip codes appear as an
#' explicit "Unknown" row.
#'
#' @param design A \code{creel_design} object with interviews attached via
#'   \code{\link{add_interviews}}.
#' @param zip_col Name of the interview column holding the angler zip code.
#'   Defaults to \code{"zip_code"}. Text or whole numbers; a number is read as
#'   a 5-digit code, so \code{2134} is \code{"02134"}.
#' @param lookup The zip-to-county table. \code{NULL} (the default) uses
#'   \code{\link{zip_county}}, built from the Census Bureau's 2020 ZCTA-county
#'   relationship file. Otherwise a data frame with columns \code{zip},
#'   \code{county} and \code{state}, one row per zip and no missing values,
#'   such as a USPS-based crosswalk or one that assigns PO-box zips your
#'   anglers use.
#'
#' @return A \code{data.frame} with class
#'   \code{c("creel_summary_county", "data.frame")} and columns:
#'   \code{county} (character), \code{state} (character), \code{n} (integer),
#'   \code{pct} (numeric, 1 decimal). Counties are kept apart by state, so
#'   Washington County, MN and Washington County, NE are two rows. NA or
#'   unmappable zip codes appear as county \code{"Unknown"} with state
#'   \code{NA}.
#'
#' @details
#' Interview-based summary, not pressure-weighted. No state filter is applied;
#' out-of-state anglers receive their actual county and state. Sort order:
#' "Unknown" last; remaining rows sorted by \code{n} descending.
#'
#' The default lookup has one county per ZIP Code Tabulation Area (ZCTA). A
#' ZCTA that crosses a county line goes to the county holding most of its land
#' area, which need not be where most of its people live; see
#' \code{\link{zip_county}}. ZCTAs are not USPS ZIP codes: PO-box-only and
#' single-organisation ZIPs have no ZCTA and are reported as "Unknown", with a
#' message giving how many interviews that affected. Pass \code{lookup} to map
#' them.
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#'
#' # The shipped interviews carry no zip code, so add one to demonstrate the
#' # mapping. Two NAs are left in on purpose: an unmappable zip is reported as
#' # "Unknown" rather than dropped.
#' interviews_zip <- example_interviews
#' interviews_zip$zip_code <- rep(
#'   c("68502", "68508", NA), length.out = nrow(interviews_zip)
#' )
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_interviews(design, interviews_zip,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status
#' )
#'
#' summarize_by_county(design)
#'
#' # Your own crosswalk, for example one that places a PO-box zip
#' my_lookup <- data.frame(
#'   zip = c("68502", "68508"),
#'   county = c("Lancaster County", "Lancaster County"),
#'   state = "NE"
#' )
#' summarize_by_county(design, lookup = my_lookup)
#'
#' @family "Reporting & Diagnostics"
#' @export
summarize_by_county <- function(design, zip_col = "zip_code", lookup = NULL) {
  # Guard 1: design type check
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  # Guard 2: interviews attached
  if (is.null(design$interviews)) {
    creel_abort(c(
      "No interviews found.",
      "x" = "The design object has no interviews in the {.field $interviews} slot.",
      "i" = "Attach interviews with {.fn add_interviews}."
    ))
  }

  # Guard 3: the named zip column is present
  if (!is.character(zip_col) || length(zip_col) != 1L || !nzchar(zip_col)) {
    creel_abort("{.arg zip_col} must be a single non-empty column name.")
  }
  if (!zip_col %in% names(design$interviews)) {
    creel_abort(c(
      "No {.field {zip_col}} column found in interviews.",
      "x" = "Column {.field {zip_col}} is absent from {.code design$interviews}.",
      "i" = "Name the zip code column with {.arg zip_col}."
    ))
  }

  census_lookup <- is.null(lookup)
  lookup <- county_lookup(lookup)
  zip_vals <- zip_key(design$interviews[[zip_col]], zip_col)
  total_n <- length(zip_vals)

  idx <- match(zip_vals, lookup$zip)
  unmapped <- sum(!is.na(zip_vals) & is.na(idx))
  if (unmapped > 0L) {
    cli::cli_inform(c(
      "i" = paste(
        "{unmapped} interview{?s} ha{?s/ve} a zip code not in the lookup;",
        "reported as {.val {unknown_group_label()}}."
      ),
      if (census_lookup) {
        c(" " = "PO-box and single-organisation ZIPs have no Census ZCTA. Pass {.arg lookup} to map them.")
      }
    ))
  }

  # Group on county AND state: county names repeat across states (GH #376).
  county_vals <- ifelse(is.na(idx), unknown_group_label(), lookup$county[idx])
  state_vals <- ifelse(is.na(idx), NA_character_, lookup$state[idx])
  key <- paste(county_vals, state_vals, sep = "\r")
  first <- !duplicated(key)
  counts_tbl <- data.frame(
    county = county_vals[first],
    state = state_vals[first],
    n = as.integer(tabulate(match(key, key[first]), nbins = sum(first))),
    stringsAsFactors = FALSE
  )
  counts_tbl$pct <- round(100 * counts_tbl$n / total_n, 1)

  # Sort: Unknown last, remaining rows by n descending
  is_unknown <- counts_tbl$county == unknown_group_label() & is.na(counts_tbl$state)
  known <- counts_tbl[!is_unknown, ]
  known <- known[order(-known$n, known$county, known$state), ]
  counts_tbl <- rbind(known, counts_tbl[is_unknown, ])
  row.names(counts_tbl) <- NULL

  class(counts_tbl) <- c("creel_summary_county", "data.frame")
  counts_tbl
}

# Zip codes as 5-digit lookup keys (GH #376). A numeric zip would index a named
# vector by POSITION, and a stored integer has lost its leading zero
# (02134 -> 2134); a factor's codes are not its labels.
#' @noRd
zip_key <- function(x, what) {
  if (is.numeric(x)) {
    known <- x[!is.na(x)]
    # Not whole, negative (a -9999 missing-data code) or over 5 digits: no
    # zip, so refuse rather than report it as an unmapped "Unknown".
    bad <- known[known != round(known) | known < 0 | known > 99999]
    if (length(bad) > 0L) {
      creel_abort(
        c(
          "{.field {what}} holds numbers that are not 5-digit zip codes.",
          "x" = "Invalid value{?s}: {.val {utils::head(unique(bad), 5)}}.",
          "i" = "Store zip codes as 5-digit text, or as whole numbers from 0 to 99999."
        ),
        class = "creel_error_invalid_input"
      )
    }
    return(ifelse(is.na(x), NA_character_, sprintf("%05.0f", x)))
  }
  as.character(x)
}

# The zip -> county + state table summarize_by_county() matches against:
# zip_county by default, or a caller's table, checked so a zip maps to exactly
# one county.
#' @noRd
county_lookup <- function(lookup) {
  if (is.null(lookup)) {
    return(tidycreel::zip_county)
  }
  if (!is.data.frame(lookup)) {
    creel_abort(
      "{.arg lookup} must be a data frame, not {.cls {class(lookup)[1]}}.",
      class = "creel_error_invalid_input"
    )
  }
  missing_cols <- setdiff(c("zip", "county", "state"), names(lookup))
  if (length(missing_cols) > 0L) {
    creel_abort(
      c(
        "{.arg lookup} must have columns {.field zip}, {.field county} and {.field state}.",
        "x" = "Missing: {.field {missing_cols}}."
      ),
      class = "creel_error_invalid_input"
    )
  }
  zip <- zip_key(lookup$zip, "lookup$zip")
  county <- as.character(lookup$county)
  state <- as.character(lookup$state)
  # A missing state would merge same-named counties again (GH #376).
  bad <- is.na(zip) | is.na(county) | !nzchar(county) | is.na(state) | !nzchar(state)
  if (any(bad)) {
    creel_abort(
      c(
        "Every {.arg lookup} row needs a zip, a county and a state.",
        "x" = "{sum(bad)} row{?s} {?has/have} a missing zip, county or state."
      ),
      class = "creel_error_invalid_input"
    )
  }
  dup <- unique(zip[duplicated(zip)])
  if (length(dup) > 0L) {
    creel_abort(
      c(
        "Each zip must appear once in {.arg lookup}, so it maps to one county.",
        "x" = "{length(dup)} zip{?s} appear{?s/} more than once, e.g. {.val {utils::head(dup, 3)}}."
      ),
      class = "creel_error_invalid_input"
    )
  }
  data.frame(
    zip = zip, county = county, state = state,
    stringsAsFactors = FALSE
  )
}
