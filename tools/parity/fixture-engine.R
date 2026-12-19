# Prints, as JSON on standard output, the engine data (see tools/engine-json.R)
# of the parity fixture in tools/parity/fixture. Called by parity.mjs; run
# from the repository root.
Sys.setenv(TZ = "UTC")
suppressMessages({
  if (file.exists("DESCRIPTION") && requireNamespace("pkgload", quietly = TRUE)) {
    pkgload::load_all(".", quiet = TRUE, export_all = FALSE)
  } else {
    library(sim.data)
  }
})
source(file.path("tools", "engine-json.R"))
wfs <- ds_workflows(file.path("tools", "parity", "fixture"))
cat(jsonlite::toJSON(engine_json(wfs), auto_unbox = TRUE, null = "null", na = "null", digits = NA))
