# Tests for standardize_species() ----

make_interviews <- function() {
  data.frame(
    date = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03")),
    species = c("walleye", "Largemouth Bass", "yellow perch"),
    kept = c(2L, 1L, 3L),
    stringsAsFactors = FALSE
  )
}

# Input validation ------------------------------------------------------------

test_that("SPSZ-01: errors when data is not a data frame", {
  expect_error(
    standardize_species(list(species = "walleye")),
    class = "rlang_error"
  )
})

test_that("SPSZ-02: errors when species_col not found", {
  expect_error(
    standardize_species(make_interviews(), species_col = "fish"),
    class = "rlang_error"
  )
})

test_that("SPSZ-03: errors when species_col is not a scalar string", {
  expect_error(
    standardize_species(make_interviews(), species_col = c("a", "b")),
    class = "rlang_error"
  )
})

test_that("SPSZ-04: errors on unsupported lookup system", {
  expect_error(
    standardize_species(make_interviews(), lookup = "FishBase"),
    class = "rlang_error"
  )
})

# Return structure ------------------------------------------------------------

test_that("SPSZ-05: returns a data frame", {
  res <- standardize_species(make_interviews())
  expect_s3_class(res, "data.frame")
})

test_that("SPSZ-06: appends species_code column", {
  res <- standardize_species(make_interviews())
  expect_true("species_code" %in% names(res))
})

test_that("SPSZ-07: row count is unchanged", {
  df <- make_interviews()
  res <- standardize_species(df)
  expect_equal(nrow(res), nrow(df))
})

test_that("SPSZ-08: original species column preserved by default", {
  res <- standardize_species(make_interviews())
  expect_true("species" %in% names(res))
})

test_that("SPSZ-09: keep_original = FALSE drops species column", {
  res <- standardize_species(make_interviews(), keep_original = FALSE)
  expect_false("species" %in% names(res))
})

# Matching logic --------------------------------------------------------------

test_that("SPSZ-10: exact common name match (lowercase)", {
  df <- data.frame(species = "walleye", stringsAsFactors = FALSE)
  res <- standardize_species(df)
  expect_equal(res$species_code, "WAE")
})

test_that("SPSZ-11: case-insensitive common name match", {
  df <- data.frame(species = "Largemouth Bass", stringsAsFactors = FALSE)
  res <- standardize_species(df)
  expect_equal(res$species_code, "LMB")
})

test_that("SPSZ-12: known AFS code passthrough (exact)", {
  df <- data.frame(species = "WAE", stringsAsFactors = FALSE)
  res <- standardize_species(df)
  expect_equal(res$species_code, "WAE")
})

test_that("SPSZ-13: known AFS code passthrough (lowercase input)", {
  # lowercase code is normalised to uppercase via toupper() before matching
  df <- data.frame(species = "wae", stringsAsFactors = FALSE)
  res <- standardize_species(df)
  expect_equal(res$species_code, "WAE")
})

test_that("SPSZ-14: alias match (fuzzy = TRUE default)", {
  df <- data.frame(species = "steelhead", stringsAsFactors = FALSE)
  res <- standardize_species(df)
  expect_equal(res$species_code, "RBT")
})

test_that("SPSZ-15: fuzzy = FALSE skips alias match", {
  df <- data.frame(species = "steelhead", stringsAsFactors = FALSE)
  res <- suppressWarnings(standardize_species(df, fuzzy = FALSE))
  expect_true(is.na(res$species_code))
})

test_that("SPSZ-16: unmatched species returns NA", {
  df <- data.frame(species = "unknown fish xyz", stringsAsFactors = FALSE)
  res <- suppressWarnings(standardize_species(df))
  expect_true(is.na(res$species_code))
})

test_that("SPSZ-17: unmatched species triggers a warning", {
  df <- data.frame(species = "unknown fish xyz", stringsAsFactors = FALSE)
  expect_warning(standardize_species(df))
})

test_that("SPSZ-18: NA in species column propagates as NA code", {
  df <- data.frame(
    species = c("walleye", NA_character_),
    stringsAsFactors = FALSE
  )
  res <- standardize_species(df)
  expect_equal(res$species_code[1], "WAE")
  expect_true(is.na(res$species_code[2]))
})

test_that("SPSZ-19: multiple species in one call resolved correctly", {
  df <- data.frame(
    species = c("walleye", "smallmouth bass", "steelhead", "northern pike"),
    stringsAsFactors = FALSE
  )
  res <- standardize_species(df)
  expect_equal(res$species_code, c("WAE", "SMB", "RBT", "NOP"))
})

test_that("SPSZ-20: lookup = 'afs' (lowercase) accepted", {
  df <- data.frame(species = "walleye", stringsAsFactors = FALSE)
  res <- standardize_species(df, lookup = "afs")
  expect_equal(res$species_code, "WAE")
})

# Edge cases ------------------------------------------------------------------

test_that("SPSZ-21: single-row data frame works", {
  df <- data.frame(species = "bluegill", stringsAsFactors = FALSE)
  res <- standardize_species(df)
  expect_equal(res$species_code, "BLG")
})

test_that("SPSZ-22: all-NA species column produces all-NA codes", {
  df <- data.frame(
    species = rep(NA_character_, 3L),
    stringsAsFactors = FALSE
  )
  res <- standardize_species(df)
  expect_true(all(is.na(res$species_code)))
})

test_that("SPSZ-23: custom species_col name works", {
  df <- data.frame(
    spp = c("walleye", "bluegill"),
    stringsAsFactors = FALSE
  )
  res <- standardize_species(df, species_col = "spp")
  expect_equal(res$species_code, c("WAE", "BLG"))
})

test_that("SPSZ-24: whitespace in species name is trimmed", {
  df <- data.frame(species = "  walleye  ", stringsAsFactors = FALSE)
  res <- standardize_species(df)
  expect_equal(res$species_code, "WAE")
})

test_that("SPSZ-25: other columns in data frame are preserved", {
  df <- make_interviews()
  res <- standardize_species(df)
  expect_true("kept" %in% names(res))
  expect_equal(res$kept, df$kept)
})

# custom_codes ----------------------------------------------------------------

test_that("SPSZ-26: custom_codes fills NA left by AFS pass", {
  df <- data.frame(species = c("walleye", "Wiper"), stringsAsFactors = FALSE)
  res <- suppressWarnings(
    standardize_species(df, custom_codes = c("Wiper" = "WPR"))
  )
  expect_equal(res$species_code, c("WAE", "WPR"))
})

test_that("SPSZ-27: custom_codes match is case-insensitive", {
  df <- data.frame(species = "wiper", stringsAsFactors = FALSE)
  res <- suppressWarnings(
    standardize_species(df, custom_codes = c("Wiper" = "WPR"))
  )
  expect_equal(res$species_code, "WPR")
})

test_that("SPSZ-28: custom_codes override names the built-in table matches (#722)", {
  # An agency coding its sheets with its own set (WHP for white perch) needs
  # every species in that one set, or codes fail to join to catch tables.
  df <- data.frame(species = c("White Perch", "Bluegill", "walleye", "Crappie"))
  res <- suppressWarnings(standardize_species(
    df,
    custom_codes = c("White Perch" = "WHP", "Bluegill" = "BG", "Crappie" = "CRP-POOL")
  ))
  expect_equal(res$species_code, c("WHP", "BG", "WAE", "CRP-POOL"))
})

test_that("SPSZ-28b: custom_codes override aliases and code pass-through too", {
  df <- data.frame(species = c("striper", "WPR", " white perch "))
  res <- standardize_species(
    df,
    custom_codes = c("striper" = "STR-X", "WPR" = "WHP", "White Perch" = "WHP")
  )
  expect_equal(res$species_code, c("STR-X", "WHP", "WHP"))
})

test_that("SPSZ-28c: first custom_codes entry wins on a duplicated name", {
  df <- data.frame(species = "Wiper")
  res <- standardize_species(df, custom_codes = c("Wiper" = "A", "wiper" = "B"))
  expect_equal(res$species_code, "A")
})

test_that("SPSZ-29: unmatched after custom_codes still returns NA with warning", {
  df <- data.frame(species = c("Wiper", "mystery fish"), stringsAsFactors = FALSE)
  expect_warning(
    res <- standardize_species(df, custom_codes = c("Wiper" = "WPR")),
    regexp = NULL
  )
  expect_equal(res$species_code[1], "WPR")
  expect_true(is.na(res$species_code[2]))
})

test_that("SPSZ-30: custom_codes errors on unnamed vector", {
  df <- data.frame(species = "Wiper", stringsAsFactors = FALSE)
  expect_error(
    standardize_species(df, custom_codes = c("WPR")),
    class = "rlang_error"
  )
})

test_that("SPSZ-31a: custom_codes multi-entry resolves all species", {
  df <- data.frame(species = c("walleye", "Wiper", "Crappie"), stringsAsFactors = FALSE)
  res <- suppressWarnings(
    standardize_species(df, custom_codes = c("Wiper" = "WPR", "Crappie" = "CRP-POOL"))
  )
  expect_equal(res$species_code[1], "WAE")
  expect_equal(res$species_code[2], "WPR")
  expect_equal(res$species_code[3], "CRP-POOL")
})

test_that("SPSZ-31b: custom_codes multi-entry resolves regardless of order", {
  df <- data.frame(species = c("Wiper", "Crappie"), stringsAsFactors = FALSE)
  res1 <- suppressWarnings(
    standardize_species(df, custom_codes = c("Wiper" = "WPR", "Crappie" = "CRP-POOL"))
  )
  res2 <- suppressWarnings(
    standardize_species(df, custom_codes = c("Crappie" = "CRP-POOL", "Wiper" = "WPR"))
  )
  expect_equal(res1$species_code, c("WPR", "CRP-POOL"))
  expect_equal(res2$species_code, c("WPR", "CRP-POOL"))
})

test_that("SPSZ-31: freshwater drum resolves to FRD via AFS table", {
  df <- data.frame(
    species = c("Freshwater Drum", "grunter", "FRD"),
    stringsAsFactors = FALSE
  )
  res <- standardize_species(df)
  expect_equal(res$species_code, c("FRD", "FRD", "FRD"))
})

# Atlantic-slope species and group labels (#721) ------------------------------

test_that("SPSZ-40: blue catfish, American and hickory shad are in the table", {
  df <- data.frame(species = c("Blue Catfish", "blue cat", "American Shad",
                               "white shad", "Hickory Shad", "hickory"))
  res <- standardize_species(df)
  expect_equal(res$species_code, c("BCF", "BCF", "AMS", "AMS", "HSD", "HSD"))
  # channel catfish is still its own species
  expect_equal(standardize_species(data.frame(species = "Channel Catfish"))$species_code, "CCF")
})

test_that("SPSZ-41: group labels are not silently assigned to one species", {
  # Mapping "shad" to gizzard shad or "sunfish" to bluegill moves one
  # species' catch into another's total with no warning. They must come back
  # NA and warn, so the user decides with custom_codes.
  groups <- c("shad", "sunfish", "bream", "perch", "salmon", "pike",
              "papermouth", "chub", "shiner", "sturgeon", "blue channel")
  expect_warning(
    res <- standardize_species(data.frame(species = groups)),
    class = "creel_warning_species_unmatched"
  )
  expect_true(all(is.na(res$species_code)))
})

test_that("SPSZ-42: a group label can be pooled via custom_codes", {
  res <- standardize_species(
    data.frame(species = c("Sunfish", "Bluegill")),
    custom_codes = c("sunfish" = "SUN-POOL")
  )
  expect_equal(res$species_code, c("SUN-POOL", "BLG"))
})

test_that("SPSZ-43: every code and common name in the table is unique to one species", {
  lkp <- tidycreel:::.afs_lookup
  dup_codes <- lkp$afs_code[duplicated(lkp$afs_code)]
  expect_length(dup_codes, 0L)
  aliases <- unlist(strsplit(lkp$aliases, ";"))
  dup_alias <- unique(trimws(tolower(aliases[duplicated(trimws(tolower(aliases)))])))
  # An alias on two rows silently resolves to whichever comes first.
  expect_length(dup_alias, 0L)
  expect_false(anyDuplicated(tolower(lkp$common_name)) > 0L)
})

# GH #726: names that belong to another taxon must not land in a parent or
# look-alike species' total.

test_that("SPSZ-44: hybrids get their own codes, not their parent species'", {
  # Saugeye (walleye x sauger) and tiger muskie (muskellunge x northern pike)
  # are stocked and reported separately; folding them into WAE or MUE
  # inflated the parent's total and erased the hybrid's.
  res <- standardize_species(data.frame(
    species = c("Saugeye", "tiger muskie", "Tiger Musky", "Tiger Muskellunge", "walleye", "muskie")
  ))
  expect_equal(res$species_code, c("SGE", "TIM", "TIM", "TIM", "WAE", "MUE"))
})

test_that("SPSZ-45: a bare 'hybrid' is a group label, not hybrid striped bass", {
  # It may be a saugeye, a tiger muskie, a wiper ...
  expect_warning(
    res <- standardize_species(data.frame(species = c("hybrid", "sunshine bass"))),
    class = "creel_warning_species_unmatched"
  )
  expect_equal(res$species_code, c(NA, "HYB"))
})

test_that("SPSZ-46: names shared with species outside the table come back NA", {
  # specks / speckled trout: black crappie, brook trout or spotted seatrout;
  # pike-perch: usually zander, a different Sander species.
  amb <- c("specks", "speckled trout", "pike-perch")
  expect_warning(
    res <- standardize_species(data.frame(species = amb)),
    class = "creel_warning_species_unmatched"
  )
  expect_true(all(is.na(res$species_code)))
  # The species themselves still match by name.
  res <- standardize_species(data.frame(species = c("black crappie", "brook trout", "walleye")))
  expect_equal(res$species_code, c("BPS", "BKT", "WAE"))
})

test_that("SPSZ-47: chinook has one code, and the bird is gone", {
  res <- standardize_species(data.frame(species = c("chinook", "king salmon", "Chinook Salmon", "CHS")))
  expect_equal(res$species_code, rep("CHS", 4))
  # CHN and CAS are no longer codes of the table: passed through as unmatched.
  expect_warning(
    res <- standardize_species(data.frame(species = c("CHN", "CAS", "caspian tern", "tern"))),
    class = "creel_warning_species_unmatched"
  )
  expect_true(all(is.na(res$species_code)))
  # A project that used them maps them itself.
  res <- standardize_species(data.frame(species = "CHN"), custom_codes = c(CHN = "CHN"))
  expect_equal(res$species_code, "CHN")
})

# Aliases that name other species, and group codes (#736) --------------------

test_that("SPSZ-48: aliases that also name another species come back NA (#736)", {
  # Each of these was mapped to one table species, but names another one too:
  # rockfish (Sebastes), sheepshead (marine), tullibee (cisco), silver perch
  # (a marine drum); and bare drum, whitefish, spotted, bass name several.
  # Mapping them moved one species' catch into another's total, unwarned.
  amb <- c("rockfish", "sheepshead", "tullibee", "silver perch",
           "drum", "whitefish", "spotted", "bass", "BAS")
  expect_warning(
    res <- standardize_species(data.frame(species = amb)),
    class = "creel_warning_species_unmatched"
  )
  expect_true(all(is.na(res$species_code)))
  # The species they were mapped to still match by name.
  res <- standardize_species(data.frame(species = c(
    "striped bass", "striper", "freshwater drum", "lake whitefish",
    "white perch", "spotted bass", "kentucky bass"
  )))
  expect_equal(res$species_code, c("STB", "STB", "FRD", "LAT", "WPR", "SPB", "SPB"))
  # A project that means the freshwater species maps the name itself.
  res <- standardize_species(data.frame(species = "Sheepshead"), custom_codes = c(sheepshead = "FRD"))
  expect_equal(res$species_code, "FRD")
})

test_that("SPSZ-49: the two buffalo species are not pooled into the group code (#736)", {
  res <- standardize_species(data.frame(species = c(
    "Bigmouth Buffalo", "smallmouth buffalo", "buffalo", "BIB", "SAB", "BUF"
  )))
  expect_equal(res$species_code, c("BIB", "SAB", "BUF", "BIB", "SAB", "BUF"))
})

test_that("SPSZ-50: pacific salmon is a group code; the genus is not (#736)", {
  res <- standardize_species(data.frame(species = c(
    "pacific salmon", "PAC", "chinook salmon", "coho salmon", "sockeye salmon"
  )))
  expect_equal(res$species_code, c("PAC", "PAC", "CHS", "COH", "SOC"))
  # "oncorhynchus" was an alias of PAC; the genus also holds rainbow and
  # cutthroat trout, so it filed trout catch under Pacific salmon.
  expect_warning(
    res <- standardize_species(data.frame(species = c("Oncorhynchus", "pink salmon"))),
    class = "creel_warning_species_unmatched"
  )
  expect_true(all(is.na(res$species_code)))
})
