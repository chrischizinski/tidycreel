# Estimate statistical power to detect a change in CPUE between seasons

Calculates the probability of detecting a fractional change in CPUE
given a target sample size per season, a historical CV, and a
significance level. Uses a two-sample normal approximation with equal
group sizes.

## Usage

``` r
creel_power(
  n,
  cv_historical,
  delta_pct,
  alpha = 0.05,
  alternative = c("two.sided", "one.sided"),
  deff = 1
)
```

## Arguments

- n:

  Integerish scalar (\>= 1). Number of interviews per season.

- cv_historical:

  Numeric scalar (\> 0). Per-interview coefficient of variation of CPUE
  from historical or pilot data: the spread of the ratio estimator's
  per-interview residual, \\\sqrt{CV\_{catch}^2 + CV\_{effort}^2 - 2
  \rho CV\_{catch} CV\_{effort}}\\ in
  [`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md)'s
  terms. Not the CV of individual catch/effort ratios, which differs
  when effort varies, and not the CV of a season's estimate, which
  already divides by the sample size.

- delta_pct:

  Numeric scalar (\> 0). Fractional change to detect, expressed as a
  proportion — e.g., 0.20 for a 20 percent change. Note: this is a
  fraction, not a percentage point.

- alpha:

  Numeric scalar in (0, 0.5\]. Type I error rate. Default is 0.05.

- alternative:

  Character. Either `"two.sided"` (default) or `"one.sided"`.

- deff:

  Numeric scalar (\> 0). Design effect of each season's catch rate, as
  in
  [`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md).
  Default 1, which is optimistic when rates vary between days;
  [`creel_deff_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_deff_cpue.md)
  measures it.

## Value

A numeric scalar in (0, 1): estimated statistical power.

## Details

Implements the two-sample normal approximation for power under equal
group sizes, parameterised in terms of the CV:

\$\$ncp = \|\delta\| \cdot \sqrt{n / (2 \cdot \textit{deff})} \\ / \\
CV\_{historical}\$\$

For `alternative = "two.sided"`: \$\$power = \Phi(ncp - z\_{\alpha/2}) +
\Phi(-ncp - z\_{\alpha/2})\$\$

For `alternative = "one.sided"`: \$\$power = \Phi(ncp - z\_{\alpha})\$\$

where `delta` is the fractional effect size (`delta_pct`), `n` is the
number of interviews per season, and `CV_historical` is the pilot CV of
CPUE.

A message is given when `delta_pct > 5` because values greater than 5
are almost certainly input in percentage-point form rather than
fractional form (e.g., 20 instead of 0.20).

## References

Cohen, J. 1988. Statistical Power Analysis for the Behavioral Sciences,
2nd ed. Lawrence Erlbaum Associates, Hillsdale, NJ.

## See also

Other "Planning & Sample Size":
[`audit_strata()`](https://chrischizinski.com/tidycreel/dev/reference/audit_strata.md),
[`compare_designs()`](https://chrischizinski.com/tidycreel/dev/reference/compare_designs.md),
[`creel_deff_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_deff_cpue.md),
[`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md),
[`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md),
[`creel_n_effort()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_effort.md),
[`cv_from_n()`](https://chrischizinski.com/tidycreel/dev/reference/cv_from_n.md),
[`optimal_n()`](https://chrischizinski.com/tidycreel/dev/reference/optimal_n.md),
[`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md),
[`reallocate_strata()`](https://chrischizinski.com/tidycreel/dev/reference/reallocate_strata.md),
[`simulate_strata_collapse()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_strata_collapse.md)

## Examples

``` r
# Two-sided power at n = 100, CV = 0.5, 20 percent change
creel_power(n = 100, cv_historical = 0.5, delta_pct = 0.20)
#> [1] 0.8074304

# One-sided test (higher power for same inputs)
creel_power(n = 100, cv_historical = 0.5, delta_pct = 0.20, alternative = "one.sided")
#> [1] 0.881709
```
