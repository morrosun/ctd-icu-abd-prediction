# =====================================================================
# 11_reviewer_analyses.R  —— 应答审稿意见的新增分析
#   #6 免疫抑制暴露：基线描述 + 作为敏感性协变量
#   #7 治疗行为代理：剔除处置类变量后的敏感性模型
#   #3 CRP 判别力天花板：有 CRP 亚集的探索性头对头
#   Minor: LASSO 选择频率表（完整）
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
suppressPackageStartupMessages({ library(pROC); library(dplyr); library(mice) })

dev <- readRDS("data/dev.rds")
mo  <- readRDS("data/model_objs.rds")
sel_vars <- mo$sel_vars; fml <- mo$fml; imp_list <- mo$imp_list
cat(sprintf("主模型变量(%d): %s\n", length(sel_vars), paste(sel_vars, collapse=", ")))

# 合并免疫抑制 / CRP（按 stay_id）
ib <- read.csv("data/mimic_immuno_bio.csv")
idx <- match(dev$id, ib$stay_id)
stopifnot(!any(is.na(idx)))
z0 <- function(x){ x[is.na(x)] <- 0; x }   # 无处方记录=未暴露
dev$immuno_any   <- z0(ib$immuno_any[idx])
dev$intensive    <- z0(ib$intensive_immunosupp[idx])
dev$steroid_sys  <- z0(ib$steroid_sys[idx])
dev$hcq          <- z0(ib$hcq[idx])
dev$crp72        <- ib$crp_max_72h[idx]   # 缺失保留为 NA
y <- dev$inf_conf

# ---------------------------------------------------------------------
# #6-A 两组免疫抑制暴露（卡方）
# ---------------------------------------------------------------------
cat("\n===== #6 免疫抑制暴露：两组比较 =====\n")
imm_tab <- data.frame()
for (v in c("immuno_any","intensive","steroid_sys","hcq")) {
  t <- table(dev[[v]], y)
  p <- suppressWarnings(chisq.test(t)$p.value)
  imm_tab <- rbind(imm_tab, data.frame(
    variable = v,
    noninf_pct = round(100*mean(dev[[v]][y==0]),1),
    inf_pct    = round(100*mean(dev[[v]][y==1]),1),
    P = signif(p,3)))
}
print(imm_tab, row.names=FALSE)
write.csv(imm_tab, "out/11_immuno_2groups.csv", row.names=FALSE)

# ---------------------------------------------------------------------
# #6-B 免疫抑制作为敏感性协变量：AUC 与主系数是否变化
# ---------------------------------------------------------------------
attach_cov <- function(d) { d$immuno_any <- dev$immuno_any; d$intensive <- dev$intensive; d }
auc_pool <- function(formula, dlist) {
  aucs <- sapply(dlist, function(d){
    f <- glm(formula, data=d, family=binomial)
    as.numeric(auc(roc(d$inf_conf, predict(f,type="response"), quiet=TRUE)))
  })
  mean(aucs)
}
imp_cov <- lapply(imp_list, attach_cov)
auc_base <- auc_pool(fml, imp_list)
auc_imm  <- auc_pool(reformulate(c(sel_vars,"immuno_any"), "inf_conf"), imp_cov)
auc_int  <- auc_pool(reformulate(c(sel_vars,"intensive"),  "inf_conf"), imp_cov)

# 合并后 immuno_any 的 OR —— 用 Rubin 规则合并（含插补间方差），而非仅对 vcov 取均值
fl <- lapply(imp_cov, function(d) glm(reformulate(c(sel_vars,"immuno_any"),"inf_conf"),data=d,family=binomial))
pool_imm <- summary(pool(fl), conf.int = TRUE)
b_imm <- setNames(pool_imm$estimate, as.character(pool_imm$term))   # pooled coefficients
imm_row <- pool_imm[as.character(pool_imm$term) == "immuno_any", ]
or_imm <- exp(imm_row$estimate); ci_imm <- exp(c(imm_row[["2.5 %"]], imm_row[["97.5 %"]]))
cat(sprintf("\n#6 敏感性：主模型表观 AUC=%.3f；+免疫抑制=%.3f；+强化治疗=%.3f\n",
            auc_base, auc_imm, auc_int))
cat(sprintf("   免疫抑制暴露(校正后, Rubin pooled) OR=%.2f (%.2f-%.2f)\n", or_imm, ci_imm[1], ci_imm[2]))
# 主系数变化幅度（均以 Rubin pooled 估计为准）
pool_base <- summary(pool(lapply(imp_list, function(d) glm(fml,data=d,family=binomial))), conf.int = TRUE)
b_base <- setNames(pool_base$estimate, as.character(pool_base$term))
delta <- data.frame(variable=sel_vars,
                    beta_base=round(b_base[sel_vars],4),
                    beta_adj =round(b_imm[sel_vars],4))
delta$pct_change <- round(100*(delta$beta_adj-delta$beta_base)/abs(delta$beta_base),1)
print(delta, row.names=FALSE)
write.csv(rbind(
  data.frame(model="主模型",AUC=round(auc_base,3)),
  data.frame(model="+免疫抑制暴露",AUC=round(auc_imm,3)),
  data.frame(model="+强化免疫治疗",AUC=round(auc_int,3))),
  "out/11_immuno_sens_auc.csv", row.names=FALSE)

# ---------------------------------------------------------------------
# #7 剔除治疗行为代理（vaso_24h, urineoutput；若存在 mv/rrt 亦剔除）
# ---------------------------------------------------------------------
proxy <- intersect(c("vaso_24h","urineoutput","mv_invasive_24h","rrt_24h"), sel_vars)
sv_noproxy <- setdiff(sel_vars, proxy)
auc_noproxy <- auc_pool(reformulate(sv_noproxy,"inf_conf"), imp_list)
cat(sprintf("\n===== #7 剔除处置类变量(%s) =====\n", paste(proxy, collapse=", ")))
cat(sprintf("   主模型 AUC=%.3f -> 剔除后 AUC=%.3f (Δ=%.3f)\n",
            auc_base, auc_noproxy, auc_base-auc_noproxy))
write.csv(data.frame(model=c("主模型(含处置变量)","剔除处置变量"),
                     vars=c(length(sel_vars),length(sv_noproxy)),
                     AUC=round(c(auc_base,auc_noproxy),3)),
          "out/11_drop_proxy_sens.csv", row.names=FALSE)

# ---------------------------------------------------------------------
# #3 CRP 判别力天花板：有 CRP(72h) 亚集内探索性头对头
# ---------------------------------------------------------------------
sub <- dev[!is.na(dev$crp72), ]
cat(sprintf("\n===== #3 有 CRP(72h) 亚集 n=%d (事件=%d) =====\n", nrow(sub), sum(sub$inf_conf)))
if (nrow(sub) >= 40) {
  sub$logcrp <- log(pmax(sub$crp72,0.1))
  # 主模型 LP（用第1插补集重算该子集的 LP）
  d1 <- imp_list[[1]]; d1$id <- dev$id
  fit_main <- glm(fml, data=d1, family=binomial)
  lp_all <- predict(fit_main, newdata=transform(d1), type="link")
  sub$lp_model <- lp_all[match(sub$id, d1$id)]
  r_crp   <- roc(sub$inf_conf, sub$logcrp,   quiet=TRUE)
  r_model <- roc(sub$inf_conf, sub$lp_model, quiet=TRUE)
  # 联合
  fj <- glm(inf_conf ~ lp_model + logcrp, data=sub, family=binomial)
  r_both <- roc(sub$inf_conf, predict(fj,type="response"), quiet=TRUE)
  crp_tab <- data.frame(
    predictor=c("CRP(log) 单独","床旁模型 LP","模型+CRP"),
    n=nrow(sub),
    AUC=round(c(auc(r_crp),auc(r_model),auc(r_both)),3),
    L95=round(c(ci.auc(r_crp)[1],ci.auc(r_model)[1],ci.auc(r_both)[1]),3),
    U95=round(c(ci.auc(r_crp)[3],ci.auc(r_model)[3],ci.auc(r_both)[3]),3))
  print(crp_tab, row.names=FALSE)
  write.csv(crp_tab, "out/11_crp_subset_auc.csv", row.names=FALSE)
  cat(sprintf("CRP 两组中位: 非感染 %.1f vs 感染 %.1f\n",
              median(sub$crp72[sub$inf_conf==0]), median(sub$crp72[sub$inf_conf==1])))
}

# ---------------------------------------------------------------------
# Minor: LASSO 选择频率表（完整，含 0 次）
# ---------------------------------------------------------------------
stab <- mo$stab
write.csv(stab, "out/11_lasso_freq.csv", row.names=FALSE)
cat("\n===== LASSO 选择频率（完整表已存 out/11_lasso_freq.csv）=====\n")
print(head(stab, 20), row.names=FALSE)

cat("\n完成 #6/#7/#3 + LASSO 频率表。\n")
