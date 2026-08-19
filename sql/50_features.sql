/* =====================================================================
   50_features.sql   建模宽表（MIMIC-IV 内部集）
   原则：
     1) 特征一律取 ICU 入科首 24h（first_day_*），保证"早期判别"时序合理
     2) 严禁标签泄漏：不纳入 sepsis3 / suspicion_of_infection / 抗生素 /
        微生物培养结果 / 感染 ICD 码 等任何构成主标签的成分
     3) SOFA/SAPSII/APSIII 可用（主标签 inf_conf 不含 SOFA）
     4) 先全量纳入，后续 51 脚本按缺失率 >40% 剔除
   ===================================================================== */
\pset border 2
\timing on

/* ---------- 器官支持（首 24h） ---------- */
DROP TABLE IF EXISTS npsle2.fd_support;
CREATE TABLE npsle2.fd_support AS
SELECT c.stay_id,
  MAX(CASE WHEN v.ventilation_status IN ('InvasiveVent','Tracheostomy') THEN 1 ELSE 0 END) AS mv_invasive_24h,
  MAX(CASE WHEN v.ventilation_status IN ('NonInvasiveVent','HFNC')      THEN 1 ELSE 0 END) AS niv_hfnc_24h
FROM npsle2.cohort c
LEFT JOIN mimiciv_derived.ventilation v
       ON v.stay_id = c.stay_id
      AND v.starttime < c.intime + INTERVAL '24 hour'
      AND v.endtime   > c.intime
GROUP BY c.stay_id;
CREATE INDEX ON npsle2.fd_support(stay_id);

DROP TABLE IF EXISTS npsle2.fd_vaso;
CREATE TABLE npsle2.fd_vaso AS
SELECT c.stay_id,
  MAX(CASE WHEN n.stay_id IS NOT NULL THEN 1 ELSE 0 END)  AS vaso_24h,
  MAX(n.norepinephrine_equivalent_dose)                    AS ne_eq_max_24h
FROM npsle2.cohort c
LEFT JOIN mimiciv_derived.norepinephrine_equivalent_dose n
       ON n.stay_id = c.stay_id
      AND n.starttime < c.intime + INTERVAL '24 hour'
      AND n.endtime   > c.intime
GROUP BY c.stay_id;
CREATE INDEX ON npsle2.fd_vaso(stay_id);

/* ---------- 主宽表 ---------- */
DROP TABLE IF EXISTS npsle2.ml_mimic;
CREATE TABLE npsle2.ml_mimic AS
SELECT
  c.stay_id, c.subject_id, c.hadm_id,

  /* ===== 标签 ===== */
  l.inf_conf,                    -- 主标签：感染相关(1) vs 非感染相关(0)
  l.inf_cul, l.inf_sep3,         -- 敏感性标签
  l.abx_early,                   -- 描述用，非预测变量
  c.hospital_expire_flag                                        AS death_hosp,
  CASE WHEN c.dod IS NOT NULL
        AND c.dod <= (c.intime + INTERVAL '90 day')::date THEN 1 ELSE 0 END AS death_90d,
  CASE WHEN c.dod IS NOT NULL
        AND c.dod <= (c.intime + INTERVAL '28 day')::date THEN 1 ELSE 0 END AS death_28d,
  c.los                                                         AS icu_los,

  /* ===== 人口学 / 疾病谱 ===== */
  c.age, c.gender, c.race, c.admission_type,
  c.is_sle, c.is_ssc, c.is_myositis, c.is_sjogren_mctd, c.is_ra, c.is_vasculitis,
  c.is_cns_ctd,

  /* ===== 合并症 ===== */
  ch.charlson_comorbidity_index, ch.congestive_heart_failure, ch.chronic_pulmonary_disease,
  ch.renal_disease, ch.malignant_cancer, ch.diabetes_with_cc, ch.diabetes_without_cc,
  ch.mild_liver_disease, ch.severe_liver_disease, ch.cerebrovascular_disease, ch.dementia,

  /* ===== 生命体征 24h ===== */
  vs.heart_rate_max, vs.heart_rate_mean, vs.sbp_min, vs.mbp_min, vs.mbp_mean,
  vs.resp_rate_max, vs.resp_rate_mean,
  vs.temperature_max, vs.temperature_min, vs.spo2_min,

  /* ===== 神经 ===== */
  g.gcs_min, g.gcs_motor, g.gcs_verbal, g.gcs_eyes,

  /* ===== 血常规 / 炎症相关 ===== */
  lb.wbc_max, lb.wbc_min,
  lb.abs_neutrophils_max, lb.abs_lymphocytes_min, lb.abs_monocytes_max,
  lb.abs_eosinophils_min, lb.bands_max, lb.imm_granulocytes_max,
  lb.platelets_min, lb.hemoglobin_min, lb.hematocrit_min, lb.nrbc_max,

  /* ===== 生化 / 器官功能 ===== */
  lb.creatinine_max, lb.bun_max, lb.sodium_min, lb.sodium_max, lb.potassium_max,
  lb.chloride_min, lb.bicarbonate_min, lb.aniongap_max, lb.glucose_max,
  lb.albumin_min, lb.globulin_max, lb.total_protein_min,
  lb.bilirubin_total_max, lb.alt_max, lb.ast_max, lb.alp_max, lb.ld_ldh_max,
  lb.ck_cpk_max, lb.calcium_min,

  /* ===== 凝血 ===== */
  lb.inr_max, lb.pt_max, lb.ptt_max, lb.fibrinogen_min, lb.d_dimer_max,

  /* ===== 血气 ===== */
  bg.lactate_max, bg.ph_min, bg.pao2fio2ratio_min, bg.baseexcess_min, bg.po2_min, bg.pco2_max,

  /* ===== 尿量 ===== */
  uo.urineoutput,

  /* ===== 评分 ===== */
  so.sofa, so.respiration AS sofa_resp, so.coagulation AS sofa_coag, so.liver AS sofa_liver,
  so.cardiovascular AS sofa_cv, so.cns AS sofa_cns, so.renal AS sofa_renal,
  sp.sapsii, ap.apsiii, oa.oasis,

  /* ===== 器官支持 ===== */
  COALESCE(su.mv_invasive_24h,0) AS mv_invasive_24h,
  COALESCE(su.niv_hfnc_24h,0)    AS niv_hfnc_24h,
  COALESCE(vo.vaso_24h,0)        AS vaso_24h,
  vo.ne_eq_max_24h,
  COALESCE(rr.dialysis_present,0) AS rrt_24h

FROM npsle2.cohort c
JOIN  npsle2.label_main                       l  ON l.stay_id  = c.stay_id
LEFT JOIN mimiciv_derived.charlson            ch ON ch.hadm_id = c.hadm_id
LEFT JOIN mimiciv_derived.first_day_vitalsign vs ON vs.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.first_day_gcs       g  ON g.stay_id  = c.stay_id
LEFT JOIN mimiciv_derived.first_day_lab       lb ON lb.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.first_day_bg        bg ON bg.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.first_day_urine_output uo ON uo.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.first_day_sofa      so ON so.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.sapsii              sp ON sp.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.apsiii              ap ON ap.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.oasis               oa ON oa.stay_id = c.stay_id
LEFT JOIN npsle2.fd_support                   su ON su.stay_id = c.stay_id
LEFT JOIN npsle2.fd_vaso                      vo ON vo.stay_id = c.stay_id
LEFT JOIN mimiciv_derived.first_day_rrt       rr ON rr.stay_id = c.stay_id;

CREATE INDEX ON npsle2.ml_mimic(stay_id);

\echo ''
\echo '=== 宽表规模 ==='
SELECT COUNT(*) AS n_rows,
       (SELECT COUNT(*) FROM information_schema.columns
        WHERE table_schema='npsle2' AND table_name='ml_mimic') AS n_cols
FROM npsle2.ml_mimic;

\echo ''
\echo '=== 标签与结局校验 ==='
SELECT inf_conf, COUNT(*) n,
       SUM(death_hosp) d_hosp, SUM(death_28d) d28, SUM(death_90d) d90,
       SUM(mv_invasive_24h) mv, SUM(vaso_24h) vaso, SUM(rrt_24h) rrt
FROM npsle2.ml_mimic GROUP BY 1 ORDER BY 1;
