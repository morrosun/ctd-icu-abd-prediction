# =====================================================================
# 04_model_dev.R  主判别模型开发（MIMIC-IV, n=617）
# 结局: inf_conf (1=感染相关急性脑功能障碍, 0=非感染相关)
# 流程: MICE 插补 -> LASSO 筛选 -> 简约 Logistic -> Bootstrap 乐观度校正
# 输出: out/04_*.csv, data/model_objs.rds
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
set.seed(20260807)
suppressPackageStartupMessages({
  library(mice); library(glmnet); library(pROC); library(dplyr)
})

dev <- readRDS("data/dev.rds")
pv  <- readRDS("data/predictors.rds")
cat(sprintf("开发集 n=%d, 事件=%d (%.1f%%), 候选变量=%d\n",
            nrow(dev), sum(dev$inf_conf), 100*mean(dev$inf_conf), length(pv)))

# ---------------------------------------------------------------------
# 1. 多重插补（MICE, m=5, pmm）—— 插补模型纳入结局，符合 White et al. 建议
# ---------------------------------------------------------------------
# 派生二分类由连续变量算得，不直接插补，插补后重算（避免逻辑不一致）
derived_bin <- c("fever38", "hypotherm", "leukocytosis", "leukopenia")
base_v  <- setdiff(pv, derived_bin)
imp_df  <- dev[, c("inf_conf", base_v)]

meth <- make.method(imp_df)
truly_bin <- names(imp_df)[sapply(imp_df, function(x) length(unique(na.omit(x))) <= 2)]
meth[] <- "pmm"
meth[intersect(truly_bin, names(meth))] <- ""   # 这些变量无缺失
meth["inf_conf"] <- ""
meth[names(meth) %in% base_v & colSums(is.na(imp_df))[names(meth)] == 0] <- ""

pred_mat <- make.predictorMatrix(imp_df)

M <- 5
cat("\n--- MICE 插补中 (m=5) ---\n")
cat(sprintf("需插补变量: %s\n", paste(names(meth)[meth != ""], collapse = ", ")))
imp <- mice(imp_df, m = M, method = meth, predictorMatrix = pred_mat,
            maxit = 10, printFlag = FALSE, seed = 20260807)

redo_derived <- function(d) {
  d$fever38      <- as.integer(d$temperature_max >= 38.0)
  d$hypotherm    <- as.integer(d$temperature_min <  36.0)
  d$leukocytosis <- as.integer(d$wbc_max >= 12)
  d$leukopenia   <- as.integer(d$wbc_min <  4)
  d
}
imp_list <- lapply(1:M, function(i) redo_derived(complete(imp, i)))
cat(sprintf("插补完成，剩余缺失: %d\n", sum(sapply(imp_list, function(d) sum(is.na(d))))))
saveRDS(imp, "data/imp_dev.rds"); saveRDS(imp_list, "data/imp_list_dev.rds")

# ---------------------------------------------------------------------
# 2. LASSO 变量筛选（在每个插补集上做，统计入选频次 = 稳定性选择）
# ---------------------------------------------------------------------
sel_count <- setNames(rep(0, length(pv)), pv)
lam_used  <- numeric(M)
for (i in 1:M) {
  d <- imp_list[[i]]
  X <- scale(as.matrix(d[, pv])); y <- d$inf_conf
  cvfit <- cv.glmnet(X, y, family = "binomial", alpha = 1,
                     nfolds = 10, type.measure = "deviance")
  lam_used[i] <- cvfit$lambda.1se
  cf <- as.matrix(coef(cvfit, s = "lambda.1se"))
  s  <- setdiff(rownames(cf)[cf[, 1] != 0], "(Intercept)")
  sel_count[s] <- sel_count[s] + 1
}
stab <- data.frame(variable = pv, n_selected = as.integer(sel_count),
                   freq = round(sel_count / M, 2))
stab <- stab[order(-stab$n_selected, stab$variable), ]
write.csv(stab, "out/04_LASSO稳定性选择.csv", row.names = FALSE)
cat("\n===== LASSO 稳定性选择（5 个插补集中入选次数）=====\n")
print(stab[stab$n_selected > 0, ], row.names = FALSE)

# 入选阈值：≥3/5 个插补集
sel_vars <- stab$variable[stab$n_selected >= 3]
cat(sprintf("\n最终纳入变量 (>=3/5): %d 个\n  %s\n",
            length(sel_vars), paste(sel_vars, collapse = ", ")))
cat(sprintf("EPV = %.1f\n", min(table(dev$inf_conf)) / length(sel_vars)))

# ---------------------------------------------------------------------
# 3. 简约 Logistic 模型（Rubin 规则合并 5 个插补集）
# ---------------------------------------------------------------------
fml <- reformulate(sel_vars, response = "inf_conf")
fit_list <- lapply(imp_list, function(d) glm(fml, data = d, family = binomial))
pooled <- summary(pool(fit_list), conf.int = TRUE)
coef_tab <- data.frame(
  variable = as.character(pooled$term),
  beta     = round(pooled$estimate, 4),
  se       = round(pooled$std.error, 4),
  OR       = round(exp(pooled$estimate), 3),
  OR_L95   = round(exp(pooled$`2.5 %`), 3),
  OR_U95   = round(exp(pooled$`97.5 %`), 3),
  P        = signif(pooled$p.value, 3)
)
write.csv(coef_tab, "out/04_主模型系数.csv", row.names = FALSE)
cat("\n===== 主模型（多重插补合并后）=====\n")
print(coef_tab, row.names = FALSE)

# 保存合并后的系数向量，供外部验证使用
# 保存合并后的系数向量，供外部验证使用（Rubin 规则点估计 = 各插补集系数均值；
# 与 05_external_val.R / 13_revision_calib_reduced.R 的 pool() 口径一致）
beta_pooled <- setNames(pooled$estimate, as.character(pooled$term))

# ---------------------------------------------------------------------
# 4. 表观性能 + Bootstrap 乐观度校正（每个插补集 200 次，共 1000 次）
#    整个流程（含 LASSO 重选）放进 bootstrap，保证诚实
# ---------------------------------------------------------------------
run_pipeline <- function(train, vars_all) {
  X <- scale(as.matrix(train[, vars_all])); y <- train$inf_conf
  cvfit <- cv.glmnet(X, y, family = "binomial", alpha = 1, nfolds = 10)
  cf <- as.matrix(coef(cvfit, s = "lambda.1se"))
  s <- setdiff(rownames(cf)[cf[, 1] != 0], "(Intercept)")
  if (length(s) < 2) {
    cf <- as.matrix(coef(cvfit, s = "lambda.min"))
    s <- setdiff(rownames(cf)[cf[, 1] != 0], "(Intercept)")
  }
  if (length(s) < 2) s <- c("wbc_max", "log_nlr")
  glm(reformulate(s, response = "inf_conf"), data = train, family = binomial)
}

B <- 200
opt_auc <- c(); opt_slope <- c(); app_auc_all <- c()
cat("\n--- Bootstrap 内部验证 (5 x 200) ---\n")
for (i in 1:M) {
  d <- imp_list[[i]]
  fit_app <- glm(fml, data = d, family = binomial)
  p_app   <- predict(fit_app, type = "response")
  auc_app <- as.numeric(auc(roc(d$inf_conf, p_app, quiet = TRUE)))
  app_auc_all <- c(app_auc_all, auc_app)
  for (b in 1:B) {
    idx <- sample(nrow(d), replace = TRUE)
    tb  <- d[idx, ]
    fb  <- try(run_pipeline(tb, pv), silent = TRUE)
    if (inherits(fb, "try-error")) next
    pb_boot <- predict(fb, newdata = tb,  type = "link")
    pb_orig <- predict(fb, newdata = d,   type = "link")
    a_boot <- as.numeric(auc(roc(tb$inf_conf, pb_boot, quiet = TRUE)))
    a_orig <- as.numeric(auc(roc(d$inf_conf,  pb_orig, quiet = TRUE)))
    opt_auc <- c(opt_auc, a_boot - a_orig)
    s_boot <- coef(glm(tb$inf_conf ~ pb_boot, family = binomial))[2]
    s_orig <- coef(glm(d$inf_conf  ~ pb_orig, family = binomial))[2]
    opt_slope <- c(opt_slope, s_boot - s_orig)
  }
  cat(sprintf("  插补集 %d: 表观 AUC = %.3f\n", i, auc_app))
}
auc_apparent <- mean(app_auc_all)
auc_corrected <- auc_apparent - mean(opt_auc, na.rm = TRUE)
slope_corrected <- 1 - mean(opt_slope, na.rm = TRUE)

cat(sprintf("\n表观 AUC          = %.3f\n", auc_apparent))
cat(sprintf("乐观度            = %.3f\n", mean(opt_auc, na.rm = TRUE)))
cat(sprintf("乐观度校正 AUC    = %.3f\n", auc_corrected))
cat(sprintf("校正后校准斜率    = %.3f\n", slope_corrected))

# ---------------------------------------------------------------------
# 5. 与既有评分对比（同一批插补集，MIMIC 内部）
# ---------------------------------------------------------------------
cmp <- data.frame()
d1 <- imp_list[[1]]
d1$sofa   <- dev$sofa; d1$sapsii <- dev$sapsii
d1$apsiii <- dev$apsiii; d1$oasis <- dev$oasis
d1$lactate_max_raw <- dev$lactate_max
d1$wbc_only <- d1$wbc_max
fit_main <- glm(fml, data = d1, family = binomial)
d1$lp_main <- predict(fit_main, type = "link")

for (v in c("lp_main", "sofa", "sapsii", "apsiii", "oasis", "wbc_only", "log_nlr", "temperature_max")) {
  ok <- !is.na(d1[[v]])
  r <- roc(d1$inf_conf[ok], d1[[v]][ok], quiet = TRUE)
  ci <- ci.auc(r)
  cmp <- rbind(cmp, data.frame(predictor = v, n = sum(ok),
                               AUC = round(as.numeric(auc(r)), 3),
                               L95 = round(ci[1], 3), U95 = round(ci[3], 3)))
}
# DeLong 检验：主模型 vs 各评分
d_main <- roc(d1$inf_conf, d1$lp_main, quiet = TRUE)
cmp$P_vs_model <- NA
for (k in 2:nrow(cmp)) {
  v <- cmp$predictor[k]; ok <- !is.na(d1[[v]])
  rr <- roc(d1$inf_conf[ok], d1[[v]][ok], quiet = TRUE)
  rm2 <- roc(d1$inf_conf[ok], d1$lp_main[ok], quiet = TRUE)
  cmp$P_vs_model[k] <- signif(roc.test(rm2, rr, method = "delong")$p.value, 3)
}
write.csv(cmp, "out/04_模型vs既有评分.csv", row.names = FALSE)
cat("\n===== 判别力对比（MIMIC 内部）=====\n"); print(cmp, row.names = FALSE)

perf <- data.frame(metric = c("AUC_apparent", "optimism", "AUC_corrected", "calib_slope_corrected"),
                   value  = round(c(auc_apparent, mean(opt_auc, na.rm=TRUE),
                                    auc_corrected, slope_corrected), 4))
write.csv(perf, "out/04_内部验证性能.csv", row.names = FALSE)

saveRDS(list(sel_vars = sel_vars, fml = fml, beta_pooled = beta_pooled,
             imp_list = imp_list, perf = perf, stab = stab),
        "data/model_objs.rds")
cat("\n完成。\n")
