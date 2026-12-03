# autoplot-methods.R — ggplot2 autoplot for creel_estimates
# PLOT-01 through PLOT-05

#' @importFrom ggplot2 autoplot
#' @importFrom rlang .data
NULL

#' Plot creel survey estimates with ggplot2
#'
#' @description
#' `autoplot.creel_estimates()` produces a point-and-errorbar plot from a
#' `creel_estimates` object. For ungrouped estimates a single point with
#' confidence interval is shown. For grouped estimates (when `by` was
#' supplied to the estimation function) each group level gets its own point,
#' colour-coded and positioned along the x-axis.
#'
#' Returns a **ggplot2** object, which the package imports, so nothing extra
#' needs installing.
#'
#' @param object A `creel_estimates` object.
#' @param title Optional character string for the plot title. Defaults to
#'   a human-readable description of the estimation method.
#' @param theme Character string selecting the plot theme. Use `"default"`
#'   (default) for [ggplot2::theme_bw()], or `"creel"` for [theme_creel()] and
#'   package-standard colours. Neither inherits a theme set with
#'   [ggplot2::theme_set()]; add your own with `+` if you need it.
#' @param ... Additional arguments (currently unused).
#'
#' @return A `ggplot` object.
#'
#' @seealso [estimate_effort()], [estimate_catch_rate()],
#'   [tidycreel::summary.creel_estimates()]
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
#' ggplot2::autoplot(est)
#'
#' est_grp <- estimate_effort(design, by = day_type)
#' ggplot2::autoplot(est_grp)
#'
#' @family "Visualisation"
#' @export
autoplot.creel_estimates <- function(object, title = NULL, theme = c("default", "creel"), ...) {
  theme <- match.arg(theme)
  theme_obj <- if (theme == "creel") theme_creel() else ggplot2::theme_bw() # nolint: object_usage_linter
  # Human-readable method label
  method_label <- switch(
    object$method,
    total = "Total Effort",
    "ratio-of-means-cpue" = "CPUE (Ratio-of-Means)",
    "mean-of-ratios-cpue" = "CPUE (Mean-of-Ratios)",
    "mean-of-ratios-truncated-cpue" = "CPUE (Truncated Mean-of-Ratios)",
    "ratio-of-means-hpue" = "HPUE (Ratio-of-Means)",
    "mean-of-ratios-hpue" = "HPUE (Mean-of-Ratios)",
    "mean-of-ratios-truncated-hpue" = "HPUE (Truncated Mean-of-Ratios)",
    "mean-of-ratios-rpue" = "RPUE (Mean-of-Ratios)",
    "mean-of-ratios-truncated-rpue" = "RPUE (Truncated Mean-of-Ratios)",
    "ratio-of-means-cpue-per-angler" = "CPUE per Angler (Ratio-of-Means)",
    "mean-of-ratios-cpue-per-angler" = "CPUE per Angler (Mean-of-Ratios)",
    "ratio-of-means-hpue-per-angler" = "HPUE per Angler (Ratio-of-Means)",
    "product-total-catch" = "Total Catch",
    "product-total-harvest" = "Total Harvest",
    "ht-total-catch" = "Total Catch",
    "ht-total-harvest" = "Total Harvest",
    "ht-total-release" = "Total Release",
    object$method
  )

  # The axis says what the number is measured in only when tidycreel derived it.
  # A hardcoded unit here is the poster-label problem the carried unit exists to
  # replace: it would keep reading "angler-hours" for a quantity that is not.
  unit_label <- object$unit %||% NA_character_
  axis_label <- if (is.na(unit_label)) {
    method_label
  } else {
    paste0(method_label, " (", unit_label, ")")
  }

  effort_target <- object$effort_target %||% NULL
  if (!is.null(title)) {
    plot_title <- title
  } else if (
    !is.null(effort_target) &&
      method_label %in% c("Total Effort", "Total Catch", "Total Harvest", "Total Release")
  ) {
    plot_title <- paste0(method_label, " (", effort_target, ")")
  } else {
    plot_title <- method_label
  }

  conf_pct <- paste0(round(object$conf_level * 100L), "% CI")
  caption_text <- if (!is.null(effort_target) && nzchar(effort_target)) {
    paste0(conf_pct, " | Effort target: ", effort_target)
  } else {
    conf_pct
  }
  est <- object$estimates

  # Identify group columns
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

  if (length(group_cols) == 0L) {
    # Ungrouped: single point
    point_colour <- if (theme == "creel") creel_palette()[["primary"]] else "black" # nolint: object_usage_linter
    plot_df <- data.frame(
      label = method_label,
      estimate = est$estimate,
      ci_lower = est$ci_lower,
      ci_upper = est$ci_upper
    )
    p <- ggplot2::ggplot(
      plot_df,
      ggplot2::aes(
        x = .data[["label"]], # nolint: object_usage_linter
        y = .data[["estimate"]],
        ymin = .data[["ci_lower"]],
        ymax = .data[["ci_upper"]]
      )
    ) +
      ggplot2::geom_point(size = 3L, colour = point_colour) +
      ggplot2::geom_errorbar(width = 0.2, colour = point_colour) +
      ggplot2::labs(
        x = NULL,
        y = axis_label,
        title = plot_title,
        caption = caption_text
      ) +
      theme_obj
  } else {
    # Grouped: one point per group row
    grp_col <- group_cols[[1L]]
    plot_df <- data.frame(
      group = as.character(est[[grp_col]]),
      estimate = est$estimate,
      ci_lower = est$ci_lower,
      ci_upper = est$ci_upper
    )
    p <- ggplot2::ggplot(
      plot_df,
      ggplot2::aes(
        x = .data[["group"]], # nolint: object_usage_linter
        y = .data[["estimate"]],
        ymin = .data[["ci_lower"]],
        ymax = .data[["ci_upper"]],
        color = .data[["group"]]
      )
    ) +
      ggplot2::geom_point(size = 3L) +
      ggplot2::geom_errorbar(width = 0.2) +
      ggplot2::labs(
        x = grp_col,
        y = axis_label,
        color = grp_col,
        title = plot_title,
        caption = caption_text
      ) +
      ggplot2::theme(legend.position = "none")

    if (theme == "creel") {
      p <- p +
        ggplot2::scale_colour_manual(
          values = unname(creel_palette(length(unique(plot_df$group)))) # nolint: object_usage_linter
        ) +
        theme_obj
    } else {
      p <- p +
        ggplot2::scale_colour_brewer(palette = "Set2") +
        theme_obj
    }
  }

  p
}

#' Plot a weighted length distribution with ggplot2
#'
#' @description
#' `autoplot.creel_length_distribution()` renders weighted length-frequency
#' estimates as a histogram-style bar chart. Ungrouped results are shown as a
#' single distribution; grouped results are faceted by the grouping variables.
#'
#' @param object A `creel_length_distribution` object returned by
#'   [est_length_distribution()].
#' @param title Optional plot title. Defaults to a title derived from the
#'   estimated fish type (`catch`, `harvest`, or `release`).
#' @param theme Character string selecting the plot theme. Use `"default"`
#'   (default) for [ggplot2::theme_bw()], or `"creel"` for [theme_creel()] and
#'   package-standard colours. Neither inherits a theme set with
#'   [ggplot2::theme_set()]; add your own with `+` if you need it.
#' @param ... Additional arguments (currently unused).
#'
#' @return A `ggplot` object.
#'
#' @seealso [est_length_distribution()]
#'
#' @examples
#' data(example_calendar)
#' data(example_interviews)
#' data(example_catch)
#' data(example_lengths)
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_counts(design, example_counts)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished, harvest = catch_kept,
#'   trip_status = trip_status
#' )
#' # Species catch is required to group by species: length totals are scaled
#' # onto the reported catch, and only this table records it per species.
#' design <- add_catch(design, example_catch,
#'   catch_uid = interview_id, interview_uid = interview_id,
#'   species = species, count = count, catch_type = catch_type
#' )
#' design <- add_lengths(design, example_lengths,
#'   length_uid = interview_id, interview_uid = interview_id,
#'   species = species, length = length, length_type = length_type,
#'   count = count, release_format = "binned"
#' )
#'
#' ld <- est_length_distribution(design, by = species, bin_width = 25)
#' ggplot2::autoplot(ld)
#'
#' @family "Visualisation"
#' @export
autoplot.creel_length_distribution <- function(
  object,
  title = NULL,
  theme = c("default", "creel"),
  ...
) {
  theme <- match.arg(theme)
  theme_obj <- if (theme == "creel") theme_creel() else ggplot2::theme_bw() # nolint: object_usage_linter
  type_label <- switch(
    attr(object, "type"),
    catch = "Catch",
    harvest = "Harvest",
    release = "Release",
    "Length"
  )

  if (is.null(title)) {
    title <- paste(type_label, "Length Distribution")
  }

  conf_level <- attr(object, "conf_level")
  conf_pct <- if (!is.null(conf_level)) {
    paste0(round(conf_level * 100L), "% CI")
  } else {
    NULL
  }

  by_vars <- attr(object, "by_vars")
  plot_df <- as.data.frame(object)
  plot_df$length_bin <- factor(
    plot_df$length_bin,
    levels = levels(object$length_bin),
    ordered = TRUE
  )

  if (is.null(by_vars) || length(by_vars) == 0L) {
    fill_colour <- if (theme == "creel") creel_palette()[["accent"]] else "#2c7fb8" # nolint: object_usage_linter
    p <- ggplot2::ggplot(
      plot_df,
      ggplot2::aes(
        x = .data[["length_bin"]], # nolint: object_usage_linter
        y = .data[["estimate"]]
      )
    ) +
      ggplot2::geom_col(fill = fill_colour, alpha = 0.9) +
      ggplot2::labs(
        x = "Length bin",
        y = "Weighted frequency",
        title = title,
        caption = conf_pct
      ) +
      theme_obj +
      ggplot2::theme(
        axis.text.x = ggplot2::element_text(angle = 45, hjust = 1)
      )
  } else {
    plot_df$.group_label <- do.call(
      paste,
      c(lapply(by_vars, function(v) plot_df[[v]]), sep = " / ")
    )

    p <- ggplot2::ggplot(
      plot_df,
      ggplot2::aes(
        x = .data[["length_bin"]], # nolint: object_usage_linter
        y = .data[["estimate"]],
        fill = .data[[".group_label"]]
      )
    ) +
      ggplot2::geom_col(show.legend = FALSE, alpha = 0.9) +
      ggplot2::facet_wrap(
        ggplot2::vars(.data[[".group_label"]]),
        scales = "free_y"
      ) +
      ggplot2::labs(
        x = "Length bin",
        y = "Weighted frequency",
        title = title,
        caption = conf_pct
      ) +
      theme_obj +
      ggplot2::theme(
        axis.text.x = ggplot2::element_text(angle = 45, hjust = 1)
      )

    if (theme == "creel") {
      p <- p +
        ggplot2::scale_fill_manual(
          values = unname(creel_palette(length(unique(plot_df$.group_label)))) # nolint: object_usage_linter
        )
    }
  }

  p
}

#' Plot a creel schedule as a ggplot2 tile calendar
#'
#' @description
#' `autoplot.creel_schedule()` produces a monthly tile calendar showing sampled
#' dates coloured by day type (weekday / weekend) and unsampled dates in grey.
#' Multiple months are shown as faceted panels.
#'
#' Returns a **ggplot2** object, which the package imports, so nothing extra
#' needs installing.
#'
#' @param object A `creel_schedule` object from [generate_schedule()] or
#'   [generate_bus_schedule()].
#' @param title Optional character string for the plot title. Defaults to
#'   `"Creel Schedule"`.
#' @param ... Additional arguments (currently unused).
#'
#' @return A `ggplot` object.
#'
#' @seealso [generate_schedule()], [print.creel_schedule()],
#'   [write_schedule()]
#'
#' @examples
#' sched <- generate_schedule(
#'   start_date = "2024-06-01", end_date = "2024-07-31",
#'   n_periods = 1,
#'   sampling_rate = c(weekday = 0.3, weekend = 0.6),
#'   seed = 42
#' )
#' ggplot2::autoplot(sched)
#'
#' @family "Visualisation"
#' @export
autoplot.creel_schedule <- function(object, title = "Creel Schedule", ...) {
  rlang::check_installed("lubridate")
  # Reconstruct full season from min/max date in the schedule
  min_date <- min(object$date)
  max_date <- max(object$date)

  all_days <- data.frame(
    date = seq(
      lubridate::floor_date(min_date, "month"),
      lubridate::ceiling_date(max_date, "month") - 1L,
      by = "1 day"
    )
  )

  # Join with schedule to flag sampled days and day_type
  all_days$sampled <- all_days$date %in% object$date
  all_days$day_type <- ifelse(
    all_days$sampled,
    object$day_type[match(all_days$date, object$date)],
    NA_character_
  )
  # If circuit_id column is present, use it as fill; otherwise use day_type
  has_circuit <- "circuit_id" %in% names(object)
  if (has_circuit) {
    all_days$circuit_id <- ifelse(
      all_days$sampled,
      object$circuit_id[match(all_days$date, object$date)],
      NA_character_
    )
    all_days$fill_group <- ifelse(
      all_days$sampled,
      all_days$circuit_id,
      "unsampled"
    )
  } else {
    all_days$fill_group <- ifelse(
      all_days$sampled,
      all_days$day_type,
      "unsampled"
    )
  }

  # Calendar geometry: week column (0=Sun..6=Sat) + week-of-month row
  all_days$wday <- lubridate::wday(all_days$date, week_start = 7L) - 1L
  month_floor <- lubridate::floor_date(all_days$date, "month")
  first_wday <- lubridate::wday(month_floor, week_start = 7L) - 1L
  all_days$week_row <- as.integer(
    floor((lubridate::mday(all_days$date) - 1L + first_wday) / 7L)
  )
  all_days$week_row <- -all_days$week_row # invert so row 0 is at top

  # Month facet label
  all_days$month_label <- format(month_floor, "%B %Y")

  # Day-of-month label (shown only for sampled days)
  all_days$day_label <- ifelse(
    all_days$sampled,
    as.character(lubridate::mday(all_days$date)),
    ""
  )

  # Weekday header labels
  wday_labels <- c("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")

  p <- ggplot2::ggplot(
    all_days,
    ggplot2::aes(
      # nolint: object_usage_linter
      x = .data[["wday"]], # nolint: object_usage_linter
      y = .data[["week_row"]],
      fill = .data[["fill_group"]]
    )
  ) +
    ggplot2::geom_tile(
      color = "white",
      linewidth = 0.5
    ) +
    ggplot2::geom_text(
      ggplot2::aes(label = .data[["day_label"]]), # nolint: object_usage_linter
      size = 2.5,
      color = "white",
      fontface = "bold"
    ) +
    ggplot2::scale_x_continuous(
      breaks = 0:6,
      labels = wday_labels,
      expand = c(0, 0)
    ) +
    ggplot2::scale_y_continuous(expand = c(0.05, 0.05))

  fill_scale <- if (has_circuit) {
    ggplot2::scale_fill_brewer(
      palette = "Set2",
      na.value = "#cccccc",
      name = "Circuit"
    )
  } else {
    # Canonical day types get fixed colors; additional special-period types
    # get creel_palette() colors so they don't render as unsampled grey.
    canonical_colors <- c(weekday = "#2c7bb6", weekend = "#d7191c")
    extra_types <- setdiff(
      unique(all_days$fill_group[all_days$fill_group != "unsampled"]),
      names(canonical_colors)
    )
    extra_colors <- if (length(extra_types) > 0L) {
      stats::setNames(creel_palette(length(extra_types)), extra_types)
    } else {
      character(0)
    }
    day_colors <- c(canonical_colors, extra_colors, unsampled = "#cccccc")
    ggplot2::scale_fill_manual(
      values = day_colors,
      na.value = "#cccccc",
      name = NULL
    )
  }

  p <- p +
    fill_scale +
    ggplot2::facet_wrap(
      ggplot2::vars(.data[["month_label"]]), # nolint: object_usage_linter
      ncol = 1L,
      scales = "free_y"
    ) +
    ggplot2::labs(
      title = title,
      x = NULL,
      y = NULL
    ) +
    ggplot2::theme_minimal() +
    ggplot2::theme(
      axis.text.y = ggplot2::element_blank(),
      axis.ticks.y = ggplot2::element_blank(),
      panel.grid = ggplot2::element_blank(),
      strip.text = ggplot2::element_text(face = "bold")
    )

  p
}

# ---- plot_design() -----------------------------------------------------------

#' Plot a creel survey design
#'
#' @description
#' Produces a quick visual summary of a `creel_design` object:
#'
#' - **Without counts attached** (`design$counts` is `NULL`): a bar chart
#'   showing the number of sampled days per stratum.
#' - **With counts attached**: a jitter + crossbar chart showing the
#'   distribution of count values per stratum. The crossbar is the stratum mean
#'   and a 95% t interval for it; a stratum with one sampled day has no interval.
#'
#' Both variants colour bars/points by stratum for easy differentiation.
#'
#' @param design A `creel_design` object created by [creel_design()].
#' @param title Optional character title. Defaults to
#'   `"Creel Design Summary"` (no counts) or `"Count Distribution by Stratum"`
#'   (with counts).
#' @param ... Additional arguments (currently ignored).
#'
#' @return A `ggplot` object.
#'
#' @seealso [creel_design()], [autoplot.creel_schedule()]
#'
#' @examples
#' data(example_calendar)
#' data(example_counts)
#'
#' # Without counts — stratum sample sizes
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' plot_design(design)
#'
#' # With counts — count distribution per stratum
#' design_with_counts <- add_counts(design, example_counts)
#' plot_design(design_with_counts)
#'
#' @family "Visualisation"
#' @export
plot_design <- function(design, title = NULL, ...) {
  # nolint: object_usage_linter
  if (!inherits(design, "creel_design")) {
    creel_abort(c(
      "{.arg design} must be a {.cls creel_design} object.",
      "x" = "{.arg design} is {.cls {class(design)[1]}}.",
      "i" = "Create a design with {.fn creel_design}."
    ))
  }

  strata_cols <- design$strata_cols

  # Build a combined stratum label when multiple strata columns are present
  .make_stratum <- function(df, cols) {
    if (length(cols) == 1L) {
      as.character(df[[cols]])
    } else {
      as.character(
        interaction(df[cols], sep = " / ", drop = TRUE)
      )
    }
  }

  strata_label <- if (length(strata_cols) == 1L) {
    strata_cols
  } else {
    paste(strata_cols, collapse = " / ")
  }

  if (is.null(design$counts)) {
    # ---- No counts: stratum sample-size bar chart ---------------------------
    # Days, not calendar rows: a calendar may carry several rows per date
    # (GH #440, as #436).
    pop <- stratum_population_days(dplyr::ungroup(design$calendar), strata_cols, design$date_col) # nolint: object_usage_linter
    n_per_strat <- data.frame(
      stratum = .make_stratum(pop, strata_cols),
      n_days = pop$.N_avail,
      stringsAsFactors = FALSE
    )

    plot_title <- if (!is.null(title)) title else "Creel Design Summary"

    ggplot2::ggplot(
      n_per_strat,
      ggplot2::aes(
        x = .data[["stratum"]], # nolint: object_usage_linter
        y = .data[["n_days"]], # nolint: object_usage_linter
        fill = .data[["stratum"]] # nolint: object_usage_linter
      )
    ) +
      ggplot2::geom_col(width = 0.6, colour = "white") +
      ggplot2::geom_text(
        ggplot2::aes(label = .data[["n_days"]]), # nolint: object_usage_linter
        vjust = -0.4,
        size = 3.5
      ) +
      ggplot2::scale_fill_brewer(palette = "Set2") +
      ggplot2::labs(
        title = plot_title,
        x = strata_label,
        y = "Calendar days",
        fill = strata_label
      ) +
      ggplot2::theme_bw() +
      ggplot2::theme(
        plot.title = ggplot2::element_text(face = "bold"),
        legend.position = "none"
      )
  } else {
    # ---- With counts: jitter + crossbar distribution per stratum -----------
    counts <- design$counts

    # Identify the count column (resolved and stored by add_counts())
    count_var <- resolve_count_col( # nolint: object_usage_linter
      counts = counts,
      excluded = c(
        design$date_col,
        design$strata_cols,
        design$psu_col,
        design$section_col
      ),
      count_col = design$count_col
    )

    plot_df <- data.frame(
      stratum = .make_stratum(counts, strata_cols),
      count = counts[[count_var]],
      stringsAsFactors = FALSE
    )
    plot_df <- plot_df[!is.na(plot_df$count), ]

    plot_title <- if (!is.null(title)) {
      title
    } else {
      paste0("Count Distribution by Stratum (", count_var, ")")
    }

    ggplot2::ggplot(
      plot_df,
      ggplot2::aes(
        x = .data[["stratum"]], # nolint: object_usage_linter
        y = .data[["count"]], # nolint: object_usage_linter
        colour = .data[["stratum"]] # nolint: object_usage_linter
      )
    ) +
      ggplot2::geom_jitter(
        width = 0.15,
        alpha = 0.6,
        size = 2
      ) +
      ggplot2::stat_summary(
        fun.data = mean_t_interval,
        geom = "crossbar",
        width = 0.4,
        colour = "black",
        fill = NA,
        linewidth = 0.5
      ) +
      ggplot2::scale_colour_brewer(palette = "Set2") +
      ggplot2::labs(
        title = plot_title,
        x = strata_label,
        y = count_var,
        colour = strata_label
      ) +
      ggplot2::theme_bw() +
      ggplot2::theme(
        plot.title = ggplot2::element_text(face = "bold"),
        legend.position = "none"
      )
  }
}

# The crossbar for plot_design(): the mean and a 95% t interval, as
# ggplot2::mean_cl_normal() gives. mean_cl_normal() needs Hmisc, which tidycreel
# does not declare; without it ggplot2 only warns "Computation failed in
# stat_summary()" and draws no crossbar, so the same arithmetic lives here.
mean_t_interval <- function(x, conf_level = 0.95) {
  x <- x[!is.na(x)]
  n <- length(x)
  m <- mean(x)
  if (n < 2L) {
    return(data.frame(y = m, ymin = NA_real_, ymax = NA_real_))
  }
  half <- stats::qt((1 + conf_level) / 2, df = n - 1L) * stats::sd(x) / sqrt(n)
  data.frame(y = m, ymin = m - half, ymax = m + half)
}
