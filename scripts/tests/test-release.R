# Tests for scripts/release.R. scripts/ is .Rbuildignore'd, so these are not
# part of the package's test suite. Run from the root of a checkout that has
# the v9.0.0 tag:
#
#   Rscript -e 'testthat::test_file("scripts/tests/test-release.R")'
#
# Each failure tested here happened during the 9.0.0 release (#748).

# test_file() runs from this folder; the checkout root is two levels up.
root <- normalizePath(if (file.exists("scripts/release.R")) "." else file.path("..", ".."))
source(file.path(root, "scripts", "release.R"))
library(testthat)

news_section <- function(n_breaking, n_features, n_fixes, width = 60L) {
  bullet <- function(tag, i) sprintf("* %s %d %s", tag, i, strrep("x", width))
  c('# tidycreel 1.0.0 "Test Fish"', "",
    "## Breaking changes", "", vapply(seq_len(n_breaking), function(i) bullet("breaking", i), ""), "",
    "## New features", "", vapply(seq_len(n_features), function(i) bullet("feature", i), ""), "",
    "## Bug fixes", "", vapply(seq_len(n_fixes), function(i) bullet("fix", i), ""))
}
url <- "https://github.com/o/r/blob/v1.0.0/NEWS.md"

test_that("notes that fit are the NEWS section unchanged, with the footer", {
  sec <- news_section(3, 3, 3)
  got <- release_notes_body(sec, url)
  expect_identical(got$shortened, character())
  expect_identical(got$body, paste(c(sec[-1], sprintf("Full notes: [NEWS.md](%s).", url)), collapse = "\n"))
})

test_that("over the limit, bug fixes are linked first and breaking changes are kept whole", {
  # The 9.0.0 case: GitHub refused the whole section. A reader of the release
  # must still see every breaking change, so fixes give way first.
  sec <- news_section(5, 5, 50)
  full <- nchar(release_notes_body(sec, url)$body)
  got <- release_notes_body(sec, url, limit = full - 100L)
  expect_identical(got$shortened, "Bug fixes")
  expect_lte(nchar(got$body), full - 100L)
  expect_true(all(sprintf("* breaking %d", 1:5) %in% substr(strsplit(got$body, "\n")[[1]], 1, 12)))
  expect_match(got$body, "50 entries, too many for a GitHub release: see [Bug fixes in NEWS.md](", fixed = TRUE)
  expect_match(got$body, paste0(url, "#bug-fixes)"), fixed = TRUE)
  expect_false(grepl("* fix 1 ", got$body, fixed = TRUE))
})

test_that("new features give way second, breaking changes last", {
  sec <- news_section(5, 50, 50)
  just_breaking <- nchar(release_notes_body(news_section(5, 1, 1), url)$body)
  got <- release_notes_body(sec, url, limit = just_breaking + 300L)
  expect_identical(got$shortened, c("Bug fixes", "New features"))
  expect_match(got$body, "* breaking 5", fixed = TRUE)
})

test_that("notes that cannot fit even fully linked are refused (NULL), not cut mid-entry", {
  expect_null(release_notes_body(news_section(50, 50, 50), url, limit = 200L))
})

test_that("reserve keeps room for the discussion link", {
  sec <- news_section(5, 5, 5)
  full <- nchar(release_notes_body(sec, url)$body)
  expect_identical(release_notes_body(sec, url, limit = full)$shortened, character())
  expect_identical(release_notes_body(sec, url, limit = full, reserve = 1L)$shortened, "Bug fixes")
})

test_that("the real 9.0.0 section fits once its bug fixes are linked, with all 49 breaking changes", {
  news <- release_git(root, "show", "v9.0.0:NEWS.md")
  s <- release_news_section(news, release_version_rx("9.0.0"))
  sec <- news[s$start:s$end]
  expect_gt(nchar(paste(sec, collapse = "\n")), release_limits$release)
  got <- release_notes_body(sec, "https://github.com/chrischizinski/tidycreel/blob/v9.0.0/NEWS.md",
                            reserve = 200L)
  expect_identical(got$shortened, "Bug fixes")
  expect_lte(nchar(got$body) + 200L, release_limits$release)
  breaking <- function(x) {
    b <- release_news_blocks(x)$blocks
    h <- cumsum(vapply(b, function(k) grepl("^## ", k[1]), TRUE))
    heads <- vapply(b, `[`, "", 1)[vapply(b, function(k) grepl("^## ", k[1]), TRUE)]
    sum(vapply(seq_along(b), function(i) grepl("^[*] ", b[[i]][1]) && heads[h[i]] == "## Breaking changes", TRUE))
  }
  expect_identical(breaking(strsplit(got$body, "\n")[[1]]), 49L)
})

test_that("heading anchors match GitHub's", {
  expect_identical(release_anchor("## Bug fixes"), "bug-fixes")
  expect_identical(release_anchor("## Breaking changes"), "breaking-changes")
  expect_identical(release_anchor("## New features"), "new-features")
  expect_identical(release_anchor("## Bug fixes (internal)"), "bug-fixes-internal")
  expect_identical(release_anchor("## `add_counts()` changes"), "add_counts-changes")
})

test_that("an item closed after the cut ships only when its closing commit is in the release", {
  cut <- as.POSIXct("2026-12-03 21:27:44", tz = "UTC")
  yes <- function(sha) TRUE
  no <- function(sha) FALSE
  expect_true(release_item_shipped(cut, cut, NULL, no))
  expect_true(release_item_shipped(cut - 3600, cut, NULL, no))
  expect_false(release_item_shipped(cut + 2, cut, NULL, yes))
  expect_false(release_item_shipped(cut + 2, cut, NA_character_, yes))
  expect_false(release_item_shipped(cut + 2, cut, "abc", no))
  expect_true(release_item_shipped(cut + 2, cut, "abc", yes))
})

test_that("#696: closed 2 s after the 9.0.0 cut by the cut commit itself, so it shipped", {
  # The cut is the merge-base of cran-9.0.0 and main at release time; #746's
  # squash merge, which closed #696, is that commit. The post-release merge
  # (#747) came after and is not in the release.
  cut_sha <- "538235dae6f3ae879c8f28782538d76c09352e40"
  in_release <- function(sha) identical(suppressWarnings(system2(
    "git", c("-C", shQuote(root), "merge-base", "--is-ancestor", sha, cut_sha), stdout = FALSE, stderr = FALSE)), 0L)
  cut <- as.POSIXct("2026-12-03 21:27:44", tz = "UTC")
  expect_true(release_item_shipped(cut + 2, cut, cut_sha, in_release))
  expect_false(release_item_shipped(cut + 2, cut, "e9af1fd137614c482c72c3102405abc19fdefa91", in_release))
})

test_that("gh's stderr hints never reach the JSON that is parsed", {
  # `gh api .../pulls/N` writes a "hint:" to stderr; merged into stdout it
  # broke the board step's parse during the 9.0.0 release.
  bin <- tempfile("fakegh")
  dir.create(bin)
  writeLines(c("#!/bin/sh", 'echo "hint: if you need to wait for this pull request" >&2',
               'echo \'{"number": 746, "changed_files": 29}\''), file.path(bin, "gh"))
  Sys.chmod(file.path(bin, "gh"), "755")
  old <- Sys.getenv("PATH")
  Sys.setenv(PATH = paste(bin, old, sep = .Platform$path.sep))
  on.exit(Sys.setenv(PATH = old))
  r <- release_gh("api", "repos/o/r/pulls/746")
  expect_true(r$ok)
  expect_match(r$err, "^hint:")
  expect_identical(release_gh_json("api", "repos/o/r/pulls/746")$changed_files, 29L)
})

test_that("a failing gh call reports its stderr", {
  bin <- tempfile("fakegh")
  dir.create(bin)
  writeLines(c("#!/bin/sh", 'echo "HTTP 422: body is too long" >&2', "exit 1"), file.path(bin, "gh"))
  Sys.chmod(file.path(bin, "gh"), "755")
  old <- Sys.getenv("PATH")
  Sys.setenv(PATH = paste(bin, old, sep = .Platform$path.sep))
  on.exit(Sys.setenv(PATH = old))
  expect_false(release_gh("api", "x")$ok)
  expect_error(release_gh_json("api", "x"), "body is too long")
})

test_that("release_discussion() refuses an oversized discussion", {
  f <- tempfile(fileext = ".md")
  writeLines(strrep("x", release_limits$discussion + 1L), f)
  expect_error(release_discussion("9.0.0", f, dry_run = TRUE), "a GitHub discussion holds")
  writeLines("short summary", f)
  expect_message(release_discussion("9.0.0", f, dry_run = TRUE), "would post a 13-character discussion")
})

test_that("release_accepted() refuses an oversized discussion before the tag step", {
  # GitHub's own refusal would come after the tag and release were out.
  f <- tempfile(fileext = ".md")
  writeLines(strrep("x", release_limits$discussion + 1L), f)
  msgs <- character()
  expect_error(
    withCallingHandlers(
      release_accepted("9.0.0", main_path = root, discussion_file = f, dry_run = TRUE),
      message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") }
    ),
    "a GitHub discussion holds"
  )
  expect_false(any(grepl("tag", msgs, ignore.case = TRUE)))
})

test_that("a missing notes_file is refused by name before the tag step", {
  expect_error(release_accepted("9.0.0", main_path = root, notes_file = tempfile(), dry_run = TRUE),
               "notes_file '.*' does not exist")
})

test_that("the discussion body is measured in the form it is sent", {
  # A file at the limit plus a trailing newline, or with CRLF line ends, must
  # not pass the check and then exceed GitHub's limit when uploaded.
  f <- tempfile()
  writeBin(charToRaw("line one\r\nline two\r\n"), f)
  expect_identical(release_read_text(f, "x"), "line one\nline two")
  writeLines(strrep("x", release_limits$discussion), f)
  expect_identical(nchar(release_read_text(f, "x")), release_limits$discussion)
  expect_error(release_read_text(tempfile(), "discussion_file"), "discussion_file '.*' does not exist")
})

test_that("a commit made on the release branch itself counts as shipped", {
  # bea217e3 is the 9.0.0 release-prep commit: on cran-9.0.0, never on main.
  # Against the merge-base with main it looks unreleased; against the
  # submitted commit (725e4d4b) it is in the release.
  anc <- function(cut_sha) function(sha) identical(suppressWarnings(system2(
    "git", c("-C", shQuote(root), "merge-base", "--is-ancestor", sha, cut_sha),
    stdout = FALSE, stderr = FALSE)), 0L)
  cut <- as.POSIXct("2026-12-03 21:27:44", tz = "UTC")
  prep <- release_git(root, "rev-parse", "725e4d4b^")
  expect_true(release_item_shipped(cut + 60, cut, prep, anc("725e4d4be0b67a81371ef645b63b9ba3c676ed60")))
  expect_false(release_item_shipped(cut + 60, cut, prep, anc("538235dae6f3ae879c8f28782538d76c09352e40")))
})
