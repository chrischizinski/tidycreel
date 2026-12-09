# Changelog

## tidycreel (development version)

## tidycreel 9.0.0 “Longnose Gar”

### Repository

- tidycreel.connect has moved out of this repository into its own,
  <https://github.com/chrischizinski/tidycreel.connect>, with its
  history and open issues. Install it with
  `pak::pak("chrischizinski/tidycreel.connect")`; the old
  `subdir = "tidycreel.connect"` install no longer works.

### Breaking changes

- [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
  and
  [`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
  describe the season’s catch, stratum by stratum
  ([\#696](https://github.com/chrischizinski/tidycreel/issues/696)).
  Each stratum’s measured composition is scaled onto that stratum’s
  season catch (its effort times its complete-trip ratio-of-means rate),
  and the strata are summed. They scaled the pooled interviews onto the
  interviewed catch, which weighted each stratum by how heavily it was
  interviewed rather than by how much it was fished: on a simulated
  season with weekdays interviewed four times as heavily as they were
  fished, the mean length was 325 mm against a true 400 mm, and 399.9 mm
  now. What changes:

  - `estimate`, `se` and the intervals are season totals. They sum to
    `estimate_total_*()` with `estimator = "ratio-of-means"` and
    `use_trips = "complete"`, and the SEs carry each stratum’s effort
    variance.
    [`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md),
    [`est_mean_age()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_age.md),
    [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md)
    and
    [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
    follow: their means, proportions and biomass are now weighted by
    each stratum’s catch.
  - The design needs counts
    ([`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)).
    Without them, or when a stratum’s effort or rate cannot be
    estimated, the call is refused with
    `creel_error_composition_needs_total`.
  - A stratum that caught the group but measured (or aged) none of it is
    left out, with a warning
    (`creel_warning_composition_unmeasured_strata`) naming the strata
    and the share of the catch left out; `attr(x, "unmeasured_total")`
    gives it per group. The distribution then sums to less than the
    season catch, and harvest plus release sums to catch only once the
    left-out catch is added back.

- [`standardize_species()`](https://chrischizinski.com/tidycreel/dev/reference/standardize_species.md)
  no longer files one taxon’s catch under another
  ([\#726](https://github.com/chrischizinski/tidycreel/issues/726)).
  Saugeye and tiger muskellunge were aliases of walleye and muskellunge,
  which inflated the parent species’ totals and left the hybrids, which
  agencies stock and report separately, with none. They now have their
  own codes, `SGE` and `TIM`.

  - A bare `"hybrid"` no longer means hybrid striped bass (`HYB`), and
    `"specks"`, `"speckled trout"` and `"pike-perch"` are no longer
    matched, since each also names a species outside the table. These
    return `NA` and warn.
  - The duplicate chinook code `CHN` is removed (`CHS` remains, as
    before for every name match).
  - The `CAS` row, caspian tern, is removed: it is a bird.
  - Data carrying `CHN` or `CAS` as codes can keep them through
    `custom_codes`.
  - Aliases that also name another species are removed
    ([\#736](https://github.com/chrischizinski/tidycreel/issues/736)):
    `"rockfish"` (striped bass; also the Pacific rockfishes),
    `"sheepshead"` (freshwater drum; also the marine sheepshead),
    `"tullibee"` (cisco, not lake whitefish), `"silver perch"` (not
    white perch), and the bare `"drum"`, `"whitefish"` and `"spotted"`.
    They return `NA` and warn; map them with `custom_codes` where they
    mean the freshwater species.
  - The `BAS` row, a bare `"bass"`, is removed: it is a group label,
    like `"pike"` and `"salmon"`, and now returns `NA` and warns. So
    does the genus `"oncorhynchus"`, which was an alias of `PAC`
    (Pacific salmon) but also holds rainbow and cutthroat trout.
  - Bigmouth and smallmouth buffalo have their own codes, `BIB` and
    `SAB`. They were aliases of the group code `BUF`, which stays for
    records not taken to species, as `PAC` does for Pacific salmon.

- [`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md),
  [`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md),
  [`summarize_rws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_rws_rates.md)
  and
  [`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md)
  refuse a recorded `species_sought` value that no catch row carries, of
  any fate (`creel_error_sought_unmatched`), naming it
  ([\#723](https://github.com/chrischizinski/tidycreel/issues/723)).
  Such a value was filled with zero, so a group target like
  `"sunfish spp."` read as a rate of exactly 0 with SE 0, and its
  parties as never successful. The catch table cannot tell a label that
  never matches from a real species nobody caught, so declare each in
  the new `sought_species` argument: a group maps to its species
  (`` `sunfish spp.` = c("bluegill", "pumpkinseed") ``, counts summed
  per interview), a species nobody caught maps to itself
  (`muskellunge = "muskellunge"`). Data where every sought value appears
  in the catch table are unchanged.

- [`standardize_species()`](https://chrischizinski.com/tidycreel/dev/reference/standardize_species.md):
  `custom_codes` now override the built-in table, as their documentation
  always said, instead of only filling names the table missed
  ([\#722](https://github.com/chrischizinski/tidycreel/issues/722)). A
  project can keep every species in its own code set,
  e.g. `custom_codes = c("White Perch" = "WHP")`; before, that entry was
  ignored without a message.

- [`standardize_species()`](https://chrischizinski.com/tidycreel/dev/reference/standardize_species.md)
  no longer maps group labels to one species
  ([\#721](https://github.com/chrischizinski/tidycreel/issues/721)).
  `"shad"` (was gizzard shad), `"sunfish"` and `"bream"` (bluegill),
  `"perch"` (yellow perch), `"salmon"` (Atlantic salmon), `"pike"`
  (northern pike), `"papermouth"` (white crappie), `"chub"`, `"shiner"`,
  `"sturgeon"` and `"blue channel"` (channel catfish, though it may mean
  a blue catfish) now come back `NA` with the unmatched-species warning,
  so one species’ catch is not silently counted as another’s. Pool them
  with `custom_codes`. The table gains blue catfish (`BCF`), American
  shad (`AMS`) and hickory shad (`HSD`).

- Catch, harvest and release rate intervals, grouped effort intervals
  and every bus-route interval now use Student’s t on the survey’s
  design degrees of freedom – sampled days minus strata – instead of the
  normal quantile
  ([\#705](https://github.com/chrischizinski/tidycreel/issues/705)).
  Rates
  ([`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md),
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md),
  every estimator, `by`, species and section path) take the interview
  design’s df; bus-route effort, rates and totals the bus-route
  design’s. Estimates and standard errors are unchanged; intervals
  widen, most on small surveys: with interviews on 13 days in 2 strata,
  a 95% interval is about 12% wider (t on 11 df, 2.20, against 1.96).
  Pollock et al. (1994) justify the normal quantile as a large-sample
  approximation; Cochran (1977, sec. 5.4) reads it from Student’s t when
  the strata supply few degrees of freedom.

  A grouped row – effort, rate or bus-route, any `by` – is a domain and
  takes its own sampled days minus its own strata, as
  `survey::degf(subset(...))` does; grouped effort used the whole
  design’s df before. A rate pooled across strata adds each stratum’s
  effort-weight variance and takes Satterthwaite’s df over those terms
  and the survey’s (Cochran 1977, eq. 5.16). A group sampled on no more
  days than it has strata has 0 df: its bounds are `NA` and a
  `creel_warning_zero_df_interval` names it. `x$ci_df` records each
  row’s df. See
  [`?creel_confidence_intervals`](https://chrischizinski.com/tidycreel/dev/reference/creel_confidence_intervals.md).

- Catch, harvest and release totals
  ([`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md):
  ungrouped, `by`, species, sections and `rate_groups`) now take
  Satterthwaite’s df over each stratum’s rate and effort terms (Cochran
  1977, eq. 5.16), instead of interviews minus strata
  ([\#705](https://github.com/chrischizinski/tidycreel/issues/705)). The
  old count treated interviews as independent, but they are clustered on
  days, so it overstated the df, most for a group seen on few days. On
  the season example the weekend total’s df falls from 69 to 10.7 and
  its 95% interval is 11% wider; the season total’s is 2% wider.
  Goodman’s cross-term, the party-size covariance and an aerial
  calibration take effort’s df, as effort’s own interval does. Rate
  groups sharing interview days are one rate term on their pooled
  interviews’ df; one group per stratum gives the standard total’s df. A
  sectioned lake row takes Satterthwaite’s df over its sections, not
  their sum. A total known to be zero records `ci_df = Inf`. Estimates
  and standard errors are unchanged.

- The last three interval rules join the same one
  ([\#705](https://github.com/chrischizinski/tidycreel/issues/705));
  estimates and standard errors are unchanged.

  - [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)
    takes Satterthwaite’s df over each row’s effort term and trip-length
    term, the latter on its complete trips’ own days, instead of the
    whole interview survey’s df for every row. On the example data the
    weekend row’s df falls from 11 to 4.2 and its 95% interval is 24%
    wider; `.overall` falls from 11 to 9.5 (2% wider).
  - [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
    from a Schumacher
    [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
    now uses N’s own K - 2 df (Seber 1982, eq. 4.17), not K - 1. With
    five occasions that is 3 df instead of 4, and a 15% wider interval.
  - [`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md):
    the stratified `.overall` row takes Satterthwaite’s df over its
    strata instead of sum(n_h) - H, and a `C` passed as a
    `creel_estimates` brings its own df into the interval with the
    recoveries’ n - 1. A bare `se_C` keeps n - 1.

- [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)
  on a design with more than one stratum now needs effort grouped by
  every stratum column, e.g. `estimate_effort(design, by = day_type)`;
  the `.overall` row is the season total across strata, summed stratum
  by stratum as Pollock et al. (1994, sec. 15.3.3.6) build season catch
  ([\#691](https://github.com/chrischizinski/tidycreel/issues/691)).
  Ungrouped effort, or effort grouped only by other columns, is refused
  with class `creel_error_trips_need_strata`. It used to be divided by
  one trip length pooled across strata, which weights each stratum by
  how many of its trips were interviewed rather than by how many were
  taken. Sampling weekends more heavily, or taking the same number of
  interviews on busy and quiet days, then biased the season total: by
  -16% and +8% on a simulated season. A one-stratum design is
  unaffected. The creel report template now estimates trips by day type
  and shows them in their own section, not in the season-totals table.

- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  weight a rate pooled across strata by each stratum’s effort
  ([\#691](https://github.com/chrischizinski/tidycreel/issues/691)).
  With no `by`, or `by` columns that are not all strata, the rate is the
  season’s fish (caught, harvested or released) over its effort, built
  stratum by stratum, `sum_h E_h R_h / sum_h E_h` with `E_h` from
  `estimate_effort(design, by = <strata>)`; a non-stratum group is
  weighted by its own effort in each stratum. It used to pool the
  interviews, weighting each stratum by how heavily it was interviewed
  rather than how much it was fished: +22% and -11% on a simulated
  season, with N_h / n_h day weights no better (-12%). The new rate was
  within 1% there, with interval coverage of 0.93-0.94. The SE adds the
  effort estimate’s variance. See the new “Rates across strata” section
  of
  [`?estimate_catch_rate`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).

  - Applies to the ratio-of-means and mean-of-ratios estimators on the
    standard (non-species, unsectioned) route. Rates by the strata, and
    designs with one stratum, are unchanged. Totals
    (`estimate_total_*()`) already combined stratum by stratum and are
    unchanged.
  - **Refused:** such a rate on a design without counts, or whose effort
    [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
    cannot give (camera designs), with class
    `creel_error_rate_needs_effort`. Estimate it `by` the strata
    instead.
  - **Refused:** such a rate when a stratum was fished but none of its
    trips are among those used (`use_trips`), named in the error. Its
    rate is unknown; it used to be left out silently, which reported a
    rate over the other strata as the season’s.
  - [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
    and `use_trips = "diagnostic"` compare rates on the same interviews
    and still pool them unweighted, so they need no counts.
  - Every route now follows
    ([\#691](https://github.com/chrischizinski/tidycreel/issues/691),
    part 3), so species rates again sum to the overall rate:
    - `by = species`: each species’ rate is weighted by the strata’s
      effort.
    - Sectioned designs: each section’s rate is weighted by that
      section’s own effort in each stratum.
    - `estimator = "regression"`: each stratum’s slope, combined as
      `sum_h E_h b_h / sum_h E_h`, with the slopes’ and the effort’s
      variance. **Refused:** a regression grouped by a column that is
      not a stratum (`creel_error_regression_pooled_group`), which has
      no effort of its own.
      [`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md)
      now compares the weighted estimators.
    - Bus-route and ice: each stratum’s days are weighted by its
      calendar days over its sampled days, so the rate is the expanded
      catch over the expanded effort. **Refused** without the register
      of sampled days (`creel_design(sampled = )`), since the days
      nobody fished cannot otherwise be counted; estimate such a rate
      `by` the strata instead.
  - Rate groups
    ([\#389](https://github.com/chrischizinski/tidycreel/issues/389))
    still pool the strata within a group by interviews; that is
    [\#697](https://github.com/chrischizinski/tidycreel/issues/697).
  - [`compare_variance()`](https://chrischizinski.com/tidycreel/dev/reference/compare_variance.md)
    treats a Taylor SE that is zero to rounding error, not only exactly
    zero, as having no divergence ratio.

- [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)
  divides effort by the mean length of completed trips, matched to the
  effort’s actor
  ([\#689](https://github.com/chrischizinski/tidycreel/issues/689)).
  Trips are effort / mean trip length (Pollock et al. 1994, p. 175), and
  the mean used to be the plain average of every interview’s
  `trip_duration`. On the example data with angler-hours effort, trips
  go from 367 to 291. See the new “Trip length” section of
  [`?estimate_angler_trips`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md).

  - Only complete trips enter. An incomplete trip records the time
    fished so far, not a trip length; on the example data these alone
    raised trips by 16%. A design with no usable complete trip is
    refused.
  - Angler-hours are divided by hours per angler trip, each trip
    weighted by its party size; party-hours by hours per party trip.
  - **Refused:** effort of unknown unit when party sizes vary, because
    the two divisors differ and nothing says which applies. Give
    [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
    a period length so the effort is angler-hours.
  - **Refused:** roving designs. A roving clerk meets anglers in
    proportion to how long they fish (Pollock et al. 1994, sec. 11.4;
    Robson 1961), so no unbiased mean trip length can come from roving
    interviews.
  - Bus-route and ice trip lengths are weighted by their inclusion
    weights (`.expansion / .pi_i`), as their effort is.
  - The mean is a ratio estimator on the interview survey design, so the
    SE no longer treats interviews on one day as independent, and the
    interval uses that design’s degrees of freedom (days less strata)
    rather than the interview count. The `.overall` row carries the
    covariance between groups’ trip lengths, which share interview days
    when the groups are not strata. A group whose complete trips all
    fall on one day reports an unknown (`NA`) SE instead of zero.
  - A group with no usable complete trip is refused by name, instead of
    being reported as a stratum key mismatch. An unknown (`NA`) group
    keeps its own trip length.
  - Trips keep the effort’s `effort_target`, so trips over the sampled
    days no longer print like season totals.
  - A grouped result with a numeric, factor, logical or `Date` grouping
    column no longer fails when the `.overall` row is added. The
    grouping column is returned as character.

- Interview-based variances are now taken between survey days
  ([\#661](https://github.com/chrischizinski/tidycreel/issues/661)).
  Days are drawn and every party met on a day shares its weather, water
  and fish, so the day is the primary sampling unit and the interview
  the secondary one. The interview survey used to treat every interview
  as its own unit, which gave 50 interviews on one day the same standard
  error as 50 interviews on 50 days. Catch, harvest and release rates,
  the totals built from them, and the length, age and compliance
  summaries are now clustered on the date column, nested in stratum, as
  bus-route and ice estimates already were. Point estimates do not
  change; standard errors do. On three 2025 agency surveys, rate SEs
  moved by factors of 0.83 to 1.17, and on the bundled example data the
  compliance SE fell from 0.209 to 0.129. A stratum whose interviews all
  come from one day has no between-day variation to estimate, so those
  estimates now stop with a `creel_error_single_psu` naming the stratum.
  So does a `by =` group whose interviews all come from one day, which
  would otherwise be reported with a standard error of 0.
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  still accepts such data. Interview on a second day, or combine sparse
  strata or groups. The regression estimator joined them in
  [\#665](https://github.com/chrischizinski/tidycreel/issues/665)
  (below).

- A rate restricted to one kind of trip is now estimated as a domain of
  every interviewed day
  ([\#663](https://github.com/chrischizinski/tidycreel/issues/663)).
  `use_trips = "complete"` or `"incomplete"`, MOR truncation, and
  `targeted = FALSE` used to rebuild the interview survey on the trips
  that survived, so a day that was interviewed but had none of them left
  the design. That day was sampled: it is a day of zero catch and zero
  effort for the domain, and the between-day variance now counts it
  under Taylor, bootstrap and jackknife alike. Point estimates and `n`
  do not change. On three 2025 agency surveys, where nearly every
  interviewed day had complete trips, SEs moved by less than 0.2%; the
  change is larger where complete trips cluster on a few days. A stratum
  interviewed on several days but with complete trips on only one is now
  estimated, not refused; a trip set met on a single day in all is
  refused with `creel_error_single_psu`, since its standard error would
  be 0. A section is still estimated over its own interviewed days.

- Rates interviewed on the same days are now treated as correlated where
  two of them are combined
  ([\#664](https://github.com/chrischizinski/tidycreel/issues/664)).
  With interview variance clustered on the day
  ([\#661](https://github.com/chrischizinski/tidycreel/issues/661)),
  rates from different trips – complete and incomplete, bank and boat –
  still share each day’s conditions.

  - [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
    now takes the SE of the complete-minus- incomplete difference from
    one joint fit of both rates, covariance included, under the
    requested variance method. Adding their variances overstated it, so
    two rates that track each other day by day could fail equivalence.
    On a constructed survey where they differ by 5% it was 29 times too
    large. Point estimates, bounds and degrees of freedom are unchanged.
  - [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
    [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
    and
    [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
    with `rate_groups` now add 2 E_g E_h Cov(R_g, R_h) for groups
    interviewed on the same days. Without it, bank and boat rates from
    the same days under-stated the total’s SE. Groups in different
    strata share no day and are unchanged, so a mapping with one group
    per stratum gives exactly the standard total, as before.
  - A grouped
    [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
    paired the complete and incomplete results by row position. When a
    group held only one trip type, one group’s complete trips were
    tested against another group’s incomplete trips and reported as that
    group’s result. Groups are now paired by their values. A group with
    one trip type gets an `NA` row and a `creel_warning_tost_degenerate`
    warning, and the validation does not pass.
  - Bus-route and ice designs take the same joint fit
    ([\#671](https://github.com/chrischizinski/tidycreel/issues/671)).
    Their rates are Horvitz-Thompson ratios clustered on the day, and
    both trip sets’ contributions are now fitted on one such survey.
    Their variances used to be added, which on a test design gave more
    than twice the SE of the difference: the test failed rates that
    track each other day by day. Every interviewed day is a sampled day
    in that fit, including one whose trips were all truncated, so the SE
    and the degrees of freedom count the same days. A sectioned design
    is now refused with `creel_error_tost_sections`; before, it stopped
    with an R condition-length error.
  - A sectioned lake total still treats section rates as independent;
    that turns on how section days were drawn
    ([\#668](https://github.com/chrischizinski/tidycreel/issues/668)).

- The regression catch rate (`estimator = "regression"`) is now
  clustered on the survey day like every other rate
  ([\#665](https://github.com/chrischizinski/tidycreel/issues/665)).

  - **Estimation:** the slope of catch on angler effort is estimated on
    the day-clustered interview survey. Through the origin, it is the
    ratio `sum(c e) / sum(e^2)` with
    [`svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html); with
    an intercept, it is the
    [`svyglm()`](https://rdrr.io/pkg/survey/man/svyglm.html)
    coefficient. Its standard error used to come from a
    leave-one-interview-out jackknife, which counted 12 trips on one day
    as 12 independent units.
  - **`variance`:** it is now honoured. Taylor is the default, and
    `variance_method` reports the method that ran; it used to say
    `"jackknife"` whatever was asked.
  - **One-day refusal:** a stratum or group interviewed on one day is
    refused with `creel_error_single_psu`, as for every other rate.
  - **Domains:** groups and the complete-trip filter are domains of
    every interviewed day
    ([\#663](https://github.com/chrischizinski/tidycreel/issues/663)).
  - **Unchanged:** point estimates (interview weights are equal, so the
    slopes are the least-squares ones).
  - **CIs:** intervals now come from the fit, on the normal scale like
    the other rates, not from a t with interviews − 1 df.
  - **Grouping fix:** grouped regression keys its groups properly. They
    were pasted with no separator, so groups such as (`"a"`, `"bc"`) and
    (`"ab"`, `"c"`) were merged.
  - **[`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md):**
    it now gives all three estimators Taylor SEs.
  - **Unknowns:** an unknown catch or effort among a slope’s trips
    leaves the slope `NA`, as before, instead of being dropped by the
    fit.
  - **Unidentifiable slopes:** a group whose slope cannot be identified
    (one effort value throughout, with an intercept) is reported `NA`,
    and the other groups are still estimated.
  - **One-day refusal (all rates):** the one-day group refusal now
    counts days per group key. An unknown `by` value met on one day is
    refused even when a group literally labelled `"NA"` was met on other
    days; the two used to be merged.

- Column names that are not syntactic R names are refused where the data
  enter
  ([\#674](https://github.com/chrischizinski/tidycreel/issues/674)).
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md),
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md),
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md),
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  and
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)
  now stop with `creel_error_nonsyntactic_names` when any column is
  named, for example, `day type`, `angler count`, `2nd shift`, `_id` or
  `if`. The error names the columns and a syntactic replacement.

  - **Why:** the estimators build model formulas from column names, and
    such a name does not parse in one. Every rate, total and grouped
    effort stopped with an R parse error (“unexpected symbol”).
  - **Any column counts:** every column is checked, used or not, since
    any column can later be named in `by`.
  - **Removed workarounds:** a single non-syntactic strata column for
    [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
    ([\#422](https://github.com/chrischizinski/tidycreel/issues/422))
    and spaced names in the aerial GLMM
    ([\#400](https://github.com/chrischizinski/tidycreel/issues/400))
    worked by special handling. They are refused too, so the rule is the
    same everywhere.
  - **What to do:** rename with
    `names(x) <- make.names(names(x), unique = TRUE)` or
    `janitor::clean_names()`, or map file columns with
    [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md).
  - **Old bundles:** a design bundle written earlier from data with such
    names no longer replays in
    [`read_design()`](https://chrischizinski.com/tidycreel/dev/reference/read_design.md).
    Rebuild it from the renamed data.

- [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
  corrections
  ([\#669](https://github.com/chrischizinski/tidycreel/issues/669)):

  - **Degrees of freedom:** the t tests now use the design’s degrees of
    freedom, interviewed days minus strata, since the variance is
    between days. `min(n_complete, n_incomplete) - 1` counted
    interviews, which made the p-values too optimistic: 29 df instead of
    8 on a 10-day, 2-stratum survey. A group within one stratum counts
    that stratum’s days only. The same holds on bus-route and ice
    designs.
  - **Column checks:** `catch` and `effort` must name the design’s own
    catch and effort columns (`creel_error_tost_columns`). They were
    checked for existence and then ignored, so
    `catch = <harvest column>` silently tested the catch rate.
  - **Grouped summary:** for a grouped validation, `metadata$overall`
    now reports the overall test’s own rates. It held an unweighted mean
    of the group rates with their SEs combined as if independent, and
    [`print()`](https://rdrr.io/r/base/print.html) showed that mean
    beside a difference taken from the pooled rates.

- Bus-route and ice estimates keep every interviewed day as a sampled
  day when a trip filter leaves it empty
  ([\#680](https://github.com/chrischizinski/tidycreel/issues/680)), as
  the standard designs do since
  [\#663](https://github.com/chrischizinski/tidycreel/issues/663). A
  complete-trip total or rate, an incomplete-trip rate, or a truncated
  mean of ratios was taken over the subset’s days only: a day whose
  interviews held no trip of the kind dropped out, and the variance
  assumed every sampled day had one. That day now enters with nothing
  from it. On a test design with one of six days holding incomplete
  trips only, the sampled-day total catch SE goes from 3.7 to 11.4
  (estimate unchanged). The total with a register of sampled days
  already counted such a day and is unchanged. A stratum with trips of
  the kind on only one of its days used to stop with “Stratum has only
  one PSU”; it is now estimated. A rate whose kept trips all come from
  one day, or a `by` group met on one day, is refused with
  `creel_error_single_psu`, as on the standard designs: its standard
  error would be 0. A rate grouped by stratum or date reports no group
  made only of days without trips of the kind. The day is also now the
  interviews’ own date column: with `add_interviews(date_col = )` naming
  it apart from the calendar’s, the bus-route survey fell back to one
  sampling unit per interview row.

- A bootstrap standard error is now `NA` when some bootstrap draws
  resample none of the estimate’s interview days
  ([\#673](https://github.com/chrischizinski/tidycreel/issues/673)). A
  group or trip type seen on only a few days in a stratum is missed
  entirely by some draws, and its rate is 0/0 on those draws. The survey
  package dropped those draws, behind a warning the package suppressed,
  and reported the SE of the remaining draws: a variance that assumes
  the group was sampled, not the one asked for. The estimate is kept,
  its SE and interval are `NA`, and
  `creel_warning_bootstrap_undefined_draws` names the group. This
  applies to catch, harvest and release rates under every estimator
  (ratio of means, mean of ratios, regression), on bus-route and ice
  designs, and to the totals built from them. The covariance between
  rate groups is now taken over every draw; before, it used only the
  draws in which every group appeared.
  [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
  reports such a test as not tested instead of failed, in its
  recommendation, its printed summary and its plot (grey, “NOT TESTED”);
  a grouped result with nothing failed but a test untested is itself
  untested (`passed = NA`), where it used to read “Validation failed”.
  On the ungrouped path an untested result, which a test with too few
  degrees of freedom also gives, used to stop with “missing value where
  TRUE/FALSE needed”. Grouped regression with an intercept under the
  bootstrap used to stop with “\$ operator is invalid for atomic
  vectors” when a group was missed by a draw; it now reports the slope
  with an `NA` SE. Taylor is unchanged. The jackknife changes only where
  deleting a day leaves the estimate undefined, such as a regression
  slope with no effort contrast left: that SE is now `NA` too, with the
  same warning, instead of the SE of the other replicates. Deleting one
  day never empties a group seen on two or more, so jackknife rates are
  otherwise unchanged.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  refuses a count timed outside the drawn shift
  ([\#426](https://github.com/chrischizinski/tidycreel/issues/426)).
  When the design calendar comes from a schedule with shift times
  (`shift_start`, `shift_end`) and `count_time_col` holds clock times, a
  count more than 15 minutes outside every worked shift of its day is an
  error. Such a count was expanded by the probability of a shift it was
  not taken in, giving a plausible effort with no warning.
  `allow_invalid = TRUE` attaches it with a warning,
  `creel_warning_count_outside_shift`.
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  gives a warning, `creel_warning_interview_outside_shift`, for an
  interview outside the drawn shift and keeps it: interviews only have
  to come from the same stratum as the counts, so this is fine when they
  are sampled separately, but they should cover the hours effort was
  counted.

- [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md)
  returns a `state` column and counts a county within its state
  ([\#376](https://github.com/chrischizinski/tidycreel/issues/376)). It
  used to return the county name alone, so same-named counties in
  different states were merged: on one real survey, Washington County,
  MN with Washington County, NE. The result is now
  `county, state, n, pct`; the “Unknown” row has `state = NA`. Code that
  read columns by position needs updating.

- [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md)
  no longer uses zipcodeR
  ([\#376](https://github.com/chrischizinski/tidycreel/issues/376)).
  Zips are looked up in the new `zip_county` dataset, built from the
  Census Bureau’s 2020 ZCTA-to-county relationship file. A ZCTA that
  crosses a county line goes to the county with most of its land area.
  ZCTAs omit PO-box-only and single-organisation ZIPs, which zipcodeR
  placed; these are now “Unknown”, with a message saying how many
  interviews that affected. On 3,430 interviews from one agency’s
  surveys, 13 (0.4%) moved to “Unknown” and 23 (0.7%) got a different
  county. A new `lookup =` argument takes your own `zip, county, state`
  table. zipcodeR is no longer a suggested package.

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  derives its counts from the trips it simulates, and reports the true
  effort, catch and harvest
  ([\#646](https://github.com/chrischizinski/tidycreel/issues/646)).
  Each trip now has a start time within the fishing day; a count is the
  number of anglers fishing at a uniformly random moment, so count times
  the day length is unbiased for the day’s angler-hours (Hoenig et
  al. 1993). Trips are simulated on every season day, and `truth` gains
  `effort_*`, `catch_*` and `harvest_*` over the sampled days and over
  the season. Before, counts were drawn independently of the trips, so
  effort from the counts and catch from the interviews described
  unrelated populations, and a simulation study had no true total to
  check an estimator against. `lat` or `daylight_hours` is now required
  (the day needs a length), and the counts table always carries
  `daylight_hours` and `angler_hours`. A roving interview’s catch so far
  is now part of its trip’s own catch. The population is simulated
  before the survey, so one seed gives one population whatever
  `interview_type`, `n_sampled_days` or `n_counts_per_day`; `truth$days`
  reports each day. Every simulated dataset changes for a given seed.

- `example_season_calendar`, `example_season_counts` and
  `example_season_interviews` are regenerated with the fixed simulator
  ([\#494](https://github.com/chrischizinski/tidycreel/issues/494),
  [\#646](https://github.com/chrischizinski/tidycreel/issues/646)):
  complete trips from an access run, incomplete trips (catch so far)
  from a roving run of the same seed, which shares the population and
  the calendar, at a true catch rate of 0.22 fish per angler-hour. The
  counts are now the anglers fishing at the moment of the count, so 13
  of the 36 are zero, and the true season totals are known (4,932
  angler-hours, 1,082 fish). They were built with the old simulator,
  whose incomplete trips carried the whole trip’s catch and whose counts
  were unrelated to its trips. Every number from these data changes: 298
  interviews (222 complete, 76 incomplete) instead of 231, season effort
  about 4,079 angler-hours instead of 9,994, catch rate 0.180 instead of
  0.221, total catch about 740 instead of 2,230. The sampled days
  changed, so `example_roving_interviews`, drawn on those days, is
  regenerated too (its rate and sizes are unchanged).

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  now simulates catch that accrues over time fished, and interviews of
  one kind at a time
  ([\#494](https://github.com/chrischizinski/tidycreel/issues/494),
  [\#488](https://github.com/chrischizinski/tidycreel/issues/488)).
  Before, each party drew one whole-trip catch regardless of hours
  fished or party size, so the simulated population had no catch rate,
  and an incomplete trip carried the whole trip’s catch over the hours
  fished so far: a roving (mean-of-ratios) rate on simulated data came
  out about 2.5 times the access rate. Any simulation study of roving
  estimators run on it was biased upward.

  - `params$catch_per_trip` is replaced by `params$catch_rate` (`mean`,
    catch per angler-hour; `nb_size`). A party catches nothing with
    probability `p_zero_catch`; otherwise its catch so far has mean
    `rate * n_anglers * hours_fished / (1 - p_zero_catch)`, so its
    expected catch is `rate * n_anglers * hours_fished` and the
    population rate is exactly `catch_rate$mean`. A supplied `nb_size`
    must be positive (it was silently replaced by 0.5). Supplying
    `catch_per_trip` is an error (`creel_error_simulate_removed_input`):
    a per-trip mean has no conversion to a rate.
  - New `interview_type = c("access", "roving")`. Access: complete
    trips, every finishing party with the same chance. Roving:
    incomplete trips, each party met with a chance proportional to its
    trip length, at a random point in it. `p_complete` is removed and
    supplying it is an error: it mixed complete and incomplete trips in
    one length-biased draw, so access interviews were sampled the way a
    roving clerk meets parties.
  - `trip_duration` is now the time fished at the interview, as
    [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
    reads it
    ([\#488](https://github.com/chrischizinski/tidycreel/issues/488)).
    It held the whole simulated trip length, which no clerk observes, so
    a truncated roving estimator saw information real data never has.
    The whole length is in the new `true_trip_length` column.
  - `day_types` named `weekday` and `weekend` now label each day from
    its date
    ([\#488](https://github.com/chrischizinski/tidycreel/issues/488));
    other names are still assigned at random.
  - The result gains `truth`: the true `catch_rate` and `harvest_rate`
    per angler-hour (and, since
    [\#646](https://github.com/chrischizinski/tidycreel/issues/646), the
    true totals).

- Reading a field that is not part of a `creel_design` is now an error
  ([\#594](https://github.com/chrischizinski/tidycreel/issues/594)),
  with class `creel_error_design_unknown_field` and a suggestion for a
  close name. `design$conunt_col` returned `NULL`, which the package
  reads as “not attached”, so a misspelled field passed for a table that
  was never attached. `$` no longer matches a prefix either:
  `design$strata_col` silently returned `strata_cols` and now errors. A
  known field that is not set yet, such as `design$catch` before
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  still returns `NULL`. `design[["x"]]` and `design["x"]` are checked
  the same way, and so is setting a field (`design$conunt_col <- ...`),
  so nothing can be set that cannot be read back. Three reads of fields
  no step sets were found and fixed: an error message that named
  `strata_col`, the count branch of the deprecated
  [`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md)
  ([\#633](https://github.com/chrischizinski/tidycreel/issues/633)), and
  four tests that read a non-existent `species_col`.

- [`write_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/write_schedule.md)
  now takes the file format from the file name, like
  [`write_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/write_estimates.md):
  its `format` default is `"auto"`, not `"csv"`
  ([\#547](https://github.com/chrischizinski/tidycreel/issues/547)).
  Before, `write_schedule(x, "season.xlsx")` wrote comma-separated text
  under an `.xlsx` name, which Excel would not open, with no error. Both
  writers now refuse a `format` that contradicts the extension
  (`format = "csv"` with a `.xlsx` name, or the reverse) before writing
  anything, with class `creel_error_write_format`. A name with any other
  extension needs an explicit `format`, as
  [`write_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/write_estimates.md)
  already required. Calls whose extension matched their format are
  unchanged.

- The default `target` of
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  is now `"period_total"`, the season total, instead of
  `"sampled_days"`, the total over the days that were counted
  ([\#487](https://github.com/chrischizinski/tidycreel/issues/487)).
  Both printed as “Method: Total”, so a default call on a partly sampled
  season reported a fraction of it: on `example_season_*` (36 of 120
  days sampled) effort is 1,218 angler-hours against a season of 4,079.
  Every default effort and total on a design that did not sample every
  day changes. To keep the old numbers, pass `target = "sampled_days"`.
  A design that cannot expand now refuses a call that names no target:
  bus-route and ice designs without the register of sampled days
  (`creel_design(sampled = )`) raise `creel_error_sampled_register`, and
  an expanded target still needs two sampled days per stratum, every
  calendar stratum sampled and every count unit present in each stratum.
  The register, unsampled-stratum and missing-unit refusals name
  `target = "sampled_days"` as the way back. The one-sampled-day refusal
  names the stratum and offers `"sampled_days"` where that day was
  counted at least twice, the only case it would work
  ([\#601](https://github.com/chrischizinski/tidycreel/issues/601)).

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  reports `se_within` as `NA`, not `0`, on a row whose every stratum has
  a day with one count (`se_basis = "between_day_upper_bound"`,
  [\#504](https://github.com/chrischizinski/tidycreel/issues/504)). With
  one count a day the day-to-day variance already contains the
  within-day variation, so `se_between` is the whole count-sampling
  standard error and `se` is unchanged; what cannot be done is
  estimating the within-day part separately, and a `0` read as a
  within-day variance that was measured and found to be absent.
  `se_between` keeps its value. A `"mixed"` row keeps both numbers:
  `se_within` is the within-day term of the strata with two or more
  counts every day. On such aerial results the `within_day` SE component
  is folded into `count_sampling`, which then holds the whole
  count-sampling SE, rather than reported as `0`. The sectioned lake
  row’s `se` is unchanged. Code that rebuilds `se` as
  `sqrt(se_between^2 + se_within^2)` now gets `NA` on those rows; read
  `se` instead.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  warns when every day of every stratum has a count, with class
  `creel_warning_calendar_is_census` (tier 1,
  [\#584](https://github.com/chrischizinski/tidycreel/issues/584)). The
  calendar is the population of days, so a calendar built from the
  sampled dates makes the design a census, and the season total (the
  default since
  [\#487](https://github.com/chrischizinski/tidycreel/issues/487))
  returns the effort of those days alone: 2,380 angler-hours against
  8,651 on a 61-day season with 16 sampled days, with nothing said. One
  census stratum among sampled ones does not warn. Bus-route and ice
  designs, whose sampled days come from the `sampled` register, and
  camera designs, which no estimator expands by the calendar, are not
  checked.

- `example_calendar` now holds the 30 days of June 2024 and
  `example_sections_calendar` the 19 days of June 3-21
  ([\#584](https://github.com/chrischizinski/tidycreel/issues/584)).
  Their counts and interviews are unchanged and cover 14 and 12 of those
  days, so the examples are samples of a season rather than censuses of
  the sampled days, and every expanded total built from them is larger:
  effort from `example_counts` is 846 angler-hours over June against
  372.5 over the 14 sampled days, and the sectioned lake total is 1,310
  against 846. Pass `target = "sampled_days"`, or subset the calendar to
  the counted dates, to reproduce the old numbers.

- `estimate_effort(target = "sampled_days")` no longer counts the
  within-day variance twice
  ([\#507](https://github.com/chrischizinski/tidycreel/issues/507)).
  With two or more counts a day, the variance of the daily totals
  already contains the within-day variation, and the within-day term was
  then added on top. The sampled days are the population of that target,
  so the day-to-day term is now removed and the SE is the within-day
  term alone: on a fixture of 4 days with 2 counts each it falls from
  276.9 to

  100. Strata with one count a day, which includes every bus-route and
       ice design, are unchanged. Totals, rate groups and sectioned lake
       rows inherit the lower effort SE. Effort results gain an
       `se_basis` column (`"within_day"`, `"between_day_upper_bound"` or
       `"mixed"`) saying which kind of SE each row carries.

- The within-day variance is one estimator on every target
  ([\#405](https://github.com/chrischizinski/tidycreel/issues/405)).
  Each sampled day now contributes its own variance of its mean, at its
  own number of counts, and the stratum’s term is that sum expanded by
  N/n (Cochran 1977, ch. 11). `"period_total"` and `"stratum_total"`
  used Rasmussen et al.’s pooled form, which averages the number of
  counts over the days and equals the per-day term only when every day
  has the same number: with 2 and 10 counts on alternate days of a
  stratum, `se_within` was 1.74 against 3.96. Designs with the same
  number of counts every day are unchanged. A stratum where any sampled
  day has a single count now adds no within-day term on any target: it
  takes no finite-population correction
  ([\#505](https://github.com/chrischizinski/tidycreel/issues/505)), so
  its day-to-day term already contains the within-day variation, and the
  term added on top counted it twice. Its SE falls slightly (64.64 to
  64.55 on the same stratum with 1, 3, 3 and 3 counts) and is still
  labelled `"between_day_upper_bound"`.

- [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  refuses catch rows whose species is `NA`, with class
  `creel_error_na_catch_species`
  ([\#588](https://github.com/chrischizinski/tidycreel/issues/588)).
  They were accepted, then dropped by every `by = species` grouping, so
  their fish counted in the all-species totals and in no species row:
  with a third of rows unlabelled, perch was reported at 455 against an
  all-species total of 674, and nothing said the rest was missing. Label
  those rows (for example `"unidentified"`, which is reported as its own
  species) or drop them on purpose.

- Refused interviews no longer enter rates and totals
  ([\#557](https://github.com/chrischizinski/tidycreel/issues/557)).
  `add_interviews(refused =)` stored the flag but no estimator read it,
  so a refused party was used as an ordinary trip with whatever its
  catch column held, usually 0. On the example data, flagging 10
  complete interviews as refused (catch 0) took the catch rate from 2.29
  to 1.03 with `n` unchanged. Refused interviews are now set aside by
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  (with a message giving the count), their rows in
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  and
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)
  data are dropped with a count, and
  [`summarize_refusals()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_refusals.md)
  still counts them. An `NA` refused flag, or a value that is not
  TRUE/FALSE, now stops
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md).
  Bus-route and ice designs with refused rows stop too: there a refused
  party is counted but not interviewed, which is not yet supported.

- Bus-route and ice totals
  ([`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md))
  now stop when an interview row’s contribution is unknown, and name
  each row
  ([\#542](https://github.com/chrischizinski/tidycreel/issues/542)).
  They summed contributions with `na.rm = TRUE`, so parties counted but
  not interviewed (`n_counted > 0`, `n_interviewed = 0`, whose expansion
  is undefined) entered the total as zero effort and zero catch: a
  believable, low number whose only symptom was an `NaN` standard error.
  A missing count or a missing value on an interviewed row was dropped
  the same way, the count case without any warning. In a two-site
  example the effort total was 18 with three uncovered parties left out.
  Remove such rows to exclude those parties deliberately, or impute
  their values and set `n_interviewed` to the number of parties the
  values stand for. A visit where nobody was there (`0 / 0`) is still a
  true zero.

- Bus-route and ice catch, harvest and release rates refuse the same
  rows
  ([\#545](https://github.com/chrischizinski/tidycreel/issues/545)).
  They returned `NA` with an `NaN` standard error and no reason. The
  incomplete-trip rate refuses before its short-trip truncation and
  zero-effort drop, which would otherwise have removed an uncovered
  party under a message about short or zero-effort trips. An interviewed
  incomplete-trip party with effort missing is refused too; one with
  zero effort is still dropped with a warning, since its ratio is
  undefined rather than unknown.

- The catch, harvest and release totals now refuse
  `target = "stratum_total"` or `"period_total"` on bus-route and ice
  designs
  ([\#520](https://github.com/chrischizinski/tidycreel/issues/520)).
  They accepted the argument and dropped it, so a period-total request
  returned the sampled-days total with no label, while
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  refused it. Their Horvitz-Thompson total covers the sampled days only
  (`p_period` is a within-day probability), and the result now says so:
  `effort_target = "sampled_days"`.

- Mean-of-ratios catch, harvest and release rates now weight each
  interviewed party by its size when `n_anglers` is a column
  ([\#513](https://github.com/chrischizinski/tidycreel/issues/513)). The
  estimator is derived for anglers (Hoenig et al. 1997), and an
  interview is a party: meeting a party meets all its anglers. Averaging
  parties with equal weight estimated sum(C/n) / sum(L) instead of total
  catch over total angler-hours, and leaned toward small parties’ rates
  whenever the rate per angler differed with party size. Two equally
  long trips, one angler catching nothing and three catching one fish
  per angler-hour, gave 0.5; the rate is 0.75. On
  `example_roving_interviews` the roving rate moves from 0.197 to 0.191
  fish per angler-hour; in a simulation where larger parties catch
  faster, the old estimator was 23% low and the weighted one unbiased.
  This changes roving rates and every total built on them, and the
  bus-route and ice `use_trips = "incomplete"` rates. Unchanged: designs
  without `n_anglers` or with a constant party size (the weights
  cancel), and ratio-of-means rates, which already weight each party by
  its angler-hours.

- Effort standard errors on `target = "stratum_total"` or
  `"period_total"` were too small whenever a sampled day had a single
  count
  ([\#505](https://github.com/chrischizinski/tidycreel/issues/505)). The
  finite-population correction (1 - n/N) removed, along with the
  day-to-day uncertainty, the uncertainty from when in the day each
  count fell, which sampling more days does not remove; with every day
  of a stratum sampled the SE was exactly 0. A stratum now takes the
  correction only when every sampled day in it has two or more counts,
  where the within-day term restores that part (Cochran 1977, ch. 10);
  otherwise its variance is the conservative with-replacement one. Point
  estimates are unchanged. On the season example the effort SE rises
  from 1,079 to 1,286 angler-hours, and every total built on effort
  (catch, harvest, release) inherits the change. Taylor, jackknife and
  bootstrap all follow the rule; the bootstrap draws corrected and
  uncorrected strata separately. Progressive counts (one circuit a day)
  take no correction. One consequence: a stratum of a single day,
  sampled and counted once, used to report an SE of 0 as a “census”; its
  variance cannot be estimated, and it is now refused
  (`creel_error_single_psu`), as any one-day stratum already was on the
  default target.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now applies its day-level correction by default only when every frame
  covers the whole of each sampled day (every `fraction` is 1), for the
  same reason
  ([\#505](https://github.com/chrischizinski/tidycreel/issues/505)).
  With partial coverage it is left out, and an explicit `fpc = TRUE` is
  refused with class `creel_error_hybrid_fpc_partial_day`.

- Information that is not a warning (tier 3 in
  [`?creel_warnings`](https://chrischizinski.com/tidycreel/dev/reference/creel_warnings.md))
  is now a message
  ([\#496](https://github.com/chrischizinski/tidycreel/issues/496)): an
  argument with no effect, an estimator choice such as the
  mean-of-ratios note, the day type taken from a stratum, a high share
  of zero-catch trips, zero counts, and
  [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)’s
  note. Each has a class `creel_message_<fact>` and the parent
  `creel_message`, and is still recorded, with tier 3, on the design or
  estimate the call returns, where
  [`get_warnings()`](https://chrischizinski.com/tidycreel/dev/reference/get_warnings.md)
  lists it.
  [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)
  returns a survey object, which keeps no record. Code that caught one
  with `expect_warning()`, `tryCatch(warning = )` or
  [`suppressWarnings()`](https://rdrr.io/r/base/warning.html) now needs
  `expect_message()`, `tryCatch(message = )` or
  [`suppressMessages()`](https://rdrr.io/r/base/message.html). These 12
  classes were named `creel_warning_*` only in the development version
  and never released.
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)’s
  catch-totals check stays a warning: a mismatch between the catch table
  and the interview column is data to look at (tier 2).

- Data-quality warnings (tier 2 in
  [`?creel_warnings`](https://chrischizinski.com/tidycreel/dev/reference/creel_warnings.md))
  print once per design
  ([\#496](https://github.com/chrischizinski/tidycreel/issues/496)). The
  first time one is raised on a design it prints; later repeats on the
  same design are recorded on the result, where
  [`get_warnings()`](https://chrischizinski.com/tidycreel/dev/reference/get_warnings.md)
  lists them, but not printed. A season script that drew the same
  small-sample warning 216 times now shows it once. A design gets a new
  identity each time
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md),
  an `add_*()` step or
  [`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md)
  returns it, so new data, or adding a corrected table to the same
  design, prints again. Warnings that the estimate may be wrong (tier 1)
  still print on every call. The missing-period-length and pooled-domain
  warnings, and
  [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)’s
  note, printed once per session; they now print once per design, so a
  second design hears them too. A warning that prints once per design
  ends with a line saying so. Code that expected a warning on every
  call, with `expect_warning()` or `tryCatch(warning = )`, sees it only
  on the first call per design. A first occurrence hidden with
  [`suppressWarnings()`](https://rdrr.io/r/base/warning.html) or a
  handler still counts as its one print for that design.

- [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  reports zero-catch interviews as a message, not a warning
  ([\#490](https://github.com/chrischizinski/tidycreel/issues/490)).
  Most trips on most fisheries catch nothing, so the warning fired on
  nearly every real dataset. The count is still shown, so a column of
  zeros that is really missing data can be noticed. Code that caught the
  warning, with `tryCatch(warning = )` or `expect_warning()`, no longer
  sees it. The other interview checks (very short trips, negative catch
  or effort) remain warnings, as does
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)’s
  advice when most trips are zero-catch.

- Aerial catch, harvest and release totals were computed from the raw
  instantaneous count instead of effort
  ([\#470](https://github.com/chrischizinski/tidycreel/issues/470)).
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  scaled an aerial count by
  `h_open * angler_ratio / visibility_correction`, but
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  reached effort another way that did not, so every aerial total was too
  small by that factor (14x with `h_open = 14`), and `h_open`, the
  angler ratio and the visibility correction had no effect on it. Every
  path is now scaled: pooled, `by`, and by species. The uncertainty of
  the angler ratio and the visibility correction now enters each total,
  once, as a multiplier shared by every stratum; under
  `visibility_correction = "none"` its SE is unknown, so the total’s SE
  is `NA`, as aerial effort’s already was. Aerial totals reported before
  this release should be re-run.

- `estimate_effort(by = )` on an aerial design returned the pooled
  estimate and dropped `by` without a word
  ([\#366](https://github.com/chrischizinski/tidycreel/issues/366)). It
  now returns one row per group, in angler-hours, each group’s SE
  carrying the angler-ratio and visibility terms. On a sectioned design
  `by` is refused (`creel_error_dispatch_unsupported`) instead of being
  dropped: sectioned effort is estimated per section.
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  now refuses an aerial design: aerial effort ignored the sections, and
  the sectioned totals treated the one visibility correction and angler
  ratio as independent across sections.

- Counts at several sites inside a day are no longer expanded wrong
  without an error
  ([\#442](https://github.com/chrischizinski/tidycreel/issues/442)). The
  expanded effort targets (`stratum_total`, `period_total`) count
  population days on the calendar, so:

  - a PSU finer than a day (`add_counts(psu = <site-day>)`) is refused
    (`creel_error_psu_finer_than_day`). Each weight was divided by the
    number of PSUs per day, so two sites per day halved the total. Key
    the sites inside the day with `unit_cols = c(<date>, <site>)`, which
    sums them into the day before expanding;
  - a sampled day missing a unit (a site, an effort type in `unit_cols`,
    or a site registered with `creel_design(site = )` on a non-bus-route
    design) that was counted on two or more other days of its stratum is
    refused (`creel_error_partial_unit_coverage`), here and in
    [`audit_strata()`](https://chrischizinski.com/tidycreel/dev/reference/audit_strata.md).
    The day was expanded as if complete, reading the missing unit’s
    effort as zero. Record a 0 for a unit counted and found empty.
    Counts expanded with `p_period` are not checked: each row is already
    its day’s effort. Units subsampled within a day need an estimator
    count designs do not have yet; `target = "sampled_days"` still gives
    the total over the counted units;
  - `unit_cols` must include the PSU column: without it the same site on
    two days read as one unit;
  - [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
    refuses a calendar day with an `NA` stratum
    (`creel_error_strata_missing`), which belonged to no stratum and was
    refused later, with advice to sample it.

- The effort x rate totals now stop, instead of warning and dropping the
  cell, when a stratum or `by` cell has effort but no rate
  ([\#373](https://github.com/chrischizinski/tidycreel/issues/373),
  `creel_error_missing_rate_strata`). Code that relied on the old result
  passes `missing_rate = "exclude"`, which reproduces it and records
  what was excluded.

- An effort total that combines count units whose within-day variance
  was supplied as a sum of squares (`prep_counts_*()` output with
  `unit_cols`) is now an error instead of an understated SE
  ([\#373](https://github.com/chrischizinski/tidycreel/issues/373)).
  Report `by` the unit column, or attach the raw counts with
  `count_time_col`.

### Deprecated

- [`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md)
  is deprecated: it does not change any estimate, and never has
  ([\#633](https://github.com/chrischizinski/tidycreel/issues/633)).
  Response rates of 0.5 on weekdays and 0.9 on weekends left the catch
  rate, total catch and effort identical. It now warns on every call and
  will be removed in a later major release.
  - The count-side branch read a design field no step sets
    (`counts_survey`;
    [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
    stores `survey`), so it never ran. An instantaneous count has no
    respondent, so there is no count-side nonresponse to adjust.
  - The interview side re-weighted a survey object the rate estimators
    never read: they rebuild it from the interviews. Even if they read
    it, a weight that is the same for every interview in a stratum
    cancels in that stratum’s catch rate, and so in every total built as
    stratum effort times stratum rate.

  Record refusals with `add_interviews(refused = )` and report them with
  [`summarize_refusals()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_refusals.md).
  The diagnostics the function attaches are still returned.

### New features

- The CPUE planners account for interviews clustered on days
  ([\#699](https://github.com/chrischizinski/tidycreel/issues/699)).
  [`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md),
  `cv_from_n(type = "cpue")`,
  [`creel_power()`](https://chrischizinski.com/tidycreel/dev/reference/creel_power.md)
  and
  [`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md)
  take a `deff` argument, the design effect of the catch rate. They
  treated every interview as independent, while the rate
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  reports clusters interviews on the sampled day, so when catch rates
  vary from day to day a plan promised more precision than the estimate
  later reported: on a simulated season with a design effect of 4, a
  plan for a CV of 0.10 delivered 0.24. The default `deff = 1` keeps
  existing plans unchanged. New
  [`creel_deff_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_deff_cpue.md)
  measures `deff`, with `cv_catch`, `cv_effort` and `rho`, from a pilot
  or earlier season’s design, one row per stratum: a rate pooled across
  strata also carries the counts’ effort variance, which more interviews
  do not reduce.
  [`creel_power()`](https://chrischizinski.com/tidycreel/dev/reference/creel_power.md)’s
  `cv_historical` is documented as the CV of the ratio’s per-interview
  residual.

- New
  [`check_interview_weighting()`](https://chrischizinski.com/tidycreel/dev/reference/check_interview_weighting.md)
  checks whether interviews are self-weighting within the day
  ([\#698](https://github.com/chrischizinski/tidycreel/issues/698)).
  Every interview in a stratum has the same weight, so a fixed number of
  interviews a day counts a busy day no more than a quiet one, and when
  rates differ between busy and quiet days the rate is biased (about +20
  percent in a simulation). The check compares interviews with each
  day’s count, computes the rate with second-stage weights beside the
  equal-weight one, and flags strata where the interview fraction is
  uneven and the two rates differ by more than two standard errors of
  their difference. The catch, harvest and release rate help pages state
  the assumption in a new section, “Rates within a day”. Estimates are
  unchanged.

- Totals with `rate_groups` warn when a group’s strata do not share one
  rate
  ([\#697](https://github.com/chrischizinski/tidycreel/issues/697)). A
  group pools its strata’s interviews with equal weights, so when their
  rates differ and they were interviewed out of proportion to how much
  they were fished, the group’s rate leans toward the heavily
  interviewed strata: -59 percent on a simulated season. The warning
  (`creel_warning_rate_group_heterogeneous`) fires when a Wald test
  finds the strata’s rates differ and the group’s rate is more than 10
  percent from the effort-weighted one, both on the all-species ratio of
  means whatever estimator the total uses. Estimates are unchanged.

- [`check_interview_coverage()`](https://chrischizinski.com/tidycreel/dev/reference/check_interview_coverage.md)
  accepts `periods` and `fishing_hours` that vary by date, such as the
  output of
  [`daylight_shifts()`](https://chrischizinski.com/tidycreel/dev/reference/daylight_shifts.md)
  ([\#712](https://github.com/chrischizinski/tidycreel/issues/712)).
  They were refused. The plan layer is now evaluated on every calendar
  date of each stratum. A block counts as not interviewable if any date
  leaves it uncovered, so the gap is not averaged away. The new
  `share_dates_not_interviewable` column gives the share of dates, and
  the new `plan_by_date` element lists which ones. `plan` also gains
  `n_dates`. With undated inputs every existing number is unchanged.

- [`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md)
  and
  [`compare_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/compare_estimates.md)
  accept camera effort from
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  and
  [`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md)
  ([\#716](https://github.com/chrischizinski/tidycreel/issues/716)). It
  was refused because the estimate kept nothing its independence could
  be checked against. Two parts estimated from the same counts are
  refused (`creel_error_combine_shared_counts`), as are two whose
  calibration ratio for any stratum came from the same paired interview
  days (`creel_error_combine_shared_camera_calibration`). A calibration
  that only partly overlaps another is not detected. The imputation
  result’s `design` now carries the observed count rows, which every
  completed series shares, so two imputation runs of one count series
  are caught too. Combining camera effort with ground effort needs the
  same unit and target, as for any effort. Calibrated camera effort is
  refused beside bus-route or ice effort, or effort expanded by an
  estimated party size, whose interviews cannot be checked against the
  calibration’s, and camera estimates saved before this change must be
  re-estimated.

- [`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md)
  sums totals from independently sampled surveys – two lakes, two
  seasons, day and night shifts run as separate designs – and
  [`compare_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/compare_estimates.md)
  gives the difference of two estimates with a t test
  ([\#585](https://github.com/chrischizinski/tidycreel/issues/585)).
  Variances add, and intervals use Satterthwaite degrees of freedom over
  each part’s own df. Because a hand-made sum is plausible and too
  precise whenever the parts are not independent, both refuse, with
  classed errors: parts estimated from the same interviews or counts;
  parts sharing one party-size estimate or aerial calibration component
  (from the new `x$provenance`); different quantity, effort target,
  unit, grouping or confidence level; an unknown unit; and, with `by`, a
  group missing from one part (absent is unknown, not zero). Rates can
  be compared but not summed. Sectioned, angler-trip and mark-recapture
  estimates are refused for now: they do not keep the data their
  independence would be checked against. (Camera effort was too, until
  [\#716](https://github.com/chrischizinski/tidycreel/issues/716).) A
  partial overlap of interview or count rows raises
  `creel_warning_combine_partial_overlap`.

- [`check_interview_coverage()`](https://chrischizinski.com/tidycreel/dev/reference/check_interview_coverage.md)
  reports, stratum by stratum and in blocks of the day, whether the
  interviews can represent the fishing the counts measured
  ([\#709](https://github.com/chrischizinski/tidycreel/issues/709)). A
  catch total multiplies counted effort by an interview rate; the
  estimators already refuse a stratum with effort and no rate, but
  nothing looked within a stratum, so morning-only interviews on a lake
  with an evening bite passed every check. Its plan layer, given the
  interview `periods` and the `fishing_hours`, marks the parts of the
  fishing day no clerk could interview in – a gap no weighting repairs.
  Its data layer compares the counted anglers in each block with the
  hours interviewed trips fished there, and gives the share of counted
  effort in blocks with no interviewed fishing. A block it cannot judge
  (no count, or interviews without clock times) is reported as unknown,
  never as covered. It is a report only: no estimate changes.
  Instantaneous designs only.

- Every refusal raised by tidycreel’s own checks now carries the
  condition class `creel_error`
  ([\#511](https://github.com/chrischizinski/tidycreel/issues/511)), as
  every warning carries `creel_warning`, so
  `tryCatch(..., creel_error = ...)` catches them all; 613 of those
  aborts had no class at all. Specific classes
  (`creel_error_single_psu`, …) are unchanged and still come first. No
  message or behaviour changes. Argument checks delegated to other
  packages (`checkmate`,
  [`match.arg()`](https://rdrr.io/r/base/match.arg.html), `rlang`, a
  missing suggested package, a column `tidyselect` cannot find) still
  raise those packages’ errors
  ([\#701](https://github.com/chrischizinski/tidycreel/issues/701)).

- Every estimate now records, in `x$ci_df`, the degrees of freedom of
  the reference distribution each row’s confidence interval was built
  on: a finite value for a t interval, `Inf` for a normal one (and for
  the aerial GLMM’s bootstrap path, whose percentile interval has no df
  but whose SE is asymptotic), `NA` where the interval is not built from
  the standard error (Schnabel’s Poisson bounds) or the row has no
  interval at all. No interval or printed output changes. It is
  groundwork for summing or differencing estimates from independent
  surveys, which needs each part’s df
  ([\#585](https://github.com/chrischizinski/tidycreel/issues/585)). The
  rules themselves differ by estimator and are under review in
  [\#705](https://github.com/chrischizinski/tidycreel/issues/705).

- Every estimate now records, in `x$provenance`, which shared estimated
  components entered it: the party-size estimate that expanded its
  counts and the aerial calibration (visibility correction, angler
  ratio) that divided them. Each is `NULL` when none entered, or
  fingerprints of the estimate’s value and standard error when one did;
  the visibility correction and angler ratio are fingerprinted
  separately, so sharing either one is visible. A party size whose
  identity cannot be read is `NA`, never `NULL`.
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  and
  [`prep_counts_boat_party()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_boat_party.md)
  write the party-size fingerprint to a new `expansion_id` count column.
  Counts derived without it still attach, and record the party size as
  unknown (`NA`), never as “none”. No estimate, interval or printed
  output changes. It is groundwork for summing or differencing estimates
  from independent surveys, which must refuse parts that share one of
  these estimates
  ([\#585](https://github.com/chrischizinski/tidycreel/issues/585)).

- `creel_design(interview_sampled = )` declares interview days drawn
  separately from count days
  ([\#628](https://github.com/chrischizinski/tidycreel/issues/628)), as
  in aerial-access surveys that fly on some days and interview on
  others. Name a logical calendar column marking the interview days:
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  checks interviews against those days instead of the count days, so an
  interview on a day with no count is accepted and one on an unmarked
  day is still refused. Counts and the estimators are unchanged: total
  catch is each stratum’s effort times its catch rate, and the rate uses
  no day counts, so the two need only share strata. Not for bus-route or
  ice designs, whose interviews are the effort data.

- Bus-route and ice designs can now report effort and catch, harvest and
  release totals for a stratum or the season (`target = "stratum_total"`
  or `"period_total"`), not only for the days worked
  ([\#591](https://github.com/chrischizinski/tidycreel/issues/591)).
  Give the calendar a logical column marking every day that was worked
  and pass it as `creel_design(sampled = )`. Each stratum’s
  Horvitz-Thompson total over the worked days is then scaled by its
  calendar days over its worked days, with the with-replacement
  between-day variance. Mark days on which nobody was out as worked too.
  The interviews cannot show them, and counting only the days with
  interviews would inflate the season total, which is why the expanded
  targets stop without this column. An interview dated on a day marked
  as not worked stops
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md).
  With the column present the sampled-day total also counts the empty
  days as zero days, which widens its SE; without it nothing changes.
  Species totals are now labelled with the target they used.

  `p_period` is the probability that the period worked within a day
  (morning or afternoon) was the one covered, as the bus-route vignettes
  say; the ice vignette had described it as the chance that a day was
  sampled, and now does not. If you encoded day selection in `p_period`,
  your sampled-day totals were already season totals under the wrong
  label. Do not also pass `sampled =`, or the days are expanded twice.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  take `rate_groups =`, a table that pools catch rates more coarsely
  than effort
  ([\#389](https://github.com/chrischizinski/tidycreel/issues/389)). Its
  keys are every stratum column and, optionally, `angler_type`; one more
  column names each cell’s rate group. Each effort cell is multiplied by
  the rate from every trip in its group: bank anglers pooled over a
  season block while boat rates stay monthly, for example. Before, a
  stratum with too few trips for its own rate could only be dropped, or
  the agency built E x R by hand outside the package. The variance
  treats a group’s rate as one estimate shared by its cells ((E1 + E2)^2
  Var(R), not E1^2 Var(R) + E2^2 Var(R)), counts its interviews once,
  and keeps the covariance of cells counted on the same days (bank and
  boat on one drive, paired at shared count times). With one group per
  stratum the result equals the standard total exactly. Every effort
  cell and interview must fall in a group, every row must match a cell,
  and each group must have at least 10 trips; anything else stops. The
  result’s `rate_groups` element shows the map and each group’s rate, SE
  and `n`. Standard count designs only for now: bus-route, ice, aerial,
  camera and sectioned designs stop
  ([\#586](https://github.com/chrischizinski/tidycreel/issues/586)).
  `by = species` works too: each species gets its own rate per group,
  from every trip in the group with the species’ count zero-filled, so a
  species no one in a group caught has a known rate of 0 there. With one
  group per stratum the species totals equal the standard ones exactly.

- `creel_schema(value_maps =)` now accepts `angler_type`, as a
  free-label column like `angler_method` and `species_sought`
  ([\#563](https://github.com/chrischizinski/tidycreel/issues/563)). A
  sheet that codes angler type
  (`c("1" = "bank", "2" = "boat", "3" = "ice")`) can declare its codes
  instead of recoding by hand, and tidycreel.connect refuses a code the
  map does not declare rather than passing it through. Any label is
  accepted, so ice, pier or kayak anglers can be mapped. Because
  [`mean_party_size()`](https://chrischizinski.com/tidycreel/dev/reference/mean_party_size.md)
  looks for `"boat"` and `derive_angler_count(by_type = TRUE)` writes
  `"bank"` and `"boat"`, a target that differs from those only in case
  or spacing (`"Boat"`, `"BANK "`) is accepted with a message suggesting
  the exact label.

- `derive_angler_count(by_type = TRUE)` returns bank and boat counts as
  separate rows with an `angler_type` column, ready for
  `add_counts(unit_cols = c(..., "angler_type"))` and
  `estimate_effort(by = angler_type)`
  ([\#562](https://github.com/chrischizinski/tidycreel/issues/562)).
  Before, getting bank and boat effort from one count meant calling
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  twice with one column zeroed each time and binding the halves, and a
  bind that left out the `expansion_*` columns silently dropped the
  party-size term from the boat effort standard error. Every row now
  carries those columns: a bank row’s `expansion_basis` is 0, so the
  party-size error is charged to boat effort only. Both boat forms are
  labelled `"boat"`. Results equal the two-call construction. A part of
  an estimate whose expanded-boat total is zero (bank rows, or a domain
  with no boats) now gets a party-size term of exactly 0 even when the
  party-size SE is unknown; before, `0 * NA` made its SE `NA` for a
  multiplier it never used.

- New
  [`creel_calendar()`](https://chrischizinski.com/tidycreel/dev/reference/creel_calendar.md)
  builds the season calendar
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  takes
  ([\#559](https://github.com/chrischizinski/tidycreel/issues/559)):
  every day of the season, one row per date, with `month`, `week`,
  `day_type` and `stratum`. Before, each analysis wrote the same
  [`seq()`](https://rdrr.io/r/base/seq.html), weekday/weekend and month
  x day-type code by hand, and a missed unsampled day or a doubled date
  gave plausible wrong totals with no error. Strata are built from any
  of `"season_block"`, `"month"`, `"week"` (week of the season, starting
  after the weekend) and `"day_type"`. `holidays` (dates) become weekend
  days of their stratum; `special_periods` (the table
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  takes) become strata of their own, not split by month. Holidays and
  special periods outside the season are refused, not dropped. Holidays
  are dates, not rules: no agency’s holiday conventions are built in.

- [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  gains `missing_trip_status = c("refuse", "exclude")`
  ([\#561](https://github.com/chrischizinski/tidycreel/issues/561)). An
  interview with no trip status fits neither the complete- nor the
  incomplete-trip estimator, and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  refused the whole table, so the rows were filtered and counted by
  hand. The default still refuses, now naming the way through;
  `"exclude"` sets those interviews aside with a message, keeps them in
  `design$excluded_interviews`, and drops their rows from later
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  and
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)
  data. Bus-route and ice designs stop, as for refusals.

- New
  [`summarize_rws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_rws_rates.md):
  released-while-sought rates, completing the trio with
  [`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md)
  and
  [`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md)
  ([\#558](https://github.com/chrischizinski/tidycreel/issues/558)). It
  reads released rows exactly as
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  does, and uses the same interviews and exclusions as CWS and HWS, so
  where `caught` is inferred as harvested + released, RWS = CWS - HWS.
  The three now share one implementation, so a fix to one reaches all
  three.

- New
  [`prep_interview_totals()`](https://chrischizinski.com/tidycreel/dev/reference/prep_interview_totals.md)
  adds each interview’s `catch_total`, `harvest_total` and
  `release_total` from a long catch table (one row per interview,
  species and fate), so
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  and
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  can be fed from the same records instead of a hand-written aggregation
  ([\#560](https://github.com/chrischizinski/tidycreel/issues/560)). It
  applies the
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  model per species-interview pair (a pair’s own `caught` row, otherwise
  harvested + released), and its `absent` argument has no default: the
  user states whether an interview with no catch rows caught nothing
  (`"zero"`) or went unrecorded (`"unknown"`, giving `NA`).

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  gains `missing_count = c("keep", "exclude")`
  ([\#561](https://github.com/chrischizinski/tidycreel/issues/561)). An
  `NA` count – often a placeholder row for a scheduled count that was
  not made – used to be named only by an unrelated “repeated sampling
  unit” warning. It is still kept by default (an unknown count is not a
  deleted row, as for camera designs,
  [\#215](https://github.com/chrischizinski/tidycreel/issues/215)), and
  the effort estimate is still `NA`, but a warning
  (`creel_warning_na_counts`) now names the rows and the remedy.
  `missing_count = "exclude"` drops them with a message and keeps them
  in `design$excluded_counts`.

- [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  takes bus-route site weights as `wait_time` and `circuit_time`
  ([\#539](https://github.com/chrischizinski/tidycreel/issues/539)), the
  published bus-route estimator (Robson & Jones 1989; Pollock et
  al. 1994, eq. 15.10). On a bus route the crew visits every site on
  each pass, so a site’s weight is the share of the circuit spent
  waiting there: wait / circuit time, travel included. These shares add
  up to less than 1 whenever the route has travel time, and `p_site` had
  to add up to

  1.  The published weights were therefore refused, and wait shares
      rescaled to add up to 1 gave every total multiplied by (total wait
      / circuit time), with no warning. On Pollock et al.’s Table 15.16
      route that is 0.54 of the published effort. `p_site`, a
      site-selection probability, still adds up to 1 and is unchanged.
      The test suite now reproduces Pollock et al.’s bus-route effort
      and catch (Tables 15.16 and 15.17). The bus-route How-to page and
      [`?creel_design`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
      no longer call wait time over circuit time “incorrect”.

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  gains `zip_code_col`
  ([\#531](https://github.com/chrischizinski/tidycreel/issues/531)),
  naming the source column that holds the angler’s ZIP code. Every other
  column an interview summary reads already had a schema field; without
  this one a loader such as tidycreel.connect could carry a ZIP column
  only when the source already called it `zip_code`. tidycreel does not
  read the field itself: a loader carries the column as `zip_code`, the
  default `zip_col` of
  [`summarize_by_zip()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_zip.md)
  and
  [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md).
  It is optional, prints under the interviews table, and is the last
  argument, so no positional call changes meaning.

- `creel_schema(value_maps =)` accepts `angler_method` and
  `species_sought`
  ([\#532](https://github.com/chrischizinski/tidycreel/issues/532)). An
  agency that codes method or target species as numbers can now declare
  what the codes mean, instead of
  [`summarize_by_method()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_method.md)
  and
  [`summarize_by_species_sought()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_species_sought.md)
  reporting `"1"` and `"2"`, or a hand recode that silently folds an
  undeclared code into a guessed label. Neither column has a canonical
  vocabulary, since methods and species are the agency’s own: the map
  translates codes to any non-empty label, and its labels are that
  column’s vocabulary. Duplicate source codes are still refused, as
  before.
  [`creel_vocabulary()`](https://chrischizinski.com/tidycreel/dev/reference/creel_vocabulary.md)
  is unchanged.

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  now takes `target = "stratum_total"` or `"period_total"` on aerial
  designs
  ([\#519](https://github.com/chrischizinski/tidycreel/issues/519)), as
  the catch, harvest and release totals already did. Total effort for a
  stratum is the number of calendar days times the mean daily effort
  (Smucker et al. 2010), and the shared visibility and angler-to-people
  ratios enter once, at the total, so their uncertainty is not divided
  across strata. Effort, its standard error and every total match that
  formula computed by hand. While this was checked, the development
  version refused aerial expansion in the totals too
  ([\#518](https://github.com/chrischizinski/tidycreel/issues/518));
  that refusal was never released and is gone.

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  now takes `target = "stratum_total"` or `"period_total"` on sectioned
  designs
  ([\#520](https://github.com/chrischizinski/tidycreel/issues/520)). The
  refusal dated from before the sectioned path carried the target
  ([\#231](https://github.com/chrischizinski/tidycreel/issues/231)), and
  the three totals already expanded sectioned effort through the same
  per-section helper, so effort and totals disagreed. Expanded section
  and lake totals, and their standard errors, match the stratified
  expansion computed by hand from the raw counts.

- Every warning now has a class
  ([\#496](https://github.com/chrischizinski/tidycreel/issues/496)), so
  one warning can be handled for one call with
  [`withCallingHandlers()`](https://rdrr.io/r/base/conditions.html)
  instead of hiding all of them with
  [`suppressWarnings()`](https://rdrr.io/r/base/warning.html), which
  also hides the warnings that mean an estimate may be wrong. Each
  warning carries `creel_warning_<fact>` and the parent `creel_warning`;
  a fact raised in several places has one class.
  [`?creel_warnings`](https://chrischizinski.com/tidycreel/dev/reference/creel_warnings.md)
  lists all 78 (65 warnings and 13 tier-3 messages), each with its tier
  (below). No message changed. Before, 12 of 107 warnings had a class.
  `creel_warn_two_phase_rescale` and `creel_warn_tost_degenerate` gain
  the `creel_warning_` form and keep their old names.

- New
  [`get_warnings()`](https://chrischizinski.com/tidycreel/dev/reference/get_warnings.md)
  reads back the warnings a design or an estimate was built with
  ([\#496](https://github.com/chrischizinski/tidycreel/issues/496)).
  Every tidycreel warning is now also recorded on the object its call
  returns: an estimate keeps those raised while it was computed,
  including a rate’s when a total computes it internally, and a design
  keeps those from
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md),
  each `add_*()` step and
  [`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md).
  A warning muffled with
  [`withCallingHandlers()`](https://rdrr.io/r/base/conditions.html) is
  still recorded. Each row has the warning’s class, its tier (1: the
  estimate may be wrong; 2: data quality or precision; 3: information),
  the function that raised it and the message. Other results (length and
  age distributions, summaries) do not keep a record yet.

- The survey-type articles were checked against what the package reports
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480),
  How-to section). None computed a wrong number; several described their
  numbers wrongly:

  - [`vignette("bus-route-surveys")`](https://chrischizinski.com/tidycreel/dev/articles/bus-route-surveys.md)
    presented its example as Malvestuto (1996) Box 20.6 and its total as
    a published result. Box 20.6 has no bus-route example; the page now
    says which figure is published (site C’s 287.5) and which are
    constructed.
  - The bus-route, ice and aerial pages called party-hours
    “angler-hours”. `example_ice_interviews` and
    `example_aerial_interviews` gain an `n_anglers` party-size column
    (existing columns unchanged), and the pages pass it, so effort and
    rates are in angler-hours. On the aerial page the total catch is now
    1838.4 fish, not 3507.6 in an unknown unit.
    [`vignette("aerial-glmm")`](https://chrischizinski.com/tidycreel/dev/articles/aerial-glmm.md)
    still leaves party size out, on purpose, to show the warning.
  - [`vignette("aerial-surveys")`](https://chrischizinski.com/tidycreel/dev/articles/aerial-surveys.md)
    said aerial effort uses the mean trip duration from interviews. It
    does not: effort comes from the counts alone. The estimator formula
    now includes the angler ratio.
  - [`vignette("aerial-glmm")`](https://chrischizinski.com/tidycreel/dev/articles/aerial-glmm.md)
    described the integration window and scaling wrongly; it now matches
    the code. Its convergence warning is explained and open as
    [\#492](https://github.com/chrischizinski/tidycreel/issues/492).
  - [`suppressWarnings()`](https://rdrr.io/r/base/warning.html) was
    removed from the camera and aerial pages: it hid warnings the text
    explained, or nothing at all.
  - Every page now ends with `as_tibble()` and a plot, and all five are
    checked by `just vignette-warnings`.

- A new pkgdown group, “Reference”
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480),
  Reference section, part 1), holds the glossary, the bus-route
  equations, the survey package side-by-side and the API conventions
  article; “Package Conventions” is folded into it. None computed a
  wrong number; several described the package wrongly:

  - [`vignette("survey-tidycreel")`](https://chrischizinski.com/tidycreel/dev/articles/survey-tidycreel.md)
    said each tidycreel estimate “matches” the raw survey call. Run
    today, effort matched but tidycreel reported SE 13.2 where
    [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html)
    with an FPC gave 0, the rate was per angler-hour (0.97) where the
    raw call was per party-hour (2.29), and the total was built stratum
    by stratum where the page showed one product. It also said
    replicate-weight designs were out of scope. The page now uses the
    season data and reproduces effort, rate and total exactly, explains
    the missing FPC
    ([\#505](https://github.com/chrischizinski/tidycreel/issues/505)),
    and notes that
    [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)
    returns the sampled-day design with weights 1.
  - [`vignette("glossary")`](https://chrischizinski.com/tidycreel/dev/articles/glossary.md)
    said
    [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
    never multiplies a count by its period, called totals “season-scale”
    although the default `target` is the sampled days, and listed
    [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
    as an extrapolation. New entries: party-hours, ratio of means and
    mean of ratios, `target`, and the three states of a standard-error
    component.
  - The API conventions article said an absent standard-error component
    means “does not apply”. It also covers a quantity supplied without
    its own SE, which `se` then treats as fixed, as
    [`vignette("refusals-and-na")`](https://chrischizinski.com/tidycreel/dev/articles/refusals-and-na.md)
    already said.
  - Neither covered the aerial GLMM bootstrap, whose `se` already
    contains the visibility and angler-ratio parts without listing them;
    the glossary, the API conventions and
    [`vignette("refusals-and-na")`](https://chrischizinski.com/tidycreel/dev/articles/refusals-and-na.md)
    now say so.
  - [`vignette("survey-tidycreel")`](https://chrischizinski.com/tidycreel/dev/articles/survey-tidycreel.md)
    gave every tidycreel interval as a $`t`$ on the design’s degrees of
    freedom. That holds for effort and total catch;
    [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
    uses the normal interval.

- The four former “Reporting & Planning” vignettes are checked the same
  way ([\#480](https://github.com/chrischizinski/tidycreel/issues/480),
  How-to: Tasks, part 2), and the ten task pages now form one “How-to:
  Tasks” group on the website. Every vignette that runs code is now in
  `scripts/check-vignette-warnings.R`.

  - [`vignette("survey-scheduling")`](https://chrischizinski.com/tidycreel/dev/articles/survey-scheduling.md)
    attributed three count-time strategies, including fixed times, to
    Pollock et al. (1994). The book gives random and systematic random
    times; fixed times are the error Hoenig et al. (1993) warn against,
    and the page now says so. It also said clustered count times bias
    the estimate (they cost coverage, not bias), described
    [`generate_bus_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_bus_schedule.md)’s
    `inclusion_prob` as a season-long probability, and gave an unsourced
    table of sampling rates.
  - [`vignette("unextrapolated-summaries")`](https://chrischizinski.com/tidycreel/dev/articles/unextrapolated-summaries.md)
    had the weighting backwards: a day with more interviews counts for
    more, not the same.
  - [`vignette("visualisation")`](https://chrischizinski.com/tidycreel/dev/articles/visualisation.md)
    titled an all-species catch rate “Walleye”.
  - `example_counts` now goes through
    [`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md)
    on these pages too, and no chunk hides warnings with
    `warning = FALSE`.

- The six former “Estimation” vignettes are checked against the code and
  their sources
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480),
  How-to: Tasks, part 1), and now run without unexplained warnings. Two
  showed wrong numbers:

  - [`vignette("temporal-extrapolation")`](https://chrischizinski.com/tidycreel/dev/articles/temporal-extrapolation.md),
    now “Season, Monthly and Annual Totals”, built its designs from the
    sampled days only and used the default `target`, so every “season
    total” was the total over the sampled days. It now uses the full
    calendar and `target = "period_total"`, and gets monthly totals that
    add up to the season from one design stratified by month.
  - [`vignette("section-estimation")`](https://chrischizinski.com/tidycreel/dev/articles/section-estimation.md)
    said shared-calendar covariance between sections is negative and
    narrows the lake-total SE. It is positive and widens it: on the
    page’s data 39.4 with the covariance, 24.4 without.
  - [`vignette("incomplete-trips")`](https://chrischizinski.com/tidycreel/dev/articles/incomplete-trips.md),
    now “Incomplete-Trip Interviews”, is rewritten. It attributed a “10%
    complete trips” rule and a ban on pooling to Pollock et al. (1994),
    which contains neither, showed invented output, and had calls that
    cannot run (`truncate_at = 0`, `catch =` in
    [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)).
    It now executes every example and separates what the sources say
    from the package’s own checks.
  - `interview-estimation`, `section-estimation` and
    `progressive-count-surveys` passed daily angler-hours to
    [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
    as instantaneous counts
    ([\#478](https://github.com/chrischizinski/tidycreel/issues/478));
    they now use
    [`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md).
    Citations that could not be found (Rasmussen 1994; Su & Liu 2025
    “Flexible creel survey estimators”) are removed, and
    `mark-recapture` credits its exploitation estimator to Newman et
    al. (1997).

- [`vignette("bus-route-equations")`](https://chrischizinski.com/tidycreel/dev/articles/bus-route-equations.md)
  is rewritten against the code and its sources
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480),
  Reference section, part 2). It computed no number but described the
  package wrongly:

  - It presented a four-site design with E = 847.5 as Malvestuto (1996)
    Box 20.6, which has no bus-route example; 847.5 is the package’s own
    fixture
    ([\#202](https://github.com/chrischizinski/tidycreel/issues/202)).
  - It cited Jones & Pollock (2012, p. 912) for
    `pi_i = p_site * p_period`, which the chapter does not give, and its
    Eq. 19.4/19.5 as bus-route estimators. They are the general
    Horvitz-Thompson totals. The bus-route estimator is Robson &
    Jones (1989) and Pollock et al. (1994, eq. 15.10).
  - Its variance section described `svydesign(ids = ~1)` and a test file
    that does not exist; the PSU has been the sampled day since
    [\#198](https://github.com/chrischizinski/tidycreel/issues/198).
  - Its incomplete-trip formula omitted the party-size weight
    ([\#513](https://github.com/chrischizinski/tidycreel/issues/513)).
    It said “angler-hours” where the unit is party-hours without
    `n_anglers`, did not say the totals cover the sampled days only
    ([\#520](https://github.com/chrischizinski/tidycreel/issues/520)),
    and cited code by line numbers that had moved.

  The page now gives each formula with its source and function, and runs
  Pollock et al.’s Tables 15.15-15.17 through
  `creel_design(wait_time, circuit_time)`, reproducing 24,816 min and
  228 fish per day. The bus-route How-to page’s example now uses wait
  and circuit times. It shows that rescaling its waits to add up to 1
  would halve the total (847.5 instead of 1,695), because half its
  circuit is travel.

- The statistical articles were checked against the code and their
  sources
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480),
  Explanation section, part 1). None computed a wrong number; several
  gave formulas, reasons or citations that were wrong:

  - [`vignette("effort-pipeline")`](https://chrischizinski.com/tidycreel/dev/articles/effort-pipeline.md)
    gave two within-day variance formulas as “equivalent”; they agree
    only when every day is sampled, and the package uses the one that
    matches Cochran (1977, ch. 10) and Pope et al.’s Chapter 17. It said
    the between-day term has no finite-population correction; on season
    totals it does. Its examples now sample part of the season, so the
    expansion they explain is not 1. A rule of thumb about
    `se_within / se` with no source is replaced by the cost-based
    optimum, and `se_within = 0` with one count per day is explained as
    “not estimated”, not “no within-day variation”
    ([\#504](https://github.com/chrischizinski/tidycreel/issues/504)
    proposes `NA`). The page and
    [`vignette("tidycreel")`](https://chrischizinski.com/tidycreel/dev/articles/tidycreel.md)
    now say that with one count per day the SE is too small when a large
    share of the days is sampled: the finite-population correction also
    removes the within-day randomness it should not. The estimator is
    unchanged here; the fix is open as
    [\#505](https://github.com/chrischizinski/tidycreel/issues/505).
  - `vignette("flexible-count-estimation")` is merged into
    [`vignette("effort-pipeline")`](https://chrischizinski.com/tidycreel/dev/articles/effort-pipeline.md);
    its old address redirects there. Its unit section said instantaneous
    counts give “angler-days” and are never multiplied by hours, which
    is no longer true.
  - [`vignette("catch-pipeline")`](https://chrischizinski.com/tidycreel/dev/articles/catch-pipeline.md)
    said ratio-of-means is chosen for instantaneous-count surveys; the
    choice follows the interview type (access or roving), for the
    length-biased-sampling reason in Pollock et al. (1997). It showed
    the total as one effort times one rate with the two-term delta
    method; the package sums stratum products and uses Goodman’s (1960)
    unbiased variance. Zero covariance between effort and rate is now
    stated as an assumption.
  - [`vignette("replicate-designs")`](https://chrischizinski.com/tidycreel/dev/articles/replicate-designs.md)
    said Taylor linearization can handle one sampled day in a stratum;
    it refuses, as the other two do
    ([\#503](https://github.com/chrischizinski/tidycreel/issues/503)).
  - A “Rasmussen (1994)” that could not be found, a Su and Liu (2025)
    citation with the wrong title and journal, and an unrelated alewife
    paper were removed from the reference lists.
  - The pkgdown group “Statistical Methods” is now “Explanation”, and
    all three pages are checked by `just vignette-warnings`.

- Three new Explanation pages
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480),
  Explanation section, part 2), each expanding a rule the API
  conventions article states in a line:

  - [`vignette("estimator-choice")`](https://chrischizinski.com/tidycreel/dev/articles/estimator-choice.md):
    which estimator runs for effort, rate and total, decided by the
    survey type and the interview type, and how to read which one ran
    from `method` and `estimator`.
  - [`vignette("unit-rules")`](https://chrischizinski.com/tidycreel/dev/articles/unit-rules.md):
    units are derived where the package did the multiplication,
    otherwise `NA`. On the season data, the same interviews give a total
    of 674 fish with party size and 1,134 (unit `NA`, with a warning)
    without it.
  - [`vignette("refusals-and-na")`](https://chrischizinski.com/tidycreel/dev/articles/refusals-and-na.md):
    zero, `NA` and refusal; the three states of a standard-error
    component (absent, `NA`, 0); and the kinds of refusal.

- New How-to page,
  [`vignette("instantaneous-counts")`](https://chrischizinski.com/tidycreel/dev/articles/instantaneous-counts.md)
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480)), for
  the most common design: instantaneous counts with access or roving
  interviews. The same season’s counts give effort once; the access
  interviews then give a ratio-of-means rate from complete trips, and
  the roving interviews a mean-of-ratios rate from trips still in
  progress, selected by `interview_type = "roving"`. The page explains
  the one warning it shows, the truncation of trips under half an hour.
  The pkgdown “Survey Types” group is now “How-to: Survey Designs” and
  opens with this page.

- New dataset `example_roving_interviews`: 212 roving interviews on the
  sampled days of `example_season_calendar`, simulated with a known
  catch rate of 0.22 fish per angler-hour. Each party’s catch is its
  catch so far.
  [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  could not supply this when the dataset was made: it gave an incomplete
  trip the whole trip’s catch over the hours fished so far, which
  inflated a roving rate
  ([\#494](https://github.com/chrischizinski/tidycreel/issues/494),
  fixed since).

- [`vignette("tidycreel")`](https://chrischizinski.com/tidycreel/dev/articles/tidycreel.md)
  is now a tutorial that analyses one complete season
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480)):
  design, counts, effort, interviews, catch rates, totals, results as
  data and a plot. It runs on three new datasets,
  `example_season_calendar`, `example_season_counts` and
  `example_season_interviews`: a 120-day season with 36 sampled days,
  raw instantaneous counts with the period each one represents, and 231
  party interviews. The old 14-day example sampled every day, so it
  could not show the step from sampled days to a season total. The
  tutorial teaches that step explicitly:
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  and the totals default to `target = "sampled_days"`, the total over
  the days counted, and the season total needs
  `target = "period_total"`. A new check, `just vignette-warnings`,
  fails when a checked vignette raises a warning its text does not
  explain.

- [`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md)
  and
  [`prep_counts_boat_party()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_boat_party.md)
  gain a `section` argument
  ([\#478](https://github.com/chrischizinski/tidycreel/issues/478)).
  Both kept the strata columns and dropped every other one, so effort
  recorded per section had no way in as effort: on a sectioned design
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  saw several rows per day with nothing to tell them apart and refused
  them, and the raw-count route that remained warned that no period
  length was given. The section column is now carried under its own
  name, and the estimates equal the raw-count route’s, without the
  warning. The `example_sections_counts` and
  `example_sections_interviews` examples use it.

- Estimates convert to data
  ([\#476](https://github.com/chrischizinski/tidycreel/issues/476)).
  [`tibble::as_tibble()`](https://tibble.tidyverse.org/reference/as_tibble.html)
  and [`as.data.frame()`](https://rdrr.io/r/base/as.data.frame.html) now
  work on a `creel_estimates` result, which before errored with “cannot
  coerce class”. The table has one row per estimate, with the result’s
  `method`, `variance_method`, `conf_level`, `unit` and, where they
  apply, `estimator` and `effort_target` as columns, so the metadata
  stays with every row through
  [`filter()`](https://rdrr.io/r/stats/filter.html), `bind_rows()` and
  joins. A field that does not apply gives no column, so an `NA` there
  always means unknown. `metadata = FALSE` returns the estimates table
  alone. A grouping column with the same name as a metadata column is an
  error rather than being overwritten.

- [`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md)
  no longer requires `effort_type`
  ([\#476](https://github.com/chrischizinski/tidycreel/issues/476)). It
  is a label no estimator reads; when omitted the output’s `effort_type`
  is `NA` (not stated). Data that are already effort per sampled day,
  such as `example_counts`, can now be marked as effort without
  inventing a label, so the estimators expand them as they stand instead
  of treating them as instantaneous counts and warning that no period
  length was given. The README Quick Start and Getting Started use this
  route and run without warnings; the estimates are unchanged.

- Count designs no longer trigger survey’s “No weights or probabilities
  supplied, assuming equal probability” warning
  ([\#476](https://github.com/chrischizinski/tidycreel/issues/476)). The
  unit weights were always the intended design and are now stated;
  estimates are unchanged.

- [`write_design()`](https://chrischizinski.com/tidycreel/dev/reference/write_design.md)
  and
  [`read_design()`](https://chrischizinski.com/tidycreel/dev/reference/read_design.md)
  save a creel design and rebuild it later or elsewhere
  ([\#438](https://github.com/chrischizinski/tidycreel/issues/438), part
  1). The bundle is a recipe, not a snapshot:
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md),
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md),
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  now record the arguments they were given and the table as given, and
  [`read_design()`](https://chrischizinski.com/tidycreel/dev/reference/read_design.md)
  runs those steps again with the installed tidycreel, so a design saved
  before a fix is rebuilt with the fix
  ([`saveRDS()`](https://rdrr.io/r/base/readRDS.html) would keep the old
  numbers). A bundle is a folder, or a `.zip` file (needs the zip
  package), holding a YAML manifest and one CSV per table, with a
  checksum and column types (dates, date-times with their zone, factor
  levels) for each. `include_data = FALSE` writes the design only;
  supply the tables to
  [`read_design()`](https://chrischizinski.com/tidycreel/dev/reference/read_design.md).
  The calendar is the record of the days surveyed; a schedule is never
  drawn again from its seed. Refused rather than written: a design
  changed by hand after it was built (the edit would be lost), a design
  built by an earlier version (no steps). Every survey type is carried:
  bus-route and ice designs write their `sampling_frame` as a further
  table of the design step, kept even with `include_data = FALSE`
  ([\#438](https://github.com/chrischizinski/tidycreel/issues/438), part
  2b), and record their frame settings as resolved (`site`, `p_site`,
  `circuit` and `p_period` for bus-route; `p_site`, `p_period` and
  `effort_type` for ice). An ice design whose `site` selector chose
  different columns in the calendar and the frame (e.g. `site = 3`) is
  refused. Catch, lengths and ages
  ([`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md),
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)),
  camera and aerial designs, and counts from
  [`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md)
  are carried
  ([\#438](https://github.com/chrischizinski/tidycreel/issues/438), part
  2a); the last keep their mark as daily effort, which a CSV alone would
  drop. Written with `include_data = FALSE`, their tables are given back
  to
  [`read_design()`](https://chrischizinski.com/tidycreel/dev/reference/read_design.md)
  as `catch =`, `lengths =` and `ages =`. Row names of a table are not
  carried. A table edited after writing fails its checksum; a newer
  format version or an unknown manifest field is refused. yaml is a new
  dependency. Whole-valued arguments such as `p_period = 1` keep their
  type in the manifest, and a relative `.zip` path works
  ([\#459](https://github.com/chrischizinski/tidycreel/issues/459)).

- On a night design,
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  accepts `interview_time` without `trip_start`, and together with
  `trip_duration`. The interview time is required there to place each
  interview on its night, but the trip-metadata check still demanded
  `trip_start` beside it and refused it next to a recorded duration, so
  a night survey that records effort directly (start to interview,
  unless the angler reports a break) could not attach its interviews. A
  recorded duration is used as given. Day designs are unchanged.

- Night creels, mapping side
  ([\#407](https://github.com/chrischizinski/tidycreel/issues/407), part
  2 of 2). A calendar whose survey day does not start at midnight (a
  `generate_schedule(day_start = )` schedule, or
  `creel_design(day_start = )` on a hand-built calendar) now makes a
  **night design** instead of being refused.
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  take each record’s calendar date and clock time (`count_time_col` as
  `"HH:MM"` or POSIXct; `interview_time`) and move a record timed before
  `day_start` to the night that began the date before: a 00:45 count on
  Apr 4 belongs to the night of Apr 3. Its PSU, stratum, within-day
  group and shift are then the night’s, which is what the estimators
  already key on. The calendar date is kept (`calendar_date` on
  interviews, `design$count_calendar_dates` for counts). Night designs
  need a time zone: `creel_design(tz = )`, else
  `options(tidycreel.tz = )`, else an error; never the computer’s own
  zone. A night’s shift length is its real elapsed time, so on the night
  daylight saving ends a 19:30-06:00 shift is 11.5 h, not its 10.5 h
  clock length, and `period_length_col` is checked against that. Refused
  rather than guessed: a night record with no clock time; a POSIXct time
  on a different date, or in a different zone, from its record; a record
  that maps to a night or shift the schedule did not work (typically one
  already dated by its night, which the mapping moves a day too far);
  `night_date = "end"`; and night designs other than
  `survey_type = "instantaneous"`. A night creel that is not declared,
  with no `day_start` and no shift times on its calendar, cannot be
  detected and is read as a day design; the
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  docs say so.

- Night creels, schedule side
  ([\#407](https://github.com/chrischizinski/tidycreel/issues/407), part
  1 of 2).
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  gains `day_start`, the clock time a survey day begins. With
  `day_start = "12:00"`, shifts that cross midnight are one survey day
  dated by the evening they start: a single 19:30-06:00 shift, or a
  split night of 19:30-00:30 and 00:30-06:00. Before this, any shift
  crossing midnight was refused. The default `"00:00"` leaves day
  schedules unchanged (no new column). A night schedule must also name
  its `weekend_days`, because a Friday night is dated Friday and
  agencies differ on which nights are the weekend.
  [`attach_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/attach_count_times.md)
  draws count instants across midnight inside each night shift, and
  never into the next survey day. `daylight_shifts(night = TRUE)` gives
  sunset-to-sunrise shifts split at `cutoffs` such as `"00:30"`. Their
  `hours` are real elapsed time, so a night spanning a daylight-saving
  change is an hour longer or shorter than its clock length.
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  keeps them as `shift_hours`, and
  [`write_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/write_schedule.md)
  /
  [`read_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/read_schedule.md)
  keep `day_start` and `shift_hours`. Matching counts and interviews to
  night survey days is part 2, above.

- [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  can draw which shift is worked on each sampled day
  ([\#385](https://github.com/chrischizinski/tidycreel/issues/385)).
  `periods_per_day` sets how many of the `n_periods` are worked
  (default: all, as before), and `period_allocation` how they are drawn:
  `"balanced"` (default) deals the shifts to each stratum’s days in
  random order so their counts differ by at most one; `"random"` draws
  each day independently. Every row now records `p_period`, the
  probability its period was the one worked that day
  (`periods_per_day / n_periods`, or 1 when every period is worked), so
  the shift can be expanded to the day by the right factor. An optional
  `periods` table of shift times adds `shift_start` and `shift_end`. A
  seed selects the same days as before; the shift draw comes after.
  [`write_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/write_schedule.md)
  /
  [`read_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/read_schedule.md)
  keep all of these, and
  [`read_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/read_schedule.md)
  refuses a worked period with a missing or out-of-range `p_period`. A
  file from before this change (no `p_period` column) is read as
  `p_period = 1` with a warning when every sampled day has the same
  periods, and refused when they differ (the periods were drawn). Shifts
  crossing midnight wait for
  [\#407](https://github.com/chrischizinski/tidycreel/issues/407).

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  gains `p_period`: the probability that the counted period (shift) was
  the one worked on that sampled day, as a number or a column, in (0,
  1\] ([\#368](https://github.com/chrischizinski/tidycreel/issues/368)).
  A common roving design draws one of two shifts per sampled day at p =
  0.5 and counts only inside it. Daily effort is then the mean count ×
  the shift length / `p_period`.

  There was no way to say this before. Passing the real shift length
  gave half the effort with no warning, and the only workaround was to
  pass the length already divided by p. The same factor now reaches the
  within-day variance and the party-size expansion term. `p_period`
  needs `period_length_col`. It is refused on aerial designs (which
  expand by `h_open`) and on bus-route designs (which declare `p_period`
  in
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)),
  and must be constant within a sampled day. The design records the
  probability and prints it.

  **If you used the workaround, change the length back to the real shift
  hours in the same change that adds `p_period`.** A length already
  divided by p, plus `p_period`, applies the probability twice and
  doubles every effort and total.

  Two checks guard against this. A period length over 24 hours with
  `p_period` is refused (`creel_error_p_period_applied_twice`): one
  shift cannot exceed a day. And when the length / `p_period`, averaged
  over sampled days (per section on a sectioned design), passes 24
  hours,
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  warns (`creel_warning_p_period_coverage`). That average estimates the
  total length of the shifts, which cannot exceed a day, so two 7-hour
  shifts entered as 14 (28 hours a day) are caught. It is a warning, not
  an error, because unequal shifts drawn unevenly can pass 24 by chance.

- New
  [`daylight_shifts()`](https://chrischizinski.com/tidycreel/dev/reference/daylight_shifts.md)
  gives each date’s shifts when they are bounded by sunrise and sunset
  ([\#368](https://github.com/chrischizinski/tidycreel/issues/368)): AM
  from sunrise to a clock cutoff (default 13:30) and PM from the cutoff
  to sunset, or more shifts with more cutoffs, in local clock time.
  Sunrise and sunset come from NOAA’s solar equations (about a minute
  from the US Naval Observatory at mid-latitudes), and need latitude,
  longitude and the time zone, because where a clock cutoff falls within
  the day depends on all three, including daylight saving time. `hours`
  is the exact length of each rounded window. A cutoff outside daylight
  on any date, or a date with no sunrise, is an error naming the dates.
  [`day_length()`](https://chrischizinski.com/tidycreel/dev/reference/day_length.md)
  is unchanged (a different model, for simulation).

  `generate_schedule(periods = )` now accepts a table with a `date`
  column – such as
  [`daylight_shifts()`](https://chrischizinski.com/tidycreel/dev/reference/daylight_shifts.md)
  output – so each day’s drawn shift carries that day’s window.
  [`attach_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/attach_count_times.md)
  then draws count times inside it – a shift need not divide evenly by
  `n_windows`: instants are drawn continuously over equal strata and
  rounded down to the minute, so every minute has the same chance – and
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  checks the period length against it. A date-specific table must cover
  every worked date (unsampled days of an `include_all` schedule need
  none). Zones across the date line get their own local day; a sunset at
  or after midnight is refused
  ([\#407](https://github.com/chrischizinski/tidycreel/issues/407)).

- [`attach_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/attach_count_times.md)
  draws new count windows for each sampled day
  ([\#385](https://github.com/chrischizinski/tidycreel/issues/385)).
  Pass `n_windows`, `window_size` and `min_gap` (and optionally
  `strategy` and `seed`) instead of a template, and every day gets its
  own windows, inside that day’s shift when the schedule has shift
  times. Instantaneous count effort assumes the count times are random
  on each sampled day; the same clock times every day sample a
  time-of-day pattern the same way and it never averages out. One call
  replaces splitting the schedule by shift, attaching windows to each
  piece and [`rbind()`](https://rdrr.io/r/base/cbind.html)-ing them
  back.

  `strategy = "systematic"` draws a fresh random start each day (Pollock
  et al. 1994). `strategy = "fixed"` takes clock times from
  `fixed_windows`, which carries `period_id` when the schedule has
  shifts. Passing a `count_times` template still copies the same windows
  to every day, for fixed-time protocols; with shifts, a template window
  outside a day’s shift is now an error. A schedule that draws shifts
  but has no shift times is an error at attach time.

- Count windows from
  [`generate_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/generate_count_times.md)
  and
  [`attach_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/attach_count_times.md)
  are now started anywhere in their stratum, not only where the whole
  window fits
  ([\#432](https://github.com/chrischizinski/tidycreel/issues/432)).
  Crews count at the start of the slot, so the start is the count
  instant, and it was never drawn in the last `window_size` minutes of
  any stratum: with four 30-minute windows in an 8-hour day, two hours
  could never be counted (Pollock et al. 1994, ch. 11, draw over the
  whole period). One crew cannot run two counts at once, so a random day
  whose slots would overlap – including the last slot of one shift and
  the first count of the next shift that day – is redrawn; instants just
  after a stratum boundary are slightly less likely as a result. Dense
  days (slots that nearly fill their strata, where a feasible draw is
  rare by chance) are drawn from the same distribution with a Gibbs
  sampler instead of being refused. Systematic slots never overlap. The
  last slot of a day can end after the span. A template or fixed window
  must now start inside each day’s shift rather than fit inside it, and
  fixed windows that overlap across a day’s shifts are an error. A slot
  past midnight is refused
  ([\#407](https://github.com/chrischizinski/tidycreel/issues/407)).
  Windows for a given seed change.

- [`generate_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/generate_count_times.md)
  no longer stops with an internal error when a window exactly fills its
  stratum (`window_size` equal to the stratum length, `min_gap = 0`),
  checks that `n_windows`, `window_size` and `min_gap` are not negative,
  and no longer requires room for `min_gap` when there is only one
  window
  ([\#385](https://github.com/chrischizinski/tidycreel/issues/385)). Its
  documentation now says what `min_gap` guarantees: a minimum gap with
  `"systematic"`; with `"random"`, only that window and gap fit the
  stratum. Each random count is started uniformly over its stratum
  ([\#432](https://github.com/chrischizinski/tidycreel/issues/432)), so
  neighbours can be closer than `min_gap`; holding back room for the gap
  instead would leave parts of the day no count could reach.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  reads `p_period` from a shift schedule
  ([\#385](https://github.com/chrischizinski/tidycreel/issues/385)).
  When the design calendar is a schedule from
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  or
  [`read_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/read_schedule.md)
  that draws shifts, each counted day’s probability is taken from it, so
  `p_period` no longer has to be passed by hand. A `p_period` argument
  that disagrees with the schedule is an error, and so are counts on a
  day the schedule gives no worked shift.

  When the schedule has shift times, the exact check now runs: the
  period length must equal the total hours of the day’s worked shifts
  (two of three 5-hour shifts worked: 10 hours, at `p_period` = 2/3). A
  length equal to the window / `p_period` is refused
  (`creel_error_p_period_applied_twice`): the probability would be
  applied twice and effort doubled. Any other mismatch is refused as
  `creel_error_period_length_window`, naming the days. A shift that
  crosses midnight is refused until
  [\#407](https://github.com/chrischizinski/tidycreel/issues/407).

- [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  gains `by`, which returns one effort estimate per stratum
  ([\#364](https://github.com/chrischizinski/tidycreel/issues/364)).
  This is the first step towards per-stratum aerial GLMM effort that the
  `estimate_total_*()` functions can use. The step that lets them take
  that effort as input is still open.

  All strata are fitted in **one** model, with the stratum as an
  additive fixed effect, so they share the shape of the diurnal curve
  and differ only in its level. This follows Askey et al. (2018), whose
  preferred structures treat day type additively. Smucker et al. (2010)
  show weekday and weekend curves that differ in shape, so the default
  grouped fit also fits the time x stratum interaction and reports the
  BIC difference in a message. The estimate itself never switches model;
  to fit an interaction, pass it through `formula`.

  Each stratum expands by its own sampled days. The result carries
  `strata_vcov`, the covariance matrix of the stratum estimates. It is
  not diagonal: every stratum shares the fitted coefficients, the
  visibility correction and the angler-to-people ratio. On the package
  fixture, adding the two day-type SEs in quadrature gives 577 for their
  summed total, against 631 from the covariance, so the naive
  combination understates the SE by about 9%.

  A count with a missing value in a `by` column is an unknown stratum,
  not a dropped row: it is its own level in the model and its own `NA`
  row, as in every other grouped estimator
  ([\#317](https://github.com/chrischizinski/tidycreel/issues/317),
  [\#321](https://github.com/chrischizinski/tidycreel/issues/321)).
  Stratum columns keep their source type. The grouped path supports the
  delta method only; `boot = TRUE` with `by` is an error. A supplied
  `formula` must contain every `by` column as a fixed effect; without it
  every stratum would get the same curve, so the call is refused. A `by`
  column with only one observed level (a season flown only on weekdays)
  is left out of the model and still reported as a row.

- [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  gains `release_bin_unit` (`"mm"`, `"cm"`, `"inch"`) and
  `release_bin_width` so binned release lengths recorded as **inch
  groups** (`"12"`, with a count) can be used
  ([\#372](https://github.com/chrischizinski/tidycreel/issues/372)). A
  single-value label is the bin’s lower bound; bins are converted to mm
  before they meet harvest lengths.
  [`summarize_length_freq()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_length_freq.md)
  and
  [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
  now share one parser; a single-value label used to crash both with
  “subscript out of bounds”, and an unparseable label now gets the
  package’s own error.

### Bug fixes

- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md),
  and the totals built on them, exclude interviews with missing effort,
  as their warning says
  ([\#694](https://github.com/chrischizinski/tidycreel/issues/694)). The
  rows were dropped from the data but not from the survey the ratio ran
  on, so one missing value turned the rate into `NA`. A design with
  zero-effort interviews too was already right; harvest rates were never
  affected.

- [`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md)
  and
  [`compare_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/compare_estimates.md)
  compare counts as they were observed, not as scaled by the period
  length
  ([\#732](https://github.com/chrischizinski/tidycreel/issues/732)).
  `add_counts( period_length_col = )` stores each count multiplied by
  its T_d, so one count series attached under two period lengths matched
  nothing. Its two estimates were then combined as independent, with an
  SE that left out the covariance of the shared counts. Two cases:

  - ground effort with different T_d;
  - camera ratio effort, which cancels T_d, with and without one.

  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now keeps the observed count in a `.count_observed` column whenever it
  scales the counts, and refuses a counts table that already carries
  one. Parts whose designs were built before it existed are refused
  (`creel_error_combine_provenance_unknown`); rebuild them with
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md).
  Estimates and standard errors are unchanged.

- [`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md)
  attaches each completed data set with the column
  [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md)
  filled as the count
  ([\#730](https://github.com/chrischizinski/tidycreel/issues/730)). It
  left
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  to guess, which refused counts that carried a second count column, so
  `intercept_col` failed on the imputation path whenever an imputed
  `intercept_n` sat beside `ingress_count`. The result now records the
  column it estimated, so
  [`combine_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/combine_estimates.md)
  compares those counts.

- [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  and
  [`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md)
  record `effort_target = "sampled_days"`, which is what every camera
  path sums over
  ([\#716](https://github.com/chrischizinski/tidycreel/issues/716)). The
  target was `NULL`, so [`print()`](https://rdrr.io/r/base/print.html),
  `as_tibble()`,
  [`write_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/write_estimates.md)
  and
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
  showed no target for camera effort. Estimates and standard errors are
  unchanged.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  on a sectioned design with `by` ignored `ci_type` and
  `product_variance`: every section row got the default symmetric
  interval and Goodman variance, whatever was asked for, while the same
  call without `by` honoured both.
  `estimate_total_harvest(by = species)` likewise ignored `ci_type`.
  Both arguments now reach every path
  ([\#704](https://github.com/chrischizinski/tidycreel/issues/704)).
  Results with the default arguments are unchanged.

- Grouped intervals now use the `conf_level` asked for
  ([\#703](https://github.com/chrischizinski/tidycreel/issues/703)).
  With `by =`,
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  (ratio-of-means and mean-of-ratios, including species and sectioned
  rows), and bus-route and ice effort, rates and totals, always reported
  the 95% interval, whatever `conf_level` was:
  [`survey::svyby()`](https://rdrr.io/pkg/survey/man/svyby.html) ignores
  its `ci.level` argument, and those paths read its interval columns.
  The same call without `by` was right. Estimates and standard errors
  are unchanged, and so is every interval at the default
  `conf_level = 0.95`.

- [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)
  and
  [`estimate_effort_per_acre()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_per_acre.md)
  accept aerial effort
  ([\#582](https://github.com/chrischizinski/tidycreel/issues/582)).
  Pooled aerial effort (`"aerial_total"`) and GLMM aerial effort
  (`"aerial_glmm_total"`) are angler-hours, but both functions refused
  them as “not effort”. Trips are effort / mean trip length as on every
  other design, and the visibility and angler-ratio SEs already in the
  effort SE carry through.

  - The `.overall` row of grouped trips understated its SE on aerial
    designs. Grouped aerial effort was already accepted, and each
    stratum’s SE carries the shared visibility and angler-ratio term,
    but the rows were summed in quadrature, which treats that one shared
    multiplier as independent per stratum (the
    [\#150](https://github.com/chrischizinski/tidycreel/issues/150)
    trap). On a two-stratum example the `.overall` SE was 110.8; it is
    now 121.8. The total now uses the covariance of the effort rows:
    shared terms enter once, and on the GLMM path the reported
    `strata_vcov` is used. Ground-count trips do not change.

- Sample-size refusals name each group by its values
  ([\#679](https://github.com/chrischizinski/tidycreel/issues/679)). A
  `Date` grouping column was shown as its day number, and a factor
  beside a numeric, integer, logical or `Date` column as its level code:
  “Group gear=1, zone=1” for the group with gear “net”. A value holding
  braces, such as “net {boat}”, stopped the call with a cli evaluation
  error instead of the warning or refusal; the estimate now returns with
  the warning. No estimate value changes.

- `validate_incomplete_trips(by = species)` tests every species in the
  catch table
  ([\#681](https://github.com/chrischizinski/tidycreel/issues/681)).
  With a catch table, each species’ rate is taken over every interview,
  using that species’ count (0 where none was caught). The test instead
  grouped the interviews on their own `species` column, which may record
  the species sought.

  - On standard designs, the joint fit read the design’s catch column
    rather than the species’ counts. Any species whose counts differed
    from it stopped the test with an internal error.

  - On every design, a species missing from the interviews’ column, such
    as perch when every interview records walleye, counted 0 degrees of
    freedom and was reported untested.

  - `by = species` was looked up in the interviews only, so it stopped
    with “Column `species` doesn’t exist” unless the interviews also
    carried a column of that name. The rate estimators already accepted
    it.

  - On bus-route designs, each species’ rate rows were labelled by
    writing the species into a column of that name. A calendar stratum
    with the same name was overwritten, and the joint fit ran on the
    wrong strata
    ([\#686](https://github.com/chrischizinski/tidycreel/issues/686)).

  Each species is now fitted on its own counts, and its degrees of
  freedom count every interviewed day. `by` is resolved as
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  resolves it. On every design, the species is kept apart from the
  strata.

- [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  and
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)
  say which column they wanted when the interview ids do not match
  ([\#374](https://github.com/chrischizinski/tidycreel/issues/374)).
  `catch_uid`, `length_uid` and `age_uid` name the column holding each
  row’s interview id, not a per-row id, but tidycreel.connect creates
  per-row columns with those names. When the column passed has a
  different value on every row, the error now says to pass the
  interview-id column instead. The list of unmatched ids stops at five,
  and the error has class `creel_error_invalid_input`.

- [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  fits its default model when the time or count column has a
  non-syntactic name, such as `time of flight`
  ([\#400](https://github.com/chrischizinski/tidycreel/issues/400)). The
  default formula, and the interaction formula behind the BIC shape
  check with `by =`, pasted the names in unquoted and failed to parse.
  Superseded by
  [\#674](https://github.com/chrischizinski/tidycreel/issues/674):
  non-syntactic column names are now refused when the counts are added,
  so this path is no longer reachable.

- [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md)
  maps zip codes stored as numbers
  ([\#376](https://github.com/chrischizinski/tidycreel/issues/376)). A
  numeric zip column looked up counties by position instead of by zip,
  so every interview was reported as `"Unknown"`, with no warning.
  Numeric zips are now read as 5-digit codes, restoring a lost leading
  zero (`2134` is `02134`), and a zip that is not a whole number is
  refused.

- `citation("tidycreel")` gives the year of the release being cited
  ([\#380](https://github.com/chrischizinski/tidycreel/issues/380)): the
  CRAN publication date, else the date the package was built, else a
  `Date` in DESCRIPTION, else the date it was installed. It used the
  year [`citation()`](https://rdrr.io/r/utils/citation.html) was run, so
  one version was cited with a different year depending on when someone
  looked it up.

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md):
  the harvested fish in the species catch table now sum to each
  interview’s `catch_kept`, and the released fish to
  `catch_total - catch_kept`
  ([\#651](https://github.com/chrischizinski/tidycreel/issues/651)). The
  interview’s kept fish are split across species with a multivariate
  hypergeometric draw. Before, each species’ harvest was a fresh
  binomial draw, so joining `$interviews` to `$catch` gave two different
  harvests for the same interview. Interviews, counts and truth are
  unchanged for a given seed. The `$catch` table is not: the new draw
  uses a different number of random numbers, so the species split of
  every row type (caught included) moves, though each interview’s caught
  total does not.

- One aerial design now serves both
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  and
  [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  ([\#643](https://github.com/chrischizinski/tidycreel/issues/643)).
  Attach the flights with `add_counts(count_time_col = time_of_flight)`:
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  averages each day’s flights, and the GLMM fits the flights themselves,
  rebuilt from the per-flight counts
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  keeps. Before, `count_time_col` removed the time column and the GLMM
  aborted, while leaving it out made
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  warn and
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  refuse, so one dataset needed two designs. `time_col` now defaults to
  the design’s `count_time_col`, and a non-numeric flight time is
  refused for the GLMM. The estimates do not change.
  [`vignette("aerial-glmm")`](https://chrischizinski.com/tidycreel/dev/articles/aerial-glmm.md)
  builds one design.

- [`reallocate_strata()`](https://chrischizinski.com/tidycreel/dev/reference/reallocate_strata.md)
  now returns a plan the season can carry out
  ([\#384](https://github.com/chrischizinski/tidycreel/issues/384)). It
  rounded each stratum’s Neyman share up independently and capped
  nothing, so the days could exceed the budget (127 for 118 on one real
  season) and a stratum could get more days than it has (10 of 9). The
  allocation now sums to `n_total` exactly (largest-remainder rounding),
  never exceeds `N_h`, and gives every stratum at least the new `min_n`
  days (default 2) so its variance can be estimated: the Neyman share
  clamped to those bounds, with the days a capped or floored stratum
  frees or takes shared among the others by Neyman weight. An `n_total`
  above `sum(N_h)` or below the floors is refused, and `N_h` must be
  whole numbers.
  [`optimal_n()`](https://chrischizinski.com/tidycreel/dev/reference/optimal_n.md)
  and
  [`creel_n_effort()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_effort.md)
  keep their own allocation, which rounds up on purpose (they report the
  days a precision target needs).

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  refuses a `value_maps` entry whose source code is spelled like a label
  it does not mean
  ([\#538](https://github.com/chrischizinski/tidycreel/issues/538)),
  with `creel_error_schema_validation`:
  `c("1" = "boat", "boat" = "shore")`, or
  `trip_status = c("complete" = "incomplete")`. Values already labelled
  are meant to pass through untranslated, but a loader translates every
  value that is a code first, so a row the source already labelled
  `"boat"` arrived as `"shore"` with no error or warning. A code clashes
  with the map’s own labels and, for a column with a vocabulary, with
  every canonical value. Identity entries stay allowed.

- [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  integrated the fitted diurnal curve with one grid interval too many
  ([\#492](https://github.com/chrischizinski/tidycreel/issues/492)): it
  summed all 100 grid values times the width of 99 intervals. Every GLMM
  effort estimate, and its SE, was too high by `h_open / 99` times the
  mean of the curve at the two window edges: about 0.14% on
  `example_aerial_glmm_counts`, and up to 1% (`1/99`) when fishing is
  near its peak at both ends of the window. The integral now uses the
  trapezoid rule on the same grid, on the delta, bootstrap and grouped
  paths. Totals built on a GLMM effort move by the same factor.

- [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  results now carry `unit = "angler-hours"`, as
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  reports for the same aerial design
  ([\#492](https://github.com/chrischizinski/tidycreel/issues/492)).
  They carried `NA`, so a total built on GLMM effort could not derive
  its unit.

- `example_aerial_glmm_counts` is regenerated with negative-binomial
  count noise
  ([\#492](https://github.com/chrischizinski/tidycreel/issues/492)). It
  was simulated with Poisson noise, so the default
  [`lme4::glmer.nb()`](https://rdrr.io/pkg/lme4/man/glmer.nb.html) fit
  could not estimate the dispersion and every documented fit warned
  `iteration limit reached`. The rows, counts and examples that use them
  have changed; one count is now 0.

- The documentation no longer calls the default
  `count ~ poly(time, 2) + (1 | date)` model “the Askey (2018) quadratic
  model”
  ([\#492](https://github.com/chrischizinski/tidycreel/issues/492)).
  Askey et al. treat time of day as a categorical hour; the quadratic is
  tidycreel’s adaptation for a few fixed flight times. The interactions
  Askey et al. tested are also stated correctly (season x hour and month
  x hour).

- [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  now refuses bus-route and ice designs
  ([\#638](https://github.com/chrischizinski/tidycreel/issues/638)),
  with class `creel_error_dispatch_unsupported`, as it already refused
  aerial designs
  ([\#470](https://github.com/chrischizinski/tidycreel/issues/470)).
  Every estimator handles these designs before its section branch, and
  the bus-route estimators never read the sections, so registered
  sections were accepted and then dropped from every estimate with no
  message: a user who asked for sections got lake-wide results. A design
  saved before this change with sections registered still estimates as
  it did; a design bundle holding such a design no longer rebuilds until
  the
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  step is removed.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  now read `p_period` with one rule
  ([\#466](https://github.com/chrischizinski/tidycreel/issues/466)).
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  treated only a bare column name or a string as a column, so
  `p_period = all_of("pp")` and a variable holding a column name failed
  there while
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  accepted them; both work in both now. Each keeps its own error class.
  A numeric vector such as `c(1, 2)` is refused as “not a single number”
  in both: on a bus-route or ice sampling frame it was handed to
  tidyselect, which read it as column positions.

- The sectioned totals
  ([`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md))
  now report the `.lake_total` row as `NA`, with
  `data_available = FALSE`, when no section has an estimate
  ([\#637](https://github.com/chrischizinski/tidycreel/issues/637)). The
  lake total was the sum of the sections that had one, and the sum of
  none is 0, so an unknown total was reported as 0 with a standard error
  of 0. [\#594](https://github.com/chrischizinski/tidycreel/issues/594)
  closed the inputs known to reach this; the totals no longer depend on
  that.

- [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)
  now builds its survey from the counts the design holds when it is
  called
  ([\#594](https://github.com/chrischizinski/tidycreel/issues/594)). It
  returned the survey stored when
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  ran, so after an edit such as `design$counts <- design$counts[-1, ]`
  it described 14 days while the counts held 13. The estimators already
  rebuild from `design$counts` and were unaffected; the escape hatch now
  describes the same data they use. No estimate changes.

- A sectioned design whose data and registered sections disagree is now
  refused at the start of every estimator
  ([\#594](https://github.com/chrischizinski/tidycreel/issues/594)),
  with class `creel_error_design_section_unregistered` or
  `creel_error_design_column_missing`.
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md),
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  already refused these at attach; a direct edit got past them. Dropping
  a section from `design$sections` left
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)’s
  lake total including it while
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)’s
  left it out (1310 vs 1539 of 1945 on the example data), and renaming
  the section column made
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  report a lake total of 0. Counts or interviews with no section column
  at all could be attached to a sectioned design without any edit, and
  gave the same lake total of 0 with SE 0;
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  now refuse them. Bus-route and ice designs are not checked: their
  estimators never use sections.

- The column check below extends to the catch, length, age and section
  tables
  ([\#594](https://github.com/chrischizinski/tidycreel/issues/594)): a
  renamed or dropped column there now gives an error that names the
  field, where it gave “`x` and `y` must share the same src” or
  “arguments imply differing number of rows”. Catch, length and age rows
  whose interview was later removed from `design$interviews` are still
  accepted; every estimate already matches a design built from the
  filtered data.

- A design that names a column its counts or interviews no longer have
  is refused by name, with class `creel_error_design_column_missing`
  ([\#594](https://github.com/chrischizinski/tidycreel/issues/594)).
  Dropping or renaming, say, the catch column after
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  gave “object ‘catch_total’ not found”; dropping the effort column let
  the catch rate run on regardless. The check runs at the end of
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md),
  and at the start of
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  the rate estimators, the three totals, and the age and length
  estimators;
  [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)
  checks the counts only, since it is built from them alone. Editing
  values or subsetting rows is still followed, as before.

- A design’s own register of worked days now decides alone which days
  were worked
  ([\#630](https://github.com/chrischizinski/tidycreel/issues/630)). On
  bus-route and ice designs that name it (`creel_design(sampled = )`),
  the [\#454](https://github.com/chrischizinski/tidycreel/issues/454)
  check also read any literal `sampled`, `p_period` or `period_id`
  column in the calendar, so a column of that name that meant something
  else refused interviews on days the register says were worked. The
  three refusals of a record on an unworked day
  ([\#591](https://github.com/chrischizinski/tidycreel/issues/591)’s
  register check,
  [\#454](https://github.com/chrischizinski/tidycreel/issues/454)’s day
  check and the night check) now share the class
  `creel_error_record_unworked_day`, so one handler catches them all;
  their own classes are unchanged. Refused interviews, and those set
  aside by `missing_trip_status = "exclude"`, are now held to the same
  check: they never enter a rate, but a row on a day the schedule never
  drew was counted in the refusal and exclusion tables with no message.

- [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  now refuses, on day designs, an interview dated on a day the calendar
  marks as not sampled
  ([\#454](https://github.com/chrischizinski/tidycreel/issues/454)),
  with class `creel_error_interview_unsampled_day`. A calendar from
  `generate_schedule(include_all = TRUE)`, or with a `sampled` column,
  says which days were drawn; an interview on any other day was
  accepted, joined its stratum and entered the rate and every total
  built on it, with no message. Counts on such days and interviews on
  night designs were already refused. The error counts the interviews
  and names the days; correct the dates or drop them. A calendar that
  marks no day as unsampled is unchanged. A survey that drew its
  interview days separately from its count days cannot yet say so, and
  is refused rather than pooled
  ([\#628](https://github.com/chrischizinski/tidycreel/issues/628)).

- Two messages no longer state a unit the result is not
  ([\#509](https://github.com/chrischizinski/tidycreel/issues/509),
  [\#510](https://github.com/chrischizinski/tidycreel/issues/510)). The
  period-length warning said instantaneous counts summed without a
  period length are in “angler-days”; an angler-day is one angler
  fishing one day, and a sum of head counts is the anglers present at
  the counted moments. It now says so, and that the package cannot tell
  which unit the column is in. The camera refusal on the totals said
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  returns angler-hours; it does only when given `n_anglers`. Only
  messages and documentation change; no estimate or unit does.

- [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  and
  [`compute_angler_effort()`](https://chrischizinski.com/tidycreel/dev/reference/compute_angler_effort.md)
  now read a variable holding a number as a party size
  ([\#471](https://github.com/chrischizinski/tidycreel/issues/471)). A
  written-out `n_anglers = 2` already was, but `n <- 2; n_anglers = n`
  reached tidyselect, which read the 2 as a column position. On
  `example_interviews` column 2 is `hours_fished`, so angler-hours
  silently became hours squared: 161.25 in total against 113 for parties
  of two. A variable holding a column name selects that column, a column
  still wins over a variable of the same name, and several numbers are
  refused.

- `%||%` is now imported from rlang
  ([\#482](https://github.com/chrischizinski/tidycreel/issues/482)). The
  package used it in 21 files but took it from base R, which exports it
  only since R 4.4.0, while DESCRIPTION declares R \>= 4.1.0. On R 4.1
  to 4.3 any code path reaching it failed with “could not find
  function”. Nothing changes on R 4.4 and later.

- Effort estimates no longer fail, or lose a variance component, when a
  stratum, a `by` group or a party-size group is labelled `""`
  ([\#614](https://github.com/chrischizinski/tidycreel/issues/614)). The
  within-day and party-size terms looked each group up by name, and R
  never matches the empty name. With two or more counts a day, every
  effort estimate stopped with “subscript out of bounds”, under every
  variance method. In the party-size
  ([`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md))
  term, the `""` group’s multiplier SE read as `NA`, so its effort SE
  was reported as unknown although the SE had been supplied. Camera
  ratio estimates had the same problem with their within-day term.
  Lookups are now by position, and a `""` label gives the same estimate
  and SEs as any other label. Other labels are unaffected.

- The remaining places that looked a group up by name now go by
  position, so a stratum, `by` group, species, site or frame labelled
  `""` is treated like any other label
  ([\#618](https://github.com/chrischizinski/tidycreel/issues/618)).

  - [`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md),
    [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
    and
    [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md)
    grouped by a `""` species lost the cross-bin covariance. They fell
    back to independent bins, with a warning that blamed subsetting, and
    reported an SE that was too small: 13% too small for mean length on
    the example data.
  - The `n` column of grouped effort, catch and harvest rates, and
    bus-route totals and rates, read `NA` for a `""` group. For effort
    it read `0`. In both cases the estimate beside it was correct.
  - [`summarize_length_freq()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_length_freq.md)
    gave `NA` percentages for a `""` group.
  - [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
    refused a `""` stratum or frame.

  Estimates and SEs for non-empty labels are unchanged.

- A count or interview column whose name an estimator joins on
  internally is now refused by name, with class
  `creel_error_reserved_column`
  ([\#600](https://github.com/chrischizinski/tidycreel/issues/600)). The
  names are:

  - counts: `.N_avail` and `.n_sampled` (expanded targets), `ss_d`,
    `k_d`;
  - interviews: `.species_count`, `.release_count`, and `.N_avail` and
    `.n_sampled` on bus-route designs with `sampled =` (expanded
    targets).

  Before, the join suffixed both copies and the estimate stopped with
  “replacement has 0 rows”, which named neither the column nor the fix.
  No estimate was wrong. Only the routes that perform the join refuse;
  elsewhere such a column is an ordinary extra column.

- `example_catch` now has species rows for all 22 interviews in
  `example_interviews`, not 12
  ([\#569](https://github.com/chrischizinski/tidycreel/issues/569)).
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  reads an interview with no catch rows as one that caught nothing, so
  species results on the shipped data counted ten parties as fishless
  while `catch_total` counted their fish: on the example design the
  species totals summed to 1,525 fish against an overall total of 1,955.
  The two tables now agree interview by interview, and species rates and
  totals sum to the overall ones. Example and vignette numbers that use
  `example_catch` change accordingly; no estimator changed.

- `variance = "bootstrap"` no longer reports zero variance for a stratum
  with one sampled day
  ([\#613](https://github.com/chrischizinski/tidycreel/issues/613)). The
  bootstrap resamples a stratum’s days with replacement, so with one day
  every replicate drew that same day and the stratum contributed nothing
  to the SE. Where other strata had two or more days, the result was a
  finite SE that left the stratum out, and a grouped row for it read
  `se = 0`. Where every stratum had one day, a grouped call returned
  `se = NaN`. These designs now refuse with `creel_error_single_psu`, as
  Taylor and the jackknife already did. A one-day stratum that is its
  whole calendar and was counted twice is still estimated: its
  day-to-day variance really is 0, and the within-day term carries it.

  Such a fully sampled stratum also no longer inflates the other
  strata’s bootstrap SE. The bootstrap scale uses the average number of
  days per stratum, and a census stratum’s one day pulled that average
  down: beside a stratum of three sampled days it doubled that stratum’s
  bootstrap variance. The scale is now taken over the strata that are
  not a census. This changes bootstrap SEs on designs that mix a census
  stratum with sampled ones; Taylor and jackknife SEs are unchanged.

- The jackknife and bootstrap errors for a stratum with one sampled day
  no longer suggest `variance = "taylor"`, which refuses the same design
  ([\#503](https://github.com/chrischizinski/tidycreel/issues/503)). One
  sampled day gives no day-to-day variation to measure, under any
  method; all three errors now give the same remedies: sample more days
  or combine sparse strata. The Taylor and jackknife errors also name
  the estimator they came from, where they printed as
  `` Error in `value[[3L]]()` ``.

- [`check_completeness()`](https://chrischizinski.com/tidycreel/dev/reference/check_completeness.md)
  no longer reports every unsampled calendar day as missing
  ([\#391](https://github.com/chrischizinski/tidycreel/issues/391)). It
  compared the counts with the whole calendar, so a sampled season was
  always “incomplete” (16 days on the June example, 96 of 214 on a real
  season) and a scheduled day the crew missed was one line among them. A
  missing day is now a scheduled day with no counts: pass the schedule
  with the new `schedule` argument (a
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  result or any data frame of dates), or a bus-route or ice design’s
  `sampled` register is used. Without either the missing-day check is
  not run and does not fail `passed`. The report also lists counted
  against calendar days per stratum (`$coverage`).

- A sectioned `.lake_total` row no longer counts within-day variance
  twice where sections differ in counts per day
  ([\#599](https://github.com/chrischizinski/tidycreel/issues/599)). The
  lake row is estimated on the pooled counts, so a stratum where any
  section has a one-count day takes no finite-population correction, and
  its day-to-day term already holds every section’s within-day
  variation; the 2+-count sections’ within-day terms were added on top.
  Those strata now add none, as on every other path since
  [\#405](https://github.com/chrischizinski/tidycreel/issues/405), and
  the lake row’s `se_basis` is read off the pooled design. The section
  rows are unchanged.

- A section’s `se_prop_of_lake_total` now includes the within-day part
  of its uncertainty
  ([\#599](https://github.com/chrischizinski/tidycreel/issues/599)). It
  came from [`svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html)
  on the day-to-day design alone, so with two or more counts a day on
  `target = "sampled_days"`, a census of days, it was exactly 0, and on
  expanded targets it was too small. The within-day part is added by the
  delta method on the share, using the sections’ within-day covariance
  when they share count times.

- An unknown (`NA`) count now makes its effort total unknown in full:
  the estimate, `se`, `se_between`, `se_within` and the interval are all
  `NA`
  ([\#566](https://github.com/chrischizinski/tidycreel/issues/566)), as
  on camera designs since
  [\#215](https://github.com/chrischizinski/tidycreel/issues/215). On
  `target = "sampled_days"` the estimate was `NA` beside a numeric SE
  (13.68 on `example_counts` with one count unknown), a group holding
  the unknown count reported an SE of `NaN`, and the bootstrap and
  jackknife aborted with survey’s “All replicates contained NAs” on
  every target. The same held for aerial totals and for a sectioned lake
  row, whose between-section SE stayed numeric and whose section shares
  reported an SE of `NaN`. Groups and sections without an unknown count
  are unaffected, and the replicate methods now estimate them.

- Totals no longer warn that they pool over a domain the counts do not
  classify when that “domain” is a calendar column
  ([\#605](https://github.com/chrischizinski/tidycreel/issues/605)). The
  calendar is joined onto the interviews, and
  [`creel_calendar()`](https://chrischizinski.com/tidycreel/dev/reference/creel_calendar.md)’s
  `stratum` label, which equals the day type, was read as an
  interview-only domain. A calendar column with one value per date is a
  function of the date, which the counts carry, so it is not one; a
  column that varies within a date (a calendar with a row per period) is
  still screened.

- [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  now refuses a design whose attached counts hold a section that was not
  registered
  ([\#595](https://github.com/chrischizinski/tidycreel/issues/595)).
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  already refused this when the sections were attached first; in the
  other order the unregistered section was accepted, had no row of its
  own in the sectioned effort estimate, and was still summed into
  `.lake_total`. The error names the unknown sections. A design built in
  the other order, or with every section registered, is unchanged.

- [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  now also refuses a design whose attached interviews hold a section
  that was not registered
  ([\#597](https://github.com/chrischizinski/tidycreel/issues/597)).
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  already refused this when the sections were attached first. In the
  other order, sectioned estimators silently dropped those interviews
  from every rate and total: on the sections example, mistyping four
  South interviews left South’s catch rate resting on 5 interviews
  instead of 9 and moved the lake catch total, with no warning.
  Interviews set aside as refused or for having no trip status are
  checked too, so both orders refuse the same designs. Catch, length and
  age records take their section from their interview and are covered by
  the same check.

- The incomplete-trip messages and the `use_trips = "diagnostic"` print
  no longer refer to an internal development phase (“Phase 19”)
  ([\#548](https://github.com/chrischizinski/tidycreel/issues/548)). The
  diagnostic print also listed three statistical tests, two of which
  (nonstationary catch rates, length-of-stay bias) the package does not
  have; it now names the check that exists,
  [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md),
  an equivalence test (TOST) of the two rates.

- [`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md)
  and
  [`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md)
  no longer report a negative lower confidence bound
  ([\#550](https://github.com/chrischizinski/tidycreel/issues/550)). The
  t interval around a small-group mean rate went below zero (bass: -0.16
  fish per angler-hour on the example data), though a rate cannot be
  negative. `ci_lower` is now clamped at 0, as the rate estimators
  already do; `ci_upper` and every interval that was already above zero
  are unchanged.

- [`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md)
  with counts attached drew no crossbar unless the Hmisc package
  happened to be installed. It used
  [`ggplot2::mean_cl_normal()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
  which needs Hmisc, and tidycreel does not declare it; without it
  ggplot2 warned “Computation failed in
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)”
  and left the bar out. The crossbar (the stratum mean and a 95% t
  interval) is now computed by tidycreel. Found when CI first ran the
  vignettes’ code
  ([\#480](https://github.com/chrischizinski/tidycreel/issues/480)).

- `creel_schema(value_maps =)` refuses a map entry whose source code is
  `NA`. The “fully named” check used
  [`nzchar()`](https://rdrr.io/r/base/nchar.html), which is `TRUE` for
  `NA`, so such an entry was accepted although no source value can ever
  match it (found while adding free-label maps,
  [\#532](https://github.com/chrischizinski/tidycreel/issues/532)).

- The `.lake_total` row of a sectioned
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  or
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  reported a standard error that was too small when the sections were
  counted on the same days
  ([\#414](https://github.com/chrischizinski/tidycreel/issues/414)). It
  summed the sections’ variances as if they were independent, but a busy
  day is busy in every section, so their effort totals covary. In a
  400-replicate simulation with a day correlation of 0.82 the lake’s
  empirical SD was 1.07 times its reported SE (sections: about 0.95) and
  its 95% intervals covered 91.5%; with the covariance added, 0.94 and
  94.8%. The point estimates and the per-section rows are unchanged, as
  is effort’s own lake row, which already carried the covariance.
  Sections declared with `add_sections(shared_count_times = TRUE)` now
  also add the within-day covariance of their counts, the term effort’s
  lake row has carried since
  [\#403](https://github.com/chrischizinski/tidycreel/issues/403);
  before, the totals ignored the declaration and reported the same lake
  SE with it as without it. In a 400-replicate simulation with shared
  count times the declared lake row’s SD/SE ratio went from 1.07 to
  1.00. A declaration the totals cannot honour (no per-occasion counts,
  sections that are strata, count units finer than the section) is now
  refused there as it is in
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  not silently treated as independence. Rates come from each section’s
  own interviews, so no rate covariance across sections arises. When
  sections’ day samples overlap so unevenly that their covariances do
  not form a valid variance, the lake SE and the share SEs are reported
  as `NA` with `creel_warning_section_covariance_invalid`, never as
  zero.

- A sectioned
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  with `add_sections(shared_count_times = TRUE)` reported the wrong
  `.lake_total` within-day SE on `target = "stratum_total"` or
  `"period_total"` when the sections were not counted on the same days
  ([\#527](https://github.com/chrischizinski/tidycreel/issues/527)). It
  added the sections up at each occasion and ran the within-day formula
  over the union of their days, which divided by more days than either
  section was counted on: two sections that shared no day came out with
  half their summed within-day variance (895 against 1791 on the test
  fixture), where sections that never meet cannot covary at all. The
  lake row now adds, to the sections’ own components, each pair’s
  within-day covariance over the days both were counted – the term the
  catch, harvest and release lake rows have used since
  [\#414](https://github.com/chrischizinski/tidycreel/issues/414), so
  effort and the totals now agree. Unchanged: designs whose sections
  share every sampled day (the two forms are then identical),
  `target = "sampled_days"`, and the per-section rows.

- Aerial catch, harvest and release totals warned that the counts had
  been “expanded without a period length” (angler-days) and reported
  their unit as `NA`, while
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  on the same design reported angler-hours and no warning
  ([\#478](https://github.com/chrischizinski/tidycreel/issues/478)). The
  totals’ numbers were right: they already multiplied the rate by the
  `h_open`-scaled effort. An aerial design now records its effort as
  angler-hours when the counts are attached, since `h_open` is its
  period length, so the totals no longer warn and report `"fish"` when
  the rate is per angler-hour. With no `n_anglers` the rate is per
  party-hour and the unit stays `NA`, as on every other design.

- On bus-route and ice designs,
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  read a numeric `p_period` as a column POSITION of `sampling_frame`
  ([\#463](https://github.com/chrischizinski/tidycreel/issues/463)).
  `p_period = 1`, a period certain to be sampled, selected the frame’s
  first column: with `p_site` there and constant within a circuit, every
  check passed and the inclusion probability became `p_site^2`, half its
  value, so the bus-route effort estimate doubled with no error or
  warning. On an ice design it made the date column the inclusion
  probability. A `p_period` is now a column only when it names one, as
  in
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md);
  otherwise it must be one number in (0, 1\]. Ice designs now refuse a
  `p_period` outside (0, 1\], and a name that is not a column, both of
  which passed silently before.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  check each record against the calendar
  ([\#449](https://github.com/chrischizinski/tidycreel/issues/449)).
  They used the date and strata on each row as given, never looking them
  up, and the calendar is the population of days the estimate is
  weighted to. A count dated outside the calendar became a sampled day
  the population does not contain: 4 such weekday counts moved a test
  effort estimate from 151 to 277, and 12 gave 511 with 20 sampled days
  in a stratum of 10. A count or interview whose stratum disagreed with
  the calendar for its date was estimated in the stratum it named (a
  Monday count labelled “weekend”: SE 6.30 to 13.53). Neither warned.
  Both are now refused (`creel_error_record_outside_calendar`,
  `creel_error_record_strata_mismatch`), naming the dates. Only the
  strata a table carries are compared; missing dates and strata are
  still reported by the existing checks. Interviews dated outside the
  calendar were already refused.

- [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  stores each interview once when the calendar holds more than one row
  per date
  ([\#447](https://github.com/chrischizinski/tidycreel/issues/447)). It
  joined interviews to the calendar row for row, so a calendar with
  several shifts a day – any multi-period
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  output used as the design calendar, as the shift workflow does –
  matched every interview once per shift. The copies were estimated as
  independent interviews: with two shifts a day, n doubled and the
  catch-rate SE fell from 0.110 to 0.075 in a test design (total catch
  SE 47.9 to 34.0), the point estimates were unchanged, and a stratum
  short of the 10-trip minimum could pass it. Nothing warned. Interviews
  are now matched to the day: calendar columns that describe the day
  (strata, or a column such as `week`) still reach them, and columns
  that differ between a day’s shifts (`period_id`, `shift_start`, …),
  which have no single value for an interview that names no shift, no
  longer do. A calendar that gives a date more than one stratum the
  interviews do not carry is refused
  (`creel_error_interview_calendar_ambiguous`) instead of putting each
  interview in every stratum.

- The within-day variance component of stratum and period effort totals
  (instantaneous, aerial and camera effort, and the catch, harvest and
  release totals built on that effort) no longer counts calendar *rows*
  as population days
  ([\#436](https://github.com/chrischizinski/tidycreel/issues/436)). A
  calendar with several rows per date – any
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md)
  output with more than one period, or a schedule with count windows
  from
  [`attach_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/attach_count_times.md),
  used as the design calendar, as the shift workflow does – inflated the
  within-day SE by the square root of the rows per date (two periods:
  80.1 became 113 in a test design; one shift with three count windows:
  138.8), with no message. The between-day part already counted distinct
  dates; both now use one definition. Estimates were not affected;
  `sampled_days` targets were not affected.

- [`audit_strata()`](https://chrischizinski.com/tidycreel/dev/reference/audit_strata.md)
  had its own copy of the same rule and counted calendar rows as each
  stratum’s population days N_h
  ([\#440](https://github.com/chrischizinski/tidycreel/issues/440)).
  With two rows per date N_h doubled, so the finite-population
  correction was wrong: a fully sampled stratum reported a non-zero RSE,
  and DEFF moved. It also joined multi-column strata with no separator,
  so two different strata (`"a"` + `"bc"` and `"ab"` + `"c"`) were
  audited as one; they are now kept apart and labelled `"a / bc"`, as
  [`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md)
  labels them; strata whose labels would still coincide are refused
  (`creel_error_strata_label_collision`), as is a calendar day with a
  missing stratum value (`creel_error_strata_missing`), which the old
  key merged with a real `"NA"` value. Its sample side counted unit rows
  too: with `unit_cols` (e.g. bank and boat counts on one day) or a
  site-day `psu`, n_h counted units, not days, and could report a census
  (RSE 0) for a half-sampled stratum. A day’s distinct units are now
  summed into its day total, and repeat looks at one unit (e.g. aerial
  flights kept for the GLMM) are averaged first.
  [`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md)’s
  `n_days` bars for a design without counts also counted rows, and now
  count days; their axis reads “Calendar days”, not “Sampled days”.
  Estimates and their SEs were not affected.

- A grouped (or `rowwise()`) tibble passed to
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md),
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md),
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md),
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  or
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)
  kept its grouping when stored, and every later dplyr step on that
  table worked within groups
  ([\#441](https://github.com/chrischizinski/tidycreel/issues/441)).
  Counts grouped by a column that is not a stratum inflated stratum and
  period effort totals 4.3-fold in a test design (358.6 became 1532.3),
  a calendar grouped the same way reported a census (SE 0), and grouping
  by date – what `group_by(date, ...) |> summarise()` leaves behind –
  failed with `invalid type (closure) for variable 'date'`. None of it
  warned. Every table is now ungrouped when it enters the design.
  `sampled_days` effort and the rate-based totals were not affected; the
  `prep_*()` helpers were checked and were not affected either.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  on a sectioned design with no `by` multiplied each section’s whole
  effort by **one rate pooled across its strata**
  ([\#409](https://github.com/chrischizinski/tidycreel/issues/409)).
  Every other total uses the stratified sum, effort × rate within each
  stratum, then added: the non-sectioned total, the sectioned `by =`
  total and the species total. On one design, a section’s total and the
  sum of its `by = day_type` rows could therefore differ. On the package
  fixture they differed by up to about 4%, and the gap grows when
  interviews are not spread across strata the way effort is.

  The ungrouped sectioned total is now the stratified sum, so it equals
  the sum of its `by = <strata>` rows. `.lake_total` follows, and its
  variance still includes the party-size covariance shared across
  sections, now weighted by each stratum’s own rate. Section and lake
  estimates and SEs change for sectioned designs whose rates differ
  between strata.

  A section × stratum rate cell under 10 trips now warns
  (`creel_warning_thin_rate_cells`, naming the section and stratum), as
  other totals do. Before, only the section’s pooled trip count was
  checked.

- Designs with more than one strata column (for example
  `strata = c(day_type, season)`) got standard errors computed over the
  **first** column only, wherever a survey design was rebuilt
  ([\#422](https://github.com/chrischizinski/tidycreel/issues/422)).
  This covered every `stratum_total` / `period_total` effort estimate
  and the interview surveys rebuilt for incomplete trips, species,
  release, `mor` and bus-route estimates.

  The cause: those rebuilds passed `~ day_type + season` to
  [`survey::svydesign()`](https://rdrr.io/pkg/survey/man/svydesign.html),
  which reads a multi-term strata formula as one strata variable per
  sampling stage, not as their interaction.

  Point estimates were right, because the weights are computed per cell.
  The SE and the finite-population correction were not. On a
  `strata = c(day_type, month)` season, an expanded effort total
  reported SE 147.7 where the cells give 187.9. Some designs instead
  stopped with “FPC implies \>100% sampling”.

  Every survey design now builds a single stratum key. That key no
  longer uses
  [`interaction()`](https://rdrr.io/r/base/interaction.html)’s default
  “.” separator, which merged cells whose labels share a dot (`"x.y"` +
  `"z"` and `"x"` + `"y.z"`). Designs with one strata column are
  unchanged.

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  with an expanded target (`"stratum_total"` or `"period_total"`) lost
  calendar days that had no sampled day, without an error
  ([\#421](https://github.com/chrischizinski/tidycreel/issues/421)).
  Each case is now refused, and the error (class
  `creel_error_unsampled_cell`) names the cell and its number of days.

  - **A stratum with no sampled day.** Its days were left out of the
    total. In one case a Labor Day stratum that was never sampled
    dropped three days from the season total.
  - **Grouped by a calendar column that cuts across a stratum.** One
    example is `by = month` when the Labor Day stratum straddles August
    and September. Each sampled day is expanded and credited to its own
    month, so a stratum x month cell with no sampled day got nothing.
    Its days went to the stratum’s other months: August 285 against a
    true 190, September 0, with no row and no warning.

  With every cell sampled, the estimates are unchanged. The default
  `target = "sampled_days"` never claims unsampled days, so it is
  unaffected. A `by` column that the calendar does not carry is not
  checked.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  dropped a stratum (or stratum x `by` cell) that had effort but no rate
  (no interviews, or only trips the rate cannot use) and reported the
  rest as the total, with a warning only
  ([\#373](https://github.com/chrischizinski/tidycreel/issues/373)). Its
  catch was treated as zero when it is unknown. On the package example
  with no complete weekend trips, the ungrouped total was the weekday
  catch alone (54% of the season’s effort left out), and `by = day_type`
  returned no weekend row.

  The totals now stop and name the cells and their share of effort. The
  new argument `missing_rate = "exclude"` is the explicit opt-in: the
  total covers the remaining cells, a classed warning says so, a `by`
  group with no covered cell is an `NA` row (not a missing one), and the
  cells left out are recorded in `$excluded_strata` on the result (one
  row per cell, with `effort_excluded` and `excluded_from`) and named
  when it prints. An ungrouped total on a sectioned design pools one
  rate across each section’s strata, so an uncovered stratum there took
  the other strata’s rate; it is now refused under either setting, and
  the message points at the stratified `by =` total. A section that has
  counts but no usable interviews is likewise a `missing_rate` case, not
  a `missing_sections` one: its effort is known and its catch is not, so
  the lake total now stops instead of reporting the other sections
  alone. A cell whose effort is a known zero (estimate and SE both 0,
  every sampled count zero) is not “missing a rate”: its product is 0
  for any rate, so it neither stops the total nor turns a `by` row into
  `NA`.

- [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  gains `shared_count_times`
  ([\#403](https://github.com/chrischizinski/tidycreel/issues/403)). A
  sectioned effort total’s `.lake_total` within-day SE has always added
  the sections’ components in quadrature, which is right when each
  section’s count times were drawn independently and understates it when
  the same drawn times were used in every section, so that the sections
  rise and fall together through the day. On a two-section probe the
  lake `se_within` was 24.7 where 31.6 is correct.
  `shared_count_times = TRUE` adds the sections up at each occasion
  before taking the variance. It is a declaration, never inferred from
  matching `count_time` labels (one clerk on a circuit counts “am” in
  each section at a different moment), and the default `FALSE` changes
  nothing. It needs `count_time_col` in
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and is refused without it, and is also refused when the counts are
  keyed by units finer than the section (angler type, say), which would
  need pooling at two levels, or when the section is also a stratum
  (strata are sampled independently, so there is no shared day to pair).
  Only the `.lake_total` row moves; the section rows do not. The
  sectioned `estimate_total_*()` lake rows still assume zero covariance
  across sections.

- A grouped
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  or
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  now refuses a `by` group with fewer than 10 trips, as the matching
  rate function always has
  ([\#377](https://github.com/chrischizinski/tidycreel/issues/377)). A
  total is effort times that rate, so it used to return a figure for the
  very group the rate had just refused: on the package example
  `estimate_catch_rate(d, by = day_type)` stops on the weekend (7
  complete trips) while `estimate_total_catch(d, by = day_type)`
  returned a weekend total with no signal. It is the same check, on the
  same complete-trip set, with the same message, and it covers the
  species and sectioned paths. Only the groups you ask for are checked:
  the stratum cells a total multiplies, and an ungrouped total, are
  unchanged.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  now warn when a rate they multiply is built on fewer than 10 trips
  ([\#417](https://github.com/chrischizinski/tidycreel/issues/417),
  class `creel_warning_thin_rate_cells`). A total sums one product per
  stratum, and per stratum x `by` cell, and each rate is a ratio
  estimate from that cell’s trips alone; only the groups you asked for
  were checked, so a total could rest on a 7-trip stratum with no
  signal. On the package example `estimate_total_catch(d)` multiplies
  the weekend effort by a rate from 7 complete trips, the same rate
  `estimate_catch_rate(d, by = day_type)` refuses. It is a warning, not
  an error: the figure is still returned, one warning per call names
  each thin cell and its n, and a sectioned total names the section too.
  An ungrouped sectioned total multiplies each section by one rate
  pooled across its strata, so there it is the section’s trip count that
  is checked. Whether this floor should refuse is a separate, undecided
  question.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  on a design with no complete trips now stop with a classed error that
  says so
  ([\#410](https://github.com/chrischizinski/tidycreel/issues/410),
  class `creel_error_no_complete_trips`). They used to fail inside the
  survey package with an unclassed base error, “all arguments must have
  the same length”, naming neither trips nor `use_trips`. The message
  points at `use_trips = "all"`, and at pairing it with
  `estimator = "mor"` for a roving survey; `estimator` alone leaves the
  trip set at complete trips and still stops. The rate functions already
  stopped here; they now share the error class.

- The data-quality screen no longer warns that the party-size carrier
  columns (`expansion_basis` and the other `expansion_*` columns written
  by
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md))
  contain zero values
  ([\#373](https://github.com/chrischizinski/tidycreel/issues/373)).
  They are not counts: a count of no boats has a basis of 0 by
  construction, and the warning invited a user to “fix” a correct
  column. The screen still checks the count column itself, and still
  reports negative values in the carriers.

- The within-day SE of an effort total that combines several count units
  on one day (long-form counts, one row per count x angler type,
  declared with `unit_cols`) was too small, with no warning
  ([\#373](https://github.com/chrischizinski/tidycreel/issues/373)).
  Asked for the unsplit total, or for a `by` that does not separate the
  units, the estimator treated each unit’s row as a sampled day, which
  halved the variance for two angler types. It also summed per-unit sums
  of squares, which drops the covariance between bank and boat anglers
  tallied at the same count. On a 2025 creel the component was 2,026
  where 3,095 is correct.

  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now keeps the per-occasion counts when `count_time_col` is given. The
  units are added up at each occasion and the variance is taken of that
  total, so long-form counts give the same `se_within` as one pooled row
  per count. Pairing is decided day by day: on a day whose units were
  not counted at the same known occasions (different times, or an `NA`
  count time), their components are added as independent, with a
  message, and every count is kept. A design that carries only a
  supplied sum of squares (`within_day_var` from `prep_counts_*()`)
  cannot recover the covariance, so the combined total is refused
  (`creel_error_within_day_unpooled`); report `by` the unit column
  instead. Per-unit results (`by = angler_type`) are unchanged.

- [`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md)
  read only the optional `"caught"` catch rows, so a creel that records
  only harvested and released fish – legal, as
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  documents – got a CWS of 0 (SE 0) for every species sought
  ([\#372](https://github.com/chrischizinski/tidycreel/issues/372)). A
  party’s catch is now its `"caught"` row when it has one and otherwise
  harvested + released, per species-interview pair, the rule
  [`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md)
  adopted in
  [\#329](https://github.com/chrischizinski/tidycreel/issues/329).
  **Numbers change** even on the shipped example data, where 10 of 18
  pairs carry no `"caught"` row: the CWS for bass moves from 0.052 to
  0.185 and for walleye from 0.462 to 0.629.
  [`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md)
  is unchanged.

- [`summarize_trips()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_trips.md)
  no longer crashes (`get1index`) when the interviews carry no trip
  duration
  ([\#372](https://github.com/chrischizinski/tidycreel/issues/372)). The
  counts are reported and `duration_stats` is `NULL` – not recorded, not
  zero.

- [`summarize_by_day_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_day_type.md)
  and
  [`summarize_boat_composition()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_boat_composition.md)
  refuse an inferred day-type column whose every value falls in a single
  month of the year when at least two months each hold more than one of
  its values
  ([\#372](https://github.com/chrischizinski/tidycreel/issues/372)). It
  is a heuristic on month incidence, so a column you know is the day
  type can always be named. Such a column is a composite stratum
  (`"04_weekday"`), and crossing it with month produced a table of
  structural zeros. Pass `day_type_col` to name the day type. A column
  you name, or one called `day_type`, is taken as stated.

## tidycreel 8.0.0 “Mooneye”

### Breaking changes

- [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  now reports a total across the sampled days, the same basis
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  uses, instead of a single average day
  ([\#363](https://github.com/chrischizinski/tidycreel/issues/363)).

  The two functions could be called on one design and returned
  quantities that differed by a factor of the number of sampled days,
  with nothing in either signature or either result to say so. On the
  package’s own aerial fixture that was 378.6 against 5092.5 — a gap a
  reader would naturally attribute to the diurnal correction the GLMM
  exists to apply. It is now 4728.6 against 5092.5, and the 7% between
  them is that correction.

  `target = "mean_day"` restores the single-day figure for anyone who
  wants it, and the basis is recorded on the result as `effort_target`,
  so which question was answered can be read off the object rather than
  inferred.

  Both targets are expectations, and both now carry a retransformation
  factor the previous code did not apply. The fitted curve is a
  fixed-effects prediction — the day whose random intercept is zero —
  which on a log link is the *median* day, not the mean. Reporting it as
  a mean understates by `exp(sigma^2 / 2)`: 4% on the package fixture,
  more where days vary more. A `mean_day` estimate is therefore about 4%
  higher than the old return value, not identical to it.

  The standard error scales with the expansion, so the CV is unchanged.
  It does not carry the uncertainty in the variance component itself,
  which makes it mildly optimistic; that is documented rather than
  hidden, and closing it needs a variance method neither the delta nor
  the bootstrap path offers.

  This does not make the GLMM usable by the total estimators. They take
  no effort argument, and every design carries strata, so they always
  multiply per-stratum effort by per-stratum CPUE while this function
  returns one ungrouped row. Connecting the two needs stratified GLMM
  estimation, which is a modelling change and is tracked separately.

- `estimate_effort_aerial_glmm(boot = TRUE)` now returns `NA` confidence
  interval bounds when a multiplier’s uncertainty was declared unknown,
  instead of an interval that quietly left it out.

  The total carries uncertainty from three places: the GLMM fit, the
  visibility correction, and the angler-to-people ratio. Declaring one
  unknown — `visibility_correction = "none"`, or an `NA`
  `angler_ratio_se` — makes the bootstrap skip that component, because
  there is nothing to draw from. The standard error already went `NA`
  for precisely that reason. The interval did not: it was built
  independently from the bootstrap quantiles and kept a value.

  What that value described was an interval conditional on the unknown
  multiplier being exact. Measured, with the same data and the same
  seed: declaring the visibility correction unknown and declaring it
  known with zero uncertainty produced bit-for-bit identical bounds of
  `[322.920, 449.732]`, distinguished only by `se` being `NA` in one and
  `33.98` in the other. “Never studied” was reported exactly as
  “studied, and found no uncertainty” — the one equivalence this package
  must never assert.

  The interval now goes `NA` alongside the standard error. The delta
  path already behaved this way, because its interval is derived from
  the SE and inherited the `NA` for free; the bootstrap path built
  quantiles independently and had to say so explicitly. The two paths
  now agree.

  The point estimate is untouched — this is a reporting change, not an
  estimation one. To get an interval back, state the correction’s
  uncertainty (`visibility_se`, `angler_ratio_se`). Declaring it known
  and zero is a claim you can make deliberately; it is just no longer
  what silence means.

### Documentation

- Examples no longer contain commented-out code. The
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  examples now run the lines they previously only showed, and
  [`get_site_contributions()`](https://chrischizinski.com/tidycreel/dev/reference/get_site_contributions.md),
  which had no runnable example, now has one. CRAN’s review of 7.0.0
  asked for this.

- The
  [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
  example and the incomplete-trips vignette restore the
  equivalence-threshold option they change.

- Four vignettes described behaviour the package does not have. Each was
  found by running the vignette and reading its own output, not by
  reading the source.

  `incomplete-trips.Rmd` told a reader whose validation had just
  **failed** to “stick with `use_trips = "complete"` (default)”. The
  default is `NULL`, and on a roving design — which is what that
  vignette is about — an unspecified `use_trips` selects the all-trip
  mean-of-ratios estimator of Hoenig et al. (1997), not complete trips.
  Following the parenthetical produced the estimator the line above it
  warned against. Measured on the example data, catch rate differs by
  30% between the two (`mean-of-ratios-cpue` at 1.257 against
  `ratio-of-means-cpue` at 0.967). The same claim appeared twice more,
  once in a code comment. All three are corrected, and a new section
  demonstrates the routing with a runnable example rather than asserting
  it.

  `aerial-glmm.Rmd` compared a one-day GLMM total against a twelve-day
  total in a table headed “side-by-side comparison”, and attributed the
  resulting 13.5x gap to the diurnal correction. The table now states
  each row’s basis, and the like-for-like rows differ by 10.8%, which is
  the diurnal correction the prose actually describes. Its “Downstream
  Estimation” section also claimed that GLMM effort “feeds directly into
  the standard downstream estimators”; it does not —
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  takes no effort argument and derives effort itself, so the section now
  says what the code does.

  `aerial-surveys.Rmd` explained that `ci_lower` / `ci_upper` “give the
  95% confidence interval” directly beneath output where both were `NA`,
  because the design declares `visibility_correction = "none"`. Both
  aerial vignettes now explain why an undeclared correction yields `NA`
  rather than a number, and where to supply `visibility_se` to get an
  interval.

  `camera-surveys.Rmd` said negative-duration rows are “set to `NA` and
  excluded from the daily sum”. They are excluded, but the day reports a
  smaller number rather than `NA` — on the package fixture one flipped
  ingress/egress pair takes a day from 11 hours to 7.75 — so the warning
  is the only place the exclusion is visible.

- The PDF reference manual builds again. Six characters across four help
  pages had no LaTeX definition under `pdflatex` — tau, kappa, pi, a
  combining macron, U+2212 minus and U+1D62 subscript i — and stopped
  `R CMD check` from producing the manual at all. They are now `\eqn{}`
  math.

- The README names vignettes rather than linking to the published
  article pages.

  Those vignettes ship inside the tarball, so
  [`vignette("bus-route-surveys")`](https://chrischizinski.com/tidycreel/dev/articles/bus-route-surveys.md)
  works from an installed package where a link to the website only works
  with a network. It also means the README no longer depends on a
  checking machine being able to reach the documentation host.

- Every exported function now has a runnable example, and nothing is
  wrapped in `\dontrun{}`.

  Seventeen exported functions had no example at all, and fourteen help
  pages wrapped theirs in `\dontrun{}`. Most of those wrappers were not
  protecting anything: six ran as written once unwrapped, and the rest
  referenced objects that were never defined — `design_a`, `my_effort`,
  `counts_df` — so the block was a sketch rather than an example. One
  demonstrated writing a CSV into the user’s working directory.

  Examples that genuinely need a suggested package are guarded with
  `@examplesIf rlang::is_installed(...)` rather than hidden:
  [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  needs lme4 and
  [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md)
  needs zipcodeR. All 125 example topics run, each in under five
  seconds.

- `DESCRIPTION` cites the methods the estimators implement — Hoenig,
  Jones, Pollock, Robson and Wade (1997) <doi:10.2307/2533116> for
  roving catch rates and Kinloch, McGlennon, Nicoll and Pike (1997)
  <doi:10.1016/s0165-7836(97)00068-4> for bus-route designs — and
  records the maintainer as copyright holder. The README shows
  [`install.packages()`](https://rdrr.io/r/utils/install.packages.html).

### Bug fixes

- Printing a
  [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
  result no longer leaves the plot margins changed for the rest of the
  session. [`print()`](https://rdrr.io/r/base/print.html) widened
  `par(mar)` to draw its scatter plot and never put it back; it now
  restores the caller’s setting on exit.

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  and
  [`simulate_creel_catch()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_catch.md)
  no longer leave the caller’s random number stream reset.

  Both called `set.seed(seed)` and never put back what was there. `seed`
  is a convenience for reproducing one simulation, not a licence to take
  over the session — but a script that seeded its own analysis and then
  called either function part-way through silently continued from *our*
  seed. Every draw after that point was determined by an argument passed
  for one function’s benefit, with nothing to say so.

  Measured: after `set.seed(999)`, the next `runif(1)` was `0.389071` on
  its own and `0.685170` with a `simulate_creel_catch(seed = 42)` call
  in between. Both now give `0.389071`.

  The stream is captured before
  [`set.seed()`](https://rdrr.io/r/base/Random.html) and restored on
  exit. A session that had never drawn at all is left without a
  `.Random.seed` again, rather than inheriting ours. Reproducibility is
  unchanged: the same seed still produces the same data, and omitting
  `seed` still consumes randomness normally.

## tidycreel 7.0.0 “Goldeye”

### Breaking changes

- Identifier columns are normalised to character at every join
  ([`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md),
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)).

  A uid is a label, not a quantity: nothing is summed or ordered by
  magnitude on it, and what it must do is join. The CSV reader infers a
  bare integer id column as numeric while a JSON API serves the same ids
  as strings, so the same survey reached a design with a numeric uid
  from one backend and a character uid from the other.

  Base R hid this — [`merge()`](https://rdrr.io/r/base/merge.html) and
  `%in%` coerce — but
  [`dplyr::left_join()`](https://dplyr.tidyverse.org/reference/mutate-joins.html)
  refuses outright with *“Can’t join `x$interview_uid` with
  `y$interview_uid` due to incompatible types”*, and
  [`identical()`](https://rdrr.io/r/base/identical.html) is silently
  `FALSE`. Anyone joining a fetched interviews frame to a fetched catch
  frame across backends hit it.

  `design$interviews`, `design$catch`, `design$lengths` and
  `design$ages` now carry character ids whatever the source gave.

  The coercion is deliberately **not**
  [`as.character()`](https://rdrr.io/r/base/character.html): R renders a
  numeric `100000` as `"1e+05"`, so a naive conversion silently rewrites
  every id at or above 1e5 — in the join key, the one column where a
  corrupted value cannot be noticed by looking at a total. Whole numbers
  go through `sprintf("%.0f", ...)`, which is exact for every value R
  can hold; a non-whole value is left alone rather than truncated into a
  collision.

- [`summarize_boat_composition()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_boat_composition.md)
  counts the events it excludes
  ([\#337](https://github.com/chrischizinski/tidycreel/issues/337)).

  A count event yields an angler-boat share only when the boats were
  counted and some were present. Both exclusions are real; both happened
  with no trace that the event had occurred.

  `keep <- (ab + nb) > 0` is `NA` when either count is `NA`, and an `NA`
  subscript does not drop a row — it selects a **phantom all-`NA` one**.
  The event survived the subset with an `NA` month and day type, and
  `aggregate(by = )` then dropped it for having an `NA` grouping value.
  Two mechanisms chained, neither visible: on a 12-day fixture, three
  unrecorded boat counts took the event total to **9** and moved a
  reported share from **73.4% to 76.7%**.

  Two new integer columns, `n_unknown_boats` and `n_nonpositive_boats`,
  close the accounting:

      n_events + n_unknown_boats + n_nonpositive_boats
        == count events in that month and day type

  A month and day type whose every event was excluded now keeps its row,
  reporting `NA` for `pct_angler_boats` rather than disappearing.

- An unrecorded grouping value is now genuinely pooled with a category
  the data already records as `"Unknown"`, rather than forming a second
  group that merely prints under the same label
  ([\#337](https://github.com/chrischizinski/tidycreel/issues/337)).

  [\#333](https://github.com/chrischizinski/tidycreel/issues/333) tracks
  missingness on an internal sentinel so a real `"Unknown"` keeps its
  own counts. Where a column holds *both*, that kept them separate
  through aggregation and then rendered both as `"Unknown"` — so one
  recorded and one unrecorded fish in the same length bin came out as
  two rows reading `N = 1` and 50% each, instead of one reading `N = 2`
  and 100%. The warning already emitted for this case says the counts
  are pooled; now they are.

- [`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md)
  and
  [`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md)
  exclude interviews whose sought species was not recorded, and report
  how many
  ([\#336](https://github.com/chrischizinski/tidycreel/issues/336)).

  The numerator counts fish of the species the party was targeting. With
  no target recorded nothing in the catch table can match, so such an
  interview fell through the join exactly as a party that caught none of
  its target does — and was scored the same way, as a **zero**. That
  asserted these parties caught none of something nobody recorded, and
  it dragged down every group they belonged to.

  Measured on the shipped example data, blanking the sought species on 7
  of 22 interviews: the boat group’s `mean_rate` went from **0.393 to
  0.254**, a 35% drop, with **`N` unchanged at 9**. No row was dropped,
  no group was missing and nothing warned — which made it harder to see
  than [\#333](https://github.com/chrischizinski/tidycreel/issues/333),
  where at least something disappeared.

  An interview whose **effort** was not recorded is treated the same
  way, for the same reason: a rate needs an effort to divide by. One
  unrecorded effort used to turn the whole group’s mean into `NA` —
  [`mean()`](https://rdrr.io/r/base/mean.html) of anything containing an
  `NA` is `NA` — while `N` went on counting it. Those interviews are now
  excluded and counted in `n_unknown_effort`, and the group keeps a real
  rate from the rest.

  Interviews whose effort is **not positive** are counted too, in
  `n_nonpositive_effort`
  ([\#339](https://github.com/chrischizinski/tidycreel/issues/339)). A
  zero is a real record — a party interviewed before it started fishing
  — and a negative one is a data error that
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  already warns about; neither yields a rate, and both used to be
  dropped with no trace at all. A table could report 20 of 22 interviews
  with nothing in it to say the other two existed.

  Four changes to the returned table:

  - a new integer column **`n_unknown_target`**;

  - a new integer column **`n_unknown_effort`**;

  - a new integer column **`n_nonpositive_effort`**;

  - **`N` now counts the interviews that produced a rate**, not every
    interview in the group. The accounting closes exactly:

        N + n_unknown_target + n_unknown_effort + n_nonpositive_effort
          == interviews in the group

    The three exclusion counts are mutually exclusive, in that
    precedence, so an interview missing more than one thing is counted
    once.

  The estimand is now *the rate among parties with a known target*. That
  equals the rate among all parties only if the target went unrecorded
  independently of what was caught — an assumption about the data, not
  the code, which is why the count is reported beside every rate instead
  of the exclusion being silent.

  A party that genuinely caught none of a **recorded** target is a real
  zero and still counts, per
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md).
  A group with no interview left to rate keeps its row, reporting `NA`
  for `mean_rate`, `se` and the interval.

### Bug fixes

- The Calamus 2016 validation fixture ships again, so the tests that
  depend on it can run
  ([\#337](https://github.com/chrischizinski/tidycreel/issues/337)
  follow-up).

  It lived under `inst/extdata/`, which `.Rbuildignore` excludes — a
  correct exclusion when that directory held 17 MB of real waterbody
  data and a `pdfs/` directory of published journal articles. Those are
  long gone; `inst/extdata/` was down to the 32 KB fixture alone, so the
  exclusion had stopped protecting anything and was only withholding the
  one file it should have shipped.

  The consequence was invisible. `tidycreel.connect`’s
  `test-composition-calamus.R` resolves the fixture through
  [`system.file()`](https://rdrr.io/r/base/system.file.html), so all
  eight of its tests skipped on every run, in CI included — and they are
  that package’s only end-to-end assertions against real reference
  numbers. That took connect from **437 passing with 9 skips** to **461
  with 1**. (Stated as the delta rather than a running total: a current
  count written into a release note is wrong by the next release.)

  The fixture moved to `inst/calamus-2016/` rather than un-ignoring
  `inst/extdata/`, so the directory-level guard stays in place: anything
  dropped in there later still cannot reach a build.

- `summarize_length_freq(by = )` keeps every fish
  ([\#337](https://github.com/chrischizinski/tidycreel/issues/337)).

  `stats::aggregate(by = )` drops every row whose grouping value is
  `NA`, so a length record with no recorded value for a `by` column left
  the distribution entirely — taking its weight with it. Measured on the
  shipped example data, blanking `species` on 6 of 20 length rows took
  the total from **37 fish to 26**: more than six, because a binned
  release row carries a *count* rather than one fish.

  The ungrouped total was never affected, which is what kept this
  invisible — and is why the existing tests could not fail on it.

  An unrecorded grouping value is now reported under `"Unknown"`, sorted
  last, as it is in the six functions
  [\#333](https://github.com/chrischizinski/tidycreel/issues/333) swept.
  This is the last of that class:
  [\#333](https://github.com/chrischizinski/tidycreel/issues/333) could
  not reach this function because its `by` selects columns of the
  lengths frame, and no fixture built from the shipped data got that
  far.

- [`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md)
  and
  [`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md)
  no longer fail with `non-numeric argument to binary operator` when
  every sought species is unrecorded
  ([\#336](https://github.com/chrischizinski/tidycreel/issues/336)).

  Comparing anything with `NA` yields `NA`, and an `NA` subscript
  selects a phantom all-`NA` row rather than nothing
  ([\#324](https://github.com/chrischizinski/tidycreel/issues/324)’s
  shape). Those phantoms made the filtered frame look non-empty, so the
  aggregate returned zero rows with a logical key and the join produced
  a non-numeric target count that failed later, naming nothing the
  caller had set. The comparison now tests the sought species for `NA`
  explicitly.

- The two rate functions share one implementation of their grouping,
  rate and interval steps
  ([\#336](https://github.com/chrischizinski/tidycreel/issues/336)).
  Those steps were byte-identical copies in both, which is how a seam
  fixed in one twin comes to survive in the other.

- Six summary functions dropped an interview whose grouping value was
  not recorded, out of its own row and out of the total
  ([\#333](https://github.com/chrischizinski/tidycreel/issues/333)).

  [`table()`](https://rdrr.io/r/base/table.html) and
  `stats::aggregate(by = )` both discard every record whose grouping
  value is `NA`.
  [`summarize_by_angler_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_angler_type.md),
  [`summarize_by_method()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_method.md),
  [`summarize_by_species_sought()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_species_sought.md),
  [`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md),
  `summarize_cws_rates(by = )` and `summarize_hws_rates(by = )` all
  grouped that way, so an interview with no recorded angler type, method
  or sought species left the table entirely. `sum(N)` silently stopped
  equalling the number of interviews attached to the design, and nothing
  errored or warned.

  Measured on the shipped example data, blanking 7 of 22 interviews:
  every one of the six went from accounting for 22 interviews to 15, and
  [`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md)
  lost two whole rows. The groups that survived lost their own members,
  so this was never only a missing row — in
  `summarize_cws_rates(by = "angler_type")` the boat group’s mean rate
  moved from **0.393 to 0.762**, because the interviews that vanished
  were the ones holding it down.

  An unrecorded grouping value is now reported under `"Unknown"`, sorted
  last, matching
  [`summarize_by_zip()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_zip.md)
  and
  [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md),
  which have always done this. `"Unknown"` labels the absence; it is
  never a category anyone selected, and nothing is imputed. (The
  survey-weighted estimators use `<unknown>` via `group_value_labels()`;
  the two conventions still differ.)

  This is the [`svyby()`](https://rdrr.io/pkg/survey/man/svyby.html)
  sweep of
  [\#321](https://github.com/chrischizinski/tidycreel/issues/321)
  reaching the functions that sweep could not see: these group with base
  R, not [`survey::svyby()`](https://rdrr.io/pkg/survey/man/svyby.html).

- [`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md)
  reports `NA`, not `0`, where success cannot be determined
  ([\#333](https://github.com/chrischizinski/tidycreel/issues/333)).

  A party is successful when it caught some of the species it *sought*.
  Where the sought species was not recorded there is nothing to compare
  the catch against, so `N_successful` and `percent` are now `NA` for
  those rows rather than `0` and `0.0%`, which asserted that the parties
  had failed. `N_total` still counts them: the interviews happened.

  An unrecorded **angler type** is a different case and is not blanked —
  the sought species is known, so whether it was caught is knowable, and
  only the reporting group is unknown. Those rows carry real counts.

- `summarize_cws_rates(by = )` and `summarize_hws_rates(by = )` report
  `NA`, not `0`, for a group whose sought species was not recorded
  ([\#333](https://github.com/chrischizinski/tidycreel/issues/333)).

  The numerator counts fish of the species the party was targeting. With
  no target recorded there is nothing to count, and the upstream fill
  made that count `0` — so the group reported a mean rate of exactly
  `0.000`, asserting that these parties caught none of their target.
  Grouping by anything else leaves the rate determinable, because the
  catch and effort are the interviews’ own, and those groups are
  unaffected.

- Missingness is tracked internally rather than inferred from the
  `"Unknown"` label, so a category genuinely recorded as `"Unknown"`
  keeps its own counts
  ([\#333](https://github.com/chrischizinski/tidycreel/issues/333)). A
  sought species the interviewer recorded as unknown is a real answer,
  not a missing one. A column holding both unrecorded values and the
  literal value `"Unknown"` now warns, because the two are pooled into
  one row and cannot be told apart in the output.

- [`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md)
  no longer dies inside base R when a grouping column is entirely
  unrecorded
  ([\#333](https://github.com/chrischizinski/tidycreel/issues/333)).
  [`aggregate()`](https://rdrr.io/r/stats/aggregate.html) returned a
  zero-row frame and the failure surfaced as
  `replacement has 1 row, data has 0`, naming nothing the caller had
  set.

- [`summarize_successful_parties()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_successful_parties.md)
  now reads
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)’s
  catch-type model, so a party that recorded only `harvested`/`released`
  rows counts as successful
  ([\#329](https://github.com/chrischizinski/tidycreel/issues/329)).

  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  documents the `caught` row as **optional**: when a pair has none, its
  total catch is `harvested + released`. This function held a private
  copy of the rule with no such fallback — it asked whether a `caught`
  row existed, full stop — so a party that recorded only its
  dispositions was reported as **unsuccessful while its own harvest was
  positive**.

  **This was live on the package’s own example data.** Four
  species-interview pairs in `example_catch` record dispositions and no
  `caught` row — interviews 11, 12 and 14 for walleye, and 13 for bass.
  All four demonstrably caught the species they sought, and all four
  were counted as failures. The successful party total on the shipped
  data was **6; it is 10**.

  Dropping every `caught` row — which the documentation says is legal,
  and which leaves each pair’s harvested and released rows untouched —
  previously took the total from 6 to **zero**, with every reported rate
  reading 0.0%. It now changes nothing, which is the property that makes
  the rule real.

  A recorded catch of zero still counts as unsuccessful: that is data,
  not an absence. The fallback now comes from
  `species_counts_per_interview()`, the package’s one implementation of
  the catch-type rule, applied per species-interview pair
  ([\#318](https://github.com/chrischizinski/tidycreel/issues/318),
  [\#320](https://github.com/chrischizinski/tidycreel/issues/320)).

  This was
  [\#317](https://github.com/chrischizinski/tidycreel/issues/317)’s
  ninth instance and the last one outstanding; that defect class is now
  closed.

## tidycreel 6.0.0 “Blue Catfish” (2026-09-11)

A large release, and a breaking one. The theme running through most of
it is a single defect class: a quantity that was **unknown** or
**absent** was allowed to behave like a **zero** or like nothing at all.
Every instance produced a plausible number, no error and no warning.

### Highlights

**Numbers that move, and why:**

- **Grouped estimates gain rows.**
  [`survey::svyby()`](https://rdrr.io/pkg/survey/man/svyby.html) drops
  rows whose `by=` value is `NA`, so any grouping column with a missing
  value silently lost those records. `estimate_total_catch(by = zone)`
  reported 565.2 fish against an ungrouped 784.6 — **28% of the catch
  missing** from a table that read as complete. Every grouped estimator
  now reports the unknown group, so the parts sum back to the whole
  ([\#317](https://github.com/chrischizinski/tidycreel/issues/317),
  [\#321](https://github.com/chrischizinski/tidycreel/issues/321)).

- **Length-based standard errors get larger.** The bins’ covariance
  matrix was discarded, and
  [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md),
  [`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md)
  and
  [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
  each rebuilt a variance assuming the bins were independent.
  [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md)
  reported a standard error **32% below** an independently computed
  [`survey::svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html)
  reference; it now reproduces that reference exactly. `compliance_se`,
  `mean_length_se` and `biomass_se` all change. **Point estimates do not
  move**
  ([\#311](https://github.com/chrischizinski/tidycreel/issues/311)).

- **[`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  refuses an unknown count.** `count = NA` was accepted and read as a
  genuine zero everywhere downstream — the unknown and the zero produced
  byte-identical output. Now an error
  ([\#324](https://github.com/chrischizinski/tidycreel/issues/324)).

- **Length and age totals are on a catch basis.** They previously
  expanded the measured subsample as if it were a census. Ratios were
  right; totals were not
  ([\#310](https://github.com/chrischizinski/tidycreel/issues/310)).

If you pin any standard error from the length or age path, or read any
grouped table, re-run before comparing to earlier output.

### Breaking changes

- Grouped effort now reports an **unknown group** instead of dropping
  it, and refuses a supplied within-day variance that is `NA`
  ([\#317](https://github.com/chrischizinski/tidycreel/issues/317)).

  Two separate ways an unknown quantity was behaving like nothing at
  all.

  **The unknown group.**
  [`survey::svyby()`](https://rdrr.io/pkg/survey/man/svyby.html) drops
  rows whose `by=` value is `NA`, with no warning and no row in the
  result. The effort did not move anywhere else — it simply stopped
  being reported, so the grouped parts no longer summed to the ungrouped
  whole. On a design whose gear was unrecorded on three days,
  `estimate_effort(by = gear)` returned groups totalling 662.5
  angler-hours against an ungrouped total of 773: **110.5 hours, 14% of
  the fishery, gone silently**. With within-day variance attached the
  same request instead died with a bare
  `missing value where TRUE/FALSE needed`, because the two sides of the
  variance match built their group keys with different base idioms.

  `NA` is now a group like any other here, exactly as it already is on
  the interview side. Its row appears with its own estimate, standard
  error and `n`, and the parts sum back to the whole. A group genuinely
  labelled `"NA"` remains a **different** group — the two collided under
  [`paste()`](https://rdrr.io/r/base/paste.html), which renders a
  missing value as the string `"NA"`, and that collision also made
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  report such a row as a repeated sampling unit.

  **The supplied variance.**
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  accepts a precomputed `within_day_var` column and validated nothing
  about it. The consumer reads a missing value as *“this unit had a
  single count, so its within-day term is zero”* — true for a unit
  absent from the table, false for one present with an unknown sum of
  squares. Three unknown PSUs took `se_within` from 26.46 to 23.45 and
  the reported SE from 29.56 to 26.90, with no warning. Supplying `NA`
  in `within_day_var` or `n_counts` now raises
  `creel_error_na_within_day_var`: an unknown variance component is not
  a zero one, and this table cannot carry the difference.

  The party-size expansion component travels with it. That producer
  keyed its groups with the old idiom, so an unknown group matched
  nothing and the consumer read “no match” as *“this group contributed
  no expanded boats”* — a confident zero in place of a real component.
  Caught by the ensemble review: the unknown group’s `se_expansion` was
  `0.0` where it is `0.8`.

  **Grouped effort results gain a row** wherever a grouping column
  contains `NA`, and a counts table supplying `NA` in either within-day
  column is now rejected at attach time rather than silently
  understating the SE.

  The sweep over the remaining grouped estimators followed in
  [\#321](https://github.com/chrischizinski/tidycreel/issues/321),
  below.

- The length bins’ **covariance now reaches the ratio consumers**, which
  were reporting standard errors up to a third too small
  ([\#311](https://github.com/chrischizinski/tidycreel/issues/311)).

  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) over
  the bin columns estimates a full covariance matrix, and
  `two_phase_rescale()` propagates it. It then died at the
  [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
  seam, and
  [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md),
  [`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md)
  and
  [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
  each rebuilt a variance from the **diagonal alone** — the quadratic
  form with every off-diagonal set to zero.

  The bins are a partition of the same fish, clustered within interviews
  and rescaled onto a single reported total, so they are strongly
  dependent. On the package’s own example data the maximum off-diagonal
  correlation is **1.0**. Against a
  [`survey::svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html)
  reference built independently in base R:

  |  | proportion | SE |
  |----|----|----|
  | [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md), before | 0.5714286 | **0.1422436** |
  | [`svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html) reference | 0.5714286 | 0.2093703 |
  | [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md), now | 0.5714286 | **0.2093703** |

  The point estimates agreed all along — only the uncertainty was wrong,
  which is why nothing looked wrong. The package standard error was
  **32% too small**, on a proportion that gets compared against a legal
  size limit.

  All three consumers now take the quadratic form against the full
  matrix, and
  [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md)
  reproduces the independent reference exactly. The matrix travels as an
  attribute keyed by reported group, with bin labels as dimnames, so a
  consumer aligns to it **by bin** rather than by position — a caller
  who keeps a subset of rows gets that subset’s block rather than a
  misaligned one.

  When the matrix is unavailable — an object from an older version, or
  one subsetted in a way that dropped the attribute — the independence
  form is used and a `creel_warning_bin_vcov_unavailable` warning says
  so. An absent covariance is unknown, not zero; falling back in silence
  would restore the defect by the back door.

  [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
  was the one consumer that documented the omission. It is no longer an
  omission, and its `@details` now says so, as do the other two.

  Note for anyone pinning these numbers: **`compliance_se`,
  `mean_length_se` and `biomass_se` all change**, and in the direction
  of being larger. The point estimates do not move.

- [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  now **refuses an unknown count**, which was indistinguishable from a
  genuine zero everywhere downstream
  ([\#324](https://github.com/chrischizinski/tidycreel/issues/324)).

  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  documents that an angler who caught none of a species need not appear
  in the catch table at all. Every consumer therefore reads a *missing
  row* as a catch of none. That reading is right for an absent row and
  wrong for a row that is present but carries `NA`, and nothing could
  tell the two apart: the summaries left-join the catch table onto the
  interviews and fill the join miss with zero, which swallowed the `NA`
  along with it.

  Changing a single harvested count on the package’s own example data:

  | that pair’s count | [`summarize_hws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_hws_rates.md) | `se` |
  |----|----|----|
  | `5` (known) | 0.2332251 | 0.07883204 |
  | `NA` (**unknown**) | **0.1682900** | **0.05512425** |
  | `0` (genuine zero) | **0.1682900** | **0.05512425** |

  The unknown and the zero produced **byte-identical output** — the rate
  understated and the confidence interval narrowed, with no error and no
  warning.

  `count` may no longer contain `NA` (CATCH-07, class
  `creel_error_na_catch_count`). Refused at entry rather than repaired
  downstream, for the same reason
  [\#322](https://github.com/chrischizinski/tidycreel/issues/322)
  refuses an `NA` `within_day_var`: the consumers’ reading of a join
  miss is correct exactly when the table carries no unknowns, so this is
  the one place that can make it true.

  It also removes two accidents in the `caught >= harvested + released`
  check (CATCH-04). An unknown **harvested** count was zeroed by that
  check’s own `sub_total` fill and so passed in silence. An unknown
  **caught** count made the comparison evaluate to `NA`, and indexing a
  data frame with `NA` yields a *phantom* all-`NA` row — so it did
  abort, but for the wrong reason, naming the offending pair as
  `"NA/NA"` and telling the user nothing about which row to fix. Both
  are now unreachable, and the refusal names the real pair.

  The distinction this protects is pinned in both directions: an
  interview absent from the catch table still reads as a zero, exactly
  as documented.

  Note that *dropping* a row states something rather than nothing. A
  dropped `"harvested"` or `"released"` row means none of that
  disposition; a dropped `"caught"` row makes total catch derive from
  `harvested + released` instead. The error message says which, so the
  remediation it suggests is not itself a silent change of claim.

- Every remaining grouped estimator now reports the **unknown group**
  too, and the ratio-estimation sample-size floor is applied to it
  ([\#321](https://github.com/chrischizinski/tidycreel/issues/321)).

  [\#317](https://github.com/chrischizinski/tidycreel/issues/317) fixed
  grouped effort.
  [`survey::svyby()`](https://rdrr.io/pkg/survey/man/svyby.html) drops
  rows whose `by=` value is `NA` with no warning and no row, and the
  other grouped estimators reached it through their own paths, so each
  one went on dropping the group silently. The parts stopped summing to
  the whole in three different places:

  - **Interview-side rates.** With gear recorded on 32 of 48 complete
    trips, `estimate_catch_rate(by = gear)` and
    `estimate_harvest_rate(by = gear)` reported those 32 and said
    nothing at all about the other 16 — a third of the sample.
  - **Product totals.** `estimate_total_catch(by = zone)` on counts
    whose zone was unrecorded on a third of the days returned **565.2
    fish against an ungrouped 784.6 — 28% of the catch missing**, in a
    table that reads as complete.
  - **Bus-route.** Grouped effort reported 1,928.7 of 2,997.0 expanded
    angler-hours, and grouped catch 1,569.2 of 2,618.9. The `proportion`
    column, whose denominator always included the unknown group, quietly
    summed to 0.64 — the one visible trace, in a column nobody reads as
    a completeness check.

  Two seams behind those numbers were worse than the missing rows:

  **The sample-size floor never saw the unknown group.** `n >= 10` per
  group was counted with `aggregate(.count ~ ., ...)`, whose formula
  method drops `NA` rows — so a grouped ratio request was admitted or
  refused on a denominator that had silently lost interviews. The floor
  now counts on the group key, and an unknown group must clear the same
  `n >= 10` as any other.

  **A second private copy of the key rule.** `expansion_stratum_key()`
  built its own key with [`paste()`](https://rdrr.io/r/base/paste.html),
  which renders a missing value as the literal string `"NA"` — so an
  unknown stratum and a stratum genuinely labelled `"NA"` received the
  same key and had their party-size expansion components pooled, with
  the total still looking right. It now delegates to `group_key()`, the
  package’s one answer to that question.

  **Grouped results gain a row** wherever a grouping column contains
  `NA`, in
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md),
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and the bus-route effort, catch-total and catch-rate paths. A grouped
  ratio request whose unknown group falls below `n >= 10` now errors
  where it previously returned an estimate for the other groups.

  **A reported grouping column keeps its own type.** Making the unknown
  group survive [`svyby()`](https://rdrr.io/pkg/survey/man/svyby.html)
  means promoting the column to a factor — but only when it contains a
  missing value, so the same estimator on the same column returned a
  factor when something was unknown and a numeric when nothing was, and
  `depth > 15` or `depth + 1` on the result worked only in the second
  case. The factor is an implementation detail of the
  [`svyby()`](https://rdrr.io/pkg/survey/man/svyby.html) call and is now
  undone on the way out: the unknown group comes back as an `NA` of the
  column’s own type, which is exactly what that column can say about a
  group whose value was never recorded. This also repairs the grouped
  effort path shipped under
  [\#317](https://github.com/chrischizinski/tidycreel/issues/317).

  A column supplied as a factor comes back as that factor too, with its
  own levels and its `ordered` class, and with a **true** `NA` rather
  than the promoted [`addNA()`](https://rdrr.io/r/base/factor.html)
  level — so `is.na(result$group)` finds the unknown row for a factor
  exactly as it does for every other type.

  Undoing it exposed a defect the factor had been hiding. The stratified
  product sum aggregated with `aggregate(cbind(...) ~ ., ...)`, whose
  formula method drops `NA` rows — so an unknown group was dropped from
  the product sum outright. It had survived only because an
  [`addNA()`](https://rdrr.io/r/base/factor.html) level is not
  [`is.na()`](https://rdrr.io/r/base/NA.html) at the integer level, so
  the formula method could not see it. That aggregation now splits on
  the group key, which does not depend on the column’s type at all.

  **The sample-size floor’s message names the unknown group.** Its
  bullets were built with `paste0(by_vars, "=", vals)`, which renders a
  missing value as the literal string `"NA"` — the very label a group
  may genuinely carry. A design with both produced two bullets that both
  read `Group gear=NA: n=6`, with no way to tell which group had failed.
  An absent value now reads `gear=<unknown>`.

  Two estimators named in the issue turned out **not** to be reachable,
  and are recorded here so the question is not re-opened: the camera
  path groups by strata rather than by a user variable, and
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  rejects an `NA` stratum at Tier 1; the aerial path calls
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) and
  supports no `by=` at all. The sectioned paths group by a registered
  section, and
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  rejects an unregistered `NA`.

- Species-level catch now reads
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)’s
  catch-type model **per species-interview pair**, as that model is
  documented, instead of once per species across the whole catch table
  ([\#318](https://github.com/chrischizinski/tidycreel/issues/318)).

  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  states the rule per pair: a `"caught"` row is the pair’s total and is
  optional, and *when it is absent, total catch is inferred as
  `harvested + released`*. CATCH-04 enforces
  `caught >= harvested + released` for each pair. The code applied that
  rule table-wide instead — it asked whether a `"caught"` row existed
  *anywhere* for the species, and if one did, every other pair holding
  only `harvested`/`released` rows read as a catch of **zero**, while
  its own harvest stayed positive.

  On the package’s own example data that made reported harvest exceed
  reported catch for all three species — walleye 33 caught against 55
  harvested plus released, bass 10 against 25, panfish 7 against 13. No
  error, no warning, and the contradiction CATCH-04 rejects row by row
  was reintroduced at the total.

  **Species catch totals rise** wherever a catch table mixes the two
  shapes. This reaches `estimate_total_catch(by = species)`, the species
  CPUE path, exploitation rate (which divides harvest by catch), and the
  bus-route equivalents, all of which read the same helper. Tables
  recording `"caught"` rows for every pair, or none at all, are
  unaffected — the old rule and the new one agree there, which is why no
  existing test moved.

  An interview absent from the catch table entirely still counts as zero
  for that species.
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  documents that too, and the two absences are different: a missing row
  means the angler caught none, while a missing `"caught"` row alongside
  recorded dispositions is an instruction to derive.

  This is the eighth instance of the pattern tracked in
  [\#317](https://github.com/chrischizinski/tidycreel/issues/317) — a
  quantity that is unknown or absent behaving like a zero.

- [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
  and
  [`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
  now read the same per-pair rule when they build the reported total
  they scale onto, and they refuse per **group** rather than per species
  ([\#317](https://github.com/chrischizinski/tidycreel/issues/317)).

  Both distributions are rescaled onto a design-estimated reported total
  (see [\#310](https://github.com/chrischizinski/tidycreel/issues/310)
  below). That total was built by a second, private copy of the
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md)
  catch-type model — the table-wide copy
  [\#318](https://github.com/chrischizinski/tidycreel/issues/318)
  removed everywhere else. A species with a `"caught"` row on any one
  interview therefore had every other interview’s harvested/released
  rows read as a catch of zero, and the distribution was scaled onto the
  understated total. On the package’s own example data, grouping a catch
  distribution by species and an interview attribute returned totals
  built from the `"caught"` rows alone: 7 / 18 / 5 / 15 where the
  reported catch is 10 / 28 / 18 / 27.

  The refusal moved with it. When no reported rows exist, these
  functions abort rather than scale onto zero — but the test asked
  whether the *species* had rows anywhere in the catch table. A group
  whose own interviews reported nothing still passed, because some other
  group’s interviews carried the species, and its measured fish were
  scaled onto a total of **zero** with no warning. The test is now
  whether any of the group’s own interviews records the species — on the
  key, not the value, so a recorded count of zero is still data.

  **Grouped length and age distribution totals rise** wherever a catch
  table mixes the two shapes, and a group that reports nothing of its
  own now raises `creel_error_no_rescale_total` instead of returning
  zeros. Shares (`percent`) are unaffected. The refusal message now
  names the group, not only the species.

  This is
  [\#317](https://github.com/chrischizinski/tidycreel/issues/317)’s own
  finding 7 — the same “absent behaves like a zero” pattern, in the
  rescaling path.

- [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
  and
  [`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
  now scale their totals onto the design-estimated **reported catch**
  instead of expanding the measured subsample
  ([\#310](https://github.com/chrischizinski/tidycreel/issues/310)).

  Lengths and ages are read from a subsample of the catch. Expanding
  that subsample through the interview design estimated *the total
  number of fish that happened to be measured* — on the package’s
  example data, 14 against a reported harvest of 77, with no error and
  no warning.
  [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
  multiplies those counts by weight-at-length and calls the result total
  biomass, so a headline number was low by whatever fraction of the
  catch got measured. Measuring every fish twice doubled the reported
  biomass.

  The estimator is now two-phase (double sampling, Cochran 1977 §12.9 —
  the structure already used for the camera calibration ratio): the bin
  proportion among measured fish, scaled by the reported total. Both
  parts come from one
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html)
  call, so the bin-to-total covariance is estimated rather than assumed
  away, and the standard error is the delta method over it.

  **`estimate`, `se` and the confidence bounds change value**, as does
  every column of
  [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md).
  `percent` and `cumulative_percent` do not: a share is invariant to how
  many fish were measured, which is why the shape of the distribution
  was always right and only its level was wrong.

  [`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md)
  and
  [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md)
  keep their **point estimates** for the same reason — both are ratios.
  Their standard errors do move, because the per-bin standard errors
  they read now carry the reported total’s variance through the delta
  method rather than being a pure rescaling of the old ones: on the
  example data `mean_length_se` goes 40.04 to 37.88 and `compliance_se`
  0.1554 to 0.1422. The cross-bin covariance those two still assume away
  is a separate defect, tracked as
  [\#311](https://github.com/chrischizinski/tidycreel/issues/311).

  Two consequences for existing code. Grouping by species now
  **requires**
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  because only that table is species-resolved and scaling one species by
  the all-species total would be worse than refusing. And a design with
  no matching total — a harvest distribution with no `harvest =`
  supplied to
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  — is now an error rather than a subsample total.

  Every call that rescales warns, naming the measured total, the
  reported total and the factor between them.

- `targeted = FALSE` on a `by = species` request now tests that species’
  own catch, not the total catch, under the mean-of-ratios estimator
  ([\#304](https://github.com/chrischizinski/tidycreel/issues/304)).

  `targeted = FALSE` is documented as excluding zero-catch trips so that
  the result is the rate among trips that caught the species. The
  exclusion ran inside the mean-of-ratios branch, above the species
  split, and tested the design’s total catch column. A trip that caught
  one fish of any species therefore counted as non-zero however many of
  the requested species it held, so on a survey where every interview
  caught something the argument excluded nothing at all and returned the
  untargeted rate with no warning:

  ``` r

  # before: identical to the digit
  estimate_catch_rate(design, by = species, estimator = "mor", targeted = TRUE)
  estimate_catch_rate(design, by = species, estimator = "mor", targeted = FALSE)
  ```

  Both the exclusion and the accompanying “\>70% of trips have zero
  catch” mis-specification warning now test the species’ own zero-filled
  count, which is the only reading that makes sense for a per-species
  rate. The regression estimator already did this
  ([\#290](https://github.com/chrischizinski/tidycreel/issues/290)); the
  two now agree.

  Three consequences for existing calls:

  - `targeted = FALSE` with `by = species` under `"mor"`/`"mortr"`
    returns different numbers. It previously returned the fishery-wide
    rate, so no caller loses a correct estimate — but any recorded
    output changes.
  - On a sparse species the surviving trips can fall below the `n >= 10`
    ratio floor, so a call that silently returned a number now aborts.
    That is the intended trade: a targeted rate from a handful of trips
    is not estimable, and an error naming the sample size is preferable
    to an untargeted number wearing a targeted label.
  - `targeted = TRUE` (the default) emits the mis-specification warning
    per species where it previously could not fire. **No estimate
    produced with default arguments changes.**

  `estimator = "ratio-of-means"` continues to ignore `targeted`, as
  documented.

- Sectioned results now report their sections under the column the
  design registered, instead of a hardcoded `section`
  ([\#282](https://github.com/chrischizinski/tidycreel/issues/282)).

  `add_sections(section_col = )` lets a design name its section column
  whatever the survey calls it, but every sectioned estimator returned a
  column literally named `section` regardless. On a design registered
  with `section_col = reach`:

  ``` r

  # design registered with section_col = reach
  names(estimate_catch_rate(design))
  # before: "section" "estimate" "se" ...
  # after:  "reach"   "estimate" "se" ...
  ```

  The result could not be joined back to the caller’s own section table
  by name, and it disagreed with the package’s own error message:
  `by = reach` is refused with “reach is already how the result is
  split” while no output column was named `reach`. It was also
  inconsistent with grouped results, which have always echoed the
  caller’s column — `by = day_type` returns a `day_type` column.

  This affects all seven sectioned paths:
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md),
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md),
  and the three `estimate_total_*()`. The lake-wide aggregate row is
  unchanged in substance — `.lake_total` is a *value* in the section
  column, so it now appears under the caller’s name too.
  `prop_of_lake_total` and `se_prop_of_lake_total` are not caller
  columns and keep their fixed names.

  **A design whose section column is already called `section` is
  completely unaffected**, which is every fixture in this repo and the
  common case. That is also why no existing test could catch this: with
  `section_col == "section"` the hardcoded name and the correct name are
  the same string. The new tests use a fixture that names the column
  something else, so they can fail.

  Code that reads `est$section` on a design registered under a different
  name should read `est[[design$section_col]]`.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now takes one long-form `counts` table plus a `frame_col` naming the
  column that partitions it, instead of two pre-split tables named
  `access_data` and `roving_data`
  ([\#248](https://github.com/chrischizinski/tidycreel/issues/248)). The
  two `*_fraction` arguments are replaced by a single `fraction`, a
  named list with one entry per frame.

  ``` r

  # before
  as_hybrid_svydesign(
    access_data = boat, roving_data = bank, calendar = cal,
    access_fraction = c(weekday = 0.5), roving_fraction = c(weekday = 0.4),
    trips_disjoint = TRUE
  )

  # after
  as_hybrid_svydesign(
    counts, frame_col = "angler_type", calendar = cal,
    fraction = list(boat = c(weekday = 0.5), bank = c(weekday = 0.4)),
    trips_disjoint = TRUE
  )
  ```

  The arguments borrowed the **interview** vocabulary for something that
  is not an interview mode. Access and roving describe how anglers are
  interviewed and select the catch-rate estimator; tidycreel carries
  that axis on `add_interviews(interview_type =)`. What this function
  combines are disjoint **count frames**, usually angler-type domains.
  Pope et al. (Chapter 17) carry exactly this as an `anglerType` column
  beside the stratum, which is what `frame_col` now names, and taking a
  partitioning column rather than pre-split tables is how the rest of
  the package already works.

  The frame labels now come from the data, so the design speaks the
  caller’s vocabulary. `attr(design, "component_col")` names the frame
  column, and the design data carries that column unchanged rather than
  a renamed copy.

  **The two-frame ceiling is gone**: three or more frames stratify,
  expand and weight exactly as two did. Nothing in the arithmetic was
  ever limited to two.

  A frame label that is missing, and a `frame_col` holding fewer than
  two distinct frames, are both refused rather than silently forming a
  stratum. The repeated-day refusal is now keyed on the frame as well as
  the date and stratum, so frames sampling a shared date are not
  mistaken for repeat counts.

  Two further refusals come with the caller-supplied labels. The
  internal stratum key is `paste(stratum, frame, sep = ".")`, so a `.`
  inside either value can make two different combinations land on one
  key – stratum `"a"` with frame `"b.c"` and stratum `"a.b"` with frame
  `"c"` both give `"a.b.c"` – which `survey` would pool into one
  stratum, counting `n_h` over the union of their sampled dates and
  getting the day expansion and the fpc wrong for both. Ambiguous keys
  are now named and refused; a `.` that cannot collide is still allowed.
  A `fraction` entry naming a frame absent from the data, naming one
  frame twice, or naming one stratum twice inside a frame’s vector, is
  also refused rather than silently ignored, since each leaves the
  caller believing a fraction was applied that never was.

- The `method` on a sectioned catch rate now names the estimator that
  produced it
  ([\#284](https://github.com/chrischizinski/tidycreel/issues/284)).
  `estimate_catch_rate_sections()` passed the caller’s estimator down
  and computed with it, then labelled every result
  `"ratio-of-means-cpue-sections"` whatever had run, so a mean-of-ratios
  rate reported a ratio-of-means name – and that is the roving default,
  because the auto-route resolves to `"mor"` with no argument from the
  caller. A sectioned MOR catch rate is now
  `"mean-of-ratios-cpue-sections"`, or
  `"mean-of-ratios-truncated-cpue-sections"` when `estimator = "mortr"`.
  Code matching on `method` for sectioned catch rates should expect the
  new values. No estimate changes; the numbers were already
  mean-of-ratios.

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  gained an `estimator` argument and now resolve it from the design’s
  `interview_type`, matching
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  gained `estimator` and `truncate_at` and follow their own rate
  functions through the resolver added in
  [\#268](https://github.com/chrischizinski/tidycreel/issues/268)
  ([\#271](https://github.com/chrischizinski/tidycreel/issues/271)).

  **Harvest and release rates and totals on a roving design change by
  default.** Where neither `use_trips` nor `estimator` is specified and
  the design was built with `add_interviews(interview_type = "roving")`,
  all four now use all trips with the truncated mean-of-ratios
  estimator. Previously mean-of-ratios HPUE and RPUE existed nowhere
  outside the bus-route path: the standard internals were ratio-of-means
  only, so a roving survey got a mean-of-ratios catch rate and a
  ratio-of-means harvest rate off one design, with no message.

  Hoenig et al. (1997) recommend the truncated mean of ratios for a
  roving survey because the clerk intercepts trips mid-stream. That
  argument is about the interview, not about which fish are counted —
  harvest and release are recorded in the same interception and are
  length-biased the same way.

  To keep the previous numbers, pass `use_trips = "complete"` or
  `estimator = "ratio-of-means"`; naming either one suppresses the
  routing. Access-point designs are unaffected. Bus-route and ice
  designs never auto-route, and their totals now refuse a mean-of-ratios
  estimator rather than accepting and ignoring it.

  This completes
  [\#268](https://github.com/chrischizinski/tidycreel/issues/268). The
  rule established there is unchanged — each total resolves by the same
  rule its own rate function uses — and only what that rule resolves to
  has moved, because the harvest and release rate functions now have an
  estimator to follow.

- The `method` on a harvest or release estimate now names the estimator
  that produced it: `"mean-of-ratios-hpue"` / `"mean-of-ratios-rpue"`
  (and the `-truncated-` and `-sections` variants) rather than always
  reporting `"ratio-of-means-"`. Code matching on `method` for these two
  metrics should expect the new values on MOR paths.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  now resolves its rate estimator from the design’s `interview_type`
  instead of always requesting ratio-of-means, and gained `estimator`
  and `truncate_at` arguments
  ([\#268](https://github.com/chrischizinski/tidycreel/issues/268)).

  **Total catch on a roving design changes by default.** On a design
  built with `add_interviews(interview_type = "roving")`, and where the
  caller specified neither `use_trips` nor `estimator`, the total is now
  built from all trips using the truncated mean-of-ratios estimator –
  the same specification
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  already chose for that design. Previously the rate function used
  all-trip MOR while the total used complete-trip ratio-of-means on the
  same object, so a survey’s reported catch rate and its reported total
  catch came from different estimators and different trip sets, with no
  message.

  Mean-of-ratios and ratio-of-means are not two spellings of one
  quantity: MOR averages per-interview ratios and is the estimator
  justified for mid-trip interception, and Hoenig et al. (1997)
  recommend it, truncated at 30 minutes, “to estimate catch rate and
  hence total catch under the roving creel survey design”. The
  truncation is part of the estimator rather than a tuning knob, because
  the untruncated mean-of-ratios estimator has infinite variance.

  To keep the previous numbers, pass `use_trips = "complete"` or
  `estimator = "ratio-of-means"` explicitly; naming either one
  suppresses the automatic routing. Access-point designs are unaffected,
  as are bus-route and ice designs, which estimate a completed-trip
  Horvitz-Thompson total, never auto-route, and now refuse a
  mean-of-ratios estimator rather than accepting and ignoring it.

  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  are unchanged:
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  offer no estimator selection to follow, so routing their totals would
  have re-created the same rate-versus-total disagreement in the other
  direction. All three totals now resolve through one function, so when
  those two rate functions grow estimator selection
  ([\#271](https://github.com/chrischizinski/tidycreel/issues/271))
  their totals follow without further change.

- `use_trips` on all three `estimate_total_*()` functions now defaults
  to `NULL` (“not specified”) rather than `"complete"`, so a design that
  should be routed can be told apart from a caller who asked for
  complete trips. `"complete"` remains what an unspecified value
  resolves to everywhere except the roving catch case above. An
  unrecognised value is still refused, with the wording now “Must be one
  of” rather than
  [`match.arg()`](https://rdrr.io/r/base/match.arg.html)’s “should be
  one of”.

- [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  gain a `use_trips` argument and now estimate from **complete trips by
  default**, and
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  honours `use_trips` on the paths that were silently discarding it
  ([\#266](https://github.com/chrischizinski/tidycreel/issues/266)).
  **This changes the numbers all three return on any design that records
  trip status and holds a mix of complete and incomplete interviews.**

  A rate estimated from incomplete trips is length-biased: an interview
  taken mid-trip reports the catch so far against the effort so far, and
  the two do not scale together over the trip. Excluding incomplete
  trips is the documented default of the rate estimators for that
  reason, and a total is effort times a rate, so it inherits the bias
  while still returning a plausible number.

  Three separate failures, one shape:

  - [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
    and
    [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
    had no `use_trips` argument and no trip filter on **any** path. They
    were built from every interview, while
    [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
    and
    [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
    default to the complete ones – so the total and the rate on one
    design disagreed about which interviews they came from.
  - [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
    threaded `use_trips` into each dispatch branch separately. It
    reached the ungrouped and grouped paths and was dropped at the call
    sites for `by = <species>` and for sectioned designs, where the
    argument was accepted, documented and inert: `"complete"` and
    `"all"` returned the same number, which was the `"all"` number.
  - On bus-route and ice designs the new argument refuses
    `use_trips = "all"`, as
    [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
    already did. Those estimate a completed-trip Horvitz-Thompson total,
    where an uncompleted trip would contribute catch-so-far under the
    inclusion probability of a completed one.

  All three now apply one filter, once, before any dispatch, so the
  ungrouped, grouped, species and sectioned paths are built from the
  same interviews. The filter runs ahead of the
  `creel_warning_pooled_domain_mix` check, so that warning now describes
  the interviews the estimate is built from: under
  `use_trips = "complete"` it previously reported a rate spread, and
  per-level rates, drawn from the incomplete trips it had just excluded.
  Passing the value down each branch is what allowed two of them to lose
  it. The filter is deliberately quieter than the rate functions’
  `use_trips` block: no messages, no minimum-sample abort, and none of
  `"incomplete"`, `"diagnostic"` or the roving auto-routing, which
  belong to the rate a caller can estimate directly.

  Designs that record no trip status are unaffected – there is nothing
  to filter on – and callers wanting the previous behaviour can ask for
  it with `use_trips = "all"`. The new argument sits after `target`,
  matching
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  so positional calls that reached `aggregate_sections` or later without
  naming them will land one argument short.

  The totals still never consult `interview_type` and are hard-wired to
  ratio-of-means, so a roving design’s total does not follow its rate
  function to mean-of-ratios. That is a separate defect, filed as
  [\#268](https://github.com/chrischizinski/tidycreel/issues/268).

- [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  no longer ignore a design’s sections when grouping by species
  ([\#255](https://github.com/chrischizinski/tidycreel/issues/255)).
  **This changes the numbers those two calls return on a sectioned
  design.**

  Both resolved species *before* the section dispatch, so
  `estimate_total_harvest(sectioned_design, by = species)` returned a
  lake-wide species total: effort estimated by pooling the sections
  rather than per section, reported with no `section` column and nothing
  to say the sectioning had been ignored. It was a believable number for
  a different estimand.
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  was not affected in the same way – it dispatched to sections first and
  then failed, with tidyselect’s “Column `species` doesn’t exist”,
  because species lives in the catch table and so is in neither the
  counts nor the interviews.

  All three now dispatch to the section path first and resolve species
  inside it, returning one row per section per species. Catch is
  apportioned against each section’s own whole effort, which is what
  makes a species total formable per section at all: it rides on whole
  effort rather than splitting it.

  As with any other grouping on a sectioned design, a species result
  carries no `.lake_total` row and no `prop_of_lake_total`. Grouping
  decides that, not the absence of `by` – a species-only call leaves no
  grouping columns behind, and a gate keyed on those alone would have
  summed a lake total across species.

  A grouping variable alongside species must still be present in the
  counts, since effort is genuinely split by it. That refusal is the
  same `creel_error_count_unobservable_by` raised on unsectioned designs
  ([\#241](https://github.com/chrischizinski/tidycreel/issues/241)),
  rather than a second wording.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now requires a `calendar` and estimates a **period total** rather than
  a sampled-day total
  ([\#246](https://github.com/chrischizinski/tidycreel/issues/246)).

  `access_fraction` and `roving_fraction` are within-day quantities –
  the proportion of a component’s frame the count enumerated on a
  sampled day. Since
  [\#229](https://github.com/chrischizinski/tidycreel/issues/229) the
  PSU is the date, and those fractions were passed straight to
  `svydesign(fpc = )`, which is a stage-1 correction over the date PSUs.
  `survey` therefore computed each stratum’s population as
  `sampled dates / fraction` and read the result as a count of **days**:
  three sampled dates at 0.5 made a “six day” weekday stratum, where a
  June weekday stratum holds about twenty. A fraction that should not
  shrink the stage-1 variance at all was shrinking it as though half the
  calendar had been enumerated. Because each component divided by its
  own fraction, access and roving also implied different calendars for
  the same stratum – 6 days and 7.5 days at once, the same arithmetic
  signature
  [\#229](https://github.com/chrischizinski/tidycreel/issues/229) fixed,
  displaced from within a stratum to across the pair of them. The point
  estimate carried no signal either way; only the standard error moved.

  The population now comes from a required `calendar` argument giving
  the days each stratum holds, counted as distinct dates the way
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  counts them, and shared by both components – one stratum is one span
  of the season, whichever method observed it. Both expansions live in
  the weight: the within-day fraction to the whole of a sampled day, and
  `N_h / n_h` to the season. Only the second drives the
  finite-population correction.

  Totals from this design are now season totals and are larger than
  before by the day expansion. `calendar` has no default, and every
  sampled date must appear in it under the same stratum.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now refuses a `calendar` that assigns one date to more than one
  stratum
  ([\#246](https://github.com/chrischizinski/tidycreel/issues/246)).

  A day counted in two strata lengthens the season by a day in each, so
  the period total expands to a calendar larger than the one that
  exists. On the probe fixture the weekend stratum grew from 5 days to 6
  and the total moved from 1078.75 to 1195.5, with no error and no
  warning. A date repeated *within* one stratum is still accepted:
  counts distinct dates, so it changes nothing.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now refuses an `fpc` that is not a non-missing logical scalar
  ([\#246](https://github.com/chrischizinski/tidycreel/issues/246)). It
  is branched on with a bare `if`, where `NA` surfaced as base R’s
  `missing value where TRUE/FALSE needed` and a length-2 vector silently
  took its first element – building the design with a correction the
  caller never chose.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now requires `Date` date columns and refuses a missing date or stratum
  in `access_data`, `roving_data` or `calendar`
  ([\#246](https://github.com/chrischizinski/tidycreel/issues/246)).

  Dates and strata are the keys the two components, the calendar and the
  day expansion are all joined on, and they are compared through
  [`as.character()`](https://rdrr.io/r/base/character.html), which
  renders `NA` as the string `"NA"` and then matches it to every other
  `NA`. A missing calendar date was counted as one more day in : on a
  four-day weekday calendar with two sampled days, one `NA` row moved
  the total from 156 to 195, with no error and no warning. A missing
  calendar stratum silently withheld that day from the stratum it
  belonged to, and a missing sampled date reached
  [`survey::svydesign()`](https://rdrr.io/pkg/survey/man/svydesign.html),
  which aborted with `` missing values in `id' `` – an error naming an
  internal column the caller never supplied. `Date` is now required for
  the same reason the rest of the package requires it: the keys must
  mean the same day on both sides of the join.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now refuses repeated counts on one date
  ([\#246](https://github.com/chrischizinski/tidycreel/issues/246)).

  A day-level expansion is only defined when a sampled day is one row
  per component. Two counts on a date are two looks at that date, not
  two sampled days; they were summed, which multiplied the total by the
  number of counts per day, and the new day expansion would have
  multiplied that again. This is the defect class
  `refuse_duplicate_psus()`
  ([\#193](https://github.com/chrischizinski/tidycreel/issues/193),
  [\#197](https://github.com/chrischizinski/tidycreel/issues/197))
  guards on the `creel_design` path. Clustering on the date
  ([\#229](https://github.com/chrischizinski/tidycreel/issues/229))
  corrected the variance but left the point estimate inflated, so the
  construction now aborts with a `creel_error_repeated_psus` condition.
  Average repeats to one row per date before constructing the design.

- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  now requires `trips_disjoint`, stratifies on the stratum-by-component
  interaction, and clusters on the date
  ([\#229](https://github.com/chrischizinski/tidycreel/issues/229)).
  Three seams, one construction.

  The two components were pooled into a single stratum while each kept
  its own sampling fraction, so `survey` derived a population size from
  a row count that mixed access and roving rows – one stratum carried
  two population sizes at once (weekday was simultaneously 10 and 12.5
  in the function’s own example), and the only signal was an unexplained
  `fpc' varies within strata` warning from `survey` next to a number
  that looked fine. Access and roving sample different frames at
  different rates, so each is now its own stratum and carries its own
  population size.

  `ids = ~1` made every **row** a PSU, so two counts taken on one date
  were two independent sampling units – the defect class
  `refuse_duplicate_psus()`
  ([\#193](https://github.com/chrischizinski/tidycreel/issues/193))
  exists to prevent on the `creel_design` path, routed around by this
  bridge. Observations are now clustered on `date_col`. Point estimates
  are unchanged; standard errors were understated and are now larger. A
  component that sampled only one date within a stratum now leaves that
  stratum with a single PSU, so `survey` will refuse to compute its
  variance where it previously returned one from rows mistaken for days.

  Adding the two component totals is valid only if the components sample
  disjoint sets of angler trips, and nothing in `date`, `strata` or
  `count` can establish that. `trips_disjoint` is now required with no
  default: pass `TRUE` to affirm the precondition holds. `component`
  still names a survey *method*, not an angler population – either
  method can cover either angler type – so disjointness is a fact about
  the protocol and never about the labels.

  The documentation also said the returned object was “suitable for
  effort estimation via
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)”,
  which refuses it: it is a `survey.design2`, not a `creel_design`. The
  help page now sends users to
  [`survey::svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html),
  and its example is no longer wrapped in `\dontrun{}`, so `R CMD check`
  executes the documented path. The text described a hybrid design as
  suiting both components “within the same sampling frame” – the
  condition under which the sum is *wrong* – and gave differing coverage
  as an example of bias when differing coverage is what makes the total
  valid.

- The within-day variance component is now keyed by the sampling unit
  rather than by the PSU alone
  ([\#227](https://github.com/chrischizinski/tidycreel/issues/227)).
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  keys `design$within_day_var` by the full unit key – the section, the
  site, or whatever `unit_cols` named – and two consumers rebuilt a
  narrower `c(psu_col, strata_cols)` key from the design instead of
  reading the one the table was built with.

  Nothing errored, because a join on too few columns does not fail: it
  returns more rows than it was given. On a three-section design each
  section’s 12 count rows matched three within-day rows apiece and
  became 36, so every section summed the lake-wide sum of squares, and
  the inflated row count also became `n_sampled` in the variance
  divisor. On a fixture where two of three sections are counted
  identically at both count times – no within-day variation whatsoever –
  all three reported the same `se_within` of 849.9, roughly 85% of each
  section’s total standard error, against between-day components of 110
  to

  228. 

  The same wrong key scaled the component to effort units. `ss_d` is
  multiplied by `T_d^2`, and
  [`match()`](https://rdrr.io/r/base/match.html) on the date returned
  the first row carrying it, so every section of a date was scaled by
  whichever section sorted first. A section open 6 hours sitting
  alongside sections open 12 was scaled by `12^2` instead of `6^2`:
  fourfold too large, silently. Sections with different open hours is an
  ordinary field situation.

  **This moves standard errors, confidence intervals and every
  downstream product** for any design whose unit key is wider than
  `(psu, strata)`: sectioned designs, site-structured designs, and any
  use of `unit_cols`. Point estimates are unchanged.
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  all build products from `estimate_effort_total()` and inherit the
  correction.

  The same defect crashed rather than lying when the extra unit-key
  column came from `unit_cols` and the caller grouped by it: the narrow
  join renamed the duplicated column and the estimator died inside base
  R with `replacement has 0 rows`. That path now returns per-group
  within-day variance.

  Both consumers now read the key off the table itself, via the new
  internal `within_day_key_cols()`, so a key written one way and read
  another cannot recur.

  Found by the sectioned/hybrid seam audit; the `.lake_total` row’s
  standard error omitted this component too, corrected separately below
  ([\#228](https://github.com/chrischizinski/tidycreel/issues/228)).

- The `.lake_total` row of a sectioned effort estimate now reports the
  same variance components as the section rows above it
  ([\#228](https://github.com/chrischizinski/tidycreel/issues/228)).
  Section rows come from `estimate_effort_total()`, whose `se` is
  `sqrt(var_between + var_within)`. The lake row came from a pure
  [`survey::svyby()`](https://rdrr.io/pkg/survey/man/svyby.html) +
  [`svycontrast()`](https://rdrr.io/pkg/survey/man/svycontrast.html)
  aggregation, which carries the between-day component and its
  across-section covariance and nothing else – two definitions of
  variance in one column.

  The result was a lake-wide standard error smaller than that of every
  section it contained. On a fixture whose three sections have genuine
  within-day variation the sections reported 405.6, 698.8 and 186.8
  while the total reported 472.3, and that figure did not move at all
  when a section’s within-day spread was widened from 0.1 to 0.9.

  `se_between` and `se_within` were reported as `NA` on that row. The
  package’s convention is that `NA` means unknown, so a missing
  component read as a decomposition that could not be performed rather
  than one that was never added; both are now reported.

  The within-day component is second-stage sampling error inside one
  unit, so on a shared day it is independent across sections and the
  per-section components add; the between-day covariance the sections do
  share is already inside the
  [`svycontrast()`](https://rdrr.io/pkg/survey/man/svycontrast.html)
  figure. A present section carrying an unknown component propagates to
  an `NA` lake `se` rather than to the between-day figure alone.

  **This widens the lake-wide standard error and confidence interval**
  for any sectioned design with more than one count per day. Point
  estimates are unchanged, and a design with a single count per day is
  unaffected: its within-day component is a true zero. Applies to both
  `method = "correlated"` and `method = "independent"`.

  Found by the sectioned/hybrid seam audit. Depended on
  [\#227](https://github.com/chrischizinski/tidycreel/issues/227): the
  correct per-section components are its input.

- A sectioned effort estimate now carries the party-size expansion
  component into its `.lake_total` row and reports it on the returned
  object
  ([\#230](https://github.com/chrischizinski/tidycreel/issues/230)).
  `estimate_effort_sections()` called `new_creel_estimates()` without
  `se_expansion`, and built the lake row’s variance from the between-day
  and within-day components alone.

  Both halves were wrong. `se_expansion` came back `NULL`, which is this
  package’s signal that a component does not apply and was
  indistinguishable from a design where no party-size standard error was
  ever supplied. More seriously, the lake row’s `se` did not depend on
  `party_size_se` at all: on a two-section fixture the section rows
  moved from 15.811 to 15.937 and from 7.906 to 8.108 when a party-size
  SE was introduced, while the lake row stayed bit-identical at 14.577.
  It now reports 15.065.

  The combination now routes through `combine_section_variances()`, the
  helper the three `estimate_total_*_sections()` twins already share, so
  the structure classification cannot drift apart from theirs. A
  multiplier estimated once and applied across sections is one random
  quantity common to them, so its contributions add before squaring;
  per-section multipliers are independent and combine in quadrature;
  groups that straddle the sections unevenly are resolved exactly from
  the per-group decomposition, and only fall back to `NA` when no
  decomposition is available to resolve them.

  That helper gained an `expansion_in_section_var` argument to make this
  possible. The twins’ base is `sum(section_var)`, which already holds
  each section’s contribution as an independent term; the effort base is
  between-day plus within-day, which does not, so the independent terms
  are added before the covariance correction replaces them. The argument
  defaults to the twins’ behaviour, leaving their arithmetic bit-for-bit
  unchanged.

  **This widens the lake-wide standard error and confidence interval**
  for any sectioned effort design carrying a party-size expansion with a
  supplied standard error. Point estimates are unchanged, and a design
  with no expansion is unaffected – it still reports `se_expansion` as
  `NULL` and an unchanged `se`, rather than a zero that would be
  indistinguishable from a component that never propagated.

  `expansion_decomposition` is reported alongside the component. The
  `creel_estimates` contract is one entry per row of `estimates`, `NULL`
  exactly when `se_expansion` is; returning a component with no
  decomposition behind it broke that, leaving `se_expansion` recoverable
  from nothing and giving a combination over a wider partition no group
  index to work from. The `.lake_total` entry is keyed by party-size
  group rather than by section – the groups summed across the sections –
  so squaring and summing any row’s decomposition reproduces that row’s
  component.

  The group-wise sum is now `combine_section_decompositions()`, factored
  out of `exact_expansion_var()` so the aggregated variance and the
  decomposition reported beside it cannot describe different geometries.

  Found by the sectioned/hybrid seam audit. The issue as filed described
  this as metadata-only; re-deriving it before implementing showed the
  lake row’s arithmetic was affected too.

### Statistical correctness

- Harvest and release rates on sectioned designs now honour `use_trips`,
  and no longer include incomplete trips by default
  ([\#263](https://github.com/chrischizinski/tidycreel/issues/263)).

  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  dispatched to their section path *before* the block that validates
  `use_trips`, filters the interviews and reports what it did. On a
  sectioned design the argument was therefore inert: `use_trips = "all"`
  and `use_trips = "complete"` returned the same number, an unrecognised
  value was accepted rather than refused, and no filtering message was
  emitted.
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  has always dispatched after that block, so on one design the three
  estimators disagreed about which interviews they were built from –
  catch rate from the complete trips, harvest and release from every
  interview.

  This changes numbers. HPUE and RPUE estimated from incomplete trips
  are length-biased: an interview taken mid-trip reports the catch so
  far against the effort so far, and the two do not scale together
  across the trip. Excluding incomplete trips is the documented default
  for exactly that reason, and a sectioned design was silently opting
  out of it while returning a plausible-looking result.

  Callers who want the previous behaviour can ask for it explicitly with
  `use_trips = "all"`, which now reaches the sectioned path.

  The sectioned path of
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  discards `use_trips` for a different reason – the argument is never
  passed to the section helper – and is tracked separately as
  [\#266](https://github.com/chrischizinski/tidycreel/issues/266).

- Grouped totals on sectioned designs now report the party-size
  expansion component too
  ([\#260](https://github.com/chrischizinski/tidycreel/issues/260)).

  A sectioned design splits by section; naming another variable in `by=`
  splits within each section, and that branch delegates to the grouped
  estimator – which reports a component per row of its own result. Only
  the estimates were kept at the section boundary, so every grouped
  sectioned total reported `se_expansion = NULL` while its standard
  error carried the party-size term.

  This is the same reporting gap as
  [\#259](https://github.com/chrischizinski/tidycreel/issues/259) one
  branch over, and it outlived that fix in a way that made it visible:
  afterwards `by = c(<species>, day_type)` reported the components that
  `by = day_type` still returned `NULL` for, on the same design and over
  the same partition.

  Point estimates and standard errors are unchanged. An absent section’s
  placeholder row reports `NA`, as it does for species.

- Species totals now report the party-size expansion component their
  standard error carries
  ([\#259](https://github.com/chrischizinski/tidycreel/issues/259)).

  `estimate_total_catch(by = <species>)` and its two near-twins reported
  `se_expansion = NULL` on designs whose counts were expanded from boats
  by an estimated party size, while the standard error demonstrably
  moved with `party_size_se`. A reader decomposing the standard error
  was told the party-size contribution was absent when it was inside the
  number – the one thing the component contract forbids, since `NULL` is
  how the package says a term was never propagated.

  The component was computed correctly and then dropped. The species
  estimators move the species column to the front of the result, and on
  the ungrouped product branch that result is a base data.frame, whose
  `[` keeps only names, row.names and class. The grouped branch returns
  a tibble, which preserves attributes, so `by = c(<species>, x)` was
  unaffected and the gap was invisible there. On sectioned designs a
  second gap sat downstream: the wrapper filled its per-section
  component only on the ungrouped branch, so a sectioned species total
  reported nothing for its own reason.

  Point estimates and standard errors are unchanged – the term was
  always in `se`. What changes is that `se_expansion` and the
  `party_size` entry of `se_components` are now populated, one value per
  reported row, with `NA` for the placeholder row a missing section
  contributes.

- Totals pooled over a domain the counts never classified now say so
  ([\#242](https://github.com/chrischizinski/tidycreel/issues/242)).

  Counts bound what a total can be broken down by. When a domain is
  present in the interviews but not in the counts, the only available
  total is `E_total * rate_pooled`, and the pooled rate is a ratio of
  means weighted by the *interview sample’s* composition over that
  domain. Had the domain been classified in the counts it would be a
  stratum, and the total would be `sum(E_h * rate_h)` – unbiased
  whatever the interview composition.

  The two agree only when the interview sample’s effort composition
  matches the true effort composition, and interview selection is not
  proportional to effort by construction: access interviews intercept
  completed trips, over-representing anglers who must return to a fixed
  point, and roving interviews are length-biased toward longer trips.
  Malvestuto (1996) states it directly – “it is usually impossible to
  sample all angler types proportional to their level of effort”, a
  particular problem for bank anglers “widely dispersed along the
  shoreline”. So the mix differs by design rather than by accident, and
  where levels differ in rate the pooled total inherits that difference.
  Nothing in the reported output distinguished the two situations.

  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  now raise a warning of class `creel_warning_pooled_domain_mix` when
  the interviews carry an unclassified categorical domain **and** a
  crude rate differs by more than 20% across its levels. Both conditions
  are required: a domain the counts miss is only a problem when the
  levels actually differ in rate, and a warning that fires where nothing
  is wrong is one users learn to ignore. It fires once per estimator and
  domain, and on the sectioned paths as well.

  The screen is a ratio of sums taken straight off the interview
  columns, not a survey-weighted estimate. `estimate_catch_rate(by = )`
  refuses sparse interview data, which is precisely the case most at
  risk of a mismatched mix, so a check built on it would fail where it
  is needed most.

  The warning names a risk, not a defect, and is worded that way: this
  is unverifiable from within the data, because the counts hold no
  composition to compare against. The three estimators’ help pages gain
  a “What the pooled total assumes” section stating the same thing, and
  pointing at classifying the domain in the counts as what removes the
  assumption.

### New features

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  gains `harvest_lengths_table` and `release_lengths_table`, for a
  source that keeps harvest and release lengths in separate tables
  ([\#185](https://github.com/chrischizinski/tidycreel/issues/185)).
  Both fall back to `lengths_table`, so a single-table source needs
  neither and nothing changes for an existing schema.

  tidycreel.connect’s YAML loader has offered both keys since
  [\#176](https://github.com/chrischizinski/tidycreel/issues/176) and
  passed them straight to this constructor, where they arrived as unused
  arguments: a profile setting either aborted with a base error naming
  no cause. The connect DBI backend reads the two lengths tables through
  them.

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  gain a `targeted` argument, matching
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  ([\#307](https://github.com/chrischizinski/tidycreel/issues/307)).

  `targeted = FALSE` restricts the domain to the interviews that
  recorded some of the species being estimated, so the result is the
  harvest or release rate among trips that took that species rather than
  the fishery-wide rate. It is read by the mean-of-ratios forms and
  ignored by `ratio-of-means`, exactly as for the catch rate, and the
  per-species exclusion is now shared by all three rate functions
  through one internal helper rather than copied.

  `targeted = FALSE` **requires `by = species`** on these two functions
  and raises `creel_error_targeted_needs_species` otherwise. Without a
  species there is no per-species count to test, and the only available
  test would be “recorded nothing at all” — a different estimand, and
  one the package has never estimated for harvest or release. Refusing
  is deliberate: an argument that silently does nothing is the defect
  [\#304](https://github.com/chrischizinski/tidycreel/issues/304) fixed,
  and this avoids repeating it. The check runs above the section
  dispatch, so it reaches sectioned designs too.

  No estimate produced with default arguments changes. The per-species
  “\>70% recorded none of this species” diagnostic warning is new on
  these two functions and fires only under the mean-of-ratios estimator.

### Bug fixes

- `estimator = "regression"` now runs the regression on a `by = species`
  request, instead of silently returning ratio-of-means
  ([\#290](https://github.com/chrischizinski/tidycreel/issues/290)).

  The species dispatch sits above the regression route, so a species
  request reached `estimate_cpue_species()`, whose only branches were
  ratio-of-means and mean-of-ratios. `"regression"` fell through to
  ratio-of-means. No error, no warning, and a believable number under an
  estimator the caller did not ask for. It affected flat designs as well
  as sectioned ones, which is what separated it from
  [\#285](https://github.com/chrischizinski/tidycreel/issues/285).

  ``` r

  reg <- estimate_catch_rate(design, by = species, estimator = "regression")
  rom <- estimate_catch_rate(design, by = species, estimator = "ratio-of-means")
  # before: identical estimates, method "ratio-of-means-cpue-species"
  # after:  method "regression-cpue-species", and the estimates differ
  ```

  The species form is CPUE₃ restricted to one species: the slope of that
  species’ catch on the same angler effort, forced through the origin,
  with the same leave-one-out jackknife SE. That is Petrere et
  al. (2010) eq. 3, `sum(C_i f_i) / sum(f_i^2)`, computed on the trip
  set the call already uses. Both the flat and the sectioned species
  paths route through it, so a sectioned request reports
  `"regression-cpue-sections"` with per-section rows.

  **Zero-catch interviews are kept by default.** An interview that
  caught none of the target species contributes a `0` at positive
  effort, and it is a real observation: Petrere et al. evaluated all
  three estimators with zeros present, using a delta distribution with a
  10% probability of zero precisely because “zero catches are fairly
  common”. Dropping them would change the estimand from the catch rate
  of that species per angler-hour to the rate among anglers who caught
  it.

  `targeted = FALSE` still makes that second choice available, and **on
  the regression species path only** the exclusion is applied per
  species: a trip that caught none of the species being estimated is
  dropped, whichever other species it caught, and the warning names the
  species and the percentage excluded.

  It is confined to the regression form on purpose. `targeted` has
  always been read inside the mean-of-ratios branch, which tests the
  design’s *total* catch column and is therefore usually inert on a
  species request — on the release fixture no interview has zero total
  catch while 20 of 22 have zero bass. Widening the per-species test to
  the other estimators would move numbers existing ratio-of-means
  callers already get, so it is filed as
  [\#304](https://github.com/chrischizinski/tidycreel/issues/304) rather
  than changed here.

  This replaces the refusal added alongside
  [\#285](https://github.com/chrischizinski/tidycreel/issues/285), which
  was a deliberate placeholder while the modelling question was open.

- Corrected the Petrere et al. (2010) reference in two more places
  ([\#290](https://github.com/chrischizinski/tidycreel/issues/290)).

  [\#233](https://github.com/chrischizinski/tidycreel/issues/233) fixed
  this citation in one block of
  [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  and missed two others — a second block in the same file, and the
  [`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md)
  documentation. All three gave `Fish. Res. 106: 325-333`; the paper is
  *Braz. J. Biol.* 70: 483-491,
  [10.1590/S1519-69842010005000010](https://doi.org/10.1590/S1519-69842010005000010).
  A grep for the journal name, rather than for the sentence, would have
  caught all three at once.

- `@param targeted` said zero-**effort** trips were excluded; the code
  excludes zero-**catch** trips
  ([\#290](https://github.com/chrischizinski/tidycreel/issues/290)).

- A species-level regression request was held to the ratio-estimation
  `n >= 10` floor
  ([\#290](https://github.com/chrischizinski/tidycreel/issues/290)).
  That floor is a ratio rule; the regression slope has its own “fewer
  than 3 interviews” rule, and the ungrouped regression path was never
  held to the ratio one. The species path therefore refused a defined
  estimator with a message about a different one — reachable via
  `use_trips = "all"`, where the ungrouped regression ran at `n = 5`
  while the species form aborted. The floor still applies to the
  estimators it belongs to.

- A species-level regression result reported `variance_method` as the
  caller’s `variance` argument rather than `"jackknife"`
  ([\#290](https://github.com/chrischizinski/tidycreel/issues/290)). The
  slope’s SE is a leave-one-out jackknife computed inside the regression
  internals, which never consult `variance`; the ungrouped and sectioned
  regression paths already reported it correctly, so only the species
  path named a variance that had not run — the same class of mislabel as
  [\#284](https://github.com/chrischizinski/tidycreel/issues/284).

- `by =` no longer accepts the interview id or an internal `.`-prefixed
  column as a grouping variable
  ([\#293](https://github.com/chrischizinski/tidycreel/issues/293)).

  On a design carrying catch data, `estimate_total_*(by = everything())`
  selected the species column, routed to the species branch, and grouped
  by **every** interview column — including `interview_id`, which is
  unique per row. Nothing refused it. On a 22-interview fixture the call
  did not return within 900 seconds.

  The statistical stake is not the runtime. A key column as a grouping
  variable puts one interview in each group, so every group’s rate has
  `n = 1` and no within-group variance is estimable. Had the call
  returned, it would have produced a table of per-interview “totals”
  each carrying an uncertainty that could not have been computed — the
  failure mode this package treats as the dangerous one, since the
  number looks fine.

  Two refusals now sit in the shared `by =` resolver, so every estimator
  that groups by interview columns gets them:

  ``` r

  estimate_total_release(design, by = everything())
  #> Error: `by` names the interview key `interview_id`.
  #> x It holds one value per interview, so every group would be a single
  #>   interview and no within-group variance could be estimated.

  estimate_total_release(design, by = .angler_effort)
  #> Error: `by` names a column the package derived: `.angler_effort`.
  #> x It is computed by `add_interviews()`, not data you supplied.
  ```

  **Both tests are structural** — they ask what the design registered,
  never what a name looks like or what values happen to hold.

  The key comes from whichever of
  [`add_catch()`](https://chrischizinski.com/tidycreel/dev/reference/add_catch.md),
  [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  or
  [`add_ages()`](https://chrischizinski.com/tidycreel/dev/reference/add_ages.md)
  registered the interview id. Testing for distinct values instead would
  be wrong: on a short survey a real grouping column such as `date` can
  be unique per row without being a key.

  The derived set is read from the design one field at a time, because a
  leading `.` is not the test either. A user column literally named
  `.se_expansion` is a supported grouping variable
  ([\#259](https://github.com/chrischizinski/tidycreel/issues/259)). And
  a design now records **whether** it computed the trip duration, rather
  than the check inferring it from the column being called
  `.trip_duration_hrs`: a caller may supply a column of their own by
  that name, and it stays groupable. A column of your own is never
  treated as derived, whatever it is called.

  Derived columns are treated by how they were selected: a wildcard such
  as `everything()` means every column the user brought, so they are
  dropped silently, while asking for one specifically is an error rather
  than a silent substitution. The two are told apart by re-resolving the
  selector with the derived columns removed — if that leaves nothing to
  select, the selector was asking for them. One consequence is
  deliberate and worth knowing: `starts_with(".")` is a refusal on a
  design whose only dot-named column is derived, and a silent drop on
  one that also has a user column such as `.se_expansion`.

  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  is unaffected: it resolves `by =` against the counts, which carry
  neither an interview key nor these derived columns.

  Two limits worth stating. A design with no catch, lengths or ages
  attached registers no id column, so an id there is still accepted —
  nothing in the design says it is a key. And the sparse-group warning
  still only warns at `n < 3`; whether `n = 1` should be refused
  generally is a wider question this did not settle.

- [`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md)
  no longer warns that a stratum is below a Feltz and Middaugh (2025)
  camera-day minimum
  ([\#234](https://github.com/chrischizinski/tidycreel/issues/234)). The
  12 weekday and 7 weekend days that check used are the study’s
  **per-month** well-performing schedule, while `n_h` allocates over the
  whole period named in `N_h`, so the comparison ran across scales and
  under-fired by roughly the number of months surveyed. On the
  function’s own documented example – about three months – the cited
  schedule is near 36 weekday and 21 weekend camera-days, but the check
  fired only below 12 and 7 and passed a plan of 27 and 12 in silence.

  Scaling the benchmark would have fixed only that one gap. Three others
  remain and the function cannot close any of them: the 12/7 scenario is
  specifically at 1 count/day and nothing here knows the counts per day;
  its error band is fixed by the study rather than taken from
  `cv_target`, so a caller asking for a tight CV was judged against the
  loose row; and the simulations measured boat-trailer counts on six
  Arkansas reservoirs, whereas `ybar_h` and `s2_h` are whatever the
  caller piloted. The benchmark is now stated in
  [`?creel_n_camera`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md)
  in the study’s own units, with those conditions, as design context
  rather than a threshold.

  Which benchmark applied was also chosen by matching `"weekday"` or
  `"weekend"` as a substring of a caller-supplied stratum name, so
  `weekday_holiday` took 12, `weekend_evening` took 7 by luck, and
  `Sat/Sun` took neither and drew a permanent “unclassified stratum”
  advisory instead. No stratum name now changes the result.

  **No sample size changes.** The check only ever emitted a warning;
  `n_h`, `total` and `allocated` were always returned as computed.

- The error raised when a `by` variable is missing from the interview
  data now carries the condition class
  `creel_error_by_missing_in_interviews` and is attributed to the
  `estimate_total_*()` call that produced it, rather than to an internal
  helper
  ([\#254](https://github.com/chrischizinski/tidycreel/issues/254)).
  Grouped totals require each `by` variable in both the count and the
  interview data; the count-side half already raised a classed,
  catchable condition and this half raised an unclassed one, so only one
  of the two could be handled programmatically. The message is
  unchanged.

- `estimator = "regression"` now runs on a sectioned design instead of
  being silently discarded
  ([\#285](https://github.com/chrischizinski/tidycreel/issues/285)).
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  dispatches on sections before it dispatches on the estimator, so a
  sectioned regression request fell through to `estimate_cpue_total()`,
  whose estimator test names only the mean-of-ratios variants – and
  `"regression"` landed in the ratio-of-means branch. No error, no
  warning, and a believable number.

  The visible symptom was in
  [`compare_cpue_estimators()`](https://chrischizinski.com/tidycreel/dev/reference/compare_cpue_estimators.md),
  whose purpose is making estimator divergence visible: on every
  sectioned design it reported the regression row as numerically
  identical to the ratio-of-means row, carrying a jackknife standard
  error because that function requests one for regression. A
  ratio-of-means point estimate with a jackknife SE under the
  `regression` label corresponds to no estimator in the literature.

  A sectioned regression now fits one regression per section, on that
  section’s interviews, and reports
  `method = "regression-cpue-sections"` with
  `variance_method = "jackknife"` – the variance that actually ran,
  rather than the caller’s Taylor default. `force_origin` reaches the
  sectioned path, which previously had no such argument at all. The
  section-level jackknife SE rests on that section’s interviews rather
  than the whole sample and is correspondingly less stable; this is
  documented on
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md).

- `species` in `by` combined with `estimator = "regression"` is now
  refused rather than answered with a different estimator
  ([\#290](https://github.com/chrischizinski/tidycreel/issues/290)). The
  species dispatch also sits above the regression route, so this
  affected **flat designs too**, not only sectioned ones: the call
  returned ratio-of-means numbers labelled
  `"ratio-of-means-cpue-species"` while the caller had asked for
  regression.

  Refused rather than implemented, because a per-species regression is a
  modelling decision and not a correction: a species that was not caught
  on a trip contributes a zero at positive effort, and whether those
  rows belong in the slope changes the estimate. That question is open
  in [\#290](https://github.com/chrischizinski/tidycreel/issues/290).

- The mean-of-ratios diagnostic banner now describes the trips the
  estimate was actually built from, and every metric that takes the
  estimator prints one
  ([\#276](https://github.com/chrischizinski/tidycreel/issues/276)). Two
  problems, both exposed by mean-of-ratios spreading beyond the catch
  rate.

  HPUE got no banner at all. `estimate_cpue_total()` and
  `estimate_cpue_grouped()` returned a mean-of-ratios object; the
  harvest internals computed the same truncation metadata and then
  discarded it, returning a plain result. The same `estimator = "mor"`
  request therefore produced a caveat and a truncation report for CPUE
  and RPUE and silence for HPUE. Harvest now returns the same object its
  twins do, ungrouped and grouped.

  The banner also said “This estimate uses incomplete trip interviews (n
  of N total)” whatever trips had been used. That wording dates from
  when mean-of-ratios *was* the incomplete-trip estimator; since the
  roving auto-route
  ([\#268](https://github.com/chrischizinski/tidycreel/issues/268) for
  catch, [\#271](https://github.com/chrischizinski/tidycreel/issues/271)
  for harvest and release) the default mean-of-ratios path uses **all**
  trips, so a roving default rate announced an incomplete-trip caveat
  while using every trip it had, and `use_trips = "complete"` announced
  one while using none. The banner now names the trip set – “All Trips”,
  “Complete Trips” or “DIAGNOSTIC: … (Incomplete Trips)” – and the
  length-of-stay caveat and the
  [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md)
  pointer appear only for the incomplete set, which is what
  `mor_estimation_warning()` already did at run time. The truncation
  report appears on every path, because truncation is part of the
  estimator rather than a diagnostic detail. The “n of N” denominator is
  gone: trip filtering happens upstream, so `N` had become the filtered
  count and the incomplete path printed a literal “24 of 24 total”.

  The counts the banner reports are taken from the trips that survived
  truncation, not the set that entered it. Reported from before
  truncation they contradicted the truncation line printed directly
  beneath them – “over all 48 interviews” above “Truncation: 12 trips
  excluded”, when 36 ratios had been averaged. This affected all three
  metrics, in both the shared truncation helper and the catch rate’s own
  filtering block.

  Interviews the rate internals discard are no longer counted as used.
  Those internals drop missing effort, zero effort and missing catch or
  harvest after the design-level counts are stamped, so a design with
  six unusable interviews printed “over 48 interviews” beside an
  estimate whose own `n` was 42, on all three metrics and on the grouped
  paths.

  Two things found while making the above change and fixed with it. A
  mean-of-ratios rate reported no unit – the constructor had no `unit`
  argument, so every MOR rate read `NA` while the ratio-of-means rate
  beside it read `"fish/angler-hour"`; routing harvest through that
  constructor would have taken harvest’s unit away. And the
  incomplete-trip count on a design with no trip status column is now
  `NA` rather than `0`, because that count was never measured; the
  banner omits the clause instead of reporting an absence as a zero. No
  estimate values change.

- Estimates now record which estimator produced them, in a new
  `estimator` component on the returned object
  ([\#275](https://github.com/chrischizinski/tidycreel/issues/275)). A
  total’s `method` names the product form – `"product-total-catch"`
  whichever rate estimator built it – so ratio-of-means, mean-of-ratios
  and truncated mean-of-ratios were the same string, and the design slot
  carries the *normalised* estimator, where a `"mortr"` request is
  indistinguishable from `"mor"` at the default threshold. The field
  records the estimator as you asked for it: `"mortr"` stays `"mortr"`.
  It is `NULL` on paths that take no estimator argument, such as effort
  totals, which is deliberately distinct from recording a default that
  was never chosen.

  The sectioned rates gained the matching `method` labels
  (`"mean-of-ratios-truncated-{cpue,hpue,rpue}-sections"`), and
  `"mean-of-ratios-truncated-cpue"` gained the display label its HPUE
  and RPUE counterparts already had in
  [`print()`](https://rdrr.io/r/base/print.html),
  [`format()`](https://rdrr.io/r/base/format.html) and
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html).
  No estimate changes.

  The roving auto-route still resolves to `"mor"` rather than `"mortr"`
  and still reports itself untruncated: truncation runs at the 0.5
  default there, but the caller did not ask for it to be mandatory.

- Naming the section column in `by=` on a sectioned design is now
  refused on every rate estimator, instead of failing inside tibble
  ([\#265](https://github.com/chrischizinski/tidycreel/issues/265)). A
  sectioned result is already one row per section, so
  `estimate_catch_rate(d, by = section)` asks for a split that has
  happened; all three rate estimators answered with “Column name
  `section` must not be duplicated”, raised by
  [`tibble::add_column()`](https://tibble.tidyverse.org/reference/add_column.html)
  and naming neither the design nor what to do instead. The refusal and
  its wording already existed – `refuse_section_in_by()`, error class
  `creel_error_section_in_by` – and were wired into the three totals
  only
  ([\#255](https://github.com/chrischizinski/tidycreel/issues/255)). All
  three rate paths now use it, at the same point in the call. Grouping
  within sections by anything else is unaffected, and no estimate that
  returned a number before returns a different one.

- Two degenerate MOR truncation inputs now abort with tidycreel wording
  rather than falling through to base R or to the survey package
  ([\#279](https://github.com/chrischizinski/tidycreel/issues/279)).
  `truncate_at = NA` passed the validator’s numeric and length checks
  and reduced it to `NA <= 0`, so `if (NA)` aborted with “missing value
  where TRUE/FALSE needed”; all three validators – the catch-rate one,
  the totals resolver’s, and the bus-route one – carried the same gap. A
  threshold that truncates away every interview left an empty sample to
  reach
  [`rowSums()`](https://rdrr.io/pkg/Matrix/man/colSums-methods.html),
  which aborts with “all arguments must have the same length”, a message
  about matrix conformability for a condition entirely about the chosen
  threshold; the refusal now names `truncate_at` and the duration
  column, as the bus-route incomplete-trip path already did. Both are
  pre-existing, and no estimate that returned a number before returns a
  different one.

- The MOR truncation message now reports a percentage of the interviews
  it actually truncated. It divided by the incomplete-trip count
  regardless of which trip set was being estimated, so
  `use_trips = "complete"` with `estimator = "mor"` divided by zero and
  reported `Inf%` – always taking the “high truncation rate may indicate
  data quality issues” branch – and `use_trips = "all"` reported the
  share of the incomplete trips rather than of all of them, roughly
  doubling it on a half-incomplete sample. Both the rate and the total
  paths were affected. The denominator also excludes interviews with no
  recorded trip duration, which are reported separately: a trip with no
  duration was never eligible to be judged short, and counting it
  diluted the short-trip rate enough to hide it below the 10% threshold
  that triggers the data-quality warning. No estimate changes; the
  message is what a caller reads to judge whether the threshold is
  discarding too much data.

- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  no longer aborts when an interview has no recorded trip duration and
  MOR truncation is in effect
  ([\#272](https://github.com/chrischizinski/tidycreel/issues/272)). The
  truncation filter compared duration against the threshold without
  guarding for `NA`, and `NA >= truncate_at` is `NA`: a logical index
  carrying `NA` subsets a data frame to an all-`NA` row rather than
  dropping it. That phantom row reached
  [`svydesign()`](https://rdrr.io/pkg/survey/man/svydesign.html) as a
  missing stratum and aborted inside the survey package with
  `missing values in 'strata'`, a message naming neither trip duration
  nor tidycreel.

  Trips with no recorded duration are now dropped, because a trip whose
  duration is unknown cannot be shown to clear the threshold, and they
  are counted and warned about separately from the short trips excluded
  by truncation — a missing-duration loss is a data-quality fact, not an
  estimator decision, and a caller needs to tell a threshold that
  excluded six short trips from a duration column that is half empty.
  `mor_n_truncated` now counts only short trips.

  Affects every truncating path in
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md):
  `use_trips = "incomplete"`, `use_trips = "all"` including the roving
  auto-route, and `estimator = "mortr"`. This is the guard
  `truncate_interviews_for_mor()`
  ([\#268](https://github.com/chrischizinski/tidycreel/issues/268))
  already applied on the totals and `br_incomplete_harvest_rate()`
  already applied on the bus-route path; the standard rate path was the
  one site left without it. Designs with a complete duration column are
  unaffected.

- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  no longer aborts on a bus-route or ice design built with
  `add_interviews(interview_type = "roving")`
  ([\#270](https://github.com/chrischizinski/tidycreel/issues/270)). The
  roving auto-route fired before the bus-route/ice dispatch and was then
  undone inside it, but the undo read a flag the route itself had to
  clear, so `use_trips` reached the bus-route validator as `"all"` —
  which it refuses. Such a design could not produce a catch rate at all
  unless the caller passed `use_trips` explicitly.

  The route is now excluded at the point of resolution for these
  designs, as `resolve_total_rate_spec()` already excluded it and as the
  harvest and release rates get structurally by returning first.
  Bus-route and ice results are unchanged, and a roving one now matches
  the access-point one, as it should: these designs estimate a
  completed-trip Horvitz-Thompson total, for which `use_trips = "all"`
  names no estimator that exists. Standard designs are unaffected.

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  can now group by species on a sectioned design
  ([\#257](https://github.com/chrischizinski/tidycreel/issues/257)).

  Both failed with tidyselect’s `Column \`species\` doesn’t
  exist`while`estimate_catch_rate()`succeeded on the same design. On a sectioned design the public estimators return into the section path before their own species dispatch runs, and the harvest and release section helpers resolved`by=\`
  against the interviews alone – species lives in the catch table, so it
  is in neither the interviews nor the counts.

  Both now resolve `by=` the way the catch-rate path does and estimate
  per species inside each section, from that section’s own interviews.
  Grouping a further interview variable alongside species works too, and
  a missing section still produces its placeholder row.

  No count-observability constraint applies here, unlike the totals: a
  rate is estimated from interviews alone, so it may be grouped by
  attributes a total may not
  ([\#241](https://github.com/chrischizinski/tidycreel/issues/241)).
  Nothing is apportioned and there is no lake row or share.

- Grouping effort or a total by an attribute the counts do not carry now
  explains the constraint instead of reporting the column as
  non-existent
  ([\#241](https://github.com/chrischizinski/tidycreel/issues/241)).
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  the three `estimate_total_*()` functions and their sectioned paths
  resolve `by=` against the count data, which is correct – effort comes
  from counts, so it can only be split by what the counter could see.
  But the refusal arrived as tidyselect’s “Column `target` doesn’t
  exist”, which is false to the user’s situation: the column does exist,
  in the interviews, and `estimate_catch_rate(by = target)` accepts it
  one call earlier.

  The message now says the column is in the interview data but not the
  count data, lists the columns that can group effort, points at
  `estimate_catch_rate(by=)` for a rate over that attribute and, for the
  totals, at the `by = <species>` route that apportions catch against
  whole effort. It also names the wrong workaround the old message
  invited: copying the column into the counts fabricates a
  classification the counter never made. Errors carry class
  `creel_error_count_unobservable_by`; a column present in neither table
  still raises tidyselect’s own error unchanged.

- The three `estimate_total_*_sections()` product totals now report
  `se_prop_of_lake_total` alongside `prop_of_lake_total`
  ([\#243](https://github.com/chrischizinski/tidycreel/issues/243)). The
  share of the lake-wide total was the only quantity in the table
  without an error, so a reader comparing sections had nothing to judge
  the comparison by.

  This is not a port of the
  [\#231](https://github.com/chrischizinski/tidycreel/issues/231) fix
  for `estimate_effort_sections()`. There the proportion is a domain
  total over an overall total from one survey design, so
  [`svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html) returns
  the ratio and its error together. Here
  `prop_h = (E_h * rate_h) / sum_k (E_k * rate_k)` has a numerator and
  denominator that are each products of two estimates from *different*
  designs – effort from the counts, rate from the interviews – and the
  numerator is one of the denominator’s own terms. The error is derived
  by delta method, carrying both the cross-section covariance a shared
  party-size multiplier induces and the correlation from the numerator
  appearing in the denominator.

  The denominator variance and the cross terms come from the same
  `combine_section_variances()` call that builds the `.lake_total` row’s
  own standard error, so the reported error belongs to the number beside
  it rather than to a parallel derivation free to drift from it
  ([\#134](https://github.com/chrischizinski/tidycreel/issues/134)).
  With two sections the shares sum to 1, so one is a linear function of
  the other and their errors come out equal – an identity a derivation
  that dropped the numerator-in-denominator correlation would fail.

  `.lake_total` reports `0`, not `NA`: its share of itself is exactly 1
  by construction and was never estimated. A section with no data
  reports `NA` for both columns, since a zero would claim it held none
  of the total rather than that nothing was observed there. Neither
  column is produced on the grouped path, unchanged. No existing number
  moved.

- The three sectioned product totals now report
  `expansion_decomposition` alongside `se_expansion`
  ([\#238](https://github.com/chrischizinski/tidycreel/issues/238)).
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  each gathered the per-section decomposition, used it in
  `combine_section_variances()`, and then called `new_creel_estimates()`
  without it.

  The constructor states the invariant where it stores the field: one
  entry per row of `estimates`, `NULL` exactly when `se_expansion` is. A
  component was reported with nothing behind it, so `se_expansion` was
  recoverable from nothing and a combination over a wider partition – a
  season, or several water bodies – had no group index to work from.
  That index is what lets a “partial” geometry be resolved exactly
  instead of refused, which is the mechanism behind
  [\#150](https://github.com/chrischizinski/tidycreel/issues/150).

  Each section’s entry is scaled by that section’s rate, as
  `se_expansion` already was, so the per-row identity
  `sqrt(sum(decomposition^2)) == se_expansion` holds on the reported
  product scale. The `.lake_total` entry is keyed by party-size group
  rather than by section – the groups summed across the sections –
  because the section index is recoverable from the rows while the group
  index is not.

  No estimate or standard error moves. The lake row already consumed the
  decomposition through `combine_section_variances()`; only the
  reporting was missing. A design carrying no party-size expansion still
  returns `NULL` for both fields.

  Found while completing
  [\#230](https://github.com/chrischizinski/tidycreel/issues/230), which
  fixed the same defect in `estimate_effort_sections()`.

- `estimate_effort_sections()` now forwards `target` to the per-section
  estimator, and reports a standard error for `prop_of_lake_total`
  ([\#231](https://github.com/chrischizinski/tidycreel/issues/231)).

  The `target` argument was dropped by a positional call, so every
  section was computed on `"sampled_days"` while the returned object was
  labelled with the caller’s target. The lake row read `design$survey`
  directly rather than going through `get_effort_target_design()`, so it
  was stuck on sampled days too. On a calendar holding three times the
  sampled days, `target = "stratum_total"` returned `104, 50, 154` – the
  sampled-day figures, unchanged in every row – while reporting
  `effort_target = "stratum_total"`. Nothing in the table disagreed with
  anything else; only the label was wrong. It now returns
  `312, 150, 462`.

  This was unreachable from
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  which aborts for a sectioned design whenever
  `target != "sampled_days"`. That abort describes itself as temporary,
  and this is the estimand-mislabelling class rather than an arithmetic
  error, so it is cheaper to forward the argument now than to remember
  it when the guard is lifted. Behaviour for `"sampled_days"` is
  unchanged: `get_effort_target_design()` returns `design$survey` for
  that target.

  `prop_of_lake_total` was a bare division of two survey estimates,
  reported without uncertainty in a table where every other quantity
  carries a standard error. It is a ratio of a domain total to the
  overall total, both estimated from the same design and therefore
  correlated – the denominator contains the numerator. The new
  `se_prop_of_lake_total` column and the proportion now come from one
  [`survey::svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html)
  call, which handles that correlation and keeps the reported error
  attached to the number beside it rather than to a parallel derivation
  free to drift from it. The point estimate is unchanged.

  The `.lake_total` row reports `se_prop_of_lake_total = 0`. That is a
  structural zero rather than an unpropagated component: the lake
  total’s share of itself is exactly 1 by construction and was never
  estimated, so `NA` would assert an uncertainty that does not exist. An
  absent section reports `NA` for both, since it has no share to report.

  Found by the sectioned/hybrid seam audit.

### Documentation

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  now document why they have no `targeted` argument
  ([\#307](https://github.com/chrischizinski/tidycreel/issues/307)).

  A targeted rate is conditional on having recorded the species; total
  effort is not. Multiplying them applies a conditional rate to an
  unconditional base: on the package’s example data one species’ rate is
  0.48 fish/hr over all 50 trips and 2.00 fish/hr over the 12 that
  caught it, so expanding the targeted rate by total effort returns
  roughly 223 fish where 30 were actually caught. The domain-consistent
  product needs the season-wide effort of species-catching trips, which
  no creel design observes. A targeted rate is therefore available and a
  targeted total is not, as a property of the estimand rather than a gap
  in the implementation.

- [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md)
  no longer attributes either of its imputation models to a paper that
  does not contain it
  ([\#297](https://github.com/chrischizinski/tidycreel/issues/297)).

  Both citations named the wrong work. The negative binomial GLMM was
  credited to a real Afrifa-Yamoah et al. (2020) paper — but the group’s
  *climate* time-series paper, which imputes weather data with
  expectation maximisation and LSTM neural networks, and which the
  relevant paper itself cites for that purpose. The relevant one is

  > Afrifa-Yamoah, E., Taylor, S.M., Fisher, A. & Mueller, U. (2020).
  > Imputation of missing data from time-lapse cameras used in
  > recreational fishing surveys. *ICES Journal of Marine Science*
  > 77(7-8): 2984-2994.

  and swapping it in unqualified would have repeated the defect at a
  finer grain: that paper evaluates nine models in a fully conditional
  specification multiple-imputation framework and concludes that
  **zero-inflated Poisson** models “were generally ranked best”,
  reporting the negative binomial fits as slow and cumbersome to
  converge. Its fixed effects are climatic covariates and its random
  intercepts are temporal classes; neither appears here. It is now cited
  for what it does support — the multiple-imputation framing behind
  `m > 1` and
  [`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md).

  The Poisson GLM default was attributed in-text to “Hartill 2016”, with
  no matching reference entry to follow. Hartill et al. (2016) do impute
  camera outages with a GLM, but a cross-site one: the outage ramp’s
  daily count is predicted from the counts at *two other ramps* the same
  day, square-root transformed as third-order polynomials, given fishing
  year, season and day-type. The word “Poisson” does not appear in the
  paper, and their stated reason for a cross-site model is that
  same-ramp neighbouring days were “not considered to be sufficiently
  representative” — an argument away from, not towards, a local mean.
  Both papers now carry full reference entries saying what each does and
  does not support, and a new “Where these imputation models come from”
  section states plainly that the two models offered are the package’s
  own choices.

  Also corrected in passing: the high-missingness warning told the user
  that results “may be unreliable (Afrifa-Yamoah 2020)”, where that
  paper reports “no clear systematic trend in the performance of the
  models with respect to … the proportion of missing data” and
  successfully imputed months of complete outage. The warning is kept —
  over half a stratum being model predictions is worth saying — but it
  no longer claims a source that says the opposite. A code comment
  describing the GLMM’s `(1 | site_col)` term as a random slope now
  calls it a random intercept, matching the formula and the `site_col`
  documentation. The description also no longer calls `strata_col` the
  model’s “sole predictor”: it partitions the data, and a separate
  intercept-only model is fitted within each level.

  Documentation only; no estimate, imputed value or model changes.

- Corrected two bad references in
  [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  ([\#233](https://github.com/chrischizinski/tidycreel/issues/233)) —
  one fabricated, one mis-cited.

  The reference read “Greene, B.T. (1995). The ANGLER simulation
  model. N. Am. J. Fish. Manage. 15: 743-750.” **No paper by that title
  exists**, and every field of the citation was wrong. The work the
  simulator actually draws on is

  > Greene, C.J., Hoenig, J.M., Barrowman, N.J. & Pollock, K.H. (1995).
  > Programs to simulate catch rate estimation in a roving creel survey
  > of anglers. DFO Atlantic Fisheries Research Document 95/99.

  — a Department of Fisheries and Oceans technical report describing two
  S-PLUS functions that build an angler population and simulate a roving
  clerk, not a journal article, which is why no Crossref search for it
  returns anything. The author is Colin J. **Greene** with three
  coauthors, not a solo “B.T. Greene”, and it never appeared in *North
  American Journal of Fisheries Management*.

  Found while verifying that one, and a different kind of error: the
  Petrere reference is a real paper, cited with the right title, authors
  and year, but given the wrong journal, volume and pages — “Fish. Res.
  106: 325-333” for a paper published in *Brazilian Journal of Biology*
  **70**: 483-491. Corrected, with its DOI added.

  Su & Clapp (2013) was checked at the same time and is correct as
  cited.

  The `@details` sentence claimed the generative model “follows Su &
  Clapp

  2013. and Greene (1995)” without saying which part came from which.
        Greene et al.’s simulated anglers are deterministic — evenly
        spaced around the shoreline, all starting one hour into an
        eight-hour day, trip lengths alternating between 3 and 6 hours —
        so the three distributional levels are not from that paper. Only
        the roving-clerk step is: length-biased interception, with catch
        recorded up to the interview time. The docs now say so.

  **No computation changes.** Documentation only.

- Corrected the attribution of the camera calibration ratio, which cited
  Hartill et al. (2020) for an estimator that paper does not contain
  ([\#236](https://github.com/chrischizinski/tidycreel/issues/236)).
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  estimates `rho`, the hours of effort per camera count, as a ratio of
  sums over the days carrying both a count and interviews, and applies
  it to the stratum’s full count total.

  Hartill et al. (2020) is a **review** of digital camera monitoring. It
  presents no estimator and no variance, and where it discusses
  combining cameras with creel data it cites others. The earlier sweep
  in [\#235](https://github.com/chrischizinski/tidycreel/issues/235)
  replaced a fabricated Hartill reference with the real one and verified
  that the DOI resolved; it did not ask whether the resolved work
  supports the formula attached to it, which is a separate question that
  metadata cannot answer.

  The citation is now split by what each source actually carries. The
  estimator and its variance are **Cochran (1977)**: the counts are the
  first phase of a double sample and the interview days the second,
  which is the structure of Chapter 12 (Section 12.9, p. 343), and the
  ratio’s variance is eq. 2.46 with the finite-population correction
  omitted. The **practice** of calibrating camera counts against paired
  creel observations is credited to Hartill et al. (2016), van Poorten
  et al. (2015) and Eckelbecker et al. (2022) — each of which uses a
  different estimator: a per-day classification proportion, a
  hierarchical Bayesian model, and a fitted linear correction
  respectively.

  [`?est_effort_camera`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  now states plainly that the ratio-of-totals form is this package’s own
  application of standard double-sampling ratio estimation, not a
  reproduction of a published fisheries estimator. In particular it is
  not Hartill et al.’s (2016) `rho`, which is a dimensionless proportion
  of observed boats that were fishing, estimated per day from interviews
  that are a subsample of the camera’s own frame, with a bootstrap
  variance.

  [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md)
  also carried the Hartill et al. (2020) reference, for a function that
  imputes camera outages by a per-stratum Poisson GLM or a negative
  binomial GLMM. The review supports neither, and the entry is removed.

  **No computation changes.** This release alters documentation,
  comments and the camera vignette only.

- Corrected the framing of
  [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md),
  which described *access* and *roving* as though they were count
  methods
  ([\#246](https://github.com/chrischizinski/tidycreel/issues/246)).

  They are not. In the creel literature access and roving describe how
  anglers are **interviewed** – access interviews intercept completed
  trips as anglers leave, roving interviews intercept incomplete trips
  while anglers are still fishing, and the two require different
  catch-rate estimators (Pollock et al. 1994). A survey mixing them is a
  *hybrid interview* design. Counts are described by their own methods:
  instantaneous, progressive, bus-route, camera or aerial – the values
  [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  accepts for `survey_type`, none of which is “access” or “roving”.
  tidycreel already carries the interview axis on
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  via `interview_type`.

  The help page previously stated that `component` “names a survey
  method”, and the glossary defined a hybrid design as “fixed
  access-point counts plus roving-route counts”. Both are now corrected:
  the two components are two disjoint **count frames**, in practice
  angler-type domains such as boat and bank anglers, and the
  `access`/`roving` argument names are inherited from the interview
  vocabulary and flagged as under review. No behaviour changed.

- Corrected five references that named papers which do not exist, or
  whose DOI resolved to an unrelated paper. Found by checking every DOI
  in the package against Crossref after the camera citation turned out
  to be wrong.

  - **Hartill et al. 2020**, cited by
    [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md),
    `estimate_effort_camera()` and
    [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md),
    gave a title, an author list and a journal that belong to no paper,
    and a DOI (`10.1016/j.fishres.2020.105706`) that resolves to a study
    of age determination in sawsharks. The real reference is Hartill,
    Taylor, Keller and Weltersbach 2020, *Digital camera monitoring of
    recreational fishing effort: applications and challenges*, Fish and
    Fisheries 21:204-215, .
  - **De Lury 1958**, cited by
    [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
    and the mark-recapture vignette, used `10.1139/f58-002`, which is
    *The Abundance and Distribution of the Northern Sea Lion*. The
    correct DOI is `10.1139/f58-003`; it is one article later in the
    same issue.
  - **Askey et al. 2018**, cited by
    [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md),
    `example_aerial_glmm_counts` and the aerial GLMM vignette, had the
    right DOI but an invented title and the wrong pages, and the
    vignette named four authors none of whom wrote it. It is *Angler
    effort estimates from instantaneous aerial counts*, NAFM 38:194-209.
  - **Su and Clapp**, cited by
    [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md),
    is in Transactions of the American Fisheries Society 142:234-246
    under the title *Evaluation of sample design and estimation methods
    for Great Lakes angler surveys*, not in NAFM 33:895-909 under the
    title given.
  - **Feltz and Middaugh 2025**, cited by
    [`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md),
    was recorded as in press under a title the paper does not carry. It
    is published as *Improving efficiency of estimating angler effort
    using low-frequency time-lapse camera data*, NAFM 45:322-332.

  No estimator changed. What changed is that following a reference now
  reaches the work it claims to. Two related questions are tracked
  separately: the provenance of the
  [`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md)
  camera-day minimums, which were attributed to the Feltz and Middaugh
  title that does not exist
  ([\#234](https://github.com/chrischizinski/tidycreel/issues/234)), and
  the unverified Greene 1995 citation in
  [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  ([\#233](https://github.com/chrischizinski/tidycreel/issues/233)).

### Internal

- [`creel_n_effort()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_effort.md)
  and
  [`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md)
  now share one internal implementation instead of holding two copies of
  the same 37 lines
  ([\#295](https://github.com/chrischizinski/tidycreel/issues/295)).

  The two are the same stratified allocation reached through two
  vocabularies — sampling days for angler contact, camera-days for a
  camera deployment — and after
  [\#234](https://github.com/chrischizinski/tidycreel/issues/234)
  removed the camera-only warning their bodies were byte-identical. Two
  copies of one computation is how a fix lands in one twin and not the
  other, which this package has hit repeatedly with the three near-twin
  `creel-estimates-total-*.R` files.

  **No user-visible change.** Both functions keep their exports, their
  separate help pages and their own vocabulary; validation moved into
  the shared internal but the checkmate assertions name the same
  arguments, so error messages are unchanged. Verified over 2,000 random
  inputs against the previous implementation: zero differences. A test
  now pins the two entry points as identical, so a future re-copy that
  edits one of them fails.

## tidycreel 5.2.0 “River Carpsucker” (2026-08-28)

### Breaking changes

- [`summarize_by_day_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_day_type.md)
  and
  [`summarize_boat_composition()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_boat_composition.md)
  now resolve the day type column instead of assuming it is the first
  stratum
  ([\#221](https://github.com/chrischizinski/tidycreel/issues/221)).
  Both read `design$strata_cols[1]` and labelled whatever they found
  there `day_type`. But
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  preserves the order the caller declared their strata in, so that index
  is a declaration order, not a definition: a design declaring
  `strata = c(site, day_type)` produced a table of site names under a
  `day_type` header, with no warning, and the real weekday / weekend
  breakdown absent entirely.

  Resolution order is now an explicit `day_type_col` argument, then a
  stratum actually named `day_type`, then the first stratum – which
  warns and names the column it chose when the design declares more than
  one. A single-stratum design resolves silently and is unaffected, so
  the documented `strata = day_type` workflow does not change.

  **This moves numbers for multi-stratum designs.** On a six-day
  two-site fixture whose boat composition is driven by site,
  [`summarize_boat_composition()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_boat_composition.md)
  reported 90% / 10% – the per-site means under a `day_type` header –
  where the per-day-type figures are 63.3% / 36.7%.
  [`summarize_by_day_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_day_type.md)
  moves labels rather than counts in the balanced case, which is what
  made it invisible: the 6 / 6 site split and the 6 / 6 weekday /
  weekend split are the same numbers.

  A stratum has no canonical name in this package – the caller names
  their own calendar columns – so this is a resolution with a documented
  fallback, not a lookup. Pass `day_type_col` when neither inference
  applies.

  This is the same defect class as
  [\#216](https://github.com/chrischizinski/tidycreel/issues/216), which
  was the identical `strata_cols[1]` shortcut on the camera calibration
  path. Found while fixing that issue and recorded rather than fixed
  inline.

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  and the three total estimators now refuse camera designs
  ([\#214](https://github.com/chrischizinski/tidycreel/issues/214)). A
  camera count is a daily ingress total – a count of arrivals – not an
  instantaneous count of anglers present. The dispatch chain in
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  branches on `bus_route`, `ice` and `aerial`, and camera had no branch,
  so it fell through to the instantaneous path and its counts were
  summed as though they were snapshots of how many anglers were present.
  The result was a plausible number with a plausible standard error: on
  the package’s own example data, 613 “angler visits” where the
  calibrated estimator returns 111 angler-hours.

  The camera vignette documented that route. It called
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  for both sub-modes, stated that camera designs “feed into the same
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  … pipeline – no changes”, never mentioned
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md),
  and wrapped every call in
  [`suppressWarnings()`](https://rdrr.io/r/base/warning.html). So the
  guards added by
  [\#136](https://github.com/chrischizinski/tidycreel/issues/136),
  [\#137](https://github.com/chrischizinski/tidycreel/issues/137),
  [\#142](https://github.com/chrischizinski/tidycreel/issues/142) and
  [\#158](https://github.com/chrischizinski/tidycreel/issues/158) all
  sit in a function the documentation never reached: a design carrying
  imputed counts, a stratum with one paired interview day, a repeated
  count date, and an uncalibrated raw expansion each went unreported on
  the documented path.

  The refusal is raised at all four entry points, not only in
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  because
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  call `estimate_effort_total()` directly and never pass through it.
  Guarding only
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  would have left the totals building a product from the same arrival
  count – multiplying a rate per angler-hour by a count of arrivals and
  reporting it as fish.

  Refusing rather than dispatching is deliberate.
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  already implements the calibrated estimator and carries the guards;
  giving those guards a second caller to be right about is how the split
  arose. It also takes arguments the generic signature has nowhere to
  put – `interviews`, `n_anglers`, `h_open`, `calibration` – so a silent
  dispatch would have to guess them.

  To fix an affected analysis, call
  `est_effort_camera(design, interviews = , n_anglers = )` for the
  calibrated estimate, or
  `est_effort_camera(design, calibration = "none", h_open = )` to expand
  the raw counts under a declared assumption of one angler-hour per
  count per hour open. Catch rates are unaffected – they come from the
  interviews and never touch the camera – but there is no camera catch
  **total**, and the vignette now says so rather than demonstrating one.

- `estimate_angler_n(method = "schumacher", ci_method = "bootstrap")` is
  now refused rather than silently ignored
  ([\#209](https://github.com/chrischizinski/tidycreel/issues/209)). The
  Schumacher-Eschmeyer branch appended no `ci_lo_boot`/`ci_hi_boot`
  columns and attached no `boot_samples`, and raised nothing at all – so
  an explicitly requested inference method vanished, and
  `estimate_mr_harvest(ci_method = "bootstrap")` then aborted telling
  the caller to do what they had already done.

  The bootstrap is not implemented for this estimator on statistical
  grounds rather than for want of effort. The other three methods
  resample recaptures, `m_k ~ Binomial(n_k, m_k/n_k)`, which is coherent
  where the recaptures are the random component. Schumacher-Eschmeyer’s
  published variance is the residual mean square of a weighted
  regression through the origin (Seber 1982 eq. 4.17) – the scatter of
  the observed points about the fitted line, which is a different
  quantity from binomial noise in `m`. Resampling `m_k` alone would
  report a narrower, differently-defined uncertainty under the same
  column names.

  This breaks any call that combined the two. Such a call previously
  returned a correct point estimate and a correct regression interval,
  so the fix is to drop `ci_method = "bootstrap"`, which changes nothing
  about the numbers returned. `"logit"` and `"delta"` both give that
  interval. Use `method = "schnabel"` where a bootstrap interval is
  genuinely required.

- Repeated sampling units with no count time are now refused at
  estimation rather than warned about
  ([\#193](https://github.com/chrischizinski/tidycreel/issues/193)). Two
  counts on one day are two looks at that day, not two sampled days: the
  day’s effort is the mean of its counts, and the spread between them is
  the within-day variance component. That averaging has always been what
  `count_time_col` triggers – but rows repeating a unit *without* one
  bypassed it entirely and reached
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html),
  which sums them. The reported effort came back multiplied by the
  number of counts per unit (measured at exactly k-fold for k = 1..4)
  and propagated undiminished into catch, harvest and release totals,
  while `se_within` was reported as `0`, indistinguishable from a
  within-day component that had been evaluated and found to be nil.

  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  warned about this, and its sibling check already *aborted* on rows
  identical in every column – so the harmless case (a double entry) was
  refused while the dangerous one (a genuine second count) was merely
  announced. The package cannot tell the two apart from the table: rows
  sharing a unit key are either repeat counts, which average, or
  undeclared distinct units, which sum, and only the surveyor knows
  which. It now asks rather than guesses.

  To fix an affected analysis, say what separates the rows –
  `count_time_col` for repeat counts, or `unit_cols` for distinct units
  – after which they are aggregated correctly and the within-day spread
  is retained.

  The refusal is raised by
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  not
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  so estimators that never sum these rows are unaffected:
  [`estimate_effort_aerial_glmm()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_aerial_glmm.md)
  models counts against their flight time and keeps its several rows per
  day.
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  still warns, so the problem is reported next to the call that
  introduced it.

- [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  now estimates the calibration ratio within every stratum the design
  declares, not within the first stratum column only
  ([\#216](https://github.com/chrischizinski/tidycreel/issues/216)). A
  design created with `strata = c(day_type, site)` has strata `day_type`
  x `site`, but the camera ratio path read `design$strata_cols[1]` and
  keyed both the calibration and the count total on it. One pooled
  hours-per-count ratio was formed over the coarser partition and
  applied to counts belonging to a stratum that never contributed to it.

  Multi-column-stratified camera estimates change. On an eight-day
  two-site fixture where north fishes 40 h on 10 counts and south 10 h
  on 100 counts, with interviews on three north days and one south day,
  the estimate was `440` against a per-stratum truth of `200` – a 2.2x
  overestimate with no warning. The factor is set by how unevenly
  interview effort is allocated across the dropped columns, so it is
  unbounded in principle.

  Where every day is an interview day the ratio of sums telescopes and
  the point estimate is unchanged, but the standard error still moves:
  on the balanced version of that fixture the calibration component was
  `107.2` against a within-stratum truth of `0`, because pooling two
  dissimilar site regimes inflates the ratio residuals.

  Estimating within the declared strata puts fewer paired days in each
  stratum, so
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  may now report an `NA` standard error where it previously reported a
  number: a stratum with one paired interview/count day has no
  measurable ratio variance
  ([\#136](https://github.com/chrischizinski/tidycreel/issues/136)), and
  a sum missing an unknown term is a lower bound rather than a standard
  error. The warning names the stratum. Adding a second matched
  interview day in that stratum recovers the SE.

  `interviews` must now contain every column in `design$strata_cols`. A
  missing one is an error naming the column, where before the
  calibration proceeded on whichever columns the table happened to
  carry.

  Single-column-stratified camera designs – every fixture in the
  package’s own examples and tests – are bit-identical.

- [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  no longer treats a missing camera count as a zero-effort day on the
  ratio-calibration path
  ([\#215](https://github.com/chrischizinski/tidycreel/issues/215)).
  `na.rm = TRUE` was passed to `svytotal` through `svyby`, so an outage
  day’s count was dropped from the numerator while its population day
  stayed in the frame – making it contribute exactly zero hours to the
  total, with no error, no warning and no message.

  On the package’s own five-day fixture, setting one non-interview day’s
  count to `NA` moved the estimate from `18.97` to `15.00`, a 21%
  undercount. That `15.00` was bit-identical to the estimate obtained by
  deleting the row outright, which is the demonstration: the missing day
  contributed nothing while `n` still reported `5`.

  The raw-count branch of the same function passed no `na.rm` and
  already returned `NA` for the same input, so one function answered one
  input two opposite ways depending on which branch it took. Both now
  return `NA`, and both now warn – naming the affected dates, the
  `camera_status` values that explain them, and
  [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md)
  as the remedy. The count is not imputed or reweighted here: which day
  is missing is informative, so the treatment is the caller’s to choose.

  Because missing rows are no longer dropped,
  [`survey::SE()`](https://rdrr.io/pkg/survey/man/SE.html) can now
  report `NaN` for a stratum whose total is `NA`. That is normalised to
  `NA_real_`, since the calibration component already uses `NA` for the
  same condition
  ([\#136](https://github.com/chrischizinski/tidycreel/issues/136)) and
  one function should not report one unknown two ways.

  The [`suppressWarnings()`](https://rdrr.io/r/base/warning.html) around
  the stratified count total is removed, so `survey`’s own diagnostics
  reach the caller. It previously swallowed every warning `svyby`
  raised, which is half of why an outage produced a confident wrong
  number. It was also unnecessary: the benign “No weights or
  probabilities supplied” note it was presumably there for comes from
  [`svydesign()`](https://rdrr.io/pkg/survey/man/svydesign.html) when
  the design is built, not from
  [`svyby()`](https://rdrr.io/pkg/survey/man/svyby.html), and removing
  the wrapper surfaces no new warnings across the test suite.

  Camera surveys with complete counts are unaffected.

- The three total estimators now derive the reported `unit` from their
  two factors instead of writing the literal `"fish"`
  ([\#213](https://github.com/chrischizinski/tidycreel/issues/213)). A
  total is `"fish"` only when a per-angler-hour rate multiplies an
  effort in angler-hours; anything else reports `NA_character_`.

  There are two ways to fail to cancel, and both were labelled `"fish"`:

  - The effort unit is unknown. `design$effort_unit` is `NA` whenever
    [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
    received no `period_length_col`, because a bare count column may be
    an instantaneous head count or effort the caller already expanded,
    and nothing can tell the two apart. Unknown times known is unknown.
  - The denominators disagree. A rate per party-hour times an effort in
    angler-hours is not a count of fish. `warn_party_hours_product()`
    already reported that seam, but the result still carried a confident
    label through it.

  **This changes the reported unit for the common workflow.** The
  package’s own `example_counts` has no period-length column, so a
  design built from it now reports `unit = NA` on its totals where it
  previously reported `"fish"`. Point estimates, standard errors and
  confidence intervals are unchanged – only the label moves. Supply
  `period_length_col` to
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  and `n_anglers` to
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md),
  to make the unit derivable.

  The same literal appeared three more times on the bus-route and ice
  total paths (`R/creel-estimates-bus-route.R`), which reach a different
  constructor. Those are keyed on `interview_effort_unit()` rather than
  `design$effort_unit`, since that is the effort those totals are built
  from. Bus-route designs whose interviews carry a party size are
  unaffected: their units already cancelled, and now they are shown to.

  This follows the rule
  [`estimate_effort_per_acre()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_per_acre.md)
  already used – compose the unit from its inputs, and an unknown input
  yields an unknown result.

- [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  now reports the within-day variance component instead of a literal `0`
  ([\#217](https://github.com/chrischizinski/tidycreel/issues/217)).
  `add_counts(count_time_col = )` averages several counts on one day
  into a daily mean and stores the within-day components (`ss_d`, `k_d`)
  on the design; the camera estimators never read them. The standard and
  aerial estimators have always called
  `compute_within_day_var_contribution()` for exactly this, so the
  machinery existed and only the call was missing.

  On a five-day fixture with two counts per day, widening the within-day
  spread from zero to +/-30 counts – holding every daily mean, and
  therefore the point estimate, fixed – moved
  `design$within_day_var$ss_d` from `0` to `1800` per day and left the
  reported SE bit-identical at `3.266133`. It is now `5.991888`, with
  `se_within` of `5.023454` where it was `0`.

  The component is scaled by the stratum’s calibration ratio on the
  ratio path and by `h_open` on the raw path, because the stored
  quantity is a variance of the stratum count total and each path
  multiplies that total by a different factor. It is combined with the
  between-day component at the variance level rather than by adding two
  standard errors in quadrature, so a within-day variance of exactly
  zero leaves existing estimates bit-identical.

  `se_within` remains `0` for a design with one count per day. That is
  the one case where a zero is right: there is no within-day variation
  to measure, so the component is nil by construction rather than
  unknown. Designs built without `count_time_col` are therefore
  unaffected.

### Bug fixes

- [`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md)
  requires `se_C` when `C` is a bare number
  ([\#208](https://github.com/chrischizinski/tidycreel/issues/208)). It
  previously reached `if (se_C < 0)` holding a `NULL` and failed as
  `argument is of length zero` – loud, so no wrong number ever escaped,
  but uninformative on an entirely plausible call. The error now names
  the argument and points at the object route added in
  [\#206](https://github.com/chrischizinski/tidycreel/issues/206), which
  supplies the standard error itself. Defaulting the absent case to `0`
  was rejected: a zero standard error cannot be told apart from a
  variance that never propagated.

- The `reporting_rate` documentation said the correction adjusts the
  exploitation rate *downward*, contradicting the formula printed beside
  it ([\#207](https://github.com/chrischizinski/tidycreel/issues/207)).
  It adjusts **upward**: under-reporting means the recoveries actually
  observed understate how many tagged fish were removed, so dividing by
  `lambda < 1` restores them and at `lambda = 0.5` the estimate doubles.
  The code was correct throughout and is unchanged; only the wording was
  wrong. The direction is now also asserted in the test suite, so prose
  and arithmetic cannot drift apart again silently.

- [`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md)
  now accepts the
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  result itself for `C`, and checks it
  ([\#206](https://github.com/chrischizinski/tidycreel/issues/206)).
  `u = (C/T)(m/n)/lambda` is the fraction of the tagged cohort removed
  *over the whole season*, so `C` must be a period total while `T` is
  the full cohort – but
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  defaults to `target = "sampled_days"`, and `C` arrived as a bare
  number with its estimand stripped off. The shortest correct-looking
  pipeline was therefore the wrong one, and it failed silently: on a
  survey sampling 6 of 30 days the exploitation rate came back
  understated five-fold, inside `[0, 1]` so the range guard never fired,
  with a standard error that scaled down with it. The factor is the
  sampling fraction, so sparser surveys were wrong by more.

  Passing the object lets the target be read and a sampled-day total
  refused. It also makes the catch-for-harvest substitution detectable –
  released fish were never removed from the tagged cohort, and while
  both totals are counts of fish, the method is recorded on the object.
  A stratum total warns rather than aborting, since it is correct when
  `T` is that stratum’s cohort. Supplying `se_C` alongside an object is
  an error; the standard error is read from it.

  Bare numeric `C` keeps working unchanged and now reports that its
  target could not be verified. No estimate changes on any existing call
  – the object and numeric paths return identical results for the same
  total.

- [`read_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/read_schedule.md)
  restored only four column types, so `window_id` came back as character
  ([\#194](https://github.com/chrischizinski/tidycreel/issues/194)). The
  column is added by
  [`attach_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/attach_count_times.md)
  rather than by
  [`generate_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/generate_schedule.md),
  and `coerce_schedule_columns()` matches an allow-list by name, so a
  [`write_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/write_schedule.md)
  -\>
  [`read_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/read_schedule.md)
  round trip was not type-stable for it: a join against an integer
  `window_id`, an arithmetic comparison, or an
  [`identical()`](https://rdrr.io/r/base/identical.html) check silently
  saw a character vector. `window_id` is now restored to integer using
  the same guard `period_id` already used, so numeric ids become
  integers while character window labels are preserved. No estimate
  changes – schedules carry no quantities that reach an estimator.

- The `aerial-glmm` vignette compared the GLMM against the simple aerial
  estimator on one design holding four overflights per day, with no
  count time declared. The simple estimator sums, so the figure it
  published was four times the correct one (roughly 20,370 angler-hours
  against 5,092.5). The comparison now builds a second design that
  declares the flights via `count_time_col`, aggregating them to daily
  means; the GLMM continues to read the individual flights, which is
  what it fits the diurnal curve against.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now records `unit_cols` on the design. It was previously validated and
  discarded, leaving the design unable to distinguish a declared
  multi-column sampling unit from an undeclared repeat.

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  on an ice design renamed its `estimate` column to record the effort
  type, so `tidy()` returned `total_effort_hr_on_ice` (or
  `total_effort_hr_active`) and no `estimate` at all
  ([\#199](https://github.com/chrischizinski/tidycreel/issues/199)). Ice
  was the only design to do this – including the degenerate bus route,
  which is what an ice design is. Generic code reading the documented
  accessor, `tidy(x)$estimate`, a rollup across strata or species, or a
  report template, received `NULL`, and `sum(NULL)` is `0`: a season
  total came back as zero rather than as an error. The effort-type
  column is now an alias rather than a replacement, so both names are
  present and agree.

- Bus-route and ice standard errors were computed over interview rows
  rather than over the sampling unit
  ([\#198](https://github.com/chrischizinski/tidycreel/issues/198)).
  `build_interview_survey()` passed `ids = ~1`, declaring every
  interview its own PSU. Malvestuto (1996, section 20.2.3) defines this
  design as stratified two-stage probability sampling – fishing days are
  the primary sampling units, and secondary units are chosen within them
  – so several anglers contacted on one day are not independent draws
  from the frame.

  Reported precision was therefore a function of interview-recording
  convention. Splitting one interview into two half-effort rows at the
  same site left the Horvitz-Thompson estimate exactly unchanged and
  shrank the standard error by `1/sqrt(2)`: an agency recording one row
  per angler looked more precise than one recording one row per party
  for the same survey.

  The bus-route and ice estimators now use the ultimate-cluster
  estimator, taking the variance between PSU totals, so partitioning
  interview rows within a day leaves both the estimate and the standard
  error unchanged. Access-point and roving designs are untouched – there
  the interview genuinely is the sampling unit and `ids = ~1` is
  correct.

  **No point estimate changes.** Standard errors and confidence
  intervals on bus-route and ice designs do change, and not all in one
  direction: on the Calamus 2016 fixture `catch_total` falls by more
  than half while `effort_total` roughly doubles. Direction is a
  property of the data.

- The stratified sample-size functions reported a `total` that was not
  the sum of the per-stratum values, and
  [`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md)
  rendered it as though it were
  ([\#195](https://github.com/chrischizinski/tidycreel/issues/195)).
  `total` is Cochran’s *n*, solved from the variance equation before
  allocation; each stratum is then rounded up from it independently, so
  the parts sum to as much as `k - 1` more for `k` strata. Printed
  beneath rows named after strata, in a column named `n_required`, that
  row read as their sum and under-booked the survey by the difference.

  `total` is unchanged — it is a real quantity and was documented as
  such.
  [`creel_n_effort()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_effort.md),
  [`optimal_n()`](https://chrischizinski.com/tidycreel/dev/reference/optimal_n.md)
  and
  [`creel_n_camera()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_camera.md)
  now additionally return `allocated`, the sum of the per-stratum
  values, which is what the returned allocation commits to and the
  number to budget against.
  [`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md)
  reports both rows. Code reading these results by name is unaffected;
  code depending on the length or exact names of the returned vector
  will see one more element.

  No estimate changes. This is a planning-stage reporting fix — the
  per-stratum values were correct throughout, and rounding each up is
  deliberate, keeping every stratum at or better than its share of
  `cv_target`.

## tidycreel 5.1.0 “Sturgeon Chub” (2026-08-23)

### Bug fixes

- Expanded effort targets (`target = "stratum_total"` and
  `"period_total"`) understated the total whenever a sampled day carried
  more than one count row
  ([\#183](https://github.com/chrischizinski/tidycreel/issues/183)). The
  two sides of the expansion factor `N_h / n_h` counted different
  things: the numerator counted calendar rows, the denominator counted
  rows of the attached counts table. A day holding k rows — two shift
  periods, three spatial sections — therefore divided every weight by k,
  and the season total came back low by exactly that factor, with no
  error and no warning.

  Both sides now count distinct sampling units, so the ratio is days
  over days however many rows a day carries. Rows sharing a day are
  summed into it before the expansion, which is what the
  Horvitz-Thompson estimator intends.

  Two configurations change value, and both were wrong before: a design
  whose counts carry a within-day dimension (the shipped
  `example_sections_counts` expanded to 282 where the hand calculation
  gives 846), and one whose calendar lists the frame at a finer
  resolution than the day, which expanded as though the season held more
  days than it does. A design with one count row per sampled day — the
  shape of every existing test — is unaffected.

  Estimates now report when a day carries several rows, so the reader
  can see that the quantity being expanded is a day rather than a row.

  Registered sectioned designs never reached this:
  [`add_sections()`](https://chrischizinski.com/tidycreel/dev/reference/add_sections.md)
  refuses expanded targets outright.

## tidycreel 5.0.0 “Pallid Sturgeon” (2026-08-22)

### New features

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  gains `count_time_col`, naming the time a count was taken
  ([\#129](https://github.com/chrischizinski/tidycreel/issues/129)). A
  count row is one observation at one moment, not a day’s total, and
  sources routinely record several on a sampled day; the time is the
  only thing that tells those rows apart. Map it whenever the source
  records one and pass the fetched `count_time` to
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)’s
  `count_time_col`. Optional, and carried through as character rather
  than parsed — it is a label that distinguishes observations, not a
  quantity, and a source may write a clock time in any format.

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  gains `length_bin_col` and `length_count_col`, the pair a source needs
  when it reports released fish as length groups rather than
  measurements
  ([\#127](https://github.com/chrischizinski/tidycreel/issues/127)). A
  binned row is frequency-weighted — “350-400, 5 fish” is five fish — so
  the count has to travel with the label. Both are optional and absent
  from the required-column set: a source that measures every fish maps
  neither and is unaffected. Map the label to `length_bin_col` rather
  than `length_mm_col`, whose name asserts a unit the label does not
  carry.

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  gains `value_maps`, declaring what a source’s codes mean for the three
  columns whose meaning is a fixed vocabulary rather than a number —
  `trip_status`, `catch_type`, `length_type`
  ([\#128](https://github.com/chrischizinski/tidycreel/issues/128)).
  Each entry maps the source’s own codes to canonical values,
  `c("1" = "complete", "2" = "incomplete")`. `tidycreel.connect` applies
  the map at the fetch, so a coded source reaches
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  speaking the vocabulary every downstream filter matches. Map targets
  are checked against the canonical vocabulary at construction, so a
  typo’d target is caught where the map is written rather than several
  stages later against the data.

- New
  [`creel_vocabulary()`](https://chrischizinski.com/tidycreel/dev/reference/creel_vocabulary.md)
  returns those canonical vocabularies. Exported because
  `tidycreel.connect` translates source codes and must check its targets
  against the same list this package filters on — a second copy would be
  free to drift from this one.

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  gains `strata_cols`, naming the stratum columns to carry through from
  the source
  ([\#171](https://github.com/chrischizinski/tidycreel/issues/171)). It
  is the one mapping here with no canonical tidycreel name on the other
  side:
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  matches `design$strata_cols` — the caller’s own calendar column names
  — against the names of the counts frame, so the mapping is two-sided.
  Names are the column the design refers to, values the source column
  holding it: `strata_cols = c(day_type = "DayType")`. An unnamed entry,
  `c("day_type")`, means the source already uses the design’s name.

### Bug fixes

- The advanced-use warning issued by
  [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)
  (formerly
  [`as_survey_design()`](https://chrischizinski.com/tidycreel/dev/reference/as_survey_design.md))
  no longer prints unevaluated cli markup. It was raised with
  [`rlang::warn()`](https://rlang.r-lib.org/reference/abort.html), which
  does not interpolate cli fields, so the line reached users as
  `Most users should use {.fn estimate_effort} instead.` It now uses
  [`cli::cli_warn()`](https://cli.r-lib.org/reference/cli_abort.html),
  as every other warning in the file already did. The test covering the
  message could not have caught this: its assertions sat behind an
  `if (!is.null(result))` that was never entered once the
  once-per-session warning had been consumed by an earlier test, and it
  closed with `expect_true(TRUE)`. It now resets that state and asserts
  unconditionally.

- The Calamus 2016 validation script now runs
  ([\#130](https://github.com/chrischizinski/tidycreel/issues/130)).
  `inst/validation/calamus-2016-validation.R` aborted at
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  — the fixture carries three numeric count columns and the call named
  none of them — so the package’s only end-to-end validation of its own
  reference outputs had not executed at all. It also called
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md),
  which returns HPUE (0.4226 here), where `reference-outputs.csv`
  records the Horvitz–Thompson total that
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  produces; a comment argued explicitly for the wrong one. Both fixed,
  and the script now reports 3/3 estimands within tolerance.

- `tests/testthat/test-validation-guard.R` can now fail when that script
  is broken
  ([\#130](https://github.com/chrischizinski/tidycreel/issues/130)). It
  previously accepted any error that was not the working-directory guard
  — its comment said “any other error (e.g. from load_all or estimators)
  is acceptable” — so it stayed green for the entire period the script
  was aborting. It now asserts the script runs to completion and that no
  estimand reports FAIL.

- [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  now accepts a `length` column whose name is not literally `length`
  ([\#127](https://github.com/chrischizinski/tidycreel/issues/127)).
  `length` is one of this function’s own arguments, so an unqualified
  [`length()`](https://rdrr.io/r/base/length.html) call in its body made
  R force that argument while searching for a function of that name, and
  any other column aborted with `object 'length_mm' not found` before a
  row was read. Every example and test passed `length = length`, which
  resolves to [`base::length`](https://rdrr.io/r/base/length.html) and
  hid it — while the two names `tidycreel.connect`’s fetch layer
  actually produces, `length_mm` and `length_bin`, both failed. The
  documented connect-to-design handoff for length data could not be run
  as written.

- Bus-route and ice totals now refuse a design with no complete trips by
  name
  ([\#128](https://github.com/chrischizinski/tidycreel/issues/128)).
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  and the bus-route rate estimators filter to completed trips, and a
  Horvitz–Thompson assembly handed a zero-row frame does not notice: it
  failed several calls later inside
  [`rowSums()`](https://rdrr.io/pkg/Matrix/man/colSums-methods.html)
  with `all arguments must have the same length`, which names nothing
  the caller can act on and reads like a package bug. The standard
  designs already aborted by name here; these now say the same thing,
  name the quantity that could not be produced, and point at
  `use_trips = "incomplete"` or `"diagnostic"` — never `"all"`, which a
  bus-route design does not accept, because an uncompleted trip supports
  a rate but never a total. No estimate changes: every affected call
  already failed, just unreadably.

- [`print()`](https://rdrr.io/r/base/print.html) on a `creel_schema` now
  groups `n_counted_col` under **interviews** rather than counts
  ([\#170](https://github.com/chrischizinski/tidycreel/issues/170)).
  Both enumeration columns live on the interviews table —
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  resolves them against the interviews frame and
  [`get_enumeration_counts()`](https://chrischizinski.com/tidycreel/dev/reference/get_enumeration_counts.md)
  reads them back off it — so a bus-route user reading the printed
  schema was told the enumeration count belonged to a table it is not
  in, while its own denominator was listed under another. Display only;
  no estimate was affected.

### Breaking changes

- [`summarize_by_zip()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_zip.md)
  and
  [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md)
  gain a `zip_col` argument, defaulting to `"zip_code"`. Both previously
  required a hardcoded raw field name from one agency’s database, which
  no general-purpose package should assume. Rename the column, or pass
  `zip_col`, to keep existing code working.

- [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  now **warns** rather than informs when `n_anglers` is omitted
  ([\#126](https://github.com/chrischizinski/tidycreel/issues/126)). The
  assumption it states is a claim about the data, not a note about a
  default: with any party larger than one, `.angler_effort` is
  party-hours while count-derived effort is angler-hours, so every rate
  denominator is wrong by the mean party size with no error raised. Pass
  `n_anglers = 1` to declare that the interviews really are one angler
  each; that silences the warning and, unlike omission, marks the effort
  as genuine angler-hours.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  refuses a counts table containing rows identical in every column
  ([\#152](https://github.com/chrischizinski/tidycreel/issues/152)).
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) sums
  the rows of `design$counts`, so a repeated row was counted twice: a
  six-day table rose from 65 to 77 angler-days and its standard error
  from 5.26 to 15.61, with only a warning. Previously CNT-06 warned; it
  now aborts, naming the affected rows.

  The check is on the whole row, not the sampling-unit key, and is
  deliberately independent of `unit_cols`. Two rows sharing a key are
  ordinary structure — two sections, two effort types, two counts within
  a day — and differ somewhere. Two rows differing in **no** column
  carry nothing that could distinguish one unit from another, so the
  table is malformed under every key, including a key that is wrong (as
  it has twice been:
  [\#155](https://github.com/chrischizinski/tidycreel/issues/155),
  [\#162](https://github.com/chrischizinski/tidycreel/issues/162)).

  Tables where the repeat is a genuine second observation are
  unaffected, since the counts themselves differ; CNT-06 still warns
  about those.

- [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  now removes the columns it consumed (`bank`, `boat_anglers`,
  `boat_count`) from its result. They are superseded by the derived
  count and by `expansion_basis`, and leaving them in produced a table
  that varied between sub-counts of one sampling unit —
  indistinguishable, to
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  from a structural dimension it had not been told about
  ([\#162](https://github.com/chrischizinski/tidycreel/issues/162)). The
  destination column is never dropped, even when it is also an input.
  Code reading a raw component off the result must read it from the
  input table instead.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  aborts, rather than silently taking a first value, when within-day
  aggregation would collapse rows that differ in a column the
  sampling-unit key does not contain
  ([\#162](https://github.com/chrischizinski/tidycreel/issues/162)). The
  error names the column and supplies a ready-made `unit_cols` call.

### Deprecated

- [`as_survey_design()`](https://chrischizinski.com/tidycreel/dev/reference/as_survey_design.md)
  is renamed to
  [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md)
  ([\#167](https://github.com/chrischizinski/tidycreel/issues/167)). The
  old name is srvyr’s principal entry point, and srvyr is the natural
  companion for tidy survey work, so attaching both packages masked one
  with the other depending on load order. A user who loaded srvyr second
  and called `as_survey_design(design)` got srvyr’s generic failing to
  dispatch on `creel_design`, with an error that said nothing about
  masking. The new name also matches the sibling
  [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  and states what the function does: it extracts the internal `survey`
  object rather than constructing a design.
  [`as_survey_design()`](https://chrischizinski.com/tidycreel/dev/reference/as_survey_design.md)
  keeps working and now warns; it delegates to
  [`as_creel_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_creel_svydesign.md),
  so the two cannot diverge.

### Statistical correctness

- The `calamus-2016` reference outputs record a re-baselined
  `catch_total` standard error, 55.7239 becoming 52.9963
  ([\#178](https://github.com/chrischizinski/tidycreel/issues/178)). The
  point estimate is unchanged and always was. The file was written once
  at v1.7.0 and never regenerated, so it had gone on recording a number
  the package stopped producing at v3.0.0, when the dimensional seam
  audit routed all three bus-route totals through
  `br_complete_trips_only()` — a filter the harvest total had always
  applied and the catch total never had.

  Nothing about the estimator changed here; only the record of what it
  produces. The fixture’s two incomplete-trip rows both carry
  `catch_count = 0`, so dropping them cannot move a Horvitz-Thompson sum
  — it moves only the interview count behind the variance, 24 to 22.
  That is worth stating plainly, because the divergence was first
  misread as evidence *against* the trip filter on the grounds that the
  point estimate was invariant to it: with zero-catch rows, invariance
  is guaranteed by construction and says nothing about the SE.

  The row was regenerated only after the responsible release was
  identified from the source history and the pre-v3.0.0 value reproduced
  exactly by disabling the filter on current code.
  `inst/extdata/calamus-2016/README.md` is new and records that
  reasoning, together with the standing rule that these outputs are not
  re-baselined to match current behaviour without it. `effort_total` and
  `harvest_total` are untouched and have reproduced bit-for-bit since
  v1.7.0.

- `inst/validation/calamus-2016-validation.R` now compares standard
  errors as well as point estimates — six comparisons where there were
  three
  ([\#178](https://github.com/chrischizinski/tidycreel/issues/178)).
  Comparing estimates alone is the reason the stale SE above survived
  three major versions: the script is the only thing that exercises the
  reference outputs, and the one quantity that had moved was the one it
  never looked at.

  Its guard test gains two related fixes. It now asserts *which*
  comparisons ran, not merely that none failed — a script that quietly
  stopped checking standard errors would otherwise still report no
  failure, which is the original blind spot one level up. And it no
  longer wraps the script in
  [`suppressMessages()`](https://rdrr.io/r/base/message.html): the
  script reports through
  [`message()`](https://rdrr.io/r/base/message.html), so suppressing
  them left the captured output empty and the existing “no FAIL in
  output” check passing on a zero-length vector, testing nothing.

- The sampling unit is now declarable:
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  gains `unit_cols`
  ([\#162](https://github.com/chrischizinski/tidycreel/issues/162)).
  Until now the unit was inferred from the design alone — the PSU column
  plus strata, section, and site — so a counts table carrying a
  dimension the design does not model was read as repeated units. That
  is exactly what
  [`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md)
  produces: it emits one row per `(date, strata, effort_type)`, and bank
  and boat counts on the same day are two units, not one day counted
  twice.

  With `count_time_col` supplied, the consequence was a wrong number and
  no warning. All rows for a day collapsed into one, so the effort types
  were **averaged rather than summed** and the surviving row kept the
  first row’s label: a four-day example whose true total is 121
  angler-days reported 60.5, and the rows that vanished were labelled
  `bank`. With `k` effort types the estimate was off by a factor of `k`.

  Inference is kept as the default, so existing correct code is
  untouched, but it can no longer fail quietly: where the unit is
  ambiguous the call now aborts. This is the third appearance of one
  root cause — the key omitted `section`
  ([\#155](https://github.com/chrischizinski/tidycreel/issues/155)),
  then `effort_type`
  ([\#162](https://github.com/chrischizinski/tidycreel/issues/162)) —
  which is why the fix stops enumerating dimensions and lets the caller
  state the unit instead.

- [`creel_schema()`](https://chrischizinski.com/tidycreel/dev/reference/creel_schema.md)
  gains `site_col` and `circuit_col`
  ([\#126](https://github.com/chrischizinski/tidycreel/issues/126)). A
  bus-route interview has to name the site and circuit it was taken at,
  or
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  cannot join the site inclusion probability — but the schema had no way
  to say which source columns hold them, so the connect layer dropped
  them and the join aborted with an error that pointed nowhere near the
  cause. Both default to `NULL`; nothing else changes.

## tidycreel 4.0.0 “Paddlefish” (2026-08-18)

The second major bump. It closes one defect class opened by the
2026-08-14 seam audits: a parameter estimated from data, then consumed
as though it were known. Six issues
([\#135](https://github.com/chrischizinski/tidycreel/issues/135),
[\#137](https://github.com/chrischizinski/tidycreel/issues/137),
[\#138](https://github.com/chrischizinski/tidycreel/issues/138),
[\#139](https://github.com/chrischizinski/tidycreel/issues/139),
[\#157](https://github.com/chrischizinski/tidycreel/issues/157),
[\#158](https://github.com/chrischizinski/tidycreel/issues/158)) turned
out to be one bug wearing six hats — a visibility correction, an
angler-to-people ratio, a camera calibration, a harvest rate, a
reporting rate, and an imputed count were each divided or multiplied
into an estimate while contributing nothing to its standard error. Every
one of them produced a plausible number and no warning.

Read the **Breaking changes** section before upgrading. Aerial and
camera designs must now state their corrections or they abort, and
several standard errors move upward — including some that were
previously smaller than the single term they had omitted.

### Breaking changes

- **Aerial designs must supply `visibility_correction` and
  `angler_ratio`.** Both arguments previously defaulted silently to 1.0.
  Not supplying a correction is not the same claim as declaring that
  none applies, and only one of those should be silent. To declare that
  none applies, pass the string `"none"`: the point estimate uses 1 and
  the corresponding standard-error component is reported as `NA`, never
  0, because a zero is indistinguishable from a term that never
  propagated. To assert instead that a multiplier is known exactly,
  supply its standard error as 0 deliberately
  (`visibility_correction = 1, visibility_se = 0`).

- **[`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  without `interviews` must pass `calibration = "none"`, and then
  reports `NA` standard error.** Expanding a raw camera count by
  `h_open` alone assumes each counted object contributes exactly one
  angler-hour per hour open — a calibration of 1 that was never
  measured. Reaching that path now requires saying so. The `calibration`
  component becomes present-and-unknown rather than absent, because the
  correction genuinely applies and simply was not measured. `COMP-05`
  asserted the opposite and is inverted deliberately, with the reason
  recorded in the test.

- **Breaking (numeric): `estimate_effort_aerial()` standard errors move
  upward wherever a boat count was expanded by
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md).**
  The function never called `compute_expansion_var_contribution()`, so a
  count carrying a `party_size_se` reached
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) with
  its multiplier’s uncertainty discarded — the carrier columns survived
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  and were simply not read. Measured on a fixture, the dropped component
  was 560 against a reported standard error of 236: the missing term was
  larger than the entire standard error being reported.

- **Breaking (numeric):
  [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md)
  returns a different object when `m > 1`.** It now yields a
  `camera_imputations` object of `m` completed data sets rather than
  one. `m = 1` is unchanged and still returns a plain data frame.

- **Breaking (numeric):
  [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  confidence intervals are no longer built by scaling the endpoints of
  the abundance interval** when the harvest rate is estimated. That
  identity is exact only while the rate is a known positive constant;
  once it is estimated the endpoints are themselves random. An estimated
  rate now falls back to a symmetric interval built from the full
  product standard error.

### Statistical correctness

- `visibility_correction` gains `visibility_se`
  ([\#135](https://github.com/chrischizinski/tidycreel/issues/135)). The
  correction is estimated from paired air-ground counts and the standard
  field method reports its standard error as routine output (Smucker et
  al. 2010, eq. 6–7); tidycreel had no argument that could accept that
  number. The delta term `E * se_v / v` is added **once at the total,
  never per stratum**: `v` is a shared multiplier, perfectly correlated
  across flights, and summing it per stratum in quadrature would treat
  it as independent and understate it. On the GLMM bootstrap path `v` is
  resampled once per replicate, outside the model refit, for the same
  reason — drawing it per flight would shrink its contribution like
  `1/sqrt(n_flights)`.

- Aerial designs gain `angler_ratio` and `angler_ratio_se`
  ([\#158](https://github.com/chrischizinski/tidycreel/issues/158)).
  Smucker et al. (2010) apply **two** corrections to a raw observer
  count — a visibility correction and an angler-to-people ratio of 0.404
  — and tidycreel implemented only the first, overstating shore effort
  by roughly 2.5×. The two push in opposite directions (0.404 down, 2.69
  up), so applying only the visibility correction is not conservative:
  it is biased in the direction of the correction that was kept.

- [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  gains `harvest_rate_se`
  ([\#138](https://github.com/chrischizinski/tidycreel/issues/138)). It
  computed `se_H <- harvest_rate * se_N`, which is
  `product_total_variance()` with `r_se = 0` — the package already
  implemented Goodman (1960) and made it the default in all three
  `creel-estimates-total-*.R` files; this function simply never called
  it. Rasmussen et al. (1998) draw the distinction in the package’s own
  cited literature: the subtractive form is for terms “estimated from a
  sample”, and differs from the population formula “used when the terms
  in the product are known, not estimated”. The bootstrap path now draws
  the rate once per replicate rather than holding it fixed.

- [`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md)
  gains `reporting_rate_se` and the third delta term
  `(u/lambda)^2 var(lambda)`
  ([\#139](https://github.com/chrischizinski/tidycreel/issues/139)),
  since `d(u)/d(lambda) = -u/lambda`. It enters **once at the total**:
  lambda is a single estimate dividing every stratum, so adding it per
  stratum and summing in quadrature would treat a shared divisor as
  independent. On the stratified path it is applied to the aggregate,
  deliberately not inside `var_u_h`.

  Its `reporting_rate = 1.0` default is **kept**, unlike the aerial
  corrections. It is a visible, documented default on an exported
  argument the caller opts into adjusting, not a value substituted
  invisibly inside an estimator. That asymmetry is recorded in the
  `@param` text rather than left to be rediscovered.

- Multiple imputation for camera outages
  ([\#137](https://github.com/chrischizinski/tidycreel/issues/137)).
  [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md)
  filled every outage row with the model’s fitted mean and returned one
  completed data set. Inside
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html)
  those predictions are indistinguishable from observations, so the
  imputation model’s own error was dropped; and fitted means are
  smoother than real counts, so the between-day component shrank as
  well. The reported standard error was biased downward twice over. Each
  of the `m` completed data sets is now drawn from the model’s
  **predictive** distribution — coefficients drawn from their sampling
  distribution, then counts drawn from the fitted family. Both draws are
  needed: drawing only the count treats the coefficients as known, and
  drawing only the coefficients still yields a smooth mean where a real
  count has sampling noise.

### New features

- [`est_effort_camera_mi()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera_mi.md)
  estimates once per completed data set and pools by Afrifa-Yamoah et
  al. (2020) eq. (5): the within-imputation mean variance plus the
  `(M+1)/(M(M-1))` between-imputation term — the quantity a single
  completed data set structurally cannot have. Their factor is Rubin’s
  `(1 + 1/M)` inflation written over the raw sum of squares; `MI-04`
  pins that the two forms agree. `M = 5` follows the paper’s stated
  bias-variance balance. Components are reported as `within_imputation`
  / `between_imputation` so a reader can see how much of the uncertainty
  came from imputing.

- `validate_shared_multiplier()` gives the four shared-multiplier
  arguments one validation shape — required, `"none"` opt-out yielding
  `NA` rather than 0, all-or-none standard error. The rule is documented
  once there rather than restated at each call site.

### Documentation

- `visibility_correction` is named a **detection probability** and
  documented as the reciprocal of the published ground-truthing ratio
  ([\#157](https://github.com/chrischizinski/tidycreel/issues/157)).
  Field studies report `r = ground/aerial`, which exceeds 1 exactly when
  the correction matters (`r = 2.69` for shore anglers); tidycreel wants
  `v = 1/r = 0.372`. The `> 1` abort branch now names the conversion,
  since that is where a reader of the source paper lands.

- The aerial GLMM’s variance composition is documented as tidycreel’s
  own reasoning and is **not** attributed to Askey et al. (2018). That
  paper, this estimator’s cited source, was read in full while
  specifying this work and contains no visibility correction and no
  bootstrap — it does not speak to `v` at all, and propagates
  uncertainty by cross-validation rather than analytically. Its
  `nAGQ = 0` is likewise not carried over: the paper warns the option is
  less accurate and used it only because their data set exceeded 250,000
  observations.

## tidycreel 3.4.0 “Flathead Chub” (2026-08-17)

### Statistical correctness

- **Breaking (numeric):** the per-section totals from
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  no longer aggregate to the `.lake_total` row as though the sections
  were independent when one party-size estimate spans them
  ([\#145](https://github.com/chrischizinski/tidycreel/issues/145)).
  This is
  [\#144](https://github.com/chrischizinski/tidycreel/issues/144) on a
  second partition: the sections path builds its frame by hand instead
  of routing through the shared stratum helper, so the strata correction
  never reached it. A multiplier estimated once and applied across
  sections is a single random quantity common to all of them, so its
  contributions add before squaring. **The lake-row standard error moves
  upward** on affected designs; the per-section rows and every point
  estimate are unchanged.

  The structure is now classified against the *section* partition rather
  than the strata, because sections may cross-cut strata — a group can
  be nested within strata while spanning sections. One consequence is
  visible: a party-size estimate keyed by a stratum (for example one per
  `day_type`) is nested within strata but straddles sections unevenly,
  so the lake row now reports `se = NA` with a warning rather than a
  number that quietly assumed one geometry or the other. As elsewhere in
  the package, an unknown standard error is `NA`, never a zero and never
  a plausible substitute.

- A sections total now reports the party-size component its standard
  error carries, per row, instead of `NULL`
  ([\#145](https://github.com/chrischizinski/tidycreel/issues/145),
  completing
  [\#134](https://github.com/chrischizinski/tidycreel/issues/134)).
  `NULL` means the component was never propagated, and the sections
  constructor was saying that while its `se` demonstrably contained the
  term.

- **Breaking (numeric):**
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now keys the sampling unit on the PSU crossed with the section and
  site, not on the PSU column alone
  ([\#155](https://github.com/chrischizinski/tidycreel/issues/155)).
  Four places needed to know what “the same unit” means — duplicate
  detection, within-day aggregation, the supplied within-day-variance
  key, and the party-size constancy check — and they had drifted into
  three different answers, none of which carried the section. They now
  share one `psu_key_cols()` definition. Period enters through the
  strata, which is where this package models it
  (`strata = c(day_type, day_period)`).

  **A day sampled in two sections was treated as one unit**, with three
  consequences:

  - **Counts were averaged across sections.** Two days × two sections ×
    two count times collapsed to two rows instead of four: a section
    reporting ~100 anglers and one reporting ~10 became a single row of
    `58`, still labelled with the first section’s name, with the other
    section’s rows absorbed into it. **This moved the point estimate** —
    the daily total came out 58 where the truth was 116 — and nothing
    downstream could detect it, because the result looked like a clean
    frame with one section missing.
  - **The within-day variance measured the wrong quantity.** `ss_d` was
    dominated by the difference *between* sections rather than the
    spread *within* a day: 8888 where the true within-section sums of
    squares were 50 and 2.
  - **A section-specific party size was refused**, reporting
    `expansion_se varies within a single PSU` and blaming two
    [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
    calls, on a single coherent call. Under sections the unit is the day
    within a section, and each such unit carries exactly one estimate.

  The CNT-06 warning also stops firing on ordinary multi-section days
  and now names the key it judged the repeat on. A genuine repeat — the
  same unit counted twice with no count time — still warns, and two
  different party-size estimates inside one unit still abort.

  Affects designs with sections or sites. Bus-route designs are
  untouched: they hold counts in `design$bus_route$data`, which never
  reaches these checks.

- The `"partial"` party-size geometry now returns a standard error
  instead of `NA`
  ([\#150](https://github.com/chrischizinski/tidycreel/issues/150)).
  When one party-size estimate spans some parts of the partition being
  summed over and another sits inside one, the combination needs the
  group-by-part decomposition — and
  `compute_expansion_var_contribution()` was squaring and summing the
  group index away before returning, so `add_expansion_covariance()` had
  nothing to combine and correctly refused. The decomposition is now
  carried alongside the scalar component, and the exact combination is
  `Var = Σ_g (Σ_p rate_p × basis_{g,p} × se_g)²`: contributions from one
  estimate add before squaring because its error is common to every part
  it covers, while contributions from different groups come from
  disjoint interview subsets and add as variances.

  **The `"nested"` and `"shared"` numbers do not move.** Both are
  special cases of that formula, but each keeps its own arithmetic
  rather than being re-derived through it, so their results are
  unchanged bit-for-bit. Only the case that previously returned `NA`
  produces a new number, and it lands strictly between the two shortcuts
  the old code refused to choose between — quadrature understates it,
  the linear sum overstates it.

  This matters most on the sections path introduced in
  [\#145](https://github.com/chrischizinski/tidycreel/issues/145), where
  `"partial"` is ordinary rather than exotic: sections cross-cut strata,
  so a party-size estimate keyed by `day_type` straddles sections
  unevenly and forced the `.lake_total` row to `NA`. The refusal is
  retained for the case where no decomposition was carried, since a
  combination that cannot be computed still must not be guessed.

- [`prep_counts_boat_party()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_boat_party.md)
  gains `mean_party_size_se`, and emits the `expansion_*` carrier
  columns when it is supplied
  ([\#143](https://github.com/chrischizinski/tidycreel/issues/143)).
  This function performs the same boat-to-angler expansion as
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md),
  but wrote no carriers and had no argument through which a party-size
  standard error could be given — so on this path the component was not
  merely omitted by default, it was unreachable, and no user action
  could recover it. Because this is the pipeline the documentation calls
  preferred, the two documented routes to one expansion were not
  statistically equivalent and nothing said so: the prep path reported
  the pre-3.2.0 understated standard error with `se_expansion = NULL` as
  the only signal.

  The emitted basis is `boat_count * correction_factor`, not the bare
  boat count, because this function applies the correction to the
  product — a bare basis would be the derivative of a quantity it never
  produces and would trip the
  [\#131](https://github.com/chrischizinski/tidycreel/issues/131) desync
  guard. `expansion_of` is `"daily_effort"` for the same reason.
  Omitting the argument still leaves the component absent rather than
  zero.

- The `creel_error_expansion_basis_desync` message now states that
  correct hand-rescaling reaches it too
  ([\#148](https://github.com/chrischizinski/tidycreel/issues/148)).
  `expansion_of` records a column name rather than a scale factor, so a
  basis correctly rescaled alongside its count is indistinguishable from
  one left behind, and both are refused. Refusing both remains the
  conservative and correct choice, but the message described only the
  mistake — and every instructional example in the companion book met it
  with arithmetic that was right. The wording changed; the check did
  not.

  Relatedly, the four carrier columns are now documented as
  package-written and not user inputs. Overwriting `expansion_of` to
  name a transformed column silences the guard whether or not the basis
  was actually rescaled, which re-enables the defect the guard exists to
  catch. Use `period_length_col`, which scales count and basis together
  and can be verified, rather than asserting the rescale.

- **Breaking (error):**
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)’s
  ratio-calibration path now refuses a counts table that holds more than
  one row for the same day, rather than silently double-counting it
  ([\#142](https://github.com/chrischizinski/tidycreel/issues/142)). The
  calibration pairs interview days to count rows by date membership and
  reads the day’s effort total once per matching row, so a repeated date
  entered `rho = sum(E_d) / sum(C_d)` twice on both sides, and the
  survey total of raw counts counted it again. **This moved the point
  estimate, not only the standard error** — 16 to 19.5 on the package’s
  own five-day test fixture, a 22% shift produced by a duplicated row
  carrying no new information.
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  only warns about repeated PSU rows (CNT-06), so such a table reached
  the estimator intact.

  The table is refused rather than averaged because two counts on one
  day are either sub-period snapshots or a data error, and nothing on
  this path can tell which. Callers with genuine sub-daily counts should
  pass `count_time_col` to
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  which already collapses them to one row per day; the error names the
  offending dates and says so. The raw-count path (`h_open`, no
  interviews) is deliberately unchanged: expanding a duplicated PSU row
  through
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) has
  the same shape in every design, and that is a wider question than this
  fix.

## tidycreel 3.3.0 “Shovelnose Sturgeon” (2026-08-15)

### Statistical correctness

Three cases where a quantity that was unknown, malformed, or modelled
reached an estimator as though it were observed. All three were found by
the statistical seam audits of 2026-08-14; none produced an error, a
warning, or an implausible number.

- **Breaking (numeric):**
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  no longer combine a shared party-size estimate across strata as though
  the strata were independent
  ([\#144](https://github.com/chrischizinski/tidycreel/issues/144)). The
  stratified total variance adds per-stratum variances because strata
  are *sampled* independently (Pollock, Jones & Brown eq. 3.12–3.13); a
  multiplier estimated once and applied to every stratum is not
  stratum-independent error, and the covariance the sum omitted is
  `2 Σ_{h<k} R_h R_k s_h s_k`. Standard errors were understated by up to
  `sqrt(H)` on the expansion term for H strata. This is the default
  configuration, since
  [`mean_party_size()`](https://chrischizinski.com/tidycreel/dev/reference/mean_party_size.md)
  without `by` returns one estimate. **Reported standard errors move
  upward** on affected designs; point estimates are unchanged, and
  designs whose party-size estimate is per-stratum are unchanged
  bit-for-bit. Where expansion groups straddle strata unevenly the
  combination is not recoverable from per-stratum components, so the
  standard error is `NA` with a
  `creel_warning_expansion_structure_unknown` warning rather than a
  silently chosen formula. The correction reaches the ungrouped,
  grouped, and per-species totals; the **per-section** path aggregates
  its lake row separately and is still affected — see
  [\#145](https://github.com/chrischizinski/tidycreel/issues/145).

- The three totals now report the party-size component they carry, as
  `se_expansion`
  ([\#134](https://github.com/chrischizinski/tidycreel/issues/134)).
  They routed through the effort estimators, whose standard error
  includes the term, but passed no `se_expansion` to their constructors
  — so a totals object whose `se` demonstrably contained the component
  reported `NULL`, the value documented to mean “never propagated”.
  Anyone applying that test to a total drew the opposite conclusion from
  the truth. The reported number is now produced by the same code that
  folds the term into the variance, so the two cannot drift apart. The
  per-section constructor is not covered; it builds its result frame by
  hand and still reports `NULL`
  ([\#145](https://github.com/chrischizinski/tidycreel/issues/145)).

- [`print()`](https://rdrr.io/r/base/print.html) on a `creel_design` now
  shows the count column and whether the party-size term is carried
  ([\#124](https://github.com/chrischizinski/tidycreel/issues/124)).
  Counts whose expansion carriers were dropped by an ordinary `select()`
  are indistinguishable from counts that never had them, so the design
  print is the last point at which the loss can be surfaced while the
  user can still act on it. Both lines print whenever counts are
  attached. This also closes the older note that the design never showed
  which column it used as the count.

- `tidy()` is documented as lossy for uncertainty components, with the
  reason: a tibble column cannot hold the `NULL`-versus-`NA` distinction
  the component contract depends on. `se_between` and `se_within` are
  likewise documented as not reconstructing `se` on expansion designs.

- [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  now writes a fourth carrier column, `expansion_of`, naming the column
  the expansion basis is the derivative of, and
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  aborts when the count column is not that column
  ([\#131](https://github.com/chrischizinski/tidycreel/issues/131)).
  `expansion_basis` is `d(count)/d(party_size)`, so a count transformed
  between the two calls — the documented
  `mutate(angler_hours = angler_count * shift_hours)` pattern, for one —
  scales the count and leaves the basis in the old units. The party-size
  variance component then came out understated by exactly the scale
  factor while remaining present and non-`NULL`, so it read as
  propagated: on a six-day design with a ×12 shift length,
  `se_expansion` was 3 where the same physics expressed through
  `period_length_col` gives 36. Point estimates were unaffected. Supply
  the untransformed count and `period_length_col`, which scales the
  count and the basis together. **Breaking:** pipelines that
  premultiplied the count while retaining the carriers now abort.

- [`mean_party_size()`](https://chrischizinski.com/tidycreel/dev/reference/mean_party_size.md)
  now names its `"se"` attribute by the group key, and
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  addresses it by name
  ([\#133](https://github.com/chrischizinski/tidycreel/issues/133)). The
  attribute was matched by row order while the means were joined by key,
  so any length-preserving reordering of the lookup — an `arrange()`,
  most habitually — gave every stratum another stratum’s standard error,
  silently and with the point estimates unchanged. On a two-stratum
  design the weekday and weekend standard errors swapped outright. A
  `by`-form lookup whose `"se"` attribute has no names is now refused
  rather than matched positionally; single-row lookups and the scalar
  form are unaffected, having no order to go stale. The
  `expansion_group` attribute was checked for the same hazard and does
  not have it: it is built from the counts rows, never indexed into the
  lookup.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now aborts when `counts` carries some but not all of the `expansion_*`
  carrier columns
  ([\#132](https://github.com/chrischizinski/tidycreel/issues/132)).
  They are written together by
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md),
  so a proper subset can only come from partial deletion. The gate
  previously required the full set and otherwise took the no-carriers
  path, which left an `expansion_se` sitting visibly in the table while
  the party-size variance component silently went missing. Point
  estimates were unaffected; `se_expansion` came back `NULL`. Dropping
  all of them is still undetectable at this seam — see
  [\#124](https://github.com/chrischizinski/tidycreel/issues/124).

- Camera ratio calibration reports `NA` rather than an exact ratio when
  a stratum has a single paired interview/count day
  ([\#136](https://github.com/chrischizinski/tidycreel/issues/136)). The
  calibration ratio has no measurable spread from one pair, so its
  variance is unknown, not zero; the delta term `T² × var(ρ)` previously
  vanished and the maximally uncertain calibration was reported with the
  same standard error as a perfectly known one. The `NA` propagates into
  the combined standard error and the confidence interval, and a warning
  names the stratum. Strata with two or more paired days are unchanged.

  The single-day test counts distinct paired dates rather than matched
  count rows, so a counts table holding two rows for one date — which
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  only warns about — cannot present one day’s information as two and
  restore the false-precision path. The variance denominator is
  unchanged, so no existing standard error moves. That such a table also
  shifts the point estimate is a separate and older defect, filed as
  [\#142](https://github.com/chrischizinski/tidycreel/issues/142).

- Camera effort estimation now warns when the counts carry `.imputed`
  rows
  ([\#137](https://github.com/chrischizinski/tidycreel/issues/137)),
  naming how many days contain imputed counts and what share of the
  total they are.
  [`impute_camera_counts()`](https://chrischizinski.com/tidycreel/dev/reference/impute_camera_counts.md)
  flags rows it filled with model predictions, but nothing downstream
  read the flag: inside
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html)
  predictions are indistinguishable from observations, so the imputation
  model’s prediction uncertainty is dropped and the between-day variance
  is further understated because predictions are smoother than real
  counts. The reported standard error is a lower bound. Propagating the
  prediction variance is still open under
  [\#137](https://github.com/chrischizinski/tidycreel/issues/137).

  `.imputed` now survives within-day aggregation by collapsing with
  [`any()`](https://rdrr.io/r/base/any.html), alongside the existing
  mean-collapse for the count and `expansion_basis`. A day is imputed if
  any of its sub-counts was; taking the first sub-count’s value, as
  every other column does, let a day whose first count was observed
  report itself as fully observed, and the warning above never fired for
  designs using `count_time_col`.

### Reporting of uncertainty components

- `creel_estimates` objects now carry `se_components`, a named list of
  the standard-error contributions that make up `se`, and
  [`print()`](https://rdrr.io/r/base/print.html) reports each one with
  its relationship to `se`
  ([\#141](https://github.com/chrischizinski/tidycreel/issues/141)). The
  contract is the one the party-size component has followed since 3.2.0,
  generalised: an absent name means the component does not apply to that
  path or was never propagated, `NA` means it applies and is unknown, a
  finite value is a contribution and never `se` itself, and none of them
  is ever `0` — a zero cannot be told apart from a component that never
  propagated. `se_expansion` is unchanged and still supported; the
  constructor now mirrors it into `se_components[["party_size"]]` so a
  reported component and the standard error containing it cannot drift
  apart, which is the defect
  [\#134](https://github.com/chrischizinski/tidycreel/issues/134) was.

- Camera effort estimation reports its two delta-method terms separately
  as the `count_sampling` and `calibration` components
  ([\#141](https://github.com/chrischizinski/tidycreel/issues/141)).
  Since 3.3.0 a stratum with one paired interview/count day gives its
  calibration ratio an unknown variance, which correctly makes the whole
  standard error `NA`
  ([\#136](https://github.com/chrischizinski/tidycreel/issues/136)) —
  `Var(E) = Σ_h [ρ_h² Var(T_h) + T_h² Var(ρ_h)]` is unknown if any
  `Var(ρ_k)` is, and reporting the measurable part as the standard error
  would publish a lower bound under the name of the real thing. That
  `NA` stays. What changes is that the count-sampling half is now
  reported as a finite component alongside it, so one thin stratum no
  longer hides everything that *is* known. The reported components
  reconstruct `se` exactly, and the raw-count path omits `calibration`
  entirely rather than reporting it as `NA`, because that path has no
  calibration ratio at all. No standard error changes value.

- `tidy()` remains lossy for these components, for the reason already
  documented: a tibble column collapses an absent component and an
  unknown one into the same `NA`.

## tidycreel 3.2.0 “Bigmouth Buffalo” (2026-08-13)

### New features

- The sampling error of an estimated party size now reaches the effort
  standard error
  ([\#121](https://github.com/chrischizinski/tidycreel/issues/121)). A
  mean party size taken from interviews multiplies the boat component of
  every count, so its error is one error applied many times rather than
  fresh noise per count: it does not shrink as counts accumulate.
  Treating it as known made every count-expanded effort standard error
  too small.

  [`mean_party_size()`](https://chrischizinski.com/tidycreel/dev/reference/mean_party_size.md)
  now returns that standard error as a `"se"` attribute, and
  [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  reads it, so the usual pipeline propagates the term with no extra
  argument:

  ``` r

  counts |> derive_angler_count(
    bank       = bank_anglers,
    boat_count = angler_boats,
    party_size = mean_party_size(interviews, n_anglers, angler_type = angler_type)
  )
  ```

  Supply `party_size_se` directly to override it, in any of the three
  shapes `party_size` accepts (scalar, column, lookup).

  The component is reported as `se_expansion` on the returned estimates
  object and is included in `se`, so it reaches catch, harvest, and
  release totals as well. The estimates tibble keeps its existing seven
  columns.

- [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
  can now propagate the length-weight regression error
  ([\#117](https://github.com/chrischizinski/tidycreel/issues/117)). `a`
  and `b` are point estimates from a regression, and `a * L^b`
  multiplies every length bin, so their error is perfectly correlated
  across bins and does not shrink as bins are added.

  Supply `alpha_se`, `b_se`, and `L0` together — all three or none:

  ``` r

  est_biomass(ld, a = 0.0088, b = 3.1, alpha_se = 0.05, b_se = 0.03, L0 = 250)
  ```

  The allometry is rewritten about a pivot length `L0` as
  `W = alpha * (L / L0)^b`, and the delta method applied in
  `(alpha, b)`. The parameter covariance is then absent **by
  construction rather than by assumption**: on the raw `(a, b)` scale
  the two are typically correlated below -0.99, so dropping their
  covariance there would overstate the variance severalfold. `L0` should
  be the geometric mean length of the calibration sample, and `alpha_se`
  the intercept SE from a regression centred there — not the standard
  error of `a`.

  Reported as `attr(x, "biomass_se_params")` and included in
  `biomass_se`. Absent — `NULL`, not `0` — when the arguments are not
  supplied.

### Breaking changes

- Effort standard errors **increase** for designs that expand a boat
  count by
  [`mean_party_size()`](https://chrischizinski.com/tidycreel/dev/reference/mean_party_size.md)
  output, because a variance component that was previously dropped is
  now carried. Estimates themselves are unchanged; only their
  uncertainty moves. Designs that pass a bare number or a column as
  `party_size` are unaffected, since no standard error is available for
  those.

### Notes

- When no party-size standard error is available the component is
  **omitted, not set to zero**. `se_expansion` is `NULL` rather than
  `0`, because a zero would produce a standard error identical to an
  unpropagated one while appearing to have been propagated. A party size
  estimated from a single interviewed party yields `NA`, which
  propagates to an `NA` standard error rather than being read as
  certainty.

- [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  writes three further columns — `expansion_basis`, `expansion_se`, and
  `expansion_group` — when a standard error is available.
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  recognises all three and excludes them from count-column detection, so
  they cannot make an otherwise unambiguous counts table look ambiguous.

## tidycreel 3.1.0 “Sauger” (2026-08-13)

### New features

- [`derive_angler_count()`](https://chrischizinski.com/tidycreel/dev/reference/derive_angler_count.md)
  builds the single angler-count column
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  needs from the columns a clerk actually records. Two forms, matching
  the two ways boat anglers reach the form:

  ``` r

  # Anglers aboard were counted directly
  counts |> derive_angler_count(bank = bank_anglers, boat_anglers = boat_anglers)

  # Boats were counted; anglers aboard were not
  counts |> derive_angler_count(
    bank       = bank_anglers,
    boat_count = angler_boats,
    party_size = mean_party_size(interviews, n_anglers, angler_type = angler_type)
  )
  ```

  `party_size` accepts a single number, a column of `counts`, or a
  lookup table keyed by stratum, so a party size that differs between
  weekdays and weekends can be applied per group rather than averaged
  away.

  `boat_count` and `boat_anglers` are separate arguments deliberately.
  `boat_count` counts **hulls**, and adding it to an angler total is a
  units error that produces a plausible-looking number; requiring
  `party_size` alongside it makes that impossible to do by accident.
  Supplying both boat forms is an error, since they are two routes to
  the same quantity.

  Components are added with `na.rm = FALSE`: a count that was not taken
  and a count of zero anglers are different observations and stay
  different.

  Until now this derivation was available only on the sampled-day
  `prep_counts_*` seam, via
  [`prep_counts_boat_party()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_boat_party.md).
  The raw-count pipeline — the one that takes a within-day count
  schedule through `count_time_col` and derives the within-day variance
  component itself — had no equivalent, so callers there built the total
  by hand. Closes
  [\#119](https://github.com/chrischizinski/tidycreel/issues/119).

- [`mean_party_size()`](https://chrischizinski.com/tidycreel/dev/reference/mean_party_size.md)
  returns the mean anglers per boat party from an interviews table,
  optionally by stratum. It filters to boat parties, and errors rather
  than returning `NaN` when no row matches — a silent `NaN` would
  propagate into every expanded count.

### Behaviour changes

- Bus-route estimators no longer report a confidence bound below zero.
  Every `ci_lower` produced by
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  and
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  on a bus-route design is now clamped at zero, in both the ungrouped
  and `by`-grouped paths and in the bootstrap columns (`ci_lo_boot`).
  Bus-route was the last family of estimators in the package without
  this clamp; the product totals, exploitation rate and length
  compliance already had it.

  This changes reported numbers only where the old bound was outside the
  parameter space. Angler-hours, fish and fish-per-hour cannot be
  negative, so a symmetric Wald bound below zero was never a possible
  value for the quantity. It is reached whenever the coefficient of
  variation exceeds roughly 0.51 — routine for a bus-route survey with
  few sites, unequal inclusion probabilities, or catch concentrated in
  one interview. The package’s own bootstrap snapshot fixture was
  already in that regime:
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  reported an estimate of `115` with an SE of `78.3` and a lower bound
  of `-38.8`, which is now `0`. On a deliberately skewed two-site design
  with `p_site` of 0.05 and 0.95 the excursion is larger, with the
  total-catch bound moving from `-15999.40` to `0` and the harvest-rate
  bound from `-54.85` to `0`.

  A clamped bound of exactly zero means the interval is wide relative to
  the estimate. It is not a statement that the quantity could be zero,
  and the clamp does not narrow the interval or change the estimate or
  the standard error. See
  [`?creel_confidence_intervals`](https://chrischizinski.com/tidycreel/dev/reference/creel_confidence_intervals.md).
  Closes part of
  [\#95](https://github.com/chrischizinski/tidycreel/issues/95).

### Documentation

- New topic
  [`?creel_confidence_intervals`](https://chrischizinski.com/tidycreel/dev/reference/creel_confidence_intervals.md)
  states the two conventions the package follows when building
  intervals: transform where a principled transform for the quantity
  exists (logit for exploitation rate, Sadinle’s transformed logit for
  mark-recapture abundance, optional log for product totals) and clamp
  at the feasible limit otherwise; and use a t-quantile where an
  estimator has a design degrees-of-freedom to appeal to, a normal
  quantile where it does not. Written down so a new estimator does not
  have to pick by coin flip. Closes
  [\#95](https://github.com/chrischizinski/tidycreel/issues/95) and
  [\#99](https://github.com/chrischizinski/tidycreel/issues/99).

- [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md),
  [`est_mean_length()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_length.md),
  [`est_compliance()`](https://chrischizinski.com/tidycreel/dev/reference/est_compliance.md)
  and
  [`est_mean_age()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_age.md)
  now record why they use a normal rather than a t quantile. Their
  standard error is propagated from the per-bin standard errors of a
  length or age distribution, so there is no local sample size to key
  degrees of freedom to: the row count is the number of bins, which is
  the caller’s binning choice, and the row totals are expanded estimates
  rather than counts of measured fish. Keying a t-quantile to either
  would make the interval narrow as bins got finer, with no additional
  fish measured. Closes
  [\#99](https://github.com/chrischizinski/tidycreel/issues/99).

- [`est_biomass()`](https://chrischizinski.com/tidycreel/dev/reference/est_biomass.md)
  now states that the length-weight parameters `a` and `b` are treated
  as known constants, so `biomass_se` omits their estimation error and
  should be read as a lower bound. Because `a * L^b` multiplies every
  bin, that error is perfectly correlated across bins and does not
  shrink as bins are added. Measured on the documented example it adds
  roughly 2–11% to a coefficient of variation of 40–65% — minor there,
  but material for a survey precise enough to reach a count CV near 10%,
  or when `a`/`b` are borrowed from a system whose fish differ in size.
  Propagating the term needs an API that can accept the regression’s
  standard errors and their covariance; tracked in
  [\#117](https://github.com/chrischizinski/tidycreel/issues/117).

### Bug fixes

- Argument guards on `truncate_at` and `conf_level` now reject a value
  whose length is not 1, rather than letting it reach the comparison.
  Passing `truncate_at = c(0.5, 1)` to
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  raised base R’s `'length = 2' in coercion to 'logical(1)'`, and
  `numeric(0)` raised `missing value where TRUE/FALSE needed` — both of
  which name neither the argument nor the constraint it violated. The
  intended error, which cites the argument and its default, now fires
  instead. Affects
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md),
  the bus-route incomplete-trip path, and
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md).

  A `conf_level` or `truncate_at` of `NA_real_` still reaches base R’s
  “missing value where TRUE/FALSE needed”. That gap predates this change
  and is shared by the six other guards written to the same pattern; it
  is left for a single pass over all of them rather than fixed at three
  sites only.

## tidycreel 3.0.0 “Blue Sucker” (2026-08-12)

The first major bump since the package adopted semantic versioning. It
closes the dimensional seam audit opened 2026-08-07: 27 findings, ten of
them breaking changes to what an estimator returns. Estimates now carry
the unit of the quantity they report, derived from the arithmetic the
package performed rather than declared by the caller.

Read the **Breaking changes** section before upgrading — bus-route, ice,
instantaneous, aerial and camera designs all report different numbers
than 2.5.0 did, because 2.5.0’s numbers were wrong.

### New features

- Estimates now carry the unit of the quantity they report.
  `creel_estimates` objects gain a `unit` field,
  [`print()`](https://rdrr.io/r/base/print.html) shows a `Unit:` line,
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
  puts it on the y-axis, and
  [`write_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/write_estimates.md)
  records it in the CSV header. This replaces hardcoded axis and header
  strings, which could not tell that the number underneath them had
  changed dimension.

  The unit is **derived, never declared**. A unit the caller types is
  exactly as trustworthy as the axis label on the poster — a second
  place to write the wrong thing — so tidycreel asserts one only where
  it performed the arithmetic that produces it: angler-hours on the
  count side when
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  multiplied by T_d, angler-hours on the interview side when
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  multiplied trip hours by a supplied party size, and party-hours when
  it did not.

  Everywhere else the unit is `NA`, meaning unknown — deliberately
  **not** “angler-days”. A bare numeric count column may be an
  instantaneous head count or effort the caller already expanded, and
  `example_counts` is the latter; guessing between them would put a
  confident label on a number that may be in either unit, which is the
  failure this machinery exists to prevent. An absent `Unit:` line is
  the claim that tidycreel does not know, which is a different statement
  from a default.

- [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  gains `n_anglers`, which makes the ratio-calibration path’s unit
  derivable instead of unknown. The calibration ratio is a ratio of
  sums, so the camera counts cancel and the estimate inherits whatever
  unit the interview effort column holds — angler-hours and party-hours
  were indistinguishable, a factor of roughly two apart on the shipped
  example and reported identically. Passing `n_anglers`, either a column
  in `interviews` or a constant party size, makes the function perform
  the normalisation itself, which is what earns the `angler-hours`
  label.

  Omitting it now warns and names the ambiguity. That warning is only
  worth raising because the argument exists to answer it: before, it
  would have reported a gap the caller had no means to close.

  The party-size rule is not reimplemented. This path calls the same
  exported
  [`compute_angler_effort()`](https://chrischizinski.com/tidycreel/dev/reference/compute_angler_effort.md)
  that
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  uses, so a party size of zero is refused at both seams for the same
  reason, and they cannot drift apart. `n_anglers` here takes a column
  *name* or a constant rather than a tidyselect symbol, matching its
  neighbouring `effort_col` and `intercept_col` arguments.

- Unit propagation now reaches the rate and total estimators outside the
  standard CPUE spine. Species, sections, grouped, bus-route and
  regression rates carry `fish/<denominator>`; species, sections and
  bus-route totals carry `fish`. These paths reach different
  constructors than the ungrouped ones, which is why they were still
  reporting `NA` after the first pass.

  `NA` is not a neutral default: it reads as “tidycreel does not know
  what this number is”, and it suppresses the unit from
  [`print()`](https://rdrr.io/r/base/print.html),
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
  and the CSV header, so the number travels bare. Saying `NA` where the
  package does know is as much a false claim as guessing.

  The denominator is a property of the interviews rather than of which
  rate was asked for, so every rate estimator on one design now reports
  the same one — asserted between estimators in the tests rather than
  against a hardcoded string, since a wrong constant can satisfy a
  literal but cannot make two independent estimators agree.

  Visible change:
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
  y-axis labels on these paths now read e.g. “Total Catch (fish)” where
  they previously read “Total Catch”.

- Unit propagation now covers the effort family, where the same quantity
  is derived three different ways and so takes its unit from three
  different places.

  Bus-route effort reports the **interview** denominator, not the count
  side: `E_hat = sum(e_i / pi_i)` is built entirely from interview
  contributions, so labelling it from the counts would assert a
  provenance the number does not have. Aerial effort is angler-hours
  unconditionally — an aerial design refuses `period_length_col`, which
  makes `h_open` the sole period source.

  Camera effort splits by path. The raw-count path is angler-hours for
  the same reason as aerial. The ratio-calibration path is `NA`: its
  ratio carries the unit of the `effort_col` column in a caller-supplied
  data frame, which nothing normalises by party size, so angler-hours
  and party-hours are indistinguishable there. Unknown is the honest
  answer, and the same one
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  gives a bare count column.

- [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)
  and
  [`estimate_effort_per_acre()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_per_acre.md)
  now carry units, and both **inherit** rather than assert them. These
  two take a `creel_estimates` rather than a design, so they cannot ask
  a design what anything is in; each transforms a quantity whose unit it
  was handed.

  Trips are effort divided by mean trip length, and the divisor is hours
  per trip, so the count comes back in whichever actor the effort was
  measured in: angler-hours give `angler-trips`, party-hours give
  `party-trips`. The method name is `"angler-trips"` for every caller,
  which is precisely why the unit cannot be read off it — a bus-route
  design with no `n_anglers` produces a party-level count that a fixed
  label would have reported as angler trips.

  Effort per acre composes its unit from the effort’s, keeping
  `party-hours/acre` distinguishable from `angler-hours/acre`. An
  unknown effort unit stays unknown through both: dividing an unknown
  quantity does not make it known, and `"NA/acre"` would read as a real
  unit on a plot axis.

- Unit propagation now reaches the mark-recapture and exploitation-rate
  estimators, the last group without units, and the honest answer for
  most of them is `NA`.

  [`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md)
  reports `"proportion"` on both the stratified and unstratified paths.
  It is the one estimator in the package whose unit no input can change:
  divides fish by fish twice, so both actors cancel for every design.

  [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
  reports `NA`, **not** `"anglers"`. Its `M`, `n` and `m` arrive as bare
  numerics that nothing inspects, and the arithmetic divides counts by
  counts, so carries whatever actor the marking protocol marked —
  anglers on some surveys, boats or parties on others. Asserting
  `"anglers"` would restate the function’s name rather than derive
  anything.
  [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  inherits that unknown for the same reason: its product is in fish only
  if counted anglers.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  abort with class `creel_error_unit_mismatch` when the effort unit and
  the rate’s denominator are both known and disagree. Their product is
  not a catch.

  Two seams are deliberately excluded. A per-party-hour rate meeting
  angler-hour effort keeps `warn_party_hours_product()`’s existing
  warning rather than becoming an error, since that would break every
  caller who omits `n_anglers`. An unknown effort unit is reported by
  the T_d warning below rather than a second message, so one defect
  produces one diagnosis.

- [`day_length()`](https://chrischizinski.com/tidycreel/dev/reference/day_length.md)
  computes hours between sunrise and sunset for a latitude and date
  using the CBM model of Forsythe et al. (1995). Closed form — no lookup
  table, no network access, no location database. Only latitude is
  needed: longitude and time zone shift when sunrise and sunset occur,
  not the interval between them. `horizon` selects the depression angle,
  by name (`"sunset"`, `"civil"`, `"nautical"`, `"astronomical"`) or in
  degrees. Days inside the polar circles saturate at 0 or 24 hours
  rather than returning `NaN`.

  Day length is astronomical and is not the same quantity as the
  estimators’ , which is the period the counts were randomised within —
  a property of the survey design, set by regulation, access hours, or
  field protocol. Use
  [`day_length()`](https://chrischizinski.com/tidycreel/dev/reference/day_length.md)
  for simulation and planning; pass the period your protocol actually
  used to
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md).

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  gains `lat` and `daylight_hours`, either of which adds
  `daylight_hours` and `angler_hours` columns to the simulated counts
  table. `lat` derives the daily period per date via
  [`day_length()`](https://chrischizinski.com/tidycreel/dev/reference/day_length.md);
  `daylight_hours` sets it directly, as a scalar or a named monthly
  vector, for surveys whose fishing day is fixed by regulation.
  Supplying both is an error.

  Supplying neither leaves both columns off, so the default output is
  unchanged. There is no honest default latitude, and substituting one
  would put a plausible number where the caller gave none.

### Bug fixes

- [`add_lengths()`](https://chrischizinski.com/tidycreel/dev/reference/add_lengths.md)
  warns when a binned release row carries a fractional `count`. The
  guard’s own error message had always said “a positive integer count”
  while nothing checked integrality, so `count = 3.5` was accepted
  silently and reached `estimate_length_distribution()`, which
  aggregates that column as a per-bin fish count. A fraction of a fish
  then entered the distribution and every proportion computed from it.

  Warned rather than rejected, matching how `n_anglers` treats the same
  category error: a fractional count of discrete things signals the
  wrong column was supplied, not that the data are unusable, and
  aborting would break tables that have always been accepted. The `NA`
  message now says “a positive count; non-integer values warn”, so what
  it claims and what it enforces agree.

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  warns, once per session, when an instantaneous design carries no
  `period_length_col`. Without T_d the estimator expands the count
  column to the season and returns it, which is not angler-hours. The
  warning states the reading rather than asserting the unit: tidycreel
  cannot tell an instantaneous head count from a column that already
  holds angler-hours, since both arrive as a numeric column, so it says
  that *if* the column is a count the result is in angler-days. Numbers
  are unchanged for these callers.

  The three product totals raise the same warning. They call
  `estimate_effort_total()` directly rather than
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  so without this a caller who only ever asks for a total never heard
  that the count column had no T_d applied.

  Output from the `prep_counts_*()` helpers is exempt. That seam
  resolves counts into sampled-day effort before
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  sees them, so there is no instantaneous count left to expand and no
  T_d to ask for — warning there would fire on the documented preferred
  workflow. The marker is carried as an attribute, so a table piped
  through intervening dplyr verbs degrades to “unknown”, which is the
  safe direction.

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  now accept `by = species` on bus-route and ice designs, and answer on
  the Horvitz–Thompson path. All three resolved `by` against the
  interview columns, which carry no species column, so the call aborted
  with `` Column `species` doesn't exist `` on both design types — six
  combinations, none of them reachable. The species-level total
  estimators they would otherwise have reached are stratum product sums
  built on the standard interview survey, so routing there instead would
  have reproduced the previous entry’s defect in the totals: a species
  total contradicting the all-species total on the same object.

  The falsifier is the same partition identity, and it is exact for a
  Horvitz–Thompson sum because that sum is linear in its numerator. All
  six combinations now satisfy it, and each species’ total over the HT
  effort equals that species’ rate to machine precision — the
  cross-check tying the totals to the rates. The reported method names
  the estimator and the quantity (`ht-total-release-species`).

  `use_trips = "all"` is still rejected: the completed-trip guard runs
  ahead of the species branch, because an incomplete trip contributes
  catch-so-far under a completed trip’s inclusion probability whether or
  not the numerator is one species.

- Species-level rates (`by = species`) now take the Horvitz–Thompson
  path on bus-route and ice designs. `estimate_cpue_species()` and its
  harvest and release siblings build a per-species interview table and
  hand it to the *standard* interview-survey estimators, so on these two
  design types they ignored `.pi_i` and `.expansion` — the defect the
  previous entry removed from the all-species rates, one estimator over.
  Fixing the all-species side first is what made it visible: one design
  object then returned both answers, each under a method string naming
  the same quantity.

  The falsifier is a partition identity rather than a reference value.
  Species partition the catch and every species shares the same effort
  denominator, so the species rates must sum to the all-species rate
  exactly. Before the fix the species sum matched the standard-path rate
  to the last digit:

  | design    | rate | all-species | species sum | gap     |
  |-----------|------|-------------|-------------|---------|
  | bus-route | CPUE | 0.748339    | 0.937805    | +25.32% |
  | bus-route | RPUE | 0.421378    | 0.494953    | +17.46% |
  | ice       | HPUE | 0.919685    | 0.862944    | −6.17%  |
  | ice       | RPUE | 0.909720    | 0.964467    | +6.02%  |
  | ice       | CPUE | 1.829405    | 1.827411    | −0.11%  |

  All five now reconcile exactly. Per species the estimator repoints the
  numerator at that species’ counts and delegates to the bus-route
  estimator the all-species rates already use, so the two can no longer
  drift apart, and the reported method gains the `-species` suffix on
  both trip paths (`ratio-of-means-rpue-species` where the standard path
  still reports `ratio-of-means-rpue`). `use_trips = "diagnostic"` is
  refused with species grouping: the diagnostic pair returns two
  estimates per species, and returning either half under one label is
  the mislabelling this release is removing.

  Also fixes a regression introduced by the previous entry: that
  dispatch resolved `by` against the interview columns, where there is
  no species column, so `by = species` aborted on ice designs where it
  had previously worked, and on bus-route designs where it had never
  worked.

  **Breaking:** every species-level rate on a bus-route or ice design
  moves.

- The three rate estimators now dispatch to the Horvitz–Thompson path on
  **ice** designs as well as bus-route ones, and
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  gains the bus-route dispatch it never had.
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  and all three totals already treated ice as the degenerate bus route
  it is documented to be; the rate estimators were the outliers, so a
  single design object returned a rate that its own totals contradict.
  Both paths reported the same `method` string, so nothing in the
  returned object distinguished them.

  A ratio of HT totals must equal total ÷ effort exactly, which is what
  says which of the two answers was wrong rather than merely that they
  differed:

  | design    | rate | before   | totals imply | after              |
  |-----------|------|----------|--------------|--------------------|
  | ice       | HPUE | 0.514328 | 0.478561     | 0.478561           |
  | ice       | CPUE | —        | —            | reconciles exactly |
  | bus-route | CPUE | 0.466438 | 0.433603     | 0.433603           |

  Ice designs consequently take the bus-route `use_trips` set —
  `"complete"`, `"incomplete"`, `"diagnostic"` — instead of the standard
  path’s, so they now accept the two values their own design type is
  built on and reject `"all"`, which is not an estimator on this path.
  For
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  the roving auto-route to `"all"` + MOR does not apply on these
  designs.

  **Breaking:** ice HPUE, ice RPUE, ice CPUE and bus-route CPUE all
  move.

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  now validate `use_trips` on the bus-route path. The bus-route dispatch
  runs before the standard path’s check and handed the string straight
  to the estimator, which branches on `"diagnostic"`, then `"complete"`,
  then `"incomplete"` with no final `else` — so an unrecognised value
  reached the complete-trip code with the trip-status filter switched
  off and returned the all-trips answer under the complete-trip method
  string, silently. The dangerous input was not a nonsense string but a
  *valid* value typed with the wrong case: on a fixture of four complete
  and four incomplete trips, `"Complete"` returned 2.816514 over all
  eight rows where `"complete"` returns 2.642202 over four. The standard
  path rejected the same input, so whether a typo aborted depended on
  the design type.

  The valid set on the bus-route rate path is `"complete"`,
  `"incomplete"` or `"diagnostic"`, as documented. It is deliberately
  not the standard path’s set: `"incomplete"` is a legitimate rate here
  (Hoenig et al. 1997) and is not offered there, and `"all"` is
  legitimate there and is not an estimator here, because pooling the two
  kinds of trip applies the complete-trip ratio of Horvitz–Thompson
  totals to numerators that are catch so far. Matching is exact —
  `"comp"` is an error, not `"complete"`.

- The product totals now warn when the rate and the effort they multiply
  are in different units. Without `n_anglers`,
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  leaves `.angler_effort` equal to the raw effort column, so every rate
  is fish per *party*-hour while count-derived effort is angler-hours;
  both operands are individually correct but the product is not, unless
  every party is a single angler.
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  informed at construction, but `design$angler_effort_col` was
  `".angler_effort"` either way, so nothing downstream could tell the
  two apart and nothing spoke up where the units actually collide.
  Designs now carry `n_anglers_supplied`, and
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  warn on the product path when it is `FALSE`. Bus-route and ice designs
  are unaffected: their totals are Horvitz–Thompson sums over interviews
  with no rate multiplication. The package’s own examples now pass
  `n_anglers`
  ([\#112](https://github.com/chrischizinski/tidycreel/issues/112)).

- [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  had no bus-route dispatch, so on a bus-route or ice design they ran
  the count-based product path and ignored the inclusion probabilities
  entirely. The interview-derived release counts were divided by a
  [`svytotal()`](https://rdrr.io/pkg/survey/man/surveysummary.html) over
  count rows — a different effort basis from the one
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  reports for the same design, with no warning. On a fixture whose catch
  records set the released count equal to the harvest column interview
  by interview, so that the true release total *equals* the true harvest
  total,
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  returned 465.4 and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  returned 51.1; the two now agree to machine precision. Bus-route
  designs carrying no counts aborted demanding
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  which they do not need. `estimate_total_release_br()` had been correct
  and unreachable since it was written
  ([\#110](https://github.com/chrischizinski/tidycreel/issues/110)).

- [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  on a bus-route design reaches the same estimators as
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md).
  `use_trips` accepts `"incomplete"` — the truncated, Hájek-weighted
  mean of ratios of Hoenig et al. (1997), reported as
  `method = "mean-of-ratios-rpue"` — and `"diagnostic"`, alongside the
  existing complete-trip ratio of Horvitz–Thompson totals
  (`method = "ratio-of-means-rpue"`). Both are releases per angler-hour
  ([\#110](https://github.com/chrischizinski/tidycreel/issues/110)).

- [`prep_counts_daily_effort()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_daily_effort.md)
  and
  [`prep_counts_boat_party()`](https://chrischizinski.com/tidycreel/dev/reference/prep_counts_boat_party.md)
  emitted `n_counts` and `within_day_var` columns that
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  never read, so a within-day variance component supplied through the
  documented preferred seam was silently dropped and the reported SE
  omitted it entirely — biased **downward**, the dangerous direction. On
  an eight-day fixture with three counts per day the prep seam reported
  SE 6.93 where the equivalent `add_counts(count_time_col = )` route
  reported 9.52.
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now reads both columns into `design$within_day_var`, and the two seams
  agree exactly
  ([\#109](https://github.com/chrischizinski/tidycreel/issues/109)).

  The columns are also rescaled into `daily_effort` squared units on
  output — by `correction_factor^2`, and additionally by
  `mean_party_size^2` in the boat path. `daily_effort` is scaled by
  those factors but the sum of squares was passed through untouched, so
  wiring the slot up without rescaling would have left the within-day
  term a factor of `cf^2` away from the between-day term it is added to.

  `within_day_var` is now documented unambiguously as a **sum of
  squares**, not a variance: the estimator supplies the divisor itself,
  forming `sum(ss_d) / (n_sampled * (k_bar - 1))`, so a variance
  understates the component by a factor of `k_d - 1`. To make that
  contract enforceable, `within_day_var` now requires `n_counts`, must
  be non-negative, and must be `0` wherever `n_counts` is 1. Supplying
  the component through both the columns and
  `add_counts(count_time_col = )` is an error rather than a double
  count. Counts tables carrying neither column are unaffected.

### Breaking changes

- [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
  now defaults to Sadinle’s (2009) 0.5 transformed logit confidence
  interval on the Chapman and Petersen branches, via a new
  `ci_method = "logit"`. **Every Chapman and Petersen bound moves.**
  Pass `ci_method = "delta"` to reproduce the previous symmetric Wald
  interval exactly.
  [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  inherits the change, rebuilding its interval from the same capture
  table.

  The Wald interval is symmetric while is a ratio with a small integer
  denominator and is strongly right-skewed, so it leaves the parameter
  space in the regime Chapman exists for. At `M = 200`, `n = 50`,
  `m = 3` it reported `ci_lower = -2124.8`; at `m = 5` it reported
  `48.7` against 245 individuals actually observed. Evans et al. (1996)
  measured Wald coverage failing on one side 27.9% of the time against a
  2.5% nominal rate.

  Sadinle compared nine intervals and found the 0.5 transformed logit
  “the best of the intervals reported here”, with near-nominal coverage
  even for small populations and capture probabilities near 0 or 1,
  where profile-likelihood and Monte Carlo intervals both degrade. Its
  lower limit cannot fall below the number of individuals observed. It
  is closed-form, deterministic, and adds no dependency.

  | `m` | before                | after               |
  |-----|-----------------------|---------------------|
  | 2   | `[-17486.6, 24318.6]` | `[1319.1, 14085.6]` |
  | 3   | `[-2124.8, 7248.3]`   | `[1143.1, 8259.6]`  |
  | 5   | `[48.7, 3366.3]`      | `[903.9, 4211.2]`   |
  | 10  | `[406.9, 1454.9]`     | `[605.4, 1715.0]`   |

  The Schnabel branch is unchanged — it already inverted Poisson
  quantiles and could not produce a negative bound.

  One boundary behaviour is worth knowing: when `m == n`, every
  individual in the second sample was already marked, the estimator
  saturates at , and the logit lower limit sits fractionally *above* the
  point estimate because the data imply . Use `ci_method = "delta"` if a
  bound that brackets the point estimate matters more than coverage.

- [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  now derives its interval from the angler-population interval instead
  of rebuilding a symmetric one, so a positive angler bound can no
  longer become a negative harvest bound. On the `ci_method = "delta"`
  path this is not a numeric change: the old code used the same degrees
  of freedom and `se_H = harvest_rate * se_N`, so its bounds already
  equalled the scaled angler bounds to machine precision.

- `estimate_angler_n(method = "schnabel")` now builds its large-sample
  confidence interval on degrees of freedom, where is the number of
  sampling occasions. It previously used , the recapture total. **Every
  Schnabel interval with widens**; the point estimate and `se` are
  unchanged.

  Hansen & Van Kirk (2018) eq. (A.5) uses , as does
  `fishmethods::schnabel()`, the implementation they modified. The
  estimator has one observation per occasion regardless of how many
  recaptures land in it, so keying df to treats recaptures within an
  occasion as independent and understates the interval. On five
  occasions with the reported interval was `[1504.28, 2665.02]` where
  the source gives `[1388.48, 3127.07]` — 33% too narrow.

  The `se` itself was checked against the same sources and is correct as
  it stands. Only the quantile changed.

- `estimate_angler_n(method = "schnabel")` now applies Chapman’s (1952)
  small-sample correction by default, dividing by instead of . **Every
  Schnabel point estimate falls**, by exactly in relative terms: 33% at
  , 1.9% at 52, 0.2% at 500. Pass `bias_adjust = FALSE` for the previous
  form, which is also what `fishmethods::schnabel()` computes.

  Dettloff (2023) eq. (6) simulated both forms across population sizes
  from to . The unadjusted estimator turns biased *high* at moderate
  sample sizes before settling, which propagates into an inflated
  [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md);
  the adjusted form’s bias “approaches zero as the sample size increases
  without ever becoming positive”, at lower variance and no cost in
  large samples. He recommends the adjusted estimators “in place of the
  originals in all scenarios”.

  The consistency argument is the other half. Schnabel reduces exactly
  to Lincoln-Petersen at , so the unadjusted form meant that
  `method = "schnabel"` on two occasions returned the estimator the
  package already declines to default to at `method = "petersen"` — bias
  handling depended on how many occasions had been sampled rather than
  on the data.

  The `se` moves only through the delta-method Jacobian, which is
  evaluated at the reported . shifts by the constant , so is unchanged
  and `invSE` still matches `fishmethods`. The Poisson interval ()
  inverts the distribution of rather than centring on , so **its bounds
  do not move**; the large-sample interval is built around and does.

- [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
  gains `method = "schumacher"`, the Schumacher-Eschmeyer regression
  estimator, for occasions. It takes the same inputs as `"schnabel"` and
  fits against through the origin with slope , giving . The interval is
  Seber (1982) eq. (4.17) on degrees of freedom, and `bias_adjust`
  (default `TRUE`) applies Dettloff’s (2023) eq. (8) small-sample
  correction. With `bias_adjust = FALSE` the point estimate, `invSE` and
  both bounds match `fishmethods::schnabel()`’s Schumacher-Eschmeyer row
  to printed precision, and the formulas were checked against Seber’s
  own worked example (Ricker’s red-ear sunfish: = 423, = 0.1935).

  Two details differ from the Schnabel branch on purpose. Degrees of
  freedom are , not : Seber excludes the first occasion because is
  identically zero when and so “is not strictly a random observation”.
  And Dettloff’s eq. (8) numerator sums from explicitly — is the one
  term here that does *not* vanish at , so occasion 1 has to be dropped
  by hand rather than by the algebra.

  **tidycreel deliberately does not implement the “pick the narrower CI”
  rule.** Hansen & Van Kirk (2018) computed both estimators and
  “selected the mark-recapture estimator that produced the smallest 95%
  CI”. Choosing the narrower of two intervals after seeing them
  conditions on the luckier draw, so the reported interval does not have
  its nominal coverage. Choose between the estimators on design grounds,
  or report both.

- `estimate_angler_n(method = "schnabel")` no longer returns
  `ci_upper = Inf` when the recapture total is very small. The Poisson
  interval divides by the lower quantile , which is **zero** for at the
  95% level. Hansen & Van Kirk (2018) eq. (A.4) substitute
  Ilienko’s (2013) continuous Poisson, , in exactly that case; it is
  positive there and yields a finite bound. The substitution fires only
  where the discrete quantile is zero — from the continuous quantile
  sits just above the discrete one, so the bound stays monotone across
  the seam.

  **The bound is an interpolation, and the warning that announces it is
  deliberate.** It rests on a continuous interpolation of a discrete
  distribution at one to three total recaptures; it stands in for “the
  data do not bound this above” rather than measuring anything.

  Implementers should note two traps. The quantile lives in the *shape*
  argument of [`pgamma()`](https://rdrr.io/r/stats/GammaDist.html), so
  it must be root-found — there is no
  [`qgamma()`](https://rdrr.io/r/stats/GammaDist.html) call that
  produces it. And **the source paper’s own worked example is wrong**:
  it reports the 0.025 quantile at as 0.24 and draws Figure A.1 to
  match, but 0.24 is `qgamma(0.025, shape = 2)`, a Gamma(2, 1) quantile.
  Inverting their eq. (A.4) gives **0.3292**. Equation A.4 transcribes
  Ilienko’s Definition 3.1 faithfully; the example does not. Tests pin
  the implementation against Ilienko’s eq. (1) identity with
  [`ppois()`](https://rdrr.io/r/stats/Poisson.html), never against the
  printed example.

- [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  now keys its Wald interval to the number of sampling occasions when
  the input came from `method = "schnabel"`, matching the change to
  [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
  above. It read `angler_n$estimates$n`, which for Schnabel is , so the
  degrees-of-freedom defect fixed in the estimator survived one function
  downstream: with five occasions and the harvest interval used where ,
  28% too narrow. **Schnabel harvest intervals widen**; Chapman and
  Petersen are unaffected and still use .

- `add_counts(count_type = "progressive")` now **errors** when a day’s
  shift is shorter than `circuit_time`, with condition class
  `creel_error_circuit_exceeds_shift`. It previously warned and then
  returned an estimate anyway.

  The progressive estimator is Hoenig et al. (1993) eq. 3, with the
  number of whole circuits in the day. When no circuit completed, so the
  count is not a progressive count of that shift and there is nothing
  for to expand.
  [`generate_progressive_start()`](https://chrischizinski.com/tidycreel/dev/reference/generate_progressive_start.md)
  already refused such a design, so the only way to reach the old
  warning was a hand-built schedule — precisely the case with no other
  guard in front of it.

  () is unaffected: that is Robson’s (1961) all-day circuit and remains
  valid.

- `estimate_mr_harvest(harvest_rate = )` is harvest **per angler**, in
  fish per angler, and is no longer bounded above. It was documented as
  the “proportion of anglers that harvested fish” and guarded to
  `(0, 1]`.

  Those two readings produce different quantities from the same
  arithmetic. with a dimensionless proportion is a count of *anglers who
  kept a fish*; the function returns it as `total_harvest`, from
  [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md),
  with `method = "mark-recapture-harvest"`. The per-angler-rate reading
  is the one the output has always claimed, and the one that makes the
  product fish.

  The `(0, 1]` guard did more than mislabel — it enforced the wrong
  reading. A fishery averaging 1.4 kept fish per angler is ordinary, and
  the guard made total harvest unreachable for exactly those fisheries
  by erroring on the correct input.

  **No numeric result changes.** Every previously legal call returns
  what it always did, because the multiplication is untouched. What
  changes is which quantity you are told to supply, and that values
  above 1 are now accepted. If you were passing a proportion of anglers,
  your input was answering a different question than the output claimed
  to ask, and it should be replaced with mean fish kept per angler.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now aborts with class `creel_error_aerial_period_length` when
  `period_length_col` is supplied on an aerial design, and
  [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  aborts with class `creel_error_camera_period_length` when its
  raw-count branch is handed counts that already carry T_d.

  Both estimators already have a period-length term of their own: aerial
  scales the count by `h_open / v` (Pollock Eq. 15.4) and camera’s
  raw-count fallback scales by a supplied `h_open`. Once
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  began applying `period_length_col` for any count type (see the
  previous entry), a design carrying both multiplied by time twice — on
  a 4-day fixture with `h_open = 14` and T_d = 2 the aerial total went
  from 1400 to 2800, and the unit spine labelled that 2800
  “angler-hours”.

  This is a regression in the development version only; no released
  version applied T_d on those paths, so callers of released tidycreel
  are unaffected. Anyone who added `period_length_col` since that change
  should remove it and set the period length through `h_open` instead.
  Camera’s ratio-calibration path is deliberately unaffected: it divides
  by `mean(count)` before multiplying by `count`, so a constant T_d
  cancels out of the estimate.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now applies `period_length_col` to instantaneous counts instead of
  discarding it. Supplying the column on an instantaneous design used to
  be accepted, recorded in `design$period_length_col`, and then ignored
  — the estimate came back as the bare counts summed over days, with the
  T_d column left sitting unread in `design$counts`. Effort estimates
  move for anyone who passed it: on an 8-day fixture with T_d of 8–14
  hours the total went from 140 to 1780.

  An instantaneous count is a snapshot of how many anglers were present
  at one moment, not effort. Effort is that count times the length of
  the period it was randomised within, Ê_d = C̄\_d × T_d (Hoenig et
  al. 1993). The multiplication happens per PSU at attach time, so the
  ungrouped, grouped, sectioned and within-day-variance paths all
  inherit it, and multi-count PSUs get their `ss_d` scaled by T_d² so
  the within-day variance stays in effort² units.

  Applying T_d per date rather than after aggregation is deliberate: the
  collapsed form computes C̄ × T̄ where the target is the mean of C × T,
  and the two differ by Cov(C, T). Anglers fish more on long days, so
  that covariance is positive and the collapsed form biases low.
  Multiplying per date makes the term exactly zero at any stratum width,
  which removes the constraint on stratum design that would otherwise
  follow from T varying within a stratum.

  The positive-and-finite check on `period_length_col` now runs wherever
  the column is supplied. It previously lived inside the
  progressive-only block, so a zero or negative period passed unchecked
  on an instantaneous design.

- `n_anglers` now means a party size, not a tidyselect column position.
  It was resolved through
  [`tidyselect::eval_select()`](https://tidyselect.r-lib.org/reference/eval_select.html),
  where a bare integer selects a *column by position*, so
  `n_anglers = 1L` — the literal in
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)’s
  own signature — selected column 1 and multiplied effort by whatever it
  held. On interviews whose first column is numeric that silently
  produced `.angler_effort = hours × <that column>`; on the shipped
  column order it failed with `* not defined for "Date" objects`, naming
  neither the argument nor the column it chose. Which of the two you got
  depended on your column order. It also set
  `n_anglers_supplied = TRUE`, switching off the warning that exists to
  catch exactly this mismatch.

  A bare number is now a constant party size: `n_anglers = 1` states
  that every interview is a single angler, and `n_anglers = 3` that
  every party held three. Bare column names are unaffected. This is also
  the only way to declare a genuinely solo-angler survey, and therefore
  to silence the party-hours warning above without inventing a constant
  column.

  Party sizes are now validated wherever they come from. Zero, negative
  and non-finite values abort — a party of no anglers would silently
  zero out that interview’s effort — missing values abort as a stated
  constant but warn as a column, and non-integer values warn.
  [`compute_angler_effort()`](https://chrischizinski.com/tidycreel/dev/reference/compute_angler_effort.md)
  follows the same contract; it is the other exported entry point that
  writes `.angler_effort`.

- Bus-route and ice totals now count **completed trips only**, in all
  three quantities.
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  already filtered;
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  did not, so on one design the three totals were computed over
  different row sets and could not be compared. On a 24-interview
  fixture split 12 complete / 12 incomplete, total catch was 1089.81
  over 24 rows where the completed-trip figure is 512.31 over 12 — a
  factor of 2.13.

  These are access-point estimators (Malvestuto 1996, §20.3.1.2), and
  §20.5.1 builds them by summing completed-trip quantities over
  interviews. An uncompleted trip breaks that in two directions at once:
  the observed count is catch *so far* rather than the trip’s catch,
  biasing the sum **down**, while is the inclusion probability of a
  *completed* trip and an uncompleted one is intercepted with
  probability proportional to its length (length-of-stay bias,
  §20.3.1.1), biasing it **up**. The two do not cancel predictably.
  Incomplete trips support a rate — the truncated Hájek mean of ratios
  of Hoenig et al. (1997), reachable via
  `estimate_catch_rate(use_trips = "incomplete")` — never a total
  ([\#112](https://github.com/chrischizinski/tidycreel/issues/112)).

- `estimate_total_catch(use_trips = "all")` now **aborts** on bus-route
  and ice designs. It was previously accepted and silently discarded:
  `"all"` and `"complete"` returned the same unfiltered number, so the
  argument documented as selecting trips did nothing at all on these
  designs. `"complete"` is the default and is unaffected, so callers
  passing nothing see no change beyond the completed-trip filter above
  ([\#112](https://github.com/chrischizinski/tidycreel/issues/112)).

- [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)
  and
  [`estimate_effort_per_acre()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_per_acre.md)
  now reject any `creel_estimates` whose `method` is outside the effort
  family (`"total"`, `"total-sections"`). Both are documented as taking
  angler-hours but guarded only on class, so a CPUE object passed
  straight through: fish per hour divided by hours per trip, relabelled
  `"angler-trips"`, no warning. A fish-valued bus-route total was
  accepted the same way
  ([\#112](https://github.com/chrischizinski/tidycreel/issues/112)).

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md)
  on a bus-route or ice design now report `method = "ht-total-catch"`,
  `"ht-total-harvest"` and `"ht-total-release"` respectively, in place
  of the bare `"total"` all three returned. `"total"` is the string the
  labelling code maps to *effort*, so a fish-valued total plotted with a
  y-axis and title reading “Total Effort” and exported a CSV whose
  provenance header read `Method: total` — nothing in the returned
  object said which quantity it held. On an eight-day bus-route fixture
  the catch total of 1089.81 fish and the harvest total of 464.77 fish
  both plotted as “Total Effort” beside a genuine effort total of
  2513.38 angler-hours. The estimates themselves are unchanged; only the
  method string and the labels derived from it move.
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  still returns `"total"`, which was correct for it all along.

  The `ht-` prefix names the estimator as well as the quantity,
  following the existing `product-total-*` convention, so a bus-route
  Horvitz–Thompson total is no longer indistinguishable from the
  standard design’s effort × rate product in either the object or the
  exported file
  ([\#111](https://github.com/chrischizinski/tidycreel/issues/111)).

- [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  gains `truncate_at`, defaulting to `0.5` hours, with the same meaning,
  units, and `NULL` behaviour it has on
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md).
  It applies only to the bus-route incomplete-trip path
  ([\#110](https://github.com/chrischizinski/tidycreel/issues/110)).

- `estimate_total_release(design, by = species)` and
  `estimate_release_rate(design, by = species)` on a bus-route or ice
  design now abort with `Column 'species' doesn't exist` rather than
  returning a number from the standard path. The bus-route
  Horvitz–Thompson estimators take no species argument, and `by`
  resolves against the interview table, where a species column does not
  exist.
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and
  [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  have behaved this way since their own dispatches landed; per-species
  release on these designs was never estimated from the sampling frame
  ([\#110](https://github.com/chrischizinski/tidycreel/issues/110)).

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  on a bus-route or ice design now returns a rate. It dispatched to the
  Horvitz–Thompson harvest **total** of Jones & Pollock (2012) Eq. 19.5
  and returned it with `method = "total"`, so it produced a number
  identical to
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  under a function documented as returning fish per angler-hour
  ([\#107](https://github.com/chrischizinski/tidycreel/issues/107)).

  Jones & Pollock give bus-route effort and harvest as HT totals and
  define no rate estimator, so the rate this design supports is the
  ratio of those two totals, `H_hat / E_hat` — the ratio-of-means form,
  and the same quantity and `method` string (`"ratio-of-means-hpue"`)
  the standard designs already return. The ratio is computed with
  [`survey::svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html)
  rather than by dividing two separately estimated totals: the numerator
  and denominator come from the same interviews and are strongly
  correlated, and treating them as independent overstates the SE by
  roughly eightfold on the package’s own fixture.

  Grouped results no longer carry a `proportion` column. A
  share-of-total is meaningful for a total and meaningless for a rate.

- `estimate_harvest_rate(use_trips = "incomplete")` on a bus-route
  design now returns a rate. It computed a per-angler ratio, divided
  that ratio by the inclusion probability, and summed.
  Inverse-probability weights apply to totals, not to ratios, so the
  result was neither the population rate nor a total: it **grew linearly
  with the number of interviews**. On a fixture where every angler
  harvests at 1 fish per angler-hour it returned 19.2, 38.3, and 76.7 as
  the same population was sampled with 4, 8, and 16 interviews. It also
  dropped the `.expansion` factor the complete-trip path applies, and
  divided by the party’s elapsed hours rather than angler-hours, so the
  underlying ratio was fish per party-hour
  ([\#108](https://github.com/chrischizinski/tidycreel/issues/108)).

  The path now returns the estimator this trip type supports: the
  truncated mean of ratios of Hoenig, Jones, Pollock, Robson & Wade
  (1997, *Biometrics* 53:306–317), reported as
  `method = "mean-of-ratios-hpue"`. For anglers intercepted mid-trip
  they show ratio-of-means weights individual rates by the *square* of
  completed trip length and so “does not provide an estimate of catch
  rate that can be used with an independent estimate of total effort to
  provide an unbiased estimate of total catch”; the mean of ratios has
  the correct expectation. Because interviews are not equally likely
  under a bus-route design, the mean is weighted by `.expansion / .pi_i`
  — a Hájek mean rather than the paper’s plain average — and computed
  with
  [`survey::svyratio()`](https://rdrr.io/pkg/survey/man/svyratio.html)
  so the variance is linearised over numerator and denominator together.

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  gains `truncate_at`, defaulting to `0.5` hours. The mean-of-ratios
  estimator has *infinite* asymptotic variance, because `1/L` has
  infinite expectation as trip length approaches zero; Hoenig et al.

  1997. recommend discarding trips shorter than 30 minutes. The
        threshold applies to elapsed trip duration, not to angler-hours
        — it is the short clock interval that makes the reciprocal
        explode, and a large party fishing briefly clears an angler-hour
        threshold while still being the unstable case.
        `truncate_at = NULL` disables truncation and warns. The argument
        is ignored on every other path, including
        `use_trips = "complete"`.

- `use_trips = "diagnostic"` on a bus-route design now compares like
  with like. Its two slots held a harvest total and a quantity that grew
  with sample size, so the gap read as enormous incomplete-trip bias
  when it was a change of physical units. Both slots now report fish per
  angler-hour. They remain different estimators — ratio of HT totals for
  complete trips, truncated mean of ratios for incomplete ones — because
  each is the estimator its trip type supports. A design carrying only
  one trip type now aborts with a clear message instead of failing
  inside `survey` with “all arguments must have the same length”, and
  the `verbose` dispatch message names the estimator actually used
  rather than always announcing the complete-trip one.

- Bus-route and ice
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  now return angler-hours. They read the raw per-party trip duration, so
  the estimate was party-hours reported under an angler-hours label —
  invariant to party size, and understated by exactly the mean party
  size in any boat fishery. They now read the angler-effort column
  (duration × `n_anglers`) that every other rate estimator already used.
  On the same design CPUE is fish per angler-hour, so the old behaviour
  also mixed denominators in any effort × CPUE product
  ([\#106](https://github.com/chrischizinski/tidycreel/issues/106)).

  Surveys recording one angler per party are unaffected: with no
  `n_anglers`, angler-effort equals the raw effort, and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  already warns. Anything with parties larger than one will see totals
  rise by roughly the mean party size. The ice output column
  `total_effort_hr_on_ice` is affected on the same terms.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  gains a `count_col` argument and no longer picks the count column by
  position. Previously the count variable was taken as the first numeric
  column that was not design metadata, so a counts table carrying more
  than one numeric column could have a row index, a daylight-hours
  column, or a boat count silently expanded and reported as “Total
  Effort” — off by an order of magnitude, with no warning. When more
  than one numeric column qualifies,
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now aborts and lists the candidates; name the intended column with
  `count_col`. Tables with a single count column are unaffected
  ([\#105](https://github.com/chrischizinski/tidycreel/issues/105)).

  The resolved name is stored on the design as `$count_col` and used by
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md),
  the sections and grouped effort paths, the aerial and aerial-GLMM
  estimators, camera effort,
  [`audit_strata()`](https://chrischizinski.com/tidycreel/dev/reference/audit_strata.md),
  and
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html),
  all of which previously repeated the same positional guess.

  Callers of `tidycreel.connect::fetch_counts()` are affected: it
  returns `bank_anglers`, `angler_boats`, and `non_ang_boats`, so
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  now requires `count_col` to be named.

### Documentation

- The progressive count articles now state the conditions under which is
  unbiased. `vignettes/progressive-count-surveys.Rmd` gains a
  *Conditions for an Unbiased Estimate* section covering Hoenig et al.’s

  1993. three requirements — random starting location, randomly chosen
        direction of travel, and an observer who outpaces the anglers —
        plus two cautions from the same paper: do not interrupt the
        circuit to interview, and do not read the count as a number of
        trips, which “results in a negative bias that can be severe.”

  None of these are checkable from the counts table, which is why they
  belong in prose rather than in a guard.

  `vignettes/effort-pipeline.Rmd` previously derived the cancellation
  through an unmotivated that returned the expression to . It now
  follows the source’s two-step argument — expand the sampled block by ,
  then scale by the blocks in the day — which reaches the same formula
  and shows why cancels: it defines the blocks the count was scheduled
  within, so it has done its work before the estimator runs.

  Also corrected: the “circuit time \< 30% of ” rule of thumb was not
  from Hoenig et al. and is not the paper’s condition.

- [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  attributed its known-constant harvest rate to Hansen & Van Kirk
  (2018), which does the opposite: both factors of that rate are
  estimated there, given log-normal sampling distributions, and
  resampled alongside in the bootstrap behind every harvest CI. The
  simplification is this package’s, so the reported `se` is a lower
  bound on the true uncertainty, and `@details` now says so rather than
  crediting a source.

  `harvest_rate` also gains the period it was missing. In the paper’s
  the multiplier on the angler population is — days fished per angler
  times daily harvest per angler — so the argument must cover the same
  period `angler_n` counts anglers for. “Fish per angler” alone did not
  pin that down, and the daily rate is the wrong one.

- [`estimate_angler_n()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_n.md)
  documents that its Chapman and Petersen confidence intervals are
  symmetric and can fall below zero. is a ratio with a small integer
  denominator, so it is right-skewed; at `M = 200`, `n = 50`, `m = 3`
  the reported `ci_lower` is `-2124.8`, and
  [`estimate_mr_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_mr_harvest.md)
  inherits the shape. Chapman is recommended precisely when recaptures
  are few, so the docs now direct small- users to
  `ci_method = "bootstrap"`, whose percentile bounds respect the skew.
  The Schnabel branch already inverts Poisson quantiles and is
  unaffected. The interval arithmetic is unchanged in this release —
  correcting it moves every shipped Chapman and Petersen bound.

- [`estimate_exploitation_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_exploitation_rate.md)
  described `C` as a harvest total while pointing at
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  to produce it. Catch includes released fish, which were never removed
  from the tagged cohort, so a catch total inflates by the release
  fraction. `@param C`, `@param strata` and
  `vignettes/mark-recapture.Rmd` now point at
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md)
  and say why. The estimator is unchanged; only the cross-reference was
  wrong.

  Noted in the docs because no check can catch it: both totals are
  counts of fish and both carry `unit = "fish"`, so the expression is
  dimensionally coherent. The actor matches and the quantity does not.

- `vignettes/flexible-count-estimation.Rmd`: the instantaneous baseline
  built an `open_hours` column that no tidycreel function reads, so the
  example looked like it accounted for the length of the fishing day
  while reporting 135 where its own stated formula gives 1350 — a 10x
  understatement in the vignette teaching this exact topic. The inert
  column is removed and the units of the instantaneous estimate
  (angler-days, not angler-hours) are now stated explicitly
  ([\#113](https://github.com/chrischizinski/tidycreel/issues/113)).

- `vignettes/progressive-count-surveys.Rmd`: the “Multiple Periods per
  Day” example built `open_hours` and `shift_hours` and passed neither,
  so it demonstrated the instantaneous multi-count path inside the
  progressive article. Both inert columns are removed and the text now
  says the chunk shows the within-day variance decomposition only,
  without the progressive `T_d` expansion
  ([\#113](https://github.com/chrischizinski/tidycreel/issues/113)).

- Inert `open_hours` calendar columns are removed from the six remaining
  places they appeared — `vignettes/progressive-count-surveys.Rmd`,
  `vignettes/effort-pipeline.Rmd` and
  `vignettes/temporal-extrapolation.Rmd`.
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  reads only the date and the strata, so the column was never consulted
  anywhere it was written. The progressive article additionally listed
  the calendar’s `open_hours` as the the estimator applies; the real
  travels with the count data and is passed as `period_length_col`
  ([\#113](https://github.com/chrischizinski/tidycreel/issues/113)).

- `vignettes/tidycreel.Rmd`: two reported values had drifted from what
  the chunks print. The total effort estimate is 372.5 angler-hours, not
  the 358 claimed, and the grouped estimates are 201.9 weekend / 170.6
  weekday, not 250 / 108. The grouped comparison now notes that the
  calendar holds 10 weekdays to 4 weekend days, so a weekend total 18%
  higher is a per-day rate about three times higher. The article also
  called `example_counts` “instantaneous count observations” when the
  column holds angler-hours already accumulated over the day
  ([\#113](https://github.com/chrischizinski/tidycreel/issues/113)).

- `example_counts` and `example_sections_counts` documented their
  `effort_hours` column as an instantaneous count *of angler-hours*,
  which is two different quantities at once. Both now state that the
  column holds angler-hours, and that
  [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md)
  expands whatever column it is given without converting units — raw
  counts in, angler-days out
  ([\#113](https://github.com/chrischizinski/tidycreel/issues/113)).

- `vignettes/glossary.Rmd` sanctioned the same ambiguity by defining
  count data as “the observed angler count or angler-hours”. It now
  states that both are accepted, that no conversion happens, and which
  unit each choice returns
  ([\#113](https://github.com/chrischizinski/tidycreel/issues/113)).

- `vignettes/ice-fishing.Rmd` described
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  as CPUE times effort over all interviews. On ice designs it is a
  Horvitz–Thompson sum with no CPUE term and no effort term, over
  complete trips only — 60 of the vignette’s 72 interviews — and
  `use_trips = "all"` is refused. The standard error comes from Taylor
  linearization, not the delta method the text credited
  ([\#113](https://github.com/chrischizinski/tidycreel/issues/113)).

## tidycreel 2.5.0 “Creek Chub” (2026-06-30)

### New features

- [`generate_progressive_start()`](https://chrischizinski.com/tidycreel/dev/reference/generate_progressive_start.md)
  schedules randomised circuit start times for progressive count surveys
  following Hoenig et al. (1993). Two strategies supported: `"discrete"`
  (start drawn from valid τ-aligned offsets; avoids mid-day bias from
  the common `U[0, T−τ]` error) and `"wraparound"` (start drawn from
  `U[0, T)` with wrap detection). Returns a `creel_schedule` with
  `circuit_start`, `circuit_end`, `is_wrapped`, and `direction` columns.

### Bug fixes

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  with `count_type = "progressive"`: multi-circuit designs (multiple
  counts per day via `count_time_col`) were previously blocked with an
  error. Now supported — daily effort is estimated as `mean(C_k) × T_d`
  across circuits.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  multi-circuit progressive: within-day variance `ss_d` was in count²
  units but `compute_within_day_var_contribution()` requires effort²
  units. `ss_d` is now scaled by `T_d²` per PSU before the progressive
  effort computation, correcting variance estimates for multi-circuit
  designs.

- [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md)
  progressive: `period_length_col` was incorrectly included in the
  numeric column scan used to auto-detect the count variable, causing it
  to be misidentified as the count. Now excluded from the scan.

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md):
  minimum trip effort floor raised from 0.05 h to 0.1 h to reduce
  implausibly short simulated fishing trips.

## tidycreel 2.4.0 “Bowfin” (2026-06-25)

### New features

- [`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
  estimates proportional age structure with SE and confidence intervals
  from age-frequency interview data, fully integrated with the
  `creel_design` workflow. Stratified and grouped estimation supported.

- [`est_mean_age()`](https://chrischizinski.com/tidycreel/dev/reference/est_mean_age.md)
  estimates mean age (± SE, CI) from structured interview data.
  Complements
  [`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
  for reporting age-structured harvest results.

- `example_ages` — new built-in dataset of simulated age observations
  for use in examples and tests.

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  gains species-level dispatch: pass a species column and the function
  routes harvest-rate estimation independently per species, returning a
  tidy multi-species result in a single call.

- [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  gains `open_start` parameter for GLMM aerial designs, allowing the
  survey window to be anchored to the count time rather than requiring a
  fixed open time.

### Bug fixes

#### Statistical correctness

- [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md),
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md),
  [`estimate_total_release()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_release.md):
  strata with effort but no interview coverage were silently dropped by
  an inner join in `compute_stratum_product_sum()`, biasing season
  totals low. Fixed to warn and retain all effort strata (#Tier1-Bug1).

- [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md):
  [`stats::sd()`](https://rdrr.io/r/stats/sd.html) on a single-interview
  stratum returned `NA`, propagating silently into SE and CI. Guard
  added for `n < 2`; emits `cli_warn()` and returns `NA_real_` for SE so
  the point estimate remains usable (#Tier1-Bug2).

- [`estimate_effort()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort.md):
  finite population correction (FPC) was not applied to the expanded
  effort `svydesign`, causing inflated SE for designs with high sampling
  fractions. Fixed (#Tier1-Bug5-adjacent).

- [`optimal_n()`](https://chrischizinski.com/tidycreel/dev/reference/optimal_n.md):
  named `cost_ratio` vectors were applied positionally instead of by
  stratum name, producing wrong allocations when stratum order differed.
  Zero variance (`all s2_h = 0`) and zero total (`all ybar_h = 0`)
  produced silent `NaN`; both now abort with informative errors.
  `n_total` floored at 1 to prevent degenerate zero-sample result.

- [`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md):
  `method = "calibrate"` was accepted and matched but silently ignored —
  both methods used direct weight rescaling. Now aborts with an
  informative error directing users to
  [`survey::calibrate()`](https://rdrr.io/pkg/survey/man/calibrate.html)
  directly (#Tier1-Bug4).

- [`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md)
  replicate-design path: `svy$scale` (a variance formula constant) was
  multiplied by `mean(wt_multipliers)`, affecting only variance and
  using an average instead of per-observation values. Fixed to scale
  `svy$pweights` per-observation and `svy$repweights` row-wise
  (#Tier1-Bug5).

#### Validation and scheduling

- `new_creel_validation()`: `all(logical(0)) == TRUE` caused a 0-row
  results object to silently report `passed = TRUE`. Fixed with
  `nrow > 0` guard; empty validation results now correctly return
  `passed = FALSE`.

- `design-validator`: `ybar_h`, `s2_h`, and `n_proposed` were consumed
  positionally against named `N_h`, producing wrong stratum indexing
  when order differed. All three now rekeyed by `strata_names` before
  indexing.

- [`validate_incomplete_trips()`](https://chrischizinski.com/tidycreel/dev/reference/validate_incomplete_trips.md):
  `perform_tost()` crashed or silently passed when `se_diff == 0`
  (identical SEs) or `df <= 0` (`n = 1` group). Early- return guards
  added for both degenerate cases;
  [`isTRUE()`](https://rdrr.io/r/base/Logic.html) used in grouped-
  passed aggregation to prevent `NA` propagating into `if()`.

- `schedule_generators()`: `inclusion_prob` could silently exceed 1 when
  `p_site * (crew / n_circuits) > 1`. Now aborts with an actionable
  message.

#### Reporting helpers

- `creel_palette(n)`: modular recycling used 0-based index at
  palette-length multiples, returning `NA` at those positions. Fixed to
  1-based modular arithmetic.

- `coerce_schedule_columns()`: unconditional `as.integer(period_id)`
  silently coerced character labels (`"AM"` / `"PM"`) to all-`NA`,
  filtering all downstream rows. Now only coerces when all non-`NA`
  values are numeric strings; character period labels are preserved
  unchanged.

- [`compare_variance()`](https://chrischizinski.com/tidycreel/dev/reference/compare_variance.md):
  Taylor and replicate SEs were paired by row position rather than
  stratum key. If the two estimators returned rows in different orders,
  divergence ratios were computed for mismatched strata. Fixed with a
  keyed join; group-column detection now derived from `x$by_vars` rather
  than a hardcoded exclusion list that would misclassify new output
  columns.

- [`validation_report()`](https://chrischizinski.com/tidycreel/dev/reference/validation_report.md),
  [`standardize_species()`](https://chrischizinski.com/tidycreel/dev/reference/standardize_species.md),
  `hybrid_design()`: second positional string to `cli_abort()` /
  `cli_warn()` was silently dropped by cli’s argument handling. Merged
  into single message or named vector.

#### Age and length estimators

- [`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
  and
  [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md):
  per-group `n` was reporting the global interview count
  (`nrow(design$interviews)`) instead of the within-group count. Fixed
  to `nrow(wide)` per group, consistent with
  [`estimate_total_catch()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_catch.md)
  and
  [`estimate_total_harvest()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_total_harvest.md).

- [`est_age_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_age_distribution.md)
  and
  [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md):
  `left_join()` was called inside the per-group loop against the full
  interviews table (constant across iterations). Replaced with
  [`match()`](https://rdrr.io/r/base/match.html) lookup and direct
  column assignment, eliminating repeated dplyr overhead.

### Documentation

- Added a Quarto Creel Report starter template under
  `inst/quarto/templates/creel-report/`. The template demonstrates a
  full season workflow — design, validation, estimation, and plotting —
  using `tidycreel` helpers end to end.

## tidycreel 2.3.0 “Northern Pike” (2026-06-22)

### Breaking changes

- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  and
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md)
  now default to `use_trips = "complete"` (previously
  `use_trips = "all"`). For standard (non-bus-route) designs that supply
  `trip_status`, HPUE and RPUE are now estimated from completed-trip
  interviews only. This is the statistically preferred default:
  incomplete-trip rates underestimate harvest and release when anglers
  keep or release additional fish after being interviewed (Hansen & Van
  Kirk 2010). The previous all-interview behavior is no longer the
  default but remains fully available.

  **To restore the previous behavior**, pass `use_trips = "all"`
  explicitly:

  ``` r

  estimate_harvest_rate(design, use_trips = "all")
  estimate_release_rate(design, use_trips = "all")
  ```

  Designs without a `trip_status` column are unaffected (the argument
  has no effect). Bus-route designs already defaulted to `"complete"`
  and are unchanged. Closes
  [\#69](https://github.com/chrischizinski/tidycreel/issues/69).

### Documentation

- Added a Quarto Creel Report starter template scaffold that uses the
  `tidycreel` design, validation, summary, and plotting helpers end to
  end.

## tidycreel 2.2.0 “Goldeye” (2026-06-17)

### New features

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  now returns a `$schedule` component — a full-season calendar (one row
  per season day) with columns `date` (Date), `day_type` (character),
  and `sampled` (logical). Pass directly to
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md)
  as the `calendar` argument for a complete round-trip simulation
  pipeline with no manual column construction. Unsampled days receive a
  `day_type` drawn proportionally from the `day_types` distribution.
  Closes [\#68](https://github.com/chrischizinski/tidycreel/issues/68).

  ``` r

  sim <- simulate_creel_data(params = my_params, day_types = c(weekday = 5/7, weekend = 2/7))
  design <- creel_design(sim$schedule, date = date, strata = day_type) |>
    add_counts(sim$counts) |>
    add_interviews(sim$interviews,
      catch = "catch_total", effort = "hours_fished", harvest = "catch_kept",
      trip_status = "trip_status", n_anglers = "n_anglers", interview_type = "roving")
  ```

  **Note:** this changes the return structure from three components
  (`interviews`, `counts`, `catch`) to four (`schedule`, `interviews`,
  `counts`, `catch`). Code that checks names by position should switch
  to name-based access.

### Documentation

- [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  `day_types` parameter now explicitly documents that the argument must
  be a named **numeric** vector (not a character vector), with a worked
  example showing the correct form `c(weekday = 5/7, weekend = 2/7)`.
- `@examples` block expanded with a multi-stratum simulation and the
  full round-trip pipeline from
  [`simulate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/simulate_creel_data.md)
  through
  [`creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/creel_design.md),
  [`add_counts()`](https://chrischizinski.com/tidycreel/dev/reference/add_counts.md),
  and
  [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md).

### Bug fixes / closed issues

- [`standardize_species()`](https://chrischizinski.com/tidycreel/dev/reference/standardize_species.md):
  added `custom_codes` argument (named character vector applied as a
  second AFS-NA pass), expanded AFS lookup table with Freshwater Drum
  (`"FRD"`), and corrected misleading “supply a custom code map”
  documentation that implied a non-existent function argument. Closes
  [\#66](https://github.com/chrischizinski/tidycreel/issues/66).
- [`estimate_harvest_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_harvest_rate.md)
  /
  [`estimate_release_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_release_rate.md):
  added `use_trips` argument (`"all"` default, `"complete"` to restrict)
  with `cli_inform` notice showing trip-status breakdown. Documented
  livewell-observable rationale and downward-bias risk (Hansen & Van
  Kirk 2010). Closes
  [\#65](https://github.com/chrischizinski/tidycreel/issues/65). Future
  default flip to `"complete"` tracked as
  [\#69](https://github.com/chrischizinski/tidycreel/issues/69).

## tidycreel 2.1.0 “Sauger” (2026-06-17)

### New features

- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  now auto-routes roving designs: when
  `add_interviews(..., interview_type = "roving")` is set and
  `use_trips` / `estimator` are not explicitly supplied, the function
  defaults to `use_trips = "all"` and `estimator = "mor"` (Hoenig et
  al. 1997), using all interviewed trips via mean-of-ratios rather than
  restricting to complete trips. Access-point designs
  (`interview_type = "access"`, the default) are unaffected. Explicit
  `use_trips` or `estimator` arguments always override the auto-route.
  Closes [\#67](https://github.com/chrischizinski/tidycreel/issues/67).

- New `use_trips = "all"` option for
  [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md):
  uses every interview (complete + incomplete) with the MOR estimator.
  Previously only `"complete"`, `"incomplete"`, and `"diagnostic"` were
  accepted.

### Bug fixes

- `estimate_catch_rate(by = species)` returned all-zero estimates when
  catch data contained only `"harvested"` and `"released"` rows (no
  `"caught"` rows). Fix was in source since v2.0.0 but the installed
  binary at the site-library was stale; reinstalling now picks up the
  correct aggregation logic. Closes
  [\#64](https://github.com/chrischizinski/tidycreel/issues/64).

### Documentation

- [`add_interviews()`](https://chrischizinski.com/tidycreel/dev/reference/add_interviews.md)
  `interview_type` parameter description corrected: now accurately
  states that `"roving"` triggers automatic estimator routing rather
  than carrying the false claim that the flag was “stored metadata
  only”.
- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  `use_trips` parameter and Details section updated to document `"all"`,
  roving auto-routing, and the access vs. roving distinction.

### Versioning

Starting with this release, tidycreel follows semantic versioning
(MAJOR.MINOR.PATCH) and names each MINOR release after a fish species
native to Nebraska or the Great Plains. v2.1.0 is named for the Sauger
(*Sander canadensis*), a walleye relative common in Nebraska’s large
rivers.

## tidycreel 1.9.0 (2026-05-25)

### New features

- [`estimate_angler_trips()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_angler_trips.md)
  — estimates angler trip counts (angler days) from effort and mean trip
  length using Delta Method variance propagation.
- [`estimate_effort_per_acre()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_effort_per_acre.md)
  — computes effort density (angler-hours per acre) by stratum from an
  extrapolated effort estimate and supplied acreage.
- [`summarize_boat_composition()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_boat_composition.md)
  — returns percent angler boats by month and day type, computed from
  the angler-boat and non-angler-boat count columns.
- [`summarize_by_zip()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_zip.md)
  — tabulates interview count and percentage by zip code from the
  interview zip code column.
- [`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md)
  — maps zip codes to counties via zipcodeR and returns interview count
  and percentage by county; emits an informative error when zipcodeR is
  not installed.

### Documentation

- pkgdown site rebuilt at v1.9.0; all new functions appear in the
  reference index.
- tidycreel.connect bridge vignette updated: install block added
  (remotes::install_github), stale “not yet public” availability
  language removed throughout.
- GitHub bug report issue template gains an R version field (required).

### Tech debt

- WRITE-11: write_estimates() xlsx export path now covered by a passing
  round-trip test guarded with skip_if_not_installed(“writexl”) (TD-01
  carry-forward from v1.8.0).

## tidycreel 1.4.0 (2026-04-23)

### Quality, testing, and release readiness

- Closed the priority rOpenSci blocker set for the current release line:
  named condition classes at the key `cli_abort()` sites, formal
  lifecycle badges on experimental APIs, a valid `inst/CITATION`, and
  removal of the `scales` dependency from the package surface.
- Demoted `lubridate` from `Imports` to `Suggests` and added runtime
  install guards at user-facing schedule entry points.
- Threaded
  [`rlang::caller_env()`](https://rlang.r-lib.org/reference/stack.html)
  through the top-level bus-route estimator internals and relocated
  [`get_site_contributions()`](https://chrischizinski.com/tidycreel/dev/reference/get_site_contributions.md)
  into the estimation layer to tighten call-frame quality and layering.
- Added `@family` tags across the exported surface so the pkgdown
  reference is grouped by workflow topic rather than a flat function
  list.
- Added snapshot regression coverage for
  [`print.creel_design()`](https://chrischizinski.com/tidycreel/dev/reference/print.creel_design.md),
  [`print.creel_estimates_mor()`](https://chrischizinski.com/tidycreel/dev/reference/print.creel_estimates_mor.md),
  and
  [`print.creel_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/print.creel_schedule.md).
- Added `quickcheck`-based property tests and generator helpers covering
  the highest-value implemented invariants: INV-01, INV-02, INV-03,
  INV-04, and INV-06.
- Added a CI-backed coverage gate with a documented local baseline of
  `86.27%`, Codecov configuration, and a project target of `85%`.

## tidycreel 1.3.0

### New features

- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  now accepts `estimator = "mortr"` for truncated mean-of-ratios
  (MORtr), which applies `truncate_at` as a mandatory threshold and
  labels the method `"mean-of-ratios-truncated-cpue"`.
- [`estimate_catch_rate()`](https://chrischizinski.com/tidycreel/dev/reference/estimate_catch_rate.md)
  gains a `targeted` argument (default `TRUE`). Setting
  `targeted = FALSE` excludes zero-catch trips before MOR/MORtr
  estimation for incidental species workflows.
- [`power_creel()`](https://chrischizinski.com/tidycreel/dev/reference/power_creel.md)
  provides a unified tidy entry point for pre-survey sample-size
  planning, wrapping
  [`creel_n_effort()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_effort.md),
  [`creel_n_cpue()`](https://chrischizinski.com/tidycreel/dev/reference/creel_n_cpue.md),
  and
  [`creel_power()`](https://chrischizinski.com/tidycreel/dev/reference/creel_power.md)
  into a single consistent interface with `mode = "effort_n"`,
  `"cpue_n"`, or `"power"`.
- [`compare_designs()`](https://chrischizinski.com/tidycreel/dev/reference/compare_designs.md)
  compares multiple survey designs side by side from a named list of
  `creel_estimates` objects. An
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
  method renders a forest plot of point estimates with confidence
  intervals.
- [`as_hybrid_svydesign()`](https://chrischizinski.com/tidycreel/dev/reference/as_hybrid_svydesign.md)
  constructs a hybrid access + roving survey design from combined
  access-point and roving-route count data.
- [`compare_variance()`](https://chrischizinski.com/tidycreel/dev/reference/compare_variance.md)
  computes Taylor linearization vs. replicate (bootstrap or jackknife)
  standard errors side-by-side for any `creel_estimates` object.
- [`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md)
  applies nonresponse weighting to a `creel_design` and records
  per-stratum diagnostics.
- [`est_effort_camera()`](https://chrischizinski.com/tidycreel/dev/reference/est_effort_camera.md)
  adds ratio-calibrated camera/time-lapse effort indexing.
- [`est_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/est_length_distribution.md)
  adds weighted catch-at-length / size-structure estimation from
  attached length data.
- [`autoplot.creel_length_distribution()`](https://chrischizinski.com/tidycreel/dev/reference/autoplot.creel_length_distribution.md)
  adds a plotting surface for weighted size-structure estimates.
- [`theme_creel()`](https://chrischizinski.com/tidycreel/dev/reference/theme_creel.md)
  and
  [`creel_palette()`](https://chrischizinski.com/tidycreel/dev/reference/creel_palette.md)
  add package-standard plot styling.

### Data validation and cleaning

- [`validate_creel_data()`](https://chrischizinski.com/tidycreel/dev/reference/validate_creel_data.md)
  adds field-level schema validation for creel inputs.
- [`standardize_species()`](https://chrischizinski.com/tidycreel/dev/reference/standardize_species.md)
  adds canonical species-code standardisation helpers.
- [`validation_report()`](https://chrischizinski.com/tidycreel/dev/reference/validation_report.md)
  adds formatted validation summaries that can be exported alongside
  other report-ready outputs.
- `creel_counts_toy` and `creel_interviews_toy` are now bundled example
  datasets for examples, tests, and documentation.

### Documentation and reporting

- Added a glossary vignette for package terminology and workflow
  language.
- Added a survey design toolbox vignette covering planning and
  pre-season tools.
- Added a flexdashboard report template scaffold under
  `inst/rmarkdown/templates/creel-dashboard/`.
- Expanded pkgdown/reference discoverability for the newer estimation,
  visualisation, and reporting surfaces.
- The full pkgdown site now rebuilds cleanly after normalizing older
  vignette header/title inconsistencies.

### Improvements

- [`plot_design()`](https://chrischizinski.com/tidycreel/dev/reference/plot_design.md)
  now supports multi-strata designs.
- Main estimator
  [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html)
  methods now support opt-in `theme = "creel"` styling without changing
  default behavior.
- Single-PSU strata produce a structured, actionable error instead of an
  opaque `survey:::onestrat` message.
- Fixed a bug in the `aerial-glmm` vignette downstream estimation chunk
  where `example_aerial_interviews` was paired with the wrong design
  object.

### Dependencies

- **ggplot2** added to `Imports` to support the `autoplot.*` methods.
- **flexdashboard** added to `Suggests` for the optional report
  template.

### Tests

- Expanded test coverage for the newer estimation, validation, plotting,
  and reporting surfaces shipped through the current 1.3.0 development
  line.

## tidycreel 1.2.0 (2026-04-08)

### New features

- [`summary.creel_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/summary.creel_estimates.md)
  converts any estimate object to a `creel_summary` with human-readable
  column names (`Estimate`, `SE`, `CI Lower`, `CI Upper`, `N`). Includes
  [`print.creel_summary()`](https://chrischizinski.com/tidycreel/dev/reference/print.creel_summary.md)
  and
  [`as.data.frame.creel_summary()`](https://chrischizinski.com/tidycreel/dev/reference/as.data.frame.creel_summary.md)
  methods. Works for effort, CPUE, harvest rate, total catch, and
  grouped variants.

- [`flag_outliers()`](https://chrischizinski.com/tidycreel/dev/reference/flag_outliers.md)
  identifies extreme values in a numeric column using Tukey’s IQR fence
  (`k = 1.5` default). Returns the input data frame with `is_outlier`,
  `outlier_reason`, `fence_low`, and `fence_high` columns appended, and
  emits a `cli` summary of flagged rows. Handles `n < 4`, empty input,
  and zero-row data frames gracefully.

- `ggplot2::autoplot.creel_estimates()` produces a point-and-errorbar
  plot from any `creel_estimates` object. Ungrouped estimates show a
  single point with confidence interval; grouped estimates show one
  point per group level, colour-coded.

- `ggplot2::autoplot.creel_schedule()` produces a monthly tile calendar
  from a `creel_schedule` object. Sampled dates are coloured by day type
  (weekday blue / weekend red); unsampled dates are shown in grey.
  Multiple months are displayed as vertically stacked facet panels.

### Improvements

- Single-PSU strata now produce a structured, actionable error instead
  of an opaque `survey:::onestrat` message. The error names the
  problematic stratum and suggests increasing the sampling rate or
  combining sparse strata.

- Fixed a bug in the `aerial-glmm` vignette downstream estimation chunk
  where `example_aerial_interviews` was paired with the GLMM design
  (built from `example_aerial_glmm_counts`). The chunk now uses the
  correct matching dataset (`example_aerial_counts` +
  `example_aerial_interviews`).

### Dependencies

- **ggplot2** added to `Imports` to support the new `autoplot.*`
  methods.

## tidycreel 1.1.0 (2026-04-02)

### New features

- [`generate_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/generate_count_times.md)
  adds three sampling strategies for allocating interview periods within
  a survey day: random, systematic, and fixed-interval. Supports a
  `seed` argument for reproducibility; returns a `creel_schedule` object
  compatible with
  [`write_schedule()`](https://chrischizinski.com/tidycreel/dev/reference/write_schedule.md).

- The `survey-scheduling` vignette now covers the full pre- and
  post-season planning workflow:
  [`generate_count_times()`](https://chrischizinski.com/tidycreel/dev/reference/generate_count_times.md)
  through
  [`validate_design()`](https://chrischizinski.com/tidycreel/dev/reference/validate_design.md),
  [`check_completeness()`](https://chrischizinski.com/tidycreel/dev/reference/check_completeness.md),
  and
  [`season_summary()`](https://chrischizinski.com/tidycreel/dev/reference/season_summary.md).

### Documentation

- GitHub issue templates now use structured forms with
  `blank_issues_enabled: false`, routing how-to questions to GitHub
  Discussions to keep answers searchable for all users.

- `CONTRIBUTING.md` has been rewritten with current workflow guidance,
  contribution types, and community norms for the v1.x release line.

## tidycreel 1.0.0 (2026-03-31)

- Launched the pkgdown documentation site at
  <https://chrischizinski.com/tidycreel> with a custom Bootstrap 5
  theme, full function reference index (46 exports + 15 datasets), and a
  workflow-driven navbar.

- Added a GitHub Actions CI/CD workflow to deploy the pkgdown site
  automatically on every push to main.
