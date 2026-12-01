# Tabulate successful parties by angler type and species sought

A party is "successful" when its total catch of the species it was
seeking (`species_sought`) is greater than zero. That total follows the
model
[`add_catch`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
documents: the pair's `"caught"` row when it has one, and otherwise
`harvested + released`, because a `"caught"` row is optional. Returns
counts of successful and total parties for each angler type x species
sought combination.

## Usage

``` r
summarize_successful_parties(design, sought_species = NULL)
```

## Arguments

- design:

  A `creel_design` object with interviews attached (including
  `angler_type` and `species_sought` columns) and catch data attached
  via
  [`add_catch`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md).

- sought_species:

  Optional named list declaring `species_sought` values that match no
  species in the catch table. Each name is a sought value; each element
  is a character vector of the catch species it covers, e.g.
  `` list(`sunfish spp.` = c("bluegill", "pumpkinseed"), muskellunge = "muskellunge") ``.
  A name that no interview sought is refused. See the section on sought
  values that match no catch species.

## Value

A `data.frame` with class
`c("creel_summary_successful_parties", "data.frame")` and columns:
`angler_type`, `species_sought`, `N_successful` (integer, `NA` where
success is not determinable), `N_total` (integer), `percent` (numeric, 1
decimal, `NA` likewise).

## Details

A pair that records its own `"caught"` row keeps it even when that row
is zero — a recorded catch of none is data, not an absence, and does not
fall back to the dispositions.

**Interview-based summary, not pressure-weighted.** This function
tabulates raw interview records without applying survey weighting by
sampling effort or effort stratum. For pressure-weighted extrapolated
estimates, use
[`estimate_catch_rate`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
or
[`estimate_harvest_rate`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md).

## Unrecorded grouping values

An interview whose `angler_type` or `species_sought` was not recorded is
reported under `"Unknown"`, sorted last, rather than dropped, so
`sum(N_total)` always equals the number of interviews attached to the
design.

The two are not equivalent. A party is successful when it caught some of
the species it *sought*, so where the sought species is unrecorded there
is nothing to compare the catch against and success is **not
determinable**: those rows report `NA` for `N_successful` and `percent`,
never `0`, which would assert that the parties failed. An unrecorded
*angler type* leaves success perfectly determinable – only the reporting
group is unknown – so those rows carry real counts. So does a sought
species genuinely *recorded* as `"Unknown"`: that is a real answer, not
a missing one, and it keeps its own counts – provided it matches a catch
species or is declared in `sought_species` (see below).

## Sought values that match no catch species

A recorded `species_sought` value that no row of the catch table
carries, of any fate, is **refused** (`creel_error_sought_unmatched`),
naming the values. Such a value is one of two things the catch table
cannot tell apart: a label that can never match (`"sunfish spp."`,
`"anything"`, a `"Walleye"` / `"walleye"` spelling split), whose
while-sought quantity is undefined, or a real species that no party
caught, a true zero. Both used to be filled with zero, so a group
target's parties read as catching none of it (a while-sought rate of
exactly `0` with SE `0`, and no successful party); reporting `NA`
instead would erase the true zeros.

Declare each value in `sought_species`: map a group to the species it
covers (each named once), whose counts are then summed per interview, or
map a species to itself to confirm that nobody caught it. A target that
is genuinely unknown belongs as `NA` in the interview data, where it is
excluded and counted. The check uses every catch fate, so a party that
caught its target but harvested none still has a real harvest rate of
zero.

## See also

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
data(example_calendar)
data(example_interviews)
data(example_catch)
d <- creel_design(example_calendar, date = date, strata = day_type)
d <- add_interviews(d, example_interviews,
  catch = catch_total, effort = hours_fished, harvest = catch_kept,
  trip_status = trip_status, angler_type = angler_type,
  species_sought = species_sought
)
#> Warning: ! No `n_anglers` provided — assuming 1 angler per interview.
#> ℹ Pass `n_anglers = <column>` to use actual party sizes for angler-hour
#>   normalization.
#> ℹ If the interviews really are one angler each, pass `n_anglers = 1` to state
#>   that and silence this warning.
#> ℹ Added 22 interviews: 17 complete (77%), 5 incomplete (23%)
d <- add_catch(d, example_catch,
  catch_uid = interview_id, interview_uid = interview_id,
  species = species, count = count, catch_type = catch_type
)
summarize_successful_parties(d)
#>   angler_type species_sought N_total N_successful percent
#> 1        bank           bass       5            2    40.0
#> 2        bank        panfish       3            2    66.7
#> 3        bank        walleye       5            4    80.0
#> 4        boat           bass       1            1   100.0
#> 5        boat        panfish       2            1    50.0
#> 6        boat        walleye       6            4    66.7
```
