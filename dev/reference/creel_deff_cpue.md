# Measure a catch rate's design effect and planning inputs from a design

Measures, from a pilot or earlier season's design, the inputs
[`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md),
[`cv_from_n()`](https://chrischizinski.com/tidycreel/dev/reference/cv_from_n.md)
and
[`creel_power()`](https://chrischizinski.com/tidycreel/dev/reference/creel_power.md)
plan with: `cv_catch`, `cv_effort` and `rho` from the interviews, and
`deff`, the design effect of the catch rate
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
reports.

## Usage

``` r
creel_deff_cpue(design, variance = "taylor")
```

## Arguments

- design:

  A
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  with interviews attached by
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md).

- variance:

  Variance method passed to
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).
  Default `"taylor"`.

## Value

A data frame with one row per stratum:

- strata columns:

  The stratum, when the design has strata.

- `estimate`, `se`:

  The catch rate and its standard error from
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).

- `n`:

  Interviews the rate used.

- `n_days`:

  Days those interviews came from.

- `interviews_per_day`:

  `n / n_days`.

- `cv_catch`, `cv_effort`, `rho`:

  Per-interview CVs of catch and effort, and their correlation, over the
  same interviews.

- `deff`:

  The design effect.

## Details

The planners treat interviews as independent draws, so a catch rate's
variance is \\R^2 (CV\_{catch}^2 + CV\_{effort}^2 - 2 \rho CV\_{catch}
CV\_{effort}) / n\\ (Cochran 1977, ch. 6).
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
instead clusters interviews on the sampled day (GH \#661). `deff` is the
ratio of the two variances, both computed on the same interviews:
\$\$\textit{deff} = \widehat{SE}(\hat{R})^2 \Big/ \frac{\hat{R}^2
(CV\_{catch}^2 + CV\_{effort}^2 - 2 \rho CV\_{catch}
CV\_{effort})}{n}\$\$ So
`creel_n_cpue(cv_catch, cv_effort, rho, cv_target, deff = deff)` asks
for the number of interviews at which the estimator's own CV reaches the
target, rather than the number at which independent interviews would.

The rate is the ratio of means over complete trips, the form the
planning formula describes:
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
is called with `estimator = "ratio-of-means"` and, when the design
records trip status, `use_trips = "complete"`.

Each stratum is measured on its own. A rate pooled across strata also
carries the variance of each stratum's effort (GH \#691), which comes
from the counts and does not shrink as interviews are added, so it is no
part of a per-interview design effect.

Bus-route and ice designs are refused: their rates weight each site
visit by its inclusion probability, which the planning formula does not
describe.

A design effect belongs to the number of interviews per day it was
measured at (`interviews_per_day`): in a cluster sample it grows with
the cluster size (Lohr 2022, sec. 5.4). Use it to plan a season that
takes about as many interviews per day over more or fewer days. Taking
more interviews on the same days buys less than the plan says.

## References

Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York.

Lohr, S.L. 2022. Sampling: Design and Analysis, 3rd ed. CRC Press, Boca
Raton, FL. Sections 5.4 and 7.4.

## See also

[`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md),
[`creel_power()`](https://chrischizinski.com/tidycreel/dev/reference/creel_power.md),
[`cv_from_n()`](https://chrischizinski.com/tidycreel/dev/reference/cv_from_n.md)

Other "Planning & Sample Size":
[`audit_strata()`](https://chrischizinski.com/tidycreel/dev/reference/audit_strata.md),
[`compare_designs()`](https://chrischizinski.com/tidycreel/dev/reference/compare_designs.md),
[`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md),
[`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md),
[`creel_n_effort()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_effort.md),
[`creel_power()`](https://chrischizinski.com/tidycreel/dev/reference/creel_power.md),
[`cv_from_n()`](https://chrischizinski.com/tidycreel/dev/reference/cv_from_n.md),
[`optimal_n()`](https://chrischizinski.com/tidycreel/dev/reference/optimal_n.md),
[`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md),
[`reallocate_strata()`](https://chrischizinski.com/tidycreel/dev/reference/reallocate_strata.md),
[`simulate_strata_collapse()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_strata_collapse.md)

## Examples

``` r
design <- creel_design(example_season_calendar, date = date, strata = day_type)
design <- add_interviews(design, example_season_interviews,
  catch = catch_total, effort = hours_fished, trip_status = trip_status
)
#> Warning: ! No `n_anglers` provided — assuming 1 angler per interview.
#> ℹ Pass `n_anglers = <column>` to use actual party sizes for angler-hour
#>   normalization.
#> ℹ If the interviews really are one angler each, pass `n_anglers = 1` to state
#>   that and silence this warning.
#> ℹ 238 interviews have zero catch.
#>   Zero catch is usual; check it is not missing data recorded as 0.
#> ℹ Added 298 interviews: 222 complete (74%), 76 incomplete (26%)
pilot <- creel_deff_cpue(design)
#> ℹ Using complete trips for CPUE estimation
#>   (n=222, 74.5% of 298 interviews)
pilot
#>   day_type  estimate         se   n n_days interviews_per_day cv_catch
#> 1  weekday 0.3445381 0.08668348 152     26           5.846154 3.055088
#> 2  weekend 0.2395026 0.05922621  70      7          10.000000 2.594827
#>   cv_effort       rho      deff
#> 1 0.6409390 0.2988129 1.1221513
#> 2 0.6542364 0.1919796 0.6576107
# Interviews needed for a weekday CV of 0.20.
creel_n_cpue(pilot$cv_catch[1], pilot$cv_effort[1], pilot$rho[1],
  cv_target = 0.20, deff = pilot$deff[1]
)
#> [1] 241
```
