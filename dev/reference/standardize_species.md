# Standardize species names to species codes

Maps free-text species names in a data frame to three-letter species
codes, appending a `species_code` column. The table's common names
follow the American Fisheries Society (AFS) list; the codes are the
package's own, since AFS standardises names, not codes. Matching is
case-insensitive and checks both exact common names and comma-separated
aliases bundled with the package. Values that already match a code in
the table (case-insensitively) are passed through directly. Unmatched
values are left as `NA` with a `cli` warning listing the unrecognised
inputs.

## Usage

``` r
standardize_species(
  data,
  species_col = "species",
  lookup = "AFS",
  fuzzy = TRUE,
  keep_original = TRUE,
  custom_codes = NULL
)
```

## Arguments

- data:

  A data frame containing a species name column.

- species_col:

  Character scalar naming the column that holds species names. Default
  `"species"`.

- lookup:

  Character scalar identifying the code system to use. Currently only
  `"AFS"` (default) is supported; passing any other value raises an
  error.

- fuzzy:

  Logical. If `TRUE` (default), aliases (common abbreviations and
  alternate names) are also searched. Set `FALSE` for strict common-name
  matching only.

- keep_original:

  Logical. If `TRUE` (default), the original `species_col` column is
  preserved unchanged. Set `FALSE` to drop it.

- custom_codes:

  Named character vector of project-defined codes. Names are species
  name strings, matched exactly but case-insensitively and ignoring
  surrounding spaces; values are the codes to assign. They override the
  built-in table: a name listed here gets its custom code even when the
  table would have matched it, so a project can keep every species in
  its own code set (e.g. `c("White Perch" = "WHP")`). Useful also for
  hybrids, pooled entries, and species absent from the built-in table.
  `NULL` (default) applies none.

## Value

`data` with an additional `species_code` character column appended. Rows
matched by neither `custom_codes` nor the built-in table receive
`NA_character_`.

## Details

**Group labels are not matched**

Names that describe a group rather than one species (`"shad"`,
`"sunfish"`, `"bream"`, `"perch"`, `"salmon"`, `"pike"`, `"crappie"`,
`"catfish"`, `"bass"`, `"drum"`, `"whitefish"`, `"spotted"`, `"hybrid"`)
are deliberately not mapped to any one species, because doing so would
silently move one species' catch into another's total. They come back
`NA` with a warning; assign them a pooled code with `custom_codes` (e.g.
`c("Sunfish" = "SUN-POOL")`). Likewise `"blue channel"` is not matched,
since it may mean a blue or a channel catfish, nor are names shared by
species outside the table: `"specks"` or `"speckled trout"` (black
crappie, brook trout, spotted seatrout), `"pike-perch"` (usually zander,
not walleye), `"rockfish"` (striped bass in Chesapeake Bay, but also the
Pacific *Sebastes*), `"sheepshead"` (freshwater drum, but also the
marine sheepshead), `"tullibee"` (cisco, not lake whitefish) and
`"silver perch"` (a marine drum, not white perch).

**Two group codes are kept on purpose**

`"buffalo"` (`"BUF"`) and `"pacific salmon"` (`"PAC"`) are codes for a
group, for records not taken to species. They match only those names,
and the genus `"oncorhynchus"`, which also holds rainbow and cutthroat
trout, is not matched. Bigmouth buffalo (`"BIB"`) and smallmouth buffalo
(`"SAB"`) have their own rows, as do chinook, coho and sockeye salmon,
so a record taken to one of those species is never pooled. Pink and chum
salmon are not in the table; map them with `custom_codes`.

**Hybrids are not their parents**

Saugeye (`"SGE"`), tiger muskellunge (`"TIM"`) and hybrid striped bass
(`"HYB"`) have their own rows. Folding a hybrid into a parent species
would add its catch to the parent's total and leave the hybrid, which
agencies stock and report separately, with none.

**Handling species not in the AFS table**

The AFS lookup covers common freshwater sport fish but cannot anticipate
every project-specific entry. Three common cases require `custom_codes`:

- **Hybrids** other than the three in the table, or a project's own code
  for one of them (e.g. Wiper = Striped Bass × White Bass, which the
  table matches only as "hybrid striped bass", "sunshine bass" or
  "palmetto bass") — assign a project-defined code.

- **Pooled entries** (e.g. "Crappie" when species was not recorded to
  species level) — use a code like `"CRP-POOL"` to signal the aggregated
  nature of the record.

- **Valid AFS species missing from the built-in table** — supply the
  correct code via `custom_codes` until the table is updated.

## See also

Other "Reporting & Diagnostics":
[`adjust_nonresponse()`](https://chrischizinski.com/tidycreel/dev/reference/adjust_nonresponse.md),
[`as_tibble.creel_estimates()`](https://chrischizinski.com/tidycreel/dev/reference/as_tibble.creel_estimates.md),
[`check_completeness()`](https://chrischizinski.com/tidycreel/dev/reference/check_completeness.md),
[`check_interview_coverage()`](https://chrischizinski.com/tidycreel/dev/reference/check_interview_coverage.md),
[`compare_variance()`](https://chrischizinski.com/tidycreel/dev/reference/compare_variance.md),
[`flag_outliers()`](https://chrischizinski.com/tidycreel/dev/reference/flag_outliers.md),
[`season_summary()`](https://chrischizinski.com/tidycreel/dev/reference/season_summary.md),
[`summarize_boat_composition()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_boat_composition.md),
[`summarize_by_angler_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_angler_type.md),
[`summarize_by_county()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_county.md),
[`summarize_by_day_type()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_day_type.md),
[`summarize_by_method()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_method.md),
[`summarize_by_species_sought()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_species_sought.md),
[`summarize_by_trip_length()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_trip_length.md),
[`summarize_by_zip()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_by_zip.md),
[`summarize_cws_rates()`](https://chrischizinski.com/tidycreel/dev/reference/summarize_cws_rates.md),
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
interviews <- data.frame(
  date    = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03")),
  species = c("walleye", "Largemouth Bass", "UNKNOWN"),
  kept    = c(2L, 1L, 0L)
)
standardize_species(interviews)
#> Warning: 1 species value(s) could not be matched to an
#> AFS code and will be "NA":
#> • "UNKNOWN"
#> ℹ Repeats on this design are recorded, not printed: see `get_warnings()`.
#>         date         species kept species_code
#> 1 2024-06-01         walleye    2          WAE
#> 2 2024-06-02 Largemouth Bass    1          LMB
#> 3 2024-06-03         UNKNOWN    0         <NA>

# Project codes: fill entries the table cannot match (a hybrid, a pooled
# group) and override ones it can (white perch is WPR in the table)
catch <- data.frame(
  species = c("Walleye", "Wiper", "Crappie", "White Perch"),
  stringsAsFactors = FALSE
)
standardize_species(
  catch,
  custom_codes = c("Wiper" = "WIP", "Crappie" = "CRP-POOL", "White Perch" = "WHP")
)
#>       species species_code
#> 1     Walleye          WAE
#> 2       Wiper          WIP
#> 3     Crappie     CRP-POOL
#> 4 White Perch          WHP
```
