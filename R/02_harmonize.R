# =====================================================================
# 02_harmonize.R
# 跨库变量对齐（MIMIC-IV 开发集 617 / eICU 外部验证集 110）
# 输出: data/dev.rds, data/ext.rds, out/02_变量对齐与缺失.csv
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
options(stringsAsFactors = FALSE)
suppressPackageStartupMessages({library(dplyr)})

m <- read.csv("data/mimic_final.csv", na.strings = c("", "NA"))
e <- read.csv("data/eicu_final.csv",  na.strings = c("", "NA"))
cat(sprintf("MIMIC: %d x %d | eICU: %d x %d\n", nrow(m), ncol(m), nrow(e), ncol(e)))

# ---------------------------------------------------------------------
# 1. MIMIC 侧派生：合并糖尿病/肝病，使之与 eICU 的粗分类可比
# ---------------------------------------------------------------------
m$diabetes_any  <- as.integer(m$diabetes_with_cc == 1 | m$diabetes_without_cc == 1)
m$liver_disease <- as.integer(m$mild_liver_disease == 1 | m$severe_liver_disease == 1)

# eICU 年龄字段为文本 '> 89' 已在 SQL 处理为数值；再保险
e$age <- suppressWarnings(as.numeric(e$age))

# 性别统一为 Female = 1
m$female <- as.integer(toupper(substr(m$gender, 1, 1)) == "F")
e$female <- as.integer(toupper(substr(e$gender, 1, 1)) == "F")

# ---------------------------------------------------------------------
# 2. 共同候选预测变量（严禁泄漏：不含抗生素/培养/感染诊断/SOFA-sepsis3）
#    仅纳入两库都能算、且两库缺失率均 <40% 的变量
# ---------------------------------------------------------------------
# 已剔除的变量及理由（测量尺度漂移 / 单位不可比 / 双库高缺失 / 冗余）：
#   spo2_min      : eICU q5min 连续监护抓取瞬时低值，均值 82.0 vs MIMIC 90.4（SMD>0.8）
#   aniongap_max  : 两库计算口径不同（13 vs 17）
#   mlr           : eICU 为百分比比值，与 MIMIC 绝对值比值不可比（0.89 vs 0.60, P<0.001）
#   alt/ast/alp   : 双库缺失均 28~36%
#   gcs_motor/verbal/eyes : eICU 缺失 30.9% 且与 gcs_min 高度冗余
#   is_sle        : 在 MIMIC 与感染显著相关（OR 1.99）但在 eICU 完全未复现（P=0.69），
#                   系单中心转诊偏倚所致，跨库不可推广 -> 移出候选预测变量集，
#                   仅保留为亚组标识与描述变量；纳入后的影响见 05 反向敏感性分析
common_vars <- c(
  # 人口学
  "age", "female",
  # 结缔组织病谱
  "is_ra", "is_vasculitis", "is_cns_ctd",
  # 合并症
  "congestive_heart_failure", "chronic_pulmonary_disease", "renal_disease",
  "malignant_cancer", "diabetes_any", "liver_disease", "cerebrovascular_disease",
  # 生命体征
  "heart_rate_max", "heart_rate_mean", "sbp_min", "mbp_min", "mbp_mean",
  "resp_rate_max", "resp_rate_mean", "temperature_max", "temperature_min",
  # 神经
  "gcs_min",
  # 实验室
  "wbc_max", "wbc_min", "platelets_min", "hemoglobin_min",
  "creatinine_max", "bun_max", "sodium_min", "sodium_max", "potassium_max",
  "chloride_min", "bicarbonate_min", "glucose_max", "calcium_min",
  "bilirubin_total_max",
  # 器官支持
  "mv_invasive_24h", "vaso_24h", "rrt_24h", "urineoutput",
  # 衍生
  "temp_dev", "shock_index"
)

stopifnot(all(common_vars %in% names(m)))
stopifnot(all(common_vars %in% names(e)))

# 派生变量：温度与白细胞呈 U 型关系，线性项无法刻画，故保留二分类
add_derived <- function(d) {
  d$fever38     <- as.integer(d$temperature_max >= 38.0)
  d$hypotherm   <- as.integer(d$temperature_min <  36.0)
  d$abn_temp    <- as.integer(d$temperature_max >= 38.0 | d$temperature_min < 36.0)
  d$leukocytosis<- as.integer(d$wbc_max >= 12)
  d$leukopenia  <- as.integer(d$wbc_min <  4)
  d$gcs_severe  <- as.integer(d$gcs_min <= 8)
  d$aki_cr      <- as.integer(d$creatinine_max >= 1.5)
  d$log_nlr     <- log(pmax(d$nlr, 0.1))
  d
}
m <- add_derived(m); e <- add_derived(e)
# 进入建模的派生变量（abn_temp / gcs_severe / aki_cr 与连续项冗余，仅用于描述）
derived_bin <- c("fever38", "hypotherm", "leukocytosis", "leukopenia", "log_nlr")

# ---------------------------------------------------------------------
# 3. 缺失率对照
# ---------------------------------------------------------------------
allv <- c(common_vars, derived_bin)
miss_tab <- data.frame(
  variable  = allv,
  miss_mimic= sapply(allv, function(v) round(100*mean(is.na(m[[v]])),1)),
  miss_eicu = sapply(allv, function(v) round(100*mean(is.na(e[[v]])),1))
)
miss_tab$max_miss <- pmax(miss_tab$miss_mimic, miss_tab$miss_eicu)
miss_tab <- miss_tab[order(-miss_tab$max_miss), ]
write.csv(miss_tab, "out/02_变量对齐与缺失.csv", row.names = FALSE)

cat("\n===== 任一库缺失 >20% 的变量 =====\n")
print(miss_tab[miss_tab$max_miss > 20, ], row.names = FALSE)

cat("\n===== 全部变量缺失情况（前 20）=====\n")
print(head(miss_tab, 20), row.names = FALSE)

# ---------------------------------------------------------------------
# 4. 构建建模数据框
# ---------------------------------------------------------------------
extra_desc <- c("abn_temp","gcs_severe","aki_cr","nlr","mlr","spo2_min","aniongap_max")
dev <- m[, c("stay_id", "inf_conf", "inf_cul", "abx_early",
             "death_hosp", "death_28d", "death_90d", "icu_los",
             "is_sle", "sofa", "sofa_cns", "sapsii", "apsiii", "oasis", "lactate_max",
             "charlson_comorbidity_index", allv, extra_desc)]
names(dev)[names(dev)=="stay_id"] <- "id"
dev <- dev[, !duplicated(names(dev))]

ext <- e[, c("patientunitstayid", "hospitalid", "inf_conf", "abx_early",
             "death_hosp", "icu_los",
             "is_sle", "apache_iv", "lactate_max", allv, extra_desc)]
names(ext)[names(ext)=="patientunitstayid"] <- "id"
ext <- ext[, !duplicated(names(ext))]

attr(dev, "predictors") <- allv
attr(ext, "predictors") <- allv
saveRDS(dev, "data/dev.rds"); saveRDS(ext, "data/ext.rds")
saveRDS(allv, "data/predictors.rds")

cat(sprintf("\n开发集 dev: %d x %d  (事件 inf_conf=1: %d, %.1f%%)\n",
            nrow(dev), ncol(dev), sum(dev$inf_conf), 100*mean(dev$inf_conf)))
cat(sprintf("验证集 ext: %d x %d  (事件 inf_conf=1: %d, %.1f%%)\n",
            nrow(ext), ncol(ext), sum(ext$inf_conf), 100*mean(ext$inf_conf)))
cat(sprintf("候选预测变量: %d 个\n", length(allv)))
cat(sprintf("EPV（少数类 %d / 变量 %d）= %.1f\n",
            min(table(dev$inf_conf)), length(allv), min(table(dev$inf_conf))/length(allv)))
