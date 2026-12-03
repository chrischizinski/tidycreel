# Confidence interval conventions in tidycreel

Estimators in this package do not all build confidence intervals the
same way, because the quantities they estimate do not all live on the
same scale or carry the same information about their own uncertainty.
This topic states the two rules the package follows, so that a new
estimator does not have to pick by coin flip.

## Bounded quantities

Effort, catch, harvest, release, biomass, abundance and catch rates are
all bounded below by zero, and exploitation rate is bounded on both
sides. A symmetric Wald interval respects none of that: once the
coefficient of variation exceeds roughly 0.51, the lower bound of a 95%
interval falls below zero and the estimator reports a value outside the
parameter space.

The package handles this in one of two ways, in this order of
preference:

1.  **Transform**, where a principled transform for the quantity exists.
    [`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md)
    builds its interval on the logit scale;
    [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
    uses Sadinle's (2009) 0.5 transformed logit interval for Chapman and
    Petersen \\\hat{N}\\; the product-total paths accept
    `ci_type = "log"`. A transformed interval is right-skewed and cannot
    cross the boundary in the first place.

2.  **Clamp** at the feasible limit, where no transform is established
    for the estimator. This is `pmax(0, ...)` applied to the lower
    bound, used by the product totals under `ci_type = "symmetric"` and
    by every bus-route path.

Clamping is the weaker of the two and is deliberately not treated as
equivalent. It keeps the symmetric width that produced the excursion and
truncates the result at the boundary, so it stops the package reporting
an impossible number but does not repair the skew that made the bound
negative. A clamped lower bound of exactly zero should be read as a
signal that the interval is wide relative to the estimate, not as a
precise statement that the quantity could be zero.

Upper bounds are never clamped: none of these quantities has a finite
upper limit that the package knows.

Two quantities are bounded below by something other than zero and are
therefore left alone:
[`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md)
and
[`est_mean_age()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_age.md)
are bounded by the smallest occupied bin, so a clamp at zero would be
the wrong repair.

## Quantile choice

The rule (GH \#705): an interval is Student's t on the design degrees of
freedom of the data that drives its variance – sampled days, the primary
sampling units, minus strata, which is
[`survey::degf()`](https://rdrr.io/pkg/survey/man/svychisq.html) (Lumley
2010, sec. 5.2). A quantity built from independently estimated parts
takes Satterthwaite's effective df over them (Cochran 1977, eq. 5.16),
which lies between the smallest part's df and their sum. Pollock et al.
(1994, sec. 3.3) use the normal quantile as a large-sample
approximation; on the few dozen days a creel survey samples, Cochran
(1977, sec. 5.4) reads the multiplier from Student's t instead.

Following the rule now:

- effort – instantaneous, aerial, camera and bus-route – on the count
  design's df.

- catch, harvest and release rates (ratio-of-means, mean-of-ratios,
  regression, species, sections, bus-route) on the interview design's
  df, which is clustered on the survey day. A rate pooled across strata
  adds the variance of its effort weights, so it takes Satterthwaite's
  df over the interview and effort terms.

- bus-route catch, harvest and release totals, which are direct
  Horvitz-Thompson totals on the bus-route design.

- effort x rate catch, harvest and release totals. Per stratum, a total
  `sum_h E_h R_h` has a rate term `E_h^2 Var(R_h)` on the rate's df and
  an effort term `R_h^2 Var(E_h)` on the effort's df, and takes
  Satterthwaite's df over them. The rest of its variance – Goodman's
  cross-term, the party-size covariance across strata, an aerial
  visibility or angler-ratio calibration – is on the effort side and
  takes effort's df, as effort's own interval treats those terms: their
  own df is never recorded. A total with `rate_groups` makes rate groups
  that share interview days one rate term, on the df of their interviews
  pooled; with one group per stratum it gives the standard total's df. A
  sectioned lake row takes Satterthwaite's df over its sections, which
  is the same as over every section's terms.

A grouped row is a domain and counts only its own sampled days and
strata: a row for weekdays takes the weekdays' df, as
`survey::degf(subset(design, ...))` reports, not the whole design's. A
group seen on few days gets a wide multiplier, which is the point. This
holds for grouped effort, rates and bus-route rows, under Taylor,
bootstrap and jackknife alike: the df is the design's, whatever
estimates the variance. A rate pooled across strata sums one effort term
per stratum, so its Satterthwaite df runs over every stratum's term.

A group sampled on no more days than it has strata – one day in each of
two, say – has 0 df and no t distribution to read. Its estimate and SE
are reported, its bounds are `NA` and `x$ci_df` is `NA`, and a
`creel_warning_zero_df_interval` names it.

A product total whose variance is known to be 0 (no catch anywhere)
needs no small-sample correction: its `x$ci_df` is `Inf`, not `NA`.

- **Angler trips**
  ([`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)):
  trips are effort over mean trip length, two independent parts, so each
  row takes Satterthwaite's df over its effort term (effort's df) and
  its trip-length term (its complete trips' sampled days less strata).
  The `.overall` row runs over every row's terms; groups whose complete
  trips share a day form one trip-length term on their pooled days.

- **Mark-recapture harvest**
  ([`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)):
  the symmetric interval takes the df of the \\\hat{N}\\ it is built
  from: \\m - 1\\ for Petersen and Chapman, \\K - 1\\ occasions for
  Schnabel, and \\K - 2\\ for Schumacher (Seber 1982, eq. 4.17). A
  supplied `harvest_rate_se` has no df of its own and rides on
  \\\hat{N}\\'s.

- **Exploitation**
  ([`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md)):
  the recovery term is binomial on \\n - 1\\ df. A `C` given as a
  `creel_estimates` brings its own `ci_df`, and the two combine by
  Satterthwaite; a bare `se_C` has no df and rides on \\n - 1\\. A
  stratum row takes \\n_h - 1\\; the `.overall` row takes
  Satterthwaite's df over the strata, not \\\sum n_h - H\\. The
  reporting-rate term rides on the others in proportion, which leaves
  the df unchanged.

Six estimators use
[`stats::qnorm()`](https://rdrr.io/r/stats/Normal.html) instead —
[`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md),
[`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md),
[`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md),
[`est_mean_age()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_age.md),
and since \#310
[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
and
[`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
themselves. This is deliberate, not an oversight.

The first four form a linear combination of the rows of a length or age
distribution, and their standard error is propagated from the per-bin
standard errors those rows already carry. The two distributions joined
them when their totals became two-phase: a bin total is no longer a
quantity
[`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html)
returns directly but a delta-method function of the measured bins, each
stratum's catch and its effort (#696), so its standard error is likewise
propagated rather than design-based. (The interval width is unchanged by
that switch — `survey`'s
[`confint()`](https://rdrr.io/r/stats/confint.html) method for a
`svystat` defaults to `df = Inf`, which is the normal quantile.)

In every case there is no local sample size to key a t-quantile to:

- The number of rows is the number of **bins**, which is a binning
  choice made by the caller. Keying degrees of freedom to it would make
  the interval narrow as the bins got finer, with no additional fish
  measured.

- The row totals are **expanded estimates**, not counts of measured
  fish, so their sum is an estimated abundance rather than a sample
  size.

The honest degrees of freedom belong to the design that produced the
upstream standard errors, and the large-sample argument is made there.
These four estimators inherit that uncertainty rather than sampling
afresh, so the normal quantile is the consistent choice at this level.

[`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
is asymptotic by construction and has no finite df to appeal to. The
normal quantile inside Sadinle's logit interval is part of the method,
not a quantile choice.

## Recorded degrees of freedom

Every estimate records the degrees of freedom its rows' intervals used
in `x$ci_df`, one value per row of `x$estimates`: a finite value for a t
interval, `Inf` for a normal one, and `NA` where the interval is not
built from the standard error at all (Schnabel's Poisson bounds for
small recapture totals) or the row has no interval. The aerial GLMM's
bootstrap path records `Inf`: its percentile interval has no df, but its
standard error is asymptotic. It is what a sum or difference of
independent estimates needs for its own degrees of freedom.

## References

Cochran, W. G. (1977). *Sampling Techniques* (3rd ed.). Wiley.

Lumley, T. (2010). *Complex Surveys: A Guide to Analysis Using R*.
Wiley.

Pollock, K. H., Jones, C. M., & Brown, T. L. (1994). *Angler Survey
Methods and Their Applications in Fisheries Management*. American
Fisheries Society Special Publication 25.

Sadinle, M. (2009). Transformed logit confidence intervals for small
populations in single capture-recapture estimation. *Communications in
Statistics - Simulation and Computation*, 38(9), 1909-1924.

## See also

[`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
[`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
[`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md),
[`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md),
[`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md),
[`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md),
[`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md)
