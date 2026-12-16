# =====================================================================
# 06b_strategy_unbiased.R
# 策略对比的无偏版本：
#   主标签 inf_conf 的构成中含 abx_early，直接与"实际用药"比较会循环论证。
#   故改用与抗生素给药完全独立的「微生物培养阳性」inf_cul 作为参照结局。
#   （仅 MIMIC 可行：eICU microlab 极稀疏，本队列仅 3/110）
# =====================================================================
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
suppressPackageStartupMessages({library(pROC)})
vo  <- readRDS("data/val_objs.rds")
dev <- readRDS("data/dev.rds")

cat("===== MIMIC 标签构成 =====\n")
cat(sprintf("inf_conf(主标签) = %d (%.1f%%)\n", sum(dev$inf_conf), 100*mean(dev$inf_conf)))
cat(sprintf("inf_cul (培养阳性, 与用药无关) = %d (%.1f%%)\n", sum(dev$inf_cul), 100*mean(dev$inf_cul)))
cat(sprintf("abx_early(早期经验性抗生素) = %d (%.1f%%)\n", sum(dev$abx_early), 100*mean(dev$abx_early)))
print(table(culture_pos=dev$inf_cul, early_abx=dev$abx_early))

# ---------------------------------------------------------------------
# 1. 模型对「培养阳性」的判别力（未在此结局上训练，属外推检验）
# ---------------------------------------------------------------------
r_cul <- roc(dev$inf_cul, vo$p_dev, quiet = TRUE); ci <- ci.auc(r_cul)
cat(sprintf("\n模型对培养阳性的 AUC = %.3f (%.3f-%.3f)\n",
            as.numeric(auc(r_cul)), ci[1], ci[3]))
r_abx <- roc(dev$inf_cul, as.numeric(dev$abx_early), quiet = TRUE)
cat(sprintf("现行经验性用药决策对培养阳性的 AUC = %.3f\n", as.numeric(auc(r_abx))))
cat(sprintf("DeLong P = %.3g\n", roc.test(r_cul, r_abx, method="delong")$p.value))

# ---------------------------------------------------------------------
# 2. 以培养阳性为参照的策略对比
# ---------------------------------------------------------------------
y <- dev$inf_cul; p <- vo$p_dev; abx <- dev$abx_early
cur <- data.frame(strategy = "现行：经验性抗生素（实际给药）",
                  n_treated = sum(abx==1), pct_treated = round(100*mean(abx==1),1),
                  unnecessary = sum(abx==1 & y==0),
                  missed = sum(abx==0 & y==1),
                  Sens = round(100*sum(abx==1 & y==1)/sum(y==1),1),
                  Spec = round(100*sum(abx==0 & y==0)/sum(y==0),1))
rows <- cur
for (t in c(0.40, 0.50, 0.60, 0.70)) {
  pred <- as.integer(p >= t)
  rows <- rbind(rows, data.frame(
    strategy = sprintf("模型辅助：预测概率 >= %.2f", t),
    n_treated = sum(pred==1), pct_treated = round(100*mean(pred==1),1),
    unnecessary = sum(pred==1 & y==0), missed = sum(pred==0 & y==1),
    Sens = round(100*sum(pred==1 & y==1)/sum(y==1),1),
    Spec = round(100*sum(pred==0 & y==0)/sum(y==0),1)))
}
rows$vs_current_spared <- cur$unnecessary - rows$unnecessary
rows$vs_current_extra_missed <- rows$missed - cur$missed
cat("\n===== 以「培养阳性」为参照的策略对比（MIMIC, n=617）=====\n")
print(rows, row.names = FALSE)
write.csv(rows, "out/06b_策略对比_培养阳性参照.csv", row.names = FALSE)

# ---------------------------------------------------------------------
# 3. 现行用药决策的"过度"程度分层：模型低风险却用了药的人群
# ---------------------------------------------------------------------
cat("\n===== 现行用药 vs 模型风险分层（MIMIC）=====\n")
dev$risk_grp <- cut(p, c(0, 0.4, 0.6, 1), labels = c("低风险(<0.40)","中风险(0.40-0.60)","高风险(>=0.60)"))
tb <- data.frame(
  risk_stratum = levels(dev$risk_grp),
  n       = as.integer(table(dev$risk_grp)),
  abx_pct = round(100*tapply(dev$abx_early, dev$risk_grp, mean), 1),
  culture_pos_pct = round(100*tapply(dev$inf_cul,   dev$risk_grp, mean), 1),
  inf_conf_pct = round(100*tapply(dev$inf_conf, dev$risk_grp, mean), 1),
  death_hosp_pct = round(100*tapply(dev$death_hosp, dev$risk_grp, mean), 1),
  death_90d_pct  = round(100*tapply(dev$death_90d,  dev$risk_grp, mean), 1)
)
print(tb, row.names = FALSE)
write.csv(tb, "out/06b_风险分层与用药.csv", row.names = FALSE)

lowrisk <- dev$risk_grp == "低风险(<0.40)"
cat(sprintf("\n低风险层 n=%d，其中 %d 例(%.1f%%)接受了早期经验性抗生素，",
            sum(lowrisk), sum(dev$abx_early[lowrisk]==1),
            100*mean(dev$abx_early[lowrisk]==1)))
cat(sprintf("而该层培养阳性仅 %d 例(%.1f%%)。\n",
            sum(dev$inf_cul[lowrisk]==1), 100*mean(dev$inf_cul[lowrisk]==1)))
