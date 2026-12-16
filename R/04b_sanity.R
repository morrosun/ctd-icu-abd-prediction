# 04b_sanity.R  关键系数方向的粗关联核查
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
dev <- readRDS("data/dev.rds"); ext <- readRDS("data/ext.rds")

chk <- function(d, v, lab) {
  t <- table(d[[v]], d$inf_conf)
  if (nrow(t) < 2) return(invisible())
  p <- suppressWarnings(fisher.test(t)$p.value)
  cat(sprintf("%-14s %-22s  0->感染率 %5.1f%% (n=%d) | 1->感染率 %5.1f%% (n=%d)  P=%.4f\n",
              lab, v, 100*t[1,2]/sum(t[1,]), sum(t[1,]),
              100*t[2,2]/sum(t[2,]), sum(t[2,]), p))
}
cat("===== MIMIC-IV (n=617) =====\n")
for (v in c("is_sle","is_ra","is_vasculitis","is_cns_ctd","fever38","hypotherm",
            "leukocytosis","leukopenia","vaso_24h","mv_invasive_24h","rrt_24h"))
  chk(dev, v, "MIMIC")

cat("\n===== eICU-CRD (n=110) =====\n")
for (v in c("is_sle","is_ra","is_vasculitis","is_cns_ctd","fever38","hypotherm",
            "leukocytosis","leukopenia","vaso_24h","mv_invasive_24h","rrt_24h"))
  chk(ext, v, "eICU")

cat("\n===== MIMIC 结缔组织病种 x 感染 交叉表 =====\n")
tt <- with(dev, table(SLE = is_sle, Infection = inf_conf)); print(tt)
cat(sprintf("SLE 组感染率 %.1f%%  vs 非SLE %.1f%%,  OR = %.2f\n",
            100*tt[2,2]/sum(tt[2,]), 100*tt[1,2]/sum(tt[1,]),
            (tt[2,2]/tt[2,1])/(tt[1,2]/tt[1,1])))

cat("\n===== SLE 患者的年龄/免疫抑制背景（解释混杂）=====\n")
cat(sprintf("SLE 组年龄 %.1f±%.1f;  非SLE 组 %.1f±%.1f;  P=%.3g\n",
            mean(dev$age[dev$is_sle==1]), sd(dev$age[dev$is_sle==1]),
            mean(dev$age[dev$is_sle==0]), sd(dev$age[dev$is_sle==0]),
            t.test(age ~ is_sle, data=dev)$p.value))
cat(sprintf("SLE 组肾病 %.1f%%; 非SLE %.1f%%\n",
            100*mean(dev$renal_disease[dev$is_sle==1]),
            100*mean(dev$renal_disease[dev$is_sle==0])))

cat("\n===== 体温三分类与感染率（U 型验证）=====\n")
dev$tcat <- cut(dev$temperature_max, c(-Inf,37,37.5,38,38.5,Inf),
                labels=c("<37","37-37.5","37.5-38","38-38.5",">=38.5"))
print(round(100*prop.table(table(dev$tcat, dev$inf_conf),1)[,2],1))
dev$tmincat <- cut(dev$temperature_min, c(-Inf,35.5,36,36.5,Inf),
                   labels=c("<35.5","35.5-36","36-36.5",">=36.5"))
cat("\n最低体温分层的感染率(%):\n")
print(round(100*prop.table(table(dev$tmincat, dev$inf_conf),1)[,2],1))
