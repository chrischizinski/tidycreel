# Check whether interviews are self-weighting within each day

Compares, day by day, how many interviews were taken with how many
anglers were counted, and flags strata where a catch rate computed with
equal interview weights may be biased.

## Usage

``` r
check_interview_weighting(
  design,
  cv_threshold = 0.5,
  z_threshold = 2,
  warn = TRUE
)
```

## Arguments

- design:

  A
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  with counts attached by
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and interviews attached by
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md).

- cv_threshold:

  Coefficient of variation of the interview fraction across a stratum's
  days above which the fraction counts as uneven. Default `0.5`.

- z_threshold:

  How many standard errors the two rates must differ by before a stratum
  is flagged. Default `2`.

- warn:

  Logical. Warn when any stratum is flagged. Default `TRUE`.

## Value

A data frame with one row per stratum that has usable interviews:

- strata columns:

  The stratum.

- `n_days`:

  Days with both interviews and counts.

- `n_days_uncounted`:

  Days with interviews but no count, or a count of zero.

- `n_interviews`:

  Interviews on the compared days.

- `cv_fraction`:

  CV of the interview fraction across those days.

- `rate`, `rate_se`:

  The equal-weight catch rate and its SE.

- `rate_weighted`:

  The rate with second-stage weights.

- `difference_se`:

  SE of `rate - rate_weighted`.

- `relative_difference`:

  `(rate - rate_weighted) / rate_weighted`; `NA` when `rate_weighted` is
  zero.

- `flagged`:

  `TRUE` when both conditions above hold.

## Details

Within a stratum, every interview gets the same weight. The catch rate
is then a ratio of totals over the stratum only if the interviews are
self-weighting within the day: either every angler present is
interviewed, or the number of interviews on a day is proportional to the
number of anglers fishing it. Clerks often take a fixed number of
interviews a day instead, so a busy day counts for no more than a quiet
one. When the catch rate is also related to how busy the day is, the
equal-weight rate is biased (Lohr 2022, sec. 7.2.2): in a simulation
with ten interviews a day and lower rates on crowded days, by about 20
percent. Either condition alone gives about no bias.

For each stratum this function computes, over the days that have both
interviews and counts:

- the interview fraction \\f_d = m_d / M_d\\, interviews taken over the
  day's mean count, standing in for the anglers present;

- the equal-weight rate \\\hat{R} = \sum_d c_d / \sum_d e_d\\, the form
  the estimators use, with \\c_d\\ and \\e_d\\ the day's interviewed
  catch and effort, and its standard error with days as clusters;

- the two-stage rate \\\hat{R}\_w = \sum_d w_d c_d / \sum_d w_d e_d\\
  with \\w_d = M_d / m_d\\, the second-stage weight of Lohr (2022, secs.
  5.3 and 6.4) with the count standing in for the anglers present.

A stratum is flagged when the interview fraction is uneven
(`cv_fraction > cv_threshold`) and the two rates differ by more than
`z_threshold` standard errors of their difference. The two rates come
from the same days, so the difference's SE is taken from its per-day
linearisation with days as clusters, \\u_d = (c_d - \hat{R} e_d) / \sum
e - w_d (c_d - \hat{R}\_w e_d) / \sum w e\\, not from the SE of either
rate, which also carries the day-to-day variation they share. This is a
screen, not a test: the count is a proxy for the anglers present, and
the weights are treated as known. A flag says the equal-weight rate
depends on how interviews were spread over busy and quiet days; it does
not estimate the bias exactly.

In 200 simulated seasons of 15 days, with 10 to 150 anglers a day, the
screen flagged 86 percent of seasons with ten interviews a day and lower
rates on crowded days (a bias of about 20 percent), 7 percent of seasons
with ten interviews a day and the same rate every day, and none with
interviews proportional to the anglers present.

The rate checked is the complete-trip ratio of means: interviews are
complete trips when the design records trip status, with a catch and a
positive effort. A mean-of-ratios rate, the default for roving designs,
or one over all trips is a different estimator on a different sample,
and this check says nothing direct about it. Days with interviews but no
count, or a count of zero, give no weight and are counted in
`n_days_uncounted`.

## References

Lohr, S.L. 2022. Sampling: Design and Analysis, 3rd ed. CRC Press, Boca
Raton, FL.

## See also

[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
[`check_interview_coverage()`](https://chrischizinski.com/tidycreel/dev/reference/check_interview_coverage.md)

Other "Reporting & Diagnostics":
[`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md),
[`as_tibble.creel_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/as_tibble.creel_estimates.md),
[`check_completeness()`](https://chrischizinski.com/tidycreel/dev/reference/check_completeness.md),
[`check_interview_coverage()`](https://chrischizinski.com/tidycreel/dev/reference/check_interview_coverage.md),
[`compare_variance()`](https://chrischizinski.com/tidycreel/dev/reference/compare_variance.md),
[`flag_outliers()`](https://chrischizinski.com/tidycreel/dev/reference/flag_outliers.md),
[`season_summary()`](https://chrischizinski.com/tidycreel/dev/reference/season_summary.md),
[`standardize_species()`](https://chrischizinski.com/tidycreel/dev/reference/standardize_species.md),
[`summarize_boat_composition()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_boat_composition.md),
[`summarize_by_angler_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_angler_type.md),
[`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md),
[`summarize_by_day_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_day_type.md),
[`summarize_by_method()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_method.md),
[`summarize_by_species_sought()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_species_sought.md),
[`summarize_by_trip_length()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_trip_length.md),
[`summarize_by_zip()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_zip.md),
[`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md),
[`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md),
[`summarize_length_freq()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_length_freq.md),
[`summarize_refusals()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_refusals.md),
[`summarize_rws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_rws_rates.md),
[`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md),
[`summarize_trips()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_trips.md),
[`summary.creel_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/summary.creel_estimates.md),
[`tidy.creel_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/tidy.creel_estimates.md),
[`validate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/validate_creel_data.md),
[`validate_design()`](https://chrischizinski.com/tidycreel/dev/reference/validate_design.md),
[`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md),
[`validation_report()`](https://chrischizinski.com/tidycreel/dev/reference/validation_report.md),
[`write_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/write_estimates.md)

## Examples

``` r
design <- creel_design(example_calendar, date = date, strata = day_type)
design <- add_counts(design, example_counts)
design <- add_interviews(design, example_interviews,
  catch = catch_total, effort = hours_fished, trip_status = trip_status
)
#> Warning: ! No `n_anglers` provided — assuming 1 angler per interview.
#> ℹ Pass `n_anglers = <column>` to use actual party sizes for angler-hour
#>   normalization.
#> ℹ If the interviews really are one angler each, pass `n_anglers = 1` to state
#>   that and silence this warning.
#> ℹ Added 22 interviews: 17 complete (77%), 5 incomplete (23%)
check_interview_weighting(design)
#>   day_type n_days n_days_uncounted n_interviews cv_fraction     rate   rate_se
#> 1  weekend      4                0            7   0.3215023 2.368421 0.1173068
#> 2  weekday      9                0           10   0.5166721 2.226415 0.1960492
#>   rate_weighted difference_se relative_difference flagged
#> 1      2.288691    0.08760997          0.03483657   FALSE
#> 2      2.133367    0.09159149          0.04361568   FALSE
```
