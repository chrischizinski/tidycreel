# Estimate CPUE (Catch Per Unit Effort) from a creel survey design

Computes CPUE estimates with standard errors and confidence intervals
from a creel survey design with attached interview data. Supports both
ratio-of-means (for complete trips) and mean-of-ratios (for incomplete
trips) estimation methods.

## Usage

``` r
estimate_catch_rate(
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
)
```

## Arguments

- design:

  A creel_design object with interviews attached via
  [`add_interviews`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md).
  The design must have an interview survey object constructed with catch
  and effort columns.

- by:

  Optional tidy selector for grouping variables. Accepts bare column
  names (e.g., `by = day_type`), multiple columns (e.g.,
  `by = c(day_type, location)`), or tidyselect helpers (e.g.,
  `by = starts_with("day")`). When NULL (default), computes a single
  CPUE estimate across all interviews.

  Two kinds of column are not groupings and are refused: the interview
  id, as registered by
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  or
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md),
  which holds one value per interview and so leaves no within-group
  variance to estimate; and columns the package derived rather than the
  user supplying, such as `.angler_effort`. A wildcard selector drops
  the derived columns silently; asking for one specifically is an error.
  A column of your own is never treated as derived, whatever it is
  called.

- variance:

  Character string specifying variance estimation method. Options:
  `"taylor"` (default, Taylor linearization), `"bootstrap"` (bootstrap
  resampling with 500 replicates), or `"jackknife"` (jackknife
  resampling, automatic JKn/JK1 selection).

- conf_level:

  Numeric confidence level for confidence intervals (default: 0.95 for
  95% confidence intervals). Must be between 0 and 1.

- estimator:

  Character string specifying estimation method. Options:
  `"ratio-of-means"` (default, for complete trips), `"mor"`
  (mean-of-ratios, for incomplete trips), or `"mortr"` (truncated
  mean-of-ratios — same as `"mor"` but `truncate_at` is mandatory and
  defaults to 0.5 h). MOR and MORtr require the trip_status field and
  error if no incomplete trips are available. See Details.

- use_trips:

  Character string specifying which trip type to use when trip_status
  field is provided. Options: `"complete"` uses only complete trips with
  ratio-of-means estimator; `"incomplete"` uses only incomplete trips
  with MOR; `"all"` uses all interviews (complete + incomplete) with MOR
  — the correct choice for roving designs; `"diagnostic"` estimates CPUE
  using both trip types and returns a comparison table. Default is NULL.
  When NULL and `interview_type = "roving"` (set via `add_interviews`),
  automatically defaults to `"all"` + MOR. Otherwise defaults to
  `"complete"`. Parameter is ignored when trip_status field is not
  provided (backward compatibility). For bus-route and ice designs the
  set is `"complete"` (default), `"incomplete"` or `"diagnostic"`;
  `"all"` is not an estimator there, and the roving auto-route to
  `"all"` + MOR does not apply. See Details.

- truncate_at:

  Numeric minimum trip duration (hours) for MOR estimation. Default is
  0.5 hours (30 minutes) per Hoenig et al. (1997) to prevent unstable
  variance from very short trips. Trips with duration \< truncate_at are
  excluded before MOR estimation. Set to NULL to disable truncation
  (research mode only). Ignored for ratio-of-means estimator.

- targeted:

  Logical. When `TRUE` (default), all trips are used. When `FALSE`,
  zero-catch trips are excluded before estimation — appropriate for
  non-targeted species where most trips have zero catch. The estimate is
  then the rate among the trips that were kept, not the fishery-wide
  rate. A `cli_warn()` is emitted when more than 70\\ trips have zero
  catch and `targeted = TRUE` (possible mis-specification).

  Which estimators read it, and what "zero catch" means to each:

  - `"mor"` / `"mortr"` without `by = species`: excludes trips with zero
    *total* catch.

  - `"mor"` / `"mortr"` with `by = species`: excludes, per species, the
    trips that caught none of that species. The 70\\ total catch, which
    made them inert on any species request (GH \#304).

  - `"regression"` with `by = species`: same per-species exclusion (GH
    \#290).

  - `"regression"` without `by = species`: ignored.

  - `"ratio-of-means"`: ignored on every path.

- missing_sections:

  Character string controlling behavior when a registered section has no
  interview observations. `"warn"` (default) emits a `cli_warn()` and
  inserts an NA row with `data_available = FALSE`. `"error"` aborts with
  `cli_abort()`. Ignored for non-sectioned designs.

- force_origin:

  Logical. When `estimator = "regression"`, whether to force the
  regression through the origin (`catch ~ effort - 1`). Default `TRUE`
  (standard CPUE\\\_3\\ formulation per Petrere et al. 2010). Set to
  `FALSE` to allow a free intercept. Ignored for other estimators.

## Value

A creel_estimates S3 object (list) with components: estimates (tibble
with estimate, se, ci_lower, ci_upper, n columns, plus grouping columns
if `by` is specified), method (character: names the estimator and the
shape of the result. The base names are `"ratio-of-means-cpue"`,
`"mean-of-ratios-cpue"`, `"mean-of-ratios-truncated-cpue"` and
`"regression-cpue"`, each gaining a `"-sections"` suffix on a sectioned
design. The `"-species"` suffix, and the `"-per-angler"` suffix when
normalized, mark a species-level and an angler-normalized result
respectively; `"regression-cpue-species"` is returned for a species
request under `estimator = "regression"`), variance_method (character:
the variance that ran, the `variance` argument, for every estimator
including `"regression"`), design (reference to source creel_design),
conf_level (numeric), and by_vars (character vector of grouping variable
names or NULL). The `estimator` component records the estimator as you
asked for it, `"mortr"` included, which `method` cannot: it reports
mandatory truncation and the default threshold with the same string.

## Details

The mean of ratios is derived for anglers (Hoenig et al. 1997), and an
interview is a party: meeting a party meets all its anglers. When
[`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
was given an `n_anglers` column, each party's rate per angler-hour is
therefore weighted by its size, so the estimate is total catch over
total angler-hours rather than an average over parties (GH \#513).
Without one, or with a constant party size, every party counts once.

**Trip Type Selection (use_trips):** When trip_status is provided, the
`use_trips` parameter controls which trips are used for estimation. For
access-point designs (`interview_type = "access"`, the default),
`use_trips` defaults to `"complete"`: interviews are taken at trip end,
so complete trips are representative and avoid length-of-stay bias
(Pollock et al. 1994). For roving designs (`interview_type = "roving"`),
`use_trips` automatically defaults to `"all"` with the MOR estimator:
the clerk intercepts trips mid-stream, so all interviews — complete and
incomplete — are valid inputs (Hoenig et al. 1997). Set
`use_trips = "incomplete"` to restrict MOR to incomplete trips only. Set
`use_trips = "diagnostic"` to run both complete and incomplete trip
estimation and return a comparison object with difference metrics.
Diagnostic mode requires both trip types. When trip_status is not
provided, use_trips is ignored for backward compatibility with v0.2.0.

**Ratio-of-Means (default):** CPUE is estimated as the ratio of total
catch to total effort. This is the appropriate estimator for complete
trip interviews (interview at trip end). The function uses
survey::svyratio() internally, which correctly accounts for the
correlation between catch and effort in variance estimation.

**Mean-of-Ratios (MOR):** When `estimator = "mor"`, CPUE is estimated as
the mean of individual catch/effort ratios. This is the statistically
appropriate estimator for incomplete trip interviews (interview during
trip). MOR automatically filters to incomplete trips only and requires
the trip_status field. The function uses survey::svymean() on individual
ratios.

**Trip Truncation:** Very short incomplete trips can produce extreme
catch/effort ratios that dominate variance estimation. Following Hoenig
et al. (1997), the default `truncate_at = 0.5` hours (30 minutes)
excludes trips shorter than this threshold before MOR estimation. The
survey design is rebuilt with the truncated sample for correct variance
computation. Set `truncate_at = NULL` to disable truncation (research
mode only). Truncation only applies to MOR estimator; ratio-of-means
ignores this parameter.

The function performs sample size validation before estimation: errors
if n \< 10 (ungrouped or any group), warns if 10 \<= n \< 30. For MOR,
validation uses the post-truncation sample size. This follows best
practices for ratio estimation stability.

When grouped estimation is used (`by` is not NULL), survey::svyby()
correctly accounts for domain estimation variance.

**Variance estimation methods:**

- `"taylor"` (default): Taylor linearization, computationally efficient
  and appropriate for smooth statistics like ratios.

- `"bootstrap"`: Bootstrap resampling with 500 replicates. Appropriate
  for verifying Taylor assumptions.

- `"jackknife"`: Jackknife resampling (automatic JKn or JK1 selection
  based on design). Alternative resampling method.

## Note

When called on a sectioned design, no `.lake_total` row is produced.
Catch rates (fish per angler-hour) are not additive across sections.
Lake-wide catch rate requires a separate unsectioned call on the full
design. See
[`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
for lake-wide total catch estimation.

`estimator = "regression"` is the slope of catch on angler effort across
interviews: `sum(c e) / sum(e^2)` through the origin, a ratio estimated
with
[`survey::svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html), or
the [`survey::svyglm()`](https://rdrr.io/pkg/survey/man/svyglm.html)
coefficient with an intercept. Its standard error comes from the same
day-clustered interview survey as the other rates, under the `variance`
method you ask for, and a stratum or group interviewed on a single day
is refused (GH \#665); it was a leave-one-interview-out jackknife. On a
sectioned design it fits one regression per section, on that section's
interviews alone, so section-level regression standard errors rest on
that section's days and are correspondingly less stable. This is a
property of sectioning rather than of the estimator; a section with
fewer than three interviews cannot be fitted at all. `species` in `by`
fits one regression per species, on that species' catch against the same
angler effort, with zero-catch interviews retained by default.

## Rates across strata

A rate estimated across strata – with no `by`, or with `by` columns that
are not all strata – is the population rate: the season's total of the
fish counted (caught, harvested or released, as the function estimates)
over its total effort, built stratum by stratum (Pollock et al. 1994,
sec. 15.3.3.6): \$\$\hat{R} = \sum_h \hat{E}\_h \hat{R}\_h / \sum_h
\hat{E}\_h,\$\$ where \\\hat{E}\_h\\ is the stratum's effort from
`estimate_effort(design, by = <strata>)`. Each interview in stratum
\\h\\ is weighted \\\hat{E}\_h / D_h\\, with \\D_h\\ the stratum's
interviewed effort (or, for a mean of ratios, its interviewed anglers),
so a group that is not a stratum is weighted by its own effort in each
stratum. The standard error adds the effort estimate's variance to the
interview survey's, by the delta method.

Pooling the interviews alone would weight each stratum by how heavily it
was interviewed, not by how much it was fished: sampling weekends more
often than weekdays, or taking the same number of interviews on quiet
and busy days, then biases the rate. On a simulated season the
interview-weighted rate was off by +22 and -11 percent (GH \#691).

A design with more than one stratum therefore needs counts for such a
rate and is refused without them (class
`creel_error_rate_needs_effort`); a rate `by` the strata needs none. A
stratum that was fished but has no interviews among the trips used
(`use_trips`) has no rate, so the pooled rate is refused, naming it,
rather than reported over the other strata as though it covered the
season. Within one stratum nothing is pooled and nothing changes.

The same combination applies on every route:

- `by = species`: each species' rate is weighted by the strata's effort,
  so the species rates sum to the all-species rate.

- Sectioned designs: each section's rate is weighted by that section's
  own effort in each stratum, from its own counts.

- `estimator = "regression"`: each stratum's slope is estimated on its
  own and \\\hat{R} = \sum_h \hat{E}\_h \hat{b}\_h / \sum_h
  \hat{E}\_h\\, with the variance of the slopes and of the effort. A
  regression grouped by a column that is not a stratum is refused (class
  `creel_error_regression_pooled_group`): such a group has no effort of
  its own to weight its slopes by.

- Bus-route and ice designs: each stratum's days are weighted by its
  calendar days over its sampled days, so the rate is the expanded catch
  over the expanded effort. The sampled days must include days nobody
  fished, so the design's register (`creel_design(sampled = )`) is
  required, and the call is refused without it.

## Rates within a day

Within a stratum, every interview has the same weight. The rate is a
ratio of the stratum's totals only if the interviews are self-weighting
within the day: every angler present is interviewed, or the number of
interviews on a day is proportional to the anglers fishing it. A fixed
number of interviews a day counts a busy day no more than a quiet one,
and if the rate also differs between busy and quiet days the rate is
biased (Lohr 2022, sec. 7.2.2; GH \#698). Either condition alone gives
about no bias. The same holds for a mean of ratios, whose interviews are
weighted equally too.
[`check_interview_weighting()`](https://chrischizinski.com/tidycreel/dev/reference/check_interview_weighting.md)
compares interviews with counts day by day and flags strata where this
matters for the complete-trip ratio of means; it does not compute the
mean-of-ratios rate.

## Package Options

**Complete Trip Percentage Threshold:** The package option
`tidycreel.min_complete_pct` controls the threshold for complete trip
percentage warnings (default: 0.10 = 10\\ percentage of complete trips
falls below this threshold, a warning is issued referencing Pollock et
al. roving-access design best practices. Users can set a custom
threshold for their session:

`options(tidycreel.min_complete_pct = 0.05)`

The default 10\\ scientifically valid estimation. Lowering the threshold
is appropriate only for special cases with documented justification.
Warnings help ensure data quality and guide users toward diagnostic
validation when complete trip samples are insufficient.

## References

Pollock, K. H., Jones, C. M., and Brown, T. L. (1994). *Angler Survey
Methods and Their Applications in Fisheries Management*. American
Fisheries Society Special Publication 25.

Lohr, S. L. (2022). *Sampling: Design and Analysis*, 3rd ed. CRC Press,
Boca Raton, FL.

## See also

Other "Estimation":
[`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md),
[`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md),
[`compare_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/compare_estimates.md),
[`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md),
[`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md),
[`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md),
[`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md),
[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md),
[`est_mean_age()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_age.md),
[`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md),
[`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
[`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md),
[`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md),
[`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md),
[`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
[`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
[`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)

## Examples

``` r
# Basic ungrouped CPUE
calendar <- data.frame(
  date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04")),
  day_type = c("weekday", "weekday", "weekend", "weekend")
)
design <- creel_design(calendar, date = date, strata = day_type)
# Counts: a rate across day types is weighted by each day type's effort
counts <- data.frame(
  date = calendar$date, day_type = calendar$day_type,
  effort_hours = c(20, 25, 60, 70)
)
design <- add_counts(design, counts)
#> Warning: Every calendar day has a count: all 4 days of the calendar were sampled.
#> ! Expanded totals (`target = "period_total"`, the default) are then census
#>   totals of these days only.
#> ℹ If the calendar was built from the sampled dates, rebuild it with every day
#>   of the season, e.g. with `creel_calendar()`.

interviews <- data.frame(
  date = as.Date(rep(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04"), each = 10)),
  catch_total = rpois(40, lambda = 3),
  hours_fished = runif(40, min = 1, max = 6),
  # Both trip types on every day, so each day type has a rate from either
  trip_status = rep(c("complete", "incomplete"), times = 20),
  trip_duration = runif(40, min = 1, max = 6)
)

design_with_interviews <- add_interviews(design, interviews,
  catch = catch_total,
  effort = hours_fished,
  trip_status = trip_status,
  trip_duration = trip_duration
)
#> Warning: ! No `n_anglers` provided — assuming 1 angler per interview.
#> ℹ Pass `n_anglers = <column>` to use actual party sizes for angler-hour
#>   normalization.
#> ℹ If the interviews really are one angler each, pass `n_anglers = 1` to state
#>   that and silence this warning.
#> ℹ 1 interview has zero catch.
#>   Zero catch is usual; check it is not missing data recorded as 0.
#> ℹ Added 40 interviews: 20 complete (50%), 20 incomplete (50%)
result <- estimate_catch_rate(design_with_interviews)
#> ℹ Using complete trips for CPUE estimation
#>   (n=20, 50% of 40 interviews) [default]
#> Warning: Small sample size for CPUE estimation.
#> ! Sample size is 20. Ratio estimates are more stable with n >= 30.
#> ℹ Variance estimates may be unstable with n < 30.
#> ℹ Repeats on this design are recorded, not printed: see `get_warnings()`.
#> Warning: Instantaneous counts were expanded without a period length.
#> ℹ No `period_length_col` was supplied to `add_counts()`, so the estimate is the
#>   count column summed over days.
#> ! If that column holds an instantaneous angler count, the result is the anglers
#>   present at the counted moments, not angler-hours: a count becomes effort only
#>   when multiplied by its period length. The package cannot tell which unit the
#>   column is in.
#> ℹ Supply the period each count was randomised within: `add_counts(design,
#>   counts, period_length_col = <col>)`.
#> ℹ Repeats on this design are recorded, not printed: see `get_warnings()`.
#> Warning: 2 strata have fewer than 3 observations:
#> • Stratum weekday: 2 observations
#> • Stratum weekend: 2 observations
#> ! Sparse strata produce unstable variance estimates.
#> ℹ Consider combining sparse strata or collecting more data.
#> ℹ Repeats on this design are recorded, not printed: see `get_warnings()`.
#> Warning: 2 groups have fewer than 3 observations:
#> • Group day_type=weekday: 2 observations
#> • Group day_type=weekend: 2 observations
#> ! Sparse groups produce unstable variance estimates.
#> ℹ Consider combining sparse groups or collecting more data.
#> ℹ Repeats on this design are recorded, not printed: see `get_warnings()`.
print(result)
#> 
#> ── Creel Survey Estimates ──────────────────────────────────────────────────────
#> Method: Ratio-of-Means CPUE
#> Variance: Taylor linearization
#> Confidence level: 95%
#> Unit: fish/party-hour
#> 
#> # A tibble: 1 × 5
#>   estimate     se ci_lower ci_upper     n
#>      <dbl>  <dbl>    <dbl>    <dbl> <int>
#> 1    0.826 0.0908    0.448     1.20    20

# Grouped by day_type
result_grouped <- estimate_catch_rate(design_with_interviews, by = day_type)
#> ℹ Using complete trips for CPUE estimation
#>   (n=20, 50% of 40 interviews) [default]
print(result_grouped)
#> 
#> ── Creel Survey Estimates ──────────────────────────────────────────────────────
#> Method: Ratio-of-Means CPUE
#> Variance: Taylor linearization
#> Confidence level: 95%
#> Grouped by: day_type
#> Unit: fish/party-hour
#> 
#> # A tibble: 2 × 6
#>   day_type estimate    se ci_lower ci_upper     n
#>   <chr>       <dbl> <dbl>    <dbl>    <dbl> <int>
#> 1 weekday     1.18  0.221   -1.63      3.98    10
#> 2 weekend     0.704 0.106   -0.636     2.05    10

# Custom confidence level
result_90 <- estimate_catch_rate(design_with_interviews, conf_level = 0.90)
#> ℹ Using complete trips for CPUE estimation
#>   (n=20, 50% of 40 interviews) [default]

# Bootstrap variance estimation
result_boot <- estimate_catch_rate(design_with_interviews, variance = "bootstrap")
#> ℹ Using complete trips for CPUE estimation
#>   (n=20, 50% of 40 interviews) [default]

# Mean-of-ratios for incomplete trips
result_mor <- estimate_catch_rate(design_with_interviews, estimator = "mor")
#> ℹ Using incomplete trips for CPUE estimation
#>   (n=20, 50% of 40 interviews)
#> ! MOR estimator for incomplete trips. Complete trips preferred.
#> ℹ Using MOR with n=20 incomplete of 20 total interviews.
#> ℹ Incomplete trips may have length-of-stay bias (Pollock et al.).
#> ℹ Validate incomplete estimates with `validate_incomplete_trips()`.
#> ℹ MOR truncation: 0 trips excluded (all >= 0.5 hours)

# Mean-of-ratios with custom truncation threshold
result_mor_1h <- estimate_catch_rate(design_with_interviews, estimator = "mor", truncate_at = 1.0)
#> ℹ Using incomplete trips for CPUE estimation
#>   (n=20, 50% of 40 interviews)
#> ! MOR estimator for incomplete trips. Complete trips preferred.
#> ℹ Using MOR with n=20 incomplete of 20 total interviews.
#> ℹ Incomplete trips may have length-of-stay bias (Pollock et al.).
#> ℹ Validate incomplete estimates with `validate_incomplete_trips()`.
#> ℹ MOR truncation: 0 trips excluded (all >= 1 hours)
```
