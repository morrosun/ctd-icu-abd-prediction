# =====================================================================
# 07_figures.R  主要图件（ggplot2）
# Fig2 ROC | Fig3 Calibration | Fig4 DCA | Fig5 Forest | Fig6 Risk strata
# =====================================================================
# ROOT: repository root. Adjust to your clone location,
# or use setwd(here::here()) after installing the {here} package.
setwd("D:/BaiduSyncdisk/MIMIC/ctd-icu-abd-prediction")
suppressPackageStartupMessages({
  library(ggplot2); library(pROC); library(dplyr); library(patchwork)
})
dir.create("fig", showWarnings = FALSE)

vo  <- readRDS("data/val_objs.rds")
mo  <- readRDS("data/model_objs.rds")
dev <- readRDS("data/dev.rds"); ext <- readRDS("data/ext.rds")
imp_list  <- mo$imp_list; eimp_list <- vo$eimp_list
p_ext_rc  <- plogis(vo$lp_rc)

th <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        panel.grid.major = element_line(linewidth = 0.25, colour = "grey90"),
        legend.background = element_rect(fill = alpha("white", 0.7), colour = NA),
        legend.key.height = unit(0.9, "lines"),
        plot.title = element_text(face = "bold", size = 12),
        strip.background = element_rect(fill = "grey95", colour = NA))
pal <- c("#C0392B", "#2C7FB8", "#27AE60", "#8E44AD", "#E67E22", "#7F8C8D")

# ---------------------------------------------------------------------
# Fig 2  ROC
# ---------------------------------------------------------------------
roc_df <- function(y, x, lab) {
  r <- roc(y, x, quiet = TRUE); a <- as.numeric(auc(r)); ci <- ci.auc(r)
  data.frame(fpr = 1 - r$specificities, tpr = r$sensitivities,
             lab = sprintf("%s (AUC %.3f, %.3f-%.3f)", lab, a, ci[1], ci[3]))
}
d1 <- imp_list[[1]]
A <- rbind(
  roc_df(vo$y_dev, vo$lp_dev, "Infection model"),
  roc_df(vo$y_dev, dev$sofa,   "SOFA"),
  roc_df(vo$y_dev, dev$apsiii, "APS III"),
  roc_df(vo$y_dev, d1$log_nlr, "log(NLR)"),
  roc_df(vo$y_dev, d1$temperature_max, "Peak temperature"))
A$lab <- factor(A$lab, levels = unique(A$lab))
pA <- ggplot(A, aes(fpr, tpr, colour = lab)) +
  geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey60") +
  geom_line(linewidth = 0.8) + scale_colour_manual(values = pal) +
  coord_equal() + labs(x = "1 - Specificity", y = "Sensitivity",
                       title = "A  Development cohort (MIMIC-IV, n = 617)", colour = NULL) +
  theme(legend.position = c(0.98, 0.02), legend.justification = c(1, 0)) + th +
  theme(legend.position = "inside", legend.position.inside = c(0.98, 0.02),
        legend.justification = c(1, 0), legend.text = element_text(size = 8))

e1 <- eimp_list[[1]]
Bd <- rbind(
  roc_df(vo$y_ext, vo$lp_ext, "Infection model"),
  roc_df(vo$y_ext[!is.na(ext$apache_iv)], ext$apache_iv[!is.na(ext$apache_iv)], "APACHE IVa"),
  roc_df(vo$y_ext, e1$log_nlr, "log(NLR)"),
  roc_df(vo$y_ext, e1$temperature_max, "Peak temperature"))
Bd$lab <- factor(Bd$lab, levels = unique(Bd$lab))
pB <- ggplot(Bd, aes(fpr, tpr, colour = lab)) +
  geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey60") +
  geom_line(linewidth = 0.8) + scale_colour_manual(values = pal[c(1,4,3,5)]) +
  coord_equal() + labs(x = "1 - Specificity", y = "Sensitivity",
                       title = "B  External validation (eICU-CRD, n = 110, 44 hospitals)", colour = NULL) + th +
  theme(legend.position = "inside", legend.position.inside = c(0.98, 0.02),
        legend.justification = c(1, 0), legend.text = element_text(size = 8))
ggsave("fig/Fig2_ROC.png", pA + pB, width = 10.5, height = 5.2, dpi = 320)
ggsave("fig/Fig2_ROC.pdf", pA + pB, width = 10.5, height = 5.2)

# ---------------------------------------------------------------------
# Fig 3  校准曲线（十分位分箱 + loess）
# ---------------------------------------------------------------------
calib_df <- function(p, y, g = 10, lab) {
  q <- unique(quantile(p, seq(0, 1, length.out = g + 1)))
  b <- cut(p, q, include.lowest = TRUE)
  d <- data.frame(p, y, b) %>% group_by(b) %>%
    summarise(pred = mean(p), obs = mean(y), n = n(),
              se = sqrt(mean(y) * (1 - mean(y)) / n()), .groups = "drop")
  d$lo <- pmax(0, d$obs - 1.96 * d$se); d$hi <- pmin(1, d$obs + 1.96 * d$se)
  d$set <- lab; d
}
c1 <- calib_df(vo$p_dev, vo$y_dev, 10, "MIMIC-IV (development)")
p3A <- ggplot(c1, aes(pred, obs)) +
  geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey55") +
  geom_smooth(data = data.frame(p = vo$p_dev, y = vo$y_dev), aes(p, y),
              method = "loess", se = TRUE, colour = pal[2], fill = alpha(pal[2], .18),
              linewidth = 0.7, span = 1) +
  geom_errorbar(aes(ymin = lo, ymax = hi), width = 0.012, colour = pal[1]) +
  geom_point(colour = pal[1], size = 2) +
  coord_cartesian(xlim = c(0, 1), ylim = c(0, 1)) +
  labs(x = "Predicted probability", y = "Observed proportion",
       title = "A  Development (MIMIC-IV)",
       subtitle = sprintf("slope = %.2f, intercept = %.2f", 1.039, 0.000)) + th

c2a <- calib_df(vo$p_ext,  vo$y_ext, 5, "Original")
c2b <- calib_df(p_ext_rc,  vo$y_ext, 5, "Intercept-recalibrated")
c2  <- rbind(c2a, c2b)
p3B <- ggplot(c2, aes(pred, obs, colour = set, fill = set)) +
  geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey55") +
  geom_errorbar(aes(ymin = lo, ymax = hi), width = 0.015) +
  geom_line(linewidth = 0.6) + geom_point(size = 2.2) +
  scale_colour_manual(values = c("Original" = pal[6], "Intercept-recalibrated" = pal[1])) +
  scale_fill_manual(values = c("Original" = pal[6], "Intercept-recalibrated" = pal[1])) +
  coord_cartesian(xlim = c(0, 1), ylim = c(0, 1)) +
  labs(x = "Predicted probability", y = "Observed proportion", colour = NULL, fill = NULL,
       title = "B  External validation (eICU-CRD)",
       subtitle = sprintf("original: slope 1.25, intercept -1.42;  recalibrated: intercept 0")) + th +
  theme(legend.position = "inside", legend.position.inside = c(0.02, 0.98),
        legend.justification = c(0, 1), legend.text = element_text(size = 8))
ggsave("fig/Fig3_Calibration.png", p3A + p3B, width = 10.5, height = 5.0, dpi = 320)
ggsave("fig/Fig3_Calibration.pdf", p3A + p3B, width = 10.5, height = 5.0)

# ---------------------------------------------------------------------
# Fig 4  决策曲线
# ---------------------------------------------------------------------
dd <- read.csv("out/06_决策曲线数据.csv")
mk_dca <- function(sub, ttl) {
  long <- rbind(
    data.frame(threshold = sub$threshold, NB = sub$NB_model,      strat = "Model-guided"),
    data.frame(threshold = sub$threshold, NB = sub$NB_treat_all,  strat = "Treat all (empiric antibiotics)"),
    data.frame(threshold = sub$threshold, NB = 0,                 strat = "Treat none"))
  ymin <- -0.10; 
  ggplot(long, aes(threshold, NB, colour = strat, linetype = strat)) +
    geom_line(linewidth = 0.85) +
    scale_colour_manual(values = c("Model-guided" = pal[1],
                                   "Treat all (empiric antibiotics)" = pal[2],
                                   "Treat none" = "grey45")) +
    scale_linetype_manual(values = c("Model-guided" = 1,
                                     "Treat all (empiric antibiotics)" = 2,
                                     "Treat none" = 3)) +
    coord_cartesian(ylim = c(ymin, max(long$NB) * 1.05)) +
    labs(x = "Threshold probability", y = "Net benefit", colour = NULL, linetype = NULL, title = ttl) + th +
    theme(legend.position = "inside", legend.position.inside = c(0.98, 0.98),
          legend.justification = c(1, 1), legend.text = element_text(size = 8))
}
p4A <- mk_dca(dd[dd$set == "MIMIC-IV", ], "A  Development (MIMIC-IV)")
p4B <- mk_dca(dd[dd$set != "MIMIC-IV", ], "B  External validation (eICU-CRD, recalibrated)")
ggsave("fig/Fig4_DCA.png", p4A + p4B, width = 10.5, height = 4.8, dpi = 320)
ggsave("fig/Fig4_DCA.pdf", p4A + p4B, width = 10.5, height = 4.8)

# ---------------------------------------------------------------------
# Fig 5  OR 森林图
# ---------------------------------------------------------------------
ct <- read.csv("out/04_主模型系数.csv")
ct <- ct[ct$variable != "(Intercept)", ]
lab_map <- c(bun_max = "Blood urea nitrogen, max (per 1 mg/dL)",
             calcium_min = "Calcium, min (per 1 mg/dL)",
             fever38 = "Fever \u2265 38.0 \u00B0C",
             hypotherm = "Hypothermia < 36.0 \u00B0C",
             is_sle = "Systemic lupus erythematosus",
             log_nlr = "log(Neutrophil-to-lymphocyte ratio)",
             mbp_mean = "Mean arterial pressure, mean (per 1 mmHg)",
             resp_rate_mean = "Respiratory rate, mean (per 1 /min)",
             urineoutput = "24-h urine output (per 1 mL)",
             vaso_24h = "Vasopressor within 24 h",
             wbc_min = "White blood cell count, min (per 1 K/\u00B5L)")
ct$label <- lab_map[ct$variable]
ct$sig <- ifelse(ct$P < 0.05, "P < 0.05", "P \u2265 0.05")
ct <- ct[order(ct$OR), ]
ct$label <- factor(ct$label, levels = ct$label)
ct$txt <- sprintf("%.2f (%.2f\u2013%.2f)", ct$OR, ct$OR_L95, ct$OR_U95)
xr <- range(c(ct$OR_L95, ct$OR_U95))
p5 <- ggplot(ct, aes(OR, label, colour = sig)) +
  geom_vline(xintercept = 1, linetype = 2, colour = "grey55") +
  geom_errorbarh(aes(xmin = OR_L95, xmax = OR_U95), height = 0.22, linewidth = 0.6) +
  geom_point(size = 2.6) +
  geom_text(aes(x = xr[2] * 2.6, label = txt), hjust = 1, size = 3.1, colour = "grey20") +
  scale_x_log10(limits = c(xr[1] * 0.85, xr[2] * 2.8),
                breaks = c(0.5, 0.7, 1, 1.5, 2, 3, 4)) +
  scale_colour_manual(values = c("P < 0.05" = pal[1], "P \u2265 0.05" = "grey55")) +
  labs(x = "Adjusted odds ratio (95% CI), log scale", y = NULL, colour = NULL,
       title = "Multivariable model for infection-related acute brain dysfunction",
       subtitle = "MIMIC-IV, n = 617; pooled over 5 multiply-imputed datasets") + th +
  theme(legend.position = "bottom")
ggsave("fig/Fig5_Forest.png", p5, width = 9.2, height = 5.4, dpi = 320)
ggsave("fig/Fig5_Forest.pdf", p5, width = 9.2, height = 5.4)

# ---------------------------------------------------------------------
# Fig 6  风险分层：用药 vs 培养阳性 vs 死亡
# ---------------------------------------------------------------------
rs <- read.csv("out/06b_风险分层与用药.csv", fileEncoding = "UTF-8")
names(rs) <- c("grp","n","abx","cul","inf","dhosp","d90")
rs$grp <- factor(c("Low\n(<0.40)","Intermediate\n(0.40-0.60)","High\n(\u22650.60)"),
                 levels = c("Low\n(<0.40)","Intermediate\n(0.40-0.60)","High\n(\u22650.60)"))
long <- rbind(
  data.frame(grp = rs$grp, v = rs$abx,  k = "Received early empiric antibiotics"),
  data.frame(grp = rs$grp, v = rs$cul,  k = "Culture-confirmed infection"),
  data.frame(grp = rs$grp, v = rs$d90,  k = "90-day mortality"))
long$k <- factor(long$k, levels = c("Received early empiric antibiotics",
                                    "Culture-confirmed infection", "90-day mortality"))
p6 <- ggplot(long, aes(grp, v, fill = k)) +
  geom_col(position = position_dodge(0.78), width = 0.72) +
  geom_text(aes(label = sprintf("%.1f", v)), position = position_dodge(0.78),
            vjust = -0.45, size = 3, colour = "grey20") +
  scale_fill_manual(values = c(pal[2], pal[1], "grey45")) +
  scale_y_continuous(limits = c(0, 100), expand = expansion(mult = c(0, 0.06))) +
  labs(x = sprintf("Model-predicted risk stratum   (n = %d / %d / %d)", rs$n[1], rs$n[2], rs$n[3]),
       y = "Percentage of patients (%)", fill = NULL,
       title = "Antibiotic exposure far exceeds culture-confirmed infection in the low-risk stratum",
       subtitle = "MIMIC-IV development cohort, n = 617") + th +
  theme(legend.position = "bottom")
ggsave("fig/Fig6_RiskStrata.png", p6, width = 9.0, height = 5.2, dpi = 320)
ggsave("fig/Fig6_RiskStrata.pdf", p6, width = 9.0, height = 5.2)

cat("图件已输出到 fig/\n"); print(list.files("fig"))
