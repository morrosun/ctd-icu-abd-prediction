# =====================================================================
# 12_culture_dca.R
# 应答审稿意见 Major #4：在「培养阳性 (inf_cul)」这一与抗生素给药
# 完全独立的结局上重做决策曲线分析（DCA），并把模型辅助策略与
# 「现行经验性抗生素策略（实际给药 abx_early）」做净获益对比。
#
# 说明：
#   主标签 inf_conf 的定义中含 abx_early 分支，直接与"实际用药"比较净
#   获益会构成循环论证。故此处一律以「培养阳性」为参照结局。
#   模型概率 vo$p_dev 是在 inf_conf 上训练的，用于 inf_cul 属外推检验。
#
# 输出：
#   fig/Fig7_DCA_culture.png / .pdf
#   out/12_culture_dca_data.csv
#   out/12_culture_dca_keythr.csv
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
suppressPackageStartupMessages({
  library(ggplot2); library(pROC); library(dplyr)
})
dir.create("fig", showWarnings = FALSE)

vo  <- readRDS("data/val_objs.rds")
dev <- readRDS("data/dev.rds")

th <- theme_bw(base_size = 11) +
  theme(panel.grid.minor = element_blank(),
        panel.grid.major = element_line(linewidth = 0.25, colour = "grey90"),
        legend.background = element_rect(fill = alpha("white", 0.7), colour = NA),
        legend.key.height = unit(0.9, "lines"),
        plot.title = element_text(face = "bold", size = 12),
        strip.background = element_rect(fill = "grey95", colour = NA))
pal <- c("#C0392B", "#2C7FB8", "#27AE60", "#8E44AD", "#E67E22", "#7F8C8D")

# ---------------------------------------------------------------------
# 数据准备：以培养阳性为结局
# ---------------------------------------------------------------------
y   <- dev$inf_cul                 # 培养阳性（与给药独立）
p   <- vo$p_dev                    # 主模型预测概率（在 inf_conf 上训练）
abx <- dev$abx_early               # 现行经验性抗生素（实际给药）
N   <- length(y); prev <- mean(y)
cat(sprintf("MIMIC n=%d, 培养阳性事件=%d (%.1f%%)\n", N, sum(y), 100*prev))
cat(sprintf("现行经验性抗生素使用率=%.1f%%\n", 100*mean(abx)))

# ---------------------------------------------------------------------
# 决策曲线净获益
#   NB_model  : 模型阈值决策（p>=t 才处理）
#   NB_all    : 全部处理（相当于对每个人经验性用药）
#   NB_none   : 不处理 = 0
#   NB_current: 现行经验性策略（实际 abx_early 决策，固定不随 t 变，
#               但净获益随阈值权重 t/(1-t) 变化）
# ---------------------------------------------------------------------
pt <- seq(0.05, 0.95, by = 0.01)
nb_model <- sapply(pt, function(t){
  tp <- sum(p >= t & y == 1); fp <- sum(p >= t & y == 0)
  tp/N - (fp/N) * (t/(1-t))
})
nb_all <- sapply(pt, function(t) prev - (1-prev) * (t/(1-t)))
tp_cur <- sum(abx == 1 & y == 1); fp_cur <- sum(abx == 1 & y == 0)
nb_current <- sapply(pt, function(t) tp_cur/N - (fp_cur/N) * (t/(1-t)))

dca <- data.frame(threshold = pt,
                  NB_model = nb_model,
                  NB_treat_all = nb_all,
                  NB_current_empiric = nb_current,
                  NB_treat_none = 0)
write.csv(dca, "out/12_culture_dca_data.csv", row.names = FALSE)

show <- c(0.10, 0.15, 0.20, 0.30, 0.40, 0.50)
key <- dca[round(dca$threshold, 2) %in% show, ]
key_out <- data.frame(
  threshold          = round(key$threshold, 2),
  NB_model           = round(key$NB_model, 4),
  NB_current_empiric = round(key$NB_current_empiric, 4),
  NB_treat_all       = round(key$NB_treat_all, 4),
  model_vs_current   = round(key$NB_model - key$NB_current_empiric, 4)
)
write.csv(key_out, "out/12_culture_dca_keythr.csv", row.names = FALSE)
cat("\n===== 培养阳性参照的净获益（关键阈值）=====\n")
print(key_out, row.names = FALSE)

# 模型对培养阳性的判别力（外推）
r_cul <- roc(y, p, quiet = TRUE); ci <- ci.auc(r_cul)
r_abx <- roc(y, as.numeric(abx), quiet = TRUE)
cat(sprintf("\n模型对培养阳性 AUC = %.3f (%.3f-%.3f)\n",
            as.numeric(auc(r_cul)), ci[1], ci[3]))
cat(sprintf("现行经验性用药决策对培养阳性 AUC = %.3f\n", as.numeric(auc(r_abx))))
cat(sprintf("DeLong P = %.3g\n", roc.test(r_cul, r_abx, method="delong")$p.value))

# ---------------------------------------------------------------------
# Fig 7  培养阳性参照 DCA
# ---------------------------------------------------------------------
long <- rbind(
  data.frame(threshold = dca$threshold, NB = dca$NB_model,           strat = "Model-guided"),
  data.frame(threshold = dca$threshold, NB = dca$NB_current_empiric, strat = "Current empiric antibiotics (as delivered)"),
  data.frame(threshold = dca$threshold, NB = dca$NB_treat_all,       strat = "Treat all"),
  data.frame(threshold = dca$threshold, NB = 0,                      strat = "Treat none"))
lev <- c("Model-guided", "Current empiric antibiotics (as delivered)", "Treat all", "Treat none")
long$strat <- factor(long$strat, levels = lev)
ymin <- -0.08
p7 <- ggplot(long, aes(threshold, NB, colour = strat, linetype = strat)) +
  geom_line(linewidth = 0.9) +
  scale_colour_manual(values = c("Model-guided" = pal[1],
                                 "Current empiric antibiotics (as delivered)" = pal[5],
                                 "Treat all" = pal[2],
                                 "Treat none" = "grey45")) +
  scale_linetype_manual(values = c("Model-guided" = 1,
                                   "Current empiric antibiotics (as delivered)" = 4,
                                   "Treat all" = 2,
                                   "Treat none" = 3)) +
  coord_cartesian(xlim = c(0.05, 0.6), ylim = c(ymin, max(long$NB, na.rm = TRUE) * 1.05)) +
  labs(x = "Threshold probability", y = "Net benefit", colour = NULL, linetype = NULL,
       title = "Decision curve analysis referenced to culture-confirmed infection",
       subtitle = sprintf("MIMIC-IV development cohort (n = %d, culture-positive = %d, %.1f%%)",
                          N, sum(y), 100*prev)) + th +
  theme(legend.position = "inside", legend.position.inside = c(0.98, 0.98),
        legend.justification = c(1, 1), legend.text = element_text(size = 8))
ggsave("fig/Fig7_DCA_culture.png", p7, width = 8.4, height = 5.2, dpi = 320)
ggsave("fig/Fig7_DCA_culture.pdf", p7, width = 8.4, height = 5.2)

cat("\n完成。图件 -> fig/Fig7_DCA_culture.png\n")
