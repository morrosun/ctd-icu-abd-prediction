/* 52_final_set.sql —— 最终建模集：剔除缺失>40%，追加炎症衍生指数 */
\pset border 2

DROP TABLE IF EXISTS npsle2.ml_final;
CREATE TABLE npsle2.ml_final AS
SELECT
  stay_id, subject_id, hadm_id,
  /* 标签与结局 */
  inf_conf, inf_cul, inf_sep3, abx_early,
  death_hosp, death_28d, death_90d, icu_los,
  /* 人口学/疾病谱 */
  age, gender, race, admission_type,
  is_sle, is_ssc, is_myositis, is_sjogren_mctd, is_ra, is_vasculitis, is_cns_ctd,
  /* 合并症 */
  charlson_comorbidity_index, congestive_heart_failure, chronic_pulmonary_disease,
  renal_disease, malignant_cancer, diabetes_with_cc, diabetes_without_cc,
  mild_liver_disease, severe_liver_disease, cerebrovascular_disease, dementia,
  /* 生命体征 */
  heart_rate_max, heart_rate_mean, sbp_min, mbp_min, mbp_mean,
  resp_rate_max, resp_rate_mean, temperature_max, temperature_min, spo2_min,
  /* 神经 */
  gcs_min, gcs_motor, gcs_verbal, gcs_eyes,
  /* 血常规 */
  wbc_max, wbc_min, abs_neutrophils_max, abs_lymphocytes_min, abs_monocytes_max,
  abs_eosinophils_min, platelets_min, hemoglobin_min, hematocrit_min,
  /* 生化 */
  creatinine_max, bun_max, sodium_min, sodium_max, potassium_max, chloride_min,
  bicarbonate_min, aniongap_max, glucose_max, calcium_min,
  bilirubin_total_max, alt_max, ast_max, alp_max,
  /* 凝血 */
  inr_max, pt_max, ptt_max,
  /* 血气 */
  lactate_max, ph_min, baseexcess_min, po2_min, pco2_max,
  /* 尿量 */
  urineoutput,
  /* 评分 */
  sofa, sofa_coag, sofa_liver, sofa_cv, sofa_cns, sofa_renal, sapsii, apsiii, oasis,
  /* 器官支持 */
  mv_invasive_24h, niv_hfnc_24h, vaso_24h, rrt_24h,

  /* ===== 衍生炎症指数 ===== */
  ROUND((abs_neutrophils_max / NULLIF(abs_lymphocytes_min,0))::numeric, 2) AS nlr,
  ROUND((platelets_min       / NULLIF(abs_lymphocytes_min,0))::numeric, 2) AS plr,
  ROUND((abs_monocytes_max   / NULLIF(abs_lymphocytes_min,0))::numeric, 2) AS mlr,
  ROUND((platelets_min * abs_neutrophils_max
         / NULLIF(abs_lymphocytes_min,0))::numeric, 1)                      AS sii,
  /* 体温异常幅度（发热或低体温均提示感染） */
  ROUND(GREATEST(ABS(temperature_max - 37.0), ABS(temperature_min - 37.0))::numeric,2) AS temp_dev,
  /* 休克指数 */
  ROUND((heart_rate_max / NULLIF(sbp_min,0))::numeric, 2)                   AS shock_index
FROM npsle2.ml_mimic;

CREATE INDEX ON npsle2.ml_final(stay_id);

\echo '=== 最终建模集 ==='
SELECT COUNT(*) AS n,
       (SELECT COUNT(*) FROM information_schema.columns
        WHERE table_schema='npsle2' AND table_name='ml_final') AS n_cols
FROM npsle2.ml_final;

\echo ''
\echo '=== 衍生指数缺失率 ==='
SELECT
  ROUND(100.0*SUM(CASE WHEN nlr IS NULL THEN 1 ELSE 0 END)/COUNT(*),1)         AS nlr_miss,
  ROUND(100.0*SUM(CASE WHEN sii IS NULL THEN 1 ELSE 0 END)/COUNT(*),1)         AS sii_miss,
  ROUND(100.0*SUM(CASE WHEN shock_index IS NULL THEN 1 ELSE 0 END)/COUNT(*),1) AS si_miss,
  ROUND(100.0*SUM(CASE WHEN temp_dev IS NULL THEN 1 ELSE 0 END)/COUNT(*),1)    AS td_miss
FROM npsle2.ml_final;

\echo ''
\echo '=== 炎症指数在两组的中位数（初步信号）==='
SELECT inf_conf, COUNT(*) n,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY nlr)::numeric,2)          AS nlr_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY wbc_max)::numeric,1)      AS wbc_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY temperature_max)::numeric,1) AS tmax_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY lactate_max)::numeric,2)  AS lac_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY sofa)::numeric,1)         AS sofa_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY gcs_min)::numeric,1)      AS gcs_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY platelets_min)::numeric,0) AS plt_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY creatinine_max)::numeric,2) AS cr_med
FROM npsle2.ml_final GROUP BY 1 ORDER BY 1;
