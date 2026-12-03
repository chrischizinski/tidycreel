# Plot a weighted length distribution with ggplot2

`autoplot.creel_length_distribution()` renders weighted length-frequency
estimates as a histogram-style bar chart. Ungrouped results are shown as
a single distribution; grouped results are faceted by the grouping
variables.

## Usage

``` r
# S3 method for class 'creel_length_distribution'
autoplot(object, title = NULL, theme = c("default", "creel"), ...)
```

## Arguments

- object:

  A `creel_length_distribution` object returned by
  [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md).

- title:

  Optional plot title. Defaults to a title derived from the estimated
  fish type (`catch`, `harvest`, or `release`).

- theme:

  Character string selecting the plot theme. Use `"default"` (default)
  for
  [`ggplot2::theme_bw()`](https://ggplot2.tidyverse.org/reference/ggtheme.html),
  or `"creel"` for
  [`theme_creel()`](https://chrischizinski.com/tidycreel/dev/reference/theme_creel.md)
  and package-standard colours. Neither inherits a theme set with
  [`ggplot2::theme_set()`](https://ggplot2.tidyverse.org/reference/get_theme.html);
  add your own with `+` if you need it.

- ...:

  Additional arguments (currently unused).

## Value

A `ggplot` object.

## See also

[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)

Other "Visualisation":
[`autoplot.creel_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/autoplot.creel_estimates.md),
[`autoplot.creel_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/autoplot.creel_schedule.md),
[`creel_palette()`](https://chrischizinski.com/tidycreel/dev/reference/creel_palette.md),
[`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md),
[`theme_creel()`](https://chrischizinski.com/tidycreel/dev/reference/theme_creel.md)

## Examples

``` r
data(example_calendar)
data(example_interviews)
data(example_catch)
data(example_lengths)

design <- creel_design(example_calendar, date = date, strata = day_type)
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
# Species catch is required to group by species: length totals are scaled
# onto the reported catch, and only this table records it per species.
design <- add_catch(design, example_catch,
  catch_uid = interview_id, interview_uid = interview_id,
  species = species, count = count, catch_type = catch_type
)
design <- add_lengths(design, example_lengths,
  length_uid = interview_id, interview_uid = interview_id,
  species = species, length = length, length_type = length_type,
  count = count, release_format = "binned"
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
ggplot2::autoplot(ld)

```
