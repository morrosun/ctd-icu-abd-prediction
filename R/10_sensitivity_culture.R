# =====================================================================
# 10_sensitivity_culture.R
# 敏感性分析：仅以「培养阳性 (inf_cul)」为结局重新建模
# 该结局与抗生素给药完全独立，可验证主标签定义的稳健性
# MIMIC 内部：n=617，事件=127（20.6%）
# eICU 无法做此外部验证：本队列仅 3/110 培养阳性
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
suppressPackageStartupMessages({library(mice); library(glmnet); library(pROC); library(dplyr)})

dev <- readRDS("data/dev.rds")
pv  <- readRDS("data/predictors.rds")
cat(sprintf("敏感性队列 n=%d, 培养阳性事件=%d (%.1f%%), 候选变量=%d\n",
            nrow(dev), sum(dev$inf_cul), 100*mean(dev$inf_cul), length(pv)))

# 使用与主模型完全相同的插补流程
base_v  <- setdiff(pv, c("fever38", "hypotherm", "leukocytosis", "leukopenia"))
imp_df  <- dev[, c("inf_cul", base_v)]
meth <- make.method(imp_df)
meth[] <- "pmm"
truly_bin <- names(imp_df)[sapply(imp_df, function(x) length(unique(na.omit(x))) <= 2)]
meth[intersect(truly_bin, names(meth))] <- ""
meth["inf_cul"] <- ""
meth[names(meth) %in% base_v & colSums(is.na(imp_df))[names(meth)] == 0] <- ""
pred_mat <- make.predictorMatrix(imp_df)

M <- 5
cat("\n--- MICE 插补中 (m=5) ---\n")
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

# -----------------------------------------------------------------
# LASSO 稳定性选择
# -----------------------------------------------------------------
sel_count <- setNames(rep(0, length(pv)), pv)
lam_used  <- numeric(M)
for (i in 1:M) {
  d <- imp_list[[i]]
  X <- scale(as.matrix(d[, pv])); y <- d$inf_cul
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
write.csv(stab, "out/10_培养阳性_LASSO稳定性.csv", row.names = FALSE)
cat("\n===== 培养阳性结局：LASSO 稳定性选择 =====\n")
print(stab[stab$n_selected > 0, ], row.names = FALSE)

sel_vars <- stab$variable[stab$n_selected >= 3]
cat(sprintf("\n最终纳入变量 (>=3/5): %d 个\n  %s\n",
            length(sel_vars), paste(sel_vars, collapse = ", ")))
cat(sprintf("EPV（少数类 %d / 变量 %d）= %.1f\n",
            min(table(dev$inf_cul)), length(sel_vars),
            min(table(dev$inf_cul)) / length(sel_vars)))

# -----------------------------------------------------------------
# 简约 Logistic（Rubin 合并）
# -----------------------------------------------------------------
fml <- reformulate(sel_vars, response = "inf_cul")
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
write.csv(coef_tab, "out/10_培养阳性_模型系数.csv", row.names = FALSE)
cat("\n===== 培养阳性结局：模型系数 =====\n")
print(coef_tab, row.names = FALSE)

# -----------------------------------------------------------------
# 内部验证：Bootstrap 乐观度校正（5 x 200）
# -----------------------------------------------------------------
run_pipeline <- function(train, vars_all) {
  X <- scale(as.matrix(train[, vars_all])); y <- train$inf_cul
  cvfit <- cv.glmnet(X, y, family = "binomial", alpha = 1, nfolds = 10)
  cf <- as.matrix(coef(cvfit, s = "lambda.1se"))
  s <- setdiff(rownames(cf)[cf[, 1] != 0], "(Intercept)")
  if (length(s) < 2) {
    cf <- as.matrix(coef(cvfit, s = "lambda.min"))
    s <- setdiff(rownames(cf)[cf[, 1] != 0], "(Intercept)")
  }
  if (length(s) < 2) s <- c("log_nlr", "wbc_min")
  glm(reformulate(s, response = "inf_cul"), data = train, family = binomial)
}

B <- 200
opt_auc <- c(); app_auc_all <- c()
cat("\n--- Bootstrap 内部验证（培养阳性结局, 5 x 200）---\n")
for (i in 1:M) {
  d <- imp_list[[i]]
  fit_app <- glm(fml, data = d, family = binomial)
  p_app   <- predict(fit_app, type = "response")
  auc_app <- as.numeric(auc(roc(d$inf_cul, p_app, quiet = TRUE)))
  app_auc_all <- c(app_auc_all, auc_app)
  for (b in 1:B) {
    idx <- sample(nrow(d), replace = TRUE)
    tb  <- d[idx, ]
    fb  <- try(run_pipeline(tb, pv), silent = TRUE)
    if (inherits(fb, "try-error")) next
    pb_boot <- predict(fb, newdata = tb,  type = "link")
    pb_orig <- predict(fb, newdata = d,   type = "link")
    a_boot <- as.numeric(auc(roc(tb$inf_cul, pb_boot, quiet = TRUE)))
    a_orig <- as.numeric(auc(roc(d$inf_cul,  pb_orig, quiet = TRUE)))
    opt_auc <- c(opt_auc, a_boot - a_orig)
  }
  cat(sprintf("  插补集 %d: 表观 AUC = %.3f\n", i, auc_app))
}
auc_apparent <- mean(app_auc_all)
auc_corrected <- auc_apparent - mean(opt_auc, na.rm = TRUE)

perf <- data.frame(metric = c("AUC_apparent", "optimism", "AUC_corrected"),
                   value  = round(c(auc_apparent, mean(opt_auc, na.rm=TRUE),
                                    auc_corrected), 4))
write.csv(perf, "out/10_培养阳性_内部验证性能.csv", row.names = FALSE)
cat(sprintf("\n表观 AUC       = %.3f\n乐观度         = %.3f\n校正 AUC       = %.3f\n",
            auc_apparent, mean(opt_auc, na.rm=TRUE), auc_corrected))

# -----------------------------------------------------------------
# 与主模型在相同结局上的对比：
# 用主模型 10 变量系数直接对 inf_cul 打分（未重新训练）
# -----------------------------------------------------------------
mo <- readRDS("data/model_objs.rds")
main_sel <- mo$sel_vars
main_fml <- mo$fml
main_fit <- lapply(mo$imp_list, function(d) glm(main_fml, data = d, family = binomial))
main_beta <- rowMeans(sapply(main_fit, coef))

lp_main_cul <- rowMeans(sapply(imp_list, function(d) {
  X <- cbind(1, as.matrix(d[, main_sel]))
  as.numeric(X %*% main_beta)
}))
r_main <- roc(dev$inf_cul, lp_main_cul, quiet = TRUE)
r_sens <- roc(dev$inf_cul, predict(glm(fml, data = imp_list[[1]], family = binomial),
                                   newdata = imp_list[[1]], type = "response"), quiet = TRUE)
cmp <- data.frame(
  model = c("主模型系数（未重新训练）对培养阳性", "培养阳性结局重新建模"),
  AUC   = round(c(as.numeric(auc(r_main)), as.numeric(auc(r_sens))), 3),
  L95   = round(c(ci.auc(r_main)[1], ci.auc(r_sens)[1]), 3),
  U95   = round(c(ci.auc(r_main)[3], ci.auc(r_sens)[3]), 3)
)
write.csv(cmp, "out/10_培养阳性_与主模型对比.csv", row.names = FALSE)
cat("\n===== 培养阳性结局：主模型 vs 重新建模 =====\n")
print(cmp, row.names = FALSE)

# -----------------------------------------------------------------
# NOTE on AUC口径: "主模型系数（未重新训练）对培养阳性" uses the mean of the
# linear predictors across imputed datasets (LP-averaging), giving AUC 0.693.
# The main text reports 0.691 from 06b/12, which averages probabilities
# (p = plogis(LP)) across imputations before scoring. The two differ only by
# this averaging order; the manuscript consistently uses the probability-
# averaged value (0.691). This table is retained for audit traceability.
# -----------------------------------------------------------------
# 变量一致性表
# -----------------------------------------------------------------
common <- intersect(main_sel, sel_vars)
only_main <- setdiff(main_sel, sel_vars)
only_sens <- setdiff(sel_vars, main_sel)
cat("\n===== 变量集重叠 =====\n")
cat(sprintf("主模型与敏感性模型共有变量: %s\n", paste(common, collapse = ", ")))
cat(sprintf("仅主模型: %s\n", if (length(only_main)) paste(only_main, collapse = ", ") else "无"))
cat(sprintf("仅敏感性: %s\n", if (length(only_sens)) paste(only_sens, collapse = ", ") else "无"))

saveRDS(list(sel_vars = sel_vars, fml = fml, perf = perf, stab = stab),
        "data/sens_culture_objs.rds")
cat("\n完成。\n")
