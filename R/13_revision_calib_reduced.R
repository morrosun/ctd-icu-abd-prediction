# =====================================================================
# 13_revision_calib_reduced.R  审稿意见修订补充分析
#   (a) 校准曲线（内部 + 外部原始/截距重校准），修正 Fig3 子标题硬编码数值
#   (b) 精简模型（6 变量）：合并、乐观度校正（5x200 bootstrap）、外部验证、与全模型 DeLong 比较
# 输出: out/13_*.csv, fig/Fig3_Calibration.png/pdf, data/reduced_objs.rds
# =====================================================================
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
  library(mice); library(pROC); library(dplyr); library(ggplot2); library(patchwork)
})

mo   <- readRDS("data/model_objs.rds")
imp_dev <- mo$imp_list                         # 5 个 MIMIC 插补集
imp_ext <- readRDS("data/imp_list_ext.rds")    # 5 个 eICU 插补集
sel_full <- mo$sel_vars
fml_full <- mo$fml
M <- length(imp_dev)

# ---------------------------------------------------------------------
# 1. 全模型：合并系数 & 线性预测值（与 05_external_val.R 一致）
# ---------------------------------------------------------------------
fit_full <- lapply(imp_dev, function(d) glm(fml_full, data = d, family = binomial))
# Rubin 规则合并（点估计 = 各插补集系数均值），与 04/05 的 pool() 口径一致
beta_full <- setNames(summary(mice::pool(fit_full))$estimate,
                      as.character(summary(mice::pool(fit_full))$term))
lp_of <- function(d, vars, beta) as.numeric(cbind(1, as.matrix(d[, vars])) %*% beta)
lp_dev_full <- rowMeans(sapply(imp_dev, lp_of, vars = sel_full, beta = beta_full))
lp_ext_full <- rowMeans(sapply(imp_ext, lp_of, vars = sel_full, beta = beta_full))
y_dev <- imp_dev[[1]]$inf_conf
y_ext <- imp_ext[[1]]$inf_conf

# ---------------------------------------------------------------------
# 2. 精简模型（6 变量）：保留 7 个 P<0.05 变量中除血管活性药外的 6 个
#    （血管活性药为治疗相关变量，本身也是审稿人提及的删除对象）
# ---------------------------------------------------------------------
sel_red <- c("fever38", "hypotherm", "log_nlr", "resp_rate_mean", "bun_max", "calcium_min")
fml_red <- reformulate(sel_red, response = "inf_conf")
fit_red <- lapply(imp_dev, function(d) glm(fml_red, data = d, family = binomial))
pooled_red <- summary(pool(fit_red), conf.int = TRUE)
coef_red <- data.frame(
  variable = as.character(pooled_red$term),
  beta = round(pooled_red$estimate, 4),
  OR = round(exp(pooled_red$estimate), 3),
  OR_L95 = round(exp(pooled_red$conf.low), 3),
  OR_U95 = round(exp(pooled_red$conf.high), 3),
  P = signif(pooled_red$p.value, 3))
write.csv(coef_red, "out/13_reduced_coef.csv", row.names = FALSE)
cat("\n== 精简模型系数 ==\n"); print(coef_red, row.names = FALSE)
beta_red <- setNames(pooled_red$estimate, as.character(pooled_red$term))
lp_dev_red <- rowMeans(sapply(imp_dev, lp_of, vars = sel_red, beta = beta_red))
lp_ext_red <- rowMeans(sapply(imp_ext, lp_of, vars = sel_red, beta = beta_red))

# ---------------------------------------------------------------------
# 3. 性能函数
# ---------------------------------------------------------------------
perf <- function(y, lp, label) {
  p <- plogis(lp); r <- roc(y, lp, quiet = TRUE); ci <- ci.auc(r)
  slope <- unname(coef(glm(y ~ lp, family = binomial))[2])
  icpt  <- unname(coef(glm(y ~ offset(lp), family = binomial))[1])
  b <- mean((p - y)^2); b0 <- mean((mean(y) - y)^2)
  data.frame(model = label, n = length(y), events = sum(y),
             AUC = round(as.numeric(auc(r)), 3),
             AUC_L95 = round(ci[1], 3), AUC_U95 = round(ci[3], 3),
             calib_slope = round(slope, 3), calib_intercept = round(icpt, 3),
             Brier = round(b, 3), scaled_Brier = round(1 - b / b0, 3))
}
# 截距重校准（外部）
recal_int <- function(y, lp) lp + unname(coef(glm(y ~ offset(lp), family = binomial))[1])

# ---------------------------------------------------------------------
# 4. 乐观度校正（5x200 bootstrap，固定变量集，每次重拟合 logistic）
# ---------------------------------------------------------------------
optimism <- function(imps, vars) {
  oa <- c(); osl <- c(); aa <- c()
  for (d in imps) {
    f <- reformulate(vars, response = "inf_conf")
    fa <- glm(f, data = d, family = binomial)
    lpa <- predict(fa, type = "link")
    aa <- c(aa, as.numeric(auc(roc(d$inf_conf, lpa, quiet = TRUE))))
    for (b in 1:200) {
      tb <- d[sample(nrow(d), replace = TRUE), ]
      fb <- try(glm(f, data = tb, family = binomial), silent = TRUE)
      if (inherits(fb, "try-error")) next
      lb <- predict(fb, newdata = tb, type = "link")
      lo <- predict(fb, newdata = d,  type = "link")
      oa  <- c(oa,  as.numeric(auc(roc(tb$inf_conf, lb, quiet = TRUE))) -
                    as.numeric(auc(roc(d$inf_conf,  lo, quiet = TRUE))))
      osl <- c(osl, unname(coef(glm(tb$inf_conf ~ lb, family = binomial))[2]) -
                    unname(coef(glm(d$inf_conf  ~ lo, family = binomial))[2]))
    }
  }
  c(AUC_apparent = mean(aa), optimism = mean(oa, na.rm = TRUE),
    AUC_corrected = mean(aa) - mean(oa, na.rm = TRUE),
    slope_corrected = 1 - mean(osl, na.rm = TRUE))
}
cat("\n--- 乐观度校正：全模型 ---\n")
opt_full <- optimism(imp_dev, sel_full)
cat("--- 乐观度校正：精简模型 ---\n")
opt_red  <- optimism(imp_dev, sel_red)

# ---------------------------------------------------------------------
# 5. 综合性能表
# ---------------------------------------------------------------------
tab <- rbind(
  perf(y_dev, lp_dev_full, "Full (10 var), MIMIC apparent"),
  perf(y_dev, lp_dev_red,  "Reduced (6 var), MIMIC apparent"),
  perf(y_ext, lp_ext_full, "Full (10 var), eICU original"),
  perf(y_ext, recal_int(y_ext, lp_ext_full), "Full (10 var), eICU intercept-recal."),
  perf(y_ext, lp_ext_red,  "Reduced (6 var), eICU original"),
  perf(y_ext, recal_int(y_ext, lp_ext_red),  "Reduced (6 var), eICU intercept-recal."))
write.csv(tab, "out/13_full_vs_reduced_perf.csv", row.names = FALSE)
cat("\n== 性能 ==\n"); print(tab, row.names = FALSE)

optdf <- data.frame(model = c("Full (10 var)", "Reduced (6 var)"),
                    rbind(opt_full, opt_red), row.names = NULL)
optdf[, -1] <- round(optdf[, -1], 4)
write.csv(optdf, "out/13_optimism_full_vs_reduced.csv", row.names = FALSE)
cat("\n== 乐观度校正 ==\n"); print(optdf, row.names = FALSE)

# DeLong: 外部集上全模型 vs 精简模型
rf <- roc(y_ext, lp_ext_full, quiet = TRUE); rr <- roc(y_ext, lp_ext_red, quiet = TRUE)
dl_ext <- roc.test(rf, rr, method = "delong")$p.value
rf_d <- roc(y_dev, lp_dev_full, quiet = TRUE); rr_d <- roc(y_dev, lp_dev_red, quiet = TRUE)
dl_dev <- roc.test(rf_d, rr_d, method = "delong")$p.value
cat(sprintf("\nDeLong 全模型 vs 精简模型: MIMIC P=%.3g; eICU P=%.3g\n", dl_dev, dl_ext))

# ---------------------------------------------------------------------
# 6. 校准数据与校准图
# ---------------------------------------------------------------------
calib_df <- function(p, y, g, lab) {
  q <- unique(quantile(p, seq(0, 1, length.out = g + 1)))
  b <- cut(p, q, include.lowest = TRUE)
  d <- data.frame(p, y, b) %>% group_by(b) %>%
    summarise(pred = mean(p), obs = mean(y), n = n(),
              se = sqrt(mean(y) * (1 - mean(y)) / n()), .groups = "drop")
  d$lo <- pmax(0, d$obs - 1.96 * d$se); d$hi <- pmin(1, d$obs + 1.96 * d$se)
  d$set <- lab; d
}
lp_ext_rc <- recal_int(y_ext, lp_ext_full)
cd <- rbind(
  calib_df(plogis(lp_dev_full), y_dev, 10, "MIMIC-IV (development)"),
  calib_df(plogis(lp_ext_full), y_ext, 5, "eICU original"),
  calib_df(plogis(lp_ext_rc),   y_ext, 5, "eICU intercept-recalibrated"))
write.csv(cd, "out/13_calib_bins.csv", row.names = FALSE)

s_dev <- tab$calib_slope[1]; i_dev <- tab$calib_intercept[1]
s_ext <- tab$calib_slope[3]; i_ext <- tab$calib_intercept[3]
th <- theme_classic(base_size = 10)
pal <- c("#2E5E8C", "#C0504D", "#7F7F7F")

dA <- filter(cd, set == "MIMIC-IV (development)")
pA <- ggplot(dA, aes(pred, obs)) +
  geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey55") +
  geom_errorbar(aes(ymin = lo, ymax = hi), width = 0.012, colour = pal[1]) +
  geom_point(colour = pal[1], size = 2) +
  coord_cartesian(xlim = c(0, 1), ylim = c(0, 1)) +
  labs(x = "Predicted probability", y = "Observed proportion",
       title = "A  Development (MIMIC-IV, apparent)",
       subtitle = sprintf("calibration slope = %.2f, intercept = %.2f", s_dev, i_dev)) + th

dB <- filter(cd, set != "MIMIC-IV (development)")
pB <- ggplot(dB, aes(pred, obs, colour = set)) +
  geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey55") +
  geom_errorbar(aes(ymin = lo, ymax = hi), width = 0.015) +
  geom_line(linewidth = 0.6) + geom_point(size = 2.2) +
  scale_colour_manual(values = c("eICU original" = pal[2], "eICU intercept-recalibrated" = pal[1])) +
  coord_cartesian(xlim = c(0, 1), ylim = c(0, 1)) +
  labs(x = "Predicted probability", y = "Observed proportion", colour = NULL,
       title = "B  External validation (eICU-CRD, n = 110, 40 events)",
       subtitle = sprintf("original: slope = %.2f, intercept = %.2f; recalibrated intercept = 0",
                          s_ext, i_ext)) + th +
  theme(legend.position = "inside", legend.position.inside = c(0.02, 0.98),
        legend.justification = c(0, 1), legend.text = element_text(size = 8))

ggsave("fig/Fig3_Calibration.png", pA + pB, width = 10.5, height = 5.0, dpi = 320)
ggsave("fig/Fig3_Calibration.pdf", pA + pB, width = 10.5, height = 5.0)
saveRDS(list(sel_red = sel_red, beta_red = beta_red, coef_red = coef_red,
             tab = tab, optdf = optdf, dl_ext = dl_ext, dl_dev = dl_dev),
        "data/reduced_objs.rds")
cat("\n完成。\n")
