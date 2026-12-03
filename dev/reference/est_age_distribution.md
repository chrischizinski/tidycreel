# Estimate a weighted age distribution from creel interview data

`est_age_distribution()` estimates a pressure-weighted age-frequency
distribution from fish age data attached via
[`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md).
Age records are aggregated through the internal interview survey design
so the result reflects the survey design rather than only the observed
sample.

Ages are discrete integers; each unique observed age is its own class.
The estimator returns one row per occupied integer age, with weighted
totals, standard errors, confidence intervals, and within-group
percentages.

## Usage

``` r
est_age_distribution(
  design,
  by = NULL,
  type = "catch",
  variance = "taylor",
  conf_level = 0.95
)
```

## Arguments

- design:

  A `creel_design` object with interviews and ages attached.

- by:

  Optional tidy selector evaluated against `design$ages`. Common choices
  include `by = species`.

- type:

  Character string indicating which fish to include. One of `"catch"`
  (default; both harvest and release), `"harvest"`, or `"release"`.

- variance:

  Character string specifying variance estimation method. One of
  `"taylor"` (default), `"bootstrap"`, or `"jackknife"`.

- conf_level:

  Numeric confidence level for confidence intervals. Default `0.95`.

## Value

A `data.frame` with class `c("creel_age_distribution", "data.frame")`
and columns: grouping columns (if any), `age` (integer), `estimate`,
`se`, `ci_lower`, `ci_upper`, `percent`, `cumulative_percent`, and `n`.

`percent` and `cumulative_percent` are shares of the group's estimated
total, rounded to one decimal for display; `cumulative_percent`
accumulates the unrounded shares, so it reaches 100 rather than
drifting. The exception is a group whose estimated total is zero, where
there are no shares to take and both columns are `0` rather than
reaching 100.

`n` is the number of **interviews** contributing at least one aged fish
to the group. It is therefore constant across every age class of a
group, and is neither a per-class sample size nor a count of fish.

## Scaling onto the season's catch

Ages are read from a **subsample** of the catch, exactly as lengths are,
so each stratum's aged composition is scaled onto that stratum's
estimated season catch and the strata summed: \\\hat{N}\_a = \sum_h
\hat{T}\_h \hat{p}\_{ha}\\ (GH \#310, \#696). The design needs counts
attached with
[`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md).
A stratum that caught the group but aged none of it is left out with a
warning. See
[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
for the estimator, its variance, and where the catch comes from.

## See also

Other "Estimation":
[`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md),
[`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md),
[`compare_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/compare_estimates.md),
[`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md),
[`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md),
[`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md),
[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md),
[`est_mean_age()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_age.md),
[`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md),
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
[`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
[`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md),
[`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md),
[`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md),
[`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
[`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
[`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)

## Examples

``` r
data(example_calendar)
data(example_interviews)
data(example_ages)
data(example_catch)


design <- creel_design(example_calendar, date = date, strata = day_type)
# Counts give each stratum's effort, which scales its fish onto the season.
design <- add_counts(design, example_counts)
design <- add_interviews(design, example_interviews,
  catch = catch_total, effort = hours_fished, harvest = catch_kept,
  trip_status = trip_status
)
#> Warning: ! No `n_anglers` provided — assuming 1 angler per interview.
#> ℹ Pass `n_anglers = <column>` to use actual party sizes for angler-hour
#>   normalization.
#> ℹ If the interviews really are one angler each, pass `n_anglers = 1` to state
#>   that and silence this warning.
#> ℹ Added 22 interviews: 17 complete (77%), 5 incomplete (23%)
# Species catch is required to group by species: the totals are scaled onto
# the reported catch, and only this table records it per species.
design <- add_catch(design, example_catch,
  catch_uid = interview_id,
  interview_uid = interview_id,
  species = species,
  count = count,
  catch_type = catch_type
)
design <- add_ages(design, example_ages,
  age_uid = interview_id,
  interview_uid = interview_id,
  species = species,
  age = age,
  age_type = age_type
)

est_age_distribution(design, by = species)
#> Warning: Rate and effort may be in different units.
#> ✖ `n_anglers` was not supplied, so the rate is per party-hour while
#>   count-derived effort is per angler.
#> ℹ The product is correct only if every party is one angler. Pass
#>   `add_interviews(n_anglers = <col>)` to normalise.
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
#> Warning: ! Age totals were scaled onto the season's estimated catch.
#> ℹ Aged fish (interview-weighted): 18; season catch: 1742.59 -- a factor of
#>   96.8.
#> ℹ estimate, se and the confidence bounds describe the season's catch, each
#>   stratum's measured composition scaled onto that stratum's catch (GH #696).
#> Warning: ! Age totals leave out 11% of the season catch: strata that caught it but aged
#>   none of it.
#> ✖ Left out: panfish: weekend (213).
#> ℹ estimate sums to the season catch of the strata with measured fish, and
#>   percent describes those strata only. Age fish there, or group so those strata
#>   are estimated apart. See `?est_length_distribution`.
#>   species age  estimate       se   ci_lower  ci_upper percent
#> 1    bass   2 215.67766 54.18998 109.467242 321.88807    46.2
#> 2    bass   3 251.09871 79.35132  95.572987 406.62443    53.8
#> 3 panfish   0  28.96981 29.01660 -27.901678  85.84130    25.0
#> 4 panfish   1  57.93962 39.38016 -19.244066 135.12331    50.0
#> 5 panfish   2  28.96981 29.62417 -29.092498  87.03212    25.0
#> 6 walleye   3 339.43375 51.94119 237.630878 441.23662    29.3
#> 7 walleye   4 386.64381 65.60570 258.058995 515.22862    33.3
#> 8 walleye   5 339.43375 51.94119 237.630878 441.23662    29.3
#> 9 walleye   6  94.42013 46.36026   3.555692 185.28456     8.1
#>   cumulative_percent n
#> 1               46.2 3
#> 2              100.0 3
#> 3               25.0 2
#> 4               75.0 2
#> 5              100.0 2
#> 6               29.3 3
#> 7               62.6 3
#> 8               91.9 3
#> 9              100.0 3
```
