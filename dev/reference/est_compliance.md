# Estimate design-weighted size-limit compliance from a creel length distribution

`est_compliance()` estimates the proportion of fish meeting a minimum
size limit from a
[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
object. Fish in bins whose lower bound is at or above `min_length` are
classified as legal (conservative: bins straddling the limit are
classified as illegal).

## Usage

``` r
est_compliance(ld, min_length, conf_level = NULL)
```

## Arguments

- ld:

  A `creel_length_distribution` object from
  [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md).

- min_length:

  Positive numeric minimum legal length in the same units as the lengths
  used to build `ld`.

- conf_level:

  Numeric confidence level for confidence intervals. Defaults to the
  level stored in `ld` (usually `0.95`).

## Value

A `data.frame` with class `c("creel_compliance", "data.frame")` and
columns: grouping columns (if any), `min_length`, `n_legal_est`,
`n_total_est`, `compliance_prop`, `compliance_se`,
`compliance_ci_lower`, `compliance_ci_upper`. Rows where the total
estimated fish is zero or negative return `NA` for all numeric columns
with a warning.

## Details

A bin is legal when `bin_lower >= min_length`. The compliance proportion
and its variance use the ratio estimator: \$\$P = \frac{\sum_h I_h
\hat{N}\_h}{\hat{N}}\$\$ \$\$\widehat{\text{Var}}(P) =
\frac{1}{\hat{N}^2} w' \Sigma w, \quad w_h = I_h - P\$\$ where \\I_h =
\mathbf{1}(\text{bin\\lower}\_h \geq \text{min\\length})\\ and
\\\Sigma\\ is the bins' full covariance matrix, carried from the single
[`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) that
estimated them.

Earlier versions used \\\sum_h w_h^2 \widehat{\text{SE}}\_h^2\\ — the
same expression with every off-diagonal set to zero. The bins partition
the same fish and share each stratum's catch and effort, so they are
strongly dependent, and on the package's own example data that form
reported a standard error **32% below** an independently computed
[`survey::svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html)
reference. If \\\Sigma\\ is unavailable the independence form is used
and a warning says so.

Confidence interval bounds are clamped to \\\[0, 1\]\\.

Choose `bin_width` in
[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
smaller than the typical variation near the legal limit to minimise
classification error for bins that straddle the threshold.

## See also

Other "Estimation":
[`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md),
[`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md),
[`compare_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/compare_estimates.md),
[`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md),
[`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md),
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
data(example_lengths)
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
design <- add_lengths(design, example_lengths,
  length_uid = interview_id,
  interview_uid = interview_id,
  species = species,
  length = length,
  length_type = length_type,
  count = count,
  release_format = "binned"
)

ld <- est_length_distribution(design, by = species, bin_width = 25)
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
#> Warning: ! Length totals were scaled onto the season's estimated catch.
#> ℹ Measured fish (interview-weighted): 37; season catch: 1742.59 -- a factor of
#>   47.1.
#> ℹ estimate, se and the confidence bounds describe the season's catch, each
#>   stratum's measured composition scaled onto that stratum's catch (GH #696).
#> Warning: ! Length totals leave out 11% of the season catch: strata that caught it but
#>   measured none of it.
#> ✖ Left out: panfish: weekend (213).
#> ℹ estimate sums to the season catch of the strata with measured fish, and
#>   percent describes those strata only. Measure fish there, or group so those
#>   strata are estimated apart. See `?est_length_distribution`.
est_compliance(ld, min_length = 356)  # 14-inch limit in mm
#>   species min_length n_legal_est n_total_est compliance_prop compliance_se
#> 1    bass        356       0.000    466.7764               0             0
#> 2 panfish        356       0.000    115.8792               0             0
#> 3 walleye        356    1159.931   1159.9314               1             0
#>   compliance_ci_lower compliance_ci_upper
#> 1                   0                   0
#> 2                   0                   0
#> 3                   1                   1
```
