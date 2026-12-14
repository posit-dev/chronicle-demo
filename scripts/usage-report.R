# Exports the Chronicle usage report as JSON. It needs R and read access to the
# bucket, nothing else, so it can run on a schedule on any machine.
#
#   Rscript usage-report.R [base-path] [output-file]
#
# base-path defaults to s3://chronicle-v2 and output-file to
# chronicle-usage.json. S3 credentials come from the usual AWS environment
# variables or profile. For a local S3-compatible store, also set
# AWS_ENDPOINT_URL. The chronicle.reports version comes from
# CHRONICLE_REPORTS_VERSION, 1.2.0 when unset. The script installs it, and pak,
# only when they're missing.

args <- commandArgs(trailingOnly = TRUE)
base_path <- if (length(args) >= 1) args[[1]] else "s3://chronicle-v2"
output_file <- if (length(args) >= 2) args[[2]] else "chronicle-usage.json"

version <- Sys.getenv("CHRONICLE_REPORTS_VERSION")
if (!nzchar(version)) {
  version <- "1.2.0"
}

installed <- tryCatch(
  as.character(utils::packageVersion("chronicle.reports")),
  error = function(e) ""
)
if (installed != version) {
  if (!requireNamespace("pak", quietly = TRUE)) {
    install.packages("pak")
  }
  pak::pak(sprintf("posit-dev/chronicle-reports@v%s", version), ask = FALSE)
}

tables <- chronicle.reports::chronicle_usage_data(base_path)
chronicle.reports::chronicle_usage_to_json(tables, output_file)
message("wrote ", output_file, " with chronicle.reports ", version)
