# Survey Design Toolbox: Planning, Comparing, and Combining Designs

This vignette collects three tools into one workflow:

1.  [`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md)
    for pre-season sample-size and power planning
2.  [`compare_designs()`](https://chrischizinski.com/tidycreel/dev/reference/compare_designs.md)
    for side-by-side comparison of completed survey estimates
3.  [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
    for combining disjoint count frames in a single survey design

``` r

library(tidycreel)
```

## 1 Pre-season sample-size planning with `power_creel()`

Pre-season planning usually starts with pilot information: expected
effort by stratum, variability in daily counts, and rough
interview-level CV values for catch and effort.
[`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md)
provides one interface for three planning questions.

### Required sampling days for total effort precision

This first example estimates how many sampling days are needed in
weekday and weekend strata to target a 20% RSE on the seasonal effort
estimate.

``` r

effort_plan <- power_creel(
  mode = "effort_n",
  target_rse = 0.20,
  strata = c("weekday", "weekend"),
  N_h = c(90, 30),
  ybar_h = c(42, 68),
  s2_h = c(196, 441)
)

effort_plan
#>     stratum n_required target_rse
#> 1   weekday          3        0.2
#> 2   weekend          1        0.2
#> 3     total          3        0.2
#> 4 allocated          4        0.2
```

The result returns one row per stratum plus a `total` row, making it
easy to translate a seasonal precision target into a day-allocation
plan.

### Required interviews for CPUE precision

If the planning question is interview effort rather than count days,
`mode = "cpue_n"` solves for the number of interviews needed to estimate
CPUE with a target RSE.

``` r

cpue_plan <- power_creel(
  mode = "cpue_n",
  target_rse = 0.15,
  cv_catch = 0.85,
  cv_effort = 0.55,
  rho = 0.35
)

cpue_plan
#>   n_required target_rse cv_catch cv_effort  rho deff
#> 1         32       0.15     0.85      0.55 0.35    1
```

This is useful when interview staffing is the main operational
bottleneck and pilot data already suggest the variability of catch and
angler effort.

### Power to detect a management-relevant CPUE change

The third mode asks a different question: if we can complete a fixed
number of interviews, how much power do we have to detect a change in
CPUE from one season to the next?

``` r

power_plan <- power_creel(
  mode = "power",
  n = 120L,
  cv_historical = 0.42,
  delta_pct = 0.20
)

power_plan
#>       power   n delta_pct cv_historical alpha alternative deff
#> 1 0.9580589 120       0.2          0.42  0.05   two.sided    1
```

Here `delta_pct = 0.20` means a 20% change in CPUE. Together, the three
modes cover the most common pre-season planning decisions: how many days
to sample, how many interviews to complete, and what power that design
can deliver.

## 2 Comparing finished designs with `compare_designs()`

Once a survey has been completed,
[`compare_designs()`](https://chrischizinski.com/tidycreel/dev/reference/compare_designs.md)
helps compare multiple `creel_estimates` objects on a common scale. In
this example we estimate total effort twice from the same dataset,
changing only the variance method.

``` r

data("example_calendar")
data("example_counts")
data("example_interviews")

# The calendar is the season, June 2024; the counts cover 14 of its 30 days.
# A calendar built from the counted dates would make the design a census of
# those days (#584).
calendar <- example_calendar

# example_counts holds angler-hours for each sampled day, so it goes in through
# prep_counts_daily_effort() rather than as instantaneous counts
design <- creel_design(calendar, date = date, strata = day_type)
design <- add_counts(design, prep_counts_daily_effort(example_counts,
  date = date, strata = day_type, daily_effort = effort_hours
))
design <- add_interviews(
  design,
  example_interviews,
  catch = catch_total,
  effort = hours_fished,
  trip_status = trip_status,
  n_anglers = n_anglers
)
```

``` r

set.seed(123)

effort_taylor <- estimate_effort(design, variance = "taylor")
effort_bootstrap <- estimate_effort(design, variance = "bootstrap")

design_comparison <- compare_designs(
  list(
    Taylor = effort_taylor,
    Bootstrap = effort_bootstrap
  )
)

design_comparison
#> 
#> ── Survey Design Comparison ────────────────────────────────────────────────────
#> 2 row(s), 2 design(s)
#> 
#>      design estimate   se    rse ci_lower ci_upper ci_width  n
#> 1    Taylor      846 29.6 0.0350      782      910      129 14
#> 2 Bootstrap      846 30.1 0.0355      780      911      131 14
#>                  se_basis
#> 1 between_day_upper_bound
#> 2 between_day_upper_bound
```

Because both estimates come from the same counts and interviews, the
point estimate is identical while the uncertainty metrics reflect the
different variance estimators.

``` r

ggplot2::autoplot(design_comparison)
#> `height` was translated to `width`.
```

![Design comparison across two effort
estimators.](survey-design-toolbox_files/figure-html/compare-plot-1.png)

Design comparison across two effort estimators.

This pattern is helpful after a season when you want to compare
alternative estimation choices without rebuilding custom summary tables
by hand.

## 3 Combining disjoint count frames with `as_hybrid_svydesign()`

Some programs count disjoint parts of a fishery separately — most often
boat anglers and bank anglers, which are reached by different field
methods and enumerated at different rates.
[`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
combines those count series into a single `survey` design object,
treating each as its own stratum with its own within-day sampling
fraction, and clustering observations on the date so the date is the
primary sampling unit.

A note on the vocabulary. In the creel literature *access* and *roving*
describe how anglers are **interviewed** — access interviews intercept
completed trips as anglers leave, roving interviews intercept incomplete
trips while they fish — and a survey mixing the two is a *hybrid
interview* design. Counts are not described that way; they are
instantaneous, progressive, bus-route, camera or aerial. tidycreel
carries the interview axis on
[`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)’s
`interview_type` argument. What this function takes is a **count
frame**: a disjoint part of the fishery with its own count, typically an
angler-type domain such as boat or bank anglers. You name the column
holding that partition with `frame_col`, and its values become the frame
labels — so the design speaks your vocabulary rather than borrowing the
interview one.

The design estimates a **period total** — the total over every day in
the season, not over the days that happened to be sampled. Two
expansions get it there, and both live in the row weight. The within-day
fraction expands the part of a frame that the count enumerated to the
whole of it. `N_h / n_h` expands the sampled days to the days the
stratum holds, which is why a `calendar` is required: the sampled dates
alone cannot say how long a stratum is. Only the second of the two is a
sampling fraction over the date PSUs, so only the second drives the
finite-population correction.

Every frame shares the calendar. One stratum is one span of the season,
whichever frame observed it.

Adding the frame totals is valid only when the frames sample **disjoint
sets of angler trips** — no angler trip may be observed by more than
one. That is a property of the field protocol, not of the data, so
tidycreel cannot check it and asks you to affirm it with
`trips_disjoint = TRUE`.

Each frame may contribute at most one count row per date. Two counts on
a date are two looks at that date, not two sampled days, and a per-day
expansion is undefined for them; average them to one row per date first.

``` r

calendar <- data.frame(
  date = seq(as.Date("2024-06-01"), as.Date("2024-06-30"), by = "day")
)
calendar$day_type <- ifelse(
  format(calendar$date, "%u") %in% c("6", "7"), "weekend", "weekday"
)

counts <- data.frame(
  date = rep(
    as.Date(c("2024-06-03", "2024-06-08", "2024-06-10", "2024-06-15")),
    times = 2
  ),
  day_type = rep(c("weekday", "weekend", "weekday", "weekend"), times = 2),
  angler_type = rep(c("boat", "bank"), each = 4),
  count = c(12L, 18L, 9L, 21L, 10L, 16L, 8L, 19L)
)

hybrid_design <- as_hybrid_svydesign(
  counts,
  frame_col = "angler_type",
  calendar = calendar,
  fraction = list(
    boat = c(weekday = 0.5, weekend = 0.5),
    bank = c(weekday = 0.5, weekend = 0.5)
  ),
  trips_disjoint = TRUE
)

hybrid_design
#> 
#> ── Hybrid Creel Survey Design ──────────────────────────────────────────────────
#> Frames: bank (4 obs) and boat (4 obs)
#> 
#> Stratified Independent Sampling design (with replacement)
#> survey::svydesign(ids = ids_formula, strata = strata_formula, 
#>     weights = weights_formula, data = combined, nest = TRUE)
```

The returned object is a `survey` design rather than a `creel_design`,
so
[`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
does not accept it; estimate from it with `survey` directly.

``` r

survey::svytotal(~count, hybrid_design)
#>       total     SE
#> count  1520 83.666
```

That total is a season total: 20 weekday days and 10 weekend days in the
June calendar, expanded from the two of each that were sampled. It is in
the units of `count`, a sum of angler counts over days, not
angler-hours: to get angler-hours, multiply each count by the length of
the period it was made in before building the design.

This small example is intentionally self-contained, but the same pattern
scales to real field programs where the count frames cover
complementary, non-overlapping parts of the fishery, and to more than
two of them. Every frame should sample the same days — the function
warns when their date-stratum coverage is asymmetric — while covering
different anglers or different water is exactly what makes their totals
addable.

## Summary

The survey-design toolbox supports the full planning-to-reporting arc:

- [`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md)
  helps set realistic pre-season sample sizes and power targets
- [`compare_designs()`](https://chrischizinski.com/tidycreel/dev/reference/compare_designs.md)
  turns alternative estimator outputs into a tidy, directly comparable
  object with a plotting method
- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  bridges programs that count two disjoint parts of a fishery separately
  into one survey design for downstream analysis

Used together, these tools make it easier to justify sampling effort
before the season, evaluate estimator trade-offs afterward, and support
hybrid monitoring programs with standard survey workflows.
