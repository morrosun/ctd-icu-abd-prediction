# =====================================================================
# 14_delong_pooled_recheck.R
# Recompute Table 3 DeLong P values using the pooled linear predictor
# (Rubin-merged coefficients averaged across the five imputed datasets).
# This ensures the reported DeLong tests match the claimed "pooled LP"
# analysis rather than a single imputed dataset.
# Output: out/14_delong_pooled_recheck.csv (ASCII filename for portability)
# =====================================================================
# Portable repository root: derive from the script path given to Rscript.
.SCRIPT <- sub("^--file=", "", commandArgs(FALSE)[grep("^--file=", commandArgs(FALSE))])
if (length(.SCRIPT) && file.exists(.SCRIPT)) {
  setwd(dirname(dirname(normalizePath(.SCRIPT))))
}
suppressPackageStartupMessages({library(pROC)})

vo <- readRDS("data/val_objs.rds")
mo <- readRDS("data/model_objs.rds")
dev <- readRDS("data/dev.rds")
d1 <- mo$imp_list[[1]]

y <- vo$y_dev
lp <- vo$lp_dev

d1$sofa  <- dev$sofa
d1$sapsii <- dev$sapsii
d1$apsiii <- dev$apsiii
d1$oasis <- dev$oasis
d1$wbc_only <- d1$wbc_max
d1$lp_main <- lp

vmap <- c("lp_main", "sofa", "sapsii", "apsiii", "oasis", "wbc_only", "log_nlr", "temperature_max")
cmp <- data.frame()
for (v in vmap) {
  score <- d1[[v]]
  ok <- !is.na(score)
  r <- roc(y[ok], score[ok], quiet = TRUE)
  ci <- ci.auc(r)
  cmp <- rbind(cmp, data.frame(predictor = v, n = sum(ok),
                               AUC = round(as.numeric(auc(r)), 3),
                               L95 = round(ci[1], 3), U95 = round(ci[3], 3)))
}
cmp$P_vs_model <- NA
for (k in 2:nrow(cmp)) {
  v <- cmp$predictor[k]
  score <- d1[[v]]
  ok <- !is.na(score)
  rr <- roc(y[ok], score[ok], quiet = TRUE)
  rm2 <- roc(y[ok], lp[ok], quiet = TRUE)
  cmp$P_vs_model[k] <- signif(roc.test(rm2, rr, method = "delong")$p.value, 3)
}
write.csv(cmp, "out/14_delong_pooled_recheck.csv", row.names = FALSE)
print(cmp[, c("predictor", "AUC", "P_vs_model")], row.names = FALSE)
