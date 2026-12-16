# =====================================================================
# 08_secondary.R
# 次要分析 1: 90 天死亡预后（MIMIC-IV）
# 次要分析 2: SLE 亚组在主模型中的表现（n=112）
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
suppressPackageStartupMessages({library(mice); library(pROC); library(dplyr); library(glmnet)})

vo  <- readRDS("data/val_objs.rds")
mo  <- readRDS("data/model_objs.rds")
dev <- readRDS("data/dev.rds")
imp_list <- mo$imp_list

# ---------------------------------------------------------------------
# 1. 90 天死亡预后（Logistic，未建模变量多为预后因子）
# ---------------------------------------------------------------------
mort_vars <- c("inf_conf", "age", "female", "is_sle", "is_ra", "is_vasculitis",
               "renal_disease", "malignant_cancer", "liver_disease",
               "sofa", "vaso_24h", "mv_invasive_24h", "rrt_24h",
               "gcs_min", "log_nlr")
# imp_list 行序与 dev 一致，把结局/协变量从原始数据贴回
imp_list_full <- lapply(imp_list, function(d) {
  d$is_sle      <- dev$is_sle      # 主模型已剔除，此处仅作预后模型协变量
  d$death_90d   <- dev$death_90d
  d$death_hosp  <- dev$death_hosp
  d$death_28d   <- dev$death_28d
  d$sofa        <- dev$sofa
  d$vaso_24h    <- dev$vaso_24h
  d$mv_invasive_24h <- dev$mv_invasive_24h
  d$rrt_24h     <- dev$rrt_24h
  d$gcs_min     <- dev$gcs_min
  d$icu_los     <- dev$icu_los
  d
})
fit_mort_list <- lapply(imp_list_full, function(d) {
  glm(reformulate(mort_vars, response = "death_90d"), data = d, family = binomial)
})
pool_mort <- summary(pool(fit_mort_list), conf.int = TRUE)
cm <- data.frame(
  variable = as.character(pool_mort$term),
  OR = round(exp(pool_mort$estimate), 3),
  L95 = round(exp(pool_mort$`2.5 %`), 3),
  U95 = round(exp(pool_mort$`97.5 %`), 3),
  P = signif(pool_mort$p.value, 3)
)
write.csv(cm, "out/08_90天死亡_感染表型_OR.csv", row.names = FALSE)
cat("===== 90 天死亡预后：感染表型的独立效应 =====\n")
print(cm, row.names = FALSE)

# 仅感染表型的 OR 文本
infect_row <- cm[cm$variable == "inf_conf", ]
cat(sprintf("\ninf_conf: OR = %.2f (%.2f\u2013%.2f), P = %.3g\n",
            infect_row$OR, infect_row$L95, infect_row$U95, infect_row$P))

# 表观 AUC
p_mort <- rowMeans(sapply(fit_mort_list, function(f) predict(f, type = "response")))
r_mort <- roc(dev$death_90d, p_mort, quiet = TRUE)
cat(sprintf("\n90 天死亡模型表观 AUC = %.3f (%.3f\u2013%.3f)\n",
            as.numeric(auc(r_mort)), ci.auc(r_mort)[1], ci.auc(r_mort)[3]))

# 感染组 vs 非感染组的 90 天死亡率
cat(sprintf("感染组 90 天死亡率 %.1f%%  vs  非感染组 %.1f%%\n",
            100*mean(dev$death_90d[dev$inf_conf==1]),
            100*mean(dev$death_90d[dev$inf_conf==0])))

# ---------------------------------------------------------------------
# 2. SLE 亚组分析（n=112）
# ---------------------------------------------------------------------
sle <- dev[dev$is_sle == 1, ]
non_sle <- dev[dev$is_sle == 0, ]
cat(sprintf("\n===== SLE 亚组 (n=%d) vs 非 SLE CTD (n=%d) =====\n", nrow(sle), nrow(non_sle)))
cat(sprintf("SLE 感染率 inf_conf = %.1f%%  vs  非SLE = %.1f%%\n",
            100*mean(sle$inf_conf), 100*mean(non_sle$inf_conf)))
cat(sprintf("SLE 90 天死亡率 = %.1f%%  vs  非SLE = %.1f%%\n",
            100*mean(sle$death_90d), 100*mean(non_sle$death_90d)))
cat(sprintf("SLE 院内死亡率 = %.1f%%  vs  非SLE = %.1f%%\n",
            100*mean(sle$death_hosp), 100*mean(non_sle$death_hosp)))

# 主模型在各病种子群中的表观 AUC
# 用插补集平均后的线性预测子（vo$lp_dev，行序与 dev 一致），避免完整病例偏倚
sel_vars <- mo$sel_vars; fml <- mo$fml
lp_all <- vo$lp_dev
sub_tab <- data.frame()
auc_sub <- function(idx, title) {
  if (sum(idx) < 30 || length(unique(dev$inf_conf[idx])) < 2) return(NULL)
  r <- roc(dev$inf_conf[idx], lp_all[idx], quiet = TRUE); ci <- ci.auc(r)
  cat(sprintf("%-16s n=%3d  AUC = %.3f (%.3f\u2013%.3f)  事件率 %.1f%%\n",
              title, sum(idx), as.numeric(auc(r)), ci[1], ci[3],
              100*mean(dev$inf_conf[idx])))
  data.frame(subgroup = title, n = sum(idx), events = sum(dev$inf_conf[idx]),
             event_rate = round(100*mean(dev$inf_conf[idx]),1),
             AUC = round(as.numeric(auc(r)),3),
             L95 = round(ci[1],3), U95 = round(ci[3],3))
}
cat("\n===== 主模型的亚组判别力（MIMIC）=====\n")
sub_tab <- rbind(sub_tab,
  auc_sub(rep(TRUE, nrow(dev)),       "全队列"),
  auc_sub(dev$is_sle == 1,            "SLE"),
  auc_sub(dev$is_sle == 0,            "非 SLE CTD"),
  auc_sub(dev$is_cns_ctd == 1,        "CNS-CTD 核心"),
  auc_sub(dev$is_ra == 1,             "类风湿关节炎"),
  auc_sub(dev$is_vasculitis == 1,     "血管炎"),
  auc_sub(dev$age >= 65,              "年龄>=65"),
  auc_sub(dev$age <  65,              "年龄<65"),
  auc_sub(dev$female == 1,            "女性"),
  auc_sub(dev$female == 0,            "男性"),
  auc_sub(dev$gcs_min <= 8,           "GCS<=8"),
  auc_sub(dev$gcs_min >  8,           "GCS>8"))
write.csv(sub_tab, "out/08_亚组判别力.csv", row.names = FALSE)

# 探索性：SLE 亚组内主模型风险分层
if (nrow(sle) >= 80) {
  cat("\n===== SLE 亚组主模型风险分层（行%）=====\n")
  g <- cut(plogis(lp_all[dev$is_sle == 1]), c(0, 0.4, 0.6, 1),
           labels = c("低(<0.40)", "中(0.40-0.60)", "高(>=0.60)"))
  tb <- table(g, dev$inf_conf[dev$is_sle == 1])
  colnames(tb) <- c("非感染", "感染")
  print(cbind(n = as.integer(rowSums(tb)), round(100*prop.table(tb, 1), 1)))
}

cat("\n完成。\n")
