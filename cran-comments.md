## Submission

tidycreel 9.0.0, an update of 8.0.0 (on CRAN since October 2026).

This is a major version because it contains breaking changes. Most of them
correct estimates: interval degrees of freedom now follow the survey design,
variances are taken between survey days, refused interviews no longer enter
rates and totals, and length and age distributions now cover the whole season,
stratum by stratum. Others change outputs that users read: warning tiers,
species-code aliases and the default estimation target. Each one is listed
under "Breaking changes" in NEWS.md.

## Reverse dependencies

There are none on CRAN
(`tools::package_dependencies("tidycreel", reverse = TRUE, which = "all")`).

## Test environments

- macOS 27.2.1, aarch64-apple-darwin (local), R 4.6.2 (2026-10-29)
- win-builder, R-devel: TODO (fill from devtools::check_win_devel())
- ubuntu-latest (with the PDF reference manual), macOS-latest, windows-latest
  (GitHub Actions), R release

## R CMD check results

TODO: fill from `just release-check` and win-builder. Explain every NOTE.

## Notes for the reviewer

- A companion package, `tidycreel.connect`, lives in its own repository and is
  not part of this submission. The vignette `tidycreel-connect.Rmd` describes
  it, but sets `eval = FALSE` throughout and never loads it, so it builds
  without the package present. `tidycreel.connect` is therefore deliberately
  absent from `Suggests`.

- `inst/calamus-2016/` contains a small reference dataset from a completed
  2016 creel survey. It is the package's end-to-end validation fixture, and the
  numbers asserted in the test suite come from it.

- Without `NOT_CRAN=true`, the tests run a core subset of the suite, which was
  introduced for 8.0.0 to keep check time under 10 minutes. The full suite runs
  in GitHub Actions on every push.
