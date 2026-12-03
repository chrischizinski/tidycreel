# Calculate interviews required to achieve a target CV on CPUE

Determines the number of interviews needed to achieve a target
coefficient of variation on a CPUE (catch-per-unit-effort) ratio
estimate, using the ratio-estimator variance approximation from Cochran
(1977).

## Usage

``` r
creel_n_cpue(cv_catch, cv_effort, rho = 0, cv_target, deff = 1)
```

## Arguments

- cv_catch:

  Numeric scalar. Pilot coefficient of variation of catch per interview
  (the numerator of the CPUE ratio). Must be \> 0.

- cv_effort:

  Numeric scalar. Pilot coefficient of variation of effort per interview
  (the denominator of the CPUE ratio). Must be \> 0.

- rho:

  Numeric scalar. Pilot correlation between catch and effort per
  interview. Must be in \[-1, 1\]. Default is 0 (conservative;
  over-estimates required n when catch and effort are positively
  correlated).

- cv_target:

  Numeric scalar. Target coefficient of variation for the CPUE estimate.
  Must be in (0, 1\].

- deff:

  Numeric scalar (\> 0). Design effect of the catch rate: the factor by
  which its variance exceeds that of a simple random sample of the same
  number of interviews. Default 1, which is optimistic; see Details.

## Value

An integer scalar (\>= 1): number of interviews required.

## Details

Implements the ratio-estimator variance approximation from Cochran
(1977, Chapter 6) parameterised in terms of coefficients of variation
rather than raw variances, which is more natural for pre-season
planning:

\$\$n = \left\lceil \frac{CV\_{catch}^2 + CV\_{effort}^2 - 2 \rho \cdot
CV\_{catch} \cdot CV\_{effort}}{CV\_{target}^2} \right\rceil\$\$

Setting `rho = 0` (the default) is conservative: it over-estimates the
required sample size when catch and effort are positively correlated.
Users with pilot data should supply the observed correlation to obtain a
less conservative estimate.

The result is floored at 1L to ensure at least one interview is
recommended.

**Interviews are clustered on days**

The formula treats every interview as an independent draw. The catch
rate
[`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
reports is not one: its variance is computed with the sampled day as the
cluster, so interviews on one day count for less when catch rates vary
from day to day. `deff` multiplies the required number of interviews by
the design effect (Lohr 2022, sec. 7.4; Lumley 2010, sec. 1.1.4): \$\$n
= \left\lceil \textit{deff} \cdot \frac{CV\_{catch}^2 + CV\_{effort}^2 -
2 \rho \cdot CV\_{catch} \cdot CV\_{effort}}{CV\_{target}^2}
\right\rceil\$\$ With `deff = 1` the plan promises more precision than
the estimate will report whenever rates vary between days.
[`creel_deff_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_deff_cpue.md)
measures `deff`, together with `cv_catch`, `cv_effort` and `rho`, from a
pilot or earlier season's design. A design effect holds for the number
of interviews per day it was measured at: taking more interviews on the
same days raises it.

## References

Cochran, W.G. 1977. Sampling Techniques, 3rd ed. Wiley, New York.
Chapter 6 (ratio estimator variance approximation).

Lohr, S.L. 2022. Sampling: Design and Analysis, 3rd ed. CRC Press, Boca
Raton, FL. Section 7.4 (design effects).

Lumley, T. 2010. Complex Surveys: A Guide to Analysis Using R. Wiley,
Hoboken, NJ. Section 1.1.4.

## See also

Other "Planning & Sample Size":
[`audit_strata()`](https://chrischizinski.com/tidycreel/dev/reference/audit_strata.md),
[`compare_designs()`](https://chrischizinski.com/tidycreel/dev/reference/compare_designs.md),
[`creel_deff_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_deff_cpue.md),
[`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md),
[`creel_n_effort()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_effort.md),
[`creel_power()`](https://chrischizinski.com/tidycreel/dev/reference/creel_power.md),
[`cv_from_n()`](https://chrischizinski.com/tidycreel/dev/reference/cv_from_n.md),
[`optimal_n()`](https://chrischizinski.com/tidycreel/dev/reference/optimal_n.md),
[`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md),
[`reallocate_strata()`](https://chrischizinski.com/tidycreel/dev/reference/reallocate_strata.md),
[`simulate_strata_collapse()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_strata_collapse.md)

## Examples

``` r
# rho = 0 (conservative, no pilot correlation data)
creel_n_cpue(cv_catch = 0.8, cv_effort = 0.5, rho = 0, cv_target = 0.20)
#> [1] 23

# With known positive correlation (smaller n)
creel_n_cpue(cv_catch = 0.8, cv_effort = 0.5, rho = 0.5, cv_target = 0.20)
#> [1] 13

# Interviews clustered on days, with a design effect of 2 (GH #699)
creel_n_cpue(cv_catch = 0.8, cv_effort = 0.5, rho = 0.5, cv_target = 0.20, deff = 2)
#> [1] 25
```
