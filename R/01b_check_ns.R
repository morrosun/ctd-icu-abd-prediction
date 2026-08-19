# ROOT: repository root. Adjust to your clone location,
# or use setwd(here::here()) after installing the {here} package.
setwd("D:/BaiduSyncdisk/MIMIC/ctd-icu-abd-prediction")
o <- read.csv("out/Table1_baseline_by_infection.csv", check.names = FALSE)
rownames(o) <- make.unique(o[[1]])
p <- suppressWarnings(as.numeric(gsub("[<>]", "", o[, "p"])))
ns <- o[!is.na(p) & p >= 0.05, c("Non-infection-related", "Infection-related", "p")]
cat("===== 组间无统计学差异的变量 (P>=0.05) =====\n")
print(ns, quote = FALSE)
cat("\n共", nrow(ns), "项无差异\n")
