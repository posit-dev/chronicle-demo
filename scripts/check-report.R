# The checks behind check-report.sh, run in the report container after
# usage-report.R has installed chronicle.reports and its dependencies.

fail <- function(...) {
  message("FAIL: ", ...)
  quit(status = 1)
}

invisible(tryCatch(
  jsonlite::fromJSON("/reports/chronicle-usage.json"),
  error = function(e) fail("chronicle-usage.json doesn't parse: ", conditionMessage(e))
))
message("ok: chronicle-usage.json parses")

# Prints and returns the Environment values in one curated Workbench dataset.
environments <- function(dataset) {
  fs <- arrow::SubTreeFileSystem$create(
    paste0("s3://chronicle-v2/curated/v2/workbench/", dataset)
  )
  values <- arrow::open_dataset(fs) |>
    dplyr::distinct(environment) |>
    dplyr::collect()
  values <- sort(values$environment)
  message("   ", dataset, ": ", paste(values, collapse = ", "))
  values
}

expect_departments <- function(dataset) {
  missing <- setdiff(c("dept-a", "dept-b"), environments(dataset))
  if (length(missing) > 0) {
    fail(dataset, " has no rows for ", paste(missing, collapse = " or "))
  }
  message("ok: ", dataset, " has rows for dept-a and dept-b")
}

expect_departments("user_list")
if (Sys.getenv("CHECK_SESSIONS") == "true") {
  expect_departments("session_start_totals")
}
message("PASS")
