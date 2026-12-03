# Estimate harvest (HPUE: Harvest Per Unit Effort) from a creel survey design

Computes HPUE estimates with standard errors and confidence intervals
from a creel survey design with attached interview data. Uses
ratio-of-means estimation via survey::svyratio() to properly account for
ratio variance. HPUE measures the rate of kept fish (harvest) per unit
effort, distinguished from total catch rate (CPUE which includes both
kept and released fish). Roving designs, and `estimator = "mor"`, use
the mean of ratios instead; with an `n_anglers` column each party is
weighted by its size, as in
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
(GH \#513).

## Usage

``` r
estimate_harvest_rate(
  design,
  by = NULL,
  variance = "taylor",
  conf_level = 0.95,
  verbose = FALSE,
  use_trips = NULL,
  estimator = NULL,
  truncate_at = 0.5,
  missing_sections = "warn",
  targeted = TRUE
)
```

## Arguments

- design:

  A creel_design object with interviews attached via
  [`add_interviews`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md).
  The design must have an interview survey object constructed with
  harvest, catch, and effort columns.

- by:

  Optional tidy selector for grouping variables. Accepts bare column
  names (e.g., `by = day_type`), multiple columns (e.g.,
  `by = c(day_type, location)`), or tidyselect helpers (e.g.,
  `by = starts_with("day")`). When NULL (default), computes a single
  HPUE estimate across all interviews.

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

- verbose:

  Logical. If TRUE, prints an informational message identifying which
  estimator path was used. Default FALSE.

- use_trips:

  Character string specifying which interviews to include. For standard
  (non-bus-route) designs: `"complete"` (default) restricts to completed
  trips only; `"all"` uses all interviews including incomplete trips.
  `"complete"` is the statistically preferred default because
  incomplete-trip HPUE underestimates harvest when anglers keep
  additional fish after the interview (Hansen & Van Kirk 2010). Fish
  already in the livewell are directly observable, so `"all"` remains
  available for analyses that prefer the larger interview set. For
  bus-route designs: `"complete"` (default), `"incomplete"`, or
  `"diagnostic"`; `"all"` is not an estimator there, because pooling the
  two kinds of trip applies the complete-trip ratio of Horvitz-Thompson
  totals to numerators that are catch so far. Matching is exact on both
  paths, and unrecognised values are an error. When `trip_status` was
  not provided to
  [`add_interviews`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md),
  this argument has no effect for standard designs.

- estimator:

  Character string selecting the rate estimator: `"ratio-of-means"` (a
  ratio of totals), `"mor"` (the mean of per-interview ratios), or
  `"mortr"` (`"mor"` with truncation made mandatory). Default `NULL`
  means "not specified". When `use_trips` and `estimator` are *both*
  unspecified and the design was built with
  `add_interviews(interview_type = "roving")`, the pair resolves to
  all-trip truncated MOR; otherwise it resolves to complete-trip
  ratio-of-means. Specifying either one suppresses the automatic
  routing.

  Hoenig et al. (1997) recommend the truncated mean of ratios for a
  roving survey because the clerk intercepts trips mid-stream. That
  argument is about the interview rather than about which fish are
  counted, so it applies to this rate exactly as it applies to the catch
  rate. Bus-route and ice designs return before this resolution and are
  unaffected.

- truncate_at:

  Numeric minimum trip duration in hours for the mean-of-ratios
  estimator (default `0.5`, i.e. 30 minutes). Trips shorter than this
  are discarded before the mean of ratios is taken. Hoenig et al. (1997)
  recommend the 30-minute threshold because the untruncated
  mean-of-ratios estimator has infinite asymptotic variance: `1/L` has
  infinite expectation as trip length approaches zero. The threshold
  applies to elapsed trip duration, not to angler-hours. Set to `NULL`
  to disable; the bus-route path warns when it is disabled there, the
  standard mean-of-ratios path treats it as a documented opt-out and is
  silent, matching
  [`estimate_catch_rate`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).
  Ignored under `"ratio-of-means"`. An interview whose duration is
  missing cannot be shown to meet the threshold, so it is excluded and
  reported separately from the trips excluded as too short.

- missing_sections:

  Character string controlling behavior when a registered section has no
  interview observations. `"warn"` (default) emits a `cli_warn()` and
  inserts an NA row with `data_available = FALSE`. `"error"` aborts with
  `cli_abort()`. Ignored for non-sectioned designs.

- targeted:

  Logical. When `TRUE` (default), all trips are used. When `FALSE`, the
  interviews that recorded none of the species being estimated are
  excluded before MOR/MORtr estimation, so the result is the rate among
  trips that harvested it rather than the fishery-wide rate. A
  `cli_warn()` names the species and the percentage excluded, and a
  separate warning fires when more than 70\\ species under
  `targeted = TRUE` (possible mis-specification).

  Requires `by = species`: without one there is no per-species count to
  test, and the only available test would be "recorded nothing at all",
  which is a different estimand. `targeted = FALSE` without
  `by = species` is an error rather than a silent no-op (GH \#307).

  Ignored for the `ratio-of-means` estimator, as for
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).
  Note that the `estimate_total_*()` functions deliberately do not
  accept it — see their documentation for why a targeted rate has no
  matching total.

## Value

A creel_estimates S3 object (list) with components: estimates (tibble
with estimate, se, ci_lower, ci_upper, n columns, plus grouping columns
if `by` is specified), method (character: `"ratio-of-means-hpue"`,
`"mean-of-ratios-hpue"` or `"mean-of-ratios-truncated-hpue"`, with a
`"-species"` or `"-sections"` suffix on those paths), variance_method
(character: reflects the variance parameter value used), design
(reference to source creel_design), conf_level (numeric), and by_vars
(character vector of grouping variable names or NULL). The `estimator`
component records the estimator as you asked for it, `"mortr"` included,
which `method` cannot: it reports mandatory truncation and the default
threshold with the same string. For bus-route designs, a
"site_contributions" attribute is also present.

## Details

HPUE is estimated as the ratio of total harvest (kept fish) to total
effort (ratio-of-means estimator). This is the appropriate estimator for
average harvest rates when trip lengths (effort) vary. The function uses
survey::svyratio() internally, which correctly accounts for the
correlation between harvest and effort in variance estimation.

HPUE will always be less than or equal to CPUE for the same data, since
harvest (kept fish) is a subset of total catch.

The function performs sample size validation before estimation: errors
if n \< 10 (ungrouped or any group), warns if 10 \<= n \< 30. This
follows best practices for ratio estimation stability.

When grouped estimation is used (`by` is not NULL), survey::svyby() with
svyratio correctly accounts for domain estimation variance.

**Variance estimation methods:**

- `"taylor"` (default): Taylor linearization, computationally efficient
  and appropriate for smooth statistics like ratios.

- `"bootstrap"`: Bootstrap resampling with 500 replicates. Appropriate
  for verifying Taylor assumptions.

- `"jackknife"`: Jackknife resampling (automatic JKn or JK1 selection
  based on design). Alternative resampling method.

## Note

Bus-route designs use a different estimator for each trip type, because
each is the estimator that trip type supports. `use_trips = "complete"`
returns the ratio of the two Horvitz-Thompson totals (Jones & Pollock
2012, Eq. 19.4 and 19.5). `use_trips = "incomplete"` returns a
truncated, design-weighted mean of the individual angler rates (Hoenig
et al. 1997), whose expectation is the ratio of total harvest to total
effort; the ratio of means is biased for anglers intercepted mid-trip,
weighting individual rates by the square of completed trip length. Both
report fish per angler-hour, so `use_trips = "diagnostic"` compares like
with like.

When called on a sectioned design, no `.lake_total` row is produced.
Harvest rates (fish per angler-hour) are not additive across sections.
Lake-wide harvest rate requires a separate unsectioned call.

This function defaults to using **completed-trip** interviews only for
HPUE estimation (`use_trips = "complete"`). Incomplete-trip HPUE
underestimates harvest when anglers continue fishing and keep additional
fish after being interviewed (Hansen & Van Kirk 2010), so restricting to
completed trips is the statistically preferred default. Fish already in
the livewell at interview time are directly observable, so
`use_trips = "all"` remains available to include incomplete-trip
interviews.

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

## See also

[`estimate_catch_rate`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
for total catch rate estimation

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
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
[`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
[`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md),
[`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md),
[`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
[`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
[`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)

## Examples

``` r
# Basic ungrouped HPUE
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

set.seed(123)
interviews <- data.frame(
  date = as.Date(rep(c("2024-06-01", "2024-06-02", "2024-06-03", "2024-06-04"), each = 10)),
  catch_total = rpois(40, lambda = 3),
  hours_fished = runif(40, min = 1, max = 6),
  # Both trip types on every day, so each day type has a rate from either
  trip_status = rep(c("complete", "incomplete"), times = 20),
  trip_duration = runif(40, min = 1, max = 6)
)
# Harvest is subset of catch (kept fish)
interviews$catch_kept <- pmax(0, interviews$catch_total - rbinom(40, size = 2, prob = 0.3))

design_with_interviews <- add_interviews(design, interviews,
  catch = catch_total,
  harvest = catch_kept,
  effort = hours_fished,
  trip_status = trip_status,
  trip_duration = trip_duration
)
#> Warning: ! No `n_anglers` provided — assuming 1 angler per interview.
#> ℹ Pass `n_anglers = <column>` to use actual party sizes for angler-hour
#>   normalization.
#> ℹ If the interviews really are one angler each, pass `n_anglers = 1` to state
#>   that and silence this warning.
#> ℹ 3 interviews have zero catch.
#>   Zero catch is usual; check it is not missing data recorded as 0.
#> ℹ Added 40 interviews: 20 complete (50%), 20 incomplete (50%)
result <- estimate_harvest_rate(design_with_interviews)
#> ℹ Filtering to complete trips for HPUE estimation
#>   (n=20, 50% of 40 interviews) [default]
#> Warning: Small sample size for harvest estimation.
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
#> Method: Ratio-of-Means HPUE
#> Variance: Taylor linearization
#> Confidence level: 95%
#> Unit: fish/party-hour
#> 
#> # A tibble: 1 × 5
#>   estimate     se ci_lower ci_upper     n
#>      <dbl>  <dbl>    <dbl>    <dbl> <int>
#> 1    0.767 0.0993    0.340     1.19    20

# Grouped by day_type
result_grouped <- estimate_harvest_rate(design_with_interviews, by = day_type)
#> ℹ Filtering to complete trips for HPUE estimation
#>   (n=20, 50% of 40 interviews) [default]
print(result_grouped)
#> 
#> ── Creel Survey Estimates ──────────────────────────────────────────────────────
#> Method: Ratio-of-Means HPUE
#> Variance: Taylor linearization
#> Confidence level: 95%
#> Grouped by: day_type
#> Unit: fish/party-hour
#> 
#> # A tibble: 2 × 6
#>   day_type estimate     se ci_lower ci_upper     n
#>   <chr>       <dbl>  <dbl>    <dbl>    <dbl> <int>
#> 1 weekday     0.852 0.397    -4.20      5.90    10
#> 2 weekend     0.737 0.0230    0.445     1.03    10

# Custom confidence level
result_90 <- estimate_harvest_rate(design_with_interviews, conf_level = 0.90)
#> ℹ Filtering to complete trips for HPUE estimation
#>   (n=20, 50% of 40 interviews) [default]

# Bootstrap variance estimation
result_boot <- estimate_harvest_rate(design_with_interviews, variance = "bootstrap")
#> ℹ Filtering to complete trips for HPUE estimation
#>   (n=20, 50% of 40 interviews) [default]

# Verbose dispatch message (shows which estimator was used for bus-route designs)
result_verbose <- estimate_harvest_rate(design_with_interviews, verbose = TRUE)
#> ℹ Filtering to complete trips for HPUE estimation
#>   (n=20, 50% of 40 interviews) [default]
```
