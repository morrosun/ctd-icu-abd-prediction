# =====================================================================
# 06_clinical_utility.R  临床效用分析
# (1) 阈值性能表 (Sens/Spec/PPV/NPV/LR+/LR-)
# (2) 决策曲线分析 DCA（手写实现，rmda 不兼容 R4.6）
# (3) 与"现行经验性抗生素策略"的对比：可避免的不必要暴露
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
dev <- readRDS("data/dev.rds"); ext <- readRDS("data/ext.rds")

# ---------------------------------------------------------------------
# 1. 阈值性能
# ---------------------------------------------------------------------
thr_tab <- function(p, y, thrs, label) {
  out <- do.call(rbind, lapply(thrs, function(t) {
    pred <- as.integer(p >= t)
    tp <- sum(pred==1 & y==1); fp <- sum(pred==1 & y==0)
    fn <- sum(pred==0 & y==1); tn <- sum(pred==0 & y==0)
    sens <- tp/(tp+fn); spec <- tn/(tn+fp)
    data.frame(set=label, threshold=t,
               n_flag_pos = tp+fp, pct_flag_pos = round(100*(tp+fp)/length(y),1),
               Sens=round(100*sens,1), Spec=round(100*spec,1),
               PPV=round(100*tp/max(tp+fp,1),1), NPV=round(100*tn/max(tn+fn,1),1),
               LR_pos=round(sens/max(1-spec,1e-9),2), LR_neg=round((1-sens)/max(spec,1e-9),2),
               missed_infection = fn)
  }))
  out
}
thrs <- seq(0.2, 0.9, by = 0.05)
t_dev <- thr_tab(vo$p_dev, vo$y_dev, thrs, "MIMIC-IV")
p_ext_rc <- plogis(vo$lp_rc)      # 截距重校准后的概率
t_ext <- thr_tab(p_ext_rc, vo$y_ext, thrs, "eICU (recalibrated)")
tt <- rbind(t_dev, t_ext)
write.csv(tt, "out/06_阈值性能表.csv", row.names = FALSE)
cat("===== 阈值性能（MIMIC）=====\n"); print(t_dev, row.names = FALSE)
cat("\n===== 阈值性能（eICU, 截距重校准）=====\n"); print(t_ext, row.names = FALSE)

# 最优阈值（Youden）
r_dev <- roc(vo$y_dev, vo$p_dev, quiet=TRUE)
best <- coords(r_dev, "best", best.method="youden",
               ret=c("threshold","sensitivity","specificity","ppv","npv"))
cat("\nMIMIC Youden 最优阈值:\n"); print(round(as.data.frame(best),3))

# ---------------------------------------------------------------------
# 2. 决策曲线分析（手写）
# ---------------------------------------------------------------------
dca <- function(p, y, pt = seq(0.05, 0.95, by = 0.01)) {
  N <- length(y); prev <- mean(y)
  nb_model <- sapply(pt, function(t) {
    tp <- sum(p >= t & y == 1); fp <- sum(p >= t & y == 0)
    tp/N - (fp/N) * (t/(1-t))
  })
  nb_all <- sapply(pt, function(t) prev - (1-prev) * (t/(1-t)))
  data.frame(threshold = pt, NB_model = nb_model, NB_treat_all = nb_all, NB_treat_none = 0)
}
d_dev <- dca(vo$p_dev, vo$y_dev); d_dev$set <- "MIMIC-IV"
d_ext <- dca(p_ext_rc,  vo$y_ext); d_ext$set <- "eICU (recalibrated)"
dd <- rbind(d_dev, d_ext)
write.csv(dd, "out/06_决策曲线数据.csv", row.names = FALSE)

show <- c(0.20,0.30,0.40,0.50,0.60,0.70)
cat("\n===== 决策曲线净获益（关键阈值）=====\n")
for (s in unique(dd$set)) {
  sub <- dd[dd$set==s & round(dd$threshold,2) %in% show, ]
  cat(sprintf("\n[%s]\n", s))
  print(data.frame(threshold=round(sub$threshold,2),
                   model_NB=round(sub$NB_model,4),
                   treat_all=round(sub$NB_treat_all,4),
                   treat_none=0,
                   model_advantage=round(sub$NB_model - pmax(sub$NB_treat_all,0),4)), row.names=FALSE)
}

# ---------------------------------------------------------------------
# 3. 与现行经验性抗生素策略的直接对比
# !! INTERNAL REFERENCE ONLY - NOT USED IN THE MANUSCRIPT !!
# The primary label inf_conf contains an antibiotic component (abx_early);
# comparing net benefit against actual prescribing under this label is
# circular. The manuscript instead uses the antibiotic-independent
# culture-positive reference in 06b_strategy_unbiased.R / 12_culture_dca.R.
# This table is retained solely for audit traceability.
# ---------------------------------------------------------------------
cat("\n\n===== 现行策略 vs 模型辅助策略 (INTERNAL ONLY) =====\n")
cmp_strategy <- function(y, p, abx, thr, label) {
  # 现行：实际给药情况
  cur_treat <- sum(abx == 1)
  cur_unnec <- sum(abx == 1 & y == 0)
  cur_miss  <- sum(abx == 0 & y == 1)
  # 模型：p>=thr 才给药
  mod_treat <- sum(p >= thr)
  mod_unnec <- sum(p >= thr & y == 0)
  mod_miss  <- sum(p <  thr & y == 1)
  data.frame(set = label, threshold = thr, N = length(y), n_infection = sum(y),
             cur_treated = cur_treat, cur_pct = round(100*cur_treat/length(y),1),
             cur_unnecessary = cur_unnec, cur_missed = cur_miss,
             model_treated = mod_treat, model_pct = round(100*mod_treat/length(y),1),
             model_unnecessary = mod_unnec, model_missed = mod_miss,
             abx_spared = cur_unnec - mod_unnec,
             extra_missed = mod_miss - cur_miss)
}
st <- data.frame()
for (t in c(0.30, 0.40, 0.50)) {
  st <- rbind(st, cmp_strategy(vo$y_dev, vo$p_dev, dev$abx_early, t, "MIMIC-IV"))
  st <- rbind(st, cmp_strategy(vo$y_ext, p_ext_rc, ext$abx_early, t, "eICU (recal.)"))
}
st <- st[order(st$set, st$threshold), ]
write.csv(st, "out/06_策略对比.csv", row.names = FALSE)
print(st, row.names = FALSE)

# 低风险"安全排除"阈值：以 NPV>=90% 为目标
cat("\n===== 低风险排除阈值（目标 NPV >= 90%）=====\n")
for (s in unique(tt$set)) {
  sub <- tt[tt$set==s, ]
  ok <- sub[sub$NPV >= 90, ]
  if (nrow(ok) == 0) { cat(sprintf("[%s] 无阈值达到 NPV>=90%%（最高 %.1f%% @ thr=%.2f）\n",
                                   s, max(sub$NPV), sub$threshold[which.max(sub$NPV)])); next }
  b <- ok[which.max(ok$threshold), ]
  cat(sprintf("[%s] thr=%.2f: NPV=%.1f%%, 可判为低风险者 %.1f%%, 漏诊感染 %d 例\n",
              s, b$threshold, b$NPV, 100 - b$pct_flag_pos, b$missed_infection))
}
cat("\n完成。\n")
