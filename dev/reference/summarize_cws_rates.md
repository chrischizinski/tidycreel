# Compute caught-while-sought (CWS) rates by group

Computes mean caught-while-sought rates (fish per angler-hour) for
anglers targeting each species. For each interview, the rate is:
`caught_count / angler_effort` where `caught_count` is the total number
of fish caught of the species the angler was seeking, and
`angler_effort` is angler-hours (effort x n_anglers, standardized at
design time by
[`add_interviews`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)).

## Usage

``` r
summarize_cws_rates(
  design,
  by = NULL,
  conf_level = 0.95,
  sought_species = NULL
)
```

## Arguments

- design:

  A `creel_design` object with interviews attached via
  [`add_interviews`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  (with `species_sought`) and species catch data attached via
  [`add_catch`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md).

- by:

  Optional tidy selector for grouping columns from `design$interviews`.
  Common choices: `by = species_sought` (CWS-03),
  `by = c(month, species_sought)` (CWS-02),
  `by = c(month, angler_type, species_sought)` (CWS-01). When `NULL`,
  returns a single overall rate across all interviews.

- conf_level:

  Numeric confidence level for the t-interval. Default 0.95.

- sought_species:

  Optional named list declaring `species_sought` values that match no
  species in the catch table. Each name is a sought value; each element
  is a character vector of the catch species it covers, e.g.
  `` list(`sunfish spp.` = c("bluegill", "pumpkinseed"), muskellunge = "muskellunge") ``.
  A name that no interview sought is refused. See the section on sought
  values that match no catch species.

## Value

A `data.frame` with class `c("creel_summary_cws_rates", "data.frame")`
and columns: grouping columns (if any), `N` (integer, interviews per
group that produced a rate), `n_unknown_target` (integer, interviews
excluded because their sought species was not recorded),
`n_unknown_effort` (integer, interviews excluded because their effort
was not recorded), `n_nonpositive_effort` (integer, interviews excluded
because their effort was zero or negative), `mean_rate` (numeric, mean
fish/angler-hour, `NA` when `N` is 0), `se` (numeric, standard error),
`ci_lower`, `ci_upper` (t-interval; `ci_lower` is clamped at 0 because a
rate cannot be negative).

## Details

**Interview-based summary, not pressure-weighted.** This function
computes a simple arithmetic mean over sampled interviews. It does NOT
apply survey weighting by sampling effort or effort stratum. For
pressure-weighted extrapolated estimates use
[`estimate_catch_rate`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).

Only the species the party was seeking is counted. Its catch follows the
model
[`add_catch`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
documents: the pair's `"caught"` row when it has one, and otherwise
`harvested + released`, because a `"caught"` row is optional. Data that
record only dispositions give the same rates as data that also record
the total.

## Unrecorded grouping values

An interview whose value for a `by` column was not recorded is reported
under `"Unknown"`, sorted last, rather than dropped. Dropping it removed
the interview from the result entirely, so the remaining groups lost
their own members and their rates were computed on the survivors – on
the shipped example data that moved one group's mean rate from 0.393 to
0.762 while the table still looked complete.

A group with no interview left to rate – which happens when every one of
its members had an unrecorded target, see below – reports `NA` for
`mean_rate`, `se` and the interval, and keeps its row rather than
disappearing.

## Interviews with an unrecorded sought species

These are **excluded** from the rate and counted in `n_unknown_target`.

The numerator counts fish of the species the party was targeting. With
no target recorded nothing in the catch table can match, so such an
interview falls through the join exactly as a party that caught none of
its target does, and it used to be scored the same way – as a zero. That
asserted these parties caught none of something nobody recorded, and it
dragged down every group they belonged to: on the shipped example data,
blanking the sought species on 7 of 22 interviews took the boat group's
mean rate from `0.393` to `0.254` with `N` unchanged at 9.

Excluding them makes the estimand **the rate among parties with a known
target**. That equals the rate among all parties only if the target went
unrecorded independently of what was caught, which is an assumption
about the data rather than about the code – so `n_unknown_target` is
reported beside every rate and a reader can judge it. A party that
genuinely caught none of a *recorded* target is a real zero and still
counts, per
[`add_catch`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md).

An interview whose **effort** was not recorded is treated the same way
and counted in `n_unknown_effort`. A rate needs an effort to divide by,
and one unrecorded effort used to turn the whole group's mean into `NA`
while `N` went on counting it. The two counts are mutually exclusive,
target first, so an interview missing both is counted once.

An effort that is not **positive** cannot produce a rate either, and
those interviews are counted in `n_nonpositive_effort`. A zero is a real
record – a party interviewed before it started fishing – and a negative
one is a data error that
[`add_interviews`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
already warns about; neither yields a rate. They used to be dropped with
no trace at all, so a table could report 20 of 22 interviews with
nothing in it to say the other two existed.

`N` therefore counts the interviews that produced a rate, and the
accounting closes:

    N + n_unknown_target + n_unknown_effort + n_nonpositive_effort
      == interviews in the group

The three exclusion counts are mutually exclusive, in that precedence,
so an interview missing more than one thing is counted once.

A column holding both unrecorded values and the literal value
`"Unknown"` warns: the two are pooled into one row and cannot be told
apart in the output.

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

[`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md),
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)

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
data(example_calendar)
data(example_interviews)
data(example_catch)
d <- creel_design(example_calendar, date = date, strata = day_type)
d <- add_interviews(d, example_interviews,
  catch = catch_total, effort = hours_fished, harvest = catch_kept,
  trip_status = trip_status, species_sought = species_sought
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
summarize_cws_rates(d, by = species_sought)
#>   species_sought  N n_unknown_target n_unknown_effort n_nonpositive_effort
#> 1           bass  6                0                0                    0
#> 2        panfish  5                0                0                    0
#> 3        walleye 11                0                0                    0
#>   mean_rate        se  ci_lower ci_upper
#> 1 0.5638889 0.2628341 0.0000000 1.239526
#> 2 0.8666667 0.4294700 0.0000000 2.059066
#> 3 1.3409091 0.2887210 0.6975987 1.984220
```
