# =====================================================================
# 01_table1.R  基线特征表 + 单因素比较（MIMIC-IV 内部集，n=617）
# 主标签 inf_conf: 感染相关(1, n=374) vs 非感染相关(0, n=243)
# =====================================================================
suppressPackageStartupMessages({
  library(data.table); library(tableone)
})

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
dir.create("out", showWarnings = FALSE)
dir.create("fig", showWarnings = FALSE)

d <- fread("data/mimic_final.csv")
cat("读入:", nrow(d), "行 x", ncol(d), "列\n\n")

# ---------- 变量整理 ----------
d[, gender := factor(gender, levels = c("F","M"))]
d[, race_grp := fifelse(grepl("WHITE", race, ignore.case=TRUE), "White",
                fifelse(grepl("BLACK", race, ignore.case=TRUE), "Black",
                fifelse(grepl("HISPANIC", race, ignore.case=TRUE), "Hispanic",
                fifelse(grepl("ASIAN", race, ignore.case=TRUE), "Asian", "Other"))))]
d[, race_grp := factor(race_grp, levels=c("White","Black","Hispanic","Asian","Other"))]
d[, adm_urgent := as.integer(grepl("URGENT|EMER", admission_type, ignore.case=TRUE))]

# CTD 类型（互斥优先级：SLE > 血管炎 > 肌炎 > 硬皮 > 干燥/MCTD > RA）
d[, ctd_type := fifelse(is_sle==1, "SLE",
                fifelse(is_vasculitis==1, "Vasculitis",
                fifelse(is_myositis==1, "Myositis",
                fifelse(is_ssc==1, "SSc",
                fifelse(is_sjogren_mctd==1, "Sjogren/MCTD", "RA")))))]
d[, ctd_type := factor(ctd_type,
     levels=c("SLE","Vasculitis","Myositis","SSc","Sjogren/MCTD","RA"))]

d[, inf_conf_f := factor(inf_conf, levels=c(0,1),
                         labels=c("Non-infection-related","Infection-related"))]

# ---------- 变量分组 ----------
vars_demo <- c("age","gender","race_grp","adm_urgent","ctd_type",
               "charlson_comorbidity_index","congestive_heart_failure",
               "chronic_pulmonary_disease","renal_disease","malignant_cancer",
               "diabetes_with_cc","severe_liver_disease","cerebrovascular_disease","dementia")

vars_vital <- c("heart_rate_max","heart_rate_mean","sbp_min","mbp_min",
                "resp_rate_max","temperature_max","temperature_min","temp_dev",
                "spo2_min","shock_index")

vars_neuro <- c("gcs_min","gcs_motor","gcs_verbal","gcs_eyes")

vars_lab <- c("wbc_max","wbc_min","abs_neutrophils_max","abs_lymphocytes_min",
              "abs_monocytes_max","abs_eosinophils_min","nlr","plr","mlr","sii",
              "platelets_min","hemoglobin_min","creatinine_max","bun_max",
              "sodium_min","sodium_max","potassium_max","chloride_min",
              "bicarbonate_min","aniongap_max","glucose_max","calcium_min",
              "bilirubin_total_max","alt_max","ast_max","alp_max",
              "inr_max","pt_max","ptt_max",
              "lactate_max","ph_min","baseexcess_min","po2_min","pco2_max","urineoutput")

vars_score <- c("sofa","sofa_coag","sofa_liver","sofa_cv","sofa_cns","sofa_renal",
                "sapsii","apsiii","oasis")

vars_supp <- c("mv_invasive_24h","niv_hfnc_24h","vaso_24h","rrt_24h")

vars_out  <- c("death_hosp","death_28d","death_90d","icu_los","abx_early")

all_vars <- c(vars_demo, vars_vital, vars_neuro, vars_lab, vars_score, vars_supp, vars_out)

fac_vars <- c("gender","race_grp","adm_urgent","ctd_type",
              "congestive_heart_failure","chronic_pulmonary_disease","renal_disease",
              "malignant_cancer","diabetes_with_cc","severe_liver_disease",
              "cerebrovascular_disease","dementia",
              "mv_invasive_24h","niv_hfnc_24h","vaso_24h","rrt_24h",
              "death_hosp","death_28d","death_90d","abx_early")

# 偏态变量 -> 非参数检验 + 中位数(IQR)
skewed <- c("nlr","plr","mlr","sii","creatinine_max","bun_max","bilirubin_total_max",
            "alt_max","ast_max","alp_max","lactate_max","inr_max","pt_max","ptt_max",
            "glucose_max","urineoutput","icu_los","abs_neutrophils_max",
            "abs_lymphocytes_min","abs_monocytes_max","abs_eosinophils_min",
            "wbc_max","wbc_min","aniongap_max","sapsii","apsiii","oasis","sofa",
            "sofa_coag","sofa_liver","sofa_cv","sofa_cns","sofa_renal",
            "gcs_min","gcs_motor","gcs_verbal","gcs_eyes","shock_index","temp_dev",
            "charlson_comorbidity_index")

tab <- CreateTableOne(vars = all_vars, strata = "inf_conf_f",
                      data = d, factorVars = fac_vars, addOverall = TRUE)

out <- print(tab, nonnormal = skewed, showAllLevels = TRUE,
             quote = FALSE, noSpaces = TRUE, printToggle = FALSE,
             contDigits = 2, catDigits = 1, pDigits = 4)

write.csv(out, "out/Table1_baseline_by_infection.csv", fileEncoding = "UTF-8")
cat("已输出: out/Table1_baseline_by_infection.csv\n\n")

# ---------- 控制台打印关键部分 ----------
cat("=========== TABLE 1（节选：P<0.05 的变量）===========\n")
pcol <- out[, "p"]
pnum <- suppressWarnings(as.numeric(gsub("[<>]", "", pcol)))
sig  <- which(!is.na(pnum) & pnum < 0.05)
print(out[sig, c("level","Overall","Non-infection-related","Infection-related","p")],
      quote = FALSE)

cat("\n\n=========== 无差异变量（P>=0.10，临床上'看起来该有差异'的）===========\n")
ns <- which(!is.na(pnum) & pnum >= 0.10)
key_ns <- intersect(rownames(out)[ns],
                    c("temperature_max (median [IQR])","temperature_min (median [IQR])",
                      "lactate_max (median [IQR])","gcs_min (median [IQR])",
                      "wbc_max (median [IQR])","temp_dev (median [IQR])",
                      "heart_rate_max (mean (SD))","resp_rate_max (mean (SD))"))
if (length(ns)) print(out[ns, c("level","Non-infection-related","Infection-related","p")],
                      quote = FALSE)

saveRDS(d, "data/d_mimic.rds")
cat("\n已保存: data/d_mimic.rds\n")
