test_that("citation('tidycreel') returns a non-empty result", {
  cit <- citation("tidycreel")
  expect_true(length(cit) >= 1)
  expect_s3_class(cit, "bibentry")
})

test_that("citation('tidycreel') contains correct author family name", {
  cit <- citation("tidycreel")
  authors <- format(cit$author)
  expect_true(any(grepl("Chizinski", authors, ignore.case = TRUE)))
})

test_that("citation('tidycreel') contains package URL", {
  cit <- citation("tidycreel")
  cit_text <- format(cit, style = "text")
  expect_true(any(grepl("chrischizinski/tidycreel", cit_text, ignore.case = TRUE)))
})

# GH #380: the citation year must belong to the release being cited. It came
# from Sys.Date(), so one version was cited with whatever year citation() was
# run in, and two people citing 8.0.0 in different years got different
# references.

cite_year <- function(meta) {
  path <- system.file("CITATION", package = "tidycreel")
  as.character(utils::readCitationFile(path, meta = meta)$year)
}

test_that("citation year is the CRAN publication year (#380)", {
  meta <- list(
    Version = "8.0.0",
    `Date/Publication` = "2019-05-01 12:30:02 UTC",
    Packaged = "2018-12-31 23:00:00 UTC; builder"
  )
  expect_identical(cite_year(meta), "2019")
})

test_that("citation year falls back to the build year when not on CRAN (#380)", {
  meta <- list(Version = "8.0.0", Packaged = "2018-12-31 23:00:00 UTC; builder")
  expect_identical(cite_year(meta), "2018")
})

test_that("citation year falls back to a DESCRIPTION Date (#380)", {
  meta <- list(Version = "8.0.0", Date = "2017-03-04")
  expect_identical(cite_year(meta), "2017")
})

test_that("citation year falls back to the install date for R CMD INSTALL from source (#380)", {
  # Installing a source tree records Built but no Packaged; DESCRIPTION has no
  # Date. Without this step the year followed the clock again.
  meta <- list(Version = "8.0.0", Built = "R 4.6.1; aarch64-apple-darwin25.6.0; 2016-10-04 16:00:17 UTC; unix")
  expect_identical(cite_year(meta), "2016")
  # A DESCRIPTION Date, set by the author for the release, comes first.
  meta$Date <- "2015-03-04"
  expect_identical(cite_year(meta), "2015")
})

test_that("citation year is the current year only for an unbuilt source tree (#380)", {
  meta <- list(Version = "8.0.0")
  expect_identical(cite_year(meta), format(Sys.Date(), "%Y"))
})
