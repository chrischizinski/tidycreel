# Totals with catch rates pooled more coarsely than effort (GH #389).
#
# A rate group pools the interviews of several effort cells -- bank anglers over
# a season block, say, while boat rates stay monthly -- and each cell's effort is
# multiplied by its group's rate. The standard product path
# (compute_stratum_product_sum()) cannot be reused for this by joining the
# pooled rate onto each cell. It treats every cell's rate as independent of
# every other's, so a rate shared by k cells would enter the variance as
# sum(E_c^2) Var(R) instead of (sum E_c)^2 Var(R), its interviews would be
# counted k times, and cells counted on the same drives (bank and boat) would
# be summed with no covariance. All three understate the SE silently.
#
# The estimator here, for a reported row r with rate groups g:
#
#   T_r      = sum_g E_rg R_g
#   Var(T_r) = Var_E(sum_g R_g E_rg)                    effort, at the estimated rates
#            + sum_g sum_h E_rg E_rh Cov(R_g, R_h)      rate, one shared error per group
#            - sum_g Var(E_rg) Var(R_g)                 Goodman (1960) unbiased form, floored at first order
#
# Rates of different groups come from disjoint interviews, but the interview
# variance is clustered on the survey day (GH #661), so groups interviewed on
# the same days -- bank and boat in one stratum -- covary through the day; their
# covariance comes from one svyby(covmat = TRUE) over the groups (GH #664).
# Groups in different strata share no day and have none. Rates are independent
# of the counts. The effort term is the variance of an effort
# total whose counts were each multiplied by their group's rate, so it is
# computed by the existing effort estimator on a reweighted copy of the design:
# between-day and within-day variance, the bank-boat covariance of units counted
# at the same occasions, and the shared party-size term all come from the code
# that already gets them right for effort.


#' Validate a rate-group mapping table against a design
#'
#' Internal. The keys are the design's strata columns and, optionally,
#' `angler_type`; exactly one other column names the group.
#'
#' @param design A `creel_design`.
#' @param rate_groups The user's mapping table.
#' @param call Calling environment for conditions.
#' @return A list: `map` (the table), `key_cols`, `group_col`.
#' @keywords internal
#' @noRd
resolve_rate_groups <- function(design, rate_groups, call = rlang::caller_env()) {
  if (!is.data.frame(rate_groups)) {
    creel_abort(
      "{.arg rate_groups} must be a data frame, not {.cls {class(rate_groups)[1]}}.",
      call = call, class = "creel_error_rate_groups"
    )
  }
  allowed_keys <- c(design$strata_cols, "angler_type")
  key_cols <- intersect(names(rate_groups), allowed_keys)
  group_col <- setdiff(names(rate_groups), allowed_keys)
  missing_strata <- setdiff(design$strata_cols, key_cols)
  if (length(missing_strata) > 0L) {
    creel_abort(
      c(
        "{.arg rate_groups} must name every stratum column.",
        "x" = "Missing: {.field {missing_strata}}.",
        "i" = "Each row maps one effort cell, so the table lists every cell, \\
               pooled or not. A table keyed by only some strata would map whole \\
               blocks of cells it never lists, and a missing cell could not be \\
               told from a pooled one."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }
  if (length(key_cols) == 0L || length(group_col) != 1L) {
    creel_abort(
      c(
        "{.arg rate_groups} must have key columns and exactly one group column.",
        "i" = "Key columns are the design's strata ({.field {design$strata_cols}}) \\
               and, optionally, {.field angler_type}.",
        "x" = "Key column{?s} found: {.field {key_cols}}.",
        "x" = "Other column{?s} found: {.field {group_col}}."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }
  groups <- rate_groups[[group_col]]
  if (anyNA(groups) || any(!nzchar(as.character(groups)))) {
    creel_abort(
      "{.arg rate_groups}${.field {group_col}} has an empty or missing group label.",
      call = call, class = "creel_error_rate_groups"
    )
  }
  # An NA key is allowed: it maps the cell whose value is unknown (an
  # interview whose angler type was not recorded, say), which group_key()
  # keeps distinct from every real label. Refusing it would leave such a cell
  # impossible to place, and so impossible to estimate.
  key <- group_key(rate_groups, key_cols) # nolint: object_usage_linter
  if (anyDuplicated(key)) {
    creel_abort(
      c(
        "{.arg rate_groups} maps the same cell more than once.",
        "x" = "A cell can use only one rate."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }
  if ("angler_type" %in% key_cols) {
    if (!"angler_type" %in% names(design$counts)) {
      creel_abort(
        c(
          "{.arg rate_groups} is keyed by {.field angler_type}, but the counts have no \\
           {.field angler_type} column.",
          "i" = "Build one row per count and angler type with \\
                 {.code derive_angler_count(by_type = TRUE)} and pass \\
                 {.field angler_type} in {.code add_counts(unit_cols = )}."
        ),
        call = call, class = "creel_error_rate_groups"
      )
    }
    if (is.null(design$angler_type_col)) {
      creel_abort(
        c(
          "{.arg rate_groups} is keyed by {.field angler_type}, but the interviews \\
           have no angler type.",
          "i" = "Pass {.arg angler_type} to {.fn add_interviews}."
        ),
        call = call, class = "creel_error_rate_groups"
      )
    }
  }
  rate_groups[[group_col]] <- as.character(groups)
  list(map = rate_groups, key_cols = key_cols, group_col = group_col)
}


#' Each row's rate group, by key
#'
#' @param df Counts, interviews or occasion rows.
#' @param spec From `resolve_rate_groups()`.
#' @param type_col The column holding angler type in `df`.
#' @return Character vector, `NA` where the row's cell is not in the map.
#' @keywords internal
#' @noRd
rate_group_of <- function(df, spec, type_col = "angler_type") {
  src <- df
  if ("angler_type" %in% spec$key_cols) {
    src[["angler_type"]] <- df[[type_col]]
  }
  spec$map[[spec$group_col]][
    match(group_key(src, spec$key_cols), group_key(spec$map, spec$key_cols)) # nolint: object_usage_linter
  ]
}


#' Put each count and interview in its rate group, refusing anything unmapped
#'
#' @return The design with `.rate_group` on its counts, occasion table,
#'   within-day variance table and interviews, and both surveys rebuilt.
#' @keywords internal
#' @noRd
attach_rate_groups <- function(design, spec, call = rlang::caller_env()) {
  count_group <- rate_group_of(design$counts, spec)
  if (anyNA(count_group)) {
    cells <- unique(group_key(design$counts[is.na(count_group), , drop = FALSE], spec$key_cols)) # nolint: object_usage_linter
    creel_abort(
      c(
        "{length(cells)} effort cell{?s} {?has/have} no rate group.",
        "x" = "Unmapped: {.val {gsub('\u001f', ' / ', cells, fixed = TRUE)}}.",
        "i" = "{cli::qty(length(cells))}Every effort cell needs a rate; add {?it/them} to {.arg rate_groups}. \\
               A cell without a rate has an unknown catch, not a zero one."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }
  # A row is in use if it places counts or interviews: an unknown-type row
  # may map interviews only, since counts are written with known types.
  used <- unique(c(
    group_key(design$counts, spec$key_cols), # nolint: object_usage_linter
    group_key(rate_group_key_frame(design$interviews, spec, design), spec$key_cols) # nolint: object_usage_linter
  ))
  unused <- setdiff(group_key(spec$map, spec$key_cols), used) # nolint: object_usage_linter
  if (length(unused) > 0L) {
    creel_abort(
      c(
        "{length(unused)} row{?s} of {.arg rate_groups} match{?es/} no effort cell.",
        "x" = "Unmatched: {.val {gsub('\u001f', ' / ', unused, fixed = TRUE)}}.",
        "i" = "Check the key values for typos: a row that places no count or \\
               interview usually means the row meant for that cell is missing."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }

  interview_group <- rate_group_of(design$interviews, spec, design$angler_type_col %||% "angler_type")
  if (anyNA(interview_group)) {
    cells <- unique(group_key( # nolint: object_usage_linter
      rate_group_key_frame(design$interviews[is.na(interview_group), , drop = FALSE], spec, design),
      spec$key_cols
    ))
    creel_abort(
      c(
        "{sum(is.na(interview_group))} interview{?s} fall{?s/} in no rate group.",
        "x" = "Cells: {.val {gsub('\u001f', ' / ', cells, fixed = TRUE)}}.",
        "i" = "{cli::qty(length(cells))}Their trips would be left out of every rate. Map the cell{?s} in \\
               {.arg rate_groups}, or correct the interviews' strata or angler type."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }

  design$counts$.rate_group <- count_group
  if (!is.null(design$within_day_counts)) {
    design$within_day_counts$.rate_group <- rate_group_of(design$within_day_counts, spec)
  }
  if (!is.null(design$within_day_var)) {
    design$within_day_var$.rate_group <- rate_group_of(design$within_day_var, spec)
  }
  design$survey <- construct_survey_design(design) # nolint: object_usage_linter
  interviews <- design$interviews
  interviews$.rate_group <- interview_group
  rebuild_interview_survey(design, interviews) # nolint: object_usage_linter
}


#' The interview columns a rate-group key reads, under the key's names
#' @keywords internal
#' @noRd
rate_group_key_frame <- function(df, spec, design) {
  out <- df
  if ("angler_type" %in% spec$key_cols) {
    out[["angler_type"]] <- df[[design$angler_type_col]]
  }
  out
}


#' One rate per group, from every trip in the group
#'
#' With `species_col`, one rate per species and group: each species' counts
#' zero-filled over every interview, so a species nobody in the group caught
#' has a known rate of zero, not a missing one.
#'
#' @return A data frame with `.rate_group`, `estimate`, `se`, `n`, and the
#'   species column first when `species_col` is given.
#' @keywords internal
#' @noRd
rate_group_rates <- function(design, metric, variance_method, conf_level, species_col = NULL) {
  # A group's rate still pools its strata's interviews unweighted; weighting
  # them by effort, which the total also multiplies by, is GH #697. Until then
  # the species path, which weights pooled rates by effort since #691, is
  # kept to the same rule as the all-species path here.
  old_pooling <- rate_pooling_state$off # nolint: object_usage_linter
  rate_pooling_state$off <- TRUE # nolint: object_usage_linter
  on.exit(rate_pooling_state$off <- old_pooling, add = TRUE) # nolint: object_usage_linter
  by <- ".rate_group"
  estimator <- design$total_estimator %||% "ratio-of-means"
  out <- if (is.null(species_col)) {
    res <- switch(metric,
      catch = cpue_for_stratum_product(design, by, variance_method, conf_level, covmat = TRUE), # nolint: object_usage_linter
      harvest = estimate_harvest_grouped(design, by, variance_method, conf_level, estimator, covmat = TRUE), # nolint: object_usage_linter
      release = rpue_for_stratum_product(design, by, variance_method, conf_level, covmat = TRUE) # nolint: object_usage_linter
    )
    vcov <- res$rate_vcov
    as.data.frame(res$estimates)
  } else {
    species_fn <- switch(metric,
      catch = estimate_cpue_species, # nolint: object_usage_linter
      harvest = estimate_hpue_species, # nolint: object_usage_linter
      release = estimate_release_rate_species # nolint: object_usage_linter
    )
    # validate = FALSE: the group floor was applied by the caller, once, to the
    # groups -- the same trips for every species.
    sp_out <- species_fn(
      design,
      species_col = species_col, interview_by_vars = by,
      variance_method = variance_method, conf_level = conf_level,
      estimator = estimator, validate = FALSE, covmat = TRUE
    )
    vcov <- attr(sp_out, "rate_vcov")
    as.data.frame(sp_out)
  }
  rates <- data.frame(
    .rate_group = as.character(out[[by]]),
    estimate = out$estimate,
    se = out$se,
    n = out$n,
    stringsAsFactors = FALSE
  )
  if (!is.null(species_col)) {
    rates <- cbind(stats::setNames(out[species_col], species_col), rates)
  }
  # The groups' covariance (one matrix, or one per species), in row order: the
  # groups share interview days, so their rates are correlated (GH #664).
  attr(rates, "rate_vcov") <- vcov
  rates
}


#' A copy of the design whose counts are each multiplied by their group's rate
#'
#' Every stored form of the count is scaled, because each one feeds a different
#' part of the effort variance: the per-unit counts (between-day), the raw
#' occasions (within-day, paired across units counted at the same times), the
#' per-unit within-day sums of squares (within-day, unpaired), and the party-size
#' basis (its derivative). All are linear in the count except the sums of
#' squares, which scale by the rate squared.
#'
#' @keywords internal
#' @noRd
reweight_counts_by_rate <- function(design, rates) {
  rate_of <- function(g) rates$estimate[match(g, rates$.rate_group)]
  counts <- design$counts
  count_var <- resolve_count_col( # nolint: object_usage_linter
    counts = counts,
    excluded = c(design$date_col, design$strata_cols, design$psu_col),
    count_col = design$count_col
  )
  r <- rate_of(counts$.rate_group)
  counts[[count_var]] <- counts[[count_var]] * r
  if ("expansion_basis" %in% names(counts)) {
    counts$expansion_basis <- counts$expansion_basis * r
  }
  design$counts <- counts
  if (!is.null(design$within_day_counts)) {
    design$within_day_counts$.value <- design$within_day_counts$.value *
      rate_of(design$within_day_counts$.rate_group)
  }
  if (!is.null(design$within_day_var)) {
    design$within_day_var$ss_d <- design$within_day_var$ss_d *
      rate_of(design$within_day_var$.rate_group)^2
  }
  design$survey <- construct_survey_design(design) # nolint: object_usage_linter
  design
}


#' Refuse rate groups on designs this version does not cover
#' @keywords internal
#' @noRd
refuse_rate_groups_design <- function(design, missing_rate, call = rlang::caller_env()) {
  type <- design$design_type %||% "instantaneous"
  if (type %in% c("bus_route", "ice")) {
    creel_abort(
      c(
        "{.arg rate_groups} does not apply to {.val {type}} designs.",
        "x" = "Their totals are Horvitz-Thompson sums, not effort x rate products, \\
               so there is no cell to give a pooled rate."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }
  if (type %in% c("aerial", "camera") || !is.null(design[["sections"]])) {
    what <- if (!is.null(design[["sections"]])) "sectioned" else type # nolint: object_usage_linter
    creel_abort(
      c(
        "{.arg rate_groups} is not yet available for {what} designs.",
        "i" = "It covers standard count designs with access or roving interviews (GH #389)."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }
  if (identical(missing_rate, "exclude")) {
    creel_abort(
      c(
        "{.code missing_rate = \"exclude\"} does not combine with {.arg rate_groups}.",
        "x" = "With rate groups every effort cell must have a rate, so there is no \\
               cell to exclude."
      ),
      call = call, class = "creel_error_rate_groups"
    )
  }
  invisible(NULL)
}


#' Effort with its conditions held back
#'
#' The reweighted design's counts are not the user's counts -- a rate of zero
#' makes every one of them zero -- so the checks they trigger would describe
#' data the user never supplied. The same checks run, and speak, on the
#' unweighted effort call beside it.
#' @keywords internal
#' @noRd
quietly_effort <- function(expr) {
  withCallingHandlers(
    expr,
    warning = function(w) invokeRestart("muffleWarning"),
    message = function(m) invokeRestart("muffleMessage")
  )
}


#' Entry point from the three total estimators
#'
#' Resolves `by` the way the standard product path does, splitting off a
#' species grouping, and hands over.
#' @keywords internal
#' @noRd
total_with_rate_groups <- function(
  design,
  by_quo,
  rate_groups,
  metric,
  variance_method,
  conf_level,
  target,
  product_variance,
  ci_type,
  call = rlang::caller_env()
) {
  validate_design_compatibility(design) # nolint: object_usage_linter
  by_vars <- character(0)
  species_col <- NULL
  if (!rlang::quo_is_null(by_quo)) {
    by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter
    species_col <- by_info$species_var
    if (!is.null(species_col)) {
      # The remaining grouping columns are resolved as count-side columns, as
      # for a total without species: effort is what they split.
      rest <- by_info$interview_vars
      by_quo <- if (length(rest) == 0L) rlang::quo(NULL) else rlang::quo(c(!!!rlang::syms(rest)))
    }
    if (!rlang::quo_is_null(by_quo)) {
      by_vars <- eval_select_count_by( # nolint: object_usage_linter
        by_quo, design,
        species_route = TRUE,
        error_call = call
      )
    }
  }
  estimate_total_rate_groups(
    design, metric, by_vars, rate_groups, variance_method, conf_level,
    target, product_variance, ci_type,
    species_col = species_col,
    call = call
  )
}


#' Total catch, harvest or release with rates pooled by rate group
#'
#' @param design A design already filtered to the requested trips, with
#'   `total_estimator` set.
#' @param metric `"catch"`, `"harvest"` or `"release"`.
#' @param by_vars Resolved grouping columns (may be empty), species excluded.
#' @param rate_groups The user's mapping table.
#' @param species_col The species column when `by` includes species, else
#'   `NULL`. Each species gets its own rate per group and its own total; the
#'   species rows are reported side by side, never summed, so no covariance
#'   between species is needed.
#' @return A `creel_estimates` object.
#' @keywords internal
#' @noRd
estimate_total_rate_groups <- function(
  design,
  metric,
  by_vars,
  rate_groups,
  variance_method,
  conf_level,
  target,
  product_variance,
  ci_type,
  species_col = NULL,
  call = rlang::caller_env()
) {
  spec <- resolve_rate_groups(design, rate_groups, call)
  design <- attach_rate_groups(design, spec, call)
  # The rate floor applies to the rate actually used: the group's, not the
  # cell's. A cell with three bank trips is fine inside a group with forty.
  validate_total_rate_floor( # nolint: object_usage_linter
    design, ".rate_group",
    type = if (identical(metric, "harvest")) "harvest" else "cpue"
  )
  rates <- rate_group_rates(design, metric, variance_method, conf_level, species_col)
  # A group's rate assumes its strata share one rate (GH #697).
  warn_rate_group_heterogeneity(design, metric, target)

  # Effort per (row, group): the E_rg the rate terms need. The same for every
  # species.
  cell_effort <- as.data.frame(estimate_effort_grouped( # nolint: object_usage_linter
    design, c(by_vars, ".rate_group"), variance_method, conf_level,
    target = target
  )$estimates)

  rate_vcov <- attr(rates, "rate_vcov")
  if (is.null(species_col)) {
    res <- rate_group_product(
      design, rates, cell_effort, by_vars, variance_method, conf_level,
      target, product_variance, ci_type
    )
    out <- res$estimates
    se_expansion <- res$se_expansion
    ci_df <- res$ci_df
  } else {
    all_species <- sort(unique(rates[[species_col]]))
    pieces <- lapply(all_species, function(sp) {
      sp_rates <- rates[rates[[species_col]] == sp, setdiff(names(rates), species_col), drop = FALSE]
      attr(sp_rates, "rate_vcov") <- rate_vcov[[as.character(sp)]]
      res <- rate_group_product(
        design, sp_rates, cell_effort, by_vars, variance_method, conf_level,
        target, product_variance, ci_type
      )
      est <- res$estimates
      est[[species_col]] <- rep(sp, nrow(est))
      list(
        estimates = est[c(species_col, setdiff(names(est), species_col))],
        se_expansion = res$se_expansion, ci_df = res$ci_df
      )
    })
    out <- dplyr::bind_rows(lapply(pieces, `[[`, "estimates"))
    ci_df <- unlist(lapply(pieces, `[[`, "ci_df"), use.names = FALSE)
    se_exp <- lapply(pieces, `[[`, "se_expansion")
    se_expansion <- if (all(vapply(se_exp, is.null, logical(1L)))) NULL else unlist(se_exp, use.names = FALSE)
    by_vars <- c(species_col, by_vars)
  }

  result <- new_creel_estimates( # nolint: object_usage_linter
    estimates = out,
    method = paste0("product-total-", metric),
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = if (length(by_vars) == 0L) NULL else by_vars,
    effort_target = target,
    estimator = reported_estimator(design), # nolint: object_usage_linter
    unit = product_total_unit(rate_unit(design), design$effort_unit), # nolint: object_usage_linter
    se_expansion = se_expansion,
    ci_df = ci_df
  )
  # The pooling, visible: which cells used which group's rate.
  attr(rates, "rate_vcov") <- NULL
  names(rates)[names(rates) == ".rate_group"] <- spec$group_col
  result$rate_groups <- list(map = spec$map, rates = tibble::as_tibble(rates))
  result
}


#' The covariance of the group rates the product uses
#'
#' Internal (GH #664). Off the diagonal, the `svyby(covmat = TRUE)` covariance,
#' but only between groups that share a stratum: strata are sampled
#' independently, so groups in disjoint strata share no day, and a replicate
#' method's finite draws must not invent a covariance between them. On the
#' diagonal, each rate's own reported variance, so a group's marginal term is
#' exactly the one the rate reports -- a bootstrap draw that leaves out one
#' sparse group drops that draw from the whole `svyby()` matrix, diagonal
#' included, and would otherwise change the variance of every other group.
#'
#' @param rates One rate per group, with the `rate_vcov` attribute.
#' @return A square matrix in the row order of `rates`.
#' @keywords internal
#' @noRd
shared_day_rate_vcov <- function(design, rates) {
  v <- attr(rates, "rate_vcov")
  if (!is.matrix(v) || nrow(v) != nrow(rates)) {
    creel_abort("Internal error: rate-group rates arrived without their covariance.", .internal = TRUE)
  }
  strata_cols <- design$strata_cols %||% character(0)
  if (length(strata_cols) > 0L && nrow(rates) > 1L) {
    iv <- design$interviews
    grp <- as.character(iv$.rate_group)
    stratum <- group_key(iv, strata_cols) # nolint: object_usage_linter
    strata_of <- lapply(rates$.rate_group, function(g) unique(stratum[grp == g]))
    for (a in seq_len(nrow(rates))) {
      for (b in seq_len(nrow(rates))) {
        if (a != b && length(intersect(strata_of[[a]], strata_of[[b]])) == 0L) v[a, b] <- 0
      }
    }
  }
  diag(v) <- rates$se^2
  v
}

#' The rate-group product for one set of group rates
#'
#' @param rates One rate per group: `.rate_group`, `estimate`, `se`, `n`.
#' @param cell_effort Effort per `by_vars` x `.rate_group` cell.
#' @return A list: `estimates` (tibble) and `se_expansion`.
#' @keywords internal
#' @noRd
rate_group_product <- function(
  design,
  rates,
  cell_effort,
  by_vars,
  variance_method,
  conf_level,
  target,
  product_variance,
  ci_type
) {
  idx <- match(as.character(cell_effort$.rate_group), rates$.rate_group)
  r_est <- rates$estimate[idx]
  r_var <- rates$se[idx]^2
  rate_vcov <- shared_day_rate_vcov(design, rates)
  # Goodman's (1960) unbiased estimator subtracts the cross-term, with the
  # first-order value as a floor, cell by cell -- exactly as
  # product_total_variance() does for a stratum, so one group per stratum
  # reproduces the standard total. Only the diagonal cross-term is subtracted:
  # the effort covariance between cells it would need for the off-diagonal
  # part is never formed here (it is inside the reweighted effort SE).
  goodman_cross <- if (identical(product_variance, "goodman")) {
    first_order <- r_est^2 * cell_effort$se^2 + cell_effort$estimate^2 * r_var
    cross <- cell_effort$se^2 * r_var
    ifelse(first_order - cross > 0, cross, 0)
  } else {
    # First-order variance subtracts no cross-term: a known zero, not a
    # missing one.
    rep(0, nrow(cell_effort))
  }

  # Var_E(sum_g R_g E_rg), from the effort estimator on reweighted counts.
  weighted <- reweight_counts_by_rate(design, rates)
  if (length(by_vars) == 0L) {
    w_result <- quietly_effort(estimate_effort_total( # nolint: object_usage_linter
      weighted, variance_method, conf_level,
      target = target
    ))
    row_key_w <- "all"
    row_key_c <- rep("all", nrow(cell_effort))
  } else {
    w_result <- quietly_effort(estimate_effort_grouped( # nolint: object_usage_linter
      weighted, by_vars, variance_method, conf_level,
      target = target
    ))
    row_key_w <- group_key(as.data.frame(w_result$estimates), by_vars) # nolint: object_usage_linter
    row_key_c <- group_key(cell_effort, by_vars) # nolint: object_usage_linter
  }
  w_df <- as.data.frame(w_result$estimates)

  sum_by_row <- function(x) unname(vapply(row_key_w, function(k) sum(x[row_key_c == k]), numeric(1)))
  product <- sum_by_row(cell_effort$estimate * r_est)
  # The reweighted effort total is the same sum computed the other way; a
  # disagreement means the two calls saw different cells.
  if (!isTRUE(all.equal(unname(product), w_df$estimate, tolerance = 1e-8))) {
    creel_abort(
      "Internal error: rate-group product and reweighted effort disagree.",
      .internal = TRUE
    )
  }
  # The rate part, E' V E over the row's cells: rate groups estimated from
  # interviews on the same days covary, so the off-diagonal terms count
  # (GH #664). With one group per stratum the groups share no day and V is
  # diagonal.
  rate_quad <- unname(vapply(row_key_w, function(k) {
    in_row <- row_key_c == k
    e <- cell_effort$estimate[in_row]
    g <- idx[in_row]
    # A quadratic form in a covariance matrix is >= 0; rates moving exactly
    # against each other can leave it a rounding error below, which sqrt()
    # would turn into NaN.
    max(0, as.numeric(crossprod(e, rate_vcov[g, g, drop = FALSE] %*% e)))
  }, numeric(1)))
  # Goodman's floor, applied to the row: the cell-level floor above cannot see
  # the covariance, which can leave the row's first-order variance below the
  # sum of the cell corrections (bank and boat rates moving in opposite
  # directions). Then the first-order value stands, as product_total_variance()
  # does for a stratum.
  first_order_row <- w_df$se^2 + rate_quad
  goodman_row <- first_order_row - sum_by_row(goodman_cross)
  variance <- ifelse(goodman_row > 0, goodman_row, first_order_row)

  # Interviews counted once per group present in the row.
  groups_in_row <- lapply(row_key_w, function(k) unique(as.character(cell_effort$.rate_group[row_key_c == k])))
  n_row <- vapply(groups_in_row, function(g) sum(rates$n[match(g, rates$.rate_group)]), numeric(1))
  df_row <- rate_group_row_df(
    design, rates, cell_effort, idx, rate_vcov, weighted, by_vars,
    row_key_w, row_key_c, variance, variance_method, conf_level, target
  )
  se <- sqrt(variance)
  labels <- if (length(by_vars) == 0L) NULL else group_labels(w_df, by_vars) # nolint: object_usage_linter
  z <- design_t_crit(se, conf_level, df_row, labels) # nolint: object_usage_linter

  if (identical(ci_type, "log")) {
    use_log <- !is.na(w_df$estimate) & w_df$estimate > 0
    lower <- ifelse(use_log, w_df$estimate * exp(-z * se / w_df$estimate), pmax(0, w_df$estimate - z * se))
    upper <- ifelse(use_log, w_df$estimate * exp(z * se / w_df$estimate), w_df$estimate + z * se)
  } else {
    lower <- pmax(0, w_df$estimate - z * se)
    upper <- w_df$estimate + z * se
  }

  out <- if (length(by_vars) == 0L) tibble::tibble() else tibble::as_tibble(w_df[by_vars])
  out <- if (nrow(out) == 0L) {
    tibble::tibble(estimate = w_df$estimate)
  } else {
    dplyr::mutate(out, estimate = w_df$estimate)
  }
  out$se <- se
  out$ci_lower <- lower
  out$ci_upper <- upper
  out$n <- as.integer(n_row)
  list(estimates = out, se_expansion = w_result$se_expansion, ci_df = rep_len(as.numeric(df_row), nrow(out)))
}


# Which groups share a sampled day, joined transitively: one label per group.
# Their estimates are correlated, so a df counts them as one term over their
# pooled days (GH #705).
shared_day_components <- function(day_sets) {
  comp <- seq_along(day_sets)
  for (a in seq_along(day_sets)) {
    for (b in seq_along(day_sets)) {
      if (a < b && length(intersect(day_sets[[a]], day_sets[[b]])) > 0L) {
        comp[comp == comp[[b]]] <- comp[[a]]
      }
    }
  }
  comp
}

#' Satterthwaite df of each rate-group total row
#'
#' Internal (GH #705). The same rule as `product_total_df()`, with the rate
#' side in the pieces a rate-group total has. Rate groups whose interviews
#' share a day covary (GH #664), so they form one term -- their part of
#' `E' V E` -- on the design df of their interviews pooled (sampled days minus
#' strata). Groups sharing no day are independent terms. The effort side is
#' one term per stratum, on that stratum's count df, as for the standard
#' total: with one group per stratum the two give the same df.
#' @return One df per row.
#' @keywords internal
#' @noRd
rate_group_row_df <- function(
  design,
  rates,
  cell_effort,
  idx,
  rate_vcov,
  weighted,
  by_vars,
  row_key_w,
  row_key_c,
  variance,
  variance_method,
  conf_level,
  target
) {
  svy <- design$interview_survey
  base <- attr(svy, "taylor_design") %||% svy
  inset <- stats::weights(base, "sampling") != 0
  day_of <- split(base$cluster[inset, 1], as.character(base$variables$.rate_group[inset]))

  # Effort per row x stratum, on the reweighted counts: Var_E of the row is
  # the sum of these, the strata being independent.
  strata_cols <- design$strata_cols %||% character(0)
  e_by <- unique(c(by_vars, strata_cols))
  e_strat <- if (length(e_by) == 0L) {
    quietly_effort(estimate_effort_total(weighted, variance_method, conf_level, target = target)) # nolint: object_usage_linter
  } else {
    quietly_effort(estimate_effort_grouped(weighted, e_by, variance_method, conf_level, target = target)) # nolint: object_usage_linter
  }
  e_df <- as.data.frame(e_strat$estimates)
  e_ci_df <- rep_len(as.numeric(e_strat$ci_df %||% NA_real_), nrow(e_df))
  e_key <- if (length(by_vars) == 0L) rep("all", nrow(e_df)) else group_key(e_df, by_vars) # nolint: object_usage_linter

  vapply(seq_along(row_key_w), function(i) {
    in_row <- row_key_c == row_key_w[[i]]
    groups <- unique(as.character(cell_effort$.rate_group[in_row]))
    # Join groups that share an interview day into one component.
    comp <- shared_day_components(day_of[groups])
    e <- cell_effort$estimate[in_row]
    g <- idx[in_row]
    cell_group <- as.character(cell_effort$.rate_group[in_row])
    comps <- unique(comp)
    var_rate <- vapply(comps, function(cc) {
      keep <- cell_group %in% groups[comp == cc]
      max(0, as.numeric(crossprod(e[keep], rate_vcov[g[keep], g[keep], drop = FALSE] %*% e[keep])))
    }, numeric(1))
    df_rate <- vapply(comps, function(cc) {
      members <- groups[comp == cc]
      design_df_where(svy, function(v) as.character(v$.rate_group) %in% members) # nolint: object_usage_linter
    }, numeric(1))
    rows_e <- e_key == row_key_w[[i]]
    product_total_df( # nolint: object_usage_linter
      variance[[i]], var_rate, df_rate, e_df$se[rows_e]^2, e_ci_df[rows_e]
    )
  }, numeric(1))
}


#' Warn when a rate group's strata do not share one rate
#'
#' Internal (GH #697). A rate group pools its strata's interviews with equal
#' weights. That is the user's declaration that the strata share one rate, and
#' when it holds the pooled rate is unbiased. When it does not, and the strata
#' were interviewed out of proportion to how much they were fished, the pooled
#' rate leans toward the heavily interviewed strata (-59 percent on the #697
#' fixture). This warns when both are visible in the data:
#'
#' - the rates of the group's strata differ: a Wald test of equal rates over
#'   the strata with interviews on at least two days, each stratum's
#'   ratio-of-means rate with its variance from days as clusters, evaluated at
#'   the common rate (so a stratum that caught nothing still has a variance),
#'   strata independent; p < 0.05;
#' - and the group's interview-weighted rate differs from the effort-weighted
#'   one, sum_h E_h R_h / sum_h E_h over every stratum with a rate and an
#'   effort, by more than 10 percent.
#'
#' A screen on the all-species ratio of means, whatever estimator the total
#' uses; it changes no estimate. Effort is a Taylor point estimate, so the
#' screen draws no bootstrap replicates and leaves the RNG alone.
#' @keywords internal
#' @noRd
warn_rate_group_heterogeneity <- function(design, metric, target, alpha = 0.05, rel_tol = 0.10) {
  strata_cols <- design$strata_cols %||% character(0)
  if (length(strata_cols) == 0L) {
    return(invisible(NULL))
  }
  # The interviews and counts the total's rate uses: release is read from the
  # catch table's released records, as estimate_total_release() reads it.
  if (identical(metric, "release")) {
    iv <- tryCatch(estimate_release_build_data(design, species = NULL), error = function(e) NULL) # nolint: object_usage_linter
    y <- iv$.release_count
  } else {
    iv <- design$interviews
    y <- iv[[if (identical(metric, "harvest")) design$harvest_col else design$catch_col]]
  }
  x <- iv[[design$angler_effort_col]]
  day_col <- if (is.null(iv)) NULL else interview_psu_col(design, iv) # nolint: object_usage_linter
  if (is.null(y) || is.null(x) || is.null(day_col) || !".rate_group" %in% names(iv)) {
    return(invisible(NULL))
  }
  ok <- !is.na(y) & !is.na(x) & x > 0
  iv <- iv[ok, , drop = FALSE]
  y <- y[ok]
  x <- x[ok]
  grp <- as.character(iv$.rate_group)
  h <- group_key(iv, strata_cols) # nolint: object_usage_linter
  day <- as.character(iv[[day_col]])

  effort <- tryCatch(
    as.data.frame(quietly_effort(estimate_effort_grouped( # nolint: object_usage_linter
      design, c(strata_cols, ".rate_group"), "taylor", 0.95,
      target = target
    ))$estimates),
    error = function(e) NULL
  )
  if (is.null(effort)) {
    return(invisible(NULL))
  }
  e_key <- paste(as.character(effort$.rate_group), group_key(effort, strata_cols), sep = "\u001e") # nolint: object_usage_linter

  flagged <- character(0)
  shifts <- numeric(0)
  for (g in unique(grp)) {
    in_g <- grp == g
    hs <- unique(h[in_g])
    if (length(hs) < 2L) next
    per <- lapply(hs, function(s) {
      i <- in_g & h == s
      list(
        cs = tapply(y[i], day[i], sum), es = tapply(x[i], day[i], sum),
        effort = effort$estimate[match(paste(g, s, sep = "\u001e"), e_key)]
      )
    })
    rate <- vapply(per, function(p) sum(p$cs) / sum(p$es), numeric(1))
    e_h <- vapply(per, function(p) p$effort, numeric(1))
    y_h <- vapply(per, function(p) sum(p$cs), numeric(1))
    x_h <- vapply(per, function(p) sum(p$es), numeric(1))
    n_d <- vapply(per, function(p) length(p$cs), integer(1))

    # The shift: every stratum with a rate and an effort, as the group's rate
    # pools them all.
    has_e <- is.finite(e_h)
    if (sum(has_e) < 2L || sum(e_h[has_e]) <= 0) next
    r_int <- sum(y_h[has_e]) / sum(x_h[has_e])
    r_eff <- sum(e_h[has_e] * rate[has_e]) / sum(e_h[has_e])
    shift <- (r_int - r_eff) / r_eff

    # The test: strata with at least two days, variances at the common rate.
    t_ok <- has_e & n_d >= 2L
    if (sum(t_ok) < 2L) next
    r0 <- sum(y_h[t_ok]) / sum(x_h[t_ok])
    v0 <- vapply(which(t_ok), function(k) {
      z <- per[[k]]$cs - r0 * per[[k]]$es
      n_d[k] / (n_d[k] - 1) * sum(z^2) / x_h[k]^2
    }, numeric(1))
    if (any(!is.finite(v0) | v0 <= 0)) next
    wald <- sum((rate[t_ok] - r0)^2 / v0)
    p <- stats::pchisq(wald, df = sum(t_ok) - 1L, lower.tail = FALSE)
    if (is.finite(p) && p < alpha && is.finite(shift) && abs(shift) > rel_tol) {
      flagged <- c(flagged, g)
      shifts <- c(shifts, shift)
    }
  }
  if (length(flagged) > 0L) {
    detail <- paste0(flagged, " (", sprintf("%+.0f", 100 * shifts), "%)") # nolint: object_usage_linter
    help_topic <- paste0("?estimate_total_", metric) # nolint: object_usage_linter
    creel_warn(
      c(
        "!" = "Rate group{?s} {.val {flagged}} pool{?s/} strata whose rates differ.",
        "x" = "Each group's rate weights its strata by interviews, not effort. \\
               On the all-species ratio of means it differs from the \\
               effort-weighted rate by: {detail}.",
        "i" = "A rate group assumes its strata share one rate. Split the group, \\
               or estimate without {.arg rate_groups}. See {.code {help_topic}}."
      ),
      class = c("creel_warning_rate_group_heterogeneous", "creel_warning")
    )
  }
  invisible(NULL)
}
