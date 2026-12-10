snapshot:
    git status --short
    git log --oneline -5

# The absent-to-zero guard runs first: it takes about a second, and until #580
# it ran only in CI, so a new hit cost a full CI round to find.
# stop_on_failure: devtools::test() defaults to FALSE, so a failing suite still
# exited 0 and the gate passed on its exit code alone.
test:
    scripts/absent-zero-guard.sh
    Rscript -e 'devtools::test(stop_on_failure = TRUE)'

# Builds the PDF reference manual on purpose. `--no-manual` was here until
# GH #358, and it is exactly why Win-Builder found a manual that would not
# compile (1 ERROR) against a local gate reporting 0/0/1. A check that skips the
# manual cannot tell you the package is submittable. Needs pdflatex.
check:
    Rscript -e 'rcmdcheck::rcmdcheck(args = "--as-cran", env = c("_R_CHECK_FORCE_SUGGESTS_" = "false"), error_on = "warning")'

lint:
    Rscript -e 'lintr::lint_package()'

# Vignettes raise only the warnings they explain (GH #480). The allow-list,
# and which vignettes are checked so far, live in the script.
vignette-warnings:
    Rscript scripts/check-vignette-warnings.R

# README.md is a HAND-MAINTAINED mirror of README.Rmd, not a knit artifact --
# both carry the same `output: github_document` front matter. build_readme() was
# called here until GH #358: it rewrites vignette("x") with curly quotes,
# producing R code in the docs that does not parse, and shatters the
# survey-type card markup. Edit README.Rmd and README.md with the same change.
docs:
    Rscript -e 'devtools::document()'

site:
    Rscript -e 'pkgdown::build_site()'

# Builds the manual too, for the reason on `check` above (GH #707).
# pipefail: without it the recipe exits with gemini's status, so a failed check
# that gemini summarised cleanly reported success.
check-gemini:
    #!/usr/bin/env bash
    set -euo pipefail
    Rscript -e 'rcmdcheck::rcmdcheck(args = "--as-cran", env = c("_R_CHECK_FORCE_SUGGESTS_" = "false"), error_on = "warning")' 2>&1 | gemini -p "summarize errors and warnings only, skip passing checks"

coverage:
    Rscript -e 'covr::package_coverage()' 2>&1 | gemini -p "list functions under 80% coverage, show percentage"

security:
    mkdir -p security
    gitleaks detect --source . --redact --report-format json --report-path security/gitleaks.json || true

# Refresh the local survey inventory and refit its parameters.
# Local-only: the inventory script and its data are gitignored, because they
# name one agency's API. Incremental -- only fetches surveys not already cached.
refresh-inventory:
    Rscript data-raw/ngpc_creel_inventory.R

# Show all files with needs-review status in REVIEW-MANIFEST.md
review-status:
    @grep "needs-review" .ai/REVIEW-MANIFEST.md | grep "^| R/" | awk -F'|' '{printf "%-45s tier=%s\n", $2, $7}' || echo "Nothing needs review."

# Update REVIEW-MANIFEST.md after reviewing a file.
# Usage: just review-update R/foo.R clean "notes here"
# Performs best-effort row update; on no-match, prints reminder to edit manually.
review-update file status notes:
    #!/usr/bin/env bash
    set -euo pipefail
    sha=$(git log -1 --format="%h" -- "{{file}}")
    rdate=$(git log -1 --format="%as" -- "{{file}}")
    today=$(date +%Y-%m-%d)
    echo "Updating {{file}} -> {{status}} (reviewed $today)"
    python3 scripts/review_update.py "{{file}}" "{{status}}" "{{notes}}" "$sha" "$rdate" "$today"

# CRAN release helpers -- scripts/release.R; the process is in CONTRIBUTING.md
# under "Releases". Submission itself stays interactive: cran_submit().
#   minor/major: just release-prep 9.0.0 "Fish Name"
#   patch:       just release-prep 8.0.2 "" origin/cran-8.0.1

# Cut cran-<version> in ~/Dev/tidycreel-submit and stamp the version.
release-prep version name="" from="origin/main":
    Rscript -e 'a <- commandArgs(TRUE); source("scripts/release.R"); release_prep(a[1], a[2], a[3])' {{quote(version)}} {{quote(name)}} {{quote(from)}}

# --as-cran check and submission-guard dry run of the release branch.
release-check:
    Rscript -e 'source("scripts/release.R"); release_check()'

# After CRAN publishes: tag, GitHub release, Discussions post, and the
# post-release PR for main. notes = hand-written release notes (default: from
# NEWS); announcement = markdown summary to post in Discussions (default: none).
release-accepted version notes="" announcement="":
    Rscript -e 'a <- commandArgs(TRUE); f <- function(x) if (nzchar(x)) x; source("scripts/release.R"); release_accepted(a[1], notes_file = f(a[2]), discussion_file = f(a[3]))' {{quote(version)}} {{quote(notes)}} {{quote(announcement)}}
