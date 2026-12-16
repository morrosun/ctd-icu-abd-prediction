# =====================================================================
# 03_table1_eicu.R
# (1) eICU 外部验证集基线表（按 inf_conf 分组）
# (2) 跨库可比性表（MIMIC 开发集 vs eICU 验证集，总体对照）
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
suppressPackageStartupMessages({library(tableone)})

dev <- readRDS("data/dev.rds"); ext <- readRDS("data/ext.rds")
pv  <- readRDS("data/predictors.rds")

cat_v <- c("female","is_sle","is_ra","is_vasculitis","is_cns_ctd",
           "congestive_heart_failure","chronic_pulmonary_disease","renal_disease",
           "malignant_cancer","diabetes_any","liver_disease","cerebrovascular_disease",
           "mv_invasive_24h","vaso_24h","rrt_24h",
           "fever38","hypotherm","abn_temp","leukocytosis","leukopenia","gcs_severe","aki_cr")
num_v <- setdiff(pv, cat_v)
skew  <- c("wbc_max","wbc_min","creatinine_max","bun_max","glucose_max",
           "bilirubin_total_max","alt_max","ast_max","alp_max","nlr","mlr",
           "log_nlr","urineoutput","temp_dev","shock_index","aniongap_max","lactate_max")

# ---------------- (1) eICU 基线表 ----------------
ext$grp <- factor(ext$inf_conf, 0:1, c("Non-infection","Infection"))
vars1 <- c(pv, "apache_iv", "lactate_max", "death_hosp", "icu_los")
t1 <- CreateTableOne(vars = vars1, strata = "grp", data = ext,
                     factorVars = intersect(c(cat_v,"death_hosp"), vars1), addOverall = TRUE)
p1 <- print(t1, nonnormal = intersect(skew, vars1), showAllLevels = FALSE,
            quote = FALSE, noSpaces = TRUE, printToggle = FALSE, smd = TRUE)
write.csv(p1, "out/Table_eICU_baseline_by_infection.csv")
cat("===== eICU 基线表（按感染分组）=====\n")
print(p1, quote = FALSE)

# ---------------- (2) 跨库可比性 ----------------
common <- intersect(names(dev), names(ext))
common <- setdiff(common, c("id","grp"))
pool <- rbind(
  data.frame(db = "MIMIC-IV (development)", dev[, common]),
  data.frame(db = "eICU-CRD (validation)",  ext[, common])
)
vars2 <- c("inf_conf", pv, "lactate_max", "death_hosp", "icu_los")
vars2 <- intersect(vars2, names(pool))
t2 <- CreateTableOne(vars = vars2, strata = "db", data = pool,
                     factorVars = intersect(c(cat_v,"inf_conf","death_hosp"), vars2))
p2 <- print(t2, nonnormal = intersect(skew, vars2), showAllLevels = FALSE,
            quote = FALSE, noSpaces = TRUE, printToggle = FALSE, smd = TRUE)
write.csv(p2, "out/Table_crossDB_comparability.csv")
cat("\n\n===== 跨库可比性（MIMIC vs eICU）=====\n")
print(p2, quote = FALSE)

# ---------------- (3) 分布漂移量化：SMD > 0.5 的变量 ----------------
smd <- suppressWarnings(as.numeric(attr(p2, "smd")))
if (all(is.na(smd))) smd <- suppressWarnings(as.numeric(p2[, "SMD"]))
drift <- data.frame(row = rownames(p2), SMD = smd)
drift <- drift[!is.na(drift$SMD), ]
drift <- drift[order(-drift$SMD), ]
write.csv(drift, "out/03_跨库分布漂移SMD.csv", row.names = FALSE)
cat("\n===== 跨库分布漂移最大的 15 个变量（SMD）=====\n")
print(head(drift, 15), row.names = FALSE)
