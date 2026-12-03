# standardize_species() -------------------------------------------------------

# Internal species lookup table: AFS common names, the package's own codes.
# Sources: AFS Common and Scientific Names of Fishes (8th ed.)
# Covers freshwater sport fish common in creel surveys.
.afs_lookup <- data.frame(
  afs_code = c(
    "WAE",
    "SMB",
    "LMB",
    "NOP",
    "MUE",
    "YEP",
    "BLG",
    "RBT",
    "BNT",
    "LKT",
    "CHS",
    "COH",
    "SOC",
    "ATL",
    "PAC",
    "WPR",
    "SAU",
    "FHC",
    "CCF",
    "BUF",
    "CRP",
    "GPS",
    "WCR",
    "SPB",
    "STB",
    "WHB",
    "STR",
    "HYB",
    "CRK",
    "BKT",
    "LAT",
    "GRY",
    "MWF",
    "ELP",
    "GLF",
    "BPS",
    "RSF",
    "FRD",
    "BCF",
    "AMS",
    "HSD",
    "SGE",
    "TIM",
    "BIB",
    "SAB"
  ),
  common_name = c(
    "walleye",
    "smallmouth bass",
    "largemouth bass",
    "northern pike",
    "muskellunge",
    "yellow perch",
    "bluegill",
    "rainbow trout",
    "brown trout",
    "lake trout",
    "chinook salmon",
    "coho salmon",
    "sockeye salmon",
    "atlantic salmon",
    "pacific salmon",
    "white perch",
    "sauger",
    "flathead catfish",
    "channel catfish",
    "buffalo",
    "common carp",
    "gizzard shad",
    "white crappie",
    "spotted bass",
    "striped bass",
    "white bass",
    "shovelnose sturgeon",
    "hybrid striped bass",
    "creek chub",
    "brook trout",
    "lake whitefish",
    "arctic grayling",
    "mountain whitefish",
    "emerald shiner",
    "golden shiner",
    "black crappie",
    "redear sunfish",
    "freshwater drum",
    "blue catfish",
    "american shad",
    "hickory shad",
    "saugeye",
    "tiger muskellunge",
    "bigmouth buffalo",
    "smallmouth buffalo"
  ),
  aliases = c(
    "yellow pike",
    "smallmouth;bronzeback;smb",
    "largemouth;bigmouth;lmb;green bass",
    "northern",
    "muskie;musky",
    "ring perch;lake perch",
    "blugill",
    "rainbow;steelhead;redsides;rbt",
    "brown;german brown;loch leven;bnt",
    "lakers;mackinaw;lkt",
    "king salmon;chinook;tyee",
    "silver salmon;coho",
    "red salmon;kokanee",
    "atlantic",
    "pacific salmon",
    "white perch",
    "sauger;sand pike",
    "flathead;shovelhead;mudcat",
    "channel cat",
    "buffalo",
    "carp;german carp;mirror carp",
    "gizzard;gizzard shad",
    "white crappie",
    "ky bass;kentucky bass",
    "striper;striped bass",
    "white bass;sand bass",
    "shovelnose",
    "sunshine bass;palmetto bass",
    "creek",
    "brook;squaretail;bkt",
    "lake whitefish",
    "grayling",
    "mountain whitefish;rocky mountain whitefish",
    "emerald",
    "golden shiner",
    "black crappie",
    "redear;shellcracker;stumpknocker",
    "grunter;thunder pumper",
    "blue cat;blue catfish",
    "white shad;american shad",
    "hickory;tailor shad;hickory shad",
    "saugeye",
    "tiger muskie;tiger musky",
    "bigmouth buffalo",
    "smallmouth buffalo"
  ),
  stringsAsFactors = FALSE
)

#' Standardize species names to species codes
#'
#' Maps free-text species names in a data frame to three-letter species
#' codes, appending a `species_code` column. The table's common names follow
#' the American Fisheries Society (AFS) list; the codes are the package's
#' own, since AFS standardises names, not codes.
#' Matching is case-insensitive and checks both exact common names and
#' comma-separated aliases bundled with the package.  Values that already
#' match a code in the table (case-insensitively) are passed
#' through directly.  Unmatched values are left as `NA` with a `cli` warning
#' listing the unrecognised inputs.
#'
#' @param data A data frame containing a species name column.
#' @param species_col Character scalar naming the column that holds species
#'   names.  Default `"species"`.
#' @param lookup Character scalar identifying the code system to use.
#'   Currently only `"AFS"` (default) is supported; passing any other value
#'   raises an error.
#' @param fuzzy Logical.  If `TRUE` (default), aliases (common abbreviations
#'   and alternate names) are also searched.  Set `FALSE` for strict
#'   common-name matching only.
#' @param keep_original Logical.  If `TRUE` (default), the original
#'   `species_col` column is preserved unchanged.  Set `FALSE` to drop it.
#' @param custom_codes Named character vector of project-defined codes.
#'   Names are species name strings, matched exactly but case-insensitively
#'   and ignoring surrounding spaces; values are the codes to assign.  They
#'   override the built-in table: a name listed here gets its custom code
#'   even when the table would have matched it, so a project can keep every
#'   species in its own code set (e.g. \code{c("White Perch" = "WHP")}).
#'   Useful also for hybrids, pooled entries, and species absent from the
#'   built-in table.  `NULL` (default) applies none.
#'
#' @return `data` with an additional `species_code` character column appended.
#'   Rows matched by neither `custom_codes` nor the built-in table receive
#'   `NA_character_`.
#'
#' @details
#' **Group labels are not matched**
#'
#' Names that describe a group rather than one species (\code{"shad"},
#' \code{"sunfish"}, \code{"bream"}, \code{"perch"}, \code{"salmon"},
#' \code{"pike"}, \code{"crappie"}, \code{"catfish"}, \code{"bass"}, \code{"drum"},
#' \code{"whitefish"}, \code{"spotted"}, \code{"hybrid"}) are deliberately not
#' mapped to any one species, because doing so would silently move one
#' species' catch into another's total.  They come back `NA` with a warning;
#' assign them a pooled code with `custom_codes` (e.g.
#' \code{c("Sunfish" = "SUN-POOL")}).  Likewise \code{"blue channel"} is
#' not matched, since it may mean a blue or a channel catfish, nor are
#' names shared by species outside the table: \code{"specks"} or
#' \code{"speckled trout"} (black crappie, brook trout, spotted seatrout),
#' \code{"pike-perch"} (usually zander, not walleye), \code{"rockfish"}
#' (striped bass in Chesapeake Bay, but also the Pacific \emph{Sebastes}),
#' \code{"sheepshead"} (freshwater drum, but also the marine sheepshead),
#' \code{"tullibee"} (cisco, not lake whitefish) and \code{"silver perch"}
#' (a marine drum, not white perch).
#'
#' **Two group codes are kept on purpose**
#'
#' \code{"buffalo"} (\code{"BUF"}) and \code{"pacific salmon"}
#' (\code{"PAC"}) are codes for a group, for records not taken to species.
#' They match only those names, and the genus \code{"oncorhynchus"}, which
#' also holds rainbow and cutthroat trout, is not matched. Bigmouth buffalo
#' (\code{"BIB"}) and smallmouth buffalo (\code{"SAB"}) have their own rows,
#' as do chinook, coho and sockeye salmon, so a record taken to one of those
#' species is never pooled. Pink and chum salmon are not in the table; map
#' them with `custom_codes`.
#'
#' **Hybrids are not their parents**
#'
#' Saugeye (\code{"SGE"}), tiger muskellunge (\code{"TIM"}) and hybrid
#' striped bass (\code{"HYB"}) have their own rows. Folding a hybrid into a
#' parent species would add its catch to the parent's total and leave the
#' hybrid, which agencies stock and report separately, with none.
#'
#' **Handling species not in the AFS table**
#'
#' The AFS lookup covers common freshwater sport fish but cannot anticipate
#' every project-specific entry.  Three common cases require `custom_codes`:
#' \itemize{
#'   \item **Hybrids** other than the three in the table, or a project's own
#'     code for one of them (e.g. Wiper = Striped Bass × White Bass, which the
#'     table matches only as "hybrid striped bass", "sunshine bass" or
#'     "palmetto bass") — assign a project-defined code.
#'   \item **Pooled entries** (e.g. "Crappie" when species was not recorded to
#'     species level) — use a code like \code{"CRP-POOL"} to signal the
#'     aggregated nature of the record.
#'   \item **Valid AFS species missing from the built-in table** — supply the
#'     correct code via `custom_codes` until the table is updated.
#' }
#'
#' @examples
#' interviews <- data.frame(
#'   date    = as.Date(c("2024-06-01", "2024-06-02", "2024-06-03")),
#'   species = c("walleye", "Largemouth Bass", "UNKNOWN"),
#'   kept    = c(2L, 1L, 0L)
#' )
#' standardize_species(interviews)
#'
#' # Project codes: fill entries the table cannot match (a hybrid, a pooled
#' # group) and override ones it can (white perch is WPR in the table)
#' catch <- data.frame(
#'   species = c("Walleye", "Wiper", "Crappie", "White Perch"),
#'   stringsAsFactors = FALSE
#' )
#' standardize_species(
#'   catch,
#'   custom_codes = c("Wiper" = "WIP", "Crappie" = "CRP-POOL", "White Perch" = "WHP")
#' )
#'
#' @family "Reporting & Diagnostics"
#' @export
standardize_species <- function(
  data,
  species_col = "species",
  lookup = "AFS",
  fuzzy = TRUE,
  keep_original = TRUE,
  custom_codes = NULL
) {
  if (!is.data.frame(data)) {
    creel_abort("{.arg data} must be a data frame.")
  }
  bad_col <- !is.character(species_col) || length(species_col) != 1L
  if (bad_col) {
    creel_abort("{.arg species_col} must be a single character string.")
  }
  if (!species_col %in% names(data)) {
    creel_abort(
      "Column {.field {species_col}} not found in {.arg data}."
    )
  }
  bad_lookup <- !is.character(lookup) ||
    length(lookup) != 1L ||
    toupper(lookup) != "AFS"
  if (bad_lookup) {
    creel_abort(
      "{.arg lookup} must be {.val AFS}; no other code systems are currently supported."
    )
  }
  if (!is.null(custom_codes)) {
    bad_custom <- !is.character(custom_codes) ||
      is.null(names(custom_codes)) ||
      any(is.na(names(custom_codes))) ||
      any(nchar(trimws(names(custom_codes))) == 0L)
    if (bad_custom) {
      creel_abort(c(
        "{.arg custom_codes} must be a fully-named character vector.",
        "i" = "Example: {.code c('Wiper' = 'WPR', 'Crappie' = 'CRP-POOL')}"
      ))
    }
  }

  raw <- data[[species_col]]
  codes <- .resolve_species_codes(raw, fuzzy = fuzzy)

  if (!is.null(custom_codes)) {
    codes <- .apply_custom_codes(codes, raw, custom_codes) # nolint: object_usage_linter
  }

  unmatched <- unique(raw[is.na(codes) & !is.na(raw)])
  if (length(unmatched) > 0L) {
    creel_warn(c(
      "{length(unmatched)} species value(s) could not be matched to an ",
      "AFS code and will be {.val NA}:",
      stats::setNames(
        paste0("{.val ", unmatched, "}"),
        rep("*", length(unmatched))
      )
    ),
    class = c("creel_warning_species_unmatched", "creel_warning")
    )
  }

  if (!keep_original) {
    data[[species_col]] <- NULL
  }

  data[["species_code"]] <- codes
  data
}

# ---- Internal helpers -------------------------------------------------------

# Vectorised species code resolver.
.resolve_species_codes <- function(raw, fuzzy) {
  lkp <- .afs_lookup
  lower <- tolower(trimws(raw))

  # Pass-through: looks like a known 3-letter AFS code already.
  known_codes <- toupper(lkp$afs_code)
  is_code <- toupper(raw) %in% known_codes & !is.na(raw)

  codes <- ifelse(is_code, toupper(raw), NA_character_)

  # Exact common-name match (case-insensitive).
  lkp_lower <- tolower(lkp$common_name)
  name_idx <- match(lower, lkp_lower)
  codes <- ifelse(is.na(codes) & !is.na(name_idx), lkp$afs_code[name_idx], codes)

  # Alias match (case-insensitive, semicolon-separated within each row).
  if (fuzzy) {
    codes <- .match_aliases(codes, lower, lkp)
  }

  codes
}

# Apply project-defined custom_codes. They override the built-in result for
# every row whose name they match (#722); the first entry wins on duplicates.
.apply_custom_codes <- function(codes, raw, custom_codes) {
  idx <- match(tolower(trimws(raw)), tolower(trimws(names(custom_codes))))
  hit <- !is.na(idx)
  codes[hit] <- unname(custom_codes[idx[hit]])
  codes
}

# Match remaining NAs against alias strings.
.match_aliases <- function(codes, lower, lkp) {
  still_na <- which(is.na(codes))
  if (length(still_na) == 0L) {
    return(codes)
  }

  for (i in seq_len(nrow(lkp))) {
    aliases <- strsplit(lkp$aliases[i], ";")[[1]]
    aliases <- trimws(tolower(aliases))
    hit <- lower[still_na] %in% aliases
    if (any(hit)) {
      codes[still_na[hit]] <- lkp$afs_code[i]
      still_na <- still_na[!hit]
    }
    if (length(still_na) == 0L) break
  }

  codes
}
