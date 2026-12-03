# Imports ----

#' @importFrom stats coef confint qt reformulate setNames vcov
NULL

# Internal helpers ----

#' Wrap a survey package call and re-raise single-PSU errors as cli_abort
#'
#' @param expr An expression that calls a survey function (svytotal, svyby, etc.)
#' @param call The frame the error is reported from. Without it cli names the
#'   `tryCatch()` handler, which prints as `value[[3L]]()` (#503).
#' @return The result of the expression, or a structured cli_abort on single-PSU
#' @keywords internal
#' @noRd
wrap_survey_call <- function(expr, call = rlang::caller_env()) {
  with_defined_draws(tryCatch(
    suppressWarnings(expr),
    error = function(e) {
      msg <- conditionMessage(e)
      if (grepl("has only one PSU at stage", msg, fixed = TRUE)) {
        # Extract stratum name from: "Stratum (X) has only one PSU at stage 1"
        strat <- regmatches(msg, regexpr("(?<=Stratum \\()([^)]+)", msg, perl = TRUE))
        # A multi-column stratum key carries the \u001f separator (GH #422).
        strat <- gsub("\u001f", " / ", strat, fixed = TRUE)
        strat_label <- if (length(strat) > 0L && nzchar(strat)) strat else "unknown" # nolint: object_usage_linter
        creel_abort(
          c(
            "Stratum {.val {strat_label}} has only 1 PSU \u2014 \\
          variance cannot be estimated.",
            "x" = paste0(
              "A stratum must have at least 2 PSUs (e.g., 2 sampled days) \\
            for variance estimation."
            ),
            "i" = paste0(
              "Increase the sampling rate for stratum {.val {strat_label}}, \\
            or combine sparse strata before estimation."
            )
          ),
          class = "creel_error_single_psu",
          call = call
        )
      }
      # svyby() words the same condition without naming the stratum. Since
      # #505 it is reached by a census stratum of one day with one count, which
      # the correction used to report with an SE of 0.
      if (grepl("contains only one PSU at stage", msg, fixed = TRUE)) {
        creel_abort(
          c(
            "A stratum has only 1 PSU \u2014 variance cannot be estimated.",
            "x" = "A stratum must have at least 2 PSUs (e.g., 2 sampled days) \\
              for variance estimation, unless every sampled day has two or more \\
              counts and the stratum was fully sampled.",
            "i" = "Increase the sampling rate, combine sparse strata before \\
              estimation, or, for a stratum of a single day that was sampled, \\
              count that day more than once."
          ),
          class = "creel_error_single_psu",
          call = call
        )
      }
      stop(e)
    }
  ), call = call)
}

# survey::svrVar()'s words when it discards replicates whose estimate is NA.
.na_draws_msg <- "replicates gave NA results and were discarded"

#' Leave a replicate SE unknown when a draw cannot compute the estimate
#'
#' Internal (GH #673). A bootstrap draw that resamples none of a domain's
#' interview days has no estimate for it: a ratio is 0/0 there. survey's
#' `svrVar()` drops such draws, with a warning the package suppressed, and
#' computes the SE from the draws where the domain happened to appear -- a
#' variance conditional on the domain being sampled, not the one requested. The
#' SE is reported as unknown instead, and the condition `creel_undefined_draws`
#' tells [with_defined_draws()] which domain and how many draws.
#'
#' Wraps an estimator such as `survey::svyratio`, to call directly or to hand
#' `svyby()` as `FUN`, which calls it once per group. A jackknife replicate
#' can also leave a fit undefined (a regression slope a deleted day leaves
#' unidentified); the same rule applies to it.
#'
#' @param FUN A survey estimator.
#' @param by_vars Grouping columns, to name the group in the warning.
#' @param label The domain's name, when the design is not subset to it (a
#'   domain kept by zeroing the other rows' values).
#' @return A function with `FUN`'s arguments.
#' @keywords internal
#' @noRd
draws_defined <- function(FUN, by_vars = NULL, label = NULL) {
  force(FUN)
  function(formula, design, ...) {
    n_na <- 0L
    res <- withCallingHandlers(
      FUN(formula, design, ...),
      warning = function(w) {
        msg <- conditionMessage(w)
        if (grepl(.na_draws_msg, msg, fixed = TRUE)) {
          n_na <<- max(n_na, as.integer(sub("^\\s*([0-9]+).*$", "\\1", msg)))
          invokeRestart("muffleWarning")
        }
      }
    )
    if (n_na == 0L) {
      return(res)
    }
    if (inherits(res, "svyglm")) {
      res$cov.unscaled[] <- NA_real_
    } else if (inherits(res, "svyratio")) {
      res$var[] <- NA_real_
      # covmat = TRUE keeps the joint matrix here; vcov() reads it first.
      if (!is.null(res$vcov)) res$vcov[] <- NA_real_
    } else if (is.list(res) && !is.null(res$mean)) {
      # return.replicates = TRUE: svymean() keeps its variance on $mean.
      attr(res$mean, "var")[] <- NA_real_
    } else {
      attr(res, "var")[] <- NA_real_
    }
    signal_undefined_draws(design, by_vars, n_na, label)
    res
  }
}

#' Tell [with_defined_draws()] a domain's replicate SE is unknown
#' @keywords internal
#' @noRd
signal_undefined_draws <- function(design, by_vars, n_na, label = NULL) {
  signalCondition(structure(
    class = c("creel_undefined_draws", "condition"),
    list(
      message = "undefined replicate draws", call = NULL,
      label = label %||% draws_domain_label(design, by_vars),
      n_na = as.integer(n_na), n_draws = length(design$rscales),
      bootstrap = identical(design$type, "bootstrap")
    )
  ))
}

#' Replicates of a (subset) replicate design that hold none of its rows
#'
#' svyglm() does not warn on such a draw: it returns a bare coefficient
#' vector. Counted from the weights instead.
#' @keywords internal
#' @noRd
empty_draws <- function(design) {
  if (!inherits(design, "svyrep.design")) {
    return(0L)
  }
  rows <- stats::weights(design, "sampling") > 0
  rw <- stats::weights(design, "analysis")[rows, , drop = FALSE]
  sum(colSums(rw != 0) == 0L)
}

#' Name the domain a replicate design's rows belong to
#' @keywords internal
#' @noRd
draws_domain_label <- function(design, by_vars) {
  if (length(by_vars) == 0L) {
    return("the estimate")
  }
  w <- if (inherits(design, "svyrep.design")) stats::weights(design, "sampling") else stats::weights(design)
  # Column by column: unlist() on the row turned dates and factors into codes.
  tost_group_label(design$variables, which(w > 0)[1L], by_vars) # nolint: object_usage_linter
}

#' Warn once for every domain [draws_defined()] left without an SE
#' @keywords internal
#' @noRd
with_defined_draws <- function(expr, call = rlang::caller_env()) {
  hits <- list()
  out <- withCallingHandlers(expr, creel_undefined_draws = function(cnd) {
    hits[[length(hits) + 1L]] <<- cnd
  })
  if (length(hits) > 0L) {
    labels <- unique(vapply(hits, function(h) h$label, character(1)))
    n_na <- max(vapply(hits, function(h) h$n_na, integer(1))) # nolint: object_usage_linter
    n_draws <- hits[[1L]]$n_draws # nolint: object_usage_linter
    msg <- if (hits[[1L]]$bootstrap) {
      c(
        "Bootstrap SE unavailable for {.val {labels}}: up to {n_na} of {n_draws} draws \\
         resampled none of its interview days.",
        "x" = "The estimate is undefined on those draws, and an SE taken from the \\
               other draws would be conditional on the domain being sampled.",
        "i" = "Use {.code variance = \"taylor\"} or {.code \"jackknife\"}, or interview \\
               the domain on more days in each stratum."
      )
    } else {
      c(
        "Replicate SE unavailable for {.val {labels}}: {n_na} of {n_draws} replicates \\
         could not compute the estimate.",
        "x" = "Deleting a day left the estimate undefined, and an SE taken from the \\
               other replicates would leave those days out.",
        "i" = "Use {.code variance = \"taylor\"}."
      )
    }
    creel_warn( # nolint: object_usage_linter
      msg,
      class = c("creel_warning_bootstrap_undefined_draws", "creel_warning"),
      call = call
    )
  }
  out
}

#' Muffle an internal call's warnings except an undefined-draws one
#'
#' Internal (GH #673). A tier-2 warning muffled by `suppressWarnings()` is
#' still marked printed for the design, so the caller's own copy would never
#' show. This one is let through.
#' @keywords internal
#' @noRd
keep_undefined_draws_warning <- function(expr) {
  withCallingHandlers(expr, warning = function(w) {
    if (!inherits(w, "creel_warning_bootstrap_undefined_draws")) invokeRestart("muffleWarning")
  })
}

#' Variance of an effort x rate product total
#'
#' Combines the variances of two independently estimated components into the
#' variance of their product.
#'
#' With \eqn{\hat E} and \eqn{\hat R} independent and unbiased, the exact
#' variance of the product is
#' \eqn{E^2\sigma_R^2 + R^2\sigma_E^2 + \sigma_E^2\sigma_R^2}. Substituting the
#' estimates for the unknown means overshoots that target, because
#' \eqn{E[\hat E^2] = E^2 + \sigma_E^2}: the two-term plug-in already carries
#' \eqn{2\sigma_E^2\sigma_R^2} in expectation. Goodman's (1960) unbiased
#' estimator therefore *subtracts* one cross-term.
#'
#' The subtraction can drive the result non-positive when both components are
#' very imprecise (specifically when
#' \eqn{1/CV_E^2 + 1/CV_R^2 < 1}, i.e. both CVs above roughly 1.4). That is
#' implausible in aggregate but reachable in a sparse stratum, so the first-order
#' value is used as a floor.
#'
#' @param e_est,e_se Effort estimate and its standard error.
#' @param r_est,r_se Rate estimate and its standard error.
#' @param product_variance Either "goodman" (subtract the cross-term) or
#'   "first_order" (omit it).
#' @return Numeric vector of product variances, parallel to the inputs.
#' @keywords internal
#' @noRd
product_total_variance <- function(e_est, e_se, r_est, r_se, product_variance) {
  first_order <- (e_est^2 * r_se^2) + (r_est^2 * e_se^2)
  if (!identical(product_variance, "goodman")) {
    return(first_order)
  }
  pv <- first_order - (e_se^2 * r_se^2)
  ifelse(pv > 0, pv, first_order)
}

# creel_estimates S3 class ----

#' Create a creel_estimates object
#'
#' Internal constructor for creel survey estimate results. Creates an S3 object
#' containing estimates with standard errors, confidence intervals, and metadata
#' about the estimation method and variance approach.
#'
#' @param estimates Data frame with estimate columns (at minimum: estimate, se,
#'   ci_lower, ci_upper, n)
#' @param method Character string indicating estimation method (default: "total")
#' @param variance_method Character string indicating variance estimation method
#'   (default: "taylor")
#' @param design NULL or creel_design object - reference to source design
#' @param conf_level Numeric confidence level (default: 0.95)
#' @param by_vars NULL or character vector of grouping variable names
#' @param effort_target NULL or character effort target
#' @param unit NULL or character effort unit
#' @param estimator NULL, or the rate estimator this result was produced with,
#'   recorded as the caller asked for it. NULL means the path takes no
#'   estimator choice (effort, aerial, camera, mark-recapture), which is
#'   deliberately distinct from a path that took one and did not record it.
#' @param se_expansion NULL, or the party-size expansion standard-error
#'   component (one value, or one per group). NULL means the component was not
#'   propagated at all, which is deliberately distinct from a propagated zero.
#' @param se_components NULL, or a named list of numeric standard-error
#'   contributions to `se`. An absent name means the component was not
#'   propagated: it does not apply to this path, or its quantity was supplied
#'   without a standard error and `se` treats it as fixed. The exception is a
#'   bootstrap `se` whose replicates already carry a component they cannot
#'   report apart (the aerial GLMM's visibility and angler ratio, GH #141):
#'   there an absent name means "inside `se`, not itemised". `NA_real_` means it
#'   applies and is unknown; a finite value is a contribution to `se` and
#'   never `se` itself. `0` only for a component known to be zero (e.g.
#'   `angler_ratio_se = 0`), never for one that was not propagated, which a
#'   zero could not be told apart from. `party_size` is reserved: the
#'   constructor writes it from `se_expansion` so the two cannot
#'   drift apart, and supplying it here is an error.
#' @param ci_df Degrees of freedom of the reference distribution the rows'
#'   confidence intervals were built on: one value, or one per row of
#'   `estimates`, recorded exactly as the interval used it. `Inf` for a normal
#'   interval (including survey's `confint()` default and bootstrap-SE
#'   intervals), and for the aerial GLMM's bootstrap path, whose percentile
#'   interval has no df but whose SE is asymptotic; a finite value for a t
#'   interval; `NA` where the interval is not built from the standard error at
#'   all (Schnabel's Poisson bounds) and on any row with no interval, which the
#'   constructor sets itself. Required,
#'   with no default, so an estimator cannot leave it unrecorded; a later sum or
#'   difference of estimates needs it for its Satterthwaite df (GH #585).
#' @param aerial_calibration_rel_var NULL, or the aerial calibration's relative
#'   variance for a total to add once after summing (GH #150, #470). Passed
#'   here rather than assigned afterwards, so it is validated.
#' @param camera_calibration NULL, or the fingerprints of the camera
#'   calibration interviews behind the estimate (GH #716). The interviews are
#'   an argument of the camera estimator, not part of `design`, so the
#'   estimator passes them here; they cannot be derived from `design`.
#' @param provenance NULL to derive the provenance from `design` (every
#'   estimator), or a ready list for a result with no single design -- only
#'   [combine_estimates()], which passes the union of its parts' stamps.
#'
#' @return List of class "creel_estimates" with components:
#'   - estimates: data frame of estimates
#'   - method: estimation method
#'   - variance_method: variance estimation method
#'   - design: source design object or NULL
#'   - conf_level: confidence level
#'   - by_vars: grouping variable names or NULL
#'   - estimator: rate estimator as requested, or NULL
#'   - se_expansion: party-size expansion SE component, or NULL
#'   - se_components: named list of SE contributions, or NULL
#'   - ci_df: numeric, one entry per row of `estimates`
#'   - aerial_calibration_rel_var: numeric or NULL
#'   - provenance: list of `party_size`, `aerial_calibration` and
#'     `camera_calibration`, each NULL
#'     (no such estimated component entered), a character vector of
#'     fingerprints, or `NA_character_` (one entered; identity unknown). Derived
#'     here from `design` unless `provenance` is supplied, which only
#'     [combine_estimates()] does (GH #585).
#'
#' @keywords internal
#' @noRd
new_creel_estimates <- function(
  estimates,
  method = "total",
  variance_method = "taylor",
  design = NULL,
  conf_level = 0.95,
  by_vars = NULL,
  effort_target = NULL,
  unit = NA_character_,
  estimator = NULL,
  se_expansion = NULL,
  expansion_decomposition = NULL,
  se_components = NULL,
  ci_df,
  aerial_calibration_rel_var = NULL,
  camera_calibration = NULL,
  provenance = NULL
) {
  # Only what the preprocessing below needs; every rule on the finished object
  # lives in validate_creel_estimates(), which set_estimate_slots() runs again
  # after any later change, so the two cannot drift apart.
  stopifnot(
    "estimates must be a data.frame" = is.data.frame(estimates),
    "ci_df must be numeric, one value or one per row" = is.numeric(ci_df) &&
      length(ci_df) %in% c(1L, nrow(estimates))
  )
  # One value per row, so a grouped table can carry a df per group and a
  # combination of estimates can match rows to their df without re-deriving it.
  ci_df <- rep_len(as.numeric(ci_df), nrow(estimates))
  # A row with no interval at all (an unknown estimate) used no reference
  # distribution, whatever df its estimator would have used: NA, so a later
  # combination cannot treat an unavailable row as having one.
  if (all(c("ci_lower", "ci_upper") %in% names(estimates))) {
    ci_df[is.na(estimates$ci_lower) & is.na(estimates$ci_upper)] <- NA_real_
  }

  # One write point for the party-size component. `se_expansion` is the slot
  # documented since 3.2.0 and is kept; mirroring it here rather than letting
  # callers set both is what stops the two representations from disagreeing,
  # which is the defect #134 was.
  if ("party_size" %in% names(se_components)) {
    creel_abort(
      c(
        "{.arg se_components} must not contain {.val party_size}.",
        "i" = "Supply it as {.arg se_expansion}; the constructor mirrors it into {.arg se_components}."
      ),
      class = "creel_error_se_component_reserved"
    )
  }
  if (!is.null(se_expansion)) {
    if (!is.null(se_components) && !is.list(se_components)) {
      stopifnot("se_components must be NULL or a fully named list" = FALSE)
    }
    se_components <- c(se_components %||% list(), list(party_size = se_expansion))
  }

  x <- structure(
    list(
      estimates = estimates,
      method = method,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = by_vars,
      effort_target = effort_target,
      unit = unit %||% NA_character_,
      # The estimator as the caller asked for it, not as it was normalised for
      # dispatch: "mortr" stays "mortr" here even though every branch test
      # downstream sees the "mor" it normalises to. `method` cannot carry this
      # -- a total's method is "product-total-catch" whatever produced it, so
      # ratio-of-means, mor and mortr were indistinguishable from the returned
      # object (GH #275). NULL on the paths that take no estimator argument.
      estimator = estimator,
      # Absent rather than zero when no party-size standard error was supplied.
      # The estimates tibble keeps its seven columns either way, so the aerial,
      # camera and GLMM estimators and every consumer of that shape are
      # untouched, and the term still reaches catch and harvest totals through
      # `se` (GH #121).
      se_expansion = se_expansion,
      # The same component before its groups were summed away, one entry per
      # row of `estimates`. `se_expansion` is recoverable from it, but not the
      # reverse, and the group index is exactly what a totals combination needs
      # when one party-size estimate straddles the partition being summed over
      # (GH #150). NULL whenever `se_expansion` is.
      expansion_decomposition = expansion_decomposition,
      # Named contributions to `se`. A name is absent when the path has no such
      # component, so absence and "unknown" stay distinguishable: an entry that
      # applies but cannot be measured is NA_real_ and still prints (GH #141).
      se_components = se_components,
      # The df of the reference distribution each row's interval used (Inf =
      # normal, NA = not SE-based). Not a column of `estimates`, so printing
      # and the tibble's shape are unchanged (GH #585).
      ci_df = ci_df,
      # The warnings raised so far in this call, read by get_warnings() (GH
      # #496). Built last in the call, the returned estimate has them all.
      warnings = claim_creel_warnings(), # nolint: object_usage_linter
      # The aerial calibration's relative variance, left for a total to add
      # once after summing; NULL when it is already inside `se` or does not
      # apply (GH #150, #470).
      aerial_calibration_rel_var = aerial_calibration_rel_var,
      # Which shared estimated components entered this estimate, so a later sum
      # or difference of estimates can refuse parts that share one (GH #585).
      # Derived here, at the one write point, rather than passed by each of the
      # ~60 call sites: an estimator that forgot to pass it would record "none"
      # -- the silent-absence failure this slot exists to prevent.
      #
      # Supplied only by combine_estimates(), whose result has no single design
      # and carries the union of its parts' stamps instead.
      provenance = provenance %||% list(
        party_size = party_size_provenance(design, se_expansion),
        aerial_calibration = if (is.null(effort_target)) NULL else aerial_calibration_fingerprint(design),
        camera_calibration = camera_calibration
      )
    ),
    class = "creel_estimates"
  )
  validate_creel_estimates(x)
}


#' Check every invariant of a creel_estimates object
#'
#' Internal (GH #585). Run by the constructor and again by
#' [set_estimate_slots()] after any later change, so a slot written after
#' construction meets the same rules as one written at it. Before this, the
#' constructor's checks covered construction only, and slots such as
#' `aerial_calibration_rel_var` were assigned afterwards unchecked.
#'
#' @param x A `creel_estimates` object
#'
#' @return `x`, invisibly, or an error
#'
#' @keywords internal
#' @noRd
validate_creel_estimates <- function(x) {
  se_components <- x$se_components
  se_expansion <- x$se_expansion
  # Every entry must be named, because an unnamed component cannot be reported
  # and would reach print() only to fail there.
  component_names <- names(se_components) %||% character(0)
  components_named <- if (is.null(se_components)) {
    TRUE
  } else {
    is.list(se_components) &&
      length(component_names) == length(se_components) &&
      all(nzchar(component_names))
  }
  ci_df <- x$ci_df
  prov <- x$provenance
  prov_entry_ok <- function(v) is.null(v) || (is.character(v) && length(v) >= 1L)
  rel_var <- x$aerial_calibration_rel_var
  # NA is a real value here (the declared-unknown calibration); only a
  # negative variance is impossible.
  # One number, added once to each reported quantity after summing (GH #150);
  # a vector would be recycled across rows.
  rel_var_ok <- is.null(rel_var) ||
    (is.numeric(rel_var) && length(rel_var) == 1L && (is.na(rel_var) || rel_var >= 0))
  prov_shape_ok <- is.list(prov) &&
    setequal(names(prov), c("party_size", "aerial_calibration", "camera_calibration"))
  prov_entries_ok <- prov_shape_ok && prov_entry_ok(prov$party_size) &&
    prov_entry_ok(prov$aerial_calibration) && prov_entry_ok(prov$camera_calibration)

  stopifnot(
    "estimates must be a data.frame" = is.data.frame(x$estimates),
    "se_expansion must be NULL or numeric" = is.null(se_expansion) ||
      is.numeric(se_expansion),
    "se_components must be NULL or a fully named list" = components_named,
    "se_components entries must be numeric" = is.null(se_components) ||
      all(vapply(se_components, is.numeric, logical(1))),
    # One representation of the party-size component, not two that can
    # disagree (GH #134): present in se_components exactly when se_expansion is.
    "se_components party_size must mirror se_expansion" = if (is.null(se_expansion)) {
      !"party_size" %in% component_names
    } else {
      identical(se_components[["party_size"]], se_expansion)
    },
    "method must be character" = is.character(x$method) && length(x$method) == 1,
    "variance_method must be character" = is.character(x$variance_method) &&
      length(x$variance_method) == 1,
    "conf_level must be numeric" = is.numeric(x$conf_level) && length(x$conf_level) == 1,
    "by_vars must be NULL or character" = is.null(x$by_vars) || is.character(x$by_vars),
    "effort_target must be NULL or character" = is.null(x$effort_target) ||
      is.character(x$effort_target),
    "unit must be NULL or character" = is.null(x$unit) || is.character(x$unit),
    "estimator must be NULL or a single string" = is.null(x$estimator) ||
      (is.character(x$estimator) && length(x$estimator) == 1),
    "ci_df must have one value per row of estimates" = is.numeric(ci_df) &&
      length(ci_df) == nrow(x$estimates),
    # Zero is allowed: a design with no residual df gives qt() NaN bounds today,
    # and recording that faithfully is this slot's job, not refusing it.
    "ci_df must be non-negative, Inf or NA" = all(is.na(ci_df) | ci_df >= 0),
    "aerial_calibration_rel_var must be NULL or one non-negative number" = rel_var_ok,
    "provenance must be a list of party_size, aerial_calibration and camera_calibration" = prov_shape_ok,
    "provenance entries must be NULL or character" = prov_entries_ok,
    # A party-size component with no identity, or an identity with no
    # component, would let a later combination pass or refuse on the wrong
    # grounds.
    "provenance party_size must be present exactly when se_expansion is" =
      is.null(prov$party_size) == is.null(se_expansion)
  )
  invisible(x)
}


#' Change slots of a creel_estimates object after construction
#'
#' Internal (GH #585). The only sanctioned way to change a governed slot once
#' an estimate exists. It re-runs [validate_creel_estimates()], so a later
#' write meets the constructor's rules. Slots that the constructor derives from
#' one another (`se_expansion`, its `party_size` mirror, `provenance`) are not
#' settable here at all; they change only by constructing anew.
#'
#' @param x A `creel_estimates` object
#' @param ... Named new values. A `NULL` value sets the slot to `NULL`.
#'
#' @return The modified, validated object
#'
#' @keywords internal
#' @noRd
set_estimate_slots <- function(x, ...) {
  values <- list(...)
  settable <- c("estimates", "ci_df", "method", "se_components", "aerial_calibration_rel_var")
  bad <- setdiff(names(values), settable)
  if (is.null(names(values)) || !all(nzchar(names(values))) || length(bad) > 0L) {
    creel_abort( # nolint: object_usage_linter
      c(
        "Only {.field {settable}} can be set after construction.",
        "i" = "Derived slots change only by constructing the estimate anew."
      ),
      class = "creel_error_slot_not_settable"
    )
  }
  for (nm in names(values)) {
    # `x[nm] <- list(NULL)` keeps the name; `x[[nm]] <- NULL` would delete it.
    x[nm] <- list(values[[nm]])
  }
  validate_creel_estimates(x)
  x
}


#' Party-size provenance of an estimate
#'
#' Internal (GH #585). `NULL` when no party-size standard error entered the
#' estimate. Otherwise the sorted fingerprints of every party-size estimate in
#' the design's counts, or `NA` when they cannot be read -- counts derived
#' before `expansion_id` existed, the column dropped, or no design. `NA` means
#' "an estimated multiplier entered and its identity is unknown", never "none".
#'
#' Reads all of the design's count rows, not only those a grouped or sectioned
#' estimate used. A superset can only make a later combination refuse more
#' often, never less.
#'
#' @param design The creel_design behind the estimate, or NULL
#' @param se_expansion The estimate's party-size SE component, or NULL
#'
#' @return NULL, or a character vector
#'
#' @keywords internal
#' @noRd
party_size_provenance <- function(design, se_expansion) {
  if (is.null(se_expansion)) {
    return(NULL)
  }
  id_col <- design$expansion$id_col
  ids <- if (is.null(id_col)) NULL else design$counts[[id_col]]
  if (is.null(ids) || length(ids) == 0L || anyNA(ids)) {
    return(NA_character_)
  }
  sort(unique(as.character(ids)))
}


#' Fingerprint the aerial calibration behind an estimate
#'
#' Internal (GH #585). The visibility correction and angler ratio divide every
#' count of an aerial design, so two estimates built on one calibration share
#' its error. Each component is fingerprinted on its own: two designs that
#' share a visibility study but not an angler-ratio estimate still share the
#' visibility error, and one hash over both would make them look independent.
#'
#' A component is stamped only when it carries uncertainty: an SE of exactly 0
#' (declared known) or no SE at all has nothing to share. An `NA` SE -- the
#' `visibility_correction = "none"` case -- is uncertainty of unknown size and
#' is stamped. The fingerprint is of the values, as for party size.
#'
#' @param design A creel_design, or NULL
#'
#' @return NULL, or a character vector of one or two fingerprints
#'
#' @keywords internal
#' @noRd
aerial_calibration_fingerprint <- function(design) {
  if (!identical(design$design_type, "aerial")) {
    return(NULL)
  }
  ae <- design$aerial
  stamp <- function(name, value, se) {
    if (is.null(se) || (!is.na(se) && se == 0)) {
      return(NULL)
    }
    rlang::hash(list("aerial_calibration", name, value, se))
  }
  out <- c(
    stamp("visibility", ae$visibility_correction, ae$visibility_se),
    stamp("angler_ratio", ae$angler_ratio, ae$angler_ratio_se)
  )
  if (length(out) == 0L) NULL else sort(out)
}

#' Display labels for named standard-error components
#'
#' Internal helper. One place to name the components so a component added by a
#' later estimator cannot acquire a second spelling in a second print method.
#' An unmapped name prints as itself rather than being dropped: an unlabelled
#' component is still information, a silently omitted one is not.
#'
#' @return Named character vector mapping component name to display label.
#' @keywords internal
#' @noRd
se_component_labels <- function() {
  c(
    party_size = "Party-size expansion SE",
    count_sampling = "Count-sampling SE",
    calibration = "Calibration SE"
  )
}

#' Create a creel_estimates_mor object for mean-of-ratios diagnostic estimates
#'
#' Internal constructor for MOR (mean-of-ratios) diagnostic estimates from
#' incomplete trips. Inherits from creel_estimates but adds mor-specific class
#' for custom printing and Phase 19 validation framework detection.
#'
#' @inheritParams new_creel_estimates
#' @param n_incomplete Number of incomplete trips among those used, or `NA` when
#'   the design carries no trip status column and the count is unknowable
#' @param n_total Number of interviews the estimate was built from
#' @param mor_truncate_at Truncation threshold used (hours)
#' @param mor_n_truncated Number of trips excluded by truncation
#' @param use_trips The trip set the estimate was built from, one of `"all"`,
#'   `"complete"` or `"incomplete"`. Read by [format.creel_estimates_mor()] to
#'   describe the trips actually used rather than assuming incomplete ones
#'   (GH #276).
#'
#' @return List of class c("creel_estimates_mor", "creel_estimates")
#'
#' @keywords internal
#' @noRd
new_creel_estimates_mor <- function(
  estimates,
  method = "mean-of-ratios-cpue",
  variance_method = "taylor",
  design = NULL,
  conf_level = 0.95,
  by_vars = NULL,
  unit = NA_character_,
  estimator = NULL,
  n_incomplete = NULL,
  n_total = NULL,
  mor_truncate_at = NULL,
  mor_n_truncated = NULL,
  use_trips = NULL,
  ci_df
) {
  # Call parent constructor. `unit` is forwarded rather than left at its default:
  # the unit is derived from the design and is the same quantity whichever
  # estimator produced the rate, so dropping it here reported a mean-of-ratios
  # CPUE as unitless while the ratio-of-means CPUE beside it carried
  # "fish/angler-hour" (GH #276).
  result <- new_creel_estimates(
    estimates = estimates,
    method = method,
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = by_vars,
    unit = unit,
    estimator = estimator,
    ci_df = ci_df
  )

  # Add MOR-specific metadata
  result$n_incomplete <- n_incomplete
  result$n_total <- n_total
  result$mor_truncate_at <- mor_truncate_at
  result$mor_n_truncated <- mor_n_truncated
  result$mor_use_trips <- use_trips

  # Add mor class BEFORE creel_estimates (S3 method dispatch priority)
  class(result) <- c("creel_estimates_mor", "creel_estimates")

  result
}

#' Format creel_estimates for printing
#'
#' @param x A creel_estimates object
#' @param ... Additional arguments (currently ignored)
#'
#' @return Character vector with formatted output
#'
#' @export
format.creel_estimates <- function(x, ...) {
  # Convert variance method to human-readable form
  variance_display <- switch(
    x$variance_method, # nolint: object_usage_linter
    taylor = "Taylor linearization",
    bootstrap = "Bootstrap",
    jackknife = "Jackknife",
    x$variance_method
  )

  # Format confidence level as percentage
  conf_pct <- paste0(round(x$conf_level * 100), "%") # nolint: object_usage_linter

  # Convert method to human-readable form
  method_display <- switch(
    x$method, # nolint: object_usage_linter
    total = "Total",
    "ratio-of-means-cpue" = "Ratio-of-Means CPUE",
    "mean-of-ratios-cpue" = "Mean-of-Ratios CPUE",
    "mean-of-ratios-truncated-cpue" = "Truncated Mean-of-Ratios CPUE",
    "ratio-of-means-hpue" = "Ratio-of-Means HPUE",
    "mean-of-ratios-hpue" = "Mean-of-Ratios HPUE",
    "mean-of-ratios-truncated-hpue" = "Truncated Mean-of-Ratios HPUE",
    "mean-of-ratios-rpue" = "Mean-of-Ratios RPUE",
    "mean-of-ratios-truncated-rpue" = "Truncated Mean-of-Ratios RPUE",
    "ratio-of-means-cpue-per-angler" = "Ratio-of-Means CPUE (per angler)",
    "mean-of-ratios-cpue-per-angler" = "Mean-of-Ratios CPUE (per angler)",
    "ratio-of-means-hpue-per-angler" = "Ratio-of-Means HPUE (per angler)",
    "product-total-catch" = "Total Catch (Effort \u00d7 CPUE)",
    "product-total-harvest" = "Total Harvest (Effort \u00d7 HPUE)",
    "ht-total-catch" = "Total Catch (Horvitz-Thompson)",
    "ht-total-harvest" = "Total Harvest (Horvitz-Thompson)",
    "ht-total-release" = "Total Release (Horvitz-Thompson)",
    "exploitation-rate" = "Exploitation Rate (Mark-Recapture)",
    x$method
  )

  # Build formatted output using cli
  output <- character()

  output <- c(
    output,
    cli::cli_format_method({
      cli::cli_h1("Creel Survey Estimates")
      cli::cli_text("Method: {method_display}")
      cli::cli_text("Variance: {variance_display}")
      cli::cli_text("Confidence level: {conf_pct}")

      # Show normalization note if effort was normalized by party size
      if (endsWith(x$method, "-per-angler")) {
        cli::cli_text("Note: Effort normalized by party size (n_anglers)")
      }

      # Show grouping variables if present
      if (!is.null(x$by_vars)) {
        by_display <- paste(x$by_vars, collapse = ", ") # nolint: object_usage_linter
        cli::cli_text("Grouped by: {by_display}")
      }

      if (!is.null(x$effort_target)) {
        cli::cli_text("Effort target: {x$effort_target}")
      }

      # Printed only when derived. An absent line means tidycreel does not know
      # the unit, which is a different claim from asserting a default one.
      unit_display <- x$unit %||% NA_character_ # nolint: object_usage_linter
      if (!is.na(unit_display)) {
        cli::cli_text("Unit: {unit_display}")
      }

      # Printed only for components that were actually propagated. Silence for
      # a component means it was treated as known or does not apply on this
      # path, not that its contribution was measured and found to be zero
      # (GH #121). Each line states its relationship to `se`, which is derived
      # here rather than stored: a component can be perfectly well known while
      # the total is NA because a different component is not (GH #141).
      for (component_name in names(x$se_components)) {
        component_value <- as.numeric(x$se_components[[component_name]])
        component_display <- format(signif(component_value, 4)) # nolint: object_usage_linter
        component_label <- unname(se_component_labels()[component_name]) # nolint: object_usage_linter
        if (is.na(component_label)) {
          component_label <- component_name # nolint: object_usage_linter
        }
        if (all(is.na(component_value))) {
          cli::cli_text(
            "{component_label}: {component_display} (unknown, so {.field se} is {.code NA})"
          )
        } else if (anyNA(component_value)) {
          # A grouped component can be measurable for some groups and not
          # others. Saying flatly that `se` is NA would be false for the groups
          # where it is not, and the groups are what the analyst acts on.
          cli::cli_text(
            "{component_label}: {component_display} (unknown for some groups, where {.field se} is {.code NA})"
          )
        } else if (any(is.finite(x$estimates$se %||% NA_real_))) {
          cli::cli_text(
            "{component_label}: {component_display} (included in {.field se})"
          )
        } else {
          cli::cli_text(
            "{component_label}: {component_display} (known, but {.field se} is {.code NA})"
          )
        }
      }

      cli::cli_text("")
    })
  )

  # Add estimates table
  output <- c(output, utils::capture.output(print(x$estimates)))

  # A total over part of the effort says so where it is read, not only in the
  # warning that scrolled past when it was computed (GH #373).
  if (!is.null(x$excluded_strata)) {
    ex <- x$excluded_strata
    key_cols <- setdiff(names(ex), c("effort_excluded", "excluded_from"))
    labels <- do.call(paste, c(
      lapply(key_cols, function(v) paste0(v, " = ", ex[[v]])),
      sep = ", "
    ))
    lines <- paste0("  ", labels, ": ", format(signif(ex$effort_excluded, 4)), " effort units")
    shown <- utils::head(lines, 10L)
    if (length(lines) > length(shown)) {
      shown <- c(shown, paste0("  ... and ", length(lines) - length(shown), " more"))
    }
    output <- c(
      output,
      "",
      paste0(
        "Covers the cells with a rate only. Excluded (no rate), see $excluded_strata:"
      ),
      shown
    )
  }

  output
}

#' Print creel_estimates
#'
#' @param x A creel_estimates object
#' @param ... Additional arguments passed to format
#'
#' @return The input object, invisibly
#'
#' @export
print.creel_estimates <- function(x, ...) {
  cat(format(x, ...), sep = "\n")
  invisible(x)
}

# Estimation functions ----

#' Estimate total effort from a creel survey design
#'
#' Computes total effort estimates with standard errors and confidence intervals
#' from a creel survey design with attached count data. Wraps survey::svytotal()
#' (ungrouped) or survey::svyby() (grouped) with Tier 2 validation and
#' domain-specific output formatting.
#'
#' @section Camera designs are refused:
#'
#' This function estimates instantaneous, bus-route, ice, aerial and sectioned
#' designs. It refuses a camera design, with condition class
#' \code{creel_error_camera_generic_estimator}.
#'
#' A camera count is a daily total of arrivals, not an instantaneous count of
#' anglers present, so summing it over days gives arrivals rather than effort.
#' Because camera had no branch in the dispatch below, such a design used to fall
#' through to the instantaneous path and return that sum -- a plausible number
#' with a plausible standard error, and no indication that it was not effort.
#'
#' Use \code{\link{est_effort_camera}}, which calibrates the counts against
#' interview effort and propagates the calibration's uncertainty, or
#' \code{\link{est_effort_camera_mi}} to pool over multiply imputed counts. The
#' same refusal is raised by \code{\link{estimate_total_catch}},
#' \code{\link{estimate_total_harvest}} and \code{\link{estimate_total_release}},
#' which build their own effort by this route.
#'
#' @param design A creel_design object with counts attached via
#'   \code{\link{add_counts}}. The design must have a survey object constructed.
#' @param by Optional tidy selector for grouping variables. Accepts bare column
#'   names (e.g., \code{by = day_type}), multiple columns (e.g.,
#'   \code{by = c(day_type, location)}), or tidyselect helpers (e.g.,
#'   \code{by = starts_with("day")}). When NULL (default), computes a single
#'   total estimate across all observations. On an aerial design each group's
#'   effort is scaled to angler-hours and its SE carries the angler-ratio and
#'   visibility terms. Not supported for sectioned designs, which are
#'   estimated per section.
#' @param variance Character string specifying variance estimation method.
#'   Options: \code{"taylor"} (default, Taylor linearization),
#'   \code{"bootstrap"} (bootstrap resampling with 500 replicates), or
#'   \code{"jackknife"} (jackknife resampling, automatic JKn/JK1 selection).
#' @param conf_level Numeric confidence level for confidence intervals (default:
#'   0.95 for 95% confidence intervals). Must be between 0 and 1.
#' @param target Character string specifying the temporal effort target.
#'   Options: \code{"period_total"} (default since 9.0.0: the full
#'   calendar-period total after stratum expansion, the season total usually
#'   reported), \code{"stratum_total"} (expand sampled-day means within
#'   calendar strata before combining), or \code{"sampled_days"} (the total
#'   over the sampled days only, a fraction of the season whenever not every
#'   day was sampled; see \code{vignette("unextrapolated-summaries")}). For standard
#'   stratified count designs, \code{"stratum_total"} and \code{"period_total"}
#'   use the same weighted expansion engine; the distinction is semantic and is
#'   recorded on the returned object as \code{effort_target}. Expanded targets
#'   run on standard, sectioned and aerial count designs, and on bus-route
#'   and ice designs given the calendar's register of sampled days
#'   (`creel_design(sampled = )`, GH #591). There each stratum's
#'   Horvitz-Thompson total over the worked days, empty ones included as
#'   zeros, is scaled by N_h / n_h, with the with-replacement between-day
#'   variance (one period is worked per day, so the within-day variance is
#'   not identified). On an expanded
#'   target a stratum's between-day variance takes the finite-population
#'   correction only when every sampled day in it has two or more counts: with
#'   one count per day the correction would also remove the variation from when
#'   in the day the count fell, which nothing then restores, so it is left out
#'   and the variance is conservative (GH #505).
#' @param verbose Logical. If TRUE, prints an informational message identifying
#'   which estimator path was used. Default FALSE for transparent dispatch.
#' @param aggregate_sections Logical. If TRUE (default), a \code{.lake_total}
#'   row is appended aggregating across all sections. Its within-day SE adds
#'   the sections' components in quadrature, which treats their count times as
#'   independently drawn; declare otherwise with
#'   \code{add_sections(shared_count_times = TRUE)}. Ignored for non-sectioned
#'   designs.
#' @param method Character string specifying how the lake-wide total SE is
#'   computed when \code{aggregate_sections = TRUE}. \code{"correlated"}
#'   (default) uses \code{svyby(covmat=TRUE)} + \code{svycontrast()} for
#'   covariance-aware aggregation (recommended for shared-calendar
#'   designs). \code{"independent"} uses Cochran 5.2 \code{sqrt(sum(SE_h^2))}
#'   as a documented approximation for genuinely independent section designs.
#'   Ignored for non-sectioned designs.
#' @param missing_sections Character string controlling behavior when a
#'   registered section has no count observations. \code{"warn"} (default)
#'   emits a \code{cli_warn()} and inserts an NA row with
#'   \code{data_available = FALSE}. \code{"error"} aborts with
#'   \code{cli_abort()}. Ignored for non-sectioned designs.
#'
#' @return A creel_estimates S3 object (list) with components: estimates
#'   (tibble with estimate, se, se_between, se_within, ci_lower, ci_upper, n,
#'   se_basis columns, plus grouping columns if \code{by} is specified),
#'   method (character: "total"),
#'   variance_method (character: reflects the variance parameter value used),
#'   design (reference to source creel_design), conf_level (numeric), and
#'   by_vars (character vector of grouping variable names or NULL).
#'   \code{se_between} is the between-day standard error from
#'   \code{survey::svytotal()} (equals \code{se} when a single count is
#'   recorded per PSU). \code{se_within} is the within-day standard error, the
#'   second stage of the two-stage variance: each sampled day's variance of its
#'   mean count, at that day's own number of counts, expanded by \eqn{N_h/n_h}
#'   (Cochran 1977, ch. 11; Rasmussen et al. 1998 when every day has the same
#'   number). A stratum where any sampled day has a single count adds no
#'   within-day term: its uncorrected day-to-day term already carries the
#'   within-day variation. When that is true of every stratum in a row
#'   (\code{se_basis = "between_day_upper_bound"}), \code{se_between} is the
#'   whole count-sampling standard error, within-day variation included, and
#'   \code{se_within} is \code{NA}: the within-day part cannot be estimated
#'   separately there, which is not the same as its being zero. On a
#'   \code{"mixed"} row \code{se_within} is the within-day term of the strata
#'   that identify one, and \code{se_between} holds the rest. \code{se_basis} says which kind of standard error a
#'   row carries: \code{"within_day"} for a census of days with two or more
#'   counts a day (the finite-population correction removes the day-to-day
#'   term, so the count-sampling variance is the within-day term alone; on
#'   \code{target = "sampled_days"}, where the sampled days are the
#'   population, every stratum whose days all have two or more counts), \code{"two_stage"} where days carry two or more counts but
#'   only some were sampled (an expanded target: the corrected day-to-day term
#'   plus the within-day term), \code{"between_day_upper_bound"} where a day
#'   has one count (the within-day variance cannot be estimated, so the
#'   day-to-day variance is kept and is conservative; every bus-route and ice
#'   design), and \code{"mixed"} for a row spanning more than one kind.
#'   \code{se_basis} describes the count-sampling part of \code{se} only:
#'   a calibration (aerial visibility, angler ratio, camera) or party-size
#'   expansion term, when present, is added on top of it whatever the label.
#'   It is \code{NA} for a registered section with no data. For bus-route designs, a "site_contributions"
#'   attribute is also present containing per-site e_i, pi_i, and
#'   e_i_over_pi_i columns.
#'
#'   For sectioned designs the tibble carries one row per registered section
#'   plus, when \code{aggregate_sections = TRUE}, a \code{.lake_total} row, and
#'   gains \code{section}, \code{prop_of_lake_total},
#'   \code{se_prop_of_lake_total} and \code{data_available} columns.
#'   \code{prop_of_lake_total} is the section's share of the lake-wide total
#'   and \code{se_prop_of_lake_total} its standard error. The share and the
#'   day-to-day part of its SE come from one \code{survey::svyratio()} call,
#'   which accounts for the correlation between a domain total and the overall
#'   total containing it; where days carry two or more counts the within-day
#'   part is added by the delta method, with the sections' within-day
#'   covariance when they share count times. On the
#'   \code{.lake_total} row the share is exactly 1 with a standard error of 0,
#'   which is structural rather than an unpropagated component: that row's share
#'   of itself was never estimated. A section registered by
#'   \code{\link{add_sections}} but absent from the counts reports \code{NA} for
#'   both, alongside \code{data_available = FALSE}.
#'
#' @details
#' The function performs Tier 2 validation before estimation, issuing warnings
#' (not errors) for: zero values in count variables, negative values in count
#' variables, and sparse strata (< 3 observations). When grouped estimation is
#' used (\code{by} is not NULL), additional warnings are issued for sparse
#' groups (< 3 observations per group level).
#'
#' Grouped estimation uses \code{survey::svyby()} internally, which correctly
#' accounts for domain estimation variance. This is different from naive
#' subsetting, which would underestimate variance.
#'
#' \strong{Variance estimation methods:}
#' \itemize{
#'   \item \code{"taylor"} (default): Taylor linearization, computationally
#'     efficient and appropriate for most smooth statistics. This is the
#'     recommended default.
#'   \item \code{"bootstrap"}: Bootstrap resampling with 500 replicates.
#'     Appropriate for non-smooth statistics or verifying Taylor assumptions.
#'     More computationally intensive than Taylor.
#'   \item \code{"jackknife"}: Jackknife resampling (automatic JKn or JK1
#'     selection based on design). Alternative resampling method, deterministic
#'     unlike bootstrap.
#' }
#'
#' @examples
#' # Basic ungrouped usage
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design <- creel_design(calendar, date = date, strata = day_type)
#'
#' counts <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend"),
#'   effort_hours = c(15, 23, 45, 52)
#' )
#'
#' design_with_counts <- add_counts(design, counts)
#' result <- estimate_effort(design_with_counts)
#' print(result)
#'
#' # Grouped by day_type
#' result_grouped <- estimate_effort(design_with_counts, by = day_type)
#' print(result_grouped)
#'
#' # Several grouping variables can be combined in `by` when the data carry them
#'
#' # Custom confidence level
#' result_90 <- estimate_effort(design_with_counts, conf_level = 0.90)
#'
#' # Bootstrap variance estimation
#' result_boot <- estimate_effort(design_with_counts, variance = "bootstrap")
#' print(result_boot)
#'
#' # Jackknife variance estimation
#' result_jk <- estimate_effort(design_with_counts, variance = "jackknife")
#' print(result_jk)
#'
#' # Grouped estimation with bootstrap variance
#' result_grouped_boot <- estimate_effort(design_with_counts, by = day_type, variance = "bootstrap")
#'
#' # Verbose dispatch message (shows which estimator was used for bus-route designs)
#' result_verbose <- estimate_effort(design_with_counts, verbose = TRUE)
#' @family "Estimation"
#' @export
estimate_effort <- function(
  design,
  by = NULL,
  variance = "taylor",
  conf_level = 0.95,
  target = c("period_total", "stratum_total", "sampled_days"),
  verbose = FALSE,
  aggregate_sections = TRUE,
  method = "correlated",
  missing_sections = "warn"
) {
  # Capture by parameter BEFORE validation
  by_quo <- rlang::enquo(by)
  target <- match.arg(target)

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

  # Camera designs have no branch in the dispatch chain below and would fall
  # through to the instantaneous path, which sums the count column (GH #214).
  # Refused before the survey check so a camera design is told which function it
  # wants, rather than being told to call add_counts() first.
  refuse_camera_design(design, "estimate_effort") # nolint: object_usage_linter

  # Validate design$survey exists (skip for bus-route, ice, and aerial: custom dispatch below)
  if (!design$design_type %in% c("bus_route", "ice", "aerial") && is.null(design$survey)) {
    creel_abort(
      c(
        "No survey design available.",
        "x" = "Call {.fn add_counts} before estimating effort.",
        "i" = "Example: {.code design <- add_counts(design, counts)}"
      ),
      class = "creel_error_missing_survey_design"
    )
  }

  # Repeated sampling units are refused here rather than at attach (GH #193).
  # Every branch below sums the count rows -- the aerial one via svytotal scaled
  # by h_open/v, no differently -- so rows sharing a unit key with nothing to
  # separate them are counted as separate sampled units and inflate the estimate
  # by however many of them there are. Estimators that do not sum, notably
  # estimate_effort_aerial_glmm() which models the counts against their flight
  # time, never reach this and keep their multiple rows per day.
  if (is.null(design$count_time_col) && !is.null(design$counts)) {
    refuse_duplicate_psus( # nolint: object_usage_linter
      design$counts,
      psu_key_cols(design, design$psu_col, design$counts, design$unit_cols)
    )
  }

  refuse_reserved_effort_names(design) # nolint: object_usage_linter

  # Bus-route and ice dispatch (after survey NULL check, before standard tier-2 validation)
  if (!is.null(design$design_type) && design$design_type %in% c("bus_route", "ice")) {
    refuse_unexpandable_target(design, target) # nolint: object_usage_linter
    if (verbose) {
      cli::cli_inform(c(
        "i" = "Using bus-route estimator (Jones & Pollock 2012, Eq. 19.4)"
      ))
    }

    # Validate interview data exists
    if (is.null(design$interviews)) {
      creel_abort(
        c(
          "Bus-route effort estimation requires interview data.",
          "x" = "No interview data found in design.",
          "i" = paste0(
            "Call {.fn add_interviews} with {.arg n_counted} and {.arg n_interviewed} parameters."
          )
        ),
        class = "creel_error_missing_data"
      )
    }

    # Resolve by_vars (same tidyselect pattern as standard path but against interviews)
    if (rlang::quo_is_null(by_quo)) {
      by_vars_br <- NULL
    } else {
      by_cols_br <- tidyselect::eval_select(
        by_quo,
        data = design$interviews,
        allow_rename = FALSE,
        allow_empty = FALSE,
        error_call = rlang::caller_env()
      )
      by_vars_br <- names(by_cols_br)
    }
    refuse_reserved_effort_names(design, by_vars_br) # nolint: object_usage_linter

    result <- estimate_effort_br(
      # nolint: object_usage_linter.
      design,
      by_vars_br,
      variance,
      conf_level,
      verbose,
      effort_target = target
    ) # nolint: object_usage_linter

    # Ice-specific: name the effort column for the effort type as well.
    #
    # An alias, not a rename (GH #199). Every other design -- including the
    # degenerate bus route, which is what an ice design is -- returns
    # `estimate`, and generic code reads it: `tidy(x)$estimate`, a rollup across
    # strata or species, a report template. Renaming it away made that read
    # NULL, and `sum(NULL)` is 0, so a season total came back as zero rather
    # than as an error. That is the v5.0.0 book-render defect at a different
    # seam.
    if (identical(design$design_type, "ice")) {
      col_name <- switch(
        design$ice$effort_type,
        time_on_ice = "total_effort_hr_on_ice",
        active_fishing_time = "total_effort_hr_active",
        "estimate"
      )
      if (!identical(col_name, "estimate")) {
        result$estimates[[col_name]] <- result$estimates$estimate
      }
    }

    return(result)
  }

  # Aerial dispatch — svytotal scaled by h_open/v (Pollock et al. 1994 sec.15.6.1)
  if (!is.null(design$design_type) && identical(design$design_type, "aerial")) {
    refuse_unexpandable_target(design, target) # nolint: object_usage_linter
    if (is.null(design$counts)) {
      creel_abort(
        c(
          "Aerial effort estimation requires count data.",
          "x" = "No count data found in design.",
          "i" = "Call {.fn add_counts} before estimating aerial effort."
        ),
        class = "creel_error_missing_data"
      )
    }
    # `by` used to be dropped here, returning the pooled number as if it
    # answered the grouped question (GH #366). Grouped aerial effort is the
    # grouped count total scaled to angler-hours, each group carrying the
    # shared a and v uncertainty in its own SE.
    if (!rlang::quo_is_null(by_quo)) {
      by_vars <- eval_select_count_by( # nolint: object_usage_linter
        by_quo,
        design,
        species_route = FALSE,
        error_call = rlang::caller_env()
      )
      return(mask_unidentified_se_split(estimate_effort_grouped( # nolint: object_usage_linter
        design, by_vars, variance, conf_level,
        target = target, include_calibration = TRUE
      )))
    }
    return(mask_unidentified_se_split( # nolint: object_usage_linter
      estimate_effort_aerial(design, variance, conf_level, verbose, effort_target = target) # nolint
    ))
  }

  # The sectioned estimator groups by section only; `by` was dropped without
  # a word, so a per-day-type request came back as per-section rows (GH #366).
  # Refused before the period-length warning, which would otherwise come first.
  if (!is.null(design[["sections"]]) && !rlang::quo_is_null(by_quo)) {
    creel_abort(
      c(
        "{.arg by} is not supported for sectioned designs.",
        "x" = "Sectioned effort is estimated per section, with a lake total.",
        "i" = "Drop {.arg by}, or filter the counts to the group of interest \\
               before estimating."
      ),
      class = "creel_error_dispatch_unsupported"
    )
  }

  # Finding 13: an instantaneous count with no T_d expands to the season without
  # ever being multiplied by the length of the period it was randomised within,
  # so the returned quantity is not angler-hours. Fires here, after the dispatches
  # that do not take the count-expansion path, and before the sectioned one, which
  # does.
  warn_missing_period_length(design) # nolint: object_usage_linter

  # Section dispatch (v0.7.0+ — only fires when add_sections() was called)
  if (!is.null(design[["sections"]])) {
    # Expanded targets run through per-section estimate_effort_total() and a
    # target-aware lake total (GH #231); hand-checked against the stratified
    # expansion, estimate and SE, per section and for the lake total (GH #520).
    return(mask_unidentified_se_split(estimate_effort_sections( # nolint: object_usage_linter
      # nolint: object_usage_linter
      design,
      variance,
      conf_level,
      aggregate_sections,
      method,
      missing_sections,
      target = target
    )))
  }

  # Tier 2 validation - data quality checks (warnings only)
  warn_tier2_issues(design) # nolint: object_usage_linter

  # Route to grouped or ungrouped estimation
  if (rlang::quo_is_null(by_quo)) {
    # Ungrouped estimation (Phase 4 behavior)
    return(mask_unidentified_se_split( # nolint: object_usage_linter
      estimate_effort_total(design, variance, conf_level, target = target) # nolint: object_usage_linter
    ))
  } else {
    # Grouped estimation (Phase 5 behavior)
    # Resolve by parameter to column names
    by_vars <- eval_select_count_by( # nolint: object_usage_linter
      by_quo,
      design,
      species_route = FALSE,
      error_call = rlang::caller_env()
    )

    return(mask_unidentified_se_split( # nolint: object_usage_linter
      estimate_effort_grouped(design, by_vars, variance, conf_level, target = target) # nolint: object_usage_linter
    ))
  }
}

#' Estimate CPUE (Catch Per Unit Effort) from a creel survey design
#'
#' Computes CPUE estimates with standard errors and confidence intervals
#' from a creel survey design with attached interview data. Supports both
#' ratio-of-means (for complete trips) and mean-of-ratios (for incomplete trips)
#' estimation methods.
#'
#' The mean of ratios is derived for anglers (Hoenig et al. 1997), and an
#' interview is a party: meeting a party meets all its anglers. When
#' [add_interviews()] was given an `n_anglers` column, each party's rate per
#' angler-hour is therefore weighted by its size, so the estimate is total catch
#' over total angler-hours rather than an average over parties (GH #513).
#' Without one, or with a constant party size, every party counts once.
#'
#' @param design A creel_design object with interviews attached via
#'   \code{\link{add_interviews}}. The design must have an interview survey object
#'   constructed with catch and effort columns.
#' @param by Optional tidy selector for grouping variables. Accepts bare column
#'   names (e.g., \code{by = day_type}), multiple columns (e.g.,
#'   \code{by = c(day_type, location)}), or tidyselect helpers (e.g.,
#'   \code{by = starts_with("day")}). When NULL (default), computes a single
#'   CPUE estimate across all interviews.
#'
#'   Two kinds of column are not groupings and are refused: the interview id,
#'   as registered by [add_catch()], [add_lengths()] or [add_ages()], which
#'   holds one value per interview and so leaves no within-group variance to
#'   estimate; and columns the package derived rather than the user supplying,
#'   such as `.angler_effort`. A wildcard selector drops the derived columns
#'   silently; asking for one specifically is an error. A column of your own is
#'   never treated as derived, whatever it is called.
#' @param variance Character string specifying variance estimation method.
#'   Options: \code{"taylor"} (default, Taylor linearization),
#'   \code{"bootstrap"} (bootstrap resampling with 500 replicates), or
#'   \code{"jackknife"} (jackknife resampling, automatic JKn/JK1 selection).
#' @param conf_level Numeric confidence level for confidence intervals (default:
#'   0.95 for 95% confidence intervals). Must be between 0 and 1.
#' @param estimator Character string specifying estimation method. Options:
#'   \code{"ratio-of-means"} (default, for complete trips), \code{"mor"}
#'   (mean-of-ratios, for incomplete trips), or \code{"mortr"} (truncated
#'   mean-of-ratios — same as \code{"mor"} but \code{truncate_at} is
#'   mandatory and defaults to 0.5 h). MOR and MORtr require the trip_status
#'   field and error if no incomplete trips are available. See Details.
#' @param use_trips Character string specifying which trip type to use when
#'   trip_status field is provided. Options: \code{"complete"} uses only
#'   complete trips with ratio-of-means estimator; \code{"incomplete"} uses
#'   only incomplete trips with MOR; \code{"all"} uses all interviews
#'   (complete + incomplete) with MOR — the correct choice for roving designs;
#'   \code{"diagnostic"} estimates CPUE using both trip types and returns a
#'   comparison table. Default is NULL. When NULL and
#'   \code{interview_type = "roving"} (set via \code{add_interviews}),
#'   automatically defaults to \code{"all"} + MOR. Otherwise defaults to
#'   \code{"complete"}. Parameter is ignored when trip_status field is not
#'   provided (backward compatibility). For bus-route and ice designs the set is
#'   \code{"complete"} (default), \code{"incomplete"} or \code{"diagnostic"};
#'   \code{"all"} is not an estimator there, and the roving auto-route to
#'   \code{"all"} + MOR does not apply. See Details.
#' @param truncate_at Numeric minimum trip duration (hours) for MOR estimation.
#'   Default is 0.5 hours (30 minutes) per Hoenig et al. (1997) to prevent
#'   unstable variance from very short trips. Trips with duration < truncate_at
#'   are excluded before MOR estimation. Set to NULL to disable truncation
#'   (research mode only). Ignored for ratio-of-means estimator.
#' @param targeted Logical. When \code{TRUE} (default), all trips are used.
#'   When \code{FALSE}, zero-catch trips are excluded before estimation —
#'   appropriate for non-targeted species where most trips have zero catch. The
#'   estimate is then the rate among the trips that were kept, not the
#'   fishery-wide rate. A \code{cli_warn()} is emitted when more than 70\% of
#'   trips have zero catch and \code{targeted = TRUE} (possible
#'   mis-specification).
#'
#'   Which estimators read it, and what "zero catch" means to each:
#'   \itemize{
#'     \item \code{"mor"} / \code{"mortr"} without \code{by = species}:
#'       excludes trips with zero \emph{total} catch.
#'     \item \code{"mor"} / \code{"mortr"} with \code{by = species}:
#'       excludes, per species, the trips that caught none of that species.
#'       The 70\% warning is likewise per species. Both previously tested the
#'       total catch, which made them inert on any species request (GH #304).
#'     \item \code{"regression"} with \code{by = species}: same per-species
#'       exclusion (GH #290).
#'     \item \code{"regression"} without \code{by = species}: ignored.
#'     \item \code{"ratio-of-means"}: ignored on every path.
#'   }
#' @param missing_sections Character string controlling behavior when a
#'   registered section has no interview observations. \code{"warn"} (default)
#'   emits a \code{cli_warn()} and inserts an NA row with
#'   \code{data_available = FALSE}. \code{"error"} aborts with
#'   \code{cli_abort()}. Ignored for non-sectioned designs.
#' @param force_origin Logical. When \code{estimator = "regression"}, whether
#'   to force the regression through the origin (\code{catch ~ effort - 1}).
#'   Default \code{TRUE} (standard CPUE\eqn{_3} formulation per Petrere et al.
#'   2010). Set to \code{FALSE} to allow a free intercept. Ignored for other
#'   estimators.
#'
#' @note When called on a sectioned design, no \code{.lake_total} row is
#'   produced. Catch rates (fish per angler-hour) are not additive across
#'   sections. Lake-wide catch rate requires a separate unsectioned call on
#'   the full design. See \code{estimate_total_catch()} for lake-wide total
#'   catch estimation.
#'
#' @note \code{estimator = "regression"} is the slope of catch on angler
#'   effort across interviews: \code{sum(c e) / sum(e^2)} through the origin,
#'   a ratio estimated with \code{survey::svyratio()}, or the
#'   \code{survey::svyglm()} coefficient with an intercept. Its standard error
#'   comes from the same day-clustered interview survey as the other rates,
#'   under the \code{variance} method you ask for, and a stratum or group
#'   interviewed on a single day is refused (GH #665); it was a
#'   leave-one-interview-out jackknife. On a sectioned design it fits one
#'   regression per section, on that section's interviews alone, so
#'   section-level regression standard errors rest on that section's days and
#'   are correspondingly less stable. This is a property of sectioning rather than of
#'   the estimator; a section with fewer than three interviews cannot be fitted
#'   at all. \code{species} in \code{by} fits one regression per species, on
#'   that species' catch against the same angler effort, with zero-catch
#'   interviews retained by default.
#'
#' @return A creel_estimates S3 object (list) with components: estimates
#'   (tibble with estimate, se, ci_lower, ci_upper, n columns, plus grouping
#'   columns if \code{by} is specified), method (character: names the estimator
#'   and the shape of the result. The base names are
#'   \code{"ratio-of-means-cpue"}, \code{"mean-of-ratios-cpue"},
#'   \code{"mean-of-ratios-truncated-cpue"} and \code{"regression-cpue"}, each
#'   gaining a \code{"-sections"} suffix on a sectioned design. The
#'   \code{"-species"} suffix, and the \code{"-per-angler"} suffix when
#'   normalized, mark a species-level and an angler-normalized result
#'   respectively; \code{"regression-cpue-species"} is returned for a species
#'   request under \code{estimator = "regression"}),
#'   variance_method (character: the variance that ran, the \code{variance}
#'   argument, for every estimator including \code{"regression"}),
#'   design (reference to source creel_design), conf_level (numeric), and
#'   by_vars (character vector of grouping variable names or NULL).
#'   The \code{estimator} component records the estimator as you asked for it,
#'   \code{"mortr"} included, which \code{method} cannot: it reports mandatory
#'   truncation and the default threshold with the same string.
#'
#' @section Rates across strata:
#' A rate estimated across strata -- with no \code{by}, or with \code{by}
#' columns that are not all strata -- is the population rate: the season's
#' total of the fish counted (caught, harvested or released, as the function
#' estimates) over its total effort, built stratum by stratum (Pollock et al.
#' 1994, sec. 15.3.3.6):
#' \deqn{\hat{R} = \sum_h \hat{E}_h \hat{R}_h / \sum_h \hat{E}_h,}
#' where \eqn{\hat{E}_h} is the stratum's effort from
#' \code{estimate_effort(design, by = <strata>)}. Each interview in stratum
#' \eqn{h} is weighted \eqn{\hat{E}_h / D_h}, with \eqn{D_h} the stratum's
#' interviewed effort (or, for a mean of ratios, its interviewed anglers), so a
#' group that is not a stratum is weighted by its own effort in each stratum.
#' The standard error adds the effort estimate's variance to the interview
#' survey's, by the delta method.
#'
#' Pooling the interviews alone would weight each stratum by how heavily it
#' was interviewed, not by how much it was fished: sampling weekends more
#' often than weekdays, or taking the same number of interviews on quiet and
#' busy days, then biases the rate. On a simulated season the
#' interview-weighted rate was off by +22 and -11 percent (GH #691).
#'
#' A design with more than one stratum therefore needs counts for such a rate
#' and is refused without them (class \code{creel_error_rate_needs_effort});
#' a rate \code{by} the strata needs none. A stratum that was fished but has
#' no interviews among the trips used (\code{use_trips}) has no rate, so the
#' pooled rate is refused, naming it, rather than reported over the other
#' strata as though it covered the season. Within one stratum nothing is
#' pooled and nothing changes.
#'
#' The same combination applies on every route:
#' \itemize{
#'   \item \code{by = species}: each species' rate is weighted by the strata's
#'     effort, so the species rates sum to the all-species rate.
#'   \item Sectioned designs: each section's rate is weighted by that section's
#'     own effort in each stratum, from its own counts.
#'   \item \code{estimator = "regression"}: each stratum's slope is estimated
#'     on its own and \eqn{\hat{R} = \sum_h \hat{E}_h \hat{b}_h / \sum_h
#'     \hat{E}_h}, with the variance of the slopes and of the effort. A
#'     regression grouped by a column that is not a stratum is refused (class
#'     \code{creel_error_regression_pooled_group}): such a group has no effort
#'     of its own to weight its slopes by.
#'   \item Bus-route and ice designs: each stratum's days are weighted by its
#'     calendar days over its sampled days, so the rate is the expanded catch
#'     over the expanded effort. The sampled days must include days nobody
#'     fished, so the design's register (\code{creel_design(sampled = )}) is
#'     required, and the call is refused without it.
#' }
#'
#' @references
#'   Pollock, K. H., Jones, C. M., and Brown, T. L. (1994). \emph{Angler
#'   Survey Methods and Their Applications in Fisheries Management}. American
#'   Fisheries Society Special Publication 25.
#'
#'   Lohr, S. L. (2022). \emph{Sampling: Design and Analysis}, 3rd ed. CRC
#'   Press, Boca Raton, FL.
#'
#' @section Rates within a day:
#' Within a stratum, every interview has the same weight. The rate is a ratio
#' of the stratum's totals only if the interviews are self-weighting within
#' the day: every angler present is interviewed, or the number of interviews
#' on a day is proportional to the anglers fishing it. A fixed number of
#' interviews a day counts a busy day no more than a quiet one, and if the
#' rate also differs between busy and quiet days the rate is biased (Lohr
#' 2022, sec. 7.2.2; GH #698). Either condition alone gives about no bias.
#' The same holds for a mean of ratios, whose interviews are weighted equally
#' too. [check_interview_weighting()] compares interviews with counts day by
#' day and flags strata where this matters for the complete-trip ratio of
#' means; it does not compute the mean-of-ratios rate.
#'
#' @section Package Options:
#' \strong{Complete Trip Percentage Threshold:}
#' The package option \code{tidycreel.min_complete_pct} controls the threshold
#' for complete trip percentage warnings (default: 0.10 = 10\%). When the
#' percentage of complete trips falls below this threshold, a warning is issued
#' referencing Pollock et al. roving-access design best practices. Users can
#' set a custom threshold for their session:
#'
#' \code{options(tidycreel.min_complete_pct = 0.05)}
#'
#' The default 10\% threshold follows Pollock et al. recommendations for
#' scientifically valid estimation. Lowering the threshold is appropriate only
#' for special cases with documented justification. Warnings help ensure data
#' quality and guide users toward diagnostic validation when complete trip
#' samples are insufficient.
#'
#' @details
#' \strong{Trip Type Selection (use_trips):}
#' When trip_status is provided, the \code{use_trips} parameter controls which
#' trips are used for estimation. For access-point designs
#' (\code{interview_type = "access"}, the default), \code{use_trips} defaults
#' to \code{"complete"}: interviews are taken at trip end, so complete trips
#' are representative and avoid length-of-stay bias (Pollock et al. 1994).
#' For roving designs (\code{interview_type = "roving"}), \code{use_trips}
#' automatically defaults to \code{"all"} with the MOR estimator: the clerk
#' intercepts trips mid-stream, so all interviews — complete and incomplete —
#' are valid inputs (Hoenig et al. 1997). Set \code{use_trips = "incomplete"}
#' to restrict MOR to incomplete trips only. Set \code{use_trips = "diagnostic"}
#' to run both complete and incomplete trip estimation and return a comparison
#' object with difference metrics. Diagnostic mode requires both trip types.
#' When trip_status is not provided, use_trips is ignored for backward
#' compatibility with v0.2.0.
#'
#' \strong{Ratio-of-Means (default):}
#' CPUE is estimated as the ratio of total catch to total effort. This is the
#' appropriate estimator for complete trip interviews (interview at trip end).
#' The function uses survey::svyratio() internally, which correctly accounts
#' for the correlation between catch and effort in variance estimation.
#'
#' \strong{Mean-of-Ratios (MOR):}
#' When \code{estimator = "mor"}, CPUE is estimated as the mean of individual
#' catch/effort ratios. This is the statistically appropriate estimator for
#' incomplete trip interviews (interview during trip). MOR automatically filters
#' to incomplete trips only and requires the trip_status field. The function
#' uses survey::svymean() on individual ratios.
#'
#' \strong{Trip Truncation:}
#' Very short incomplete trips can produce extreme catch/effort ratios that
#' dominate variance estimation. Following Hoenig et al. (1997), the default
#' \code{truncate_at = 0.5} hours (30 minutes) excludes trips shorter than
#' this threshold before MOR estimation. The survey design is rebuilt with
#' the truncated sample for correct variance computation. Set \code{truncate_at = NULL}
#' to disable truncation (research mode only). Truncation only applies to MOR
#' estimator; ratio-of-means ignores this parameter.
#'
#' The function performs sample size validation before estimation: errors if
#' n < 10 (ungrouped or any group), warns if 10 <= n < 30. For MOR, validation
#' uses the post-truncation sample size. This follows best practices for ratio
#' estimation stability.
#'
#' When grouped estimation is used (\code{by} is not NULL), survey::svyby()
#' correctly accounts for domain estimation variance.
#'
#' \strong{Variance estimation methods:}
#' \itemize{
#'   \item \code{"taylor"} (default): Taylor linearization, computationally
#'     efficient and appropriate for smooth statistics like ratios.
#'   \item \code{"bootstrap"}: Bootstrap resampling with 500 replicates.
#'     Appropriate for verifying Taylor assumptions.
#'   \item \code{"jackknife"}: Jackknife resampling (automatic JKn or JK1
#'     selection based on design). Alternative resampling method.
#' }
#'
#' @examples
#' # Basic ungrouped CPUE
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design <- creel_design(calendar, date = date, strata = day_type)
#' # Counts: a rate across day types is weighted by each day type's effort
#' counts <- data.frame(
#'   date = calendar$date, day_type = calendar$day_type,
#'   effort_hours = c(20, 25, 60, 70)
#' )
#' design <- add_counts(design, counts)
#'
#' interviews <- data.frame(
#'   date = as.Date(rep(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04"), each = 10)),
#'   catch_total = rpois(40, lambda = 3),
#'   hours_fished = runif(40, min = 1, max = 6),
#'   # Both trip types on every day, so each day type has a rate from either
#'   trip_status = rep(c("complete", "incomplete"), times = 20),
#'   trip_duration = runif(40, min = 1, max = 6)
#' )
#'
#' design_with_interviews <- add_interviews(design, interviews,
#'   catch = catch_total,
#'   effort = hours_fished,
#'   trip_status = trip_status,
#'   trip_duration = trip_duration
#' )
#' result <- estimate_catch_rate(design_with_interviews)
#' print(result)
#'
#' # Grouped by day_type
#' result_grouped <- estimate_catch_rate(design_with_interviews, by = day_type)
#' print(result_grouped)
#'
#' # Custom confidence level
#' result_90 <- estimate_catch_rate(design_with_interviews, conf_level = 0.90)
#'
#' # Bootstrap variance estimation
#' result_boot <- estimate_catch_rate(design_with_interviews, variance = "bootstrap")
#'
#' # Mean-of-ratios for incomplete trips
#' result_mor <- estimate_catch_rate(design_with_interviews, estimator = "mor")
#'
#' # Mean-of-ratios with custom truncation threshold
#' result_mor_1h <- estimate_catch_rate(design_with_interviews, estimator = "mor", truncate_at = 1.0)
#' @family "Estimation"
#' @export
estimate_catch_rate <- function(
  design,
  by = NULL,
  variance = "taylor",
  conf_level = 0.95,
  estimator = NULL,
  use_trips = NULL,
  truncate_at = 0.5,
  targeted = TRUE,
  missing_sections = "warn",
  force_origin = TRUE
) {
  # Capture by parameter BEFORE validation
  by_quo <- rlang::enquo(by)

  # Track whether use_trips / estimator were explicitly provided
  use_trips_is_default <- is.null(use_trips)
  estimator_is_default <- is.null(estimator)
  if (is.null(use_trips)) {
    use_trips <- "complete"
  }
  if (is.null(estimator)) {
    estimator <- "ratio-of-means"
  }

  # Auto-route roving designs: when interview_type="roving" and the user has not
  # specified use_trips or estimator, default to all-trip MOR (Hoenig 1997).
  # Access-point designs keep the ROM-on-complete default.
  #
  # Bus-route and ice designs are excluded at the point of resolution rather
  # than undone downstream (GH #270). They estimate a completed-trip
  # Horvitz-Thompson total and "all" is not an estimator there, so the route has
  # nothing to offer them. Routing first and reversing later cost this function
  # an outright abort: the reversal reads `use_trips_is_default`, which the
  # route itself had to clear -- see the FALSE assignment below, which stops the
  # mor/incomplete auto-adjust from undoing the route on a standard design.
  # `resolve_total_rate_spec()` gates on the same condition, and the harvest and
  # release rates get it structurally by returning before this block.
  ht_design <- !is.null(design$design_type) &&
    design$design_type %in% c("bus_route", "ice")

  roving_auto <- !ht_design &&
    identical(design$interview_type, "roving") &&
    use_trips_is_default &&
    estimator_is_default
  if (roving_auto) {
    use_trips <- "all"
    estimator <- "mor"
    use_trips_is_default <- FALSE
  }

  # Validate variance parameter
  validate_targeted(targeted) # nolint: object_usage_linter

  valid_methods <- c("taylor", "bootstrap", "jackknife")
  if (!variance %in% valid_methods) {
    creel_abort(c(
      "Invalid variance method: {.val {variance}}",
      "x" = "Must be one of: {.val {valid_methods}}",
      "i" = "Default is {.val taylor} (Taylor linearization)"
    ))
  }

  # Validate estimator parameter
  valid_estimators <- c("ratio-of-means", "mor", "mortr", "regression")
  if (!estimator %in% valid_estimators) {
    creel_abort(c(
      "Invalid estimator: {.val {estimator}}",
      "x" = "Must be one of: {.val {valid_estimators}}",
      "i" = paste(
        "{.val ratio-of-means} for complete trips,",
        "{.val mor} for incomplete trips,",
        "{.val mortr} for truncated mean-of-ratios,",
        "{.val regression} for the slope of catch on effort (CPUE3)"
      )
    ))
  }

  # Normalise mortr -> mor with mandatory truncation
  if (estimator == "mortr") {
    if (is.null(truncate_at)) {
      truncate_at <- 0.5
    }
    estimator <- "mor"
    mortr_active <- TRUE
  } else {
    mortr_active <- FALSE
  }

  # Validate truncate_at parameter
  if (
    !is.null(truncate_at) &&
      (!is.numeric(truncate_at) ||
         length(truncate_at) != 1L ||
         is.na(truncate_at) ||
         truncate_at <= 0)
  ) {
    creel_abort(c(
      "Invalid truncate_at: {.val {truncate_at}}",
      "x" = "truncate_at must be positive or NULL",
      "i" = "Default is 0.5 hours (30 minutes) per Hoenig et al. (1997)"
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

  # Validate design$interview_survey exists
  if (is.null(design$interview_survey)) {
    creel_abort(c(
      "No interview survey design available.",
      "x" = "Call {.fn add_interviews} before estimating CPUE.",
      "i" = "Example: {.code design <- add_interviews(design, interviews, catch = catch_total, effort = hours_fished)}"
    ))
  }

  # Validate design$catch_col and design$effort_col exist
  if (is.null(design$catch_col) || is.null(design$effort_col)) {
    creel_abort(c(
      "No catch or effort column available.",
      "x" = "Design must have catch_col and effort_col set.",
      "i" = "Call {.fn add_interviews} with catch and effort parameters."
    ))
  }

  # Bus-route / ice dispatch (before the use_trips block, which filters
  # interviews the bus-route path filters for itself). estimate_total_catch()
  # and estimate_effort() already take the Horvitz-Thompson route on these
  # designs, so CPUE coming off the standard interview survey did not reconcile
  # with the design's own totals (finding 17).
  #
  # Species CPUE is built one species at a time, so it needs its own entry point
  # on this path; it kept the standard interview survey until finding 18, which
  # left the species rates contradicting the all-species rate on the same object.
  if (!is.null(design$design_type) && design$design_type %in% c("bus_route", "ice")) {
    by_info_br <- resolve_species_by(by_quo, design) # nolint: object_usage_linter

    # "all" is not an estimator here, so an unspecified use_trips resolves to
    # "complete", matching estimate_harvest_rate(). The roving auto-route can no
    # longer reach this branch -- it is gated on design type above (GH #270).
    # Until then it fired first and was reversed here, and the reversal read a
    # flag the route had already cleared, so a bus-route or ice design declared
    # roving could not produce a catch rate at all.
    use_trips_br <- if (use_trips_is_default) "complete" else use_trips
    validate_use_trips_br(use_trips_br) # nolint: object_usage_linter

    if (is.null(by_info_br$species_var)) {
      return(estimate_catch_br( # nolint: object_usage_linter
        design,
        by_info_br$interview_vars,
        variance,
        conf_level,
        verbose = FALSE,
        use_trips = use_trips_br,
        truncate_at = truncate_at
      ))
    }

    if (is.null(design[["catch"]])) {
      creel_abort(c(
        "Species-level CPUE requires catch data.",
        "x" = "{.field species} found in {.arg by} but {.fn add_catch} has not been called.",
        "i" = "Call {.fn add_catch} before using species grouping in {.fn estimate_catch_rate}."
      ))
    }

    return(estimate_rate_species_br( # nolint: object_usage_linter
      design,
      species_col = by_info_br$species_var,
      interview_by_vars = by_info_br$interview_vars,
      variance_method = variance,
      conf_level = conf_level,
      use_trips = use_trips_br,
      truncate_at = truncate_at,
      metric = "cpue"
    ))
  }

  # Backward compatibility: if trip_status_col is NULL, skip all use_trips logic
  # This ensures perfect v0.2.0 compatibility when trip_status not provided
  has_trip_status <- !is.null(design$trip_status_col)

  if (has_trip_status) {
    # Validate use_trips parameter
    valid_use_trips <- c("complete", "incomplete", "all", "diagnostic")
    if (!use_trips %in% valid_use_trips) {
      creel_abort(c(
        "Invalid use_trips value: {.val {use_trips}}",
        "x" = "Must be one of: {.val {valid_use_trips}}",
        "i" = paste(
          "{.val complete} for complete trips (default for access designs),",
          "{.val incomplete} for incomplete trips only,",
          "{.val all} for all trips via MOR (default for roving designs),",
          "{.val diagnostic} for comparison"
        )
      ))
    }

    # Handle diagnostic mode
    if (use_trips == "diagnostic") {
      # Diagnostic mode requires both complete and incomplete trips
      trip_status_col <- design$trip_status_col
      n_complete <- sum(design$interviews[[trip_status_col]] == "complete", na.rm = TRUE)
      n_incomplete <- sum(design$interviews[[trip_status_col]] == "incomplete", na.rm = TRUE)

      if (n_complete == 0) {
        creel_abort(c(
          "Diagnostic mode requires complete trips",
          "x" = "Dataset has 0 complete trips",
          "i" = "Diagnostic mode compares complete vs incomplete trip estimates",
          "i" = "Ensure trip_status includes complete trips in interview data"
        ))
      }

      if (n_incomplete == 0) {
        creel_abort(c(
          "Diagnostic mode requires incomplete trips",
          "x" = "Dataset has 0 incomplete trips",
          "i" = "Diagnostic mode compares complete vs incomplete trip estimates",
          "i" = "Ensure trip_status includes incomplete trips in interview data"
        ))
      }

      # Informative message about diagnostic comparison
      cli::cli_inform(c(
        "i" = "Running diagnostic comparison",
        " " = "Complete trips (n={n_complete}) vs Incomplete trips (n={n_incomplete})"
      ))

      # Call estimate_catch_rate recursively for both trip types. A comparison
      # on the same interviews: neither rate is effort-weighted (GH #691).
      old_pooling <- rate_pooling_state$off # nolint: object_usage_linter
      rate_pooling_state$off <- TRUE # nolint: object_usage_linter
      on.exit(rate_pooling_state$off <- old_pooling, add = TRUE) # nolint: object_usage_linter
      complete_result <- estimate_catch_rate(
        design = design,
        by = !!by_quo,
        variance = variance,
        conf_level = conf_level,
        estimator = "ratio-of-means",
        use_trips = "complete",
        truncate_at = truncate_at
      )

      incomplete_result <- suppressWarnings(
        estimate_catch_rate(
          design = design,
          by = !!by_quo,
          variance = variance,
          conf_level = conf_level,
          estimator = "mor",
          use_trips = "incomplete",
          truncate_at = truncate_at
        )
      )

      # Build comparison data frame
      if (rlang::quo_is_null(by_quo)) {
        # Ungrouped: simple two-row comparison
        comparison <- data.frame(
          trip_type = c("complete", "incomplete"),
          estimate = c(complete_result$estimates$estimate, incomplete_result$estimates$estimate),
          se = c(complete_result$estimates$se, incomplete_result$estimates$se),
          ci_lower = c(complete_result$estimates$ci_lower, incomplete_result$estimates$ci_lower),
          ci_upper = c(complete_result$estimates$ci_upper, incomplete_result$estimates$ci_upper),
          n = c(complete_result$estimates$n, incomplete_result$estimates$n),
          stringsAsFactors = FALSE
        )

        # Calculate overall difference metrics
        diff_estimate <- complete_result$estimates$estimate - incomplete_result$estimates$estimate
        ratio_estimate <- complete_result$estimates$estimate / incomplete_result$estimates$estimate

        # Interpretation guidance
        threshold <- 0.1 * complete_result$estimates$estimate
        if (abs(diff_estimate) < threshold) {
          interpretation <- "Estimates are similar (difference < 10% of complete estimate)"
        } else {
          interpretation <- paste(
            "Estimates differ substantially",
            "(difference >= 10% of complete estimate) - investigate causes"
          )
        }
      } else {
        # Grouped: comparison within each group
        # Add trip_type column to each result
        complete_comparison <- complete_result$estimates
        complete_comparison$trip_type <- "complete"

        incomplete_comparison <- incomplete_result$estimates
        incomplete_comparison$trip_type <- "incomplete"

        # Combine into single comparison table
        comparison <- rbind(complete_comparison, incomplete_comparison)

        # Reorder columns to put trip_type first (after grouping columns)
        by_vars <- complete_result$by_vars
        other_cols <- setdiff(names(comparison), c(by_vars, "trip_type"))
        comparison <- comparison[, c(by_vars, "trip_type", other_cols)]

        # Calculate difference metrics per group
        diff_estimate <- complete_comparison$estimate - incomplete_comparison$estimate
        ratio_estimate <- complete_comparison$estimate / incomplete_comparison$estimate

        # Interpretation guidance for grouped
        interpretation <- paste(
          "See comparison table for within-group differences.",
          "Investigate groups with ratio_estimate far from 1.0"
        )
      }

      # Return diagnostic object
      result <- list(
        comparison = comparison,
        complete_result = complete_result,
        incomplete_result = incomplete_result,
        diff_estimate = diff_estimate,
        ratio_estimate = ratio_estimate,
        interpretation = interpretation,
        conf_level = conf_level,
        by_vars = complete_result$by_vars
      )

      class(result) <- c("creel_estimates_diagnostic", "list")
      return(result)
    }

    # Validate use_trips + estimator combination
    if (use_trips == "incomplete" && estimator == "ratio-of-means") {
      creel_abort(c(
        "Invalid combination: use_trips='incomplete' with estimator='ratio-of-means'",
        "x" = "Incomplete trips require mean-of-ratios (MOR) estimator",
        "i" = "Incomplete trips have length-of-stay bias (Pollock et al.)",
        "i" = "Use {.code estimator = 'mor'} with {.code use_trips = 'incomplete'}",
        "i" = "Or use {.code use_trips = 'complete'} (default) with ratio-of-means"
      ))
    }

    # Auto-adjust use_trips when estimator=mor requested with default use_trips
    if (estimator == "mor" && use_trips_is_default) {
      use_trips <- "incomplete"
      # Clear the is_default flag since we're now explicitly using incomplete
      use_trips_is_default <- FALSE
    }

    # Force MOR estimator for incomplete trips when estimator not explicitly set
    # NOTE: Above validation ensures if we reach here with use_trips='incomplete', estimator must be 'mor'
    if (use_trips == "incomplete") {
      estimator <- "mor"
    }

    # Filter to selected trip type and validate sample size
    trip_status_col <- design$trip_status_col
    n_complete <- sum(design$interviews[[trip_status_col]] == "complete", na.rm = TRUE)
    n_incomplete <- sum(design$interviews[[trip_status_col]] == "incomplete", na.rm = TRUE)
    n_total <- n_complete + n_incomplete

    # Warn if complete trip percentage is below threshold (uses package option).
    # Skip for use_trips="all": incomplete trips are expected in roving designs.
    if (use_trips != "all") {
      if (rlang::quo_is_null(by_quo)) {
        # Ungrouped: overall warning
        warn_low_complete_pct(n_complete, n_total) # nolint: object_usage_linter
      } else {
        # Grouped: per-group warnings (before filtering)
        # Resolve by parameter to column names for grouping, handling species col
        warn_by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter
        warn_by_vars <- warn_by_info$interview_vars # only interview-level vars for grouping

        if (!is.null(warn_by_vars)) {
          # Split data by interview-level groups and check each group
          group_list <- split(design$interviews, design$interviews[warn_by_vars], drop = TRUE)

          for (group_name in names(group_list)) {
            group_data <- group_list[[group_name]]
            n_complete_group <- sum(group_data[[trip_status_col]] == "complete", na.rm = TRUE)
            n_total_group <- sum(!is.na(group_data[[trip_status_col]]))

            # Warn if this group has low complete trip percentage
            warn_low_complete_pct(n_complete_group, n_total_group) # nolint: object_usage_linter
          }
        } else {
          # Only species in by= (no interview grouping) — warn overall
          warn_low_complete_pct(n_complete, n_total) # nolint: object_usage_linter
        }
      }
    }

    if (use_trips == "complete") {
      # Check complete trips available
      if (n_complete == 0) {
        creel_abort(c(
          "No complete trips available for estimation",
          "x" = "use_trips='complete' but dataset has 0 complete trips",
          "i" = "Use {.code use_trips = 'incomplete'} if incomplete trips are available",
          "i" = "Or check trip_status values in interview data"
        ), class = "creel_error_no_complete_trips")
      }

      # Check sample size for complete trips
      if (n_complete < 10) {
        creel_abort(c(
          "Insufficient complete trips for estimation",
          "x" = "use_trips='complete' but only {n_complete} complete trip{?s} available",
          "i" = "Need at least 10 complete trips for stable estimates",
          "i" = "Consider using diagnostic mode with {.code use_trips = 'incomplete'} if appropriate",
          "i" = "See roving-access design documentation for guidance"
        ))
      }

      # Informative message about trip selection
      pct_complete <- round(100 * n_complete / n_total, 1) # nolint: object_usage_linter
      if (use_trips_is_default) {
        cli::cli_inform(c(
          "i" = "Using complete trips for CPUE estimation",
          " " = "(n={n_complete}, {pct_complete}% of {n_total} interviews) [default]"
        ))
      } else {
        cli::cli_inform(c(
          "i" = "Using complete trips for CPUE estimation",
          " " = "(n={n_complete}, {pct_complete}% of {n_total} interviews)"
        ))
      }

      # Filter to complete trips and rebuild survey design
      complete_interviews <- design$interviews[design$interviews[[trip_status_col]] == "complete", ]
      design <- rebuild_interview_survey(design, complete_interviews) # nolint: object_usage_linter
    } else if (use_trips == "incomplete") {
      # Check incomplete trips available
      if (n_incomplete == 0) {
        creel_abort(c(
          "No incomplete trips available for estimation",
          "x" = "use_trips='incomplete' but dataset has 0 incomplete trips",
          "i" = "Use {.code use_trips = 'complete'} (default) for complete trips",
          "i" = "Or check trip_status values in interview data"
        ))
      }

      # Informative message about trip selection
      pct_incomplete <- round(100 * n_incomplete / n_total, 1) # nolint: object_usage_linter
      cli::cli_inform(c(
        "i" = "Using incomplete trips for CPUE estimation",
        " " = "(n={n_incomplete}, {pct_incomplete}% of {n_total} interviews)"
      ))

      # Filter to incomplete trips and rebuild survey design
      # This lets MOR's validate_mor_availability see incomplete-only data
      incomplete_interviews <- design$interviews[
        design$interviews[[trip_status_col]] == "incomplete",
      ]
      design <- rebuild_interview_survey(design, incomplete_interviews) # nolint: object_usage_linter
    } else if (use_trips == "all") {
      # Roving design (or explicit use_trips="all"): use all interviews with MOR.
      # No filtering — MOR computes catch/effort per interview regardless of trip status.
      if (n_total == 0) {
        creel_abort(c(
          "No interviews available for estimation",
          "x" = "use_trips='all' but dataset has 0 interviews",
          "i" = "Check that interviews were added with {.fn add_interviews}"
        ))
      }
      if (roving_auto) {
        cli::cli_inform(c(
          "i" = "Roving design: using all {n_total} interviews for CPUE via MOR [auto]",
          " " = "({n_complete} complete, {n_incomplete} incomplete)",
          " " = "Override with {.code use_trips = 'complete'} for access-point estimation."
        ))
      } else {
        cli::cli_inform(c(
          "i" = "Using all {n_total} interviews for CPUE via MOR",
          " " = "({n_complete} complete, {n_incomplete} incomplete)",
          " " = "Use {.code use_trips = 'complete'} to restrict to complete trips."
        ))
      }
      # No design rebuild — all interviews remain
    }
  }

  # Detect species-level grouping.
  #
  # Resolved HERE, above the MOR branch, rather than at the dispatch site below,
  # because the MOR branch reads `targeted` and the >70% zero-catch warning off
  # `design$catch_col` -- the TOTAL catch column. On a species request that is
  # the wrong column: the split into per-species counts has not happened yet, so
  # a trip that caught one fish of any species tests as non-zero however many of
  # THIS species it holds. Both tests were therefore inert on exactly the
  # requests they exist for (GH #304). They are now skipped on a species request
  # and re-applied per species inside estimate_cpue_species().
  #
  # Resolving early is safe: eval_select runs against column names only, and no
  # branch between here and the old call site adds or renames a column.
  by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter
  species_request <- !is.null(by_info$species_var)

  # If MOR estimator requested, validate and filter to incomplete trips
  if (estimator %in% c("mor", "mortr")) {
    # Determine if we already filtered via use_trips
    # Track which use_trips branch filtered the data
    use_trips_was_incomplete <- has_trip_status && use_trips == "incomplete"
    use_trips_was_complete <- has_trip_status && use_trips == "complete"
    use_trips_was_all <- has_trip_status && use_trips == "all"

    # Non-standard case: use_trips='complete' + estimator='mor'
    # Warn but allow (valid but unusual choice)
    if (use_trips_was_complete) {
      creel_inform(c(
        "Non-standard combination: use_trips='complete' with estimator='mor'",
        "i" = "MOR typically used with incomplete trips",
        "i" = paste(
          "You are using MOR on {nrow(design$interviews)} complete trips -",
          "consider {.code estimator = 'ratio-of-means'} for standard complete trip estimation"
        )
      ),
      class = c("creel_message_nonstandard_estimator", "creel_message")
      )
    } else if (!use_trips_was_all) {
      # Standard MOR usage (incomplete or no-status) - validate incomplete trips available
      validate_mor_availability(design) # nolint: object_usage_linter
    }

    # Calculate trip counts and build the interview set for MOR
    if (use_trips_was_incomplete) {
      # Already filtered to incomplete trips in use_trips block - all rows are incomplete
      n_incomplete <- nrow(design$interviews)
      n_total <- n_incomplete # For MOR warning context
      incomplete_interviews <- design$interviews
    } else if (use_trips_was_complete) {
      # Non-standard: design already filtered to complete trips
      n_complete_for_mor <- nrow(design$interviews)
      n_total <- n_complete_for_mor
      n_incomplete <- 0
      incomplete_interviews <- design$interviews
    } else if (use_trips_was_all) {
      # Roving/all-trip MOR: use every interview; no additional filtering needed
      n_total <- nrow(design$interviews)
      n_incomplete <- sum(design$interviews[[design$trip_status_col]] == "incomplete", na.rm = TRUE)
      incomplete_interviews <- design$interviews
    } else {
      # Old behavior: no use_trips filtering, filter to incomplete now
      n_total <- nrow(design$interviews)
      n_incomplete <- sum(design$interviews[[design$trip_status_col]] == "incomplete", na.rm = TRUE)
      incomplete_interviews <- design$interviews[
        design$interviews[[design$trip_status_col]] == "incomplete",
      ]
    }

    # Issue MOR assumptions warning, except:
    #   - use_trips='complete' + MOR already warned above
    #   - use_trips='all' (roving): all-trip MOR is the intended estimator, not diagnostic
    if (!use_trips_was_complete && !use_trips_was_all) {
      mor_estimation_warning(n_incomplete, n_total) # nolint: object_usage_linter
    }

    # targeted = FALSE: exclude zero-catch trips (non-targeted species)
    #
    # Both this exclusion and the mis-specification warning below test
    # `design$catch_col`, the total catch. That is the right column for an
    # ungrouped or calendar-grouped request and the wrong one for a species
    # request, which is served per species further down (GH #304).
    if (!targeted && !species_request) {
      catch_col_local <- design$catch_col
      n_before_target <- nrow(incomplete_interviews)
      zero_catch_rows <- incomplete_interviews[[catch_col_local]] == 0 |
        is.na(incomplete_interviews[[catch_col_local]])
      n_zero <- sum(zero_catch_rows, na.rm = TRUE)
      incomplete_interviews <- incomplete_interviews[!zero_catch_rows, ]
      if (n_zero > 0) {
        pct_excluded <- round(100 * n_zero / n_before_target) # nolint: object_usage_linter
        creel_warn(c(
          "{n_zero} zero-catch trip{?s} excluded ({pct_excluded}% of trips).",
          "i" = "Set {.code targeted = TRUE} to include zero-catch trips."
        ),
        class = c("creel_warning_zero_catch_excluded", "creel_warning")
        )
      }
      if (nrow(incomplete_interviews) == 0) {
        creel_abort(c(
          "No trips remain after zero-catch exclusion.",
          "x" = "All trips had zero catch with {.code targeted = FALSE}.",
          "i" = "Set {.code targeted = TRUE} or check catch data."
        ))
      }
    } else if (targeted && !species_request) {
      # Warn when targeted = TRUE but most trips are zero-catch
      # (possible mis-specification for a non-targeted species)
      catch_col_local <- design$catch_col
      col_present <- !is.null(catch_col_local) && catch_col_local %in% names(incomplete_interviews)
      if (col_present) {
        n_total_trips <- nrow(incomplete_interviews)
        n_zero_catch <- sum(
          incomplete_interviews[[catch_col_local]] == 0 |
            is.na(incomplete_interviews[[catch_col_local]]),
          na.rm = TRUE
        )
        high_zero_rate <- n_total_trips > 0 && (n_zero_catch / n_total_trips) > 0.70
        if (high_zero_rate) {
          creel_inform(c(
            paste0(
              round(100 * n_zero_catch / n_total_trips),
              "% of trips have zero catch."
            ),
            "i" = paste0(
              "For non-targeted species, consider ",
              "{.code targeted = FALSE} to exclude zero-catch trips ",
              "before MOR estimation."
            )
          ),
          class = c("creel_message_high_zero_catch", "creel_message")
          )
        }
      }
    }

    # Apply truncation if specified. Shared with truncate_interviews_for_mor(),
    # which the totals use, so each warning and the refusal live in one place.
    truncation <- apply_mor_truncation( # nolint: object_usage_linter
      incomplete_interviews, design$trip_duration_col, truncate_at
    )
    incomplete_interviews <- truncation$interviews
    n_truncated <- truncation$n_truncated

    # Create new interview survey design with incomplete trips only
    design_incomplete <- design
    design_incomplete$interviews <- incomplete_interviews

    # Trip counts for the MOR constructor, taken from the final interview set
    # rather than the pre-filter one. Truncation and the zero-catch exclusion
    # both run above this point, so the counts computed before them describe
    # trips that are no longer in the estimate (GH #276). The locals keep their
    # pre-filter values because mor_estimation_warning() is about the sample the
    # caller supplied, not the one that survived filtering.
    design_incomplete$mor_n_incomplete <- sum(
      tolower(incomplete_interviews[[design$trip_status_col]]) == "incomplete",
      na.rm = TRUE
    )
    design_incomplete$mor_n_total <- nrow(incomplete_interviews)

    # Store truncation metadata for messaging (Phase 16-02)
    design_incomplete$mor_truncate_at <- truncate_at
    design_incomplete$mor_n_truncated <- n_truncated

    # The trip set the banner will name. This path does its own filtering rather
    # than calling truncate_interviews_for_mor(), so it stamps the same field
    # itself. Reaching here without a trip status column is impossible: the
    # "all" and "complete" branches both require one, and every other route ran
    # validate_mor_availability(), which aborts without it.
    design_incomplete$mor_use_trips <- if (use_trips_was_all) {
      "all"
    } else if (use_trips_was_complete) {
      "complete"
    } else {
      "incomplete"
    }

    # Rebuild survey design for incomplete trips
    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    design_incomplete$interview_survey <- build_interview_survey(
      # nolint: object_usage_linter
      incomplete_interviews,
      strata = strata_formula,
      psu = interview_psu_col(design, incomplete_interviews), frame = interview_day_frame(design) # nolint: object_usage_linter
    )
    # Carried, so a later build from design_incomplete's filtered rows keeps these days (GH #663).
    design_incomplete$interview_day_frame <- interview_day_frame(design) # nolint: object_usage_linter

    # Use the incomplete-trip design for estimation
    design <- design_incomplete
  }

  # Restore the mortr string for downstream method labelling and reporting.
  # Hoisted above the section guard because the sectioned path needs it too:
  # handed the normalised "mor" it could not tell mandatory truncation from the
  # default threshold, and reported every sectioned MOR rate as untruncated
  # (GH #275).
  dispatch_estimator <- if (mortr_active) "mortr" else estimator

  # Section dispatch guard — fires AFTER trip filtering, BEFORE standard dispatch
  if (!is.null(design[["sections"]])) {
    return(estimate_catch_rate_sections(
      # nolint: object_usage_linter
      design,
      by_quo,
      variance,
      conf_level,
      missing_sections,
      dispatch_estimator,
      force_origin,
      targeted
    ))
  }

  # `by_info` was resolved above the MOR branch; see the note there.

  # The species dispatch sits above the regression route, so a species request
  # used to win and return ratio-of-means numbers under a regression estimator
  # (GH #290). estimate_cpue_species() now carries the regression form itself,
  # so dispatch order no longer decides the estimator. Only the catch rate
  # reaches this -- the harvest and release rates refuse "regression" at
  # validation.

  # Route to species-level or standard estimation
  if (!is.null(by_info$species_var)) {
    # Species-level CPUE: requires design$catch
    if (is.null(design[["catch"]])) {
      creel_abort(c(
        "Species-level CPUE requires catch data.",
        "x" = "{.field species} found in {.arg by} but {.fn add_catch} has not been called.",
        "i" = "Call {.fn add_catch} before using species grouping in {.fn estimate_catch_rate}."
      ))
    }

    estimates_df <- estimate_cpue_species(
      # nolint: object_usage_linter
      design,
      species_col = by_info$species_var,
      interview_by_vars = by_info$interview_vars,
      variance_method = variance,
      conf_level = conf_level,
      estimator = estimator,
      force_origin = force_origin,
      targeted = targeted
    )

    method_label <- if (estimator == "regression") {
      "regression-cpue-species"
    } else if (estimator == "mor") {
      if (mortr_active) "mean-of-ratios-truncated-cpue-species" else "mean-of-ratios-cpue-species"
    } else {
      "ratio-of-means-cpue-species"
    }

    if (estimator == "mor") {
      return(new_creel_estimates_mor(
        # nolint: object_usage_linter
        estimates = tibble::as_tibble(structure(estimates_df, ci_df = NULL)), # the slot holds it
        ci_df = attr(estimates_df, "ci_df"),
        method = method_label,
        variance_method = variance,
        design = design,
        conf_level = conf_level,
        by_vars = by_info$all_vars,
        unit = rate_unit(design), # nolint: object_usage_linter
        estimator = dispatch_estimator,
        n_incomplete = design$mor_n_incomplete,
        n_total = design$mor_n_total,
        mor_truncate_at = design$mor_truncate_at,
        mor_n_truncated = design$mor_n_truncated,
        use_trips = design$mor_use_trips
      ))
    }

    # Every estimator, regression included, now runs the requested variance on
    # the day-clustered survey (GH #665).
    species_variance_method <- variance

    return(new_creel_estimates(
      # nolint: object_usage_linter
      estimates = tibble::as_tibble(structure(estimates_df, ci_df = NULL)), # the slot holds it
      ci_df = attr(estimates_df, "ci_df"),
      method = method_label,
      variance_method = species_variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = by_info$all_vars,
      estimator = dispatch_estimator,
      unit = rate_unit(design) # nolint: object_usage_linter
    ))
  }

  # Regression (CPUE3) path — route before standard dispatch
  if (estimator == "regression") {
    if (rlang::quo_is_null(by_quo)) {
      return(estimate_cpue_regression_total(
        # nolint: object_usage_linter
        design,
        conf_level,
        force_origin,
        variance
      ))
    } else {
      by_cols <- tidyselect::eval_select(
        by_quo,
        data = design$interviews,
        allow_rename = FALSE,
        allow_empty = FALSE,
        error_call = rlang::caller_env()
      )
      by_vars <- screen_by_vars(
        names(by_cols), by_quo, design$interviews, design,
        error_call = rlang::caller_env()
      )
      return(estimate_cpue_reg_grouped(
        # nolint: object_usage_linter
        design,
        by_vars,
        conf_level,
        force_origin,
        variance
      ))
    }
  }

  # Standard (non-species) routing
  if (rlang::quo_is_null(by_quo)) {
    validate_ratio_sample_size(design, NULL, type = "cpue") # nolint: object_usage_linter
    return(estimate_cpue_total(design, variance, conf_level, dispatch_estimator, pool_by_effort = rate_pooling_on())) # nolint: object_usage_linter
  } else {
    by_cols <- tidyselect::eval_select(
      by_quo,
      data = design$interviews,
      allow_rename = FALSE,
      allow_empty = FALSE,
      error_call = rlang::caller_env()
    )
    by_vars <- screen_by_vars(
      names(by_cols), by_quo, design$interviews, design,
      error_call = rlang::caller_env()
    )
    validate_ratio_sample_size(design, by_vars, type = "cpue") # nolint: object_usage_linter
    estimate_cpue_grouped(
      # nolint: object_usage_linter
      design,
      by_vars,
      variance,
      conf_level,
      dispatch_estimator,
      pool_by_effort = rate_pooling_on()
    )
  }
}

#' Estimate harvest (HPUE: Harvest Per Unit Effort) from a creel survey design
#'
#' Computes HPUE estimates with standard errors and confidence intervals
#' from a creel survey design with attached interview data. Uses ratio-of-means
#' estimation via survey::svyratio() to properly account for ratio variance.
#' HPUE measures the rate of kept fish (harvest) per unit effort, distinguished
#' from total catch rate (CPUE which includes both kept and released fish).
#' Roving designs, and `estimator = "mor"`, use the mean of ratios instead; with
#' an `n_anglers` column each party is weighted by its size, as in
#' [estimate_catch_rate()] (GH #513).
#'
#' @param design A creel_design object with interviews attached via
#'   \code{\link{add_interviews}}. The design must have an interview survey object
#'   constructed with harvest, catch, and effort columns.
#' @param by Optional tidy selector for grouping variables. Accepts bare column
#'   names (e.g., \code{by = day_type}), multiple columns (e.g.,
#'   \code{by = c(day_type, location)}), or tidyselect helpers (e.g.,
#'   \code{by = starts_with("day")}). When NULL (default), computes a single
#'   HPUE estimate across all interviews.
#'
#'   Two kinds of column are not groupings and are refused: the interview id,
#'   as registered by [add_catch()], [add_lengths()] or [add_ages()], which
#'   holds one value per interview and so leaves no within-group variance to
#'   estimate; and columns the package derived rather than the user supplying,
#'   such as `.angler_effort`. A wildcard selector drops the derived columns
#'   silently; asking for one specifically is an error. A column of your own is
#'   never treated as derived, whatever it is called.
#' @param variance Character string specifying variance estimation method.
#'   Options: \code{"taylor"} (default, Taylor linearization),
#'   \code{"bootstrap"} (bootstrap resampling with 500 replicates), or
#'   \code{"jackknife"} (jackknife resampling, automatic JKn/JK1 selection).
#' @param conf_level Numeric confidence level for confidence intervals (default:
#'   0.95 for 95% confidence intervals). Must be between 0 and 1.
#' @param verbose Logical. If TRUE, prints an informational message identifying
#'   which estimator path was used. Default FALSE.
#' @param use_trips Character string specifying which interviews to include.
#'   For standard (non-bus-route) designs: \code{"complete"} (default) restricts
#'   to completed trips only; \code{"all"} uses all interviews including
#'   incomplete trips. \code{"complete"} is the statistically preferred default
#'   because incomplete-trip HPUE underestimates harvest when anglers keep
#'   additional fish after the interview (Hansen & Van Kirk 2010). Fish already
#'   in the livewell are directly observable, so \code{"all"} remains available
#'   for analyses that prefer the larger interview set. For bus-route designs:
#'   \code{"complete"} (default), \code{"incomplete"}, or \code{"diagnostic"};
#'   \code{"all"} is not an estimator there, because pooling the two kinds of
#'   trip applies the complete-trip ratio of Horvitz-Thompson totals to
#'   numerators that are catch so far. Matching is exact on both paths, and
#'   unrecognised values are an error. When \code{trip_status} was not provided
#'   to \code{\link{add_interviews}}, this argument has no effect for standard
#'   designs.
#' @param estimator Character string selecting the rate estimator:
#'   \code{"ratio-of-means"} (a ratio of totals), \code{"mor"} (the mean of
#'   per-interview ratios), or \code{"mortr"} (\code{"mor"} with truncation made
#'   mandatory). Default \code{NULL} means "not specified". When \code{use_trips}
#'   and \code{estimator} are \emph{both} unspecified and the design was built
#'   with \code{add_interviews(interview_type = "roving")}, the pair resolves to
#'   all-trip truncated MOR; otherwise it resolves to complete-trip
#'   ratio-of-means. Specifying either one suppresses the automatic routing.
#'
#'   Hoenig et al. (1997) recommend the truncated mean of ratios for a roving
#'   survey because the clerk intercepts trips mid-stream. That argument is
#'   about the interview rather than about which fish are counted, so it applies
#'   to this rate exactly as it applies to the catch rate. Bus-route and ice
#'   designs return before this resolution and are unaffected.
#' @param truncate_at Numeric minimum trip duration in hours for the
#'   mean-of-ratios estimator (default \code{0.5}, i.e. 30 minutes). Trips
#'   shorter than this are discarded before the mean of ratios is taken.
#'   Hoenig et al. (1997) recommend the 30-minute threshold because the
#'   untruncated mean-of-ratios estimator has infinite asymptotic variance:
#'   \code{1/L} has infinite expectation as trip length approaches zero. The
#'   threshold applies to elapsed trip duration, not to angler-hours. Set to
#'   \code{NULL} to disable; the bus-route path warns when it is disabled there,
#'   the standard mean-of-ratios path treats it as a documented opt-out and is
#'   silent, matching \code{\link{estimate_catch_rate}}. Ignored under
#'   \code{"ratio-of-means"}. An interview whose duration is missing cannot be
#'   shown to meet the threshold, so it is excluded and reported separately from
#'   the trips excluded as too short.
#' @param targeted Logical. When \code{TRUE} (default), all trips are used.
#'   When \code{FALSE}, the interviews that recorded none of the species being
#'   estimated are excluded before MOR/MORtr estimation, so the result is the
#'   rate among trips that harvested it rather than the fishery-wide rate. A
#'   \code{cli_warn()} names the species and the percentage excluded, and a
#'   separate warning fires when more than 70\% of trips recorded none of a
#'   species under \code{targeted = TRUE} (possible mis-specification).
#'
#'   Requires \code{by = species}: without one there is no per-species count to
#'   test, and the only available test would be "recorded nothing at all",
#'   which is a different estimand. \code{targeted = FALSE} without
#'   \code{by = species} is an error rather than a silent no-op (GH #307).
#'
#'   Ignored for the \code{ratio-of-means} estimator, as for
#'   \code{\link{estimate_catch_rate}()}. Note that the
#'   \code{estimate_total_*()} functions deliberately do not accept it — see
#'   their documentation for why a targeted rate has no matching total.
#' @param missing_sections Character string controlling behavior when a
#'   registered section has no interview observations. \code{"warn"} (default)
#'   emits a \code{cli_warn()} and inserts an NA row with
#'   \code{data_available = FALSE}. \code{"error"} aborts with
#'   \code{cli_abort()}. Ignored for non-sectioned designs.
#'
#' @note Bus-route designs use a different estimator for each trip type, because
#'   each is the estimator that trip type supports. \code{use_trips = "complete"}
#'   returns the ratio of the two Horvitz-Thompson totals (Jones & Pollock 2012,
#'   Eq. 19.4 and 19.5). \code{use_trips = "incomplete"} returns a truncated,
#'   design-weighted mean of the individual angler rates (Hoenig et al. 1997),
#'   whose expectation is the ratio of total harvest to total effort; the ratio
#'   of means is biased for anglers intercepted mid-trip, weighting individual
#'   rates by the square of completed trip length. Both report fish per
#'   angler-hour, so \code{use_trips = "diagnostic"} compares like with like.
#'
#' @note When called on a sectioned design, no \code{.lake_total} row is
#'   produced. Harvest rates (fish per angler-hour) are not additive across
#'   sections. Lake-wide harvest rate requires a separate unsectioned call.
#'
#' @note This function defaults to using \strong{completed-trip} interviews only
#'   for HPUE estimation (\code{use_trips = "complete"}). Incomplete-trip HPUE
#'   underestimates harvest when anglers continue fishing and keep additional
#'   fish after being interviewed (Hansen & Van Kirk 2010), so restricting to
#'   completed trips is the statistically preferred default. Fish already in the
#'   livewell at interview time are directly observable, so \code{use_trips =
#'   "all"} remains available to include incomplete-trip interviews.
#'
#' @inheritSection estimate_catch_rate Rates across strata
#' @inheritSection estimate_catch_rate Rates within a day
#'
#' @return A creel_estimates S3 object (list) with components: estimates
#'   (tibble with estimate, se, ci_lower, ci_upper, n columns, plus grouping
#'   columns if \code{by} is specified), method (character:
#'   \code{"ratio-of-means-hpue"}, \code{"mean-of-ratios-hpue"} or
#'   \code{"mean-of-ratios-truncated-hpue"}, with a \code{"-species"} or
#'   \code{"-sections"} suffix on those paths), variance_method (character:
#'   reflects the variance parameter value used), design (reference to source
#'   creel_design), conf_level (numeric), and by_vars (character vector of
#'   grouping variable names or NULL).
#'   The \code{estimator} component records the estimator as you asked for it,
#'   \code{"mortr"} included, which \code{method} cannot: it reports mandatory
#'   truncation and the default threshold with the same string.
#'   For bus-route designs, a "site_contributions" attribute is also present.
#'
#' @details
#' HPUE is estimated as the ratio of total harvest (kept fish) to total effort
#' (ratio-of-means estimator). This is the appropriate estimator for average
#' harvest rates when trip lengths (effort) vary. The function uses
#' survey::svyratio() internally, which correctly accounts for the correlation
#' between harvest and effort in variance estimation.
#'
#' HPUE will always be less than or equal to CPUE for the same data, since
#' harvest (kept fish) is a subset of total catch.
#'
#' The function performs sample size validation before estimation: errors if
#' n < 10 (ungrouped or any group), warns if 10 <= n < 30. This follows best
#' practices for ratio estimation stability.
#'
#' When grouped estimation is used (\code{by} is not NULL), survey::svyby()
#' with svyratio correctly accounts for domain estimation variance.
#'
#' \strong{Variance estimation methods:}
#' \itemize{
#'   \item \code{"taylor"} (default): Taylor linearization, computationally
#'     efficient and appropriate for smooth statistics like ratios.
#'   \item \code{"bootstrap"}: Bootstrap resampling with 500 replicates.
#'     Appropriate for verifying Taylor assumptions.
#'   \item \code{"jackknife"}: Jackknife resampling (automatic JKn or JK1
#'     selection based on design). Alternative resampling method.
#' }
#'
#' @seealso \code{\link{estimate_catch_rate}} for total catch rate estimation
#'
#' @examples
#' # Basic ungrouped HPUE
#' calendar <- data.frame(
#'   date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
#'   day_type = c("weekday", "weekday", "weekend", "weekend")
#' )
#' design <- creel_design(calendar, date = date, strata = day_type)
#' # Counts: a rate across day types is weighted by each day type's effort
#' counts <- data.frame(
#'   date = calendar$date, day_type = calendar$day_type,
#'   effort_hours = c(20, 25, 60, 70)
#' )
#' design <- add_counts(design, counts)
#'
#' set.seed(123)
#' interviews <- data.frame(
#'   date = as.Date(rep(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04"), each = 10)),
#'   catch_total = rpois(40, lambda = 3),
#'   hours_fished = runif(40, min = 1, max = 6),
#'   # Both trip types on every day, so each day type has a rate from either
#'   trip_status = rep(c("complete", "incomplete"), times = 20),
#'   trip_duration = runif(40, min = 1, max = 6)
#' )
#' # Harvest is subset of catch (kept fish)
#' interviews$catch_kept <- pmax(0, interviews$catch_total - rbinom(40, size = 2, prob = 0.3))
#'
#' design_with_interviews <- add_interviews(design, interviews,
#'   catch = catch_total,
#'   harvest = catch_kept,
#'   effort = hours_fished,
#'   trip_status = trip_status,
#'   trip_duration = trip_duration
#' )
#' result <- estimate_harvest_rate(design_with_interviews)
#' print(result)
#'
#' # Grouped by day_type
#' result_grouped <- estimate_harvest_rate(design_with_interviews, by = day_type)
#' print(result_grouped)
#'
#' # Custom confidence level
#' result_90 <- estimate_harvest_rate(design_with_interviews, conf_level = 0.90)
#'
#' # Bootstrap variance estimation
#' result_boot <- estimate_harvest_rate(design_with_interviews, variance = "bootstrap")
#'
#' # Verbose dispatch message (shows which estimator was used for bus-route designs)
#' result_verbose <- estimate_harvest_rate(design_with_interviews, verbose = TRUE)
#' @family "Estimation"
#' @export
estimate_harvest_rate <- function(
  design,
  by = NULL,
  variance = "taylor",
  conf_level = 0.95,
  verbose = FALSE,
  use_trips = NULL,
  estimator = NULL,
  truncate_at = 0.5,
  missing_sections = "warn",
  # Appended rather than slotted in beside the other estimator knobs: inserting
  # it before `missing_sections` would shift that argument's position and
  # rebind it in any existing positional call.
  targeted = TRUE
) {
  # Capture by parameter BEFORE validation
  by_quo <- rlang::enquo(by)

  # Validate variance parameter
  validate_targeted(targeted) # nolint: object_usage_linter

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

  # Validate design$interview_survey exists (skip for bus-route/ice: they use
  # interviews, not counts)
  if (
    !design$design_type %in% c("bus_route", "ice") && is.null(design$interview_survey)
  ) {
    creel_abort(c(
      "No interview survey design available.",
      "x" = "Call {.fn add_interviews} before estimating harvest.",
      "i" = paste(
        "Example: {.code design <- add_interviews(design, interviews,",
        "catch = catch_total, harvest = catch_kept, effort = hours_fished)}"
      )
    ))
  }

  # Bus-route / ice dispatch (before standard tier-2 validation). Ice is a
  # degenerate bus route and estimate_effort() and the three totals all treat it
  # as one; the rate estimators were the outlier, so an ice design reported a
  # rate that did not reconcile with its own totals (finding 14).
  if (!is.null(design$design_type) && design$design_type %in% c("bus_route", "ice")) {
    # Resolved against interviews *plus* the species column: eval_select() on the
    # interviews alone aborts on `by = species`, which is a real grouping this
    # estimator supports, and finding 14 widened this dispatch to ice without
    # noticing (finding 18).
    by_info_br <- resolve_species_by(by_quo, design) # nolint: object_usage_linter
    by_vars_br <- by_info_br$interview_vars
    use_trips_br <- if (is.null(use_trips)) "complete" else use_trips
    validate_use_trips_br(use_trips_br) # nolint: object_usage_linter

    if (!is.null(by_info_br$species_var)) {
      if (is.null(design[["catch"]])) {
        creel_abort(c(
          "Species-level HPUE requires catch data.",
          "x" = "{.field species} found in {.arg by} but {.fn add_catch} has not been called.",
          "i" = "Call {.fn add_catch} before using species grouping in {.fn estimate_harvest_rate}."
        ))
      }

      return(estimate_rate_species_br( # nolint: object_usage_linter
        design,
        species_col = by_info_br$species_var,
        interview_by_vars = by_vars_br,
        variance_method = variance,
        conf_level = conf_level,
        use_trips = use_trips_br,
        truncate_at = truncate_at,
        metric = "hpue"
      ))
    }

    # The two trip paths are different estimators, so the dispatch message has to
    # name the one actually used. Announcing the complete-trip ratio of HT totals
    # on the incomplete path described an estimator that never ran.
    if (verbose) {
      cli::cli_inform(c(
        "i" = if (identical(use_trips_br, "incomplete")) {
          "Using bus-route HPUE: truncated mean of ratios (Hoenig et al. 1997)"
        } else {
          "Using bus-route HPUE: ratio of HT totals (Jones & Pollock 2012, Eq. 19.5 / Eq. 19.4)"
        }
      ))
    }

    return(estimate_harvest_br(
      # nolint: object_usage_linter
      design,
      by_vars_br,
      variance,
      conf_level,
      verbose = FALSE,
      use_trips = use_trips_br,
      truncate_at = truncate_at
    ))
  }

  # Validate design$harvest_col exists
  if (is.null(design$harvest_col)) {
    creel_abort(c(
      "No harvest column available.",
      "x" = "Design must have harvest_col set.",
      "i" = "Call {.fn add_interviews} with the harvest parameter.",
      "i" = paste(
        "Example: {.code design <- add_interviews(design, interviews,",
        "catch = catch_total, harvest = catch_kept, effort = hours_fished)}"
      )
    ))
  }

  # Validate design$effort_col exists
  if (is.null(design$effort_col)) {
    creel_abort(c(
      "No effort column available.",
      "x" = "Design must have effort_col set.",
      "i" = "Call {.fn add_interviews} with effort parameter."
    ))
  }

  # Handle use_trips for the standard and sectioned paths (bus-route/ice
  # returned above and filter for themselves). The section dispatch reads the
  # design this block leaves behind, so the filtering reaches it too (GH #263).
  use_trips_is_default <- is.null(use_trips)
  estimator_is_default <- is.null(estimator)
  if (is.null(use_trips)) {
    use_trips <- "complete"
  }
  if (is.null(estimator)) {
    estimator <- "ratio-of-means"
  }

  valid_estimators_std <- c("ratio-of-means", "mor", "mortr")
  if (!estimator %in% valid_estimators_std) {
    creel_abort(c(
      "Invalid estimator value: {.val {estimator}}",
      "x" = "Must be one of: {.val {valid_estimators_std}}",
      "i" = paste(
        "{.val ratio-of-means} is a ratio of totals;",
        "{.val mor} averages per-interview ratios;",
        "{.val mortr} is {.val mor} with truncation made mandatory."
      )
    ))
  }

  # mortr is mor with mandatory truncation, normalised as estimate_catch_rate()
  # normalises it so the three rate functions cannot drift apart. The flag is
  # what estimate_catch_rate() keeps too: every downstream branch tests for
  # "mor", so the string has to be normalised, but a result whose method cannot
  # say truncation was mandatory is two estimators returning objects that look
  # identical -- the reporting half of the defect GH #271 closes.
  mortr_active <- identical(estimator, "mortr")
  if (mortr_active) {
    if (is.null(truncate_at)) {
      truncate_at <- 0.5
    }
    estimator <- "mor"
  }

  # Auto-route roving designs to all-trip MOR when the caller expressed no
  # preference, matching estimate_catch_rate(). Hoenig et al. (1997) recommend
  # the truncated mean of ratios for a roving survey because the clerk
  # intercepts trips mid-stream, and that argument is about the interview, not
  # about which fish are counted -- harvest and release are collected by the
  # same interception and are length-biased the same way (GH #271).
  #
  # No design_type gate is needed: bus-route and ice designs returned above and
  # never reach this block. That ordering is why this function does not have
  # the defect filed as GH #270, where the same auto-route runs before the
  # bus-route branch and clears the flag that branch reads to undo it.
  roving_auto <- identical(design$interview_type, "roving") &&
    use_trips_is_default &&
    estimator_is_default
  if (roving_auto) {
    use_trips <- "all"
    estimator <- "mor"
  }

  valid_use_trips_std <- c("all", "complete")
  if (!use_trips %in% valid_use_trips_std) {
    creel_abort(c(
      "Invalid use_trips value: {.val {use_trips}}",
      "x" = "Must be one of: {.val {valid_use_trips_std}}",
      "i" = "Use {.val complete} (default) for completed trips only or {.val all} for all interviews."
    ))
  }

  has_trip_status <- !is.null(design$trip_status_col)

  if (!has_trip_status && use_trips == "complete") {
    creel_inform(c(
      "{.arg use_trips} = 'complete' has no effect: no trip_status column available.",
      "i" = "Provide {.arg trip_status} in {.fn add_interviews} to enable trip filtering."
    ),
    class = c("creel_message_argument_ignored", "creel_message")
    )
  }

  if (has_trip_status) {
    trip_status_col <- design$trip_status_col
    n_complete <- sum(design$interviews[[trip_status_col]] == "complete", na.rm = TRUE)
    n_incomplete <- sum(design$interviews[[trip_status_col]] == "incomplete", na.rm = TRUE)
    n_total <- n_complete + n_incomplete

    if (use_trips == "all") {
      cli::cli_inform(c(
        "i" = "Using all interviews for HPUE estimation",
        " " = "(n={n_total}: {n_complete} complete, {n_incomplete} incomplete)",
        " " = "Use {.code use_trips = 'complete'} (default) to restrict to completed trips."
      ))
    } else {
      if (n_complete == 0L) {
        creel_abort(c(
          "No complete trips available for HPUE estimation",
          "x" = "{.arg use_trips} = 'complete' but dataset has 0 complete trips",
          "i" = "Use {.code use_trips = 'all'} to include all interviews"
        ), class = "creel_error_no_complete_trips")
      }
      default_tag <- if (use_trips_is_default) " [default]" else "" # nolint: object_usage_linter
      pct_complete <- round(100 * n_complete / n_total, 1) # nolint: object_usage_linter
      cli::cli_inform(c(
        "i" = "Filtering to complete trips for HPUE estimation",
        " " = "(n={n_complete}, {pct_complete}% of {n_total} interviews){default_tag}"
      ))
      complete_interviews <- design$interviews[design$interviews[[trip_status_col]] == "complete", ]
      design <- rebuild_interview_survey(design, complete_interviews) # nolint: object_usage_linter
    }
  }

  # Truncation is part of the MOR estimator, not a tuning knob: untruncated MOR
  # has infinite variance (Hoenig et al. 1997). Applied once here, after the trip
  # filter and before any dispatch, so the ungrouped, grouped, species and
  # sectioned paths are all built from the same interviews (GH #271).
  design <- truncate_interviews_for_mor(design, estimator, truncate_at, use_trips) # nolint: object_usage_linter

  # Resolved above the section guard, not below it, because the refusal that
  # follows must reach a sectioned design too: the guard returns early, so a
  # check placed after it would never run on the very designs the sectioned
  # paths serve. Hoisting mirrors what estimate_catch_rate() does for the same
  # reason (GH #304, GH #307).
  by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter

  # `targeted` restricts the domain to the interviews that recorded some of the
  # species being estimated, so it needs a species to be about. Without
  # `by = species` there is no such column and the only available test would be
  # "recorded nothing at all", which is a different estimand and one this
  # package has never estimated for harvest. Refused rather than silently
  # ignored: an argument that quietly does nothing is what GH #304 was (GH #307).
  if (!isTRUE(targeted) && is.null(by_info$species_var)) {
    creel_abort(c(
      "{.code targeted = FALSE} needs {.code by = species}.",
      "x" = "Without a species there is no per-species count to test.",
      "i" = "Use {.code estimate_harvest_rate(by = species, targeted = FALSE)}."
    ), class = "creel_error_targeted_needs_species")
  }

  # Section dispatch guard — fires AFTER trip filtering, BEFORE standard dispatch.
  # It sat above the use_trips block until GH #263, which left use_trips inert on
  # a sectioned design: "all" and "complete" returned the same number, the
  # invalid-value check never ran, and no filtering message was emitted. HPUE from
  # incomplete trips is length-biased, so a sectioned design silently opted out of
  # the documented default. estimate_catch_rate() has always dispatched from here.
  if (!is.null(design[["sections"]])) {
    return(estimate_harvest_rate_sections(
      # nolint: object_usage_linter
      design,
      by_quo,
      variance,
      conf_level,
      missing_sections,
      estimator = if (mortr_active) "mortr" else estimator,
      targeted = targeted
    ))
  }

  # Restore the mortr string for downstream method labelling, exactly as
  # estimate_catch_rate() does. The sectioned path above is handed it too now
  # that the sectioned labels have truncated variants (GH #275); before that it
  # got the normalised "mor", because "mortr" fell through to the
  # ratio-of-means label, which was worse than reporting it untruncated.
  dispatch_estimator <- if (mortr_active) "mortr" else estimator

  # `by_info` was resolved above the section guard; see the note there.

  # Species-level dispatch
  if (!is.null(by_info$species_var)) {
    if (is.null(design[["catch"]])) {
      creel_abort(c(
        "Species-level HPUE requires catch data.",
        "x" = "{.field species} found in {.arg by} but {.fn add_catch} has not been called.",
        "i" = "Call {.fn add_catch} before using species grouping in {.fn estimate_harvest_rate}."
      ))
    }
    estimates_df <- estimate_hpue_species(
      # nolint: object_usage_linter
      design,
      species_col = by_info$species_var,
      interview_by_vars = by_info$interview_vars,
      variance_method = variance,
      conf_level = conf_level,
      estimator = dispatch_estimator,
      targeted = targeted
    )
    return(new_creel_estimates(
      # nolint: object_usage_linter
      estimates = tibble::as_tibble(structure(estimates_df, ci_df = NULL)), # the slot holds it
      ci_df = attr(estimates_df, "ci_df"),
      method = if (mortr_active) {
        "mean-of-ratios-truncated-hpue-species"
      } else if (identical(estimator, "mor")) {
        "mean-of-ratios-hpue-species"
      } else {
        "ratio-of-means-hpue-species"
      },
      variance_method = variance,
      design = design,
      conf_level = conf_level,
      by_vars = by_info$all_vars,
      estimator = dispatch_estimator,
      unit = rate_unit(design) # nolint: object_usage_linter
    ))
  }

  # Route to grouped or ungrouped estimation
  if (rlang::quo_is_null(by_quo)) {
    # Ungrouped estimation
    # Validate sample size
    validate_ratio_sample_size(design, NULL, type = "harvest") # nolint: object_usage_linter
    return(estimate_harvest_total(design, variance, conf_level, dispatch_estimator, pool_by_effort = rate_pooling_on())) # nolint: object_usage_linter
  } else {
    # Grouped estimation
    # Resolve by parameter to column names
    by_cols <- tidyselect::eval_select(
      by_quo,
      data = design$interviews,
      allow_rename = FALSE,
      allow_empty = FALSE,
      error_call = rlang::caller_env()
    )
    by_vars <- screen_by_vars(
      names(by_cols), by_quo, design$interviews, design,
      error_call = rlang::caller_env()
    )

    # Validate sample size per group
    validate_ratio_sample_size(design, by_vars, type = "harvest") # nolint: object_usage_linter
    return(estimate_harvest_grouped(design, by_vars, variance, conf_level, dispatch_estimator, pool_by_effort = rate_pooling_on())) # nolint: object_usage_linter
  }
}

#' Estimate release rate (RPUE: Released fish Per Unit Effort) from a creel survey design
#'
#' Computes release rate estimates with standard errors and confidence intervals
#' from a creel survey design with attached interview and catch data. Uses
#' ratio-of-means estimation via survey::svyratio(). RPUE measures the rate of
#' released fish per unit effort, analogous to HPUE for harvested fish.
#' Roving designs, and `estimator = "mor"`, use the mean of ratios instead; with
#' an `n_anglers` column each party is weighted by its size, as in
#' [estimate_catch_rate()] (GH #513).
#'
#' @param design A creel_design object with interviews (via \code{\link{add_interviews}})
#'   and catch data (via \code{\link{add_catch}}) attached. The catch data must
#'   include records with \code{catch_type = "released"}.
#' @param by Optional tidy selector for grouping variables. Accepts bare column
#'   names (e.g., \code{by = day_type}, \code{by = species}), multiple columns,
#'   or tidyselect helpers. When species grouping is used, per-species release
#'   rates are estimated.
#'
#'   Two kinds of column are not groupings and are refused: the interview id,
#'   as registered by [add_catch()], [add_lengths()] or [add_ages()], which
#'   holds one value per interview and so leaves no within-group variance to
#'   estimate; and columns the package derived rather than the user supplying,
#'   such as `.angler_effort`. A wildcard selector drops the derived columns
#'   silently; asking for one specifically is an error. A column of your own is
#'   never treated as derived, whatever it is called.
#' @param variance Character string specifying variance estimation method.
#'   Options: \code{"taylor"} (default), \code{"bootstrap"}, or
#'   \code{"jackknife"}.
#' @param conf_level Numeric confidence level (default: 0.95).
#' @param use_trips Character string specifying which interviews to include.
#'   \code{"complete"} (default) restricts to completed trips only; \code{"all"}
#'   uses all interviews including incomplete trips. \code{"complete"} is the
#'   statistically preferred default because incomplete-trip RPUE underestimates
#'   releases when anglers release additional fish after the interview (Hansen &
#'   Van Kirk 2010). \code{"all"} remains available for analyses that prefer the
#'   larger interview set. When \code{trip_status} was not provided to
#'   \code{\link{add_interviews}}, this argument has no effect. For bus-route
#'   designs: \code{"complete"} (default), \code{"incomplete"}, or
#'   \code{"diagnostic"}, matching \code{\link{estimate_harvest_rate}};
#'   \code{"all"} is not an estimator there, and unrecognised values are an
#'   error rather than a silent fall-through to the complete-trip path.
#' @param estimator Character string selecting the rate estimator:
#'   \code{"ratio-of-means"} (a ratio of totals), \code{"mor"} (the mean of
#'   per-interview ratios), or \code{"mortr"} (\code{"mor"} with truncation made
#'   mandatory). Default \code{NULL} means "not specified". When \code{use_trips}
#'   and \code{estimator} are \emph{both} unspecified and the design was built
#'   with \code{add_interviews(interview_type = "roving")}, the pair resolves to
#'   all-trip truncated MOR; otherwise it resolves to complete-trip
#'   ratio-of-means. Specifying either one suppresses the automatic routing.
#'
#'   Hoenig et al. (1997) recommend the truncated mean of ratios for a roving
#'   survey because the clerk intercepts trips mid-stream. That argument is
#'   about the interview rather than about which fish are counted, so it applies
#'   to this rate exactly as it applies to the catch rate. Bus-route and ice
#'   designs return before this resolution and are unaffected.
#' @param truncate_at Numeric minimum trip duration in hours for the
#'   mean-of-ratios estimator (default \code{0.5}, i.e. 30 minutes). Trips
#'   shorter than this are discarded before the mean of ratios is taken.
#'   Hoenig et al. (1997) recommend the 30-minute threshold because the
#'   untruncated mean-of-ratios estimator has infinite asymptotic variance:
#'   \code{1/L} has infinite expectation as trip length approaches zero. The
#'   threshold applies to elapsed trip duration, not to angler-hours. Set to
#'   \code{NULL} to disable; the bus-route path warns when it is disabled there,
#'   the standard mean-of-ratios path treats it as a documented opt-out and is
#'   silent, matching \code{\link{estimate_catch_rate}}. Ignored under
#'   \code{"ratio-of-means"}. An interview whose duration is missing cannot be
#'   shown to meet the threshold, so it is excluded and reported separately from
#'   the trips excluded as too short.
#' @param targeted Logical. When \code{TRUE} (default), all trips are used.
#'   When \code{FALSE}, the interviews that recorded none of the species being
#'   estimated are excluded before MOR/MORtr estimation, so the result is the
#'   rate among trips that released it rather than the fishery-wide rate. A
#'   \code{cli_warn()} names the species and the percentage excluded, and a
#'   separate warning fires when more than 70\% of trips recorded none of a
#'   species under \code{targeted = TRUE} (possible mis-specification).
#'
#'   Requires \code{by = species}: without one there is no per-species count to
#'   test, and the only available test would be "recorded nothing at all",
#'   which is a different estimand. \code{targeted = FALSE} without
#'   \code{by = species} is an error rather than a silent no-op (GH #307).
#'
#'   Ignored for the \code{ratio-of-means} estimator, as for
#'   \code{\link{estimate_catch_rate}()}. Note that the
#'   \code{estimate_total_*()} functions deliberately do not accept it — see
#'   their documentation for why a targeted rate has no matching total.
#' @param missing_sections Character string controlling behavior when a
#'   registered section has no interview observations. \code{"warn"} (default)
#'   emits a \code{cli_warn()} and inserts an NA row with
#'   \code{data_available = FALSE}. \code{"error"} aborts with
#'   \code{cli_abort()}. Ignored for non-sectioned designs.
#'
#' @note Bus-route designs use a different estimator for each trip type, matching
#'   \code{\link{estimate_harvest_rate}}. \code{use_trips = "complete"} returns
#'   the ratio of the two Horvitz-Thompson totals (Jones & Pollock 2012, Eq. 19.5
#'   / Eq. 19.4) and reports \code{method = "ratio-of-means-rpue"};
#'   \code{use_trips = "incomplete"} returns the truncated, Hajek-weighted mean of
#'   per-angler rates (Hoenig et al. 1997) and reports
#'   \code{method = "mean-of-ratios-rpue"}. Both are releases per angler-hour.
#'
#' @note When called on a sectioned design, no \code{.lake_total} row is
#'   produced. Release rates (fish per angler-hour) are not additive across
#'   sections. Lake-wide release rate requires a separate unsectioned call.
#'
#' @note This function defaults to using \strong{completed-trip} interviews only
#'   for RPUE estimation (\code{use_trips = "complete"}). Incomplete-trip RPUE may
#'   underestimate releases if anglers release additional fish after the
#'   interview (Hansen & Van Kirk 2010), so restricting to completed trips is the
#'   statistically preferred default. Released fish counted at interview time are
#'   directly observable, so \code{use_trips = "all"} remains available to include
#'   incomplete-trip interviews.
#'
#' @inheritSection estimate_catch_rate Rates across strata
#' @inheritSection estimate_catch_rate Rates within a day
#'
#' @return A creel_estimates S3 object whose method is
#'   \code{"ratio-of-means-rpue"}, \code{"mean-of-ratios-rpue"} or
#'   \code{"mean-of-ratios-truncated-rpue"}, with a \code{"-sections"} suffix on
#'   sectioned designs.
#'   Estimates tibble has columns: estimate, se, ci_lower, ci_upper, n (plus
#'   any grouping columns).
#'   The \code{estimator} component records the estimator as you asked for it,
#'   \code{"mortr"} included, which \code{method} cannot: it reports mandatory
#'   truncation and the default threshold with the same string.
#'
#' @details
#' RPUE is estimated as the ratio of total released fish to total effort
#' (ratio-of-means). Release data comes from \code{add_catch()} records with
#' \code{catch_type = "released"}. Interviews with no releases contribute 0
#' to the numerator (zero-fill), ensuring the effort denominator is correct.
#'
#' @seealso \code{\link{estimate_harvest_rate}} for harvest rate, \code{\link{add_catch}}
#'
#' @examples
#' library(tidycreel)
#' data(example_calendar)
#' data(example_counts)
#' data(example_interviews)
#' data(example_catch)
#'
#' design <- creel_design(example_calendar, date = date, strata = day_type)
#' design <- add_counts(design, example_counts)
#' design <- add_interviews(design, example_interviews,
#'   catch = catch_total, effort = hours_fished,
#'   trip_status = trip_status, trip_duration = trip_duration
#' )
#' design <- add_catch(design, example_catch,
#'   catch_uid = interview_id,
#'   interview_uid = interview_id,
#'   species = species,
#'   count = count,
#'   catch_type = catch_type
#' )
#'
#' # Overall release rate (all species combined)
#' rpue <- estimate_release_rate(design)
#' print(rpue)
#'
#' # Per-species release rates
#' rpue_by_species <- estimate_release_rate(design, by = species)
#' print(rpue_by_species)
#' @family "Estimation"
#' @export
estimate_release_rate <- function(
  design,
  by = NULL,
  variance = "taylor",
  conf_level = 0.95,
  use_trips = NULL,
  estimator = NULL,
  truncate_at = 0.5,
  missing_sections = "warn",
  # Appended rather than slotted in beside the other estimator knobs: inserting
  # it before `missing_sections` would shift that argument's position and
  # rebind it in any existing positional call.
  targeted = TRUE
) {
  by_quo <- rlang::enquo(by)

  # Validate variance parameter
  validate_targeted(targeted) # nolint: object_usage_linter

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

  # Validate catch data exists
  if (is.null(design[["catch"]])) {
    creel_abort(c(
      "No catch data available.",
      "x" = "Call {.fn add_catch} before estimating release rate.",
      "i" = "Release data comes from catch records with catch_type = 'released'."
    ))
  }

  # Validate interview survey exists
  if (is.null(design$interview_survey)) {
    creel_abort(c(
      "No interview survey design available.",
      "x" = "Call {.fn add_interviews} before estimating release rate.",
      "i" = "Release rate requires effort data from interviews."
    ))
  }

  # Bus-route / ice dispatch (before standard tier-2 validation), mirroring
  # estimate_harvest_rate(). Without it, RPUE on a bus-route design was computed
  # from the standard interview survey and ignored .pi_i entirely (GH #110); ice
  # was left out of the same dispatch until finding 14.
  if (!is.null(design$design_type) && design$design_type %in% c("bus_route", "ice")) {
    by_info_br <- resolve_species_by(by_quo, design) # nolint: object_usage_linter
    by_vars_br <- by_info_br$interview_vars
    use_trips_br <- if (is.null(use_trips)) "complete" else use_trips
    validate_use_trips_br(use_trips_br) # nolint: object_usage_linter

    if (!is.null(by_info_br$species_var)) {
      if (is.null(design[["catch"]])) {
        creel_abort(c(
          "Species-level RPUE requires catch data.",
          "x" = "{.field species} found in {.arg by} but {.fn add_catch} has not been called.",
          "i" = "Call {.fn add_catch} before using species grouping in {.fn estimate_release_rate}."
        ))
      }

      return(estimate_rate_species_br( # nolint: object_usage_linter
        design,
        species_col = by_info_br$species_var,
        interview_by_vars = by_vars_br,
        variance_method = variance,
        conf_level = conf_level,
        use_trips = use_trips_br,
        truncate_at = truncate_at,
        metric = "rpue"
      ))
    }

    return(estimate_release_br(
      # nolint: object_usage_linter
      design,
      by_vars_br,
      variance,
      conf_level,
      verbose = FALSE,
      use_trips = use_trips_br,
      truncate_at = truncate_at
    ))
  }

  # Handle use_trips for the standard and sectioned paths (bus-route/ice
  # returned above and filter for themselves). The section dispatch reads the
  # design this block leaves behind, so the filtering reaches it too (GH #263).
  use_trips_is_default <- is.null(use_trips)
  estimator_is_default <- is.null(estimator)
  if (is.null(use_trips)) {
    use_trips <- "complete"
  }
  if (is.null(estimator)) {
    estimator <- "ratio-of-means"
  }

  valid_estimators_std <- c("ratio-of-means", "mor", "mortr")
  if (!estimator %in% valid_estimators_std) {
    creel_abort(c(
      "Invalid estimator value: {.val {estimator}}",
      "x" = "Must be one of: {.val {valid_estimators_std}}",
      "i" = paste(
        "{.val ratio-of-means} is a ratio of totals;",
        "{.val mor} averages per-interview ratios;",
        "{.val mortr} is {.val mor} with truncation made mandatory."
      )
    ))
  }

  # mortr is mor with mandatory truncation, normalised as estimate_catch_rate()
  # normalises it so the three rate functions cannot drift apart. The flag is
  # what estimate_catch_rate() keeps too: every downstream branch tests for
  # "mor", so the string has to be normalised, but a result whose method cannot
  # say truncation was mandatory is two estimators returning objects that look
  # identical -- the reporting half of the defect GH #271 closes.
  mortr_active <- identical(estimator, "mortr")
  if (mortr_active) {
    if (is.null(truncate_at)) {
      truncate_at <- 0.5
    }
    estimator <- "mor"
  }

  # Auto-route roving designs to all-trip MOR when the caller expressed no
  # preference, matching estimate_catch_rate(). Hoenig et al. (1997) recommend
  # the truncated mean of ratios for a roving survey because the clerk
  # intercepts trips mid-stream, and that argument is about the interview, not
  # about which fish are counted -- harvest and release are collected by the
  # same interception and are length-biased the same way (GH #271).
  #
  # No design_type gate is needed: bus-route and ice designs returned above and
  # never reach this block. That ordering is why this function does not have
  # the defect filed as GH #270, where the same auto-route runs before the
  # bus-route branch and clears the flag that branch reads to undo it.
  roving_auto <- identical(design$interview_type, "roving") &&
    use_trips_is_default &&
    estimator_is_default
  if (roving_auto) {
    use_trips <- "all"
    estimator <- "mor"
  }

  valid_use_trips_std <- c("all", "complete")
  if (!use_trips %in% valid_use_trips_std) {
    creel_abort(c(
      "Invalid use_trips value: {.val {use_trips}}",
      "x" = "Must be one of: {.val {valid_use_trips_std}}",
      "i" = "Use {.val complete} (default) for completed trips only or {.val all} for all interviews."
    ))
  }

  has_trip_status <- !is.null(design$trip_status_col)

  if (!has_trip_status && use_trips == "complete") {
    creel_inform(c(
      "{.arg use_trips} = 'complete' has no effect: no trip_status column available.",
      "i" = "Provide {.arg trip_status} in {.fn add_interviews} to enable trip filtering."
    ),
    class = c("creel_message_argument_ignored", "creel_message")
    )
  }

  if (has_trip_status) {
    trip_status_col <- design$trip_status_col
    n_complete <- sum(design$interviews[[trip_status_col]] == "complete", na.rm = TRUE)
    n_incomplete <- sum(design$interviews[[trip_status_col]] == "incomplete", na.rm = TRUE)
    n_total <- n_complete + n_incomplete

    if (use_trips == "all") {
      cli::cli_inform(c(
        "i" = "Using all interviews for RPUE estimation",
        " " = "(n={n_total}: {n_complete} complete, {n_incomplete} incomplete)",
        " " = "Use {.code use_trips = 'complete'} (default) to restrict to completed trips."
      ))
    } else {
      if (n_complete == 0L) {
        creel_abort(c(
          "No complete trips available for RPUE estimation",
          "x" = "{.arg use_trips} = 'complete' but dataset has 0 complete trips",
          "i" = "Use {.code use_trips = 'all'} to include all interviews"
        ), class = "creel_error_no_complete_trips")
      }
      default_tag <- if (use_trips_is_default) " [default]" else "" # nolint: object_usage_linter
      pct_complete <- round(100 * n_complete / n_total, 1) # nolint: object_usage_linter
      cli::cli_inform(c(
        "i" = "Filtering to complete trips for RPUE estimation",
        " " = "(n={n_complete}, {pct_complete}% of {n_total} interviews){default_tag}"
      ))
      complete_interviews <- design$interviews[design$interviews[[trip_status_col]] == "complete", ]
      design <- rebuild_interview_survey(design, complete_interviews) # nolint: object_usage_linter
    }
  }

  # Truncation is part of the MOR estimator, not a tuning knob: untruncated MOR
  # has infinite variance (Hoenig et al. 1997). Applied once here, after the trip
  # filter and before any dispatch, so the ungrouped, grouped, species and
  # sectioned paths are all built from the same interviews (GH #271).
  design <- truncate_interviews_for_mor(design, estimator, truncate_at, use_trips) # nolint: object_usage_linter

  # Resolved above the section guard, not below it, because the refusal that
  # follows must reach a sectioned design too: the guard returns early, so a
  # check placed after it would never run on the very designs the sectioned
  # paths serve. Hoisting mirrors what estimate_catch_rate() does for the same
  # reason (GH #304, GH #307).
  by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter

  # `targeted` restricts the domain to the interviews that recorded some of the
  # species being estimated, so it needs a species to be about. Without
  # `by = species` there is no such column and the only available test would be
  # "recorded nothing at all", which is a different estimand and one this
  # package has never estimated for releases. Refused rather than silently
  # ignored: an argument that quietly does nothing is what GH #304 was (GH #307).
  if (!isTRUE(targeted) && is.null(by_info$species_var)) {
    creel_abort(c(
      "{.code targeted = FALSE} needs {.code by = species}.",
      "x" = "Without a species there is no per-species count to test.",
      "i" = "Use {.code estimate_release_rate(by = species, targeted = FALSE)}."
    ), class = "creel_error_targeted_needs_species")
  }

  # Section dispatch guard — fires AFTER trip filtering, BEFORE standard dispatch.
  # It sat above the use_trips block until GH #263, which left use_trips inert on
  # a sectioned design: "all" and "complete" returned the same number, the
  # invalid-value check never ran, and no filtering message was emitted. RPUE from
  # incomplete trips is length-biased, so a sectioned design silently opted out of
  # the documented default. estimate_catch_rate() has always dispatched from here.
  if (!is.null(design[["sections"]])) {
    return(estimate_release_rate_sections(
      # nolint: object_usage_linter
      design,
      by_quo,
      variance,
      conf_level,
      missing_sections,
      estimator = if (mortr_active) "mortr" else estimator,
      targeted = targeted
    ))
  }

  # Restore the mortr string for downstream method labelling, exactly as
  # estimate_catch_rate() does. The sectioned path above is handed it too now
  # that the sectioned labels have truncated variants (GH #275); before that it
  # got the normalised "mor", because "mortr" fell through to the
  # ratio-of-means label, which was worse than reporting it untruncated.
  dispatch_estimator <- if (mortr_active) "mortr" else estimator

  # `by_info` was resolved above the section guard; see the note there.

  if (!is.null(by_info$species_var)) {
    # Species-level release rate: loop over species
    estimates_df <- estimate_release_rate_species(
      # nolint: object_usage_linter
      design,
      species_col = by_info$species_var,
      interview_by_vars = by_info$interview_vars,
      variance_method = variance,
      conf_level = conf_level,
      estimator = dispatch_estimator,
      targeted = targeted
    )
    return(new_creel_estimates(
      # nolint: object_usage_linter
      estimates = tibble::as_tibble(structure(estimates_df, ci_df = NULL)), # the slot holds it
      ci_df = attr(estimates_df, "ci_df"),
      method = if (mortr_active) {
        "mean-of-ratios-truncated-rpue"
      } else if (identical(estimator, "mor")) {
        "mean-of-ratios-rpue"
      } else {
        "ratio-of-means-rpue"
      },
      variance_method = variance,
      design = design,
      conf_level = conf_level,
      by_vars = by_info$all_vars,
      estimator = dispatch_estimator,
      unit = rate_unit(design) # nolint: object_usage_linter
    ))
  }

  # Standard (non-species) path: aggregate all released counts per interview
  release_data <- estimate_release_build_data(design, species = NULL) # nolint: object_usage_linter

  release_data$.release_effort <- release_data[[design$angler_effort_col]]

  # Build temporary design with release count and effort
  design_rel <- design
  design_rel$interviews <- release_data
  design_rel$catch_col <- ".release_count"
  design_rel$angler_effort_col <- ".release_effort"
  # Every column this path added to the frame, plus the one it displaced.
  # Recorded rather than pattern-matched: a leading "." is not the test (#293,
  # and #259 pins a user column literally named .se_expansion as groupable).
  design_rel$derived_frame_cols <- c(
    ".release_count",
    ".release_effort",
    design$angler_effort_col
  )

  strata_cols <- design$strata_cols
  strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0L) {
    stats::reformulate(strata_cols)
  } else {
    NULL
  }
  design_rel$interview_survey <- build_interview_survey(
    # nolint: object_usage_linter
    release_data,
    strata = strata_formula,
    psu = interview_psu_col(design, release_data), frame = interview_day_frame(design) # nolint: object_usage_linter
  )
  # Carried, so a later build from design_rel's filtered rows keeps these days (GH #663).
  design_rel$interview_day_frame <- interview_day_frame(design) # nolint: object_usage_linter

  if (rlang::quo_is_null(by_quo)) {
    validate_ratio_sample_size(design_rel, NULL, type = "cpue") # nolint: object_usage_linter
    result <- estimate_cpue_total(design_rel, variance, conf_level, dispatch_estimator, pool_by_effort = rate_pooling_on()) # nolint: object_usage_linter
    set_estimate_slots(result, method = if (mortr_active) { # nolint: return_linter
      "mean-of-ratios-truncated-rpue"
    } else if (identical(estimator, "mor")) {
      "mean-of-ratios-rpue"
    } else {
      "ratio-of-means-rpue"
    })
  } else {
    by_cols <- tidyselect::eval_select(
      by_quo,
      data = release_data,
      allow_rename = FALSE,
      allow_empty = FALSE,
      error_call = rlang::caller_env()
    )
    by_vars <- screen_by_vars(
      names(by_cols), by_quo, release_data, design_rel,
      error_call = rlang::caller_env()
    )
    validate_ratio_sample_size(design_rel, by_vars, type = "cpue") # nolint: object_usage_linter
    result <- estimate_cpue_grouped(design_rel, by_vars, variance, conf_level, dispatch_estimator, pool_by_effort = rate_pooling_on()) # nolint: object_usage_linter
    set_estimate_slots(result, method = if (mortr_active) { # nolint: return_linter
      "mean-of-ratios-truncated-rpue"
    } else if (identical(estimator, "mor")) {
      "mean-of-ratios-rpue"
    } else {
      "ratio-of-means-rpue"
    })
  }
}

# Helper functions ----

#' Rebuild interview survey design with filtered data
#'
#' Internal helper to rebuild survey design after filtering interviews
#' by trip type. Handles both stratified and unstratified designs.
#'
#' The filtered interviews are estimated as a domain of every day the design
#' interviewed on, not as a smaller survey (GH #663): a day with no trips of the
#' kept kind stays in the design with zero weight. See
#' `interview_day_frame()`. A section is the exception -- its own days are its
#' universe, as before -- so `section` restricts the frame to that section.
#'
#' @param design Original creel_design object
#' @param filtered_interviews Data frame with filtered interview data
#' @param section The section the rows were filtered to, or `NULL`.
#'
#' @return Modified creel_design with updated interview_survey
#'
#' @keywords internal
#' @noRd
rebuild_interview_survey <- function(design, filtered_interviews, section = NULL) {
  frame <- interview_day_frame(design) # nolint: object_usage_linter
  if (!is.null(section) && !is.null(frame) && isTRUE(design$section_col %in% names(frame))) {
    frame <- frame[as.character(frame[[design$section_col]]) == as.character(section), , drop = FALSE]
  }
  design_new <- design
  design_new$interviews <- filtered_interviews
  design_new$interview_day_frame <- frame

  # Rebuild survey design with filtered data
  strata_cols <- design$strata_cols
  strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0) {
    stats::reformulate(strata_cols)
  } else {
    NULL
  }
  design_new$interview_survey <- build_interview_survey(
    # nolint: object_usage_linter
    filtered_interviews,
    strata = strata_formula,
    psu = interview_psu_col(design, filtered_interviews), # nolint: object_usage_linter
    frame = frame
  )

  design_new
}

#' Restrict a design's interviews to one trip status for the total estimators
#'
#' The three `estimate_total_*()` functions take a reduced `use_trips`
#' vocabulary -- `"complete"` or `"all"` -- and apply it once, before any
#' dispatch, so the ungrouped, grouped, species and sectioned paths are all
#' built from the same interviews. Threading the value into each path instead
#' is what let it be dropped at two call sites in `estimate_total_catch()`
#' (GH #266) and never reach the harvest and release totals at all.
#'
#' Deliberately quieter than the rate functions' `use_trips` block: no
#' messages, no minimum-sample abort and no `"incomplete"`/`"diagnostic"`
#' values. Those refusals belong to the rate the caller can estimate directly.
#'
#' This function no longer decides *which* trip set is requested -- that moved
#' to [resolve_total_rate_spec()], which does apply the roving auto-route this
#' comment once said the totals omit. Omitting it was the defect: a roving
#' design's total used complete-trip ratio-of-means while its own rate function
#' used all-trip MOR on the same object (GH #268).
#'
#' @param design A creel_design object.
#' @param use_trips Either `"complete"` or `"all"`.
#'
#' @return The design, with interviews and interview survey restricted when
#'   `use_trips = "complete"` and a trip status column is present. Returned
#'   unchanged otherwise -- a design carrying no trip status cannot be
#'   filtered, which preserves the pre-0.3.0 behaviour for such designs.
#'
#' @keywords internal
#' @noRd
filter_interviews_use_trips <- function(design, use_trips, metric = NULL, call = rlang::caller_env()) {
  trip_status_col <- design$trip_status_col
  if (is.null(trip_status_col) || identical(use_trips, "all")) {
    return(design)
  }
  # %in% rather than ==: a missing trip status makes == return NA, and a logical
  # index carrying NA subsets a data frame to an all-NA *row* rather than
  # dropping it. add_interviews() refuses a design whose trip status has any NA,
  # so this is unreachable through the constructor, but a phantom interview
  # would reach svydesign() as a missing stratum and abort inside survey.
  keep <- tolower(design$interviews[[trip_status_col]]) %in% use_trips

  # Asked here, before the survey is rebuilt. On a design with no complete trips
  # the default filter keeps nothing, and rebuild_interview_survey() then hands
  # survey::svydesign() an empty frame, which dies in a base rowSums() with "all
  # arguments must have the same length": no condition class, no mention of
  # trips (GH #410). The rate functions and the bus-route paths already stop
  # here by name (GH #128); this is the totals' version, in the same class.
  if (!any(keep)) {
    what <- if (is.null(metric)) "rate" else paste("total", metric, "estimation") # nolint: object_usage_linter
    built <- if (is.null(metric)) "the rate" else "the rate a total multiplies" # nolint: object_usage_linter
    creel_abort(
      c(
        "No {use_trips} trips available for {what}.",
        "x" = "{.arg use_trips} = {.val {use_trips}} but this design has 0 {use_trips} trips, \\
               so {built} has nothing to be built from.",
        "i" = "Use {.code use_trips = \"all\"} to include every interview.",
        "i" = "For a roving survey pair it with {.code estimator = \"mor\"}, the mean-of-ratios \\
               estimator built for incomplete trips; {.code estimator} alone leaves the trip set at \\
               {.val complete}.",
        "i" = "Check the trip status values in the interview data."
      ),
      class = "creel_error_no_complete_trips",
      call = call
    )
  }
  rebuild_interview_survey(design, design$interviews[keep, , drop = FALSE]) # nolint: object_usage_linter
}

#' Resolve the rate specification a total estimator builds its rate from
#'
#' Each `estimate_total_*()` function resolves `use_trips`, `estimator` and
#' `truncate_at` by the same rule its own rate function uses, so a total never
#' disagrees with the rate it is a product of about which estimator the design
#' calls for (GH #268). Before this, every total requested `"ratio-of-means"`
#' unconditionally, so a roving design's total silently used a different
#' estimator -- and a different trip set -- from `estimate_catch_rate()` on the
#' same object, with no message.
#'
#' The rule is per metric because the rate functions may differ; since GH #271
#' all three agree, and the parameter records where a divergence would go:
#'
#' * `"catch"` mirrors [estimate_catch_rate()]: when `interview_type` is
#'   `"roving"` and the caller specified neither `use_trips` nor `estimator`,
#'   the design routes to all-trip mean-of-ratios. Hoenig et al. (1997)
#'   recommend MOR truncated at 30 minutes for the roving catch rate "and hence
#'   total catch", so the recommendation is about this function's output, not
#'   only the rate's.
#' * `"harvest"` and `"release"` mirror [estimate_harvest_rate()] and
#'   [estimate_release_rate()], which gained the same `estimator` argument and
#'   the same auto-route in GH #271. They resolved to complete-trip
#'   ratio-of-means until then, which is why `metric` remains a parameter: it is
#'   where a future divergence between the three would be expressed, and it
#'   documents that the rule is per metric rather than global.
#'
#' Bus-route and ice designs never auto-route: they estimate a completed-trip
#' Horvitz-Thompson total, `"all"` is not an estimator there, and the totals
#' refuse it outright. The gate is on `design_type` here, at the point of
#' resolution, so the flip never happens -- rather than happening and being
#' undone downstream, which is the shape that fails in `estimate_catch_rate()`
#' (GH #270).
#'
#' @param design A creel_design object.
#' @param metric One of `"catch"`, `"harvest"` or `"release"`.
#' @param use_trips `NULL` when the caller did not specify, otherwise
#'   `"complete"` or `"all"`.
#' @param estimator `NULL` when the caller did not specify, otherwise
#'   `"ratio-of-means"`, `"mor"` or `"mortr"`.
#' @param truncate_at Numeric minimum trip duration in hours for MOR, or `NULL`
#'   to disable truncation.
#'
#' @return A list with elements `use_trips`, `estimator`, `truncate_at`,
#'   `roving_auto` and `mortr`. `estimator` is normalised so `"mortr"` never
#'   leaves this function as an estimator: it becomes `"mor"` with a non-NULL
#'   `truncate_at`, matching how `estimate_catch_rate()` normalises it. `mortr`
#'   records that it was asked for, because the normalisation is not
#'   invertible downstream -- `"mor"` with the default threshold and `"mortr"`
#'   resolve to the same pair, and the returned total could not tell a caller
#'   which one it had been given (GH #275).
#'
#' @keywords internal
#' @noRd
resolve_total_rate_spec <- function(
  design,
  metric,
  use_trips = NULL,
  estimator = NULL,
  truncate_at = 0.5
) {
  use_trips_is_default <- is.null(use_trips)
  estimator_is_default <- is.null(estimator)

  if (use_trips_is_default) {
    use_trips <- "complete"
  }
  if (estimator_is_default) {
    estimator <- "ratio-of-means"
  }

  valid_use_trips <- c("complete", "all")
  if (
    !is.character(use_trips) ||
      length(use_trips) != 1L ||
      !use_trips %in% valid_use_trips
  ) {
    creel_abort(c(
      "Invalid {.arg use_trips} value: {.val {use_trips}}",
      "x" = "Must be one of: {.val {valid_use_trips}}",
      "i" = paste(
        "The total estimators take a reduced vocabulary;",
        "{.val incomplete} and {.val diagnostic} support a rate, not a total."
      )
    ))
  }

  valid_estimators <- c("ratio-of-means", "mor", "mortr")
  if (
    !is.character(estimator) ||
      length(estimator) != 1L ||
      !estimator %in% valid_estimators
  ) {
    creel_abort(c(
      "Invalid {.arg estimator} value: {.val {estimator}}",
      "x" = "Must be one of: {.val {valid_estimators}}",
      "i" = paste(
        "{.val regression} returns a slope and has no",
        "product-variance form here; use {.fn estimate_catch_rate} for it."
      )
    ))
  }

  # mortr is mor with mandatory truncation, normalised exactly as
  # estimate_catch_rate() normalises it so the two cannot drift.
  mortr <- identical(estimator, "mortr")
  if (mortr) {
    if (is.null(truncate_at)) {
      truncate_at <- 0.5
    }
    estimator <- "mor"
  }

  if (
    !is.null(truncate_at) &&
      (!is.numeric(truncate_at) ||
         length(truncate_at) != 1L ||
         is.na(truncate_at) ||
         truncate_at <= 0)
  ) {
    creel_abort(c(
      "Invalid {.arg truncate_at} value: {.val {truncate_at}}",
      "x" = "{.arg truncate_at} must be a positive number or NULL.",
      "i" = "Default is 0.5 hours (30 minutes) per Hoenig et al. (1997)."
    ))
  }

  ht_design <- !is.null(design$design_type) &&
    design$design_type %in% c("bus_route", "ice")

  roving_auto <- !ht_design &&
    identical(design$interview_type, "roving") &&
    use_trips_is_default &&
    estimator_is_default

  if (roving_auto) {
    use_trips <- "all"
    estimator <- "mor"
  }

  list(
    use_trips = use_trips,
    estimator = estimator,
    truncate_at = truncate_at,
    roving_auto = roving_auto,
    mortr = mortr
  )
}

#' The estimator a total reports, as the caller asked for it
#'
#' `design$total_estimator` is the normalised value every branch test reads, so
#' it says `"mor"` for a `"mortr"` request. The totals carry the request itself
#' alongside it and read it back through here, one place, so the reported
#' string and the dispatched one cannot drift the way `use_trips` did when it
#' was threaded to each branch instead (GH #266, GH #275).
#'
#' Defaults to `"ratio-of-means"` for a design that never went through
#' `resolve_total_rate_spec()`, matching every other reader of the slot.
#'
#' @param design A creel_design object, after the totals set `total_estimator`.
#'
#' @return A single string: `"ratio-of-means"`, `"mor"` or `"mortr"`.
#'
#' @keywords internal
#' @noRd
reported_estimator <- function(design) {
  if (isTRUE(design$total_mortr)) {
    return("mortr")
  }
  design$total_estimator %||% "ratio-of-means"
}

#' Drop trips shorter than the MOR truncation threshold
#'
#' Mean-of-ratios has infinite variance without truncation (Hoenig et al. 1997),
#' so the threshold is part of the estimator rather than a tuning knob. The rate
#' functions apply it inside their own MOR block; the totals apply it here,
#' once, before dispatch, because `estimate_cpue_total()` and
#' `estimate_cpue_grouped()` do not truncate -- they read `design$mor_truncate_at`
#' only to report it, and average the ratios of whatever interviews the design
#' carries.
#'
#' Returns the design untouched for ratio-of-means, for `truncate_at = NULL`,
#' and for a design with no trip duration column -- the last with a warning,
#' because a silently untruncated MOR is the infinite-variance estimator wearing
#' the truncated one's name.
#'
#' @param design A creel_design object, already restricted to the requested
#'   trip set by [filter_interviews_use_trips()].
#' @param estimator The resolved estimator, `"ratio-of-means"` or `"mor"`.
#' @param truncate_at Numeric minimum trip duration in hours, or `NULL`.
#' @param use_trips The trip set `filter_interviews_use_trips()` was given.
#'   Recorded on the design so the printed MOR banner can name the trips the
#'   estimate was actually built from (GH #276). No default: the value is in
#'   scope at every call site, and a default would silently mislabel a caller
#'   that forgot to pass it.
#'
#' @return The design, with interviews and interview survey restricted to trips
#'   of at least `truncate_at` hours, carrying the MOR reporting metadata that
#'   `new_creel_estimates_mor()` reads.
#'
#' @keywords internal
#' @noRd
truncate_interviews_for_mor <- function(design, estimator, truncate_at, use_trips) {
  if (!identical(estimator, "mor")) {
    return(design)
  }

  interviews <- design$interviews
  n_total <- nrow(interviews)
  trip_status_col <- design$trip_status_col

  # NA, not 0: without a trip status column the incomplete count is unknown, and
  # a zero would be read as "none of these trips were incomplete" -- a
  # measurement the design never made. The banner omits the clause instead.
  n_incomplete <- if (is.null(trip_status_col)) {
    NA_integer_
  } else {
    sum(tolower(interviews[[trip_status_col]]) == "incomplete", na.rm = TRUE)
  }

  # A trip filter that could not run did not restrict anything: with no trip
  # status column every interview was used whatever was requested, so the
  # effective trip set is "all".
  effective_use_trips <- if (is.null(trip_status_col)) "all" else use_trips

  truncation <- apply_mor_truncation(interviews, design$trip_duration_col, truncate_at)
  if (!truncation$applied) {
    design$mor_n_incomplete <- n_incomplete
    design$mor_n_total <- n_total
    design$mor_truncate_at <- truncate_at
    design$mor_n_truncated <- 0L
    design$mor_use_trips <- effective_use_trips
    return(design)
  }

  kept <- truncation$interviews
  design <- rebuild_interview_survey(design, kept) # nolint: object_usage_linter

  # Recomputed from the trips that survived, not the set that entered. The
  # counts are the sample behind the estimate, and reporting the pre-truncation
  # ones put the banner in contradiction with its own truncation line -- "over
  # all 48 interviews" printed directly above "Truncation: 12 trips excluded",
  # when 36 ratios were averaged (GH #276).
  design$mor_n_incomplete <- if (is.null(trip_status_col)) {
    NA_integer_
  } else {
    sum(tolower(kept[[trip_status_col]]) == "incomplete", na.rm = TRUE)
  }
  design$mor_n_total <- nrow(kept)
  design$mor_truncate_at <- truncate_at
  design$mor_n_truncated <- truncation$n_truncated
  design$mor_use_trips <- effective_use_trips
  design
}

#' Drop incomplete trips too short for the mean-of-ratios estimator
#'
#' The one implementation of MOR truncation, used by [estimate_catch_rate()]
#' and, through [truncate_interviews_for_mor()], by the harvest and release
#' rates and the totals. Keeping it in one place keeps the warnings, the
#' refusal and the report identical on every route (GH #496).
#'
#' With `truncate_at = NULL` nothing is dropped. With a threshold but no trip
#' duration column nothing is dropped either, with a warning, because a
#' silently untruncated MOR is the infinite-variance estimator wearing the
#' truncated one's name.
#'
#' A trip with a missing duration cannot be shown to clear the threshold, so
#' it is dropped rather than admitted (`>= truncate_at` on `NA` is `NA`, and a
#' logical index carrying `NA` subsets to an all-`NA` row). It is counted and
#' reported apart from the short trips: a missing-data loss is not a
#' truncation decision, and one combined number would hide a duration column
#' that is half empty.
#'
#' @param interviews Interview data frame, already restricted to the trips the
#'   rate uses.
#' @param duration_col Name of the trip duration column, or `NULL`.
#' @param truncate_at Minimum trip duration in hours, or `NULL`.
#'
#' @return A list: `interviews`, the trips kept; `n_truncated`, the trips
#'   dropped as too short; `applied`, whether truncation ran.
#'
#' @keywords internal
#' @noRd
apply_mor_truncation <- function(interviews, duration_col, truncate_at) {
  n_total <- nrow(interviews)
  if (is.null(truncate_at) || is.null(duration_col)) {
    if (!is.null(truncate_at)) {
      creel_inform(c(
        "MOR truncation skipped: no trip duration column in design.",
        "i" = "Supply {.arg trip_duration} in {.fn add_interviews} to enable truncation.",
        "i" = "All {n_total} trip{?s} used without truncation."
      ),
      class = c("creel_message_truncation_skipped", "creel_message")
      )
    }
    return(list(interviews = interviews, n_truncated = 0L, applied = FALSE))
  }

  missing_duration <- is.na(interviews[[duration_col]])
  n_missing_duration <- sum(missing_duration)
  keep <- !missing_duration & interviews[[duration_col]] >= truncate_at
  n_truncated <- n_total - sum(keep) - n_missing_duration

  if (n_missing_duration > 0) {
    creel_warn(c(
      "{n_missing_duration} interview{?s} dropped for missing trip duration.",
      "i" = paste(
        "A trip with no recorded duration cannot be shown to meet the",
        "{.arg truncate_at} threshold, so it is excluded rather than assumed."
      ),
      "i" = "Reported separately from the {n_truncated} trip{?s} excluded as too short."
    ),
    class = c("creel_warning_trip_duration_excluded", "creel_warning")
    )
  }

  # An empty sample cannot be estimated from, and left to fall through it
  # aborts inside rowSums() with "all arguments must have the same length",
  # which names neither the threshold nor the duration column.
  if (sum(keep) == 0) {
    creel_abort(c(
      "No trips remain for mean-of-ratios estimation.",
      "x" = paste(
        "All {n_total} trip{?s} were shorter than the threshold or had no",
        "recorded duration."
      ),
      "i" = paste(
        "Lower {.arg truncate_at} (currently {.val {truncate_at}}) or check",
        "{.val {duration_col}}."
      )
    ))
  }

  # Share of the trips that had a duration to judge: a trip with none was never
  # eligible to be short, and it is reported on its own above.
  mor_truncation_message(n_truncated, n_total - n_missing_duration, truncate_at)
  list(
    interviews = interviews[keep, , drop = FALSE],
    n_truncated = n_truncated,
    applied = TRUE
  )
}

#' Trip counts for the MOR banner, taken from the interviews actually used
#'
#' The design-level `mor_n_total` / `mor_n_incomplete` are stamped before the
#' rate internals run, and those internals drop interviews with missing effort,
#' zero effort, or missing catch/harvest before estimating. Reading the design
#' counts therefore reported trips the estimate never saw: with six unusable
#' interviews the banner said 48 while `estimates$n` said 42, on all three
#' metrics (GH #276).
#'
#' Called with the internal's own post-filter frame, so the counts describe the
#' rows that reached `survey::svymean()`.
#'
#' @param design A creel_design object, for its trip status column.
#' @param interviews The interview frame the estimate was computed from.
#'
#' @return List with `n_total` and `n_incomplete`; the latter `NA_integer_` when
#'   the design has no trip status column, because the count was never measured.
#'
#' @keywords internal
#' @noRd
mor_trip_counts <- function(design, interviews) {
  trip_status_col <- design$trip_status_col
  list(
    n_total = nrow(interviews),
    n_incomplete = if (is.null(trip_status_col)) {
      NA_integer_
    } else {
      sum(tolower(interviews[[trip_status_col]]) == "incomplete", na.rm = TRUE)
    }
  )
}

#' Weight a mean of ratios by party size
#'
#' The mean-of-ratios estimator is derived for anglers: a roving clerk meets an
#' angler with probability proportional to trip length, and the mean of the
#' anglers' own rates then estimates total catch over total effort (Hoenig et
#' al. 1997). An interview is a party, and meeting a party meets all its
#' anglers, so each interview's per-angler rate stands for `n_anglers` anglers.
#' Averaging the parties with equal weight instead estimates
#' sum(C_j / n_j) / sum(L_j), not sum(C_j) / sum(n_j L_j), and leans toward the
#' rates of small parties whenever the per-angler rate varies with party size
#' (GH #513).
#'
#' Weighted, the estimate is sum(w n r) / sum(w n): a ratio of the party's catch
#' per party-hour to its size, which `svyratio()` linearises. Only a party-size
#' column changes anything. Without one, or with one that is constant, the
#' weights cancel and the plain `svymean()` is kept, so those results are
#' unchanged to the last digit.
#'
#' @param design A creel_design object, for its `n_anglers_col`.
#' @param data The interview frame the estimate is computed from, already
#'   holding the per-interview ratio in `ratio_col`.
#' @param ratio_col Name of the per-interview rate column.
#'
#' @return List: `data` (with `.mor_num` and `.mor_n` added when weighted) and
#'   `weighted` (logical).
#'
#' @keywords internal
#' @noRd
mor_party_weights <- function(design, data, ratio_col) {
  n_col <- design$n_anglers_col
  if (is.null(n_col) || !n_col %in% names(data)) {
    return(list(data = data, weighted = FALSE))
  }
  n <- data[[n_col]]
  # add_interviews() gives a missing party size NA angler-hours, and those rows
  # leave the rate before this point. One arriving here means a path skipped
  # that filter; falling back to equal weights would bring the bias back
  # silently, so it is an error instead.
  if (anyNA(n)) {
    creel_abort(c(
      "A missing party size reached the mean-of-ratios estimator.",
      "i" = "This is an internal error - please report."
    ))
  }
  if (length(unique(n)) <= 1L) {
    return(list(data = data, weighted = FALSE))
  }
  data$.mor_num <- n * data[[ratio_col]]
  data$.mor_n <- n
  list(data = data, weighted = TRUE)
}

#' Ungrouped mean of ratios, party-size weighted when `mor_party_weights()` says
#'
#' @param svy_design Survey design built from the frame `mor_party_weights()`
#'   returned.
#' @param ratio_col Name of the per-interview rate column.
#' @param weighted Logical, from `mor_party_weights()`.
#'
#' @return A `svystat` or `svyratio` object; `coef()`, `SE()` and `confint()`
#'   read both the same way.
#'
#' @keywords internal
#' @noRd
mor_svy_estimate <- function(svy_design, ratio_col, weighted) {
  with_defined_draws(suppressWarnings(
    if (weighted) {
      draws_defined(survey::svyratio)(~.mor_num, svy_design, denominator = ~.mor_n)
    } else {
      draws_defined(survey::svymean)(stats::reformulate(ratio_col), svy_design)
    }
  ))
}

#' Student-t confidence bounds on a design's degrees of freedom
#'
#' Internal. Every rate and bus-route interval is built here, grouped or not,
#' from the rows' own estimates and standard errors.
#'
#' Not `svyby()`'s `ci_l`/`ci_u`: `survey::svyby(vartype = "ci", ci.level = )`
#' ignores `ci.level` and always reports the 95% normal interval (GH #703).
#'
#' Not the normal quantile either (GH #705). Pollock et al. (1994, sec. 3.3)
#' justify `1.96 SE` as a large-sample approximation; Cochran (1977, sec. 5.4)
#' reads the multiplier from Student's t when the strata supply few degrees of
#' freedom, and a creel survey's interviews come from a few dozen days at most.
#' `df` is the design's `survey::degf()`: sampled days (the PSUs) minus strata
#' (Lumley 2010, sec. 5.2). An `NA` df gives `NA` bounds: an unknown df is not
#' a normal one.
#'
#' A row whose df is 0 -- a group sampled on no more days than it has strata,
#' 1 day in each of 2, say -- has no t distribution to read: its bounds are
#' `NA`, never the `NaN` or `Inf` `qt(, 0)` would give, and a warning names it
#' (decision on #705, 2026-11-25). Its estimate and SE stand.
#'
#' @param estimate,se Numeric vectors, one entry per row.
#' @param conf_level Confidence level.
#' @param df Degrees of freedom, recycled to the rows.
#' @param labels Row labels for the warning, e.g. from `group_labels()`.
#' @param warn `FALSE` for an interval a later step rebuilds (a pooled rate),
#'   so a df-0 row is named once, by the interval that is reported.
#' @return List with `lower` and `upper`.
#' @keywords internal
#' @noRd
design_t_ci <- function(estimate, se, conf_level, df, labels = NULL, warn = TRUE) {
  crit <- design_t_crit(se, conf_level, rep_len(df, length(estimate)), labels, warn)
  list(lower = estimate - crit * se, upper = estimate + crit * se)
}

#' The t multiplier `design_t_ci()` uses, for intervals built on another scale
#'
#' One per row: `NA` where the df is `NA` or 0, with the same warning. The
#' product totals need the multiplier alone because their log interval is
#' not `estimate +/- crit * se` (GH #705).
#' @inheritParams design_t_ci
#' @return Numeric vector, one entry per row of `df`.
#' @keywords internal
#' @noRd
design_t_crit <- function(se, conf_level, df, labels = NULL, warn = TRUE) {
  se <- rep_len(se, length(df))
  usable <- !is.na(df) & df > 0
  crit <- rep(NA_real_, length(df))
  crit[usable] <- stats::qt(1 - (1 - conf_level) / 2, df = df[usable])
  zero <- !is.na(df) & df <= 0 & !is.na(se)
  if (warn && any(zero)) {
    which_rows <- if (is.null(labels)) as.character(which(zero)) else labels[zero] # nolint: object_usage_linter
    creel_warn(
      c(
        "{.val {which_rows}} {?has/have} no degrees of freedom for an interval; {?its/their} bounds are NA.",
        "x" = "A group sampled on no more days than it has strata has df 0 (sampled days minus strata).",
        "i" = "The estimate and SE stand. Group more coarsely, or sample the group on more days."
      ),
      class = c("creel_warning_zero_df_interval", "creel_warning")
    )
  }
  crit
}

#' One label per row from its grouping columns, for messages
#' @keywords internal
#' @noRd
group_labels <- function(df, by_vars) {
  vals <- lapply(by_vars, function(v) {
    x <- as.character(df[[v]])
    x[is.na(x)] <- "<unknown>"
    paste0(v, "=", x)
  })
  do.call(paste, c(vals, sep = ", "))
}

#' Grouped mean of ratios, party-size weighted when `mor_party_weights()` says
#'
#' @inheritParams mor_svy_estimate
#' @param by_formula One-sided formula of grouping variables.
#' @param conf_level Confidence level.
#' @param covmat Passed to `svyby()`: keep the groups' covariance matrix.
#'
#' @return List with the `svyby()` result and its `estimate`, `se`,
#'   `ci_lower` and `ci_upper` columns.
#'
#' @keywords internal
#' @noRd
mor_svyby_estimate <- function(svy_design, ratio_col, weighted, by_formula, conf_level,
                               covmat = FALSE, warn = TRUE) {
  if (weighted) {
    svy_result <- wrap_survey_call(survey::svyby( # nolint: object_usage_linter
      formula = ~.mor_num,
      by = by_formula,
      design = svy_design,
      FUN = draws_defined(survey::svyratio, all.vars(by_formula)),
      denominator = ~.mor_n,
      vartype = c("se", "ci"),
      ci.level = conf_level,
      keep.names = FALSE,
      covmat = covmat,
      return.replicates = covmat && inherits(svy_design, "svyrep.design")
    ))
    est_col <- ".mor_num/.mor_n"
    se_col <- "se..mor_num/.mor_n"
  } else {
    svy_result <- wrap_survey_call(survey::svyby( # nolint: object_usage_linter
      formula = stats::reformulate(ratio_col),
      by = by_formula,
      design = svy_design,
      FUN = draws_defined(survey::svymean, all.vars(by_formula)),
      vartype = c("se", "ci"),
      ci.level = conf_level,
      keep.names = FALSE,
      covmat = covmat,
      return.replicates = covmat && inherits(svy_design, "svyrep.design")
    ))
    est_col <- ratio_col
    se_col <- "se"
  }
  by_vars <- all.vars(by_formula)
  # Each row its own domain's df (GH #705).
  df <- design_df(svy_design, by_vars, group_key(svy_result, by_vars)) # nolint: object_usage_linter
  ci <- design_t_ci( # GH #703, #705
    svy_result[[est_col]], svy_result[[se_col]], conf_level, df, group_labels(svy_result, by_vars),
    warn = warn
  )
  list(
    svy_result = svy_result,
    df = df,
    estimate = svy_result[[est_col]],
    se = svy_result[[se_col]],
    ci_lower = ci$lower,
    ci_upper = ci$upper
  )
}

#' Rebuild counts survey design for a single section
#'
#' Internal helper: filters design$counts to a single section and rebuilds the
#' svydesign using construct_survey_design(). Ensures per-section SE uses only
#' that section's PSUs as the denominator (not the full-lake PSU pool).
#' Analogous to rebuild_interview_survey() but operates on the counts slot.
#'
#' @param design A creel_design object with design$section_col set
#' @param section_name Character(1) — the section identifier to filter to
#'
#' @return Modified creel_design with counts and survey filtered to section_name
#'
#' @keywords internal
#' @noRd
rebuild_counts_survey <- function(design, section_name) {
  sec_col <- design[["section_col"]]
  filtered_counts <- design$counts[design$counts[[sec_col]] == section_name, ]
  design_new <- design
  design_new$counts <- filtered_counts
  design_new$survey <- construct_survey_design(design_new) # nolint: object_usage_linter
  design_new
}

#' One section's share of the lake-wide total, with its standard error
#'
#' Internal helper. `prop_of_lake_total` was a bare division of two survey
#' estimates, reported without uncertainty in a table where every other quantity
#' carries an SE (GH #231). It is a ratio of a domain total to the overall
#' total, both estimated from the same design and therefore correlated -- the
#' denominator contains the numerator.
#'
#' `survey::svyratio()` returns the ratio and its standard error from one
#' calculation and handles that correlation, so the reported SE belongs to the
#' number beside it rather than to a parallel derivation free to drift from it
#' (GH #134). The point estimate is unchanged from the division it replaces.
#'
#' The numerator is the count variable zeroed outside the section rather than
#' the design subset to it: a domain total has to be estimated on the full
#' design for its variance to account for which units fell into the domain.
#'
#' @param svy_design A survey design built from the whole sectioned design
#' @param count_var Character(1) -- name of the count column
#' @param section_col Character(1) -- name of the section column
#' @param section_name Character(1) -- the section to compute the share for
#'
#' @return A list with `estimate` and `se`
#'
#' @keywords internal
#' @noRd
section_prop_of_lake <- function(svy_design, count_var, section_col, section_name) {
  counts <- as.numeric(svy_design$variables[[count_var]])
  in_section <- as.character(svy_design$variables[[section_col]]) == section_name
  svy_design$variables[[".section_count"]] <- counts * in_section

  ratio <- wrap_survey_call(survey::svyratio( # nolint: object_usage_linter
    stats::reformulate(".section_count"),
    stats::reformulate(count_var),
    svy_design
  ))
  list(
    estimate = as.numeric(coef(ratio)),
    se = as.numeric(survey::SE(ratio))
  )
}


#' Aggregate per-section estimates to a covariance-aware lake-wide total
#'
#' Internal helper: computes the lake-wide effort total using either
#' svyby(covmat=TRUE) + svycontrast() (method="correlated") or
#' Cochran 5.2 sqrt(sum(SE_h^2)) (method="independent").
#'
#' @param by_formula A formula for the section grouping variable (e.g. ~section)
#' @param full_design_svy A survey.design2 or svyrep.design built from the full design
#' @param count_formula A formula for the count variable (e.g. ~effort_hours)
#' @param method Character(1) — "correlated" or "independent"
#'
#' @return Named list with components:
#'   \item{estimate}{Numeric — lake-wide total estimate}
#'   \item{se}{Numeric — lake-wide total SE}
#'
#' @keywords internal
#' @noRd
aggregate_section_totals <- function(by_formula, full_design_svy, count_formula, method) {
  method <- match.arg(method, c("correlated", "independent"))
  if (method == "correlated") {
    by_result <- survey::svyby(
      formula = count_formula,
      by = by_formula,
      design = full_design_svy,
      FUN = survey::svytotal,
      covmat = TRUE
    )
    contrast_vec <- setNames(rep(1, nrow(by_result)), rownames(vcov(by_result)))
    lake_contrast <- survey::svycontrast(by_result, list(lake_total = contrast_vec))
    list(
      estimate = as.numeric(coef(lake_contrast)),
      se = as.numeric(survey::SE(lake_contrast))
    )
  } else {
    # Cochran 5.2 — documented approximation for independent section designs
    by_result_ind <- survey::svyby(
      formula = count_formula,
      by = by_formula,
      design = full_design_svy,
      FUN = survey::svytotal,
      covmat = FALSE
    )
    section_ests <- as.numeric(coef(by_result_ind))
    section_ses <- as.numeric(survey::SE(by_result_ind))
    list(
      estimate = sum(section_ests),
      se = sqrt(sum(section_ses^2))
    )
  }
}

#' Screen resolved by= names for columns that cannot be grouping variables
#'
#' Internal helper for [resolve_species_by()]. Two kinds of column reach a `by=`
#' selection without being a domain the user defined:
#'
#' * **Columns the package derived**, which `add_interviews()` writes into the
#'   interviews itself. A wildcard selector such as `everything()` means every
#'   column the user brought, so these are dropped silently; asking for one
#'   specifically is refused, because silently returning something other than
#'   what was asked for is worse than an error.
#'
#'   The two are told apart by re-resolving the selector against the same frame
#'   with the derived columns removed: **if that leaves nothing to select, the
#'   selector was asking for them.** So `starts_with(".")` is a refusal on a
#'   design whose only dot-named column is derived, and a silent drop on one
#'   that also has a user column such as `.se_expansion` -- in the second case
#'   the selector still has something of the user's to return, which is what a
#'   pattern asks for.
#' * **The interview key**, whatever column `add_catch()`, `add_lengths()` or
#'   `add_ages()` was told holds the interview id. It is unique per row by
#'   construction, so every group holds one interview, every group rate has
#'   `n = 1`, and no within-group variance exists to estimate (GH #293).
#'
#' Both tests are **structural** -- they ask what the design registered, never
#' what a name looks like or what values happen to hold.
#'
#' A leading `.` is NOT the test for a derived column. GH #259 pins a user
#' column literally named `.se_expansion` as a working grouping variable, and a
#' `^\.` pattern silently swallowed it. `.trip_duration_hrs` shows the reverse
#' trap: `design$trip_duration_col` names it only when the package computed the
#' duration, and otherwise points at the user's own column, which must stay
#' groupable. So the derived set is read from the design, one field at a time.
#'
#' Uniqueness is likewise decided from the registered id column, not by testing
#' whether values are distinct: on a short survey a real grouping column such as
#' `date` can be unique per row without being a key.
#'
#' @param design A creel_design object.
#'
#' @return Character vector of the interview columns this design derived.
#'
#' @keywords internal
#' @noRd
derived_interview_cols <- function(design) {
  # angler_effort_col is always ".angler_effort" and always written by
  # add_interviews(), so there is nothing to distinguish.
  cols <- design[["angler_effort_col"]]
  # A path that builds its own interview frame records what it put there, for
  # the same reason the fields below are read one at a time: only the code that
  # wrote a column knows it is derived. `estimate_release_rate()` swaps
  # angler_effort_col to its own column, which would otherwise make the
  # ORIGINAL .angler_effort -- still sitting in the frame -- look like user
  # data (GH #312).
  cols <- c(cols, design[["derived_frame_cols"]])
  # trip_duration_col is different: it names a column add_interviews() computed
  # only when it computed one, and otherwise the caller's own. The design
  # records which, because the NAME cannot answer it -- a caller may supply a
  # column literally called ".trip_duration_hrs".
  if (isTRUE(design[["trip_duration_derived"]])) {
    cols <- c(cols, design[["trip_duration_col"]])
  }
  unique(cols[!vapply(cols, is.null, logical(1))])
}

#' Refuse or drop the by= names that cannot be grouping variables
#'
#' The screen itself; [derived_interview_cols()] above supplies the set it
#' works from. See that block for why both tests are structural.
#'
#' @param vars Character vector of names already resolved from `by_quo`.
#' @param by_quo The quosure that produced them, re-resolved to tell a wildcard
#'   match from an explicit one.
#' @param data The frame `vars` was resolved against.
#' @param design A creel_design object.
#' @param extra_key_cols Additional column names to treat as an interview key.
#'   A caller resolving `by=` against an attached frame rather than against the
#'   interviews passes that frame's own join key here: the design records the
#'   INTERVIEW-side name, and `add_lengths(length_uid = , interview_uid = )`
#'   lets the two differ, so the frame-local name is invisible to the check
#'   below (GH #312 review).
#' @param error_call Environment used for error reporting.
#'
#' @return `vars` with derived columns removed.
#'
#' @keywords internal
#' @noRd
screen_by_vars <- function(vars, by_quo, data, design, extra_key_cols = character(0),
                           error_call = rlang::caller_env()) {
  derived_cols <- derived_interview_cols(design)
  derived <- intersect(derived_cols, vars)
  if (length(derived) > 0L) {
    # Re-resolve against the same frame minus the derived columns. If the
    # selector still resolves, it never asked for them by name and the wildcard
    # simply swept them up; if it fails, the user named one.
    reduced <- data[, setdiff(names(data), derived_cols), drop = FALSE]
    still_resolves <- tryCatch(
      {
        tidyselect::eval_select(
          by_quo,
          data = reduced,
          allow_rename = FALSE,
          allow_empty = FALSE
        )
        TRUE
      },
      error = function(e) FALSE
    )
    if (!still_resolves) {
      creel_abort(
        c(
          "{.arg by} names {cli::qty(length(derived))}{?a column/columns} the package derived: {.field {derived}}.",
          "x" = "{cli::qty(length(derived))}{?It is/They are} computed by {.fn add_interviews}, not data you supplied.",
          "i" = "Group by a column from your own interviews instead."
        ),
        class = "creel_error_derived_col_in_by",
        call = error_call
      )
    }
    vars <- setdiff(vars, derived)
  }

  # add_catch(), add_lengths() and add_ages() each register the interviews' id
  # column; any one of them naming it is enough to know it is a key.
  key_col <- unique(c(
    unlist(design[c(
      "catch_interview_uid_col",
      "lengths_interview_uid_col",
      "ages_interview_uid_col"
    )]),
    extra_key_cols
  ))
  key_col <- intersect(key_col, vars)
  if (length(key_col) > 0L) {
    creel_abort(
      c(
        "{.arg by} names the interview key {.field {key_col}}.",
        "x" = "It holds one value per interview, so every group would be a single
               interview and no within-group variance could be estimated.",
        "i" = "Group by a column that repeats across interviews, such as
               {.field {design$strata_cols}} or a trip attribute."
      ),
      class = "creel_error_key_in_by",
      call = error_call
    )
  }

  vars
}

#' Resolve by= selector across both interviews and catch (species) data
#'
#' Internal helper: splits a by= quosure into interview-level variables and the
#' species variable (from design$catch). Returns a named list so callers know
#' whether to route to species-level estimation.
#'
#' @param by_quo A quosure from enquo(by)
#' @param design A creel_design object
#'
#' @return Named list with:
#'   \item{all_vars}{character vector of all resolved variable names}
#'   \item{species_var}{character(1) or NULL -- the catch species column name}
#'   \item{interview_vars}{character vector of non-species variables}
#'
#' @keywords internal
#' @noRd
resolve_species_by <- function(by_quo, design) {
  # If no catch data, cannot have species -- resolve normally against interviews
  if (is.null(design[["catch"]])) {
    if (rlang::quo_is_null(by_quo)) {
      return(list(all_vars = NULL, species_var = NULL, interview_vars = NULL))
    }
    by_cols <- tidyselect::eval_select(
      by_quo,
      data = design$interviews,
      allow_rename = FALSE,
      allow_empty = FALSE,
      error_call = rlang::caller_env()
    )
    kept <- screen_by_vars(
      names(by_cols), by_quo, design$interviews, design,
      error_call = rlang::caller_env()
    )
    return(list(
      all_vars = kept,
      species_var = NULL,
      interview_vars = kept
    ))
  }

  if (rlang::quo_is_null(by_quo)) {
    return(list(all_vars = NULL, species_var = NULL, interview_vars = NULL))
  }

  # Build prototype data frame: interviews columns + species column
  # This allows eval_select to resolve species names without error
  species_col_name <- design$catch_species_col
  prototype <- design$interviews[0L, , drop = FALSE]
  prototype[[species_col_name]] <- character(0L)

  by_cols <- tidyselect::eval_select(
    by_quo,
    data = prototype,
    allow_rename = FALSE,
    allow_empty = FALSE,
    error_call = rlang::caller_env()
  )
  all_vars <- screen_by_vars(
    names(by_cols), by_quo, prototype, design,
    error_call = rlang::caller_env()
  )

  # Split: species_var vs interview_vars
  species_var <- if (species_col_name %in% all_vars) species_col_name else NULL
  interview_vars <- setdiff(all_vars, species_col_name)
  if (length(interview_vars) == 0L) {
    interview_vars <- NULL
  }

  list(
    all_vars = all_vars,
    species_var = species_var,
    interview_vars = interview_vars
  )
}

#' Resolve one species' reported counts, per interview
#'
#' The single place the `add_catch()` catch-type model is applied. That model is
#' documented per SPECIES-INTERVIEW pair: a `"caught"` row is the pair's total
#' and is optional, and when it is absent the pair's catch is
#' `harvested + released`. CATCH-04 enforces `caught >= harvested + released`
#' for each pair, so the pair is the unit the rule is written in.
#'
#' Deciding the fallback once per species instead -- "does a caught row exist
#' anywhere in this table?" -- read every pair holding only sub-type rows as a
#' catch of ZERO as soon as any one pair recorded a caught row. On the package's
#' own example data that made reported harvest exceed reported catch for all
#' three species, which CATCH-04 forbids per row (GH #318). An absent
#' `"caught"` row is an instruction to derive, not a zero.
#'
#' A pair with no rows of any kind IS a zero, and is deliberately left to the
#' caller's zero-fill: `add_catch()` documents that an angler who caught none of
#' a species need not appear in the table at all. The two absences are different
#' and only one of them means zero.
#'
#' @param catch_df The design's catch table.
#' @param species_val The species to resolve.
#' @param catch_type_val One of "caught", "harvested", "released".
#' @param uid_col,species_col,type_col,count_col Column names in `catch_df`.
#'
#' @return data.frame with columns `uid` and `count`, one row per interview that
#'   recorded this species, or a zero-row frame.
#'
#' @keywords internal
#' @noRd
species_counts_per_interview <- function(catch_df, species_val, catch_type_val,
                                         uid_col, species_col, type_col, count_col) {
  # Compared as character on both sides. The catch table and whichever frame
  # names the species are attached separately, so factors with different level
  # sets are easy to end up with -- and `Ops.factor` does not return NA there,
  # it errors outright with "level sets of factors are different".
  rows <- catch_df[
    as.character(catch_df[[species_col]]) == as.character(species_val), ,
    drop = FALSE
  ]

  sum_by_uid <- function(df) {
    if (nrow(df) == 0L) {
      return(data.frame(uid = df[[uid_col]], count = numeric(0)))
    }
    agg <- stats::aggregate(df[[count_col]], by = list(uid = df[[uid_col]]), FUN = sum)
    names(agg) <- c("uid", "count")
    agg
  }

  if (!identical(catch_type_val, "caught")) {
    # "harvested" and "released" are recorded types. Nothing to derive: a pair
    # with no row of that type harvested or released none.
    return(sum_by_uid(rows[rows[[type_col]] == catch_type_val, , drop = FALSE]))
  }

  caught <- sum_by_uid(rows[rows[[type_col]] == "caught", , drop = FALSE])
  derived <- sum_by_uid(
    rows[rows[[type_col]] %in% c("harvested", "released"), , drop = FALSE]
  )
  # Per pair, not per table. A pair that recorded its own caught row keeps it;
  # only the pairs WITHOUT one fall back to harvested + released.
  derived <- derived[!as.character(derived$uid) %in% as.character(caught$uid), , drop = FALSE]

  # Sorted before returning. The caller merges this onto the interviews and uses
  # the merged frame's row order to rebuild a survey design, so the order has to
  # depend on the uid alone -- not on how many pairs happened to record a caught
  # row, which is what an unsorted rbind() would leak into it.
  out <- rbind(caught, derived)
  out[order(out$uid), , drop = FALSE]
}

#' Build per-species interview data for species-level estimation
#'
#' Joins design$catch (filtered to a specific catch_type) to design$interviews
#' for a single species. Every interview appears in the result; interviews that
#' did not catch this species receive count = 0. This zero-fill is statistically
#' required so the effort denominator includes all interviews.
#'
#' @param design A creel_design object with catch data attached
#' @param species_val Character(1). The species value to filter on.
#' @param catch_type_val Character(1). One of "caught", "harvested", "released".
#'
#' @return data.frame with all columns from design$interviews plus a
#'   ".species_count" column (integer, 0-filled). The interview FK column
#'   is used for matching.
#'
#' @keywords internal
#' @noRd
make_species_catch_for_interviews <- function(design, species_val, catch_type_val) {
  # nolint: object_length_linter
  catch_df <- design[["catch"]]
  interviews <- design$interviews
  refuse_reserved_join_columns(interviews, ".species_count", "interviews")

  uid_col <- design$catch_interview_uid_col
  species_col <- design$catch_species_col
  count_col <- design$catch_count_col
  type_col <- design$catch_type_col

  # Filter catch to this species + catch_type, applying the `add_catch()` model
  # per species-interview pair. The pair-level rule lives in one place; see
  # species_counts_per_interview() for why the unit matters (GH #318).
  agg <- species_counts_per_interview(
    catch_df, species_val, catch_type_val,
    uid_col = uid_col, species_col = species_col,
    type_col = type_col, count_col = count_col
  )
  names(agg) <- c(uid_col, ".species_count")

  # Left-join to interviews (all interviews appear, 0 for missing)
  result <- merge(
    interviews,
    agg,
    by = uid_col,
    all.x = TRUE,
    sort = FALSE
  )
  result$.species_count[is.na(result$.species_count)] <- 0L

  result
}

#' Build per-interview release count data
#'
#' Aggregates design$catch (released rows) to one row per interview.
#' Zero-fills interviews with no releases.
#'
#' @param design A creel_design object with catch data attached
#' @param species Character(1) or NULL. If non-NULL, filter to this species only.
#'
#' @return data.frame: all design$interviews rows + ".release_count" column
#'
#' @keywords internal
#' @noRd
estimate_release_build_data <- function(design, species = NULL) {
  refuse_reserved_join_columns(design$interviews, ".release_count", "interviews")
  catch_df <- design[["catch"]]
  uid_col <- design$catch_interview_uid_col
  count_col <- design$catch_count_col
  type_col <- design$catch_type_col
  species_col <- design$catch_species_col

  # Filter to released rows (and optionally to a species)
  released <- catch_df[catch_df[[type_col]] == "released", , drop = FALSE]
  if (!is.null(species)) {
    released <- released[released[[species_col]] == species, , drop = FALSE]
  }

  # Aggregate count per interview
  if (nrow(released) > 0L) {
    agg <- stats::aggregate(
      released[[count_col]],
      by = list(uid = released[[uid_col]]),
      FUN = sum
    )
    names(agg) <- c(uid_col, ".release_count")
  } else {
    agg <- data.frame(
      stats::setNames(list(integer(0L), integer(0L)), c(uid_col, ".release_count"))
    )
  }

  # Left-join to all interviews
  result <- merge(design$interviews, agg, by = uid_col, all.x = TRUE, sort = FALSE)
  result$.release_count[is.na(result$.release_count)] <- 0L
  result
}

# Internal estimation functions ----

#' Compute within-day variance contribution (Rasmussen 1998)
#'
#' Adds the within-day (sub-PSU) variance component to the between-day survey
#' variance. Called from estimate_effort_total() and estimate_effort_grouped()
#' when design$within_day_var is non-NULL.
#'
#' Formula (per stratum s):
#'   S2_within_s  = sum(SS_d) / (n_s * (K_bar_s - 1))
#'   V_within_s   = (N_s / K_bar_s) * S2_within_s
#'
#' where:
#'   n_s    = sampled days in stratum s
#'   N_s    = total available days in stratum s (from design$calendar)
#'   K_bar_s = mean counts per day in stratum s
#'   SS_d   = within-day sum of squared deviations for day d
#'
#' Source: Rasmussen, P.W., Staggs, M.D., Beard, T.D., and Newman, S.P. 1998.
#' Transactions of the American Fisheries Society 127(3):469-480.
#'
#' @param design A creel_design object with design$within_day_var populated
#' @param by_vars Character vector of grouping column names, or NULL for total
#'
#' @return Named numeric vector of within-day variance contributions (in total
#'   scale, matching svytotal() output). Names match group combinations when
#'   by_vars is not NULL. Returns 0 (or named zeros) when K_bar <= 1.
#'
#' @keywords internal
#' @noRd
#' Variance contributed by an estimated party-size multiplier
#'
#' A mean party size taken from interviews multiplies the boat component of
#' every count, so its sampling error is one error applied many times rather
#' than fresh noise per count. It does not average away as counts accumulate,
#' which is what separates it from the between- and within-day components.
#'
#' For a multiplier `p` with standard error `se_p` acting on an expanded basis
#' total `T`, the contribution is `(T * se_p)^2`. Rows sharing an
#' `expansion_group` share one estimate of `p`, so their bases are summed by
#' `svyby()` before being squared -- perfect correlation. Separate groups come
#' from disjoint interview subsets, so their variances add instead.
#'
#' Returns `NULL`, never `0`, when the design carries no party-size standard
#' error. Callers use that to tell an omitted component from one that was
#' propagated and came out small, which is the distinction the whole component
#' exists to preserve (GH #121).
#'
#' @param design A creel_design with counts attached
#' @param svy_design The survey design the estimate itself was computed on, so
#'   the basis total is expanded on exactly the same weights and target
#' @param by_vars Character vector of grouping columns, or NULL
#'
#' @return `NULL` when absent; otherwise a single variance when `by_vars` is
#'   NULL, or a named vector of variances keyed by group
#'
#' @keywords internal
#' @noRd
compute_expansion_var_contribution <- function(design, svy_design, by_vars = NULL) { # nolint: object_length_linter
  spec <- design$expansion
  if (is.null(spec)) {
    return(NULL)
  }

  counts_data <- design$counts
  basis_col <- spec$basis_col
  se_col <- spec$se_col
  group_col <- spec$group_col

  # One standard error per group; constancy within a PSU was enforced at attach
  # time, and a group never spans two different estimates by construction.
  se_by_group <- tapply(counts_data[[se_col]], counts_data[[group_col]], function(x) x[[1L]])

  totals <- wrap_survey_call(survey::svyby( # nolint: object_usage_linter
    formula = stats::reformulate(basis_col),
    by = stats::reformulate(c(by_vars, group_col)),
    design = svy_design,
    FUN = survey::svytotal,
    keep.names = FALSE
  ))

  # By position: `x[""]` is NA, and a party-size group may be labelled ""
  # (GH #614).
  se_vec <- as.numeric(se_by_group[match(as.character(totals[[group_col]]), names(se_by_group))])

  # NA standard errors propagate deliberately: a multiplier whose uncertainty
  # could not be estimated yields an unknown total SE, not a smaller one.
  #
  # `per_group` is the per-(part, group) term before squaring. Summing its
  # squares is the whole answer whenever each group sits inside one part, but
  # when a group straddles parts the combination needs the group index kept:
  # one estimate's error is common to every part it covers, so those terms add
  # before squaring, while different groups add as variances. Squaring here and
  # summing left `add_expansion_covariance()` with nothing to combine, which is
  # what forced `NA` on the "partial" geometry (GH #150).
  #
  # A part whose expanded-boat total is a known zero -- bank rows from
  # derive_angler_count(by_type = TRUE), or a domain with no boats -- did not
  # use the multiplier at all, so its term is exactly 0 even when the
  # multiplier's SE is unknown (0 * NA would make bank effort's SE unknown
  # because of a boat party size it never touched; GH #562).
  basis_total <- as.numeric(totals[[basis_col]])
  per_group <- ifelse(!is.na(basis_total) & basis_total == 0, 0, basis_total * se_vec)
  contrib <- per_group^2
  group_labels <- as.character(totals[[group_col]])

  if (is.null(by_vars)) {
    out <- sum(contrib)
    attr(out, "decomposition") <- list(stats::setNames(per_group, group_labels))
    return(out)
  }

  # The same key the consumer reads these names back with. An unknown group
  # keyed as NA_character_ here does not match the consumer's sentinel, so it
  # reads as ABSENT and a real expansion component is zeroed -- the very
  # absent-vs-unknown confusion this issue is about (GH #317). The separator
  # was already a unit separator; only the missing-value handling moves.
  group_keys <- group_key(totals, by_vars) # nolint: object_usage_linter
  out <- vapply(split(contrib, group_keys), sum, numeric(1L))
  # Keyed exactly like `out`, so every call site that subsets the scalar
  # component by part key can subset the decomposition with the same keys.
  # By position, not `[names(out)]`: a list indexed by the name "" returns
  # NULL (GH #614).
  decomposition <- lapply(
    split(seq_along(per_group), group_keys),
    function(i) stats::setNames(per_group[i], group_labels[i])
  )
  attr(out, "decomposition") <- decomposition[match(names(out), names(decomposition))]
  out
}


#' Encode a stratum key for matching expansion components to strata
#'
#' Internal helper. The per-stratum expansion standard errors are attached to
#' one table and read back against another, so both sides have to encode the key
#' the same way. Owning that in one function is the point: a key written one way
#' and read another is how GH #133 attributed each stratum's standard error to a
#' different stratum.
#'
#' @param data A data frame holding the stratum columns
#' @param strata_cols Character vector of stratum column names
#'
#' @return Character vector, one key per row
#'
#' @keywords internal
#' @noRd
expansion_stratum_key <- function(data, strata_cols) {
  # Delegates rather than pasting. This built its own key with `paste()`, which
  # renders a missing value as the literal string "NA" -- so an unknown stratum
  # and a stratum genuinely labelled "NA" received the same key and had their
  # expansion components pooled, with the total still looking right (GH #321,
  # the collision GH #248 already cost this package once). `group_key()` is the
  # package's one answer to that question; a second private copy of the rule is
  # how the two drift apart (GH #320).
  group_key(data, strata_cols)
}


#' Key an effort result's expansion components by stratum
#'
#' Internal helper. `estimate_effort_grouped()` returns `se_expansion` as a bare
#' vector aligned to its own rows. The totals merge effort against rates, which
#' does not preserve that order, so the components have to be addressed by key
#' before they travel.
#'
#' @param effort_result A `creel_estimates` object from the effort estimators
#' @param strata_cols Character vector of stratum column names
#'
#' @return Named numeric vector, or `NULL` when no component was propagated
#'
#' @keywords internal
#' @noRd
named_expansion_se <- function(effort_result, strata_cols) {
  se_exp <- effort_result$se_expansion
  if (is.null(se_exp) || length(strata_cols) == 0L) {
    return(NULL)
  }
  stats::setNames(
    as.numeric(se_exp),
    expansion_stratum_key(effort_result$estimates, strata_cols)
  )
}


#' Key an effort result's expansion decomposition by stratum
#'
#' Internal helper. The companion to [named_expansion_se()] for the per-group
#' decomposition, keyed identically so the two can be subset with the same keys
#' at every call site. A list rather than a vector because each stratum carries
#' one entry per party-size group present in it (GH #150).
#'
#' @param effort_result A `creel_estimates` object from the effort estimators
#' @param strata_cols Character vector of stratum column names
#'
#' @return Named list of named numeric vectors, or `NULL` when no decomposition
#'   was propagated
#'
#' @keywords internal
#' @noRd
named_expansion_decomposition <- function(effort_result, strata_cols) {
  decomp <- effort_result$expansion_decomposition
  if (is.null(decomp) || length(strata_cols) == 0L) {
    return(NULL)
  }
  stats::setNames(
    decomp,
    expansion_stratum_key(effort_result$estimates, strata_cols)
  )
}


#' The party-size term a stratified total carries, as a standard error
#'
#' Internal helper. The same quantity `add_expansion_covariance()` folds into the
#' variance, expressed as a standard error so it can be reported on the object.
#' Deriving both from one function is the point: GH #134 was a totals object
#' whose `se` provably contained the term while its `se_expansion` said the
#' component had never been propagated, and a separately computed number would
#' be free to drift the same way again.
#'
#' @inheritParams add_expansion_covariance
#'
#' @return Numeric standard error, `NA_real_` when the structure cannot support
#'   a combination, or `NULL` when no component applies
#'
#' @keywords internal
#' @noRd
expansion_total_se <- function(rate, expansion_se, structure, decomposition = NULL) {
  if (is.null(expansion_se) || is.null(structure)) {
    return(NULL)
  }
  contrib <- as.numeric(rate) * as.numeric(expansion_se)
  if (identical(structure, "partial")) {
    # Reported only when the variance it belongs to was itself computable, so
    # the component and the `se` carrying it stay the same quantity (GH #134).
    exact <- exact_expansion_var(rate, decomposition) # nolint: object_usage_linter
    return(if (is.null(exact)) NA_real_ else sqrt(exact))
  }
  switch(structure,
    nested = sqrt(sum(contrib^2)),
    shared = abs(sum(contrib)),
    NA_real_
  )
}


#' The exact party-size variance of a summed total
#'
#' Internal helper. A group is one estimated multiplier, so its error is a
#' single random quantity common to every part it covers: those contributions
#' add before squaring. Different groups come from disjoint interview subsets,
#' so they add as variances. That is
#' `Var = sum_g (sum_p rate_p * basis_{g,p} * se_g)^2`, and both named
#' geometries fall out of it -- `"nested"` puts each group in one part, so the
#' inner sum has one term and the whole expression collapses to the quadrature
#' already inside `pv`; `"shared"` puts one group across every part, so it
#' collapses to `sum(contrib)^2`. Only `"partial"` needs the general form, and
#' only it calls this (GH #150).
#'
#' The two named branches deliberately keep their own arithmetic rather than
#' routing through here. They are already exact, and re-deriving them would
#' change their floating-point results for no gain.
#'
#' @param rate Per-part rate estimates
#' @param decomposition Per-part list of per-group contributions before
#'   squaring, aligned to `rate`
#'
#' @return The exact variance, or `NULL` when the decomposition cannot support
#'   the combination and the caller must fall back
#'
#' @keywords internal
#' @noRd
exact_expansion_var <- function(rate, decomposition) {
  group_totals <- combine_section_decompositions(rate, decomposition) # nolint: object_usage_linter
  if (is.null(group_totals)) {
    return(NULL)
  }
  sum(group_totals^2)
}


#' Sum per-part expansion contributions within group across the parts
#'
#' Internal helper. The inner sum of
#' `Var = sum_g (sum_p rate_p * basis_{g,p} * se_g)^2` -- one entry per party-size
#' group, holding that group's total contribution across every part, still
#' before squaring.
#'
#' Factored out of [exact_expansion_var()] so the aggregated total and the
#' decomposition reported alongside it cannot describe different geometries.
#' Squaring and summing the result gives the exact variance, which is what makes
#' the same vector serve as the combined row's own decomposition: a downstream
#' combination over a wider partition needs the group index for exactly the
#' reason this one did (GH #150, GH #230).
#'
#' All three structures fall out of it. `"nested"` puts each group in one part,
#' so every entry is that part's lone contribution and the squared sum is the
#' quadrature; `"shared"` puts one group across every part, so there is a single
#' entry equal to `sum(contrib)`; `"partial"` is the general case.
#'
#' @param rate Per-part rate estimates, aligned to `decomposition`. Must be the
#'   same length -- a scalar recycles correctly in the arithmetic but fails the
#'   length check below, which would refuse a resolvable geometry.
#' @param decomposition Per-part list of per-group contributions before
#'   squaring, aligned to `rate`
#'
#' @return A named numeric vector of per-group totals, or `NULL` when the
#'   decomposition cannot support the combination and the caller must fall back
#'
#' @keywords internal
#' @noRd
combine_section_decompositions <- function(rate, decomposition) {
  if (is.null(decomposition) || length(decomposition) != length(rate)) {
    return(NULL)
  }
  if (any(vapply(decomposition, is.null, logical(1L)))) {
    return(NULL)
  }

  contrib_by_part <- Map(
    function(b, r) as.numeric(r) * b,
    decomposition,
    as.numeric(rate)
  )
  groups <- unique(unlist(lapply(contrib_by_part, names), use.names = FALSE))
  if (length(groups) == 0L) {
    return(NULL)
  }

  vapply(
    groups,
    function(g) {
      # A group absent from a part contributed no expanded boats there, so it
      # adds zero. A group present but holding NA has unknown uncertainty and
      # must stay NA. Testing membership rather than the value keeps the two
      # apart, the same rule the effort estimators apply per group.
      terms <- vapply(
        contrib_by_part,
        function(v) if (g %in% names(v)) as.numeric(v[[g]]) else 0,
        numeric(1L)
      )
      sum(terms)
    },
    numeric(1L)
  )
}


#' Add the covariance a shared party-size estimate induces between strata
#'
#' Internal helper. `sum(.var_sh)` treats strata as independent, which is what
#' the stratified total variance assumes (Pollock, Jones & Brown eq. 3.12-3.13)
#' and is true of the sampling error. It is not true of a multiplier estimated
#' once and applied to every stratum: that error is a component common to all of
#' them, and the covariance the sum omits is `2 * sum_{h<k} R_h R_k s_h s_k`.
#'
#' Adding it as a covariance rather than re-deriving the whole variance is
#' deliberate. Written this way the independent case cancels exactly -- the term
#' subtracted is the term already inside `pv` -- so only the case that is wrong
#' moves, and the Goodman cross term is left alone (GH #144).
#'
#' @param pv Summed per-stratum product variance
#' @param rate Per-stratum rate estimates, aligned to `expansion_se`
#' @param expansion_se Per-stratum expansion standard errors, or NULL
#' @param structure One of `"nested"`, `"shared"`, `"partial"`, or NULL
#' @param decomposition Per-part list of per-group contributions before
#'   squaring, aligned to `rate`, or `NULL` when it was not carried. Only the
#'   `"partial"` geometry needs it; the other two are exact without it.
#' @param partition,part Plural and singular nouns for the partition being
#'   summed over, used only in the `"partial"` warning so it names the geometry
#'   the caller actually has
#'
#' @return The corrected variance, or `NA_real_` when the structure cannot
#'   support a combination
#'
#' @keywords internal
#' @noRd
add_expansion_covariance <- function(
  pv,
  rate,
  expansion_se,
  structure,
  decomposition = NULL,
  partition = "strata",
  part = "stratum"
) {
  if (is.null(expansion_se) || is.null(structure)) {
    return(pv)
  }

  contrib <- as.numeric(rate) * as.numeric(expansion_se)

  if (identical(structure, "nested")) {
    # Already correct: the independent contributions inside `pv` are exactly the
    # ones this structure calls for. Returning `pv` untouched is what keeps the
    # independent case bit-for-bit unchanged.
    return(pv)
  }

  if (identical(structure, "partial")) {
    exact <- exact_expansion_var(rate, decomposition) # nolint: object_usage_linter
    if (!is.null(exact)) {
      # The decomposition makes the combination computable, so there is nothing
      # to refuse and nothing to assume (GH #150). Subtract the independent
      # terms already inside `pv` and add the exact ones back.
      return(pv - sum(contrib^2) + exact)
    }
    # Groups straddle the partition unevenly, so combining needs the
    # group-by-part decomposition that a per-part standard error no longer
    # carries. Quadrature would understate and the linear sum would overstate;
    # either would be a plausible number concealing a structural assumption.
    creel_warn(
      c(
        "Party-size expansion groups straddle {partition} unevenly.",
        "x" = "The standard error of the total cannot be combined from per-{part} components.",
        "i" = paste(
          "Estimate the party size within {partition}, or with one estimate for",
          "the whole design, so the contributions are either independent or",
          "shared throughout."
        )
      ),
      class = c("creel_warning_expansion_structure_unknown", "creel_warning")
    )
    return(NA_real_)
  }

  # structure == "shared": one estimate runs through every stratum, so the
  # contributions are perfectly correlated and add before squaring.
  pv - sum(contrib^2) + sum(contrib)^2
}


#' Combine per-section product variances into the lake-wide total
#'
#' Internal helper. `sum(se_h^2)` treats the sections as independent, which is
#' true of their sampling error but not of a party-size multiplier estimated
#' once and applied across them: that error is common to every section it
#' covers, so its contributions add before squaring (GH #145, the sections
#' counterpart of GH #144 on the strata).
#'
#' The three `estimate_total_*_sections()` twins build their frames by hand
#' rather than routing through `compute_stratum_product_sum()`, which is why
#' the strata correction never reached them. They share this helper so the
#' aggregation cannot drift apart across the three files again.
#'
#' The structure is classified against the *section* partition, not the strata.
#' Sections may cross-cut strata, so a group nested within strata can still
#' span sections.
#'
#' @param design A `creel_design` with sections registered
#' @param section_var Per-section product variances, one per present section
#' @param rate Per-section rate estimates (CPUE/HPUE/RPUE), aligned to
#'   `section_var`
#' @param expansion_se Per-section expansion standard errors from the effort
#'   estimates, aligned to `section_var`, or `NULL` when none was propagated
#' @param expansion_in_section_var Whether `section_var` already carries each
#'   section's expansion contribution as an independent term. `TRUE` for the
#'   product totals, whose per-section `se` folds it in before squaring.
#'   `FALSE` for the sectioned effort total (GH #230), whose base is the
#'   between-day and within-day components only, so the independent terms have
#'   to be added here before the covariance correction replaces them. The
#'   default leaves the product totals' arithmetic bit-for-bit unchanged.
#'
#' @return A list with `se` (the lake-wide standard error) and `component` (the
#'   party-size term that standard error carries, or `NULL`)
#'
#' @keywords internal
#' @noRd
combine_section_variances <- function(
  design,
  section_var,
  rate,
  expansion_se,
  decomposition = NULL,
  expansion_in_section_var = TRUE,
  effort_cross = NULL
) {
  structure <- expansion_group_structure(design, design[["section_col"]]) # nolint: object_usage_linter

  base_var <- sum(section_var)
  # Sections counted on the same days have correlated effort; their covariance
  # belongs in the lake variance alongside the per-section terms (GH #414).
  # Pairwise covariances estimated over different day overlaps need not form a
  # valid covariance matrix once there are three or more sections; then the lake
  # variance, or a section's share of it, can come out negative. Checked on the
  # whole matrix and reported as unknown -- never as a zero or a clamped share.
  cross_invalid <- FALSE
  if (!is.null(effort_cross)) {
    base_var <- base_var + sum(effort_cross)
    full <- diag(as.numeric(section_var), nrow = length(section_var)) + effort_cross
    # An unknown section variance leaves the lake variance unknown (NA through
    # the sum above); there is no matrix to check.
    if (length(full) > 0L && all(is.finite(full))) {
      eig <- eigen(full, symmetric = TRUE, only.values = TRUE)$values
      cross_invalid <- isTRUE(min(eig) < -1e-8 * max(abs(eig), 1))
    }
  }
  if (!expansion_in_section_var && !is.null(expansion_se)) {
    # `add_expansion_covariance()` reads `pv` as already holding the independent
    # contributions -- every branch either returns it untouched or subtracts
    # `sum(contrib^2)` before adding the correlated form back. Handing it a base
    # without them would make "nested" drop the component entirely and "shared"
    # subtract a term that was never there.
    base_var <- base_var + sum((as.numeric(rate) * as.numeric(expansion_se))^2)
  }

  pv <- add_expansion_covariance( # nolint: object_usage_linter
    pv = base_var,
    rate = rate,
    expansion_se = expansion_se,
    structure = structure,
    decomposition = decomposition,
    partition = "sections",
    part = "section"
  )

  # Pairwise covariances over different day overlaps need not form a valid
  # covariance matrix once there are three or more sections. A negative lake
  # variance is reported as unknown, never as a zero or a NaN (GH #414).
  if (cross_invalid || (!is.null(effort_cross) && isTRUE(pv < 0))) {
    creel_warn(
      c(
        "The sections' combined covariance is not a valid variance, so the lake-wide SE and the section shares' SEs are reported as NA.",
        "i" = "The sections' day samples overlap too unevenly to combine their covariances."
      ),
      class = c("creel_warning_section_covariance_invalid", "creel_warning")
    )
    pv <- NA_real_
  }

  list(
    se = sqrt(pv),
    # Derived from the same two inputs the variance used, so the reported
    # component is the one inside `se` rather than a parallel calculation free
    # to drift from it (GH #134).
    component = expansion_total_se(rate, expansion_se, structure, decomposition) # nolint: object_usage_linter
  )
}


#' Each section's effort covariance with the other sections, on the product scale
#'
#' Sections counted on the same days have correlated effort: a busy day is busy
#' everywhere. A sectioned catch, harvest or release total summed the
#' per-section product variances as if the sections were independent, and its
#' lake row understated its SE whenever they moved together (GH #414; empirical
#' SD 1.07 x the reported SE against ~0.95 for the sections themselves, and
#' 91.5% CI coverage, at a day correlation of 0.82).
#'
#' Each section's effort is estimated from its own sample of days, so this is
#' the covariance of two totals from overlapping samples. Per stratum,
#' `Cov(Y_A, Y_B) = r_AB * sqrt(V_A * V_B) * n_AB / sqrt(n_A * n_B)`:
#'
#' - `V_A` is section A's between-day count variance as its own design computes
#'   it, `(W_A^2 n_A - N_fpc) s_A^2`: its day weight `W_A` (`N_h / n_A` on an
#'   expanded target, 1 on sampled days), its own daily-count SD `s_A` over all
#'   its days, and `N_fpc = N_h` only where its design takes the
#'   finite-population correction (several counts per day on an expanded
#'   target), else 0;
#' - `r_AB` is the correlation of the daily counts on the `n_AB` days both
#'   sections were counted.
#'
#' Sections treated alike reduce to the overlapping-samples covariance
#' `(W_A W_B n_AB - N_fpc) r_AB s_A s_B`, and to `N_h^2 / n_h * s_AB` for
#' identical day samples. Because `|r| <= 1` and `n_AB <= sqrt(n_A n_B)`, the
#' covariance never exceeds what the two sections' own variances allow -- also
#' when only one of them takes the FPC, where a census section (`V = 0`)
#' covaries with nothing. Sections never counted on the same day add 0, the
#' independence the lake row assumed before. (A covariance from the shared days
#' alone, or from the full design treating sections as domains, can exceed
#' those bounds and gave negative lake variances; both were tried and rejected.)
#'
#' Each cell is weighted by `rate * effort / count`, which carries any
#' count-to-effort scaling (period length, party size, aerial calibration).
#' Strata are sampled independently, so only same-stratum cells covary. Rates
#' come from each section's own interviews and are treated as independent
#' across sections. Sections declared with `add_sections(shared_count_times =
#' TRUE)` add, per stratum, the within-day covariance of their counts
#' (`section_within_day_cross_covariance()`, shared with the effort lake row).
#' The formula is the linearisation form, added as-is on bootstrap and jackknife
#' designs too.
#'
#' @param design The full sectioned design.
#' @param target Effort target.
#' @param cells Named list, one entry per present section, each as returned by
#'   `stratum_cells()`.
#' @return The pairwise covariance matrix of the sections in `cells`, zero on
#'   the diagonal (the sections' own variances are added by the caller).
#'   `rowSums()` is each section's covariance with the rest; `sum()` is the
#'   cross term of the lake variance.
#' @keywords internal
#' @noRd
section_effort_cross_covariance <- function(design, target, cells) {
  secs <- names(cells)
  n <- length(secs)
  # Refused before the one-section shortcut, so a declaration the totals cannot
  # honour is refused whatever the number of sections, as effort refuses it.
  if (isTRUE(design$shared_count_times)) {
    check_shared_count_times(design)
  }
  if (n < 2L) {
    # One section has nothing to covary with: a structural zero, not a default.
    return(matrix(0, n, n, dimnames = list(secs, secs)))
  }
  section_col <- design[["section_col"]]
  strata_cols <- design$strata_cols %||% character(0)
  psu_col <- design$psu_col %||% design$date_col
  count_var <- resolve_count_col( # nolint: object_usage_linter
    counts = design$counts,
    excluded = c(design$date_col, strata_cols, psu_col, section_col),
    count_col = design$count_col
  )
  stratum_key <- function(df) section_stratum_key(df, strata_cols)

  # Per section and stratum: daily count sums, the section's own day weight,
  # the stratum population when the design takes the FPC, and the product-scale
  # weight. Strata are matched by position, never by name: a name lookup does
  # not match an empty-string stratum label.
  per_sec <- lapply(secs, function(sec) {
    sec_design <- suppressWarnings(rebuild_counts_survey(design, sec)) # nolint: object_usage_linter
    svy <- get_effort_target_design(sec_design, target) # nolint: object_usage_linter
    # Working values as local vectors, never as columns: a user's count column
    # may itself be called anything.
    rows <- svy$variables
    y <- rows[[count_var]]
    w <- stats::weights(svy)
    hk <- stratum_key(rows)
    psu <- as.character(rows[[psu_col]])
    popsize <- svy$fpc$popsize
    pop_row <- if (is.null(popsize)) rep(NA_real_, length(y)) else as.numeric(popsize[, 1L])
    daily <- stats::aggregate(y, list(h = hk, psu = psu), sum)
    names(daily)[3] <- "y"
    strata <- unique(hk)
    w_day <- vapply(strata, function(h) mean(w[hk == h]), numeric(1L))
    pop <- vapply(strata, function(h) mean(pop_row[hk == h]), numeric(1L))
    count_total <- vapply(strata, function(h) sum(w[hk == h] * y[hk == h]), numeric(1L))
    cl <- cells[[sec]]
    at <- match(strata, stratum_key(cl$strata))
    scale <- ifelse(!is.na(at) & count_total > 0, cl$rate[at] * cl$effort[at] / count_total, 0)
    list(daily = daily, strata = strata, w_day = w_day, pop = pop, scale = scale)
  })
  names(per_sec) <- secs

  # A section's between-day count variance in one stratum, as its own design
  # computes it. `no_fpc_population` is the sentinel get_effort_target_design()
  # writes for "no correction in this stratum", not a stratum size.
  between_var <- function(ps, i, y) {
    pop <- ps$pop[[i]]
    n_fpc <- if (is.finite(pop) && pop < no_fpc_population) pop else 0
    max(0, ps$w_day[[i]]^2 * length(y) - n_fpc) * stats::var(y)
  }

  # Sections declared to share their count times also share within-day error
  # (GH #403, #414): per stratum, each pair's within-day count covariance, from
  # the helper the effort lake row uses too, so the two lake rows cannot
  # disagree (GH #527).
  within <- list(strata = character(0), cov = list())
  if (isTRUE(design$shared_count_times)) {
    within <- section_within_day_cross_covariance(design, target, secs)
  }

  pair_cov <- function(a, b) {
    pa <- per_sec[[a]]
    pb <- per_sec[[b]]
    total <- 0
    for (h in intersect(pa$strata, pb$strata)) {
      ia <- match(h, pa$strata)
      ib <- match(h, pb$strata)
      cov_count <- 0
      iw <- match(h, within$strata)
      if (!is.na(iw)) {
        cov_count <- within$cov[[iw]][a, b]
      }
      da <- pa$daily[pa$daily$h == h, ]
      db <- pb$daily[pb$daily$h == h, ]
      shared <- intersect(da$psu, db$psu)
      ya <- da$y[match(shared, da$psu)]
      yb <- db$y[match(shared, db$psu)]
      # No spread on the shared days means no estimable correlation.
      if (length(shared) >= 2L && nrow(da) >= 2L && nrow(db) >= 2L &&
        stats::sd(ya) > 0 && stats::sd(yb) > 0) {
        cov_count <- cov_count + stats::cor(ya, yb) *
          sqrt(between_var(pa, ia, da$y) * between_var(pb, ib, db$y)) *
          length(shared) / sqrt(nrow(da) * nrow(db))
      }
      total <- total + pa$scale[[ia]] * pb$scale[[ib]] * cov_count
    }
    total
  }

  out <- matrix(0, n, n, dimnames = list(secs, secs))
  for (i in seq_len(n - 1L)) {
    for (j in (i + 1L):n) {
      out[i, j] <- out[j, i] <- pair_cov(secs[[i]], secs[[j]])
    }
  }
  out
}


#' Each pair of sections' within-day count covariance, per stratum
#'
#' Internal. Sections declared with `add_sections(shared_count_times = TRUE)`
#' were counted at the same drawn times, so their counts are high or low
#' together within a day as well as across days. This is the within-day term of
#' the lake variance that the sections' own components leave out; the effort
#' lake row (`shared_times_lake_se_within()`) and the product totals
#' (`section_effort_cross_covariance()`) both take it from here (GH #527).
#'
#' The caller refuses a declaration that cannot be honoured
#' (`check_shared_count_times()`) before calling.
#'
#' @param design A sectioned `creel_design` with counts and
#'   `within_day_counts` attached.
#' @param target Effort target, forwarded to the within-day variance.
#' @param secs Character vector of the present sections.
#' @return A list: `strata`, the stratum keys (`section_stratum_key()`), and
#'   `cov`, one matrix per stratum of the pairwise covariances, zero on the
#'   diagonal. Their units are those of `within_day_counts$.value` -- the
#'   counts after `add_counts()` multiplies them by the period length -- which
#'   are the units of each section's own `se_within` on its effort row, so the
#'   effort lake row adds them as they are. The product totals weight them by
#'   `rate * effort / count`. Emits `creel_message_within_day_independent` when
#'   some section-pair days could not be paired.
#' @keywords internal
#' @noRd
section_within_day_cross_covariance <- function(design, target, secs) {
  # Rasmussen's within-day variance is linear in the day sums of squares,
  # V_A = c_A * sum_d ss_Ad, with c_A fixed by the section's own sampled days,
  # mean counts per day and target. Per stratum the covariance is the same form
  # with cross-products, over the days on which the two sections pair:
  #   Cov_w = sum_d sqrt(c_Ad * c_Bd) * cp_d,
  # with c constant across days under the pooled form and day-specific under
  # the exact sampled-days form (GH #507).
  # Identical day samples give exactly Rasmussen's term with a cross-product for
  # the sum of squares; days the sections do not share, or share at different
  # occasions, add nothing; and by Cauchy-Schwarz the covariance never exceeds
  # sqrt(V_A * V_B). It is not read off a pooled within-day variance: pooled and
  # per-section variances divide by different numbers of sampled days whenever
  # the sections' days differ, and their difference is then no covariance.
  section_col <- design[["section_col"]]
  strata_cols <- design$strata_cols %||% character(0)
  psu_col <- design$psu_col %||% design$date_col
  n_unpaired <- 0L
  occ <- design$within_day_counts
  # Each occasion is placed in its stratum and day through the unit it belongs
  # to: the occasion table holds the unit key only, which need not include the
  # strata (`unit_cols`).
  unit_cols <- setdiff(names(occ), c(".count_time", ".value"))
  at_row <- match(group_key(occ, unit_cols), group_key(design$counts, unit_cols)) # nolint: object_usage_linter
  occ_h <- section_stratum_key(design$counts, strata_cols)[at_row]
  occ_day <- as.character(design$counts[[psu_col]])[at_row]
  occ_sec <- as.character(occ[[section_col]])
  occ_time <- as.character(occ$.count_time)
  pop <- stratum_population_days(design$calendar, strata_cols, design$date_col) # nolint: object_usage_linter
  pop_h <- section_stratum_key(pop, strata_cols)
  # One section's occasions on one day, ordered by time.
  day_counts <- function(sec, h, day) {
    i <- which(occ_h == h & occ_day == day & occ_sec == sec)
    list(time = occ_time[i][order(occ_time[i])], y = occ$.value[i][order(occ_time[i])])
  }
  # c_A: a section's within-day variance per unit of day sum of squares, as its
  # own row computes it. The formula is linear in the sums of squares, so it is
  # the formula at a single unit sum.
  # Taken per day: the formula weights each day by its own 1 / (k_d (k_d - 1))
  # on every target (GH #507, #405), so a single scale read off the first day
  # would misweight the others. A section-stratum with a one-count day has
  # every coefficient 0, as its own within-day term is.
  # The coefficients of one section in one stratum, one per day, built once
  # and reused for every paired day: rebuilding the day counts per call made
  # the work cubic in the number of sampled days.
  section_scales <- function(sec, h) {
    days <- unique(occ_day[occ_h == h & occ_sec == sec])
    k <- vapply(days, function(d) sum(occ_h == h & occ_day == d & occ_sec == sec), numeric(1L))
    n_avail <- pop$.N_avail[match(h, pop_h)]
    stats::setNames(vapply(seq_along(days), function(i) {
      rasmussen_within_var(replace(numeric(length(days)), i, 1), k, n_avail, target) # nolint: object_usage_linter
    }, numeric(1L)), days)
  }
  within_cov <- function(a, b, h) {
    in_h <- occ_h == h
    sa <- NULL
    sb <- NULL
    cp <- 0
    for (day in intersect(occ_day[in_h & occ_sec == a], occ_day[in_h & occ_sec == b])) {
      ca <- day_counts(a, h, day)
      cb <- day_counts(b, h, day)
      # Paired only at the same known occasions, each counted once. Otherwise
      # the day adds nothing, as two independent sections would.
      paired <- !anyNA(c(ca$time, cb$time)) && !anyDuplicated(ca$time) &&
        !anyDuplicated(cb$time) && identical(ca$time, cb$time)
      if (!paired) {
        n_unpaired <<- n_unpaired + 1L
        next
      }
      cp_d <- sum((ca$y - mean(ca$y)) * (cb$y - mean(cb$y)))
      if (cp_d != 0) {
        if (is.null(sa)) {
          sa <- section_scales(a, h)
          sb <- section_scales(b, h)
        }
        # match(), not [[: a day ID may be "" and [[ cannot look that name up.
        cp <- cp + sqrt(sa[match(day, names(sa))] * sb[match(day, names(sb))]) * cp_d
      }
    }
    cp
  }

  n <- length(secs)
  strata <- unique(occ_h[occ_sec %in% secs])
  cov <- lapply(strata, function(h) {
    m <- matrix(0, n, n, dimnames = list(secs, secs))
    for (i in seq_len(max(n - 1L, 0L))) {
      for (j in (i + 1L):n) {
        m[i, j] <- m[j, i] <- within_cov(secs[[i]], secs[[j]], h)
      }
    }
    m
  })
  if (n_unpaired > 0L) {
    creel_inform(
      c(
        "i" = "Within-day covariance: on {n_unpaired} section-pair day{?s} the sections \\
               were not counted at the same known occasions, so they cannot be paired.",
        "i" = "Those days add no within-day covariance to the lake total."
      ),
      class = c("creel_message_within_day_independent", "creel_message")
    )
  }
  list(strata = strata, cov = cov)
}

#' A stratum key for the cross-section covariances
#'
#' Internal. One definition, so the effort and within-day covariances match
#' their strata by the same key. `".all"` for an unstratified design.
#'
#' @param df A data frame holding `strata_cols`.
#' @param strata_cols Character vector of strata columns, possibly empty.
#' @return Character vector, one key per row of `df`.
#' @keywords internal
#' @noRd
section_stratum_key <- function(df, strata_cols) {
  if (length(strata_cols) == 0L) {
    return(rep(".all", nrow(df)))
  }
  do.call(paste, c(lapply(strata_cols, function(cl) as.character(df[[cl]])), sep = "\r"))
}


#' Per-stratum effort and rate, keyed by stratum
#'
#' The cells `section_effort_cross_covariance()` weights the effort covariance
#' by. The values are kept beside the strata table, never as columns in it, so
#' no stratum column name can collide with them.
#'
#' @param effort_df Per-stratum effort estimates.
#' @param rate_df Per-stratum rate estimates.
#' @param strata_cols Strata columns, possibly empty.
#' @return A list: `strata`, a data frame of `strata_cols` (one row, no columns
#'   when unstratified), and `effort` and `rate`, numeric, aligned with it.
#' @keywords internal
#' @noRd
stratum_cells <- function(effort_df, rate_df, strata_cols) {
  if (length(strata_cols) == 0L) {
    return(list(
      strata = data.frame(row.names = 1L),
      effort = effort_df$estimate[[1L]],
      rate = rate_df$estimate[[1L]]
    ))
  }
  e <- as.data.frame(effort_df)
  r <- as.data.frame(rate_df)
  key <- function(df) do.call(paste, c(lapply(strata_cols, function(cl) as.character(df[[cl]])), sep = "\r"))
  list(
    strata = e[, strata_cols, drop = FALSE],
    effort = e$estimate,
    rate = r$estimate[match(key(e), key(r))]
  )
}


#' Per-section covariance with the lake-wide sum
#'
#' Internal helper. Cross-section covariance in a sectioned product total comes
#' from one place: a party-size group estimated once and applied across more
#' than one section. That single error is common to every section the group
#' covers, so `Cov(T_h, T_k) = sum_g d_{h,g} * d_{k,g}`, where `d_{h,g}` is
#' section `h`'s contribution from group `g` before squaring -- the same
#' quantity [combine_section_decompositions()] sums across sections.
#'
#' The three structures are the same expression, not three rules. `"nested"`
#' puts each group in one section, so every cross term is zero; `"shared"` puts
#' one group across every section, so it collapses to `c_h * (sum(c) - c_h)`;
#' `"partial"` needs the general form. Written this way the covariance model is
#' provably the one inside [combine_section_variances()]: summing these cross
#' terms over the pairs reproduces its
#' `pv - sum(contrib^2) + sum(group_totals^2)` exactly.
#'
#' @param rate Per-section rate estimates
#' @param expansion_se Per-section expansion standard errors, or `NULL`
#' @param structure The expansion group structure over the section partition
#' @param decomposition Per-section list of per-group contributions
#' @param n Number of present sections, for the zero-covariance returns
#'
#' @return A numeric vector of `sum_{k != h} Cov(T_h, T_k)`, one per section,
#'   or `NA` where the decomposition cannot support the combination
#'
#' @keywords internal
#' @noRd
section_cross_covariance <- function(
  rate,
  expansion_se,
  structure,
  decomposition,
  n
) {
  # No expansion component means nothing is shared across sections, so their
  # only common error is absent and the sections are independent.
  if (is.null(expansion_se) || is.null(structure)) {
    return(rep(0, n))
  }
  if (identical(structure, "nested")) {
    return(rep(0, n))
  }

  contrib <- as.numeric(rate) * as.numeric(expansion_se)
  if (identical(structure, "shared")) {
    return(contrib * (sum(contrib) - contrib))
  }

  # "partial": the general per-group form. A NULL here means the geometry is
  # unresolvable, and the lake variance this pairs with is NA for the same
  # reason -- the proportion must not report an error the total cannot.
  group_totals <- combine_section_decompositions(rate, decomposition) # nolint: object_usage_linter
  if (is.null(group_totals)) {
    return(rep(NA_real_, n))
  }
  contrib_by_section <- Map(
    function(b, r) as.numeric(r) * b,
    decomposition,
    as.numeric(rate)
  )
  vapply(
    contrib_by_section,
    function(v) {
      # A group absent from this section contributed nothing here, so it drops
      # out of its own cross terms; subtracting the section's own contribution
      # removes the diagonal that belongs to the variance, not the covariance.
      own <- as.numeric(v)
      sum(own * (as.numeric(group_totals[names(v)]) - own))
    },
    numeric(1L)
  )
}


#' Standard error of a section's share of the lake-wide product total
#'
#' Internal helper. `prop_h = T_h / sum_k T_k` is a ratio whose numerator is one
#' of the terms of its own denominator, and whose numerator and denominator are
#' each products of two estimated quantities from different designs -- effort
#' from the counts, rate from the interviews. There is no single survey design
#' to hand `svyratio()`, which is why the sectioned effort path's fix (GH #231)
#' does not port here and the error is derived instead (GH #243).
#'
#' The delta method on `p_h = T_h / S` linearises to `(T_h - p_h * S) / S`, so
#'
#' `Var(p_h) = [ Var(T_h) - 2 * p_h * Cov(T_h, S) + p_h^2 * Var(S) ] / S^2`
#'
#' with `Cov(T_h, S) = Var(T_h) + sum_{k != h} Cov(T_h, T_k)`. Both the
#' denominator variance and the cross terms come from the same call that builds
#' the lake row's own standard error, so the reported error belongs to the
#' number beside it rather than to a parallel derivation free to drift from it
#' (GH #134).
#'
#' Dropping the numerator-in-denominator correlation would break the two-section
#' identity: with two sections the shares sum to 1, so one is a linear function
#' of the other and their standard errors must come out equal.
#'
#' @param section_est Per-section product totals, present sections only
#' @param section_var Per-section product variances, aligned to `section_est`
#' @param lake_var The lake-wide variance the sections combine to, from
#'   [combine_section_variances()]
#' @param cross Per-section `sum_{k != h} Cov(T_h, T_k)`, from
#'   [section_cross_covariance()]
#'
#' @return A numeric vector of standard errors, aligned to `section_est`
#'
#' @keywords internal
#' @noRd
section_prop_of_lake_se <- function(
  section_est,
  section_var,
  lake_var,
  cross
) {
  n <- length(section_est)
  lake_est <- sum(section_est)
  if (!isTRUE(is.finite(lake_est)) || lake_est == 0) {
    return(rep(NA_real_, n))
  }

  prop <- section_est / lake_est
  cov_hs <- section_var + cross
  var_p <- (section_var - 2 * prop * cov_hs + prop^2 * lake_var) / lake_est^2

  # `p_h = T_h / S` is a variance of a linear combination, so it cannot be
  # negative under a valid covariance model; a negative of floating-point size
  # is cancellation, and a single section is the clean case: its share is
  # exactly 1 and the three terms cancel to zero on their own. A materially
  # negative one means the covariances do not form a valid matrix -- pairwise
  # effort covariances over uneven day overlaps, with or without a shared
  # party-size term (GH #414) -- and is reported as unknown, never clamped to a
  # zero that would read as certainty.
  scale <- pmax(abs(section_var), abs(2 * prop * cov_hs), abs(prop^2 * lake_var)) / lake_est^2
  invalid <- !is.na(var_p) & var_p < -1e-8 * scale
  if (any(invalid)) {
    creel_warn(
      c(
        "A section's share of the lake total has no valid variance, so its SE is reported as NA.",
        "i" = "The sections' covariances do not form a valid covariance matrix."
      ),
      class = c("creel_warning_section_covariance_invalid", "creel_warning")
    )
    var_p[invalid] <- NA_real_
  }
  sqrt(pmax(0, var_p))
}


#' Flatten per-section expansion decompositions into one aligned list
#'
#' Internal helper. The counterpart of [section_expansion_vector()] for the
#' per-group decomposition. A section that produced no decomposition yields
#' `NULL`, which propagates: a combination missing one section's groups cannot
#' be completed and must fall back rather than treat the gap as empty
#' (GH #150).
#'
#' @param sec_decomposition A list of per-section decompositions, one element
#'   per registered section, `NULL` where the section produced none
#'
#' @return A list aligned to `sec_decomposition`, or `NULL` when no section
#'   carried one
#'
#' @keywords internal
#' @noRd
section_decomposition_list <- function(sec_decomposition) {
  if (all(vapply(sec_decomposition, is.null, logical(1L)))) {
    return(NULL)
  }
  lapply(
    sec_decomposition,
    function(x) if (is.null(x)) NULL else x[[1L]]
  )
}


#' Flatten per-section expansion components into one aligned vector
#'
#' Internal helper. The section loops collect `se_expansion` per section, which
#' is `NULL` for every section when the design carries no expansion and a
#' number for every section when it does. Collapsing that to a bare vector
#' keeps the two states apart: `NULL` back means the component does not apply,
#' whereas `NA` inside the vector means it applies but could not be estimated.
#' A vector of zeros would say neither.
#'
#' @param sec_expansion_se A list of per-section `se_expansion` values, one
#'   element per registered section, `NULL` where the section produced none
#'
#' @return A numeric vector aligned to `sec_expansion_se`, or `NULL` when no
#'   section carried a component
#'
#' @keywords internal
#' @noRd
section_expansion_vector <- function(sec_expansion_se) {
  if (all(vapply(sec_expansion_se, is.null, logical(1L)))) {
    return(NULL)
  }
  vapply(
    sec_expansion_se,
    function(x) if (is.null(x)) NA_real_ else as.numeric(x)[[1L]],
    numeric(1L)
  )
}


#' How the party-size expansion groups sit relative to a partition
#'
#' Internal helper. Decides how per-part expansion contributions combine into a
#' summed total. A group is one estimated multiplier, so rows sharing a group
#' carry perfectly correlated error and their contributions add before squaring;
#' contributions from different groups come from disjoint interview subsets and
#' add as variances.
#'
#' Whether that makes the *parts* independent depends on the geometry:
#'
#' - `"nested"` — every group lives in exactly one part, so the parts carry
#'   disjoint estimates and their contributions are independent. This is what
#'   the ordinary stratified variance assumes.
#' - `"shared"` — one group spans parts, so a single estimate's error runs
#'   through all of them and the contributions are perfectly correlated.
#' - `"partial"` — groups straddle parts unevenly. Combining then needs the
#'   group-by-part decomposition, which a per-part standard error no longer
#'   carries.
#'
#' The partition is a parameter because the totals sum over two different ones.
#' The strata paths sum over `design$strata_cols`; the sections paths sum over
#' `design$section_col`, and sections may cross-cut strata, so a group can be
#' nested within strata while spanning sections (GH #145). Classifying against
#' the wrong partition returns a defensible-looking answer for the other one.
#'
#' @param design A `creel_design` with counts attached
#' @param partition_cols Character vector naming the partition being summed
#'   over; defaults to the design's strata
#'
#' @return One of `"nested"`, `"shared"`, `"partial"`, or `NULL` when the design
#'   carries no expansion
#'
#' @keywords internal
#' @noRd
expansion_group_structure <- function(design, partition_cols = NULL) {
  spec <- design$expansion
  if (is.null(spec)) {
    return(NULL)
  }
  strata_cols <- partition_cols %||% design$strata_cols %||% character(0)
  if (length(strata_cols) == 0L) {
    # Nothing to be correlated across; the single total already sums the group
    # contributions with the right structure.
    return("nested")
  }

  counts_data <- design$counts
  groups <- as.character(counts_data[[spec$group_col]])
  strata_key <- do.call(paste, c(counts_data[strata_cols], sep = ""))

  strata_per_group <- vapply(
    split(strata_key, groups),
    function(x) length(unique(x)),
    integer(1L)
  )

  if (all(strata_per_group == 1L)) {
    return("nested")
  }
  # One estimate covering the whole design is the common case -- mean_party_size()
  # without `by` returns exactly that -- and is cleanly correlated rather than
  # ambiguous, so it is worth separating from the genuinely mixed geometry.
  if (length(strata_per_group) == 1L) {
    return("shared")
  }
  "partial"
}


#' The group key two grouped results are lined up by
#'
#' Internal. `estimate_effort_grouped()` matches the within-day and expansion
#' variance components onto the `svyby()` rows by pasting the `by=` values into
#' one string. Both sides must build that string the same way, and both must
#' render an **unknown** group as itself.
#'
#' Neither base idiom does. `paste()` renders `NA` as the literal `"NA"`, which
#' is indistinguishable from a real label spelled `"NA"`; `as.character()` keeps
#' it as `NA_character_`, which then matches nothing -- `combined$.group_key ==
#' gk` is `NA` for every row when `gk` is `NA`, so `k_bar` became `NaN` and the
#' comparison died with a bare "missing value where TRUE/FALSE needed" (GH
#' #317). The two idioms sat on opposite sides of the same match.
#'
#' The `NA` group therefore gets a sentinel of its own, chosen on the same
#' grounds as the field separator: no label can contain it (GH #248). NA is a
#' group like any other here, exactly as `reported_total_per_interview()`
#' already treats it on the interview side.
#'
#' @param df A data frame carrying the `by=` columns.
#' @param by_vars Character vector of grouping variable names.
#'
#' @return Character vector, one key per row of `df`.
#'
#' @keywords internal
#' @noRd
group_key <- function(df, by_vars) {
  cols <- lapply(by_vars, function(v) {
    x <- as.character(df[[v]])
    # Assigned by position, not by `ifelse()`: the sentinel must land only where
    # the value is genuinely absent, and a zero-length column must stay
    # zero-length rather than becoming one sentinel.
    x[is.na(x)] <- .group_key_na
    x
  })
  do.call(paste, c(cols, sep = "\u001f"))
}

# The unknown-group sentinel. A record separator, for the same reason the field
# separator between by= values is a unit separator: a label cannot contain it,
# so it cannot collide with real data. Kept next to group_key() because the two
# are one decision.
.group_key_na <- "\u001e"

#' Make an unknown group survive `svyby()`
#'
#' Internal. `survey::svyby()` drops rows whose `by=` value is `NA`, without a
#' warning and without a row in the result. The group's data does not move
#' anywhere else -- it simply stops being reported, so the grouped parts no
#' longer sum to the ungrouped whole (GH #317).
#'
#' Promoting `NA` to an explicit factor level makes `svyby()` report it. The
#' level added by `addNA()` is `NA_character_` rather than the string `"NA"`, so
#' a group genuinely labelled `"NA"` remains a separate group -- verified,
#' because conflating the two is the collision this package has already paid for
#' once (GH #248).
#'
#' Columns with no `NA` are left alone: `ifany = TRUE` adds no level, and a
#' column that was character stays comparable either way because every consumer
#' reads it back through `group_key()`.
#'
#' @param svy_design A survey design object.
#' @param by_vars Character vector of grouping variable names.
#'
#' @return The design, with any `NA`-bearing `by=` column promoted to a factor
#'   carrying an explicit `NA` level.
#'
#' @keywords internal
#' @noRd
promote_na_groups <- function(svy_design, by_vars) {
  for (v in by_vars) {
    col <- svy_design$variables[[v]]
    if (is.null(col) || !anyNA(col)) {
      next
    }
    svy_design$variables[[v]] <- addNA(factor(col), ifany = TRUE)
  }
  svy_design
}

#' Give a reported group column back its own type
#'
#' Internal. [promote_na_groups()] turns a `by=` column into a factor so that
#' `svyby()` reports the unknown group, and `svyby()` carries that factor
#' straight through to the result. The promotion is conditional -- a column with
#' no missing value is left alone -- so the reported column came back as a
#' factor when something was unknown and as its own type when nothing was. The
#' same estimator on the same column returned two different schemas depending on
#' whether a value happened to be missing, and `depth > 15` or `depth + 1` on
#' the result worked only in the second case (GH #321, found by Codex).
#'
#' The factor is an implementation detail of the `svyby()` call, so it is undone
#' on the way out. Each reported label is mapped back onto a value of the source
#' column's own type. `match()` pairs `NA` with `NA`, so the unknown group
#' returns as an `NA` of that type -- a numeric `NA`, a `Date` `NA` -- which is
#' precisely what that column can say about a group whose value was never
#' recorded.
#'
#' A column the caller supplied as a factor comes back as that same factor,
#' with its own levels and its `ordered` class -- and with a **true** `NA`
#' rather than the `addNA()` level, so `is.na()` reports the unknown group for a
#' factor exactly as it does for every other type. Leaving the promoted level in
#' place was the same defect one layer down: whether `is.na(result$group)` found
#' the unknown row would have depended on the column's type.
#'
#' @param result_df The `svyby()` result rows, subset to the `by=` columns.
#' @param source_df The frame the groups were built from (counts or interviews).
#' @param by_vars Character vector of grouping variable names.
#'
#' @return `result_df`, with each promoted column restored to its source type.
#'
#' @keywords internal
#' @noRd
restore_group_types <- function(result_df, source_df, by_vars) {
  for (v in by_vars) {
    orig <- source_df[[v]]
    if (is.null(orig) || !is.factor(result_df[[v]])) {
      next
    }
    result_df[[v]] <- orig[match(as.character(result_df[[v]]), as.character(orig))]
  }
  result_df
}


#' Population days per stratum: distinct calendar dates, never rows
#'
#' Internal (GH #436). One definition for the between-day N_h
#' (get_effort_target_design()) and the within-day n_avail
#' (compute_within_day_var_contribution()), so the two cannot drift: a
#' calendar may carry several rows per date (one per period or count window).
#'
#' @return A data frame of the strata columns and `.N_avail`.
#' @keywords internal
#' @noRd
stratum_population_days <- function(calendar, strata_cols, date_col) {
  calendar |>
    dplyr::distinct(dplyr::across(dplyr::all_of(c(strata_cols, date_col)))) |>
    dplyr::count(dplyr::across(dplyr::all_of(strata_cols)), name = ".N_avail")
}

compute_within_day_var_contribution <- function(
  design,
  by_vars = NULL, # nolint: object_length_linter
  target = "stratum_total"
) {
  wdv <- design$within_day_var
  if (is.null(wdv)) {
    return(0)
  }

  counts_data <- design$counts
  strata_cols <- design$strata_cols

  # n_avail: population days per stratum, from the same helper as the
  # between-day N_h. Counting calendar ROWS here inflated it whenever the
  # calendar carried several rows per date -- a multi-period schedule used as
  # the calendar -- and with it the within-day SE, by sqrt(rows per date)
  # (GH #436).
  pop <- stratum_population_days(design$calendar, strata_cols, design$date_col)
  pop_key <- if (length(strata_cols) == 1) {
    as.character(pop[[strata_cols]])
  } else {
    do.call(paste, c(pop[strata_cols], sep = "\u001f"))
  }
  available_by_strata <- stats::setNames(pop$.N_avail, pop_key)

  # Build a combined data frame: counts_data + within_day_var, joined on the key
  # the table was actually built with.
  #
  # Read off the table rather than reassembled from the design (GH #227).
  # add_counts() keys within_day_var by the full unit key -- the section, the
  # site, or whatever unit_cols named -- and rebuilding a narrower
  # `c(psu_col, strata_cols)` here matched every section of a date to every other
  # section of that date. The merge then returned three rows where it was given
  # one, so each section summed the lake-wide ss_d, and n_sampled below counted
  # the multiplied rows rather than the sampled units.
  key_cols <- within_day_key_cols(wdv) # nolint: object_usage_linter
  refuse_reserved_join_columns(counts_data, setdiff(names(wdv), key_cols), "counts")
  combined <- merge(counts_data, wdv, by = key_cols, all.x = TRUE, sort = FALSE)

  # These NAs come from the left join above, never from the table itself: a PSU
  # absent from `wdv` was counted once, so its within-day term is 0 and its k_d
  # is 1 (VAR-03). That reading is only safe because the table cannot contain an
  # unknown -- `read_supplied_within_day_var()` refuses NA at the point of entry,
  # so absence here means absence and not "we do not know" (GH #317).
  combined$ss_d[is.na(combined$ss_d)] <- 0
  combined$k_d[is.na(combined$k_d)] <- 1L

  # VAR-03: emit informational message if mixed k_d
  # Counted in days, not rows: a day carrying several units (bank and boat, or
  # sections) has a row for each.
  one_count <- combined$k_d == 1L
  mixed_days <- length(unique(as.character(combined[[design$psu_col]][one_count])))
  if (any(one_count) && !all(one_count)) {
    cli::cli_inform(
      c(
        "i" = paste0(
          mixed_days,
          " day(s) had nC = 1 (single count); within-day variance cannot be estimated for those days."
        ),
        "i" = paste0(
          "A stratum containing such a day adds no within-day component: its ",
          "uncorrected between-day variance already includes it (VAR-03, GH #405)."
        )
      )
    )
  }

  # Create stratum key on combined data (matches cal$.strata_key)
  if (length(strata_cols) == 1) {
    combined$.strata_key <- as.character(combined[[strata_cols]])
  } else {
    combined$.strata_key <- do.call(paste, c(combined[strata_cols], sep = "\u001f"))
  }

  # A stratum with any day counted once takes no finite-population correction
  # (GH #505), and its uncorrected day-to-day term already holds the within-day
  # variation, so it adds no within-day term (GH #405). Decided per stratum, as
  # the correction is: within a `by` group, a stratum whose one-count day falls
  # in another group still takes no correction.
  identified <- vapply(split(combined$k_d >= 2L, combined$.strata_key), all, logical(1))
  # Every lookup by stratum or group key below goes by position: R never
  # matches an empty name, so `x[[""]]` aborts, `x[""]` is NA and
  # `x[""] <- v` appends a new element instead of filling the existing one
  # (GH #614). `""` is a legal stratum label everywhere else.
  stratum_rule <- function(sk) identified[[match(sk, names(identified))]]
  stratum_days <- function(sk) {
    as.integer(available_by_strata[match(sk, names(available_by_strata))])
  }

  # Determine grouping: by_vars or strata alone. Each stratum (within each
  # group) is first resolved to the grain being reported -- one row per sampled
  # day -- because the table is keyed by the full unit key and a day may carry
  # several units (GH #373).
  grain_cols <- unique(c(design$psu_col, strata_cols, by_vars))
  if (is.null(by_vars)) {
    # Ungrouped: sum within-day variance across strata
    strata_keys <- unique(combined$.strata_key)
    v_within_total <- 0
    for (sk in strata_keys) {
      if (!stratum_rule(sk)) next
      v_within_total <- v_within_total + within_day_stratum_var(
        combined[combined$.strata_key == sk, , drop = FALSE],
        design = design,
        key_cols = key_cols,
        grain_cols = grain_cols,
        n_avail = stratum_days(sk),
        target = target
      )
    }
    v_within_total
  } else {
    # Grouped: return named vector matching svyby() row order. Built by the
    # shared helper so this side and the consumer in estimate_effort_grouped()
    # cannot drift -- they were two different idioms, and an unknown group
    # matched nothing across the seam (GH #317).
    combined$.group_key <- group_key(combined, by_vars) # nolint: object_usage_linter
    group_keys <- unique(combined$.group_key)
    v_within_by_group <- stats::setNames(
      numeric(length(group_keys)),
      group_keys
    )
    for (i in seq_along(group_keys)) {
      g_data <- combined[combined$.group_key == group_keys[[i]], , drop = FALSE]
      v_g <- 0
      for (sk in unique(g_data$.strata_key)) {
        if (!stratum_rule(sk)) next
        v_g <- v_g + within_day_stratum_var(
          g_data[g_data$.strata_key == sk, , drop = FALSE],
          design = design,
          key_cols = key_cols,
          grain_cols = grain_cols,
          n_avail = stratum_days(sk),
          target = target
        )
      }
      v_within_by_group[[i]] <- v_g
    }
    v_within_by_group
  }
}

#' Rasmussen within-day variance for one stratum, at the reported grain
#'
#' Internal. `rows` are the stratum's count rows (within one `by` group, when
#' grouped), joined to their `ss_d` and `k_d`. The formula needs one row per
#' sampled day. That holds whenever the unit key is no finer than the grain
#' being reported: a design keyed by date, or by date and the `by` column.
#'
#' When a day carries several units the report does not split -- bank and boat
#' rows of one count, estimated as a single total -- the per-unit rows cannot be
#' fed to the formula as they are. Counted as days they double `n_sampled`,
#' halving the variance, and summed as sums of squares they drop the covariance
#' between units tallied at the same occasion (GH #373). The day is rebuilt from
#' the raw occasions instead: units are added up at each occasion and the sum of
#' squares is taken of that total, which is the variance of the quantity being
#' reported.
#'
#' Units counted at different occasions on the same day cannot be paired. They
#' are then treated as independent -- each unit contributes its own variance --
#' and a message says so. With no raw occasions at all (a supplied sum of
#' squares) the cross-products are unknown, and the combination is refused.
#'
#' @return Numeric scalar: the stratum's within-day variance contribution.
#' @keywords internal
#' @noRd
within_day_stratum_var <- function(rows, design, key_cols, grain_cols, n_avail, target) {
  extra_cols <- setdiff(key_cols, grain_cols)
  day_key <- if (length(extra_cols) > 0L) group_key(rows, grain_cols) else NULL # nolint: object_usage_linter
  if (is.null(day_key) || !anyDuplicated(day_key)) {
    return(rasmussen_within_var(rows$ss_d, rows$k_d, n_avail, target))
  }

  occ <- design$within_day_counts
  if (is.null(occ)) {
    creel_abort(
      c(
        "Within-day variance cannot be combined across {.field {extra_cols}}.",
        "x" = "A sampled day carries more than one {.field {extra_cols}} unit, and the \\
               design holds only a sum of squares for each. The covariance between \\
               units counted at the same occasion is not recoverable from those.",
        "i" = "Report {.code by} every one of {.field {extra_cols}}, or attach the \\
               raw counts with {.arg count_time_col} so they can be added up at \\
               each occasion."
      ),
      class = "creel_error_within_day_unpooled"
    )
  }

  # Each occasion is placed on its day through the unit it belongs to, not by
  # rebuilding the day from columns: a `by` column outside the unit key is on
  # the count rows but not in the occasion table.
  row_unit <- group_key(rows, key_cols) # nolint: object_usage_linter
  occ_unit <- group_key(occ, key_cols) # nolint: object_usage_linter
  occ <- occ[occ_unit %in% row_unit, , drop = FALSE]
  occ_unit <- occ_unit[occ_unit %in% row_unit]
  occ_day <- day_key[match(occ_unit, row_unit)]
  occ_time <- as.character(occ$.count_time)

  days <- unique(day_key)
  ss_d <- numeric(length(days))
  k_d <- numeric(length(days))
  n_unpaired <- 0L
  for (i in seq_along(days)) {
    idx <- which(occ_day == days[i])
    labels <- split(occ_time[idx], occ_unit[idx])
    sets <- lapply(labels, sort)
    # A day pairs only if every unit was counted at the same, known occasions,
    # each once. An unknown occasion (NA) cannot be matched to anything.
    paired <- !anyNA(occ_time[idx]) &&
      !any(vapply(labels, anyDuplicated, integer(1)) > 0L) &&
      all(vapply(sets, identical, logical(1), sets[[1]]))
    if (paired) {
      tot <- vapply(split(occ$.value[idx], occ_time[idx]), sum, numeric(1))
      ss_d[i] <- sum((tot - mean(tot))^2)
      k_d[i] <- length(tot)
    } else {
      # Independent units: the day's variance is the sum of the units'
      # variances of the mean, carried as the sum of squares that gives that
      # variance at the day's mean count. With equal counts per unit it is just
      # the units' sums of squares added, every count kept.
      n_unpaired <- n_unpaired + 1L
      u <- rows[day_key == days[i], , drop = FALSE]
      k_eq <- mean(u$k_d)
      per_unit <- ifelse(u$k_d > 1, u$ss_d / (u$k_d * (u$k_d - 1)), 0)
      ss_d[i] <- if (k_eq > 1) sum(per_unit) * k_eq * (k_eq - 1) else 0
      k_d[i] <- k_eq
    }
  }

  if (n_unpaired > 0L) {
    creel_inform(
      c(
        "i" = "Within-day variance: on {n_unpaired} day{?s} the {.field {extra_cols}} \\
               units were not counted at the same known occasions, so they cannot be \\
               paired.",
        "i" = "Their within-day components are added as independent on those days."
      ),
      class = c("creel_message_within_day_independent", "creel_message")
    )
  }
  if (n_unpaired == length(days)) {
    # No day pairs: the units are independent throughout, so the stratum's
    # component is the sum of each unit's own, whatever each unit's number of
    # counts. The per-day rows above reproduce that only when every unit was
    # counted equally often.
    #
    # Each unit is a domain of the stratum's sampled days: on a day it was not
    # counted it contributes nothing, but that day was still sampled. Its
    # variance is therefore scaled by the stratum's sampled days, not by the
    # days the unit appears on. Units named per day (u1, u2 on one day; u3, u4 on
    # the next) would otherwise each have one day, and each be expanded to the
    # whole stratum as if it alone had been sampled.
    unit_cell <- group_key(rows, extra_cols) # nolint: object_usage_linter
    return(sum(vapply(split(rows, unit_cell), function(cell) {
      rasmussen_within_var(cell$ss_d, cell$k_d, n_avail, target, n_sampled = length(days))
    }, numeric(1))))
  }

  rasmussen_within_var(ss_d, k_d, n_avail, target)
}

#' The Rasmussen within-day variance formula for one stratum
#'
#' @param ss_d,k_d Per sampled day: sum of squares across counts, number of counts.
#' @param n_sampled Sampled days in the stratum. Defaults to one per `ss_d`; a
#'   unit counted on only some of them passes the stratum's count.
#' @return Numeric scalar.
#' @keywords internal
#' @noRd
rasmussen_within_var <- function(ss_d, k_d, n_avail, target, n_sampled = length(ss_d)) {
  # A day counted once has no within-day variance estimate. Its stratum takes no
  # finite-population correction (GH #505), so the uncorrected day-to-day term
  # already holds the within-day variation, and adding this term would count it
  # twice (GH #405).
  if (length(k_d) == 0L || any(k_d < 2)) {
    return(0)
  }
  # Each day's own variance of its mean, s_d^2 / k_d, summed and expanded by
  # N / n: the second-stage term of the two-stage estimator (Cochran 1977,
  # ch. 11, primary units with unequal subsamples). With every k_d equal it is
  # Rasmussen et al.'s (1998) pooled k_bar form; with unequal k_d the pooled form
  # understates it -- 2 and 10 counts a day came out 25% low on sampled days
  # (GH #507) and 56% low on an expanded stratum (GH #405).
  #
  # sampled_days: the sampled days are the population, N = n, and n_sampled
  # cancels. Expanded targets: N is the stratum's population days. n_sampled
  # is the stratum's sampled days, which a unit counted on only some of them
  # passes explicitly.
  scale_n <- if (identical(target, "sampled_days")) n_sampled else n_avail
  (scale_n / n_sampled) * sum(ss_d / (k_d * (k_d - 1)))
}

#' Refuse an expanded effort target when a calendar cell has no sampled day
#'
#' A cell is one combination of `cell_cols` (calendar columns). It is refused
#' when the calendar holds at least one day in it and the counts sample none:
#' its effort is unknown, and the expansion would otherwise report it as
#' nothing. Sampled days are looked up in the calendar by date, so a cell is
#' defined by the calendar's values, never the counts' copy of them.
#'
#' @param design A creel_design object with counts attached.
#' @param cell_cols Character vector of calendar columns defining a cell.
#'
#' @return `invisible(NULL)`; aborts with class
#'   `creel_error_unsampled_cell` when any cell is unsampled.
#'
#' @keywords internal
#' @noRd
refuse_unsampled_cells <- function(design, cell_cols) {
  date_col <- design$date_col
  calendar <- design$calendar
  counts <- design$counts

  # A calendar can carry one row per date per section (section as a stratum).
  # Then a sampling unit is a date in a section, not a date: matching on date
  # alone would mark section B's day sampled because section A was counted on
  # it. And the sectioned totals estimate each section on counts filtered to it
  # while keeping the whole calendar, so the other sections' strata would read
  # as unsampled and refuse a fully sampled design (Codex, #421 review). Only
  # the sections the counts carry are checked here; a registered section with no
  # counts at all is `missing_sections`' business.
  unit_cols <- date_col
  section_col <- design$section_col
  if (!is.null(section_col) && section_col %in% names(calendar) &&
        section_col %in% names(counts)) {
    unit_cols <- c(date_col, section_col)
    calendar <- calendar[calendar[[section_col]] %in% unique(counts[[section_col]]), , drop = FALSE]
  }

  cal_cells <- dplyr::distinct(calendar, dplyr::across(dplyr::all_of(unique(c(cell_cols, unit_cols)))))
  sampled_units <- dplyr::distinct(counts, dplyr::across(dplyr::all_of(unit_cols)))
  # The calendar and the counts may type section IDs differently (1L vs "1");
  # the `%in%` above already treats those as the same section, so the join must
  # too, or it stops with dplyr's incompatible-type error (#421 review).
  cal_units <- cal_cells
  if (length(unit_cols) > 1) {
    cal_units[[section_col]] <- as.character(cal_units[[section_col]])
    sampled_units[[section_col]] <- as.character(sampled_units[[section_col]])
  }
  sampled_cells <- dplyr::distinct(
    dplyr::semi_join(cal_units, sampled_units, by = unit_cols)[, cell_cols, drop = FALSE]
  )
  # Days, not (date, section) pairs: on a date x section calendar where section
  # is not a stratum, a cell holds each date once per section.
  n_days <- dplyr::summarise(
    dplyr::group_by(cal_units, dplyr::across(dplyr::all_of(cell_cols))),
    .n_days = dplyr::n_distinct(.data[[date_col]]),
    .groups = "drop"
  )
  empty <- dplyr::anti_join(n_days, sampled_cells, by = cell_cols)
  if (nrow(empty) == 0) {
    return(invisible(NULL))
  }

  labels <- vapply(seq_len(nrow(empty)), function(i) {
    parts <- vapply(cell_cols, function(col) paste0(col, "=", empty[[col]][[i]]), "")
    paste0(paste(parts, collapse = ", "), " (", empty$.n_days[[i]], " day",
           if (empty$.n_days[[i]] == 1) "" else "s", ")")
  }, "")
  # The labels carry user data; a brace in a stratum name must not be read as
  # cli markup.
  labels <- gsub("([{}])", "\\1\\1", labels)
  names(labels) <- rep("*", length(labels))
  is_stratum_level <- setequal(cell_cols, design$strata_cols)
  creel_abort(
    c(
      "Expanded effort cannot be estimated: {nrow(empty)} calendar \\
       {cli::qty(nrow(empty))}cell{?s} {?has/have} no sampled day.",
      labels,
      "x" = if (is_stratum_level) {
        "The days in an unsampled stratum would be left out of the total, \\
         reporting their unknown effort as zero."
      } else {
        "Each sampled day is expanded to stand for its whole stratum, so the \\
         unsampled cell's days would be counted in the stratum's other \\
         groups: those groups would be overstated and this one reported as \\
         nothing."
      },
      "i" = if (is_stratum_level) {
        "Sample at least one day in every stratum, or merge the stratum into \\
         another before estimating."
      } else {
        "With the data in hand: group by a coarser variable, or use \\
         {.code target = 'sampled_days'}. When planning sampling: declare the \\
         groups as strata, {.code strata = c({paste(cell_cols, collapse = ', ')})} \\
         in {.fn creel_design}, and sample two days in each, or all of its days."
      }
    ),
    class = "creel_error_unsampled_cell"
  )
}

#' Refuse a PSU finer than a day for an expanded effort target
#'
#' The expansion divides population days (`N_h`, counted from the calendar) by
#' sampled PSUs (`n_h`). The two only count the same thing when a PSU is a day.
#' A site-day PSU puts several PSUs on one date, so every weight was divided by
#' the number of sites per day and the total understated by that factor, with
#' no error -- the #183 defect again, reached through `psu` (GH #442). The
#' calendar carries no frame of site-days for `N_h` to count instead.
#'
#' @param design A creel_design object with counts attached.
#'
#' @return `invisible(NULL)`; aborts with class
#'   `creel_error_psu_finer_than_day` when a date carries several PSUs.
#'
#' @keywords internal
#' @noRd
refuse_psu_finer_than_day <- function(design) {
  psu_col <- design$psu_col
  date_col <- design$date_col
  if (identical(psu_col, date_col) || !date_col %in% names(design$counts)) {
    return(invisible(NULL))
  }
  # Per stratum, as the expansion counts them: with the period a stratum, a
  # date-by-period PSU is one PSU per date in each stratum, and N_h / n_h is
  # days over days there (Codex, #442 review).
  day_cols <- unique(c(design$strata_cols, date_col))
  pairs <- dplyr::distinct(
    dplyr::ungroup(design$counts),
    dplyr::across(dplyr::all_of(c(day_cols, psu_col)))
  )
  per_date <- table(do.call(paste, c(lapply(pairs[day_cols], as.character), sep = "\u001f")))
  if (all(per_date <= 1L)) {
    return(invisible(NULL))
  }
  n_dates <- sum(per_date > 1L) # nolint: object_usage_linter
  max_psu <- max(per_date) # nolint: object_usage_linter
  creel_abort(
    c(
      "Expanded effort cannot be estimated with a PSU finer than a day.",
      "x" = "{n_dates} sampled {cli::qty(n_dates)}date{?s} {?carries/carry} more than one \\
             {.field {psu_col}} (up to {max_psu}).",
      "x" = "The expansion counts calendar days on one side and PSUs on the other, \\
             so each day would be split among its PSUs and the total understated by \\
             the number of PSUs per day.",
      "i" = "Key the units inside the day instead, so they are summed into the day \\
             before expanding: {.code add_counts(design, counts, unit_cols = \\
             c(\"{date_col}\", \"<site>\"))}.",
      "i" = "Or use {.code target = 'sampled_days'} for the total over the counted units."
    ),
    class = "creel_error_psu_finer_than_day"
  )
}

#' Refuse a sampled day that is missing a unit counted on its stratum's other days
#'
#' When counts name units inside a day (sites, effort types: anything in the
#' unit key beyond the date, strata and section), the day's total is the sum
#' over its units. A unit absent from a day is unknown -- not counted, or
#' counted and empty -- and summing without it reads its effort as zero, so a
#' day with half its sites counted was expanded as a complete day (GH #442).
#' Units are expected per stratum: a unit seen on two or more sampled days of a
#' stratum is expected on all of them. A unit seen on one day only is not
#' expected, since per-day labels are allowed (#373), and a unit never counted
#' in a stratum cannot be seen at all: the calendar has no site frame.
#'
#' @param design A creel_design object with counts attached.
#'
#' @return `invisible(NULL)`; aborts with class
#'   `creel_error_partial_unit_coverage` when a sampled day lacks a unit.
#'
#' @keywords internal
#' @noRd
refuse_partial_unit_coverage <- function(design) {
  # With a period probability each row is already its day's effort, expanded
  # from the period it was counted in: a period absent from a day was not
  # selected, not lost (Codex, #442 review).
  if (!is.null(design$p_period)) {
    return(invisible(NULL))
  }
  counts <- dplyr::ungroup(design$counts)
  date_col <- design$date_col
  strata_cols <- design$strata_cols
  unit_key <- psu_key_cols(design, design$psu_col, counts, design$unit_cols) # nolint: object_usage_linter
  # Sections are estimated one at a time on their own counts, so a section is
  # never a unit inside another section's day. A bus-route or ice site carries
  # its own inclusion probability; any other registered site is a unit here.
  frame_site <- if (isTRUE(design$design_type %in% c("bus_route", "ice"))) design$site_col
  within_day <- setdiff(
    unit_key,
    c(date_col, design$psu_col, strata_cols, design$section_col, frame_site)
  )
  if (length(within_day) == 0L) {
    return(invisible(NULL))
  }
  units <- dplyr::distinct(
    counts,
    dplyr::across(dplyr::all_of(unique(c(strata_cols, date_col, within_day))))
  )
  units <- units[stats::complete.cases(units[within_day]), , drop = FALSE]
  if (nrow(units) == 0L) {
    return(invisible(NULL))
  }
  sep <- "\u001f"
  units$.unit <- do.call(paste, c(lapply(units[within_day], as.character), sep = sep))
  units$.stratum <- do.call(paste, c(lapply(units[strata_cols], as.character), sep = sep))
  unit_label <- do.call(paste, c(
    lapply(within_day, function(col) paste0(col, "=", units[[col]])),
    sep = ", "
  ))
  names(unit_label) <- units$.unit

  missing <- lapply(split(units, units$.stratum), function(s) {
    # Only a unit that recurs is expected. `unit_cols` does not require labels
    # to recur across days (#373: bank-1 on day 1, bank-2 on day 2), and a label
    # seen on one day cannot be told from such a per-day label.
    seen_on <- table(s$.unit)
    expected <- names(seen_on)[seen_on >= 2L]
    by_day <- split(s$.unit, as.character(s[[date_col]]))
    gaps <- lapply(names(by_day), function(day) {
      absent <- setdiff(expected, by_day[[day]])
      if (length(absent) == 0L) {
        return(NULL)
      }
      paste0(day, ": no ", paste(unique(unit_label[absent]), collapse = "; "))
    })
    unlist(gaps)
  })
  missing <- sort(unlist(missing, use.names = FALSE))
  if (length(missing) == 0L) {
    return(invisible(NULL))
  }
  n_days <- length(missing) # nolint: object_usage_linter
  shown <- utils::head(missing, 5)
  # The labels carry user data; a brace must not be read as cli markup.
  shown <- gsub("([{}])", "\\1\\1", shown)
  names(shown) <- rep("*", length(shown))
  creel_abort(
    c(
      "Expanded effort cannot be estimated: {n_days} sampled \\
       {cli::qty(n_days)}day{?s} {?lacks/lack} a unit ({.field {within_day}}) \\
       counted on other days in the same stratum.",
      shown,
      if (n_days > 5) c(" " = "... and {n_days - 5} more."),
      "x" = "A unit missing from a day is unknown, not zero. The day is summed over \\
             the units it has and expanded as if complete, so the missing unit's \\
             effort would be counted as nothing.",
      "i" = "If the unit was counted and nobody was there, add its row with a count of 0.",
      "i" = "If units were subsampled within the day, the expansion needs each unit's \\
             inclusion probability, which count designs do not support yet. Use \\
             {.code target = 'sampled_days'} for the total over the counted units."
    ),
    class = "creel_error_partial_unit_coverage"
  )
}

#' Build a target-aware survey design for effort estimation
#'
#' @param design A creel_design object with counts attached.
#' @param target Effort target: sampled_days, stratum_total, or period_total.
#'
#' @return A survey design object suitable for the requested effort target.
#'
#' @keywords internal
#' @noRd
get_effort_target_design <- function(design, target) {
  if (identical(target, "sampled_days")) {
    return(sampled_days_target_design(design))
  }

  counts_data <- design$counts
  strata_cols <- design$strata_cols
  calendar <- design$calendar

  if (is.null(strata_cols) || length(strata_cols) == 0) {
    creel_abort(c(
      "Expanded effort targets require stratified calendar information.",
      "x" = "The design has no registered strata columns.",
      "i" = "Use {.code target = 'sampled_days'} or create the design with {.arg strata}."
    ))
  }

  # Both sides of N_h / n_h have to count the same kind of thing. Counting rows
  # made the denominator "count rows in the stratum" while the numerator stayed
  # "days in the stratum", so a counts table carrying k rows per sampled day --
  # two shift periods, three sections -- divided every weight by k and understated
  # the expanded total by exactly that factor, with no error and no warning
  # (GH #183). Counting distinct sampling units on both sides keeps the ratio in
  # days, however many rows a day happens to carry.
  psu_col <- design$psu_col
  frame_unit <- design$date_col

  # A calendar stratum with no sampled day has no count rows, so the joins below
  # never see it and the expanded total quietly omits its days: a Labor Day
  # stratum left unsampled dropped three days from the season total with no
  # error (GH #421). Its effort is unknown, not zero.
  refuse_unsampled_cells(design, cell_cols = strata_cols)
  # N_h counts days, so n_h must too, and a day must be complete to stand for
  # itself (GH #442).
  refuse_psu_finer_than_day(design)
  refuse_partial_unit_coverage(design)

  available_by_strata <- stratum_population_days(calendar, strata_cols, frame_unit)
  sampled_by_strata <- counts_data |>
    dplyr::distinct(dplyr::across(dplyr::all_of(c(strata_cols, psu_col)))) |>
    dplyr::count(dplyr::across(dplyr::all_of(strata_cols)), name = ".n_sampled")

  refuse_reserved_join_columns(counts_data, c(".N_avail", ".n_sampled"), "counts")
  expanded_counts <- counts_data |>
    dplyr::left_join(available_by_strata, by = strata_cols) |>
    dplyr::left_join(sampled_by_strata, by = strata_cols)

  if (any(is.na(expanded_counts$.N_avail)) || any(is.na(expanded_counts$.n_sampled))) {
    creel_abort(c(
      "Could not compute stratum expansion weights.",
      "x" = "Some count rows could not be matched to calendar strata.",
      "i" = "Check that count strata match the design calendar exactly."
    ))
  }

  if (any(expanded_counts$.n_sampled <= 0)) {
    creel_abort(c(
      "Expanded effort targets require at least one sampled day in each observed stratum.",
      "x" = "Found strata with zero sampled days."
    ))
  }

  expanded_counts$.expansion_weight <- expanded_counts$.N_avail / expanded_counts$.n_sampled

  # The finite-population correction is taken only where the within-day
  # variance is estimated (GH #505). A day's estimate varies for two reasons:
  # which day was drawn, and when in the day its counts fell. The FPC shrinks
  # the between-day term for the first, but that term also carries the second,
  # which sampling more days does not remove; with every day sampled the FPC is
  # 0 and the SE was reported as 0. The within-day term puts the second back
  # (Cochran 1977, ch. 10) -- but only for a day with two or more counts. A
  # stratum with any one-count day therefore gets no FPC (the conservative
  # with-replacement variance, Cochran eq. 10.42); a population too large
  # to correct is how `survey` reads "no correction" for one stratum.
  identified <- within_day_identified_strata(design, counts_data, strata_cols)
  stratum_key <- group_key(expanded_counts, strata_cols) # nolint: object_usage_linter
  # Matched by position, not by name: a stratum labelled "" is accepted, and R
  # never matches an empty name, so `identified[""]` is NA.
  expanded_counts$.fpc_days <- ifelse(
    identified[match(stratum_key, names(identified))],
    expanded_counts$.N_avail,
    no_fpc_population
  )
  refuse_single_day_strata(available_by_strata, sampled_by_strata, identified, strata_cols)

  # Say when a day carries more than one row, because the expansion is then
  # summing those rows into a day before expanding, and the reader should know
  # that is the quantity being expanded rather than a per-row one.
  rows_per_unit <- nrow(counts_data) / sum(sampled_by_strata$.n_sampled)
  if (rows_per_unit > 1) {
    n_units <- sum(sampled_by_strata$.n_sampled) # nolint: object_usage_linter
    n_rows <- nrow(counts_data) # nolint: object_usage_linter
    # cli::qty() names the quantity each {?s} belongs to. Without it the plural
    # binds to the nearest preceding value -- psu_col, length 1 -- and the
    # message reads "12 sampled date value".
    cli::cli_inform(c(
      "i" = "Expanding {n_units} sampled {cli::qty(n_units)}unit{?s} carrying \
             {n_rows} count {cli::qty(n_rows)}row{?s} between them.",
      "i" = "Rows sharing a {.field {psu_col}} are summed into it first: the \
             expansion factor is days over days, not rows over rows."
    ))
  }

  # One interaction key: `~day_type + month` would be read as two-stage strata
  # and stratify the days by day_type alone (GH #422).
  key <- strata_design_key(expanded_counts, strata_cols) # nolint: object_usage_linter
  survey::svydesign(
    ids = stats::reformulate(design$psu_col),
    strata = key$strata,
    weights = ~.expansion_weight,
    fpc = ~.fpc_days,
    data = key$data,
    nest = TRUE
  )
}

#' The survey design for the total over the sampled days
#'
#' Internal (GH #507). The sampled days are the population of this target, so
#' the #505 rule applies with N = n: a stratum whose every sampled day carries
#' two or more counts takes the full correction, which removes the day-to-day
#' term and leaves the within-day term as the whole variance (the two-stage
#' estimator with every day sampled). Without the correction the between-day
#' variance of the daily totals already contains the within-day variation
#' (Cochran 1977, ch. 10), and adding the within-day term counted it twice. A
#' stratum with any one-count day cannot estimate the within-day variance, so it
#' keeps the uncorrected between-day variance, an upper bound.
#'
#' Where no stratum qualifies this is `design$survey` itself, so every
#' one-count design reports what it did before.
#'
#' @param design A creel_design with counts attached.
#' @return A `survey.design2` with unit weights.
#' @keywords internal
#' @noRd
sampled_days_target_design <- function(design) {
  counts_data <- design$counts
  strata_cols <- design$strata_cols %||% character(0)
  # An unstratified design is one stratum; group_key() needs a column for it.
  key_data <- counts_data
  key_cols <- strata_cols
  if (length(key_cols) == 0L) {
    key_cols <- ".sampled_days_stratum"
    key_data[[key_cols]] <- ""
  }
  identified <- within_day_identified_strata(design, key_data, key_cols)
  if (!any(identified)) {
    return(design$survey)
  }

  # N = n counts sampling units, as get_effort_target_design() does for N_h / n_h.
  stratum_key <- group_key(key_data, key_cols) # nolint: object_usage_linter
  n_units <- vapply(
    split(as.character(counts_data[[design$psu_col]]), stratum_key),
    function(p) length(unique(p)),
    numeric(1)
  )
  # Matched by position, not by name (see get_effort_target_design()).
  counts_data$.fpc_days <- ifelse(
    identified[match(stratum_key, names(identified))],
    n_units[match(stratum_key, names(n_units))],
    no_fpc_population
  )

  key <- strata_design_key(counts_data, design$strata_cols) # nolint: object_usage_linter
  survey::svydesign(
    ids = stats::reformulate(design$psu_col),
    strata = key$strata,
    weights = rep(1, nrow(counts_data)),
    fpc = ~.fpc_days,
    data = key$data,
    nest = TRUE
  )
}

#' Refuse an expanded target where a stratum has one sampled day
#'
#' Internal (GH #601). `survey::svyby()` refuses a one-PSU stratum without
#' naming it, so on the expanded path the error said only "A stratum". Checked
#' here instead, before the survey call, with the stratum's name. A stratum
#' whose one day is its whole calendar and was counted two or more times is a
#' census (GH #505) and is left alone.
#'
#' `target = "sampled_days"` is offered only where it would work: there a
#' one-day stratum is a census, estimable when its day has two or more counts.
#'
#' @param available_by_strata,sampled_by_strata Strata columns with `.N_avail`
#'   and `.n_sampled`.
#' @param identified Named logical from `within_day_identified_strata()`.
#' @param strata_cols Character vector of strata columns.
#' @return `invisible(NULL)`; aborts with class `creel_error_single_psu`.
#' @keywords internal
#' @noRd
refuse_single_day_strata <- function(available_by_strata, sampled_by_strata, identified, strata_cols) {
  cells <- dplyr::left_join(sampled_by_strata, available_by_strata, by = strata_cols)
  key <- group_key(cells, strata_cols) # nolint: object_usage_linter
  two_counts <- identified[match(key, names(identified))] %in% TRUE
  bad <- cells$.n_sampled == 1L & !(two_counts & cells$.N_avail == 1L)
  if (!any(bad)) {
    return(invisible(NULL))
  }
  labels <- gsub("\u001f", " / ", key[bad], fixed = TRUE) # nolint: object_usage_linter
  rescuable <- two_counts[bad]
  n_bad <- sum(bad) # nolint: object_usage_linter
  bullets <- c(
    "Strat{?um/a} {.val {labels}} {?has/have} one sampled day \u2014 the \
     variance of an expanded total cannot be estimated.",
    "x" = "Expanding a stratum to its calendar days needs at least 2 sampled \
           days in it, to estimate how much days differ."
  )
  # A stratum whose calendar is its one day has no other day to sample; counted
  # twice it would be a census (GH #505). Such a stratum is refused only when
  # counted once, so it is never `rescuable`.
  whole <- cells$.N_avail[bad] == 1L
  remedy <- c(
    if (any(!whole)) {
      "sample another day where the calendar has more days"
    },
    if (any(whole)) {
      "count the day of {cli::qty(sum(whole))}{?a/each} one-day stratum at least twice (it is then a census)"
    },
    "or combine sparse strata"
  )
  remedy <- paste0(toupper(substring(remedy[1], 1, 1)), substring(remedy[1], 2), if (length(remedy) > 1) {
    paste0(", ", paste(remedy[-1], collapse = ", "))
  })
  if (all(rescuable)) {
    bullets <- c(bullets,
      "i" = paste0(
        sub(", or combine", ", combine", remedy, fixed = TRUE),
        ", or use {.code target = \"sampled_days\"}: the total over the ",
        "{cli::qty(n_bad)}day{?s} counted, whose variance comes from {?its/their} ",
        "two or more counts."
      )
    )
  } else {
    bullets <- c(bullets,
      "i" = paste0(remedy, "."),
      "i" = "{.code target = \"sampled_days\"} needs a stratum's one day to be \
             counted at least twice, and {cli::qty(sum(!rescuable))}{?that/those} \
             day{?s} {?was/were} counted once."
    )
  }
  creel_abort(bullets, class = "creel_error_single_psu")
}

# The population size that means "no finite-population correction" for one
# stratum (GH #505). Not `Inf`: survey's jackknife takes (N - n) / N, which is
# NaN at Inf. At 1e300, n / N is exactly 0 in double precision. The bootstrap
# cannot take it at all -- it builds a pseudo-population of N units -- so
# get_variance_design() leaves these strata out of the bootstrap's fpc.
no_fpc_population <- 1e300

#' Strata whose sampled days all carry a within-day variance estimate
#'
#' Internal (GH #505). A day's within-day variance is estimated only when it was
#' counted at least twice: `add_counts()` records `k_d` per sampling unit in
#' `design$within_day_var`, and a unit absent from that table was counted once.
#' A stratum qualifies only when every one of its count rows has `k_d >= 2`.
#'
#' @param design A creel_design with counts attached.
#' @param counts_data The design's count rows.
#' @param strata_cols Character vector of strata columns.
#' @return Named logical, one element per stratum, named by `group_key()`.
#' @keywords internal
#' @noRd
within_day_identified_strata <- function(design, counts_data, strata_cols) {
  stratum_key <- group_key(counts_data, strata_cols) # nolint: object_usage_linter
  wdv <- design$within_day_var
  if (is.null(wdv)) {
    k_d <- rep(1L, nrow(counts_data))
  } else {
    key_cols <- within_day_key_cols(wdv) # nolint: object_usage_linter
    row_key <- group_key(counts_data, key_cols) # nolint: object_usage_linter
    k_d <- wdv$k_d[match(row_key, group_key(wdv, key_cols))] # nolint: object_usage_linter
    k_d[is.na(k_d)] <- 1L
  }
  vapply(split(k_d >= 2L, stratum_key), all, logical(1))
}

#' Refuse column names the effort estimators write themselves
#'
#' Internal (GH #507). Effort results carry an `se_basis` column, and the
#' sampled-day design writes a `.fpc_days` column into a copy of the counts. A
#' user column of either name would be overwritten (a grouping or section label
#' replaced by the basis, a count column replaced by a population size) or
#' duplicated, and the estimate would be wrong or fail late. Refused up front,
#' on every path, with the name to change.
#'
#' @param design A creel_design.
#' @param by_vars Grouping columns, or NULL.
#' @return `invisible(NULL)`; aborts with class `creel_error_reserved_column`.
#' @keywords internal
#' @noRd
refuse_reserved_effort_names <- function(design, by_vars = NULL) {
  used_as <- c(
    stats::setNames(rep("a grouping variable", length(by_vars)), by_vars),
    if (!is.null(design$section_col)) stats::setNames("the section column", design$section_col)
  )
  if ("se_basis" %in% names(used_as)) {
    creel_abort(
      c(
        "{.field se_basis} cannot be {used_as[['se_basis']]}.",
        "i" = "Effort results carry a column of that name; rename yours."
      ),
      class = c("creel_error_reserved_column", "creel_error")
    )
  }
  if (".fpc_days" %in% names(design$counts)) {
    creel_abort(
      c(
        "The counts have a column named {.field .fpc_days}.",
        "i" = "Effort estimation uses that name internally; rename the column."
      ),
      class = c("creel_error_reserved_column", "creel_error")
    )
  }
  invisible(NULL)
}

#' Refuse a user column that a join would collide with
#'
#' Internal (GH #600). A join whose right-hand table brings a column the
#' left-hand data already has suffixes both (`.x`/`.y`), so the helper column
#' the next line reads is `NULL` and the estimator fails with a base-R
#' "replacement has 0 rows" that names neither the column nor the fix. Called
#' immediately before each such join, with the names the join adds.
#'
#' @param data The user-supplied table about to be joined onto.
#' @param reserved Character vector of the column names the join adds.
#' @param what Plural noun naming `data` for the message ("counts", "interviews").
#' @keywords internal
#' @noRd
refuse_reserved_join_columns <- function(data, reserved, what) {
  hit <- intersect(reserved, names(data))
  if (length(hit) > 0L) {
    creel_abort(
      c(
        "The {what} have {cli::qty(length(hit))}{?a column/columns} named {.field {hit}}.",
        "i" = "Estimation adds {cli::qty(length(hit))}{?that name/those names} \\
               internally; rename {cli::qty(length(hit))}{?it/them}."
      ),
      class = c("creel_error_reserved_column", "creel_error")
    )
  }
  invisible(NULL)
}

#' Which kind of standard error an effort row carries
#'
#' Internal (GH #507). Read from the target design that produced the variance,
#' so the label cannot drift from the number. Per stratum:
#'
#' * `"within_day"`: a census of days (sample size = population size, which is
#'   always the case for `sampled_days` where the stratum has 2+ counts a day).
#'   The finite-population correction removes the day-to-day term and `se` is
#'   the within-day term alone.
#' * `"two_stage"`: 2+ counts a day but only some of the days sampled
#'   (expanded targets). `se` is the day-to-day term, reduced by the
#'   correction, plus the within-day term (Cochran 1977, ch. 10).
#' * `"between_day_upper_bound"`: a day with one count, so the within-day
#'   variance cannot be estimated; no correction is taken and the day-to-day
#'   variance, which contains the within-day variation, is kept. Conservative.
#'
#' A row spanning strata of more than one kind is `"mixed"`.
#'
#' @param design A creel_design with counts attached.
#' @param target Effort target the variance was computed for.
#' @param by_vars Grouping columns of the result rows, or NULL for one row.
#' @param keys For grouped results, the `group_key()` of each result row, in
#'   row order. Ignored when `by_vars` is NULL.
#' @return Character vector: one label for an ungrouped result, one per key
#'   otherwise.
#' @keywords internal
#' @noRd
#' Report the within-day term only where it is identified
#'
#' Internal (GH #504). On a row whose every stratum has a one-count day
#' (`se_basis == "between_day_upper_bound"`), the day-to-day SE already holds
#' the within-day variation, and there is nothing to estimate the within-day
#' part from separately. Reporting `se_within = 0` read as "measured, and there
#' is none"; it becomes `NA`. `se_between` is kept: it is the count-sampling
#' SE, known and correct, and on a design with a party-size expansion or an
#' aerial calibration term it is the only place that SE is reported apart from
#' the other terms of `se`. `se` is untouched.
#'
#' Applied at the exported `estimate_effort()` boundary only. Internal callers
#' keep the numbers: the sectioned lake row adds each section's `se_within`,
#' where a one-count section contributes a true 0 to the sum, and an `NA` there
#' would turn a correct lake `se` into `NA`.
#'
#' An aerial result also lists `count_sampling` and `within_day` SE
#' components. When any row is unidentified, the two are folded into one
#' `count_sampling` component, `sqrt(count_sampling^2 + within_day^2)` per row,
#' and `within_day` is removed: the whole count-sampling SE, as `se_between` is
#' on those rows. Leaving `within_day` would show a 0 for a row that did not
#' estimate it, and `NA` there means "unknown, so `se` is unknown" to
#' `print()`. Folding keeps every part of `se` listed.
#'
#' @param result A `creel_estimates` object from an effort estimator.
#' @return `result`, with `se_within` masked on unidentified rows.
#' @keywords internal
#' @noRd
mask_unidentified_se_split <- function(result) {
  est <- result$estimates
  if (!all(c("se_basis", "se_within") %in% names(est))) {
    return(result)
  }
  unidentified <- !is.na(est$se_basis) & est$se_basis == "between_day_upper_bound"
  if (!any(unidentified)) {
    return(result)
  }
  est$se_within[unidentified] <- NA_real_
  comps <- result$se_components
  if (all(c("count_sampling", "within_day") %in% names(comps))) {
    comps$count_sampling <- sqrt(comps$count_sampling^2 + comps$within_day^2)
    comps$within_day <- NULL
  }
  set_estimate_slots(result, estimates = est, se_components = comps)
}

effort_se_basis <- function(design, target = "sampled_days", by_vars = NULL, keys = NULL) {
  tdes <- get_effort_target_design(design, target) # nolint: object_usage_linter
  pop <- tdes$fpc$popsize
  smp <- tdes$fpc$sampsize
  n_rows <- nrow(tdes$variables)
  kind <- if (is.null(pop)) {
    # No correction anywhere: the design is design$survey itself.
    rep("between_day_upper_bound", n_rows)
  } else {
    pop <- as.numeric(pop)
    smp <- as.numeric(smp)
    ifelse(
      pop >= no_fpc_population, "between_day_upper_bound", # nolint: object_usage_linter
      ifelse(pop == smp, "within_day", "two_stage")
    )
  }

  label_of <- function(flags) {
    u <- unique(flags)
    if (length(u) == 1L) u else "mixed"
  }
  if (is.null(by_vars) || length(by_vars) == 0L || !all(by_vars %in% names(tdes$variables))) {
    if (!is.null(by_vars) && length(by_vars) > 0L) {
      return(rep(label_of(kind), length(keys)))
    }
    return(label_of(kind))
  }
  data_key <- group_key(tdes$variables, by_vars) # nolint: object_usage_linter
  vapply(
    keys,
    function(k) {
      flags <- kind[data_key == k]
      # A result group with no count rows has no stratum to read; it carries no
      # within-day information, so it is the conservative kind.
      if (length(flags) == 0L) "between_day_upper_bound" else label_of(flags)
    },
    character(1),
    USE.NAMES = FALSE
  )
}

#' The design as the lake row sees it, for its within-day terms
#'
#' Internal (GH #599). The lake row is estimated on the pooled counts, so its
#' finite-population correction is decided per stratum across all sections: a
#' stratum where any section has a one-count day takes none (GH #505), and its
#' uncorrected day-to-day term already holds every section's within-day
#' variation. Adding a section's within-day term there counted it twice
#' (GH #405). This copy drops the within-day data of those strata, so every
#' within-day quantity computed from it -- per section, across sections, and
#' for the sections' shares -- is zero there.
#'
#' @param design A sectioned creel_design with counts attached.
#' @return The design, unchanged when every stratum is corrected.
#' @keywords internal
#' @noRd
lake_within_day_design <- function(design) {
  strata_cols <- design$strata_cols %||% character(0)
  if (length(strata_cols) == 0L || is.null(design$within_day_var)) {
    return(design)
  }
  identified <- within_day_identified_strata(design, design$counts, strata_cols)
  if (all(identified)) {
    return(design)
  }
  dropped <- names(identified)[!identified]
  in_dropped <- function(df) {
    if (is.null(df)) {
      return(logical(0))
    }
    if (all(strata_cols %in% names(df))) {
      key <- group_key(df, strata_cols) # nolint: object_usage_linter
    } else {
      unit <- intersect(names(df), names(design$counts))
      at <- match(group_key(df, unit), group_key(design$counts, unit)) # nolint: object_usage_linter
      key <- group_key(design$counts, strata_cols)[at] # nolint: object_usage_linter
    }
    key %in% dropped
  }
  design$within_day_var <- design$within_day_var[!in_dropped(design$within_day_var), , drop = FALSE]
  if (!is.null(design$within_day_counts)) {
    design$within_day_counts <- design$within_day_counts[!in_dropped(design$within_day_counts), , drop = FALSE]
  }
  design
}

#' Each present section's within-day variance and their covariances, on the lake view
#'
#' Internal (GH #599). Variances from the same Rasmussen term each section's
#' effort row reports, computed on `lake_within_day_design()`; covariances from
#' `section_within_day_cross_covariance()` when the sections share count times,
#' else zero. Units are those of the effort rows.
#'
#' @return A list: `var`, named by section, and `cov`, a matrix with zero
#'   diagonal.
#' @keywords internal
#' @noRd
lake_section_within_day <- function(lake_design, secs, target) {
  k <- aerial_effort_scale(lake_design)$multiplier %||% 1 # nolint: object_usage_linter
  v <- vapply(secs, function(sec) {
    sec_design <- suppressWarnings(rebuild_counts_survey(lake_design, sec)) # nolint: object_usage_linter
    compute_within_day_var_contribution(sec_design, by_vars = NULL, target = target) * k^2 # nolint: object_usage_linter
  }, numeric(1))
  cov <- matrix(0, length(secs), length(secs), dimnames = list(secs, secs))
  if (isTRUE(lake_design$shared_count_times) && length(secs) > 1L) {
    check_shared_count_times(lake_design)
    within <- section_within_day_cross_covariance(lake_design, target, secs)
    for (m in within$cov) cov <- cov + m[secs, secs, drop = FALSE]
  }
  list(var = stats::setNames(v, secs), cov = cov)
}

#' Within-day part of a section's share of the lake total
#'
#' Internal (GH #599). The share's SE from `svyratio()` on the pooled design is
#' its day-to-day part only. The within-day part, by the delta method on
#' p = S / T with R = T - S the other sections:
#' Var_w(p) = [(1 - p)^2 V_S - 2 p (1 - p) C_SR + p^2 V_R] / T^2.
#' Without it a census of days with two or more counts reported a share SE of
#' exactly 0.
#'
#' @param prop,estimate,total The share, the section's effort, the lake total.
#' @param sec The section.
#' @param wd From `lake_section_within_day()`.
#' @return Numeric scalar variance.
#' @keywords internal
#' @noRd
share_within_day_var <- function(prop, total, sec, wd) {
  others <- setdiff(names(wd$var), sec)
  v_s <- wd$var[[sec]]
  v_r <- sum(wd$var[others]) + sum(wd$cov[others, others, drop = FALSE])
  c_sr <- sum(wd$cov[sec, others])
  max(0, ((1 - prop)^2 * v_s - 2 * prop * (1 - prop) * c_sr + prop^2 * v_r) / total^2)
}


#' The lake total's within-day SE when the sections share their count times
#'
#' Internal. Sections declared with `add_sections(shared_count_times = TRUE)` were
#' counted at the same drawn times, so their within-day errors are correlated and
#' the quadrature sum of the per-section components understates the lake's. The
#' lake variance is the sections' own components plus each pair's within-day
#' covariance, from `section_within_day_cross_covariance()` -- the term the
#' catch, harvest and release lake rows add, so effort and the totals agree.
#'
#' It was the occasion-pooled variance of the lake (GH #403): the sections added
#' up at each occasion, then Rasmussen's formula over the pooled days. That is
#' the same number when the sections share their sampled days, and wrong when
#' they do not, because the pooled formula divides by the union of the days and
#' each section's own by its own: two sections never counted on the same day
#' came out with half their summed variance on an expanded target (GH #527).
#'
#' The raw occasions are required. A supplied sum of squares per section has lost
#' the cross-products, and a declaration that cannot be honoured is refused
#' rather than quietly falling back to independence.
#'
#' A present section whose own component is unknown carries through as NA, as it
#' does in the independent case.
#'
#' @param design A sectioned `creel_design` with counts attached.
#' @param result_df The per-section rows, with `se_within` and `data_available`.
#' @param target Effort target, forwarded to the within-day variance.
#' @return Numeric scalar: the lake total's within-day SE.
#' @keywords internal
#' @noRd
shared_times_lake_se_within <- function(design, result_df, target) {
  check_shared_count_times(design)
  present <- result_df$data_available
  if (anyNA(result_df$se_within[present])) {
    return(NA_real_)
  }
  # Never negative: sections paired on a day share identical count times, so on
  # each day they fall into groups, and the lake term is a sum over days and
  # groups of the sum of squares of sum_i sqrt(c_i) * y_i -- unlike the totals'
  # between-day covariances, which can fail to form a valid matrix.
  # Sections that offset exactly sum to a true zero, which rounding can leave a
  # hair below it; given the structure above, any negative is rounding.
  secs <- as.character(result_df[[design$section_col]][present])
  within <- section_within_day_cross_covariance(design, target, secs)
  sqrt(max(0, sum(result_df$se_within[present]^2) + sum(vapply(within$cov, sum, numeric(1L)))))
}

#' Refuse a shared-count-times declaration that cannot be honoured
#'
#' Internal. One copy of the refusals, shared by the effort lake row and the
#' product totals' cross-section covariance, so the two cannot accept different
#' designs.
#'
#' @param design A sectioned `creel_design` with counts attached.
#' @return `invisible(NULL)`; aborts otherwise.
#' @keywords internal
#' @noRd
check_shared_count_times <- function(design) {
  if (is.null(design$within_day_counts)) {
    creel_abort(
      c(
        "{.code shared_count_times = TRUE} cannot be honoured: the counts carry no per-occasion values.",
        "x" = "Sections can only be paired at each occasion when the raw counts are kept.",
        "i" = "Pass {.arg count_time_col} to {.fn add_counts}, or leave \
               {.code shared_count_times = FALSE} to treat the sections as independent."
      ),
      class = "creel_error_shared_times_unpooled"
    )
  }
  # The covariance is taken stratum by stratum. With the section among the strata each
  # section is its own stratum, so no call ever holds two of them and the
  # declaration would silently do nothing. It would also be a different model:
  # strata are sampled independently, so each section would have its own sampled
  # days rather than a day counted in both. Refused rather than ignored.
  if (design$section_col %in% design$strata_cols) {
    creel_abort(
      c(
        "{.code shared_count_times = TRUE} is not supported when the section is also a stratum.",
        "x" = "{.field {design$section_col}} is among the design strata ({.field {design$strata_cols}}).",
        "i" = "Strata are sampled independently, so sections that are strata do not share sampled \
               days or count times; there is no cross-section covariance to add.",
        "i" = "Leave {.code shared_count_times = FALSE}, or register the section outside \
               {.arg strata}."
      ),
      class = "creel_error_shared_times_section_strata"
    )
  }
  # Units finer than the section (angler type, say) need pairing at two levels:
  # the units within each section first, then the sections across the lake.
  # Only the second is implemented, and each section's several units at one
  # occasion would leave its days unpaired. Refused until both levels are
  # handled, rather than quietly reported as independent.
  key_cols <- within_day_key_cols(design$within_day_var) # nolint: object_usage_linter
  finer <- setdiff(key_cols, c(design$psu_col, design$strata_cols, design$section_col))
  if (length(finer) > 0L) {
    creel_abort(
      c(
        "{.code shared_count_times = TRUE} is not supported with count units finer than the section.",
        "x" = "The counts are keyed by {.field {finer}} as well as the section.",
        "i" = "The within-day covariance would need the units paired within each section and then \
               the sections paired across the lake; only the second level is implemented.",
        "i" = "Leave {.code shared_count_times = FALSE} to treat the sections as independent."
      ),
      class = "creel_error_shared_times_finer_units"
    )
  }
  invisible(NULL)
}

#' Per-section effort estimation orchestrator (Phase 39 logic)
#'
#' Dispatched from estimate_effort() when design$sections is non-NULL.
#' Loops over registered sections, calls rebuild_counts_survey() + estimate_effort_total()
#' per section, handles missing sections, aggregates to lake total via
#' aggregate_section_totals(), and returns a creel_estimates object.
#'
#' @param design A creel_design object with sections slot set by add_sections()
#' @param variance_method Character(1) — "taylor", "bootstrap", or "jackknife"
#' @param conf_level Numeric confidence level
#' @param aggregate_sections Logical — append .lake_total row?
#' @param method Character(1) — "correlated" or "independent"
#' @param missing_sections Character(1) — "warn" or "error"
#'
#' @return A creel_estimates S3 object with method = "total-sections"
#'
#' @keywords internal
#' @noRd
estimate_effort_sections <- function(
  design,
  variance_method,
  conf_level,
  aggregate_sections,
  method,
  missing_sections,
  target = "sampled_days"
) {
  # NULL guard (defensive; dispatch should prevent this firing)
  if (is.null(design[["sections"]])) {
    stop("sections dispatch called on non-section design")
  }

  section_col <- design[["section_col"]]
  registered_sections <- design$sections[[section_col]]
  present_sections <- unique(design$counts[[section_col]])
  absent_sections <- setdiff(registered_sections, present_sections)

  # Handle missing sections
  if (length(absent_sections) > 0) {
    n_absent <- length(absent_sections) # nolint: object_usage_linter
    if (missing_sections == "error") {
      creel_abort(c(
        "{n_absent} missing section(s) in count data.",
        "x" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "All registered sections must have count observations, or use {.arg missing_sections = 'warn'}."
      ))
    } else {
      creel_warn(c(
        "{n_absent} missing section(s) in count data.",
        "!" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "Inserting NA row(s) with {.field data_available = FALSE}."
      ),
      class = c("creel_warning_missing_sections", "creel_warning")
      )
    }
  }

  # Identify count variable (same logic as estimate_effort_total)
  counts_data <- design$counts
  count_var <- resolve_count_col( # nolint: object_usage_linter
    counts = counts_data,
    excluded = c(design$date_col, design$strata_cols, design$psu_col, section_col),
    count_col = design$count_col
  )
  count_formula <- stats::reformulate(count_var)
  section_formula <- stats::reformulate(section_col)

  # Full-design survey, used for the lake-wide aggregation and as the design
  # each section's share of the lake total is estimated on.
  #
  # Routed through get_effort_target_design() rather than reading design$survey
  # directly (GH #231). `estimate_effort()` currently aborts for a sectioned
  # design whenever `target != "sampled_days"`, and for that target the helper
  # returns design$survey unchanged, so this is behaviour-preserving today. It
  # matters when the abort is lifted: reading the raw survey there would compute
  # sampled-day quantities and label them with the caller's expanded target,
  # which is estimand mislabelling rather than an arithmetic error.
  full_svy_design <- get_variance_design( # nolint: object_usage_linter
    get_effort_target_design(design, target), # nolint: object_usage_linter
    variance_method
  )

  # Loop over registered sections
  section_rows <- vector("list", length(registered_sections))
  names(section_rows) <- registered_sections
  sec_expansion_se <- vector("list", length(registered_sections))
  names(sec_expansion_se) <- registered_sections
  sec_decomposition <- vector("list", length(registered_sections))
  names(sec_decomposition) <- registered_sections
  # Each section row's interval df, in row order (GH #585): its own design's.
  sec_row_df <- stats::setNames(as.list(rep(NA_real_, length(registered_sections))), registered_sections)

  for (sec in registered_sections) {
    if (sec %in% absent_sections) {
      # Build NA row for missing section
      section_rows[[sec]] <- tibble::tibble(
        !!section_col := sec,
        estimate = NA_real_,
        se = NA_real_,
        se_between = NA_real_,
        se_within = NA_real_,
        ci_lower = NA_real_,
        ci_upper = NA_real_,
        n = 0L,
        se_basis = NA_character_,
        prop_of_lake_total = NA_real_,
        se_prop_of_lake_total = NA_real_,
        data_available = FALSE
      )
    } else {
      # Build filtered section design and estimate
      sec_design <- suppressWarnings(rebuild_counts_survey(design, sec)) # nolint: object_usage_linter
      # `target` forwarded rather than left at the positional default (GH #231).
      # The object this function returns is labelled with the caller's target,
      # so a per-section estimate computed against a different one would carry a
      # sampled-day number under a period-total label.
      sec_result <- estimate_effort_total( # nolint: object_usage_linter
        sec_design,
        variance_method,
        conf_level,
        target = target
      )
      row <- sec_result$estimates
      # A party-size estimate shared across sections is one random quantity
      # common to all of them, so aggregating to the lake row needs each
      # section's own component and decomposition, not only its `se` (GH #230).
      sec_expansion_se[[sec]] <- sec_result$se_expansion
      sec_decomposition[[sec]] <- sec_result$expansion_decomposition
      sec_row_df[[sec]] <- sec_result$ci_df
      # Ratio and its standard error from one `svyratio()` call, not a bare
      # division reported beside a separately computed SE (GH #231, GH #134).
      # Numerator and denominator are correlated survey estimates over the same
      # design, which is the correlation `svyratio()` handles and a hand-rolled
      # delta method here would have to reproduce.
      prop_ratio <- section_prop_of_lake( # nolint: object_usage_linter
        full_svy_design,
        count_var,
        section_col,
        sec
      )
      prop <- prop_ratio$estimate
      prop_se <- prop_ratio$se
      # An unknown count leaves the share unknown; svyratio() reports its SE
      # as NaN there, and an unknown SE is NA (GH #566).
      if (is.na(prop)) prop_se <- NA_real_
      section_rows[[sec]] <- tibble::tibble(
        !!section_col := sec,
        estimate = row$estimate,
        se = row$se,
        se_between = row$se_between,
        se_within = row$se_within,
        ci_lower = row$ci_lower,
        ci_upper = row$ci_upper,
        n = row$n,
        se_basis = row$se_basis,
        prop_of_lake_total = prop,
        se_prop_of_lake_total = prop_se,
        data_available = TRUE
      )
    }
  }

  # Combine section rows
  result_df <- dplyr::bind_rows(section_rows)
  row_ci_df <- unlist(sec_row_df[registered_sections], use.names = FALSE)

  # Within-day terms as the lake row sees them (GH #599): a stratum the pooled
  # design leaves uncorrected contributes none, from any section.
  lake_wd_design <- lake_within_day_design(design)
  lake_wd_trimmed <- !identical(lake_wd_design$within_day_var, design$within_day_var)
  present_secs <- as.character(result_df[[section_col]][result_df$data_available])
  lake_wd <- if (is.null(design$within_day_var) || length(present_secs) == 0L) {
    NULL
  } else {
    lake_section_within_day(lake_wd_design, present_secs, target)
  }

  # A section's share takes the within-day part of its uncertainty too
  # (GH #599); the svyratio() SE is the day-to-day part alone.
  if (!is.null(lake_wd)) {
    lake_sum <- sum(result_df$estimate[result_df$data_available])
    for (r in which(result_df$data_available)) {
      sec <- as.character(result_df[[section_col]][r])
      p_r <- result_df$prop_of_lake_total[r]
      if (is.na(p_r) || is.na(result_df$se_prop_of_lake_total[r]) || is.na(lake_sum) || lake_sum <= 0) next
      result_df$se_prop_of_lake_total[r] <- sqrt(
        result_df$se_prop_of_lake_total[r]^2 + share_within_day_var(p_r, lake_sum, sec, lake_wd)
      )
    }
  }

  # Row-aligned party-size component. Each section's row is a single total, so
  # it carries just its own contribution; the lake row's combined one is
  # appended with the row below. `rate` is 1 throughout -- unlike the product
  # totals, an effort component is already on the reported scale -- so the
  # section's `se_expansion` is its contribution unmultiplied.
  expansion_vec <- section_expansion_vector(sec_expansion_se) # nolint: object_usage_linter
  decomposition_list <- section_decomposition_list(sec_decomposition) # nolint: object_usage_linter
  se_expansion <- if (is.null(expansion_vec)) NULL else unname(expansion_vec)
  # `new_creel_estimates()` states the invariant: one entry per row of
  # `estimates`, and NULL exactly when `se_expansion` is. Returning a component
  # without the decomposition it was summed from broke that (GH #230).
  #
  # `compute_expansion_var_contribution()` attaches the decomposition on every
  # path that returns a component, so the two are non-NULL together and the
  # fallback below is unreachable today. It is written as a fill rather than a
  # branch anyway: a list of the right length with empty entries keeps the count
  # aligned to the rows whatever arrives, where a branch would have to choose
  # between a short list and no list, and both break the invariant silently.
  expansion_decomposition <- if (is.null(expansion_vec)) {
    NULL
  } else {
    unname(decomposition_list %||% vector("list", length(expansion_vec)))
  }

  # Append .lake_total row if requested
  if (aggregate_sections) {
    # Use only present sections for aggregation
    present_design_svy <- full_svy_design
    # Filter to present sections only for the section formula (absent sections skipped)
    agg <- suppressWarnings(aggregate_section_totals(
      # nolint: object_usage_linter
      by_formula = section_formula,
      full_design_svy = present_design_svy,
      count_formula = count_formula,
      method = method
    ))
    lake_est <- agg$estimate

    # aggregate_section_totals() is a pure survey aggregation, so agg$se carries
    # the between-day component and its across-section covariance and nothing
    # else, while every section row above reports
    # sqrt(var_between + var_within). Two definitions of variance in one column
    # made the lake SE smaller than that of any section it contains (GH #228).
    #
    # The within-day (Rasmussen 1998) component is second-stage sampling error
    # within a unit, so on a shared day it is independent across sections and
    # the per-section components add. The between-day covariance the sections do
    # share is already inside agg$se.
    #
    # Absent sections are excluded by `data_available`, not by dropping NAs: a
    # section that reported no within-day component and one that has none are
    # different states, and only the first may leave the sum. A present section
    # holding NA therefore carries through to an NA lake `se`, which says the
    # total is unavailable rather than offering the between-day figure alone as
    # though it were complete.
    lake_se_between <- agg$se
    lake_se_within <- if (lake_wd_trimmed) {
      # A stratum some section counted once is uncorrected in the pooled design,
      # so no section adds a within-day term there (GH #599, as #405).
      if (anyNA(result_df$se_within[result_df$data_available])) {
        NA_real_
      } else {
        sqrt(max(0, sum(lake_wd$var) + sum(lake_wd$cov)))
      }
    } else if (isTRUE(design$shared_count_times)) {
      shared_times_lake_se_within(design, result_df, target) # nolint: object_usage_linter
    } else {
      sqrt(sum(result_df$se_within[result_df$data_available]^2))
    }

    # The party-size component is the third term, and it was missing here for
    # the same reason the within-day one was: `agg$se` is a survey aggregation
    # and knows nothing about a multiplier estimated outside the design. The
    # lake `se` did not depend on `party_size_se` at all while both section
    # rows did (GH #230).
    #
    # Combined through `combine_section_variances()`, the same helper the three
    # `estimate_total_*_sections()` twins share, so the three-way structure
    # classification cannot drift away from theirs. `rate` is 1 because an
    # effort component is already on the reported scale, and
    # `expansion_in_section_var = FALSE` because the base below is the
    # between-day and within-day components only.
    present <- as.character(result_df[[section_col]][result_df$data_available])
    lake_base_var <- lake_se_between^2 + lake_se_within^2
    lake_se <- sqrt(lake_base_var)
    if (!is.null(expansion_vec)) {
      contrib <- expansion_vec[present]
      decomp_present <- if (is.null(decomposition_list)) NULL else decomposition_list[present]
      # A vector of ones, not the scalar 1: `exact_expansion_var()` guards on
      # `length(decomposition) != length(rate)` and would refuse a resolvable
      # "partial" geometry on the length check alone, warning and returning NA
      # for a combination it could have done exactly.
      unit_rate <- rep(1, length(contrib))
      lake <- combine_section_variances( # nolint: object_usage_linter
        design,
        section_var = lake_base_var,
        rate = unit_rate,
        expansion_se = contrib,
        decomposition = decomp_present,
        expansion_in_section_var = FALSE
      )
      lake_se <- lake$se
      se_expansion <- c(se_expansion, lake$component %||% NA_real_)
      expansion_decomposition <- c(
        expansion_decomposition,
        # `unit_rate`, not `contrib`: the decomposition already holds each
        # group's contribution on the effort scale, so multiplying by the
        # section's own component would square it.
        list(combine_section_decompositions(unit_rate, decomp_present)) # nolint: object_usage_linter
      )
    }

    # A lake total that includes an unknown count is unknown in every part
    # (GH #566). The between-section aggregation runs on the survey design as
    # attached, where survey can report a numeric SE beside the NA total.
    if (is.na(lake_est)) {
      lake_se_between <- lake_se_within <- lake_se <- NA_real_
      if (!is.null(expansion_vec)) {
        se_expansion[length(se_expansion)] <- NA_real_
        expansion_decomposition[[length(expansion_decomposition)]] <-
          expansion_decomposition[[length(expansion_decomposition)]] * NA_real_
      }
    }

    # CI for lake total using full-design df
    df <- as.numeric(survey::degf(full_svy_design))
    alpha <- 1 - conf_level
    t_crit <- qt(1 - alpha / 2, df = df)
    lake_ci_lower <- lake_est - t_crit * lake_se
    lake_ci_upper <- lake_est + t_crit * lake_se

    lake_row <- tibble::tibble(
      !!section_col := ".lake_total",
      estimate = lake_est,
      se = lake_se,
      se_between = lake_se_between,
      se_within = lake_se_within,
      ci_lower = lake_ci_lower,
      ci_upper = lake_ci_upper,
      n = nrow(design$counts),
      # The lake is the sum of its sections: one kind if they agree, else mixed.
      se_basis = if (lake_wd_trimmed) {
        # Read off the pooled design, which is what the lake SE is now built on
        # in those strata (GH #599).
        effort_se_basis(design, target) # nolint: object_usage_linter
      } else {
        kinds <- unique(stats::na.omit(result_df$se_basis))
        if (length(kinds) == 1L) kinds else "mixed"
      },
      prop_of_lake_total = 1.0,
      # A true structural zero, not an unpropagated component: the lake total's
      # share of itself is exactly 1 by construction and was never estimated.
      # `NA` here would claim the quantity is unknown, which is the opposite of
      # what holds.
      se_prop_of_lake_total = 0,
      data_available = TRUE
    )
    result_df <- dplyr::bind_rows(result_df, lake_row)
    row_ci_df <- c(row_ci_df, if (is.na(lake_est)) NA_real_ else df)
  }

  # Return creel_estimates object
  new_creel_estimates(
    # nolint: object_usage_linter
    estimates = result_df,
    method = "total-sections",
    ci_df = row_ci_df,
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = NULL,
    effort_target = target,
    unit = design$effort_unit,
    se_expansion = se_expansion,
    expansion_decomposition = expansion_decomposition
  )
}

#' Ungrouped total estimation (Phase 4 logic)
#'
#' @keywords internal
#' @noRd
estimate_effort_total <- function(design, variance_method, conf_level, target = "sampled_days") {
  # Identify the count variable (resolved and stored by add_counts())
  counts_data <- design$counts
  count_var <- resolve_count_col( # nolint: object_usage_linter
    counts = counts_data,
    excluded = c(design$date_col, design$strata_cols, design$psu_col),
    count_col = design$count_col
  )

  # Warn (not abort) if all count values are NA — result will be NA
  if (all(is.na(counts_data[[count_var]]))) {
    creel_warn(c(
      "All values in count column {.field {count_var}} are {.val NA}.",
      "i" = "The effort estimate will be {.val NA}.",
      "i" = paste0(
        "Check that counts were attached correctly via ",
        "{.fn add_counts}."
      )
    ),
    class = c("creel_warning_all_counts_na", "creel_warning")
    )
  }

  # An unknown count makes the total unknown, with every SE part unknown too
  # (GH #566, as camera designs since #215). survey does not do that on its
  # own: with no finite-population correction svytotal() returns an NA total
  # beside a numeric SE, and the replicate methods abort. The survey call is
  # given 0 for the unknown counts and the result is set to NA afterwards.
  reported_design <- design
  na_count <- is.na(counts_data[[count_var]])
  if (any(na_count)) {
    design <- fill_unknown_counts(design, count_var)
  }

  # Create formula
  count_formula <- stats::reformulate(count_var)

  # Get appropriate survey design for variance method and target
  target_design <- get_effort_target_design(design, target) # nolint: object_usage_linter
  svy_design <- get_variance_design(target_design, variance_method) # nolint: object_usage_linter

  # Call survey::svytotal (suppress expected survey package warnings)
  svy_result <- wrap_survey_call(survey::svytotal(count_formula, svy_design))
  estimate <- as.numeric(coef(svy_result))

  # Between-day variance (from survey package)
  var_between <- as.numeric(survey::SE(svy_result))^2
  se_between <- sqrt(var_between)

  # Detect degenerate bootstrap replicate design (single-PSU strata)
  if (is.nan(se_between) && variance_method == "bootstrap") {
    creel_abort(
      c(
        paste0(
          "Bootstrap variance is {.val NaN} \u2014 one or more strata have ",
          "only 1 PSU."
        ),
        "x" = paste0(
          "Bootstrap resampling requires at least 2 PSUs ",
          "(sampled days) per stratum."
        ),
        # Not "use variance = 'taylor'": Taylor refuses a one-PSU stratum too
        # (#503).
        "i" = paste0(
          "Increase the sampling rate, or combine sparse strata before ",
          "estimation."
        )
      ),
      class = "creel_error_single_psu"
    )
  }

  # Within-day variance contribution (Rasmussen 1998; 0 when K_bar = 1)
  var_within <- compute_within_day_var_contribution(design, by_vars = NULL, target = target) # nolint: object_usage_linter
  se_within <- sqrt(var_within)

  # Party-size expansion contribution (GH #121); NULL when no SE was supplied
  var_expansion_raw <- compute_expansion_var_contribution(design, svy_design, by_vars = NULL) # nolint: object_usage_linter
  expansion_decomposition <- attr(var_expansion_raw, "decomposition")
  # Stripped to a bare number before it reaches any arithmetic. The
  # decomposition rides on the attribute, and R propagates attributes through
  # `+` and `sqrt()`, so leaving it attached would stamp it onto `total_var`
  # and then onto the reported `se`.
  var_expansion <- if (is.null(var_expansion_raw)) NULL else as.numeric(var_expansion_raw)

  # An aerial count becomes effort only through h_open * a / v (GH #470). The
  # estimate and every count-scale component scale exactly; the shared a and v
  # uncertainty is not added here but once by whoever reports the quantity.
  aerial <- aerial_effort_scale(design) # nolint: object_usage_linter
  if (!is.null(aerial)) {
    k <- aerial$multiplier
    estimate <- estimate * k
    var_between <- var_between * k^2
    se_between <- se_between * k
    var_within <- var_within * k^2
    se_within <- se_within * k
    if (!is.null(var_expansion)) {
      var_expansion <- var_expansion * k^2
    }
    if (!is.null(expansion_decomposition)) {
      expansion_decomposition <- lapply(expansion_decomposition, function(x) x * k)
    }
  }
  se_expansion <- if (is.null(var_expansion)) NULL else sqrt(var_expansion)

  # Combined SE and CI (recomputed from total variance)
  total_var <- var_between + var_within + (var_expansion %||% 0)
  se <- sqrt(total_var)

  # Degrees of freedom: use survey package df (Taylor series linearization)
  df <- as.numeric(survey::degf(svy_design))
  alpha <- 1 - conf_level
  t_crit <- qt(1 - alpha / 2, df = df)
  ci_lower <- estimate - t_crit * se
  ci_upper <- estimate + t_crit * se

  n <- nrow(counts_data)

  if (any(na_count)) {
    estimate <- NA_real_
    se <- se_between <- se_within <- ci_lower <- ci_upper <- NA_real_
    if (!is.null(se_expansion)) se_expansion[] <- NA_real_
    if (!is.null(expansion_decomposition)) {
      expansion_decomposition <- lapply(expansion_decomposition, function(x) x * NA_real_)
    }
  }

  # Build estimates tibble
  estimates_df <- tibble::tibble(
    estimate = estimate,
    se = se,
    se_between = se_between,
    se_within = se_within,
    ci_lower = ci_lower,
    ci_upper = ci_upper,
    n = n,
    se_basis = effort_se_basis(design, target)
  )

  # Return creel_estimates object
  result <- new_creel_estimates(
    # nolint: object_usage_linter
    estimates = estimates_df,
    method = "total",
    ci_df = df,
    variance_method = variance_method,
    design = reported_design,
    conf_level = conf_level,
    by_vars = NULL,
    effort_target = target,
    # count x h_open is angler-hours (as estimate_effort_aerial() reports).
    # add_counts() records that as effort_unit since GH #478; stated here as
    # well so a design attached before then still reports it.
    unit = if (is.null(aerial)) design$effort_unit else "angler-hours",
    se_expansion = se_expansion,
    expansion_decomposition = expansion_decomposition,
    aerial_calibration_rel_var = aerial$rel_var
  )
  result
}

#' A copy of the design whose unknown counts are 0, for the survey call
#'
#' Internal (GH #566). The estimators set every total that includes an unknown
#' count to NA afterwards; the zeros only keep `survey` from returning a
#' numeric SE beside an NA total, or aborting on the replicate methods.
#'
#' @param design A creel_design with counts attached.
#' @param count_var The count column.
#' @return The design, with `counts` filled and `survey` rebuilt.
#' @keywords internal
#' @noRd
fill_unknown_counts <- function(design, count_var) {
  # Not "unknown means zero": the zeros never reach a reported number. Every
  # total, group or section that includes one of these rows is set to NA by
  # the caller, and a total that does not include them takes nothing from them
  # (a domain total multiplies another domain's rows by 0).
  design$counts[[count_var]][is.na(design$counts[[count_var]])] <- 0
  design$survey <- construct_survey_design(design) # nolint: object_usage_linter
  design
}

#' Grouped total estimation using svyby (Phase 5 logic)
#'
#' @keywords internal
#' @noRd
estimate_effort_grouped <- function(
  design,
  by_vars,
  variance_method,
  conf_level,
  target = "sampled_days",
  include_calibration = FALSE
) {
  counts_data <- design$counts

  refuse_reserved_effort_names(design, by_vars) # nolint: object_usage_linter

  # Tier 2 validation for groups
  warn_tier2_group_issues(design, by_vars) # nolint: object_usage_linter

  # Identify the count variable
  count_var <- resolve_count_col( # nolint: object_usage_linter
    counts = counts_data,
    excluded = c(design$date_col, design$strata_cols, design$psu_col),
    count_col = design$count_col
  )

  # An unknown count makes its group's total unknown, with every SE part
  # unknown (GH #566); the other groups are unaffected, since a domain total
  # takes nothing from another domain's rows. The survey call is given 0 for
  # the unknown counts and the affected groups are set to NA afterwards.
  reported_design <- design
  na_count <- is.na(counts_data[[count_var]])
  na_group_keys <- unique(group_key(counts_data[na_count, , drop = FALSE], by_vars)) # nolint: object_usage_linter
  if (any(na_count)) {
    design <- fill_unknown_counts(design, count_var)
  }

  # Build formulas for svyby
  count_formula <- stats::reformulate(count_var)
  by_formula <- stats::reformulate(by_vars)

  # Get appropriate survey design for variance method and target
  target_design <- get_effort_target_design(design, target) # nolint: object_usage_linter
  svy_design <- get_variance_design(target_design, variance_method) # nolint: object_usage_linter

  # svyby() expands each sampled day by its stratum's N_h / n_h and credits it to
  # its own group, so a stratum x group cell holding calendar days but no sampled
  # day gets nothing and its days are credited to the stratum's other groups. A
  # Labor Day stratum straddling August and September, sampled only on its
  # August days, put 285 angler-hours into August against a true 190 and none
  # into September -- no row, no warning (GH #421). Only an expanded target
  # claims those days; `sampled_days` does not.
  if (!identical(target, "sampled_days")) {
    cal_by <- setdiff(intersect(by_vars, names(design$calendar)), design$strata_cols)
    if (length(cal_by) > 0) {
      refuse_unsampled_cells(design, cell_cols = c(design$strata_cols, cal_by))
    }
  }

  # An unknown group has to survive svyby(), which drops NA rows silently.
  # Grouping counts whose gear was unrecorded on three days returned 662.5
  # angler-hours across the reported groups against an ungrouped total of 773 --
  # 110.5 hours, 14% of the fishery, gone with no warning and no row to show for
  # it (GH #317). Promoting NA to a level of its own makes svyby report it, so
  # the parts sum back to the whole. The level is `NA_character_`, not the
  # string "NA", so a group genuinely labelled "NA" stays a different group.
  svy_design <- promote_na_groups(svy_design, by_vars) # nolint: object_usage_linter

  # Call survey::svyby (suppress expected survey package warnings)
  svy_result <- wrap_survey_call(survey::svyby(
    formula = count_formula,
    by = by_formula,
    design = svy_design,
    FUN = survey::svytotal,
    vartype = c("se", "ci"),
    ci.level = conf_level,
    keep.names = FALSE
  ))

  # Extract estimate columns from svyby result
  # When keep.names = FALSE, svyby returns: count_var, "se", "ci_l", "ci_u"
  estimate <- svy_result[[count_var]]

  # Between-day variance per group (from svyby "se" column)
  se_between_vec <- svy_result[["se"]]
  var_between_vec <- se_between_vec^2

  # Within-day variance per group (Rasmussen 1998; named vector keyed by group)
  var_within_named <- compute_within_day_var_contribution(
    design,
    by_vars = by_vars,
    target = target
  ) # nolint: object_usage_linter

  # Build group keys for the svyby result rows to match var_within_named names.
  # Same helper as the producer; see group_key() for why the unknown group needs
  # a sentinel rather than either base idiom.
  result_group_keys <- group_key(svy_result, by_vars) # nolint: object_usage_linter

  # Match within-day variance to svyby row order
  if (length(var_within_named) >= 1 && !is.null(names(var_within_named))) {
    var_within_vec <- as.numeric(var_within_named[match(result_group_keys, names(var_within_named))])
    # Testing the KEY, not the value, exactly as the expansion branch below
    # does. An absent key means the group has no sampled unit carrying a
    # within-day component, so zero. A present key holding NA would mean the
    # component is unknown, and must stay NA rather than become a confident
    # zero -- a variance of 0 and a variance that never propagated are not the
    # same claim (GH #317).
    absent_within <- !(result_group_keys %in% names(var_within_named))
    var_within_vec[absent_within] <- 0
  } else {
    var_within_vec <- rep(as.numeric(var_within_named), length(estimate))
  }

  # Party-size expansion contribution per group (GH #121); NULL when no SE
  var_expansion_named <- compute_expansion_var_contribution(design, svy_design, by_vars = by_vars) # nolint: object_usage_linter
  if (is.null(var_expansion_named)) {
    var_expansion_vec <- rep(0, length(estimate))
    se_expansion <- NULL
    expansion_decomposition <- NULL
  } else {
    var_expansion_vec <- as.numeric(var_expansion_named[match(result_group_keys, names(var_expansion_named))])
    # An absent key means the group contributed no expanded boats, so zero. A
    # present key holding NA means the multiplier's uncertainty is unknown and
    # must stay NA. Testing the key, not the value, keeps the two apart.
    absent <- !(result_group_keys %in% names(var_expansion_named))
    var_expansion_vec[absent] <- 0
    se_expansion <- sqrt(var_expansion_vec)
    # Aligned to the result rows exactly as `se_expansion` is, so the two stay
    # addressable by the same index downstream. An absent key contributed
    # nothing, which is an empty set of groups rather than a missing one.
    decomp_named <- attr(var_expansion_named, "decomposition")
    expansion_decomposition <- lapply(
      seq_along(result_group_keys),
      function(i) {
        if (absent[[i]]) numeric(0) else decomp_named[[match(result_group_keys[[i]], names(decomp_named))]]
      }
    )
  }

  # Aerial counts become effort through h_open * a / v (GH #470); see
  # estimate_effort_total(). Each group's own SE carries the shared a and v
  # term only when the groups are themselves the reported quantity
  # (`include_calibration`, for estimate_effort(by = )). A total built from
  # these rows adds it once after summing, so here it is left out.
  aerial <- aerial_effort_scale(design) # nolint: object_usage_linter
  var_calibration_vec <- 0
  se_components_grouped <- NULL
  if (!is.null(aerial)) {
    k <- aerial$multiplier
    estimate <- estimate * k
    se_between_vec <- se_between_vec * k
    var_between_vec <- var_between_vec * k^2
    var_within_vec <- var_within_vec * k^2
    var_expansion_vec <- var_expansion_vec * k^2
    if (!is.null(se_expansion)) {
      se_expansion <- se_expansion * k
    }
    if (!is.null(expansion_decomposition)) {
      expansion_decomposition <- lapply(expansion_decomposition, function(x) x * k)
    }
    if (include_calibration) {
      calib <- aerial_calibration_components(design, estimate) # nolint: object_usage_linter
      var_calibration_vec <- calib$var
      se_components_grouped <- c(
        list(count_sampling = se_between_vec, within_day = sqrt(var_within_vec)),
        calib$components
      )
    }
  }

  # Combined SE per group
  total_var_vec <- var_between_vec + var_within_vec + var_expansion_vec + var_calibration_vec
  se <- sqrt(total_var_vec)
  se_between <- se_between_vec
  se_within <- sqrt(var_within_vec)

  # Recompute CI from combined variance (not from svyby ci_l/ci_u). Each
  # group its own domain's df: its sampled days minus its strata (GH #705).
  df_val <- design_df(svy_design, by_vars, result_group_keys) # nolint: object_usage_linter
  ci <- design_t_ci(estimate, se, conf_level, df_val, group_labels(svy_result, by_vars))
  ci_lower <- ci$lower
  ci_upper <- ci$upper

  # Per-group sample sizes, counted on the same key the estimates are matched
  # by. `aggregate(.count ~ ., ...)` was used here, and the formula method
  # drops NA rows by default -- so the unknown group, which now HAS a row in the
  # result, arrived with n = NA beside a real estimate (GH #317). Counting the
  # keys avoids both that and the merge, which could reorder the rows the
  # estimates are already aligned to.
  n_by_key <- table(group_key(counts_data, by_vars))
  group_n <- as.integer(n_by_key[match(result_group_keys, names(n_by_key))])
  # A group svyby reported but the counts do not contain has no sampled units,
  # which is a count of zero rather than an unknown one.
  group_n[is.na(group_n)] <- 0L

  # Build result tibble with group columns first, then estimates
  # Start with group columns from svyby result (preserves factor levels)
  # The factor promote_na_groups() needed is an implementation detail of the
  # svyby() call; the reported column gets its own type back (GH #321).
  estimates_df <- restore_group_types(svy_result[by_vars], counts_data, by_vars) # nolint: object_usage_linter
  estimates_df$estimate <- estimate
  estimates_df$se <- se
  estimates_df$se_between <- se_between
  estimates_df$se_within <- se_within
  estimates_df$ci_lower <- ci_lower
  estimates_df$ci_upper <- ci_upper
  estimates_df$n <- group_n
  estimates_df$se_basis <- effort_se_basis(design, target, by_vars, result_group_keys)

  unknown <- result_group_keys %in% na_group_keys
  if (any(unknown)) {
    for (col in c("estimate", "se", "se_between", "se_within", "ci_lower", "ci_upper")) {
      estimates_df[[col]][unknown] <- NA_real_
    }
    if (!is.null(se_expansion)) se_expansion[unknown] <- NA_real_
    if (!is.null(expansion_decomposition)) {
      expansion_decomposition[unknown] <- lapply(expansion_decomposition[unknown], function(x) x * NA_real_)
    }
    if (!is.null(se_components_grouped)) {
      se_components_grouped <- lapply(se_components_grouped, function(x) {
        if (length(x) == length(unknown)) x[unknown] <- NA_real_
        x
      })
    }
  }

  # Convert to tibble and reorder columns (group cols, then estimate cols, then n)
  estimates_df <- tibble::as_tibble(estimates_df)
  col_order <- c(by_vars, "estimate", "se", "se_between", "se_within", "ci_lower", "ci_upper", "n", "se_basis")
  estimates_df <- estimates_df[col_order]

  # Return creel_estimates object
  result <- new_creel_estimates(
    # nolint: object_usage_linter
    estimates = estimates_df,
    # Each group its own domain df, as the interval above used (GH #705).
    ci_df = df_val,
    method = "total",
    variance_method = variance_method,
    design = reported_design,
    conf_level = conf_level,
    by_vars = by_vars,
    effort_target = target,
    unit = if (is.null(aerial)) design$effort_unit else "angler-hours",
    se_expansion = se_expansion,
    expansion_decomposition = expansion_decomposition,
    se_components = se_components_grouped,
    # Left for a total to add once after summing; NULL once it is already in `se`.
    aerial_calibration_rel_var = if (include_calibration) NULL else aerial$rel_var
  )
  result
}

#' Ungrouped CPUE estimation (ratio-of-means)
#'
#' @keywords internal
#' @noRd
estimate_cpue_total <- function(design, variance_method, conf_level, estimator = "ratio-of-means",
                                pool_by_effort = FALSE) {
  interviews_data <- design$interviews
  catch_col <- design$catch_col
  effort_col <- design$angler_effort_col

  # Filter out NA-effort interviews with warning (must precede zero-effort filter)
  na_effort <- is.na(interviews_data[[effort_col]])
  if (any(na_effort)) {
    n_na <- sum(na_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_na} interview{?s} with missing effort excluded from CPUE estimation.",
      "i" = "Interviews must have non-NA effort values for CPUE estimation."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!na_effort, , drop = FALSE]
  }

  # Filter out zero-effort interviews with warning
  zero_effort <- !is.na(interviews_data[[effort_col]]) & interviews_data[[effort_col]] == 0
  if (any(zero_effort)) {
    n_zero <- sum(zero_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_zero} interview{?s} with zero effort excluded from CPUE estimation.",
      "i" = "CPUE requires effort > 0 (catch/effort is undefined for effort = 0)."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!zero_effort, , drop = FALSE]
  }

  # Build temporary survey design from filtered data if filtering occurred.
  # Missing-effort rows count too: the original survey still holds them, and
  # svyratio() then returns NA after the warning said they were excluded
  # (GH #694). The harvest helpers already rebuild on both.
  if (any(na_effort) || any(zero_effort)) {
    # Get strata column(s) from original design
    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    base_survey <- build_interview_survey(interviews_data, strata = strata_formula, psu = interview_psu_col(design, interviews_data), frame = interview_day_frame(design)) # nolint: object_usage_linter
  } else {
    # No filtering needed - use original design
    base_survey <- design$interview_survey
  }
  # Strata pooled by this rate are weighted by their effort (GH #691).
  pool <- NULL
  if (pool_by_effort && !estimator %in% c("mor", "mortr")) {
    pool <- rate_strata_pooling(design, base_survey, catch_col, effort_col, NULL) # nolint: object_usage_linter
    if (!is.null(pool)) base_survey <- pool$svy
  }
  svy_design <- get_variance_design(base_survey, variance_method) # nolint: object_usage_linter

  # Determine method based on estimator
  if (estimator %in% c("mor", "mortr")) {
    # Mean-of-ratios: compute individual ratios, then take mean
    # Add ratio column to data
    interviews_data$cpue_ratio <- interviews_data[[catch_col]] / interviews_data[[effort_col]]
    # Party-size weights (GH #513): see mor_party_weights().
    mor_w <- mor_party_weights(design, interviews_data, "cpue_ratio")
    interviews_data <- mor_w$data

    # Rebuild survey design with ratio column included
    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    temp_survey <- build_interview_survey(interviews_data, strata = strata_formula, psu = interview_psu_col(design, interviews_data), frame = interview_day_frame(design)) # nolint: object_usage_linter
    if (pool_by_effort) {
      pool <- rate_strata_pooling( # nolint: object_usage_linter
        design, temp_survey,
        if (mor_w$weighted) ".mor_num" else "cpue_ratio",
        if (mor_w$weighted) ".mor_n" else NULL,
        NULL
      )
      if (!is.null(pool)) temp_survey <- pool$svy
    }
    svy_design <- get_variance_design(temp_survey, variance_method) # nolint: object_usage_linter

    svy_result <- mor_svy_estimate(svy_design, "cpue_ratio", mor_w$weighted)

    method_name <- if (estimator == "mortr") {
      "mean-of-ratios-truncated-cpue"
    } else {
      "mean-of-ratios-cpue"
    }
  } else {
    # Ratio-of-means: standard svyratio approach
    catch_formula <- stats::reformulate(catch_col)
    effort_formula <- stats::reformulate(effort_col)

    # Call survey::svyratio (suppress expected survey package warnings)
    svy_result <- with_defined_draws(suppressWarnings(
      draws_defined(survey::svyratio)(catch_formula, svy_design, denominator = effort_formula)
    ))

    method_name <- "ratio-of-means-cpue"
  }

  # Extract estimates
  estimate <- as.numeric(coef(svy_result))
  se <- as.numeric(survey::SE(svy_result))
  # Interview days minus strata: the interval's t df (GH #705).
  rate_df <- design_df(svy_design) # nolint: object_usage_linter
  ci <- design_t_ci(estimate, se, conf_level, rate_df, warn = is.null(pool))
  ci_lower <- ci$lower
  ci_upper <- ci$upper
  n <- nrow(interviews_data)

  # Build estimates tibble
  estimates_df <- tibble::tibble(
    estimate = estimate,
    se = se,
    ci_lower = ci_lower,
    ci_upper = ci_upper,
    n = n
  )
  # The effort weights are estimates too (GH #691).
  estimates_df <- rate_pooling_add_effort_var(estimates_df, pool, NULL, conf_level, rate_df) # nolint: object_usage_linter
  row_ci_df <- attr(estimates_df, "ci_df")
  attr(estimates_df, "ci_df") <- NULL # recorded in the slot, not on the table

  # Return appropriate creel_estimates object (MOR or standard)
  if (estimator %in% c("mor", "mortr")) {
    # Counts from the filtered frame, not the design: see mor_trip_counts().
    mor_counts <- mor_trip_counts(design, interviews_data) # nolint: object_usage_linter
    new_creel_estimates_mor(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = NULL,
      unit = rate_unit(design), # nolint: object_usage_linter
      estimator = estimator,
      n_incomplete = mor_counts$n_incomplete,
      n_total = mor_counts$n_total,
      mor_truncate_at = design$mor_truncate_at,
      mor_n_truncated = design$mor_n_truncated,
      use_trips = design$mor_use_trips
    )
  } else {
    new_creel_estimates(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = NULL,
      estimator = estimator,
      unit = rate_unit(design) # nolint: object_usage_linter
    )
  }
}

#' Grouped CPUE estimation using svyby + svyratio
#'
#' @keywords internal
#' @noRd
estimate_cpue_grouped <- function(
  design,
  by_vars,
  variance_method,
  conf_level,
  estimator = "ratio-of-means",
  covmat = FALSE,
  pool_by_effort = FALSE
) {
  interviews_data <- design$interviews
  catch_col <- design$catch_col
  effort_col <- design$angler_effort_col

  # Filter out NA-effort interviews with warning (must precede zero-effort filter)
  na_effort <- is.na(interviews_data[[effort_col]])
  if (any(na_effort)) {
    n_na <- sum(na_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_na} interview{?s} with missing effort excluded from CPUE estimation.",
      "i" = "Interviews must have non-NA effort values for CPUE estimation."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!na_effort, , drop = FALSE]
  }

  # Filter out zero-effort interviews with warning
  zero_effort <- !is.na(interviews_data[[effort_col]]) & interviews_data[[effort_col]] == 0
  if (any(zero_effort)) {
    n_zero <- sum(zero_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_zero} interview{?s} with zero effort excluded from CPUE estimation.",
      "i" = "CPUE requires effort > 0 (catch/effort is undefined for effort = 0)."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!zero_effort, , drop = FALSE]
  }

  # Nothing left to estimate from: refuse, as the ungrouped rate does, rather
  # than hand svyby() an empty survey (GH #694).
  if (nrow(interviews_data) == 0L) {
    creel_abort(
      c(
        "No interviews have a usable effort.",
        "x" = "Every interview's effort is missing or zero, so there is no rate to estimate.",
        "i" = "Check the effort column given to {.fn add_interviews}."
      ),
      class = c("creel_error_no_usable_effort", "creel_error_invalid_input")
    )
  }

  # Determine method based on estimator
  if (estimator %in% c("mor", "mortr")) {
    # Mean-of-ratios: add ratio column, and party-size weights (GH #513)
    interviews_data$cpue_ratio <- interviews_data[[catch_col]] / interviews_data[[effort_col]]
    mor_w <- mor_party_weights(design, interviews_data, "cpue_ratio")
    interviews_data <- mor_w$data
    method_name <- if (estimator == "mortr") {
      "mean-of-ratios-truncated-cpue"
    } else {
      "mean-of-ratios-cpue"
    }
  } else {
    method_name <- "ratio-of-means-cpue"
  }

  # Build temporary survey design from filtered data (or with ratio column for MOR)
  if (any(na_effort) || any(zero_effort) || estimator %in% c("mor", "mortr")) { # GH #694
    # Get strata column(s) from original design
    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    base_survey <- build_interview_survey(interviews_data, strata = strata_formula, psu = interview_psu_col(design, interviews_data), frame = interview_day_frame(design)) # nolint: object_usage_linter
  } else {
    # No filtering needed - use original design
    base_survey <- design$interview_survey
  }
  # Strata pooled by this rate are weighted by their effort (GH #691).
  pool <- NULL
  if (pool_by_effort) {
    mor <- estimator %in% c("mor", "mortr")
    pool <- rate_strata_pooling( # nolint: object_usage_linter
      design, base_survey,
      if (!mor) catch_col else if (mor_w$weighted) ".mor_num" else "cpue_ratio",
      if (!mor) effort_col else if (mor_w$weighted) ".mor_n" else NULL,
      by_vars
    )
    if (!is.null(pool)) base_survey <- pool$svy
  }
  svy_design <- get_variance_design(base_survey, variance_method, by = by_vars) # nolint: object_usage_linter

  # Build formulas for svyby
  by_formula <- stats::reformulate(by_vars)

  # An unknown group has to survive svyby(), which drops NA rows silently, the
  # same way the effort path now makes it survive (GH #317). Grouping 48
  # complete trips by a gear recorded on only 32 of them reported those 32 and
  # said nothing about the other 16 -- a third of the interviews, with no
  # warning and no row (GH #321).
  svy_design <- promote_na_groups(svy_design, by_vars) # nolint: object_usage_linter

  if (estimator %in% c("mor", "mortr")) {
    mor_fit <- mor_svyby_estimate(
      svy_design, "cpue_ratio", mor_w$weighted, by_formula, conf_level, covmat,
      warn = is.null(pool)
    )
    svy_result <- mor_fit$svy_result
    estimate <- mor_fit$estimate
    se <- mor_fit$se
    ci_lower <- mor_fit$ci_lower
    ci_upper <- mor_fit$ci_upper
    rate_df <- mor_fit$df
  } else {
    # Ratio-of-means: use svyby with svyratio
    catch_formula <- stats::reformulate(catch_col)
    effort_formula <- stats::reformulate(effort_col)

    svy_result <- wrap_survey_call(survey::svyby(
      formula = catch_formula,
      by = by_formula,
      design = svy_design,
      FUN = draws_defined(survey::svyratio, by_vars),
      denominator = effort_formula,
      vartype = c("se", "ci"),
      ci.level = conf_level,
      keep.names = FALSE,
      covmat = covmat,
      return.replicates = covmat && inherits(svy_design, "svyrep.design")
    ))

    # Extract estimate columns from svyby result
    # svyratio creates column named "catch_col/effort_col"
    ratio_col <- paste0(catch_col, "/", effort_col)
    se_col <- paste0("se.", ratio_col)
    estimate <- svy_result[[ratio_col]]
    se <- svy_result[[se_col]]
    # Each row its own domain's df: its interview days minus its strata (GH #705).
    rate_df <- design_df(svy_design, by_vars, group_key(svy_result, by_vars)) # nolint: object_usage_linter
    ci <- design_t_ci( # GH #703, #705
      estimate, se, conf_level, rate_df, group_labels(svy_result, by_vars), warn = is.null(pool)
    )
    ci_lower <- ci$lower
    ci_upper <- ci$upper
  }

  # Per-group sample sizes, counted on the same key the estimates are reported
  # under. `aggregate(.count ~ ., ...)` was used here, and the formula method
  # drops NA rows by default -- so the unknown group, which now HAS a row in
  # the result, would arrive with n = NA beside a real estimate (GH #317).
  # Counting the keys avoids both that and the merge, which could reorder the
  # rows the estimates are already aligned to.
  result_group_keys <- group_key(svy_result, by_vars) # nolint: object_usage_linter
  n_by_key <- table(group_key(interviews_data, by_vars))
  group_n <- as.integer(n_by_key[match(result_group_keys, names(n_by_key))])
  # Testing the KEY, not the value, exactly as the variance components do. An
  # absent key means svyby reported a group the interviews do not contain, so
  # it has no sampled units -- a count of zero rather than an unknown one.
  group_n[!(result_group_keys %in% names(n_by_key))] <- 0L

  # Build result tibble with group columns first, then estimates
  # Start with group columns from svyby result (preserves factor levels)
  # See restore_group_types(): the svyby() factor is undone on the way out.
  estimates_df <- restore_group_types(svy_result[by_vars], interviews_data, by_vars) # nolint: object_usage_linter
  estimates_df$estimate <- estimate
  estimates_df$se <- se
  estimates_df$ci_lower <- ci_lower
  estimates_df$ci_upper <- ci_upper

  estimates_df$n <- group_n
  # The effort weights are estimates too (GH #691).
  estimates_df <- rate_pooling_add_effort_var(estimates_df, pool, by_vars, conf_level, rate_df) # nolint: object_usage_linter
  row_ci_df <- attr(estimates_df, "ci_df")
  attr(estimates_df, "ci_df") <- NULL # recorded in the slot, not on the table

  # Convert to tibble and reorder columns (group cols, then estimate cols, then n)
  estimates_df <- tibble::as_tibble(estimates_df)
  col_order <- c(by_vars, "estimate", "se", "ci_lower", "ci_upper", "n")
  estimates_df <- estimates_df[col_order]

  # Return appropriate creel_estimates object (MOR or standard)
  out <- if (estimator %in% c("mor", "mortr")) {
    # Counts from the filtered frame, not the design: see mor_trip_counts().
    mor_counts <- mor_trip_counts(design, interviews_data) # nolint: object_usage_linter
    new_creel_estimates_mor(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = by_vars,
      unit = rate_unit(design), # nolint: object_usage_linter
      estimator = estimator,
      n_incomplete = mor_counts$n_incomplete,
      n_total = mor_counts$n_total,
      mor_truncate_at = design$mor_truncate_at,
      mor_n_truncated = design$mor_n_truncated,
      use_trips = design$mor_use_trips
    )
  } else {
    new_creel_estimates(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = by_vars,
      estimator = estimator,
      unit = rate_unit(design) # nolint: object_usage_linter
    )
  }
  if (covmat) {
    # The groups' covariance, in the row order of the estimates: groups
    # estimated from interviews on the same days are correlated (GH #664).
    out$rate_vcov <- svyby_rate_vcov(svy_result, se)
  }
  out
}

#' The groups' covariance matrix from a `svyby(covmat = TRUE)` result
#'
#' `vcov.svyby()` fails on a single group (it cannot set dimnames on the
#' scalar), whose covariance is its variance.
#'
#' On a replicate design `svrVar()` drops a draw from the whole matrix when any
#' one group has no estimate on it, so the covariances of the other groups
#' would be taken over only the draws where that group appeared (GH #673).
#' They are recomputed from every draw, and the undefined group's row and
#' column are `NA`, as its SE is.
#' @param svy_result A `svyby()` result computed with `covmat = TRUE`, and on a
#'   replicate design with `return.replicates = TRUE`.
#' @param se The groups' standard errors, in row order.
#' @return An unnamed square matrix, one row per group.
#' @keywords internal
#' @noRd
svyby_rate_vcov <- function(svy_result, se) {
  if (length(se) == 1L) {
    return(matrix(se^2, 1L, 1L))
  }
  reps <- attr(svy_result, "replicates")
  if (is.null(reps) || !anyNA(reps)) {
    return(unname(as.matrix(stats::vcov(svy_result))))
  }
  ok <- colSums(is.na(reps)) == 0L & !is.na(se)
  v <- matrix(NA_real_, length(se), length(se))
  if (any(ok)) {
    v[ok, ok] <- unname(as.matrix(survey::svrVar(
      reps[, ok, drop = FALSE], attr(reps, "scale"), attr(reps, "rscales"),
      mse = attr(reps, "mse"), coef = stats::coef(svy_result)[ok]
    )))
  }
  v
}

#' Cells whose effort is a known zero
#'
#' A cell with estimate 0 AND standard error 0 has no effort to multiply a rate
#' by: its product is 0 and its variance is 0 for any finite rate, so a missing
#' rate leaves nothing unknown. An estimate of 0 with a positive SE is a
#' different thing -- zero was observed, zero is not known -- and the rate's
#' absence still matters there. `NA` in either is unknown, never a known zero.
#'
#' @param effort_df Per-cell effort estimates with `estimate` and `se`.
#' @return Logical vector, one per row.
#' @keywords internal
#' @noRd
known_zero_effort <- function(effort_df) {
  est <- effort_df$estimate
  se <- effort_df$se
  if (is.null(est) || is.null(se)) {
    return(rep(FALSE, nrow(effort_df)))
  }
  !is.na(est) & !is.na(se) & est == 0 & se == 0
}

#' Refuse, or explicitly exclude, effort cells that have no rate
#'
#' Totals are stratum-level effort x rate products. A cell with effort but no
#' rate -- no interviews, or only trips the rate cannot use -- has an UNKNOWN
#' catch. `compute_stratum_product_sum()` merges effort onto rates, so such a
#' cell would drop out of the sum and its catch become zero while the result
#' read as complete (GH #373). Unknowns are the user's to resolve, so the
#' default is to stop. `missing_rate = "exclude"` is the explicit opt-in: the
#' total covers the remaining cells, a classed warning says so, and each
#' excluded cell is recorded for the returned object.
#'
#' The policy is read from `design$total_missing_rate`, set once by the exported
#' total before dispatch, and the record goes to `design$total_excluded`, an
#' environment, for the same reason `design$total_estimator` is a slot: a value
#' threaded through the ungrouped, grouped, species and sectioned paths can be
#' dropped at one of them (GH #266). This is the one reader.
#'
#' @param design The creel_design the total is computed on.
#' @param effort_df Tibble of per-cell effort estimates.
#' @param rate_df Tibble of per-cell rate estimates.
#' @param stratum_by_vars Character vector of join columns.
#' @param context Short human-readable label for the condition.
#'
#' @keywords internal
#' @noRd
check_missing_rate_strata <- function(design, effort_df, rate_df, stratum_by_vars, context) {
  if (length(stratum_by_vars) == 0L) {
    return(invisible(NULL))
  }

  # A cell whose effort is a known zero contributes exactly 0 whatever its rate
  # is, so it has no unknown to report (see `known_zero_effort()`).
  effort_df <- effort_df[!known_zero_effort(effort_df), , drop = FALSE]
  effort_keys <- unique(effort_df[, c(stratum_by_vars, "estimate"), drop = FALSE])
  rate_keys <- unique(rate_df[, stratum_by_vars, drop = FALSE])

  missing_rate <- dplyr::anti_join(effort_keys, rate_keys, by = stratum_by_vars)
  if (nrow(missing_rate) == 0L) {
    return(invisible(NULL))
  }

  # No na.rm: an unknown effort is reported as unknown, never as a plausible
  # "0 effort units, 0%" exclusion.
  omitted_effort <- sum(missing_rate$estimate)
  total_effort <- sum(effort_df$estimate)
  omitted_pct_text <- if (is.finite(omitted_effort) && is.finite(total_effort) && total_effort > 0) {
    paste0(format(round(100 * omitted_effort / total_effort, 1), trim = TRUE), "%")
  } else {
    "an unknown share"
  }
  cells <- do.call(paste, c( # nolint: object_usage_linter
    lapply(stratum_by_vars, function(v) paste0(v, " = ", missing_rate[[v]])),
    sep = ", "
  ))
  n_cells <- nrow(missing_rate) # nolint: object_usage_linter
  omitted_text <- if (is.finite(omitted_effort)) { # nolint: object_usage_linter
    paste(format(round(omitted_effort, 3), trim = TRUE), "effort units")
  } else {
    "an unknown amount of effort"
  }

  policy <- design$total_missing_rate %||% "error"
  if (identical(policy, "error")) {
    creel_abort(
      c(
        "{n_cells} effort cell{?s} {cli::qty(n_cells)}{?has/have} no rate in {.val {context}}.",
        "x" = "No usable interviews for: {cells}.",
        "x" = "Their contribution to the total is unknown, not zero: {omitted_text}, \\
               {omitted_pct_text} of the effort being totalled.",
        "i" = "Collect or attach interviews for {cli::qty(n_cells)}{?that cell/those cells}, \\
               or group more coarsely so {cli::qty(n_cells)}{?it shares/they share} a rate.",
        "i" = "{.code missing_rate = \"exclude\"} reports the total over the covered \\
               cells only, and records what it left out."
      ),
      class = "creel_error_missing_rate_strata"
    )
  }

  excluded <- tibble::as_tibble(missing_rate[stratum_by_vars])
  # A sectioned total estimates each section on its own filtered design, so the
  # section is not among the join columns; without it "weekend" would not say
  # whose weekend was left out.
  sec_col <- design$section_col
  if (!is.null(sec_col) && !sec_col %in% names(excluded) && sec_col %in% names(design$counts)) {
    sec_values <- unique(design$counts[[sec_col]])
    if (length(sec_values) == 1L) {
      excluded[[sec_col]] <- sec_values
      excluded <- excluded[c(sec_col, setdiff(names(excluded), sec_col))]
    }
  }
  # Metadata beside the cell's own keys, under names a key column must not
  # already use: assigning `excluded$effort` would overwrite a `by` column
  # called `effort`.
  meta_cols <- c("effort_excluded", "excluded_from")
  clash <- intersect(meta_cols, names(excluded)) # nolint: object_usage_linter
  if (length(clash) > 0L) {
    creel_abort(c(
      "Cannot record excluded cells: a grouping column is named {.field {clash}}.",
      "i" = "Rename that column before estimating with {.code missing_rate = \"exclude\"}."
    ))
  }
  excluded$effort_excluded <- missing_rate$estimate
  excluded$excluded_from <- context
  if (is.environment(design$total_excluded)) {
    design$total_excluded$rows <- c(design$total_excluded$rows, list(excluded))
  }

  creel_warn(
    c(
      "{n_cells} effort cell{?s} with no rate excluded from {.val {context}}.",
      "!" = "Excluded: {cells} ({omitted_text}, {omitted_pct_text}).",
      "i" = "The total covers the remaining cells only; see {.field excluded_strata} \\
             on the result."
    ),
    class = c("creel_warning_missing_rate_strata", "creel_warning")
  )

  invisible(excluded)
}

#' Refuse an ungrouped sectioned total whose section has an uncovered stratum
#'
#' Written when the ungrouped sectioned totals multiplied each section's effort
#' by one rate pooled across its strata, so they formed no per-stratum cells and
#' a stratum with effort and no usable interviews silently took the other
#' strata's rate (GH #373). Checked here per section: refused by default like
#' every other total, and refused under `missing_rate = "exclude"` too, because a
#' pooled rate left no stratum that could be excluded.
#'
#' Those totals are now the stratified sum (GH #409), which forms the cells, so
#' exclusion would be possible; the refusal under "exclude" is kept as the
#' stricter behaviour until that is decided rather than relaxed in passing.
#'
#' @param sec_design The per-section design.
#' @param rate_fun Function(design, by_vars, variance_method, conf_level)
#'   returning per-stratum rate estimates for this total's quantity.
#' @param section The section label, for the message.
#' @param context Short label for the condition.
#'
#' @keywords internal
#' @noRd
check_section_stratum_coverage <- function(sec_design, rate_fun, variance_method, conf_level,
                                           target, section, context) {
  strata_cols <- sec_design$strata_cols %||% character(0)
  if (length(strata_cols) == 0L) {
    return(invisible(NULL))
  }
  # No thin-rate warning here any more. The ungrouped sectioned total used to
  # multiply a section's whole effort by one pooled rate, so this pass counted the
  # section's trips (GH #417). It is now the stratified sum (GH #409), which goes
  # through the ungrouped helper and warns for each section x stratum cell; a
  # pooled count here would report a rate the total no longer uses.
  effort_df <- estimate_effort_grouped( # nolint: object_usage_linter
    sec_design, strata_cols, variance_method, conf_level,
    target = target
  )$estimates
  rate_df <- rate_fun(sec_design, strata_cols, variance_method, conf_level)$estimates
  # A stratum whose effort is a known zero has a product of 0 under any pooled
  # rate, so it is not uncovered (see `known_zero_effort()`).
  uncovered <- dplyr::anti_join(
    unique(effort_df[!known_zero_effort(effort_df), strata_cols, drop = FALSE]),
    unique(rate_df[strata_cols]),
    by = strata_cols
  )
  if (nrow(uncovered) == 0L) {
    return(invisible(NULL))
  }
  if (identical(sec_design$total_missing_rate, "exclude")) {
    cells <- do.call(paste, c( # nolint: object_usage_linter
      lapply(strata_cols, function(v) paste0(v, " = ", uncovered[[v]])),
      sep = ", "
    ))
    creel_abort(
      c(
        "{.code missing_rate = \"exclude\"} cannot exclude a stratum from an ungrouped sectioned total.",
        "x" = "Section {.val {section}} has effort and no usable interviews for: {cells}.",
        "x" = "Excluding a stratum is not yet supported on the ungrouped sectioned \\
               total, so it is refused rather than report the section without it.",
        "i" = "Use {.code by = {strata_cols[1]}} for a stratified total that can \\
               exclude it."
      ),
      class = "creel_error_missing_rate_strata"
    )
  }
  check_missing_rate_strata(sec_design, effort_df, rate_df, strata_cols, context)
}

#' Apply the missing-rate policy to sections with effort but no usable interviews
#'
#' The sectioned totals treat a registered section as "missing" when it lacks
#' counts or interviews. A section WITH counts but no usable interviews -- none
#' at all, or none left after the trip filter -- is not missing: it has effort
#' and no rate, so its catch is unknown. Under `missing_sections = "warn"` it got
#' an NA row and the lake total silently summed the other sections while still
#' marked available (GH #373). Those sections go through `missing_rate` instead:
#' refused by default; under `"exclude"` recorded like any other excluded cell.
#' Sections without counts stay under `missing_sections`, unchanged.
#'
#' @return The sections handled here, so the caller can drop them from its
#'   "section not found" message (they were found; they have no rate).
#' @keywords internal
#' @noRd
check_section_missing_rate <- function(design, no_rate_sections, section_col,
                                       variance_method, conf_level, target, context) {
  if (length(no_rate_sections) == 0L) {
    return(character(0))
  }
  count_sections <- unique(design$counts[[section_col]])
  sec_effort <- lapply(count_sections, function(sec) {
    sec_design <- suppressWarnings(rebuild_counts_survey(design, sec)) # nolint: object_usage_linter
    sec_design[["sections"]] <- NULL
    estimate_effort_total(sec_design, variance_method, conf_level, target = target)$estimates # nolint: object_usage_linter
  })
  # `se` rides along so a section whose counts are all zero is recognised as a
  # known-zero effort rather than an unknown one (`known_zero_effort()`).
  effort_df <- tibble::tibble(
    !!section_col := count_sections,
    estimate = vapply(sec_effort, function(x) x$estimate, numeric(1)),
    se = vapply(sec_effort, function(x) x$se, numeric(1))
  )
  rate_df <- tibble::tibble(!!section_col := setdiff(count_sections, no_rate_sections))
  check_missing_rate_strata(design, effort_df, rate_df, section_col, context)
  no_rate_sections
}

#' Attach the cells a total excluded to its result
#'
#' The other end of `check_missing_rate_strata()`: reads the record that
#' function wrote to `design$total_excluded` and stores it as
#' `result$excluded_strata` (NULL when nothing was excluded).
#'
#' @keywords internal
#' @noRd
attach_excluded_strata <- function(result, design) {
  # Forced first: `result` is the estimator call itself, passed lazily, and it
  # is what writes the record. Read before it runs, the record is always empty.
  force(result)
  rows <- if (is.environment(design$total_excluded)) design$total_excluded$rows else NULL
  if (length(rows) > 0L) {
    result$excluded_strata <- dplyr::bind_rows(rows)
  }
  result
}

#' Set the missing-rate policy and its record on a design before dispatch
#'
#' @keywords internal
#' @noRd
set_missing_rate_policy <- function(design, missing_rate) {
  design$total_missing_rate <- missing_rate
  design$total_excluded <- new.env(parent = emptyenv())
  design
}

#' Satterthwaite df of a product total from its rate and effort terms
#'
#' Internal (GH #705). A total `sum_h E_h R_h` has, per stratum, a rate term
#' `E_h^2 Var(R_h)` on the interviews' df and an effort term `R_h^2 Var(E_h)`
#' on the counts' df: independent parts, so its df is Satterthwaite's (Cochran
#' 1977, eq. 5.16). Whatever else the variance holds -- Goodman's cross-term,
#' the party-size covariance across strata, the aerial calibration -- is on
#' the effort side and takes effort's df: the effort interval already treats
#' those terms that way, and their own df is never recorded (decision on
#' #705, 2026-11-28). The effort terms are rescaled to that side's total.
#'
#' @param var_total The total's variance, as reported.
#' @param var_rate,df_rate Per-stratum rate terms and the rates' df.
#' @param var_effort,df_effort Per-stratum effort terms and the efforts' df.
#' @return One df; `NA` when the variance or a contributing df is unknown.
#' @keywords internal
#' @noRd
product_total_df <- function(var_total, var_rate, df_rate, var_effort, df_effort) {
  if (is.na(var_total)) {
    return(NA_real_)
  }
  effort_side <- var_total - sum(var_rate)
  if (effort_side < 0) {
    # Goodman's cross-term outweighed the effort terms: the rate terms carry
    # the whole variance.
    var_rate <- var_rate * var_total / sum(var_rate)
    var_effort[] <- 0
  } else if (sum(var_effort) > 0) {
    var_effort <- var_effort * effort_side / sum(var_effort)
  } else {
    # Effort known exactly but a calibration term remains: shared evenly
    # over the strata whose effort df is known. A known-zero cell carries no
    # df and must not be handed a share of it.
    known <- !is.na(df_effort)
    var_effort[] <- 0
    if (!any(known) && effort_side > 0) {
      return(NA_real_)
    }
    var_effort[known] <- effort_side / sum(known)
  }
  as.numeric(satterthwaite_df( # nolint: object_usage_linter
    matrix(c(var_rate, var_effort), nrow = 1L),
    matrix(c(df_rate, df_effort), nrow = 1L)
  ))
}

#' Stratum-sum product helper for species total estimators
#'
#' Merges per-stratum effort and rate estimates, computes delta-method products
#' per stratum, then sums across strata within `interview_by_vars` groups.
#' When `stratum_by_vars` is empty (no strata, no grouping), applies simple
#' ungrouped delta method.
#'
#' @param effort_df Tibble from estimate_effort_total / estimate_effort_grouped.
#' @param rate_df Tibble from estimate_cpue/hpue/release species (species col removed).
#' @param stratum_by_vars Character vector of strata + interview grouping columns.
#' @param interview_by_vars Character vector of user grouping columns (subset of stratum_by_vars).
#' @param conf_level Numeric confidence level.
#' @param rate_suffix Character suffix for rate columns after merge ("cpue", "hpue", "rpue").
#' @param effort_ci_df,rate_ci_df The df of each row of `effort_df` and
#'   `rate_df` (their estimates' `ci_df`), for the total's Satterthwaite df.
#'
#' @return data.frame with columns: [interview_by_vars...], estimate, se, ci_lower, ci_upper, n
#'
#' @keywords internal
#' @noRd
compute_stratum_product_sum <- function(
  effort_df,
  rate_df,
  stratum_by_vars,
  interview_by_vars,
  conf_level,
  rate_suffix = "rate",
  product_variance = "goodman",
  ci_type = "symmetric",
  expansion_se = NULL,
  expansion_structure = NULL,
  expansion_decomposition = NULL,
  calibration_rel_var = NULL,
  effort_ci_df = NULL,
  rate_ci_df = NULL
) {
  # A multiplier shared by every stratum (aerial a and v, GH #470): its relative
  # variance enters once per reported total, as estimate^2 * rel_var, after the
  # strata are summed -- never per stratum. NA (unknown) makes the SE unknown.
  # A known-zero total stays exactly zero whatever a and v are, so its term is
  # 0 even when their uncertainty is unknown (0 * NA would make it NA).
  add_calibration <- function(pv, est) {
    if (is.null(calibration_rel_var)) {
      return(pv)
    }
    pv + ifelse(!is.na(est) & est == 0, 0, est^2 * calibration_rel_var)
  }

  # Vectorized CI builder: log-transform for positive totals, else Wald with clamp
  .ci <- function(est, se_val, z) {
    if (ci_type == "log") {
      use_log <- !is.na(est) & est > 0
      lower <- ifelse(use_log, est * exp(-z * se_val / est), pmax(0, est - z * se_val))
      upper <- ifelse(use_log, est * exp(z * se_val / est), est + z * se_val)
    } else {
      lower <- pmax(0, est - z * se_val)
      upper <- est + z * se_val
    }
    list(lower = lower, upper = upper)
  }

  # Each stratum's effort and rate carry the df of the data behind them, for
  # product_total_df(); `NULL` (never supplied) is an unknown df (GH #705).
  effort_df$.ci_df_part <- rep_len(as.numeric(effort_ci_df %||% NA_real_), nrow(effort_df))
  rate_df$.ci_df_part <- rep_len(as.numeric(rate_ci_df %||% NA_real_), nrow(rate_df))

  if (length(stratum_by_vars) == 0L) {
    # No strata, no grouping: simple delta method on single estimates
    e_est <- effort_df$estimate
    r_est <- rate_df$estimate
    e_se <- effort_df$se
    r_se <- rate_df$se
    est <- e_est * r_est
    pv <- add_calibration(product_total_variance(e_est, e_se, r_est, r_se, product_variance), est)
    se_val <- sqrt(pv)
    terms <- list(
      var_rate = e_est^2 * r_se^2, df_rate = rate_df$.ci_df_part,
      var_effort = r_est^2 * e_se^2, df_effort = effort_df$.ci_df_part
    )
    df_ci <- product_total_df(pv, terms$var_rate, terms$df_rate, terms$var_effort, terms$df_effort)
    ci <- .ci(est, se_val, design_t_crit(se_val, conf_level, df_ci))
    out <- data.frame(
      estimate = est,
      se = se_val,
      ci_lower = ci$lower,
      ci_upper = ci$upper,
      n = rate_df$n,
      stringsAsFactors = FALSE
    )
    # Same transport as the stratified branch below: every path of this helper
    # reports the df its interval used, which the caller records (GH #585).
    attr(out, "ci_df") <- rep_len(as.numeric(df_ci), nrow(out))
    attr(out, "df_terms") <- terms
    return(out)
  }

  # A known-zero effort cell with no rate row is a zero product, not a missing
  # one (the check lets it through). Carry it as a zero rate so it stays in the
  # sum and a grouped row reads 0 rather than vanishing. Its terms are zero, so
  # its unknown df adds nothing to the total's df.
  zero_cells <- effort_df[known_zero_effort(effort_df), stratum_by_vars, drop = FALSE]
  if (nrow(zero_cells) > 0L) {
    zero_cells <- dplyr::anti_join(unique(zero_cells), rate_df[stratum_by_vars], by = stratum_by_vars)
    if (nrow(zero_cells) > 0L) {
      zero_cells$estimate <- 0
      zero_cells$se <- 0
      zero_cells$n <- 0L
      rate_df <- dplyr::bind_rows(rate_df, zero_cells)
    }
  }

  # Merge per-stratum effort and rate on stratum_by_vars
  merged <- merge(
    effort_df,
    rate_df,
    by = stratum_by_vars,
    suffixes = c("_effort", paste0("_", rate_suffix)),
    sort = FALSE
  )

  e_col <- "estimate_effort"
  r_col <- paste0("estimate_", rate_suffix)
  se_e <- "se_effort"
  se_r <- paste0("se_", rate_suffix)
  n_r <- paste0("n_", rate_suffix)
  df_e <- ".ci_df_part_effort"
  df_r <- paste0(".ci_df_part_", rate_suffix)

  # Per-stratum delta-method products and variances
  merged$.est_sh <- merged[[e_col]] * merged[[r_col]]
  merged$.var_sh <- product_total_variance(
    merged[[e_col]],
    merged[[se_e]],
    merged[[r_col]],
    merged[[se_r]],
    product_variance
  )
  merged$.n_sh <- merged[[n_r]]
  # The total's two kinds of term, per stratum, for its df (GH #705).
  merged$.v_rate <- merged[[e_col]]^2 * merged[[se_r]]^2
  merged$.v_effort <- merged[[r_col]]^2 * merged[[se_e]]^2
  # Built from the merged rows so the expansion components are addressed by
  # stratum rather than by position; merge() does not preserve effort_df's row
  # order, so a positional match would silently pair strata with each other's
  # components.
  merged$.expansion_key <- expansion_stratum_key(merged, stratum_by_vars) # nolint: object_usage_linter

  if (is.null(interview_by_vars)) {
    # No stratum left to sum: every cell was excluded for want of a rate (only
    # reachable under `missing_rate = "exclude"`). sum() over nothing is 0,
    # which would report an unknown catch as none (GH #373).
    if (nrow(merged) == 0L) {
      out <- data.frame(
        estimate = NA_real_, se = NA_real_, ci_lower = NA_real_, ci_upper = NA_real_,
        n = 0L, stringsAsFactors = FALSE
      )
      # No interval, so no df (GH #585).
      attr(out, "ci_df") <- NA_real_
      return(out)
    }
    # Sum all strata to a single total
    est <- sum(merged$.est_sh)
    pv <- add_expansion_covariance(
      # nolint: object_usage_linter
      pv = sum(merged$.var_sh),
      rate = merged[[r_col]],
      expansion_se = expansion_se[merged$.expansion_key],
      structure = expansion_structure,
      decomposition = expansion_decomposition[merged$.expansion_key]
    )
    pv <- add_calibration(pv, est)
    n <- sum(merged$.n_sh)
    se_val <- sqrt(pv)
    terms <- list(
      var_rate = merged$.v_rate, df_rate = merged[[df_r]],
      var_effort = merged$.v_effort, df_effort = merged[[df_e]]
    )
    df_ci <- product_total_df(pv, terms$var_rate, terms$df_rate, terms$var_effort, terms$df_effort)
    ci <- .ci(est, se_val, design_t_crit(se_val, conf_level, df_ci))
    out <- data.frame(
      estimate = est,
      se = se_val,
      ci_lower = ci$lower,
      ci_upper = ci$upper,
      n = as.integer(n),
      stringsAsFactors = FALSE
    )
    # Carried on the result rather than recomputed by each caller, so the number
    # reported as the component is the one that went into `se` (GH #134).
    attr(out, "se_expansion") <- expansion_total_se( # nolint: object_usage_linter
      rate = merged[[r_col]],
      expansion_se = expansion_se[merged$.expansion_key],
      structure = expansion_structure,
      decomposition = expansion_decomposition[merged$.expansion_key]
    )
    # The same per-group decomposition on the product scale: each stratum's
    # party-size groups weighted by that stratum's own rate. A sectioned lake
    # total needs it to combine sections that share groups (GH #409), and a
    # stratified sum has no single rate to scale by afterwards.
    attr(out, "expansion_decomposition") <- combine_section_decompositions( # nolint: object_usage_linter
      rate = merged[[r_col]],
      decomposition = expansion_decomposition[merged$.expansion_key]
    )
    # The t degrees of freedom the interval used, so a total built from several
    # of these (the sectioned lake row) can combine them (GH #409, #705), and
    # the caller records it on the estimate (GH #585).
    attr(out, "ci_df") <- rep_len(as.numeric(df_ci), nrow(out))
    # Its rate and effort terms, for a sectioned lake row's df (GH #705).
    attr(out, "df_terms") <- terms
    out
  } else {
    # Sum strata within each interview_by_vars group; compute per-group df (#94)
    #
    # Split on the group key, not `aggregate(cbind(...) ~ ., ...)`. The formula
    # method drops NA rows, so a group whose value is unknown was dropped from
    # the product sum outright -- the grouped rows of a total then covered only
    # part of the fishery while reading as complete (GH #321).
    #
    # It survived here for a while by accident: while the `by=` column was
    # still the factor `promote_na_groups()` leaves behind, an `addNA()` level
    # is not `is.na()` at the integer level and the formula method could not
    # see it. Giving the reported column its own type back removed that
    # accidental cover and exposed the real defect underneath. A key does not
    # depend on the column's type at all, which is why it is the thing to
    # split on.
    merged_key <- expansion_stratum_key(merged, interview_by_vars) # nolint: object_usage_linter
    agg_key <- sort(unique(merged_key))
    key_factor <- factor(merged_key, levels = agg_key)
    sum_by_key <- function(x) as.numeric(vapply(split(x, key_factor), sum, numeric(1L)))

    agg <- merged[match(agg_key, merged_key), interview_by_vars, drop = FALSE]
    row.names(agg) <- NULL
    agg$.est_sh <- sum_by_key(merged$.est_sh)
    agg$.var_sh <- sum_by_key(merged$.var_sh)
    agg$.n_sh <- sum_by_key(merged$.n_sh)
    # The same correction applies inside each reported group: a shared estimate
    # runs through the strata being summed here exactly as it does through a
    # whole-design total.
    agg$.var_sh <- vapply(
      seq_along(agg_key),
      function(i) {
        rows <- merged_key == agg_key[[i]]
        add_expansion_covariance( # nolint: object_usage_linter
          pv = agg$.var_sh[[i]],
          rate = merged[[r_col]][rows],
          expansion_se = expansion_se[merged$.expansion_key[rows]],
          structure = expansion_structure,
          decomposition = expansion_decomposition[merged$.expansion_key[rows]]
        )
      },
      numeric(1L)
    )
    agg$.var_sh <- add_calibration(agg$.var_sh, agg$.est_sh)
    # Each group's df from its own strata's terms (GH #94, #705).
    df_per_group <- vapply(
      seq_along(agg_key),
      function(i) {
        rows <- merged_key == agg_key[[i]]
        product_total_df(
          agg$.var_sh[[i]], merged$.v_rate[rows], merged[[df_r]][rows],
          merged$.v_effort[rows], merged[[df_e]][rows]
        )
      },
      numeric(1L)
    )
    z_per_group <- design_t_crit(
      sqrt(agg$.var_sh), conf_level, df_per_group, group_labels(agg, interview_by_vars)
    )

    sp_result <- tibble::as_tibble(agg[interview_by_vars])
    sp_result$estimate <- agg$.est_sh
    sp_result$se <- sqrt(agg$.var_sh)
    ci <- .ci(sp_result$estimate, sp_result$se, z_per_group)
    sp_result$ci_lower <- ci$lower
    sp_result$ci_upper <- ci$upper
    sp_result$n <- as.integer(agg$.n_sh)
    ci_df_rows <- as.numeric(df_per_group)
    attr(sp_result, "se_expansion") <- vapply(
      seq_along(agg_key),
      function(i) {
        rows <- merged_key == agg_key[[i]]
        expansion_total_se( # nolint: object_usage_linter
          rate = merged[[r_col]][rows],
          expansion_se = expansion_se[merged$.expansion_key[rows]],
          structure = expansion_structure,
          decomposition = expansion_decomposition[merged$.expansion_key[rows]]
        ) %||% NA_real_
      },
      numeric(1L)
    )
    if (is.null(expansion_se) || is.null(expansion_structure)) {
      attr(sp_result, "se_expansion") <- NULL
    }
    # A group whose every cell was excluded for want of a rate has an unknown
    # total. It gets an NA row, not no row: an absent group reads as one that
    # was never there (GH #317, #373). Only reachable under
    # `missing_rate = "exclude"`; the default refuses before this point.
    effort_groups <- unique(effort_df[interview_by_vars])
    uncovered <- effort_groups[
      !expansion_stratum_key(effort_groups, interview_by_vars) %in% agg_key, # nolint: object_usage_linter
      ,
      drop = FALSE
    ]
    if (nrow(uncovered) > 0L) {
      se_exp <- attr(sp_result, "se_expansion")
      na_rows <- tibble::as_tibble(uncovered)
      na_rows$estimate <- NA_real_
      na_rows$se <- NA_real_
      na_rows$ci_lower <- NA_real_
      na_rows$ci_upper <- NA_real_
      na_rows$n <- 0L
      sp_result <- dplyr::bind_rows(sp_result, na_rows)
      # No interval on an unknown row, so no df either.
      ci_df_rows <- c(ci_df_rows, rep(NA_real_, nrow(na_rows)))
      if (!is.null(se_exp)) {
        attr(sp_result, "se_expansion") <- c(se_exp, rep(NA_real_, nrow(na_rows)))
      }
    }
    # Per group: each group's interval used its own df (GH #94, #585, #705).
    attr(sp_result, "ci_df") <- ci_df_rows
    sp_result
  }
}

#' Validate the `targeted` argument
#'
#' `targeted` reaches `if (!targeted)` and `targeted && ...` unguarded, so a
#' missing or non-logical value surfaced as a base error -- "missing value
#' where TRUE/FALSE needed" -- naming no argument and carrying no condition
#' class. Worse, `NA` with no species reached the `by = species` refusal first
#' and reported the wrong reason. Checked once, at each public entry point,
#' before any branch reads it.
#'
#' @param targeted The value as supplied.
#' @param call Environment for the error message.
#'
#' @return `TRUE` invisibly; aborts otherwise.
#'
#' @keywords internal
#' @noRd
validate_targeted <- function(targeted, call = rlang::caller_env()) {
  if (!is.logical(targeted) || length(targeted) != 1L || is.na(targeted)) {
    creel_abort(
      c(
        "{.arg targeted} must be {.code TRUE} or {.code FALSE}.",
        "x" = "Got {.obj_type_friendly {targeted}} of length {length(targeted)}.",
        "i" = "{.code targeted = FALSE} restricts the estimate to trips that
               recorded the species being estimated."
      ),
      class = "creel_error_invalid_targeted",
      call = call
    )
  }
  invisible(TRUE)
}

#' Apply `targeted` to one species' zero-filled interview data
#'
#' Shared by the catch, harvest and release species loops so the three cannot
#' drift apart. `targeted = FALSE` restricts the domain to the interviews that
#' recorded some of this species, which changes the estimand: the result is the
#' rate among those trips, not the fishery-wide rate.
#'
#' The test is per species and deliberately so. The mean-of-ratios branch
#' upstream tests the design's TOTAL catch column, which is inert on a species
#' request because an interview that recorded anything is non-zero however
#' little of this species it holds; that branch skips its own tests when the
#' request names a species (GH #304).
#'
#' Honoured by the regression and mean-of-ratios forms only. `ratio-of-means`
#' is documented as ignoring `targeted` and has never read it on any path, and
#' it is the package default, so honouring it here would move numbers for
#' callers who never asked for a different estimand.
#'
#' `"mortr"` is normalised here rather than assumed away, because the three
#' callers do not agree on what they pass: `estimate_catch_rate()` hands over
#' the already-normalised `"mor"`, while `estimate_harvest_rate()` and
#' `estimate_release_rate()` pass `dispatch_estimator`, which is still
#' `"mortr"`. Normalising in one place means the filter cannot depend on which
#' caller reached it.
#'
#' @param sp_data Data frame. One species' zero-filled interviews.
#' @param count_col Character(1). The zero-filled per-species count column.
#' @param sp Character(1). Species label, used in messages.
#' @param estimator Character(1). Normalised estimator.
#' @param targeted Logical(1).
#' @param label Character(1). Noun for the excluded trips, e.g. "catch".
#' @param verb Character(1). Past-tense verb, e.g. "caught".
#'
#' @return `sp_data`, filtered when `targeted = FALSE`.
#'
#' @keywords internal
#' @noRd
apply_species_targeted_filter <- function(
  sp_data,
  count_col,
  sp,
  estimator,
  targeted,
  label = "catch",
  verb = "caught"
) {
  # See the note above: callers disagree on whether they normalise "mortr".
  # Truncation is a property of how the interviews were built, not of the
  # domain restriction, so both forms take the same branch here.
  estimator <- if (identical(estimator, "mortr")) "mor" else estimator

  is_zero <- sp_data[[count_col]] == 0 | is.na(sp_data[[count_col]])

  if (!targeted && estimator %in% c("regression", "mor")) {
    n_before <- nrow(sp_data)
    n_zero <- sum(is_zero, na.rm = TRUE)
    sp_data <- sp_data[!is_zero, , drop = FALSE]
    if (n_zero > 0L) {
      pct_excluded <- round(100 * n_zero / n_before) # nolint: object_usage_linter
      creel_warn(c(
        # qty() re-anchors the plural to n_zero: the {label} interpolation sits
        # between the count and {?s}, and cli would otherwise take that
        # length-1 string as the quantity and always print "trip".
        "{.val {sp}}: {n_zero} zero-{label} {cli::qty(n_zero)}trip{?s} excluded ({pct_excluded}% of trips).",
        "i" = "The estimate is the rate among trips that {verb} {.val {sp}}.",
        "i" = "Set {.code targeted = TRUE} to include zero-{label} trips."
      ),
      class = c("creel_warning_zero_catch_excluded", "creel_warning")
      )
    }
    if (nrow(sp_data) == 0L) {
      creel_abort(c(
        "No trips remain for {.val {sp}} after zero-{label} exclusion.",
        "x" = "No interview {verb} {.val {sp}} with {.code targeted = FALSE}.",
        "i" = "Set {.code targeted = TRUE} or check the data."
      ))
    }
  } else if (targeted && identical(estimator, "mor")) {
    # The mis-specification warning, per species. Same rule and same 70%
    # threshold the mean-of-ratios branch applies upstream, and confined to the
    # same estimator; only the column it tests changes. Upstream it read the
    # total, so on the very designs it exists to flag -- one sparse species
    # among several -- it saw no zeros at all and never fired.
    n_total_trips <- nrow(sp_data)
    n_zero <- sum(is_zero, na.rm = TRUE)
    if (n_total_trips > 0L && (n_zero / n_total_trips) > 0.70) {
      pct_zero <- round(100 * n_zero / n_total_trips) # nolint: object_usage_linter
      creel_inform(c(
        "{.val {sp}}: {pct_zero}% of trips {verb} none of this species.",
        "i" = paste(
          "For a non-targeted species, consider",
          "{.code targeted = FALSE} to estimate the rate among trips",
          "that {verb} it."
        )
      ),
      class = c("creel_message_high_zero_catch", "creel_message")
      )
    }
  }

  sp_data
}

#' Species-level CPUE estimation (loops over species)
#'
#' @param design A creel_design with non-NULL catch slot.
#' @param species_col Character(1). Name of species column in design$catch.
#' @param interview_by_vars Character vector or NULL. Calendar/interview grouping vars.
#' @param variance_method Character. Variance method.
#' @param conf_level Numeric.
#' @param estimator Character. "ratio-of-means" or "mor".
#'
#' @return tibble with species column first, then interview_by_vars, then estimate/se/ci/n.
#'
#' @keywords internal
#' @noRd
estimate_cpue_species <- function(
  design,
  species_col,
  interview_by_vars,
  variance_method,
  conf_level,
  estimator = "ratio-of-means",
  validate = TRUE,
  force_origin = TRUE,
  targeted = TRUE,
  covmat = FALSE
) {
  all_species <- sort(unique(design[["catch"]][[species_col]]))
  vcov_list <- vector("list", length(all_species))
  df_list <- vector("list", length(all_species))

  results_list <- vector("list", length(all_species))

  for (i in seq_along(all_species)) {
    sp <- all_species[[i]]

    # Build per-species interview data (zero-filled)
    sp_data <- make_species_catch_for_interviews(design, sp, "caught") # nolint: object_usage_linter

    sp_data <- apply_species_targeted_filter( # nolint: object_usage_linter
      sp_data,
      count_col = ".species_count",
      sp = sp,
      estimator = estimator,
      targeted = targeted
    )

    # Modify a temporary design with .species_count as catch column
    design_sp <- design
    design_sp$interviews <- sp_data
    design_sp$catch_col <- ".species_count"

    # Rebuild survey design for this species' data
    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0L) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    design_sp$interview_survey <- build_interview_survey(
      # nolint: object_usage_linter
      sp_data,
      strata = strata_formula,
      psu = interview_psu_col(design, sp_data), frame = interview_day_frame(design) # nolint: object_usage_linter
    )
    # Carried, so a later build from design_sp's filtered rows keeps these days (GH #663).
    design_sp$interview_day_frame <- interview_day_frame(design) # nolint: object_usage_linter

    # The n >= 10 floor is a ratio-estimation rule, so it does not apply to the
    # regression slope, which carries its own "fewer than 3 interviews" rule
    # inside the regression internals. Applying it here refused a defined
    # estimator with a message about a different one: on `use_trips = "all"`,
    # which bypasses the complete-trips floor upstream, the ungrouped
    # regression ran at n = 5 while the species form aborted.
    if (validate && !identical(estimator, "regression")) {
      validate_ratio_sample_size(design_sp, interview_by_vars, type = "cpue") # nolint: object_usage_linter
    }

    # Regression (CPUE3) has a species form: it is the same slope through the
    # origin, fitted on this species' zero-filled counts against the same
    # angler effort. Before GH #290 this fell through to ratio-of-means and
    # returned a believable number under the wrong estimator.
    if (identical(estimator, "regression")) {
      result <- if (is.null(interview_by_vars)) {
        estimate_cpue_regression_total(design_sp, conf_level, force_origin, variance_method) # nolint: object_usage_linter
      } else {
        estimate_cpue_reg_grouped( # nolint: object_usage_linter
          design_sp,
          interview_by_vars,
          conf_level,
          force_origin,
          variance_method
        )
      }
    } else if (is.null(interview_by_vars)) {
      result <- estimate_cpue_total(design_sp, variance_method, conf_level, estimator, pool_by_effort = rate_pooling_on()) # nolint: object_usage_linter
    } else {
      result <- estimate_cpue_grouped(
        design_sp,
        interview_by_vars,
        variance_method,
        conf_level,
        estimator,
        covmat = covmat,
        pool_by_effort = rate_pooling_on()
      ) # nolint: object_usage_linter
    }

    sp_df <- result$estimates
    sp_df[[species_col]] <- sp
    sp_df <- sp_df[c(species_col, setdiff(names(sp_df), species_col))]

    results_list[[i]] <- sp_df
    vcov_list[i] <- list(result$rate_vcov)
    df_list[[i]] <- result$ci_df
  }

  out <- do.call(rbind, results_list)
  # Each species' rows keep the df their own interval used (GH #585).
  attr(out, "ci_df") <- unlist(df_list, use.names = FALSE)
  if (covmat) {
    # One matrix per species, over that species' rows (GH #664).
    attr(out, "rate_vcov") <- stats::setNames(vcov_list, all_species)
  }
  out
}

#' Species-level release rate estimation (loops over species)
#'
#' @keywords internal
#' @noRd
estimate_release_rate_species <- function(
  design,
  species_col,
  interview_by_vars,
  variance_method,
  conf_level,
  estimator = "ratio-of-means",
  validate = TRUE,
  targeted = TRUE,
  covmat = FALSE
) {
  all_species <- sort(unique(design[["catch"]][[species_col]]))
  vcov_list <- vector("list", length(all_species))
  df_list <- vector("list", length(all_species))

  results_list <- vector("list", length(all_species))

  for (i in seq_along(all_species)) {
    sp <- all_species[[i]]

    # Build per-species release interview data (zero-filled)
    sp_data <- estimate_release_build_data(design, species = sp) # nolint: object_usage_linter

    sp_data <- apply_species_targeted_filter( # nolint: object_usage_linter
      sp_data,
      count_col = ".release_count",
      sp = sp,
      estimator = estimator,
      targeted = targeted,
      label = "release",
      verb = "released"
    )

    sp_data$.release_effort <- sp_data[[design$angler_effort_col]]

    design_sp <- design
    design_sp$interviews <- sp_data
    design_sp$catch_col <- ".release_count"
    design_sp$angler_effort_col <- ".release_effort"

    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0L) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    design_sp$interview_survey <- build_interview_survey(
      # nolint: object_usage_linter
      sp_data,
      strata = strata_formula,
      psu = interview_psu_col(design, sp_data), frame = interview_day_frame(design) # nolint: object_usage_linter
    )
    # Carried, so a later build from design_sp's filtered rows keeps these days (GH #663).
    design_sp$interview_day_frame <- interview_day_frame(design) # nolint: object_usage_linter

    if (validate) {
      validate_ratio_sample_size(design_sp, interview_by_vars, type = "cpue") # nolint: object_usage_linter
    }

    if (is.null(interview_by_vars)) {
      result <- estimate_cpue_total(design_sp, variance_method, conf_level, estimator, pool_by_effort = rate_pooling_on()) # nolint: object_usage_linter
    } else {
      result <- estimate_cpue_grouped( # nolint: object_usage_linter
        design_sp,
        interview_by_vars,
        variance_method,
        conf_level,
        estimator,
        covmat = covmat,
        pool_by_effort = rate_pooling_on()
      )
    }

    sp_df <- result$estimates
    sp_df[[species_col]] <- sp
    sp_df <- sp_df[c(species_col, setdiff(names(sp_df), species_col))]

    results_list[[i]] <- sp_df
    vcov_list[i] <- list(result$rate_vcov)
    df_list[[i]] <- result$ci_df
  }

  out <- do.call(rbind, results_list)
  # Each species' rows keep the df their own interval used (GH #585).
  attr(out, "ci_df") <- unlist(df_list, use.names = FALSE)
  if (covmat) {
    # One matrix per species, over that species' rows (GH #664).
    attr(out, "rate_vcov") <- stats::setNames(vcov_list, all_species)
  }
  out
}

#' Species-level harvest rate estimation (loops over species, uses "harvested" catch_type)
#'
#' @keywords internal
#' @noRd
estimate_hpue_species <- function(
  design,
  species_col,
  interview_by_vars,
  variance_method,
  conf_level,
  estimator = "ratio-of-means",
  validate = TRUE,
  targeted = TRUE,
  covmat = FALSE
) {
  all_species <- sort(unique(design[["catch"]][[species_col]]))
  vcov_list <- vector("list", length(all_species))
  df_list <- vector("list", length(all_species))
  results_list <- vector("list", length(all_species))

  for (i in seq_along(all_species)) {
    sp <- all_species[[i]]

    # Build per-species harvest interview data (zero-filled, harvested only)
    sp_data <- make_species_catch_for_interviews(design, sp, "harvested") # nolint: object_usage_linter

    sp_data <- apply_species_targeted_filter( # nolint: object_usage_linter
      sp_data,
      count_col = ".species_count",
      sp = sp,
      estimator = estimator,
      targeted = targeted,
      label = "harvest",
      verb = "harvested"
    )

    design_sp <- design
    design_sp$interviews <- sp_data
    design_sp$catch_col <- ".species_count"
    design_sp$harvest_col <- ".species_count"

    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0L) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    design_sp$interview_survey <- build_interview_survey(
      # nolint: object_usage_linter
      sp_data,
      strata = strata_formula,
      psu = interview_psu_col(design, sp_data), frame = interview_day_frame(design) # nolint: object_usage_linter
    )
    # Carried, so a later build from design_sp's filtered rows keeps these days (GH #663).
    design_sp$interview_day_frame <- interview_day_frame(design) # nolint: object_usage_linter

    if (validate) {
      validate_ratio_sample_size(design_sp, interview_by_vars, type = "harvest") # nolint: object_usage_linter
    }

    if (is.null(interview_by_vars)) {
      result <- estimate_harvest_total(design_sp, variance_method, conf_level, estimator, pool_by_effort = rate_pooling_on()) # nolint: object_usage_linter
    } else {
      result <- estimate_harvest_grouped( # nolint: object_usage_linter
        design_sp,
        interview_by_vars,
        variance_method,
        conf_level,
        estimator,
        covmat = covmat,
        pool_by_effort = rate_pooling_on()
      )
    }

    sp_df <- result$estimates
    sp_df[[species_col]] <- sp
    sp_df <- sp_df[c(species_col, setdiff(names(sp_df), species_col))]

    results_list[[i]] <- sp_df
    vcov_list[i] <- list(result$rate_vcov)
    df_list[[i]] <- result$ci_df
  }

  out <- do.call(rbind, results_list)
  # Each species' rows keep the df their own interval used (GH #585).
  attr(out, "ci_df") <- unlist(df_list, use.names = FALSE)
  if (covmat) {
    # One matrix per species, over that species' rows (GH #664).
    attr(out, "rate_vcov") <- stats::setNames(vcov_list, all_species)
  }
  out
}

#' Ungrouped harvest (HPUE) estimation using ratio-of-means
#'
#' @keywords internal
#' @noRd
estimate_harvest_total <- function(
  design,
  variance_method,
  conf_level,
  estimator = "ratio-of-means",
  pool_by_effort = FALSE
) {
  interviews_data <- design$interviews
  harvest_col <- design$harvest_col
  effort_col <- design$angler_effort_col

  # Filter out NA-effort interviews with warning (must precede zero-effort filter)
  na_effort <- is.na(interviews_data[[effort_col]])
  if (any(na_effort)) {
    n_na <- sum(na_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_na} interview{?s} with missing effort excluded from harvest estimation.",
      "i" = "Interviews must have non-NA effort values for HPUE estimation."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!na_effort, , drop = FALSE]
  }

  # Filter out zero-effort interviews with warning
  zero_effort <- !is.na(interviews_data[[effort_col]]) & interviews_data[[effort_col]] == 0
  if (any(zero_effort)) {
    n_zero <- sum(zero_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_zero} interview{?s} with zero effort excluded from harvest estimation.",
      "i" = "HPUE requires effort > 0 (harvest/effort is undefined for effort = 0)."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!zero_effort, , drop = FALSE]
  }

  # Filter out NA harvest interviews with warning
  na_harvest <- is.na(interviews_data[[harvest_col]])
  if (any(na_harvest)) {
    n_na <- sum(na_harvest) # nolint: object_usage_linter
    creel_warn(c(
      "{n_na} interview{?s} with missing harvest excluded from harvest estimation.",
      "i" = "Interviews must have non-NA harvest values for HPUE estimation."
    ),
    class = c("creel_warning_harvest_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!na_harvest, , drop = FALSE]
  }

  # Check if any data remains after filtering
  if (nrow(interviews_data) == 0) {
    creel_abort(c(
      "No valid interviews remaining after filtering.",
      "x" = "All interviews were excluded (zero effort or missing harvest).",
      "i" = "Harvest estimation requires at least 10 interviews with non-zero effort and non-NA harvest."
    ))
  }

  # Build temporary survey design from filtered data if filtering occurred
  needs_rebuild <- any(na_effort) || any(zero_effort) || any(na_harvest)
  if (needs_rebuild) {
    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    base_survey <- build_interview_survey(interviews_data, strata = strata_formula, psu = interview_psu_col(design, interviews_data), frame = interview_day_frame(design)) # nolint: object_usage_linter
  } else {
    base_survey <- design$interview_survey
  }
  # Strata pooled by this rate are weighted by their effort (GH #691).
  pool <- NULL
  if (pool_by_effort && !estimator %in% c("mor", "mortr")) {
    pool <- rate_strata_pooling(design, base_survey, harvest_col, effort_col, NULL) # nolint: object_usage_linter
    if (!is.null(pool)) base_survey <- pool$svy
  }
  svy_design <- get_variance_design(base_survey, variance_method) # nolint: object_usage_linter

  # Determine method based on estimator. Mirrors estimate_cpue_total(): a roving
  # clerk records harvest-so-far against effort-so-far, and the two do not scale
  # together over the trip, so the mean-of-ratios argument applies to HPUE
  # exactly as it does to CPUE (Hoenig et al. 1997). GH #271.
  if (estimator %in% c("mor", "mortr")) {
    # Mean-of-ratios: per-interview ratios first, then their mean.
    interviews_data$hpue_ratio <- interviews_data[[harvest_col]] /
      interviews_data[[effort_col]]
    # Party-size weights (GH #513): see mor_party_weights().
    mor_w <- mor_party_weights(design, interviews_data, "hpue_ratio")
    interviews_data <- mor_w$data

    strata_cols_mor <- design$strata_cols
    strata_formula_mor <- if (
      !is.null(strata_cols_mor) && length(strata_cols_mor) > 0
    ) {
      stats::reformulate(strata_cols_mor)
    } else {
      NULL
    }
    temp_survey_mor <- build_interview_survey(interviews_data, strata = strata_formula_mor, psu = interview_psu_col(design, interviews_data), frame = interview_day_frame(design)) # nolint: object_usage_linter
    if (pool_by_effort) {
      pool <- rate_strata_pooling( # nolint: object_usage_linter
        design, temp_survey_mor,
        if (mor_w$weighted) ".mor_num" else "hpue_ratio",
        if (mor_w$weighted) ".mor_n" else NULL,
        NULL
      )
      if (!is.null(pool)) temp_survey_mor <- pool$svy
    }
    svy_design <- get_variance_design(temp_survey_mor, variance_method) # nolint: object_usage_linter

    svy_result <- mor_svy_estimate(svy_design, "hpue_ratio", mor_w$weighted)

    method_name <- if (estimator == "mortr") {
      "mean-of-ratios-truncated-hpue"
    } else {
      "mean-of-ratios-hpue"
    }
  } else {
    # Create formulas for ratio estimation
    harvest_formula <- stats::reformulate(harvest_col)
    effort_formula <- stats::reformulate(effort_col)

    # Call survey::svyratio (suppress expected survey package warnings)
    svy_result <- with_defined_draws(suppressWarnings(
      draws_defined(survey::svyratio)(harvest_formula, svy_design, denominator = effort_formula)
    ))

    method_name <- "ratio-of-means-hpue"
  }

  # Extract estimates
  estimate <- as.numeric(coef(svy_result))
  se <- as.numeric(survey::SE(svy_result))
  # Interview days minus strata: the interval's t df (GH #705).
  rate_df <- design_df(svy_design) # nolint: object_usage_linter
  ci <- design_t_ci(estimate, se, conf_level, rate_df, warn = is.null(pool))
  ci_lower <- ci$lower
  ci_upper <- ci$upper
  n <- nrow(interviews_data)

  # Build estimates tibble
  estimates_df <- tibble::tibble(
    estimate = estimate,
    se = se,
    ci_lower = ci_lower,
    ci_upper = ci_upper,
    n = n
  )
  # The effort weights are estimates too (GH #691).
  estimates_df <- rate_pooling_add_effort_var(estimates_df, pool, NULL, conf_level, rate_df) # nolint: object_usage_linter
  row_ci_df <- attr(estimates_df, "ci_df")
  attr(estimates_df, "ci_df") <- NULL # recorded in the slot, not on the table

  # Return the MOR-classed object on the mean-of-ratios branch, exactly as
  # estimate_cpue_total() and estimate_cpue_grouped() do. HPUE was the one metric
  # whose MOR result carried no diagnostic banner and no truncation report: the
  # metadata was computed on the design and then discarded here, so the same
  # `estimator = "mor"` request printed a caveat for CPUE and RPUE and said
  # nothing for HPUE (GH #276).
  if (estimator %in% c("mor", "mortr")) {
    # Counts from the filtered frame, not the design: see mor_trip_counts().
    mor_counts <- mor_trip_counts(design, interviews_data) # nolint: object_usage_linter
    new_creel_estimates_mor(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = NULL,
      unit = rate_unit(design), # nolint: object_usage_linter
      estimator = estimator,
      n_incomplete = mor_counts$n_incomplete,
      n_total = mor_counts$n_total,
      mor_truncate_at = design$mor_truncate_at,
      mor_n_truncated = design$mor_n_truncated,
      use_trips = design$mor_use_trips
    )
  } else {
    new_creel_estimates(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = NULL,
      estimator = estimator,
      unit = rate_unit(design) # nolint: object_usage_linter
    )
  }
}

#' Grouped harvest (HPUE) estimation using svyby + svyratio
#'
#' @keywords internal
#' @noRd
estimate_harvest_grouped <- function(
  design,
  by_vars,
  variance_method,
  conf_level,
  estimator = "ratio-of-means",
  covmat = FALSE,
  pool_by_effort = FALSE
) {
  interviews_data <- design$interviews
  harvest_col <- design$harvest_col
  effort_col <- design$angler_effort_col

  # Filter out NA-effort interviews with warning (must precede zero-effort filter)
  na_effort <- is.na(interviews_data[[effort_col]])
  if (any(na_effort)) {
    n_na <- sum(na_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_na} interview{?s} with missing effort excluded from harvest estimation.",
      "i" = "Interviews must have non-NA effort values for HPUE estimation."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!na_effort, , drop = FALSE]
  }

  # Filter out zero-effort interviews with warning
  zero_effort <- !is.na(interviews_data[[effort_col]]) & interviews_data[[effort_col]] == 0
  if (any(zero_effort)) {
    n_zero <- sum(zero_effort) # nolint: object_usage_linter
    creel_warn(c(
      "{n_zero} interview{?s} with zero effort excluded from harvest estimation.",
      "i" = "HPUE requires effort > 0 (harvest/effort is undefined for effort = 0)."
    ),
    class = c("creel_warning_effort_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!zero_effort, , drop = FALSE]
  }

  # Filter out NA harvest interviews with warning
  na_harvest <- is.na(interviews_data[[harvest_col]])
  if (any(na_harvest)) {
    n_na <- sum(na_harvest) # nolint: object_usage_linter
    creel_warn(c(
      "{n_na} interview{?s} with missing harvest excluded from harvest estimation.",
      "i" = "Interviews must have non-NA harvest values for HPUE estimation."
    ),
    class = c("creel_warning_harvest_excluded", "creel_warning")
    )
    interviews_data <- interviews_data[!na_harvest, , drop = FALSE]
  }

  # Check if any data remains after filtering
  if (nrow(interviews_data) == 0) {
    creel_abort(c(
      "No valid interviews remaining after filtering.",
      "x" = "All interviews were excluded (zero effort or missing harvest).",
      "i" = "Harvest estimation requires at least 10 interviews with non-zero effort and non-NA harvest."
    ))
  }

  # Determine method based on estimator (GH #271, mirrors estimate_cpue_grouped)
  if (estimator %in% c("mor", "mortr")) {
    # Mean-of-ratios: add ratio column, and party-size weights (GH #513)
    interviews_data$hpue_ratio <- interviews_data[[harvest_col]] / interviews_data[[effort_col]]
    mor_w <- mor_party_weights(design, interviews_data, "hpue_ratio")
    interviews_data <- mor_w$data
    method_name <- if (estimator == "mortr") {
      "mean-of-ratios-truncated-hpue"
    } else {
      "mean-of-ratios-hpue"
    }
  } else {
    method_name <- "ratio-of-means-hpue"
  }

  # Build temporary survey design from filtered data if filtering occurred. MOR
  # always rebuilds: the ratio column has to be in the data svyby() sees.
  needs_rebuild <- any(na_effort) || any(zero_effort) || any(na_harvest) ||
    estimator %in% c("mor", "mortr")
  if (needs_rebuild) {
    strata_cols <- design$strata_cols
    strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0) {
      stats::reformulate(strata_cols)
    } else {
      NULL
    }
    base_survey <- build_interview_survey(interviews_data, strata = strata_formula, psu = interview_psu_col(design, interviews_data), frame = interview_day_frame(design)) # nolint: object_usage_linter
  } else {
    base_survey <- design$interview_survey
  }
  # Strata pooled by this rate are weighted by their effort (GH #691).
  pool <- NULL
  if (pool_by_effort) {
    mor <- estimator %in% c("mor", "mortr")
    pool <- rate_strata_pooling( # nolint: object_usage_linter
      design, base_survey,
      if (!mor) harvest_col else if (mor_w$weighted) ".mor_num" else "hpue_ratio",
      if (!mor) effort_col else if (mor_w$weighted) ".mor_n" else NULL,
      by_vars
    )
    if (!is.null(pool)) base_survey <- pool$svy
  }
  svy_design <- get_variance_design(base_survey, variance_method, by = by_vars) # nolint: object_usage_linter

  # Build formulas for svyby
  by_formula <- stats::reformulate(by_vars)

  # An unknown group has to survive svyby(), which drops NA rows silently, the
  # same way the effort path now makes it survive (GH #317). Grouping 48
  # complete trips by a gear recorded on only 32 of them reported those 32 and
  # said nothing about the other 16 -- a third of the interviews, with no
  # warning and no row (GH #321).
  svy_design <- promote_na_groups(svy_design, by_vars) # nolint: object_usage_linter

  if (estimator %in% c("mor", "mortr")) {
    mor_fit <- mor_svyby_estimate(
      svy_design, "hpue_ratio", mor_w$weighted, by_formula, conf_level, covmat,
      warn = is.null(pool)
    )
    svy_result <- mor_fit$svy_result
    estimate <- mor_fit$estimate
    se <- mor_fit$se
    ci_lower <- mor_fit$ci_lower
    ci_upper <- mor_fit$ci_upper
    rate_df <- mor_fit$df
  } else {
    harvest_formula <- stats::reformulate(harvest_col)
    effort_formula <- stats::reformulate(effort_col)

    # Call survey::svyby with svyratio (suppress expected survey package warnings)
    svy_result <- wrap_survey_call(survey::svyby(
      formula = harvest_formula,
      by = by_formula,
      design = svy_design,
      FUN = draws_defined(survey::svyratio, by_vars),
      denominator = effort_formula,
      vartype = c("se", "ci"),
      ci.level = conf_level,
      keep.names = FALSE,
      covmat = covmat,
      return.replicates = covmat && inherits(svy_design, "svyrep.design")
    ))

    # Extract estimate columns from svyby result
    # svyratio creates column named "harvest_col/effort_col"
    ratio_col <- paste0(harvest_col, "/", effort_col)
    se_col <- paste0("se.", ratio_col)
    estimate <- svy_result[[ratio_col]]
    se <- svy_result[[se_col]]
    # Each row its own domain's df: its interview days minus its strata (GH #705).
    rate_df <- design_df(svy_design, by_vars, group_key(svy_result, by_vars)) # nolint: object_usage_linter
    ci <- design_t_ci( # GH #703, #705
      estimate, se, conf_level, rate_df, group_labels(svy_result, by_vars), warn = is.null(pool)
    )
    ci_lower <- ci$lower
    ci_upper <- ci$upper
  }

  # Per-group sample sizes, counted on the same key the estimates are reported
  # under. `aggregate(.count ~ ., ...)` was used here, and the formula method
  # drops NA rows by default -- so the unknown group, which now HAS a row in
  # the result, would arrive with n = NA beside a real estimate (GH #317).
  # Counting the keys avoids both that and the merge, which could reorder the
  # rows the estimates are already aligned to.
  result_group_keys <- group_key(svy_result, by_vars) # nolint: object_usage_linter
  n_by_key <- table(group_key(interviews_data, by_vars))
  group_n <- as.integer(n_by_key[match(result_group_keys, names(n_by_key))])
  # Testing the KEY, not the value, exactly as the variance components do. An
  # absent key means svyby reported a group the interviews do not contain, so
  # it has no sampled units -- a count of zero rather than an unknown one.
  group_n[!(result_group_keys %in% names(n_by_key))] <- 0L

  # Build result tibble with group columns first, then estimates
  # Start with group columns from svyby result (preserves factor levels)
  # See restore_group_types(): the svyby() factor is undone on the way out.
  estimates_df <- restore_group_types(svy_result[by_vars], interviews_data, by_vars) # nolint: object_usage_linter
  estimates_df$estimate <- estimate
  estimates_df$se <- se
  estimates_df$ci_lower <- ci_lower
  estimates_df$ci_upper <- ci_upper

  estimates_df$n <- group_n
  # The effort weights are estimates too (GH #691).
  estimates_df <- rate_pooling_add_effort_var(estimates_df, pool, by_vars, conf_level, rate_df) # nolint: object_usage_linter
  row_ci_df <- attr(estimates_df, "ci_df")
  attr(estimates_df, "ci_df") <- NULL # recorded in the slot, not on the table

  # Convert to tibble and reorder columns (group cols, then estimate cols, then n)
  estimates_df <- tibble::as_tibble(estimates_df)
  col_order <- c(by_vars, "estimate", "se", "ci_lower", "ci_upper", "n")
  estimates_df <- estimates_df[col_order]

  # Return creel_estimates object
  # Return the MOR-classed object on the mean-of-ratios branch, exactly as
  # estimate_cpue_total() and estimate_cpue_grouped() do. HPUE was the one metric
  # whose MOR result carried no diagnostic banner and no truncation report: the
  # metadata was computed on the design and then discarded here, so the same
  # `estimator = "mor"` request printed a caveat for CPUE and RPUE and said
  # nothing for HPUE (GH #276).
  out <- if (estimator %in% c("mor", "mortr")) {
    # Counts from the filtered frame, not the design: see mor_trip_counts().
    mor_counts <- mor_trip_counts(design, interviews_data) # nolint: object_usage_linter
    new_creel_estimates_mor(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = by_vars,
      unit = rate_unit(design), # nolint: object_usage_linter
      estimator = estimator,
      n_incomplete = mor_counts$n_incomplete,
      n_total = mor_counts$n_total,
      mor_truncate_at = design$mor_truncate_at,
      mor_n_truncated = design$mor_n_truncated,
      use_trips = design$mor_use_trips
    )
  } else {
    new_creel_estimates(
      # nolint: object_usage_linter
      estimates = estimates_df,
      ci_df = row_ci_df, # t on rate_df, or Satterthwaite when pooled (GH #705)
      method = method_name,
      variance_method = variance_method,
      design = design,
      conf_level = conf_level,
      by_vars = by_vars,
      estimator = estimator,
      unit = rate_unit(design) # nolint: object_usage_linter
    )
  }
  if (covmat) {
    # The groups' covariance, in the row order of the estimates: groups
    # estimated from interviews on the same days are correlated (GH #664).
    out$rate_vcov <- svyby_rate_vcov(svy_result, se)
  }
  out
}

# Section dispatch helpers for rate estimators ----

#' Per-section catch rate (CPUE) estimation
#'
#' @keywords internal
#' @noRd
estimate_catch_rate_sections <- function(
  design,
  by_quo,
  variance_method, # nolint: object_length_linter
  conf_level,
  missing_sections,
  estimator,
  force_origin = TRUE,
  targeted = TRUE
) {
  # `estimator` arrives as the caller asked for it, so that the label below can
  # say whether truncation was mandatory. Everything downstream branches on the
  # normalised value, and receives exactly what it received before this slot
  # existed: truncation itself already ran in the caller, above the section
  # dispatch, so "mortr" is a reporting distinction here and nothing more.
  mortr_active <- identical(estimator, "mortr")
  estimator <- if (mortr_active) "mor" else estimator

  section_col <- design[["section_col"]]
  registered_sections <- design$sections[[section_col]]
  present_sections <- unique(design$interviews[[section_col]])
  absent_sections <- setdiff(registered_sections, present_sections)

  # Handle missing sections
  if (length(absent_sections) > 0) {
    n_absent <- length(absent_sections) # nolint: object_usage_linter
    if (missing_sections == "error") {
      creel_abort(c(
        "{n_absent} missing section(s) in interview data.",
        "x" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "All registered sections must have interview data, or use {.arg missing_sections = 'warn'}."
      ))
    } else {
      creel_warn(c(
        "{n_absent} missing section(s) in interview data.",
        "!" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "Inserting NA row(s) with {.field data_available = FALSE}."
      ),
      class = c("creel_warning_missing_sections", "creel_warning")
      )
    }
  }

  # Resolve by= ONCE before the section loop
  by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter

  # A sectioned result is already one row per section, so naming the section
  # column in by= asks for a split that has happened. Without this the selector
  # resolved, the section column was added a second time, and the call failed
  # inside tibble::add_column() on a duplicated name. The three totals already
  # refuse it here (GH #255); no rate path did (GH #265).
  refuse_section_in_by( # nolint: object_usage_linter
    by_info$interview_vars,
    design,
    error_call = rlang::caller_env()
  )

  # The species branch below routes regression through estimate_cpue_species(),
  # the same worker the flat path uses, so a sectioned species request gets the
  # estimator it asked for (GH #290).

  section_rows <- vector("list", length(registered_sections))
  sec_row_df <- stats::setNames(vector("list", length(registered_sections)), registered_sections)
  names(section_rows) <- registered_sections

  for (sec in registered_sections) {
    if (sec %in% absent_sections) {
      # Build NA row — include by= columns set to NA if present
      na_row <- tibble::tibble(
        !!section_col := sec,
        estimate = NA_real_,
        se = NA_real_,
        ci_lower = NA_real_,
        ci_upper = NA_real_,
        n = 0L,
        data_available = FALSE
      )
      if (!is.null(by_info$all_vars)) {
        for (v in by_info$all_vars) {
          na_row[[v]] <- NA_character_
        }
      }
      sec_row_df[[sec]] <- NA_real_
      section_rows[[sec]] <- na_row
    } else {
      # Filter interviews to this section and rebuild survey
      filtered <- design$interviews[design$interviews[[section_col]] == sec, ]
      sec_design <- rebuild_interview_survey(design, filtered, section = sec) # nolint: object_usage_linter

      if (!is.null(by_info$species_var)) {
        # Species by= path
        sp_df <- estimate_cpue_species(
          # nolint: object_usage_linter
          sec_design,
          species_col = by_info$species_var,
          interview_by_vars = by_info$interview_vars,
          variance_method = variance_method,
          conf_level = conf_level,
          estimator = estimator,
          force_origin = force_origin,
          targeted = targeted
        )
        sec_row_df[[sec]] <- attr(sp_df, "ci_df")
        sp_tbl <- tibble::as_tibble(structure(sp_df, ci_df = NULL)) # the df is in sec_row_df
        sp_df <- tibble::add_column(sp_tbl, !!section_col := sec, .before = 1)
        sp_df$data_available <- TRUE
        section_rows[[sec]] <- sp_df
      } else if (!is.null(by_info$interview_vars)) {
        # Grouped (non-species) by= path
        result <- if (identical(estimator, "regression")) {
          estimate_cpue_reg_grouped( # nolint: object_usage_linter
            sec_design,
            by_vars = by_info$interview_vars,
            conf_level = conf_level,
            force_origin = force_origin,
            variance_method = variance_method
          )
        } else {
          estimate_cpue_grouped(
            # nolint: object_usage_linter
            sec_design,
            by_vars = by_info$interview_vars,
            variance_method = variance_method,
            conf_level = conf_level,
            estimator = estimator,
            pool_by_effort = rate_pooling_on()
          )
        }
        row_df <- tibble::add_column(result$estimates, !!section_col := sec, .before = 1)
        row_df$data_available <- TRUE
        sec_row_df[[sec]] <- result$ci_df
        section_rows[[sec]] <- row_df
      } else {
        # Ungrouped (total) path
        result <- if (identical(estimator, "regression")) {
          estimate_cpue_regression_total(sec_design, conf_level, force_origin, variance_method) # nolint: object_usage_linter
        } else {
          estimate_cpue_total(
            # nolint: object_usage_linter
            sec_design,
            variance_method,
            conf_level,
            estimator,
            pool_by_effort = rate_pooling_on()
          )
        }
        row <- result$estimates
        sec_row_df[[sec]] <- result$ci_df
        section_rows[[sec]] <- tibble::tibble(
          !!section_col := sec,
          estimate = row$estimate,
          se = row$se,
          ci_lower = row$ci_lower,
          ci_upper = row$ci_upper,
          n = row$n,
          data_available = TRUE
        )
      }
    }
  }

  result_df <- dplyr::bind_rows(section_rows)

  new_creel_estimates(
    # nolint: object_usage_linter
    estimates = result_df,
    # Each row keeps its section estimate's own df (GH #585).
    ci_df = unlist(sec_row_df, use.names = FALSE),
    # Hardcoded until GH #284: the estimator was passed down and used, so a
    # sectioned mean-of-ratios rate returned MOR numbers under the
    # ratio-of-means name -- and that is the roving default, since the
    # auto-route resolves to "mor" with no argument from the caller.
    method = if (identical(estimator, "mor")) {
      if (mortr_active) {
        "mean-of-ratios-truncated-cpue-sections"
      } else {
        "mean-of-ratios-cpue-sections"
      }
    } else if (identical(estimator, "regression")) {
      "regression-cpue-sections"
    } else {
      "ratio-of-means-cpue-sections"
    },
    # Regression runs the requested variance too since GH #665.
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = if (!is.null(by_info$all_vars)) c(section_col, by_info$all_vars) else section_col,
    estimator = if (mortr_active) "mortr" else estimator,
    unit = rate_unit(design) # nolint: object_usage_linter
  )
}

#' Per-section harvest rate (HPUE) estimation
#'
#' @keywords internal
#' @noRd
estimate_harvest_rate_sections <- function(
  design,
  by_quo,
  variance_method, # nolint: object_length_linter
  conf_level,
  missing_sections,
  estimator = "ratio-of-means",
  targeted = TRUE
) {
  # `estimator` arrives as the caller asked for it, so that the label below can
  # say whether truncation was mandatory. Everything downstream branches on the
  # normalised value, and receives exactly what it received before this slot
  # existed: truncation itself already ran in the caller, above the section
  # dispatch, so "mortr" is a reporting distinction here and nothing more.
  mortr_active <- identical(estimator, "mortr")
  estimator <- if (mortr_active) "mor" else estimator

  section_col <- design[["section_col"]]
  registered_sections <- design$sections[[section_col]]
  present_sections <- unique(design$interviews[[section_col]])
  absent_sections <- setdiff(registered_sections, present_sections)

  # Handle missing sections
  if (length(absent_sections) > 0) {
    n_absent <- length(absent_sections) # nolint: object_usage_linter
    if (missing_sections == "error") {
      creel_abort(c(
        "{n_absent} missing section(s) in interview data.",
        "x" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "All registered sections must have interview data, or use {.arg missing_sections = 'warn'}."
      ))
    } else {
      creel_warn(c(
        "{n_absent} missing section(s) in interview data.",
        "!" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "Inserting NA row(s) with {.field data_available = FALSE}."
      ),
      class = c("creel_warning_missing_sections", "creel_warning")
      )
    }
  }

  # Resolve by= ONCE before the section loop, species split out first. The
  # public function returns into this branch before its own species dispatch
  # runs, so a species selector has to be recognised here or it never reaches
  # species estimation at all: resolved against the interviews alone it failed
  # with "Column `species` doesn't exist", because species lives in the catch
  # table and is in neither the interviews nor the counts (GH #257).
  by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter

  # A sectioned result is already one row per section, so naming the section
  # column in by= asks for a split that has happened. Without this the selector
  # resolved, the section column was added a second time, and the call failed
  # inside tibble::add_column() on a duplicated name. The three totals already
  # refuse it here (GH #255); no rate path did (GH #265).
  refuse_section_in_by( # nolint: object_usage_linter
    by_info$interview_vars,
    design,
    error_call = rlang::caller_env()
  )

  section_rows <- vector("list", length(registered_sections))
  sec_row_df <- stats::setNames(vector("list", length(registered_sections)), registered_sections)
  names(section_rows) <- registered_sections

  for (sec in registered_sections) {
    if (sec %in% absent_sections) {
      na_row <- tibble::tibble(
        !!section_col := sec,
        estimate = NA_real_,
        se = NA_real_,
        ci_lower = NA_real_,
        ci_upper = NA_real_,
        n = 0L,
        data_available = FALSE
      )
      if (!is.null(by_info$all_vars)) {
        for (v in by_info$all_vars) {
          na_row[[v]] <- NA_character_
        }
      }
      sec_row_df[[sec]] <- NA_real_
      section_rows[[sec]] <- na_row
    } else {
      filtered <- design$interviews[design$interviews[[section_col]] == sec, ]
      sec_design <- rebuild_interview_survey(design, filtered, section = sec) # nolint: object_usage_linter

      if (!is.null(by_info$species_var)) {
        # Species path: HPUE per species inside this section, from this
        # section's own interviews.
        sp_df <- estimate_hpue_species(
          # nolint: object_usage_linter
          sec_design,
          species_col = by_info$species_var,
          interview_by_vars = by_info$interview_vars,
          variance_method = variance_method,
          conf_level = conf_level,
          estimator = estimator,
          targeted = targeted
        )
        sec_row_df[[sec]] <- attr(sp_df, "ci_df")
        sp_tbl <- tibble::as_tibble(structure(sp_df, ci_df = NULL)) # the df is in sec_row_df
        sp_df <- tibble::add_column(sp_tbl, !!section_col := sec, .before = 1)
        sp_df$data_available <- TRUE
        section_rows[[sec]] <- sp_df
      } else if (!is.null(by_info$interview_vars)) {
        result <- estimate_harvest_grouped(
          # nolint: object_usage_linter
          sec_design,
          by_info$interview_vars,
          variance_method,
          conf_level,
          estimator,
          pool_by_effort = rate_pooling_on()
        )
        row_df <- tibble::add_column(result$estimates, !!section_col := sec, .before = 1)
        row_df$data_available <- TRUE
        sec_row_df[[sec]] <- result$ci_df
        section_rows[[sec]] <- row_df
      } else {
        result <- estimate_harvest_total(
          # nolint: object_usage_linter
          sec_design,
          variance_method,
          conf_level,
          estimator,
          pool_by_effort = rate_pooling_on()
        )
        row <- result$estimates
        sec_row_df[[sec]] <- result$ci_df
        section_rows[[sec]] <- tibble::tibble(
          !!section_col := sec,
          estimate = row$estimate,
          se = row$se,
          ci_lower = row$ci_lower,
          ci_upper = row$ci_upper,
          n = row$n,
          data_available = TRUE
        )
      }
    }
  }

  result_df <- dplyr::bind_rows(section_rows)

  new_creel_estimates(
    # nolint: object_usage_linter
    estimates = result_df,
    # Each row keeps its section estimate's own df (GH #585).
    ci_df = unlist(sec_row_df, use.names = FALSE),
    method = if (identical(estimator, "mor")) {
      if (mortr_active) {
        "mean-of-ratios-truncated-hpue-sections"
      } else {
        "mean-of-ratios-hpue-sections"
      }
    } else {
      "ratio-of-means-hpue-sections"
    },
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = if (!is.null(by_info$all_vars)) c(section_col, by_info$all_vars) else section_col,
    estimator = if (mortr_active) "mortr" else estimator,
    unit = rate_unit(design) # nolint: object_usage_linter
  )
}

#' Per-section release rate (RPUE) estimation
#'
#' @keywords internal
#' @noRd
estimate_release_rate_sections <- function(
  design,
  by_quo,
  variance_method, # nolint: object_length_linter
  conf_level,
  missing_sections,
  estimator = "ratio-of-means",
  targeted = TRUE
) {
  # `estimator` arrives as the caller asked for it, so that the label below can
  # say whether truncation was mandatory. Everything downstream branches on the
  # normalised value, and receives exactly what it received before this slot
  # existed: truncation itself already ran in the caller, above the section
  # dispatch, so "mortr" is a reporting distinction here and nothing more.
  mortr_active <- identical(estimator, "mortr")
  estimator <- if (mortr_active) "mor" else estimator

  section_col <- design[["section_col"]]
  registered_sections <- design$sections[[section_col]]
  present_sections <- unique(design$interviews[[section_col]])
  absent_sections <- setdiff(registered_sections, present_sections)

  # Handle missing sections
  if (length(absent_sections) > 0) {
    n_absent <- length(absent_sections) # nolint: object_usage_linter
    if (missing_sections == "error") {
      creel_abort(c(
        "{n_absent} missing section(s) in interview data.",
        "x" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "All registered sections must have interview data, or use {.arg missing_sections = 'warn'}."
      ))
    } else {
      creel_warn(c(
        "{n_absent} missing section(s) in interview data.",
        "!" = "Section(s) not found: {.val {absent_sections}}",
        "i" = "Inserting NA row(s) with {.field data_available = FALSE}."
      ),
      class = c("creel_warning_missing_sections", "creel_warning")
      )
    }
  }

  # Resolve by= ONCE before the section loop, species split out first. The
  # public function returns into this branch before its own species dispatch
  # runs, so a species selector has to be recognised here or it never reaches
  # species estimation at all: resolved against the interviews alone it failed
  # with "Column `species` doesn't exist", because species lives in the catch
  # table and is in neither the interviews nor the counts (GH #257).
  by_info <- resolve_species_by(by_quo, design) # nolint: object_usage_linter

  # A sectioned result is already one row per section, so naming the section
  # column in by= asks for a split that has happened. Without this the selector
  # resolved, the section column was added a second time, and the call failed
  # inside tibble::add_column() on a duplicated name. The three totals already
  # refuse it here (GH #255); no rate path did (GH #265).
  refuse_section_in_by( # nolint: object_usage_linter
    by_info$interview_vars,
    design,
    error_call = rlang::caller_env()
  )

  section_rows <- vector("list", length(registered_sections))
  sec_row_df <- stats::setNames(vector("list", length(registered_sections)), registered_sections)
  names(section_rows) <- registered_sections

  for (sec in registered_sections) {
    if (sec %in% absent_sections) {
      na_row <- tibble::tibble(
        !!section_col := sec,
        estimate = NA_real_,
        se = NA_real_,
        ci_lower = NA_real_,
        ci_upper = NA_real_,
        n = 0L,
        data_available = FALSE
      )
      if (!is.null(by_info$all_vars)) {
        for (v in by_info$all_vars) {
          na_row[[v]] <- NA_character_
        }
      }
      sec_row_df[[sec]] <- NA_real_
      section_rows[[sec]] <- na_row
    } else {
      filtered <- design$interviews[design$interviews[[section_col]] == sec, ]
      sec_design <- rebuild_interview_survey(design, filtered, section = sec) # nolint: object_usage_linter

      # Species path first, and off `sec_design`: estimate_release_rate_species()
      # builds its own per-species release data, so handing it the pooled
      # `design_rel` below would transform an already-transformed design.
      if (!is.null(by_info$species_var)) {
        sp_df <- estimate_release_rate_species(
          # nolint: object_usage_linter
          sec_design,
          species_col = by_info$species_var,
          interview_by_vars = by_info$interview_vars,
          variance_method = variance_method,
          conf_level = conf_level,
          estimator = estimator,
          targeted = targeted
        )
        sec_row_df[[sec]] <- attr(sp_df, "ci_df")
        sp_tbl <- tibble::as_tibble(structure(sp_df, ci_df = NULL)) # the df is in sec_row_df
        sp_df <- tibble::add_column(sp_tbl, !!section_col := sec, .before = 1)
        sp_df$data_available <- TRUE
        section_rows[[sec]] <- sp_df
        next
      }

      # Build release data for this section's filtered design
      release_data <- estimate_release_build_data(sec_design, species = NULL) # nolint: object_usage_linter
      release_data$.release_effort <- release_data[[sec_design$angler_effort_col]]

      design_rel <- sec_design
      design_rel$interviews <- release_data
      design_rel$catch_col <- ".release_count"
      design_rel$angler_effort_col <- ".release_effort"

      strata_cols <- sec_design$strata_cols
      strata_formula <- if (!is.null(strata_cols) && length(strata_cols) > 0L) {
        stats::reformulate(strata_cols)
      } else {
        NULL
      }
      design_rel$interview_survey <- build_interview_survey(
        # nolint: object_usage_linter
        release_data,
        strata = strata_formula,
        psu = interview_psu_col(design, release_data), frame = interview_day_frame(sec_design) # nolint: object_usage_linter
      )
      # Carried, so a later build from design_rel's filtered rows keeps these days (GH #663).
      design_rel$interview_day_frame <- interview_day_frame(sec_design) # nolint: object_usage_linter

      if (!is.null(by_info$interview_vars)) {
        result <- estimate_cpue_grouped(
          # nolint: object_usage_linter
          design_rel,
          by_info$interview_vars,
          variance_method,
          conf_level,
          estimator,
          pool_by_effort = rate_pooling_on()
        )
        row_df <- tibble::add_column(result$estimates, !!section_col := sec, .before = 1)
        row_df$data_available <- TRUE
        sec_row_df[[sec]] <- result$ci_df
        section_rows[[sec]] <- row_df
      } else {
        result <- estimate_cpue_total(design_rel, variance_method, conf_level, estimator, pool_by_effort = rate_pooling_on()) # nolint: object_usage_linter
        row <- result$estimates
        sec_row_df[[sec]] <- result$ci_df
        section_rows[[sec]] <- tibble::tibble(
          !!section_col := sec,
          estimate = row$estimate,
          se = row$se,
          ci_lower = row$ci_lower,
          ci_upper = row$ci_upper,
          n = row$n,
          data_available = TRUE
        )
      }
    }
  }

  result_df <- dplyr::bind_rows(section_rows)

  new_creel_estimates(
    # nolint: object_usage_linter
    estimates = result_df,
    # Each row keeps its section estimate's own df (GH #585).
    ci_df = unlist(sec_row_df, use.names = FALSE),
    method = if (identical(estimator, "mor")) {
      if (mortr_active) {
        "mean-of-ratios-truncated-rpue-sections"
      } else {
        "mean-of-ratios-rpue-sections"
      }
    } else {
      "ratio-of-means-rpue-sections"
    },
    variance_method = variance_method,
    design = design,
    conf_level = conf_level,
    by_vars = if (!is.null(by_info$all_vars)) c(section_col, by_info$all_vars) else section_col,
    estimator = if (mortr_active) "mortr" else estimator,
    unit = rate_unit(design) # nolint: object_usage_linter
  )
}
