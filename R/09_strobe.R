# =====================================================================
# 09_strobe.R   Figure 1  STROBE 队列纳排流程图（双库并列）
# 数字来源: sql/72_attrition_numbers.sql (MIMIC) / sql/73_eicu_attrition_numbers.sql (eICU)
# 输出: fig/Fig1_STROBE.png / .pdf, out/09_Attrition.csv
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
suppressPackageStartupMessages({library(ggplot2); library(grid)})

# ---------------------------------------------------------------------
# 1. 精确数字（已由 SQL 核实）
# ---------------------------------------------------------------------
att <- data.frame(
  step = c("S0 全部 ICU 住院", "S1 CTD + 急性脑功能障碍", "S2 年龄 >= 18 岁",
           "S3 ICU 住院 >= 24 h", "S4 排除结构性脑损伤", "S5 每患者首次合格 ICU（分析队列）",
           "  其中 CNS-CTD 核心亚组"),
  MIMIC = c(94458, 1154, 1154, 982, 831, 617, 325),
  eICU  = c(200859, 180, 180, 151, 125, 110, 75)
)
excl <- data.frame(
  reason = c("年龄 < 18 岁", "ICU 住院 < 24 h", "结构性脑损伤", "同一患者的重复 ICU 入住"),
  MIMIC  = c(0, 172, 151, 214),
  eICU   = c(0, 29, 26, 15)
)
write.csv(att,  "out/09_Attrition.csv",   row.names = FALSE)
write.csv(excl, "out/09_Exclusions.csv",  row.names = FALSE)
cat("=== Attrition ===\n"); print(att, row.names = FALSE)
cat("\n=== Exclusions ===\n"); print(excl, row.names = FALSE)

# ---------------------------------------------------------------------
# 2. 流程图（base grid 手绘，精确控制版式）
# ---------------------------------------------------------------------
COL_MAIN  <- "#2C5F8A"; COL_EXCL <- "#B4443C"
FILL_MAIN <- "#EDF3F9"; FILL_EXCL <- "#FBEEED"
FILL_DEV  <- "#DCE9F5"; FILL_EXT  <- "#E6F0E4"
COL_EXT   <- "#4A7C3F"

box <- function(x, y, w, h, txt, fill, border, cex = 0.78, fontface = 1) {
  grid.roundrect(x = x, y = y, width = w, height = h, r = unit(2.5, "pt"),
                 gp = gpar(fill = fill, col = border, lwd = 1.15))
  grid.text(txt, x = x, y = y,
            gp = gpar(cex = cex, col = "grey15", fontface = fontface, lineheight = 1.18))
}
arr_v <- function(x, y0, y1, col = "grey40") {
  grid.lines(x = unit(c(x, x), "npc"), y = unit(c(y0, y1), "npc"),
             arrow = arrow(length = unit(1.7, "mm"), type = "closed"),
             gp = gpar(col = col, lwd = 1.05, fill = col))
}
arr_h <- function(x0, x1, y, col = "grey40") {
  grid.lines(x = unit(c(x0, x1), "npc"), y = unit(c(y, y), "npc"),
             arrow = arrow(length = unit(1.7, "mm"), type = "closed"),
             gp = gpar(col = col, lwd = 1.05, fill = col))
}

draw_panel <- function(side, dbname, subttl, n, ex, colmain, fillfinal, labelfinal) {
  # side: "L" or "R"; n = 数字向量(S0..S5, cnsctd); ex = 排除数
  xc <- if (side == "L") 0.27 else 0.77     # 主链 x
  xe <- if (side == "L") 0.485 else 0.985   # 排除框 x（右侧偏移）
  wm <- 0.40; we <- 0.185

  ys <- c(0.905, 0.775, 0.645, 0.515, 0.385, 0.235)   # 6 个主框中心
  hm <- 0.072

  grid.text(dbname, x = xc, y = 0.975, gp = gpar(cex = 1.02, fontface = 2, col = colmain))
  grid.text(subttl, x = xc, y = 0.949, gp = gpar(cex = 0.68, col = "grey40"))

  txts <- c(
    sprintf("%s 全部 ICU 住院\nn = %s", if (side=="L") "MIMIC-IV" else "eICU-CRD",
            format(n[1], big.mark = ",")),
    sprintf("结缔组织病 + 急性脑功能障碍\nn = %s", format(n[2], big.mark = ",")),
    sprintf("年龄 \u2265 18 岁\nn = %s", format(n[3], big.mark = ",")),
    sprintf("ICU 住院时间 \u2265 24 h\nn = %s", format(n[4], big.mark = ",")),
    sprintf("排除结构性脑损伤后\nn = %s", format(n[5], big.mark = ",")),
    sprintf("%s\nn = %s", labelfinal, format(n[6], big.mark = ","))
  )
  fills <- c(rep(FILL_MAIN, 5), fillfinal)
  for (i in seq_along(ys)) {
    box(xc, ys[i], wm, if (i == 6) hm * 1.05 else hm, txts[i], fills[i], colmain,
        cex = if (i == 6) 0.80 else 0.76, fontface = if (i == 6) 2 else 1)
    if (i < length(ys)) arr_v(xc, ys[i] - hm/2, ys[i+1] + hm/2)
  }

  # 排除框（挂在 2->3, 3->4, 4->5, 5->6 之间）
  exl <- list(
    list(y = mean(ys[2:3]), t = sprintf("排除 年龄 < 18 岁\nn = %d", ex[1])),
    list(y = mean(ys[3:4]), t = sprintf("排除 ICU < 24 h\nn = %d", ex[2])),
    list(y = mean(ys[4:5]), t = sprintf("排除 结构性脑损伤\u1D43\nn = %d", ex[3])),
    list(y = mean(ys[5:6]), t = sprintf("排除 同一患者重复入住\nn = %d", ex[4]))
  )
  for (e in exl) {
    arr_h(xc, xe - we/2, e$y)
    box(xe, e$y, we, 0.058, e$t, FILL_EXCL, COL_EXCL, cex = 0.62)
  }
}

png("fig/Fig1_STROBE.png", width = 3400, height = 2450, res = 300)
grid.newpage()
pushViewport(viewport(x = 0.5, y = 0.5, width = 0.98, height = 0.98))

# ---- 两侧队列 ----
draw_panel("L", "开发队列  Development cohort", "MIMIC-IV v2.2 (2008\u20132022, single centre)",
           att$MIMIC, excl$MIMIC, COL_MAIN, FILL_DEV, "分析队列（全 CTD）")
draw_panel("R", "外部验证队列  External validation", "eICU-CRD v2.0 (2014\u20132015, 44 hospitals)",
           att$eICU, excl$eICU, COL_EXT, FILL_EXT, "外部验证队列")

# ---- 底部：标签划分 ----
yL <- 0.235; hm <- 0.072
for (side in c("L", "R")) {
  xc <- if (side == "L") 0.27 else 0.77
  cm <- if (side == "L") COL_MAIN else COL_EXT
  arr_v(xc, yL - hm*0.55, 0.155)
  if (side == "L") {
    box(xc - 0.115, 0.115, 0.20, 0.070,
        "\u611F\u67D3\u76F8\u5173\nn = 374 (60.6%)", "#F5E3DE", cm, cex = 0.72, fontface = 2)
    box(xc + 0.115, 0.115, 0.20, 0.070,
        "\u975E\u611F\u67D3\u76F8\u5173\nn = 243 (39.4%)", "#E2ECE3", cm, cex = 0.72, fontface = 2)
    grid.lines(x = unit(c(xc-0.115, xc+0.115), "npc"), y = unit(c(0.155,0.155), "npc"),
               gp = gpar(col = "grey40", lwd = 1.05))
    grid.lines(x = unit(c(xc-0.115, xc-0.115), "npc"), y = unit(c(0.155,0.150), "npc"),
               arrow = arrow(length=unit(1.7,"mm"), type="closed"), gp = gpar(col="grey40", fill="grey40"))
    grid.lines(x = unit(c(xc+0.115, xc+0.115), "npc"), y = unit(c(0.155,0.150), "npc"),
               arrow = arrow(length=unit(1.7,"mm"), type="closed"), gp = gpar(col="grey40", fill="grey40"))
  } else {
    box(xc - 0.115, 0.115, 0.20, 0.070,
        "\u611F\u67D3\u76F8\u5173\nn = 40 (36.4%)", "#F5E3DE", cm, cex = 0.72, fontface = 2)
    box(xc + 0.115, 0.115, 0.20, 0.070,
        "\u975E\u611F\u67D3\u76F8\u5173\nn = 70 (63.6%)", "#E2ECE3", cm, cex = 0.72, fontface = 2)
    grid.lines(x = unit(c(xc-0.115, xc+0.115), "npc"), y = unit(c(0.155,0.155), "npc"),
               gp = gpar(col = "grey40", lwd = 1.05))
    grid.lines(x = unit(c(xc-0.115, xc-0.115), "npc"), y = unit(c(0.155,0.150), "npc"),
               arrow = arrow(length=unit(1.7,"mm"), type="closed"), gp = gpar(col="grey40", fill="grey40"))
    grid.lines(x = unit(c(xc+0.115, xc+0.115), "npc"), y = unit(c(0.155,0.150), "npc"),
               arrow = arrow(length=unit(1.7,"mm"), type="closed"), gp = gpar(col="grey40", fill="grey40"))
  }
}

# ---- 中央分隔线 ----
grid.lines(x = unit(c(0.525, 0.525), "npc"), y = unit(c(0.055, 0.995), "npc"),
           gp = gpar(col = "grey82", lwd = 1, lty = 2))

# ---- 脚注 ----
grid.text(paste0(
  "\u1D43 \u7ED3\u6784\u6027\u8111\u635F\u4F24\uFF1A\u8111\u5352\u4E2D\u3001\u98A2\u5185\u51FA\u8840\u3001\u849B\u4E0B/\u786C\u819C\u5916\u8840\u80BF\u3001\u989C\u8111\u635F\u4F24\u3001\u989C\u5185\u5360\u4F4D\u3001\u795E\u7ECF\u5916\u79D1\u672F\u540E\u3002",
  "\n\u611F\u67D3\u76F8\u5173\u5B9A\u4E49\uFF1AICU \u5165\u79D1 \u221224 h \u81F3 +72 h \u5185\u5FAE\u751F\u7269\u57F9\u517B\u9633\u6027\uFF0C\u6216\uFF08\u786E\u8BCA\u611F\u67D3\u7EFC\u5408\u5F81\u8BCA\u65AD \u4E14 \u221224 h \u81F3 +48 h \u5185\u7ECF\u9A8C\u6027\u6297\u83CC\u836F\u7269\uFF09\u3002",
  "\n\u9884\u6D4B\u53D8\u91CF\u5747\u53D6\u81EA ICU \u5165\u79D1\u540E\u9996\u4E2A 24 h\uFF0C\u4E0D\u5305\u542B SOFA/sepsis-3\u3001\u6297\u83CC\u836F\u7269\u3001\u57F9\u517B\u53CA\u611F\u67D3\u7F16\u7801\uFF08\u9632\u6807\u7B7E\u6CC4\u6F0F\uFF09\u3002"),
  x = 0.02, y = 0.030, just = c("left", "center"),
  gp = gpar(cex = 0.60, col = "grey35", lineheight = 1.35))

popViewport()
invisible(dev.off())

# PDF 版本（同一绘制逻辑）
pdf("fig/Fig1_STROBE.pdf", width = 11.3, height = 8.2)
grid.newpage()
pushViewport(viewport(x = 0.5, y = 0.5, width = 0.98, height = 0.98))
draw_panel("L", "开发队列  Development cohort", "MIMIC-IV v2.2 (2008\u20132022, single centre)",
           att$MIMIC, excl$MIMIC, COL_MAIN, FILL_DEV, "分析队列（全 CTD）")
draw_panel("R", "外部验证队列  External validation", "eICU-CRD v2.0 (2014\u20132015, 44 hospitals)",
           att$eICU, excl$eICU, COL_EXT, FILL_EXT, "外部验证队列")
for (side in c("L", "R")) {
  xc <- if (side == "L") 0.27 else 0.77
  cm <- if (side == "L") COL_MAIN else COL_EXT
  lab1 <- if (side == "L") "\u611F\u67D3\u76F8\u5173\nn = 374 (60.6%)" else "\u611F\u67D3\u76F8\u5173\nn = 40 (36.4%)"
  lab2 <- if (side == "L") "\u975E\u611F\u67D3\u76F8\u5173\nn = 243 (39.4%)" else "\u975E\u611F\u67D3\u76F8\u5173\nn = 70 (63.6%)"
  arr_v(xc, 0.235 - 0.072*0.55, 0.155)
  box(xc - 0.115, 0.115, 0.20, 0.070, lab1, "#F5E3DE", cm, cex = 0.72, fontface = 2)
  box(xc + 0.115, 0.115, 0.20, 0.070, lab2, "#E2ECE3", cm, cex = 0.72, fontface = 2)
  grid.lines(x = unit(c(xc-0.115, xc+0.115), "npc"), y = unit(c(0.155,0.155), "npc"),
             gp = gpar(col = "grey40", lwd = 1.05))
  for (dx in c(-0.115, 0.115))
    grid.lines(x = unit(c(xc+dx, xc+dx), "npc"), y = unit(c(0.155,0.150), "npc"),
               arrow = arrow(length=unit(1.7,"mm"), type="closed"), gp = gpar(col="grey40", fill="grey40"))
}
grid.lines(x = unit(c(0.525, 0.525), "npc"), y = unit(c(0.055, 0.995), "npc"),
           gp = gpar(col = "grey82", lwd = 1, lty = 2))
grid.text(paste0(
  "\u1D43 \u7ED3\u6784\u6027\u8111\u635F\u4F24\uFF1A\u8111\u5352\u4E2D\u3001\u98A2\u5185\u51FA\u8840\u3001\u849B\u4E0B/\u786C\u819C\u5916\u8840\u80BF\u3001\u989C\u8111\u635F\u4F24\u3001\u989C\u5185\u5360\u4F4D\u3001\u795E\u7ECF\u5916\u79D1\u672F\u540E\u3002",
  "\n\u611F\u67D3\u76F8\u5173\u5B9A\u4E49\uFF1AICU \u5165\u79D1 \u221224 h \u81F3 +72 h \u5185\u5FAE\u751F\u7269\u57F9\u517B\u9633\u6027\uFF0C\u6216\uFF08\u786E\u8BCA\u611F\u67D3\u7EFC\u5408\u5F81\u8BCA\u65AD \u4E14 \u221224 h \u81F3 +48 h \u5185\u7ECF\u9A8C\u6027\u6297\u83CC\u836F\u7269\uFF09\u3002",
  "\n\u9884\u6D4B\u53D8\u91CF\u5747\u53D6\u81EA ICU \u5165\u79D1\u540E\u9996\u4E2A 24 h\uFF0C\u4E0D\u5305\u542B SOFA/sepsis-3\u3001\u6297\u83CC\u836F\u7269\u3001\u57F9\u517B\u53CA\u611F\u67D3\u7F16\u7801\uFF08\u9632\u6807\u7B7E\u6CC4\u6F0F\uFF09\u3002"),
  x = 0.02, y = 0.030, just = c("left", "center"),
  gp = gpar(cex = 0.60, col = "grey35", lineheight = 1.35))
popViewport()
invisible(dev.off())

cat("\nFig1_STROBE 已输出。\n")
