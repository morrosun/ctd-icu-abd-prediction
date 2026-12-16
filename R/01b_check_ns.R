# ROOT: repository root. Adjust to your clone location,
# or use setwd(here::here()) after installing the {here} package.
# Portable repository root: derive from the script path given to Rscript.
# Works from any clone location and any current directory; no extra packages.
.SCRIPT <- sub("^--file=", "", commandArgs(FALSE)[grep("^--file=", commandArgs(FALSE))])
if (length(.SCRIPT) && file.exists(.SCRIPT)) {
  setwd(dirname(dirname(normalizePath(.SCRIPT))))   # <root>/R/script.R -> <root>
} else {
  setwd(if (dir.exists("R")) getwd() else normalizePath(".."))
}
o <- read.csv("out/Table1_baseline_by_infection.csv", check.names = FALSE)
rownames(o) <- make.unique(o[[1]])
p <- suppressWarnings(as.numeric(gsub("[<>]", "", o[, "p"])))
ns <- o[!is.na(p) & p >= 0.05, c("Non-infection-related", "Infection-related", "p")]
cat("===== 组间无统计学差异的变量 (P>=0.05) =====\n")
print(ns, quote = FALSE)
cat("\n共", nrow(ns), "项无差异\n")
