# Visualising Creel Survey Designs and Results

tidycreel’s ggplot2-based plotting functions cover the main inspection
points in a creel survey workflow:

| Function | When to use |
|----|----|
| [`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md) | Inspect stratum sample sizes and count distributions |
| `autoplot(schedule)` | Review the survey calendar tile-by-tile |
| `autoplot(estimates)` | Visualise effort or CPUE estimates with CIs |
| `autoplot(length_dist)` | Visualise weighted length-frequency distributions |
| [`theme_creel()`](https://chrischizinski.com/tidycreel/dev/reference/theme_creel.md) / [`creel_palette()`](https://chrischizinski.com/tidycreel/dev/reference/creel_palette.md) | Apply consistent package-wide styling |

``` r

library(tidycreel)
library(ggplot2)
```

------------------------------------------------------------------------

## 1 Inspect the design with `plot_design()`

### Before attaching counts

Once you have built a `creel_design` object from a calendar,
[`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md)
shows the number of calendar days in each stratum: the days its sampled
days will be expanded to.

``` r

# Build a design from the bundled example calendar (June 2024)
data("example_calendar")
data("example_counts")
design <- creel_design(example_calendar, date = date, strata = day_type)

plot_design(design, title = "Calendar days by stratum")
```

![](visualisation_files/figure-html/design-no-counts-1.png)

June has 20 weekdays and 10 weekend days. These are the population sizes
$`N_h`$; how many of them were sampled shows once the counts are
attached, below.

### After attaching counts

Once counts are attached,
[`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md)
switches to a jitter + crossbar display of the counts per stratum.
`example_counts` already holds angler-hours for each sampled day, so it
goes in through
[`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md)
and the plot shows daily effort.

``` r

design <- add_counts(design, prep_counts_daily_effort(example_counts,
  date = date, strata = day_type, daily_effort = effort_hours
))

plot_design(design, title = "Daily effort by stratum")
```

![](visualisation_files/figure-html/design-with-counts-1.png)

The crossbar shows the mean and a 95 % t interval for it across sampled
days. Large within-stratum spread (many jittered points far from the
crossbar) suggests high day-to-day variability and the need for more
sampling days.

------------------------------------------------------------------------

## 2 Review the survey calendar with `autoplot()`

[`autoplot.creel_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/autoplot.creel_schedule.md)
renders a monthly tile calendar from a `creel_schedule` object — the
same object produced by
[`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md).

``` r

# Generate a three-month schedule sampling 40 % of days
schedule <- generate_schedule(
  start_date    = "2024-06-01",
  end_date      = "2024-08-31",
  n_periods     = 2,
  sampling_rate = 0.4,
  seed          = 42
)

autoplot(schedule, title = "2024 Summer Creel Schedule")
```

![](visualisation_files/figure-html/schedule-plot-1.png)

Blue tiles are sampled **weekdays**; red tiles are sampled **weekends**;
grey tiles are unsampled days. Month panels stack vertically so the full
season is visible at a glance.

------------------------------------------------------------------------

## 3 Visualise estimates with `autoplot()`

[`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
draws point-and-errorbar plots from `creel_estimates` objects and
histogram-style bar charts from `creel_length_distribution` objects.

### Ungrouped effort estimate

``` r

data("example_interviews")

design <- add_interviews(
  design,
  example_interviews,
  catch       = catch_total,
  effort      = hours_fished,
  n_anglers   = n_anglers,
  trip_status = trip_status
)
#> ℹ Added 22 interviews: 17 complete (77%), 5 incomplete (23%)

effort <- estimate_effort(design)

autoplot(effort, title = "Total angler-effort estimate")
```

![](visualisation_files/figure-html/effort-ungrouped-1.png)

### Grouped effort estimate

Passing `by = day_type` estimates effort separately for each stratum.
The resulting plot maps the grouping variable to both the x-axis and
point colour.

``` r

effort_by_type <- estimate_effort(design, by = day_type)

autoplot(effort_by_type, title = "Angler-effort by day type")
```

![](visualisation_files/figure-html/effort-grouped-1.png)

Weekend effort is substantially higher than weekday effort — a typical
pattern in summer recreational fisheries.

### CPUE estimate

``` r

cpue <- estimate_catch_rate(design)
#> ℹ Using complete trips for CPUE estimation
#>   (n=17, 77.3% of 22 interviews) [default]
#> Warning: Small sample size for CPUE estimation.
#> ! Sample size is 17. Ratio estimates are more stable with n >= 30.
#> ℹ Variance estimates may be unstable with n < 30.
#> ℹ Repeats on this design are recorded, not printed: see `get_warnings()`.

autoplot(cpue, title = "CPUE, all species (fish per angler-hour)")
```

![](visualisation_files/figure-html/cpue-1.png)

The rate rests on 17 complete trips, and the call warns that this is a
small sample for a ratio estimator; the example dataset is small, and
the interval shows it.

### Weighted Length Distributions

[`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
produces weighted estimates of the population length frequency.
[`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
renders this as a histogram-style bar chart.

``` r

data("example_lengths")

data("example_catch")

# Species catch is required to group a distribution BY species: the totals are
# scaled onto each stratum's catch, and only this table records catch per species
# (the interview-level column is the all-species total).
design <- add_catch(
  design,
  example_catch,
  catch_uid     = interview_id,
  interview_uid = interview_id,
  species       = species,
  count         = count,
  catch_type    = catch_type
)

design <- add_lengths(
  design,
  example_lengths,
  length_uid    = interview_id,
  interview_uid = interview_id,
  species       = species,
  length        = length,
  length_type   = length_type,
  count         = count,
  release_format = "binned"
)

ld <- est_length_distribution(design, by = species, bin_width = 25)
#> Warning: ! Length totals were scaled onto the season's estimated catch.
#> ℹ Measured fish (interview-weighted): 37; season catch: 739.216 -- a factor of
#>   20.
#> ℹ estimate, se and the confidence bounds describe the season's catch, each
#>   stratum's measured composition scaled onto that stratum's catch (GH #696).
#> Warning: ! Length totals leave out 11% of the season catch: strata that caught it but
#>   measured none of it.
#> ✖ Left out: panfish: weekend (91).
#> ℹ estimate sums to the season catch of the strata with measured fish, and
#>   percent describes those strata only. Measure fish there, or group so those
#>   strata are estimated apart. See `?est_length_distribution`.

autoplot(ld, theme = "creel")
```

![](visualisation_files/figure-html/length-dist-1.png)

Lengths come from a subsample of the fish, so each stratum’s length
composition is scaled onto that stratum’s estimated season catch of the
species, and the strata summed. The call warns when it rescales and
names the factor, and warns when a stratum caught a species but measured
none of it, leaving that stratum’s fish out.

------------------------------------------------------------------------

## 4 Combining plots

All three functions return standard `ggplot` objects, so they compose
naturally with `+` (ggplot2 operators) or side-by-side using
[patchwork](https://patchwork.data-imaginist.com/) if that package is
installed.

``` r

# Requires patchwork
library(patchwork)
plot_design(design) + autoplot(effort)
```

------------------------------------------------------------------------

## 5 Customising Appearance with `theme_creel()`

`tidycreel` provides a built-in theme and color palette so your plots
match the package’s visual style. These are designed for clean,
publication-ready output.

### Using the `theme = "creel"` argument

The
[`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
methods for estimates and schedules include a `theme` argument. Setting
this to `"creel"` applies
[`theme_creel()`](https://chrischizinski.com/tidycreel/dev/reference/theme_creel.md)
and uses the package’s primary colors automatically.

``` r

autoplot(cpue, theme = "creel", title = "CPUE with theme = 'creel'")
```

![](visualisation_files/figure-html/theme-arg-1.png)

### Manual Customisation

You can also apply
[`theme_creel()`](https://chrischizinski.com/tidycreel/dev/reference/theme_creel.md)
manually to any ggplot object, including those returned by
[`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md).
The
[`creel_palette()`](https://chrischizinski.com/tidycreel/dev/reference/creel_palette.md)
function provides access to the individual hex codes.

``` r

# Access individual colors
pal <- creel_palette()
pal[["primary"]]
#> [1] "#0b3b5e"

# Apply theme and colors manually
ggplot(example_counts, aes(x = day_type, y = effort_hours)) +
  geom_boxplot(fill = pal[["light"]], color = pal[["primary"]]) +
  theme_creel() +
  labs(title = "Manual Plot with tidycreel Styles")
```

![](visualisation_files/figure-html/manual-theme-1.png)

------------------------------------------------------------------------

## Summary

| Function | Input class | Returns |
|----|----|----|
| `plot_design(design)` | `creel_design` | bar chart (no counts) or jitter+crossbar (counts) |
| `autoplot(schedule)` | `creel_schedule` | monthly tile calendar |
| `autoplot(estimates)` | `creel_estimates` | point-and-errorbar plot |
| `autoplot(length_dist)` | `creel_length_distribution` | histogram-style bar chart |
| [`theme_creel()`](https://chrischizinski.com/tidycreel/dev/reference/theme_creel.md) | N/A | ggplot2 theme object |
| [`creel_palette()`](https://chrischizinski.com/tidycreel/dev/reference/creel_palette.md) | N/A | named character vector of hex colors |

All plots accept a `title =` argument and return a `ggplot` object for
further customisation with standard ggplot2 `+` syntax.
