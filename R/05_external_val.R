# =====================================================================
# 05_external_val.R  外部验证（eICU-CRD, n=110, 44 家医院）
# 内容: 判别力 / 校准（截距重校准）/ Brier / DCA / 机器学习对比 / 敏感性分析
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
  library(mice); library(pROC); library(glmnet); library(ranger); library(xgboost)
})

dev <- readRDS("data/dev.rds"); ext <- readRDS("data/ext.rds")
pv  <- readRDS("data/predictors.rds")
mo  <- readRDS("data/model_objs.rds")
sel_vars <- mo$sel_vars; fml <- mo$fml; imp_list <- mo$imp_list
cat(sprintf("主模型变量 (%d): %s\n\n", length(sel_vars), paste(sel_vars, collapse=", ")))

# ---------------------------------------------------------------------
# 1. eICU 侧插补（验证集插补不使用结局变量，避免信息渗漏）
# ---------------------------------------------------------------------
derived_bin <- c("fever38","hypotherm","leukocytosis","leukopenia")
base_v <- setdiff(pv, derived_bin)
edf <- ext[, base_v]
meth <- make.method(edf); meth[] <- "pmm"
meth[colSums(is.na(edf)) == 0] <- ""
cat(sprintf("eICU 需插补: %s\n", paste(names(meth)[meth!=""], collapse=", ")))
eimp <- mice(edf, m = 5, method = meth, maxit = 10, printFlag = FALSE, seed = 20260807)
redo <- function(d){ d$fever38<-as.integer(d$temperature_max>=38); d$hypotherm<-as.integer(d$temperature_min<36)
                     d$leukocytosis<-as.integer(d$wbc_max>=12); d$leukopenia<-as.integer(d$wbc_min<4); d }
eimp_list <- lapply(1:5, function(i){ d <- redo(complete(eimp,i)); d$inf_conf <- ext$inf_conf; d })
cat(sprintf("eICU 插补后剩余缺失: %d\n\n", sum(sapply(eimp_list, function(d) sum(is.na(d))))))
saveRDS(eimp_list, "data/imp_list_ext.rds")

# ---------------------------------------------------------------------
# 2. 主模型外部验证（用 MIMIC 合并系数直接打分）
# ---------------------------------------------------------------------
fit_list <- lapply(imp_list, function(d) glm(fml, data = d, family = binomial))
# Rubin 规则合并系数（点估计 = 各插补集系数均值）；与 04_model_dev.R 保存的
# mo$beta_pooled 一致。用 mice::pool 显式计算以保持全流水线口径统一。
beta <- setNames(summary(mice::pool(fit_list))$estimate,
                 as.character(summary(mice::pool(fit_list))$term))
cat("主模型系数（用于外部打分）：\n"); print(round(beta, 4))

lp_of <- function(d) {
  X <- cbind(1, as.matrix(d[, sel_vars]))
  as.numeric(X %*% beta)
}
# 5 个插补集的 lp 取平均
lp_ext <- rowMeans(sapply(eimp_list, lp_of))
p_ext  <- plogis(lp_ext); y_ext <- ext$inf_conf
lp_dev <- rowMeans(sapply(imp_list, lp_of))
p_dev  <- plogis(lp_dev); y_dev <- dev$inf_conf

perf_metrics <- function(y, lp, label) {
  p <- plogis(lp)
  r <- roc(y, lp, quiet = TRUE); ci <- ci.auc(r)
  slope <- coef(glm(y ~ lp, family = binomial))[2]
  citl  <- coef(glm(y ~ offset(lp), family = binomial))[1]
  brier <- mean((p - y)^2)
  brier_null <- mean((mean(y) - y)^2)
  data.frame(set = label, n = length(y), events = sum(y),
             AUC = round(as.numeric(auc(r)),3),
             AUC_L95 = round(ci[1],3), AUC_U95 = round(ci[3],3),
             calib_slope = round(as.numeric(slope),3),
             calib_intercept = round(as.numeric(citl),3),
             Brier = round(brier,3),
             scaled_Brier = round(1 - brier/brier_null, 3))
}
res <- rbind(perf_metrics(y_dev, lp_dev, "MIMIC-IV (development, apparent)"),
             perf_metrics(y_ext, lp_ext, "eICU-CRD (external, original)"))

# 截距重校准
a_new  <- as.numeric(coef(glm(y_ext ~ offset(lp_ext), family = binomial))[1])
lp_rc  <- lp_ext + a_new
res <- rbind(res, perf_metrics(y_ext, lp_rc, "eICU-CRD (external, intercept-recalibrated)"))
# 完全重校准（截距+斜率）
rcfit  <- glm(y_ext ~ lp_ext, family = binomial)
lp_rc2 <- as.numeric(predict(rcfit))
res <- rbind(res, perf_metrics(y_ext, lp_rc2, "eICU-CRD (external, fully recalibrated)"))
cat("\n===== 主模型性能 =====\n"); print(res, row.names = FALSE)
write.csv(res, "out/05_外部验证性能.csv", row.names = FALSE)
cat(sprintf("\n重校准截距 = %.3f (eICU 感染患病率 %.1f%% vs MIMIC %.1f%%)\n",
            a_new, 100*mean(y_ext), 100*mean(y_dev)))

# ---------------------------------------------------------------------
# 3. 反向敏感性分析：强制纳入 is_sle
#    主模型已将 is_sle 移出候选变量集（MIMIC 显著 / eICU 完全不显著，
#    提示为单中心转诊偏倚）。此处量化"若纳入会怎样"，作为剔除决策的证据。
# ---------------------------------------------------------------------
sv2 <- c(sel_vars, "is_sle")
imp_list2  <- lapply(imp_list,  function(d){ d$is_sle <- dev$is_sle; d })
eimp_list2 <- lapply(eimp_list, function(d){ d$is_sle <- ext$is_sle; d })
fml2 <- reformulate(sv2, response = "inf_conf")
fl2 <- lapply(imp_list2, function(d) glm(fml2, data = d, family = binomial))
b2  <- rowMeans(sapply(fl2, coef))
lp2_of <- function(d) as.numeric(cbind(1, as.matrix(d[, sv2])) %*% b2)
lp2_ext <- rowMeans(sapply(eimp_list2, lp2_of))
lp2_dev <- rowMeans(sapply(imp_list2,  lp2_of))
res2 <- rbind(perf_metrics(y_dev, lp_dev,  "MIMIC  主模型 (无 is_sle, 表观)"),
              perf_metrics(y_dev, lp2_dev, "MIMIC  +is_sle (表观)"),
              perf_metrics(y_ext, lp_ext,  "eICU   主模型 (无 is_sle, 外部)"),
              perf_metrics(y_ext, lp2_ext, "eICU   +is_sle (外部)"))
cat("\n===== 反向敏感性分析：强制纳入 is_sle =====\n"); print(res2, row.names = FALSE)

# is_sle 在两库中与感染的粗关联
sle_assoc <- data.frame(
  cohort = c("MIMIC-IV", "eICU-CRD"),
  n_SLE  = c(sum(dev$is_sle), sum(ext$is_sle)),
  inf_rate_SLE    = c(round(100*mean(dev$inf_conf[dev$is_sle==1]),1),
                      round(100*mean(ext$inf_conf[ext$is_sle==1]),1)),
  inf_rate_nonSLE = c(round(100*mean(dev$inf_conf[dev$is_sle==0]),1),
                      round(100*mean(ext$inf_conf[ext$is_sle==0]),1)),
  P = c(signif(fisher.test(table(dev$is_sle, dev$inf_conf))$p.value, 3),
        signif(fisher.test(table(ext$is_sle, ext$inf_conf))$p.value, 3))
)
# 纳入 is_sle 后其自身的合并系数
b2_sle <- b2["is_sle"]
cat(sprintf("\nis_sle 在 MIMIC 联合模型中的 OR = %.2f\n", exp(b2_sle)))
cat("\n===== is_sle 与感染的跨库一致性 =====\n"); print(sle_assoc, row.names = FALSE)
write.csv(res2,      "out/05_敏感性_isSLE纳入与否.csv", row.names = FALSE)
write.csv(sle_assoc, "out/05_isSLE跨库一致性.csv",     row.names = FALSE)
if (file.exists("out/05_敏感性_剔除isSLE.csv")) file.remove("out/05_敏感性_剔除isSLE.csv")

# ---------------------------------------------------------------------
# 4. 与既有评分在 eICU 上的对比
# ---------------------------------------------------------------------
cmp <- data.frame()
e1 <- eimp_list[[1]]
e1$apache_iv <- ext$apache_iv; e1$lactate_max <- ext$lactate_max
e1$lp_main <- lp_ext
for (v in c("lp_main","apache_iv","wbc_max","log_nlr","temperature_max","lactate_max")) {
  ok <- !is.na(e1[[v]]); if (sum(ok) < 30) next
  r <- roc(y_ext[ok], e1[[v]][ok], quiet = TRUE); ci <- ci.auc(r)
  cmp <- rbind(cmp, data.frame(predictor=v, n=sum(ok), AUC=round(as.numeric(auc(r)),3),
                               L95=round(ci[1],3), U95=round(ci[3],3)))
}
cmp$P_vs_model <- NA
for (k in 2:nrow(cmp)) {
  v <- cmp$predictor[k]; ok <- !is.na(e1[[v]])
  cmp$P_vs_model[k] <- signif(roc.test(roc(y_ext[ok], e1$lp_main[ok], quiet=TRUE),
                                       roc(y_ext[ok], e1[[v]][ok], quiet=TRUE),
                                       method="delong")$p.value, 3)
}
cat("\n===== eICU 判别力对比 =====\n"); print(cmp, row.names = FALSE)
write.csv(cmp, "out/05_eICU模型vs既有评分.csv", row.names = FALSE)

# ---------------------------------------------------------------------
# 5. 机器学习对比（全部候选变量；MIMIC 训练 -> eICU 验证）
# ---------------------------------------------------------------------
d1 <- imp_list[[1]]; e1b <- eimp_list[[1]]
Xtr <- as.matrix(d1[, pv]); ytr <- d1$inf_conf
Xte <- as.matrix(e1b[, pv]); yte <- y_ext

ml <- data.frame()
add_ml <- function(name, p_tr, p_te) {
  rtr <- roc(ytr, p_tr, quiet=TRUE); rte <- roc(yte, p_te, quiet=TRUE)
  cite <- ci.auc(rte)
  data.frame(model=name,
             AUC_internal=round(as.numeric(auc(rtr)),3),
             AUC_external=round(as.numeric(auc(rte)),3),
             ext_L95=round(cite[1],3), ext_U95=round(cite[3],3),
             ext_Brier=round(mean((p_te-yte)^2),3))
}
# LASSO 全变量
cvl <- cv.glmnet(Xtr, ytr, family="binomial", alpha=1, nfolds=10)
ml <- rbind(ml, add_ml(sprintf("LASSO (%d vars)", length(pv)),
                       as.numeric(predict(cvl, Xtr, s="lambda.1se", type="response")),
                       as.numeric(predict(cvl, Xte, s="lambda.1se", type="response"))))
# 岭回归
cvr <- cv.glmnet(Xtr, ytr, family="binomial", alpha=0, nfolds=10)
ml <- rbind(ml, add_ml(sprintf("Ridge (%d vars)", length(pv)),
                       as.numeric(predict(cvr, Xtr, s="lambda.1se", type="response")),
                       as.numeric(predict(cvr, Xte, s="lambda.1se", type="response"))))
# 随机森林
rf <- ranger(x=as.data.frame(Xtr), y=factor(ytr), num.trees=1000, probability=TRUE,
             mtry=floor(sqrt(ncol(Xtr))), min.node.size=10, seed=20260807, importance="permutation")
ml <- rbind(ml, add_ml("Random Forest",
                       predict(rf, as.data.frame(Xtr))$predictions[,2],
                       predict(rf, as.data.frame(Xte))$predictions[,2]))
# XGBoost
dtr <- xgb.DMatrix(Xtr, label = ytr)
xgbm <- xgb.train(params = list(max_depth = 3, eta = 0.05, subsample = 0.8,
                                colsample_bytree = 0.8, objective = "binary:logistic",
                                eval_metric = "logloss"),
                  data = dtr, nrounds = 200, verbose = 0)
ml <- rbind(ml, add_ml("XGBoost",
                       predict(xgbm, xgb.DMatrix(Xtr)),
                       predict(xgbm, xgb.DMatrix(Xte))))
# 简约 Logistic（主模型）
ml <- rbind(ml, add_ml(sprintf("Parsimonious LR (%d vars, 主模型)", length(sel_vars)), plogis(lp_dev), p_ext))
cat("\n===== 建模方法对比 =====\n"); print(ml, row.names = FALSE)
write.csv(ml, "out/05_机器学习方法对比.csv", row.names = FALSE)

# 随机森林变量重要性（前 15）
vi <- sort(rf$variable.importance, decreasing=TRUE)[1:15]
vi_tab <- data.frame(variable=names(vi), importance=round(as.numeric(vi),5))
write.csv(vi_tab, "out/05_RF变量重要性.csv", row.names=FALSE)
cat("\n===== 随机森林变量重要性 Top15 =====\n"); print(vi_tab, row.names=FALSE)

saveRDS(list(lp_dev=lp_dev, p_dev=p_dev, y_dev=y_dev,
             lp_ext=lp_ext, p_ext=p_ext, y_ext=y_ext,
             lp_rc=lp_rc, a_new=a_new, beta=beta, sel_vars=sel_vars,
             eimp_list=eimp_list, res=res, ml=ml),
        "data/val_objs.rds")
cat("\n完成。\n")
