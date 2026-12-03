# Estimate a weighted length distribution from creel interview data

`est_length_distribution()` estimates a pressure-weighted
length-frequency distribution from fish length data attached via
[`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md).
Unlike
[`summarize_length_freq()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_length_freq.md),
which reports raw sample frequencies, `est_length_distribution()`
aggregates interview-level bin counts through the internal interview
survey design so the result reflects the survey design rather than only
the observed sample.

The estimator returns one row per occupied length bin, with weighted
totals, standard errors, confidence intervals, and within-group
percentages.

Lengths are measured on a **subsample** of the catch, so each stratum's
measured composition is scaled onto that stratum's estimated season
catch, and the strata summed. The result describes the season's catch,
and needs counts attached with
[`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md).
See the section below; the call warns whenever it rescales, and aborts
when the design carries no total to scale to.

## Usage

``` r
est_length_distribution(
  design,
  type = "catch",
  by = NULL,
  bin_width = 1,
  length_col = NULL,
  variance = "taylor",
  conf_level = 0.95
)
```

## Arguments

- design:

  A `creel_design` object with interviews and lengths attached.

- type:

  Character string indicating which fish to include. One of `"catch"`
  (default), `"harvest"`, or `"release"`.

- by:

  Optional tidy selector evaluated against `design$lengths`. Common
  choices include `by = species`.

- bin_width:

  Positive numeric bin width in the same units as the attached length
  data. Default `1`.

- length_col:

  Optional character column name in `design$lengths` to use for the
  length values. Defaults to the column registered by
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md).

- variance:

  Character string specifying variance estimation method. One of
  `"taylor"` (default), `"bootstrap"`, or `"jackknife"`.

- conf_level:

  Numeric confidence level for confidence intervals. Default `0.95`.

## Value

A `data.frame` with class `c("creel_length_distribution", "data.frame")`
and columns: grouping columns (if any), `length_bin` (ordered factor),
`bin_lower`, `bin_upper`, `estimate`, `se`, `ci_lower`, `ci_upper`,
`percent`, `cumulative_percent`, and `n`.

`percent` and `cumulative_percent` are shares of the group's estimated
total, rounded to one decimal for display; `cumulative_percent`
accumulates the unrounded shares, so it reaches 100 rather than
drifting. The exception is a group whose estimated total is zero, where
there are no shares to take and both columns are `0` rather than
reaching 100.

`n` is the number of **interviews** contributing at least one measured
fish to the group. It is therefore constant across every bin of a group,
and is neither a per-bin sample size nor a count of fish.

## Scaling onto the season's catch

Lengths are a second-phase sample: interviews report how many fish were
caught, and some subset of those fish get measured. Expanding the
measured fish through the interview design alone estimates *the total
number of fish that happened to be measured*, which is not the catch –
on this package's example data it returned 14 against a reported harvest
of 77. Because
[`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
multiplies these counts by weight-at-length and calls the result total
biomass, the error propagated to a headline number (GH \#310).

Scaling the pooled interviews onto the interviewed catch fixed the level
but not the weighting: every interview counted alike, so a stratum
interviewed out of proportion to how much it was fished pulled the
distribution toward its own fish (GH \#696). The estimator therefore
works stratum by stratum. For stratum \\h\\ and bin \\j\\:
\$\$\hat{N}\_j = \sum_h \hat{T}\_h \\ \hat{p}\_{hj}, \qquad \hat{T}\_h =
\hat{E}\_h \\ \hat{Y}\_h / \hat{X}\_h, \qquad \hat{p}\_{hj} =
\hat{M}\_{hj} / \sum_k \hat{M}\_{hk}\$\$ where \\\hat{E}\_h\\ is the
stratum's estimated effort from
[`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
\\\hat{Y}\_h / \hat{X}\_h\\ its ratio-of-means rate of the group's catch
over complete trips, and \\\hat{M}\_{hj}\\ its measured fish in bin
\\j\\ (double sampling, Cochran 1977 sec. 12.9). The bins sum to
\\\sum_h \hat{T}\_h\\, the figure
[`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
(or harvest, or release) reports with `estimator = "ratio-of-means"` and
`use_trips = "complete"`.

The measured counts, catch and effort come from one
[`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) over
the interviews, so their covariance is estimated rather than assumed;
the effort comes from the counts, a separate sample, and adds its own
variance. The standard errors are the delta method over both.

A stratum that caught the group but measured none of it has no
composition to place its fish by. Its catch is left out, not borrowed
from other strata, and a warning names the strata and the share of the
season's catch left out; `attr(x, "unmeasured_total")` gives it per
group. The distribution then sums to the catch of the strata that
measured fish, and `percent` describes those strata only. A design
without counts, a stratum whose effort cannot be estimated, or a fished
stratum with no complete-trip interviews is refused: its catch is
unknown, not zero. Bus-route and ice designs are refused, since their
totals are Horvitz-Thompson sums with no stratum effort to scale by. On
a sectioned design each section's counts give its own effort, and the
cells are section by stratum.

The effort's variance uses the same `variance` method as the interviews.

Where the group's catch comes from depends on the grouping. A species
group can only be scaled by that species' own catch, which lives in the
table attached by
[`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md);
grouping by species without it is refused rather than scaled by the
all-species catch. Any other grouping uses the interview-level column
(`catch` or `harvest` from
[`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)),
with release implied as caught - harvested so that harvest and release
sum back to catch where every stratum measured both.

## See also

Other "Estimation":
[`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md),
[`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md),
[`compare_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/compare_estimates.md),
[`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md),
[`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md),
[`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md),
[`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md),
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

est_length_distribution(design, by = species, bin_width = 25)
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
#>    species length_bin bin_lower bin_upper  estimate       se   ci_lower
#> 1     bass  [225,250)       225       250  26.56579 19.97234 -12.579287
#> 2     bass  [250,275)       250       275  26.56579 35.22544 -42.474798
#> 3     bass  [275,300)       275       300 213.35967 57.68410 100.300909
#> 4     bass  [325,350)       325       350 200.28512 54.91442  92.654822
#> 5  panfish  [150,175)       150       175  21.06895 29.81753 -37.372335
#> 6  panfish  [175,200)       175       200  63.20686 45.95537 -26.864008
#> 7  panfish  [225,250)       225       250  31.60343 22.97768 -13.432004
#> 8  walleye  [375,400)       375       400 377.20180 54.07237 271.221903
#> 9  walleye  [400,425)       400       425 612.77341 98.22990 420.246335
#> 10 walleye  [425,450)       425       450  84.97811 45.05632  -3.330659
#> 11 walleye  [475,500)       475       500  28.32604 15.01877  -1.110220
#> 12 walleye  [500,525)       500       525  56.65208 30.03755  -2.220439
#>     ci_upper percent cumulative_percent n
#> 1   65.71087     5.7                5.7 3
#> 2   95.60638     5.7               11.4 3
#> 3  326.41843    45.7               57.1 3
#> 4  307.91541    42.9              100.0 3
#> 5   79.51024    18.2               18.2 2
#> 6  153.27773    54.5               72.7 2
#> 7   76.63886    27.3              100.0 2
#> 8  483.18169    32.5               32.5 3
#> 9  805.30048    52.8               85.3 3
#> 10 173.28689     7.3               92.7 3
#> 11  57.76230     2.4               95.1 3
#> 12 115.52459     4.9              100.0 3
```
