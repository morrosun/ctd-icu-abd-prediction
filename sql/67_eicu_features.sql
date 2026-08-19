/* =====================================================================
   67_eicu_features.sql  eICU 特征提取（首24h，变量名与 MIMIC 对齐）
   窗口：实验室 -360~1440 min；生命体征/GCS 0~1440 min
   ===================================================================== */
\set ON_ERROR_STOP on
\pset border 2

/* ---------- 实验室 ---------- */
DROP TABLE IF EXISTS npsle2.fd_lab CASCADE;
CREATE TABLE npsle2.fd_lab AS
SELECT c.patientunitstayid,
  MAX(CASE WHEN l.labname='WBC x 1000'       AND l.labresult BETWEEN 0.1 AND 200  THEN l.labresult END) AS wbc_max,
  MIN(CASE WHEN l.labname='WBC x 1000'       AND l.labresult BETWEEN 0.1 AND 200  THEN l.labresult END) AS wbc_min,
  MAX(CASE WHEN l.labname='-polys'           AND l.labresult BETWEEN 0   AND 100  THEN l.labresult END) AS neut_pct_max,
  MIN(CASE WHEN l.labname='-lymphs'          AND l.labresult BETWEEN 0   AND 100  THEN l.labresult END) AS lymph_pct_min,
  MAX(CASE WHEN l.labname='-monos'           AND l.labresult BETWEEN 0   AND 100  THEN l.labresult END) AS mono_pct_max,
  MIN(CASE WHEN l.labname='-eos'             AND l.labresult BETWEEN 0   AND 100  THEN l.labresult END) AS eos_pct_min,
  MIN(CASE WHEN l.labname='platelets x 1000' AND l.labresult BETWEEN 1   AND 2000 THEN l.labresult END) AS platelets_min,
  MIN(CASE WHEN l.labname='Hgb'              AND l.labresult BETWEEN 2   AND 25   THEN l.labresult END) AS hemoglobin_min,
  MAX(CASE WHEN l.labname='creatinine'       AND l.labresult BETWEEN 0.1 AND 30   THEN l.labresult END) AS creatinine_max,
  MAX(CASE WHEN l.labname='BUN'              AND l.labresult BETWEEN 1   AND 250  THEN l.labresult END) AS bun_max,
  MIN(CASE WHEN l.labname='sodium'           AND l.labresult BETWEEN 100 AND 180  THEN l.labresult END) AS sodium_min,
  MAX(CASE WHEN l.labname='sodium'           AND l.labresult BETWEEN 100 AND 180  THEN l.labresult END) AS sodium_max,
  MAX(CASE WHEN l.labname='potassium'        AND l.labresult BETWEEN 1   AND 12   THEN l.labresult END) AS potassium_max,
  MIN(CASE WHEN l.labname='chloride'         AND l.labresult BETWEEN 60  AND 150  THEN l.labresult END) AS chloride_min,
  MIN(CASE WHEN l.labname='bicarbonate'      AND l.labresult BETWEEN 3   AND 60   THEN l.labresult END) AS bicarbonate_min,
  MAX(CASE WHEN l.labname='anion gap'        AND l.labresult BETWEEN 0   AND 60   THEN l.labresult END) AS aniongap_max,
  MAX(CASE WHEN l.labname='glucose'          AND l.labresult BETWEEN 10  AND 1500 THEN l.labresult END) AS glucose_max,
  MIN(CASE WHEN l.labname='calcium'          AND l.labresult BETWEEN 2   AND 20   THEN l.labresult END) AS calcium_min,
  MAX(CASE WHEN l.labname='total bilirubin'  AND l.labresult BETWEEN 0   AND 60   THEN l.labresult END) AS bilirubin_total_max,
  MAX(CASE WHEN l.labname='ALT (SGPT)'       AND l.labresult BETWEEN 0   AND 20000 THEN l.labresult END) AS alt_max,
  MAX(CASE WHEN l.labname='AST (SGOT)'       AND l.labresult BETWEEN 0   AND 20000 THEN l.labresult END) AS ast_max,
  MAX(CASE WHEN l.labname='alkaline phos.'   AND l.labresult BETWEEN 0   AND 3000 THEN l.labresult END) AS alp_max,
  MAX(CASE WHEN l.labname='PT - INR'         AND l.labresult BETWEEN 0.5 AND 25   THEN l.labresult END) AS inr_max,
  MAX(CASE WHEN l.labname='PT'               AND l.labresult BETWEEN 5   AND 150  THEN l.labresult END) AS pt_max,
  MAX(CASE WHEN l.labname='PTT'              AND l.labresult BETWEEN 10  AND 200  THEN l.labresult END) AS ptt_max,
  MAX(CASE WHEN l.labname='lactate'          AND l.labresult BETWEEN 0.1 AND 40   THEN l.labresult END) AS lactate_max,
  MIN(CASE WHEN l.labname='pH'               AND l.labresult BETWEEN 6.5 AND 8.0  THEN l.labresult END) AS ph_min,
  MIN(CASE WHEN l.labname='paO2'             AND l.labresult BETWEEN 10  AND 700  THEN l.labresult END) AS po2_min,
  MAX(CASE WHEN l.labname='paCO2'            AND l.labresult BETWEEN 5   AND 200  THEN l.labresult END) AS pco2_max,
  MIN(CASE WHEN l.labname='Base Excess'      AND l.labresult BETWEEN -40 AND 40   THEN l.labresult END) AS baseexcess_min
FROM npsle2.cohort c
LEFT JOIN eicu_crd.lab l
       ON l.patientunitstayid = c.patientunitstayid
      AND l.labresultoffset BETWEEN -360 AND 1440
GROUP BY c.patientunitstayid;
CREATE INDEX ON npsle2.fd_lab(patientunitstayid);

/* ---------- 生命体征（vitalperiodic + vitalaperiodic） ---------- */
DROP TABLE IF EXISTS npsle2.fd_vital CASCADE;
CREATE TABLE npsle2.fd_vital AS
WITH vp AS (
  SELECT c.patientunitstayid,
    MAX(CASE WHEN v.heartrate BETWEEN 20 AND 250 THEN v.heartrate END)        AS hr_max,
    AVG(CASE WHEN v.heartrate BETWEEN 20 AND 250 THEN v.heartrate END)        AS hr_mean,
    MAX(CASE WHEN v.respiration BETWEEN 3 AND 70 THEN v.respiration END)      AS rr_max,
    AVG(CASE WHEN v.respiration BETWEEN 3 AND 70 THEN v.respiration END)      AS rr_mean,
    MIN(CASE WHEN v.sao2 BETWEEN 40 AND 100 THEN v.sao2 END)                  AS spo2_min,
    MAX(CASE WHEN v.temperature BETWEEN 25 AND 45 THEN v.temperature END)     AS temp_max,
    MIN(CASE WHEN v.temperature BETWEEN 25 AND 45 THEN v.temperature END)     AS temp_min,
    MIN(CASE WHEN v.systemicsystolic BETWEEN 30 AND 300 THEN v.systemicsystolic END) AS sbp_min_i,
    MIN(CASE WHEN v.systemicmean     BETWEEN 20 AND 250 THEN v.systemicmean END)     AS mbp_min_i,
    AVG(CASE WHEN v.systemicmean     BETWEEN 20 AND 250 THEN v.systemicmean END)     AS mbp_mean_i
  FROM npsle2.cohort c
  LEFT JOIN eicu_crd.vitalperiodic v
         ON v.patientunitstayid = c.patientunitstayid
        AND v.observationoffset BETWEEN 0 AND 1440
  GROUP BY c.patientunitstayid
), va AS (
  SELECT c.patientunitstayid,
    MIN(CASE WHEN a.noninvasivesystolic BETWEEN 30 AND 300 THEN a.noninvasivesystolic END) AS sbp_min_n,
    MIN(CASE WHEN a.noninvasivemean     BETWEEN 20 AND 250 THEN a.noninvasivemean END)     AS mbp_min_n,
    AVG(CASE WHEN a.noninvasivemean     BETWEEN 20 AND 250 THEN a.noninvasivemean END)     AS mbp_mean_n
  FROM npsle2.cohort c
  LEFT JOIN eicu_crd.vitalaperiodic a
         ON a.patientunitstayid = c.patientunitstayid
        AND a.observationoffset BETWEEN 0 AND 1440
  GROUP BY c.patientunitstayid
)
SELECT vp.patientunitstayid,
  vp.hr_max AS heart_rate_max, vp.hr_mean AS heart_rate_mean,
  vp.rr_max AS resp_rate_max,  vp.rr_mean AS resp_rate_mean,
  vp.spo2_min,
  vp.temp_max AS temperature_max, vp.temp_min AS temperature_min,
  LEAST(COALESCE(vp.sbp_min_i, 9999), COALESCE(va.sbp_min_n, 9999))    AS sbp_min_raw,
  LEAST(COALESCE(vp.mbp_min_i, 9999), COALESCE(va.mbp_min_n, 9999))    AS mbp_min_raw,
  COALESCE(vp.mbp_mean_i, va.mbp_mean_n)                                AS mbp_mean
FROM vp LEFT JOIN va USING (patientunitstayid);
ALTER TABLE npsle2.fd_vital ADD COLUMN sbp_min double precision;
ALTER TABLE npsle2.fd_vital ADD COLUMN mbp_min double precision;
UPDATE npsle2.fd_vital SET sbp_min = NULLIF(sbp_min_raw, 9999),
                           mbp_min = NULLIF(mbp_min_raw, 9999);
CREATE INDEX ON npsle2.fd_vital(patientunitstayid);

/* ---------- GCS ---------- */
DROP TABLE IF EXISTS npsle2.fd_gcs CASCADE;
CREATE TABLE npsle2.fd_gcs AS
SELECT c.patientunitstayid,
  MIN(CASE WHEN n.nursingchartcelltypevalname='GCS Total'
            AND n.nursingchartvalue ~ '^[0-9]+$'
            AND n.nursingchartvalue::int BETWEEN 3 AND 15 THEN n.nursingchartvalue::int END) AS gcs_min,
  MIN(CASE WHEN n.nursingchartcelltypevalname='Motor'
            AND n.nursingchartvalue ~ '^[0-9]+$'
            AND n.nursingchartvalue::int BETWEEN 1 AND 6 THEN n.nursingchartvalue::int END)  AS gcs_motor,
  MIN(CASE WHEN n.nursingchartcelltypevalname='Verbal'
            AND n.nursingchartvalue ~ '^[0-9]+$'
            AND n.nursingchartvalue::int BETWEEN 1 AND 5 THEN n.nursingchartvalue::int END)  AS gcs_verbal,
  MIN(CASE WHEN n.nursingchartcelltypevalname='Eyes'
            AND n.nursingchartvalue ~ '^[0-9]+$'
            AND n.nursingchartvalue::int BETWEEN 1 AND 4 THEN n.nursingchartvalue::int END)  AS gcs_eyes
FROM npsle2.cohort c
LEFT JOIN eicu_crd.nursecharting n
       ON n.patientunitstayid = c.patientunitstayid
      AND n.nursingchartoffset BETWEEN 0 AND 1440
      AND n.nursingchartcelltypevallabel = 'Glasgow coma score'
GROUP BY c.patientunitstayid;
CREATE INDEX ON npsle2.fd_gcs(patientunitstayid);

/* ---------- 器官支持 ---------- */
DROP TABLE IF EXISTS npsle2.fd_support CASCADE;
CREATE TABLE npsle2.fd_support AS
SELECT c.patientunitstayid,
  GREATEST(COALESCE(a.vent,0), COALESCE(a.intubated,0),
    CASE WHEN EXISTS (SELECT 1 FROM eicu_crd.treatment t
                      WHERE t.patientunitstayid=c.patientunitstayid
                        AND t.treatmentoffset BETWEEN -60 AND 1440
                        AND t.treatmentstring ~* '(mechanical ventilation|intubation|ventilation - invasive)')
         THEN 1 ELSE 0 END)                                        AS mv_invasive_24h,
  CASE WHEN EXISTS (SELECT 1 FROM eicu_crd.infusiondrug i
                    WHERE i.patientunitstayid=c.patientunitstayid
                      AND i.infusionoffset BETWEEN -60 AND 1440
                      AND i.drugname ~* '(norepinephrine|levophed|epinephrine|dopamine|phenylephrine|neosynephrine|vasopressin)')
         OR EXISTS (SELECT 1 FROM eicu_crd.treatment t
                    WHERE t.patientunitstayid=c.patientunitstayid
                      AND t.treatmentoffset BETWEEN -60 AND 1440
                      AND t.treatmentstring ~* '(vasopressor|norepinephrine|epinephrine|dopamine|phenylephrine|vasopressin)')
       THEN 1 ELSE 0 END                                            AS vaso_24h,
  GREATEST(COALESCE(a.dialysis,0),
    CASE WHEN EXISTS (SELECT 1 FROM eicu_crd.treatment t
                      WHERE t.patientunitstayid=c.patientunitstayid
                        AND t.treatmentoffset BETWEEN -60 AND 1440
                        AND t.treatmentstring ~* '(dialysis|CRRT|CVVH|hemofiltration)')
         THEN 1 ELSE 0 END)                                        AS rrt_24h,
  a.urine                                                           AS urineoutput
FROM npsle2.cohort c
LEFT JOIN eicu_crd.apacheapsvar a ON a.patientunitstayid = c.patientunitstayid;
CREATE INDEX ON npsle2.fd_support(patientunitstayid);

/* ---------- APACHE IV 评分 ---------- */
DROP TABLE IF EXISTS npsle2.fd_apache CASCADE;
CREATE TABLE npsle2.fd_apache AS
SELECT c.patientunitstayid,
       MAX(CASE WHEN r.apacheversion='IVa' AND r.apachescore > 0 THEN r.apachescore END) AS apache_iv
FROM npsle2.cohort c
LEFT JOIN eicu_crd.apachepatientresult r ON r.patientunitstayid = c.patientunitstayid
GROUP BY c.patientunitstayid;
CREATE INDEX ON npsle2.fd_apache(patientunitstayid);

/* ---------- 合并症（pasthistory） ---------- */
DROP TABLE IF EXISTS npsle2.fd_comorb CASCADE;
CREATE TABLE npsle2.fd_comorb AS
SELECT c.patientunitstayid,
  MAX(CASE WHEN p.pasthistorypath ~* 'Congestive Heart Failure' THEN 1 ELSE 0 END) AS congestive_heart_failure,
  MAX(CASE WHEN p.pasthistorypath ~* '(COPD|Asthma|Home Oxygen)' THEN 1 ELSE 0 END) AS chronic_pulmonary_disease,
  MAX(CASE WHEN p.pasthistorypath ~* '(Renal Failure|Renal Insufficiency|hemodialysis|peritoneal dialysis)' THEN 1 ELSE 0 END) AS renal_disease,
  MAX(CASE WHEN p.pasthistorypath ~* '(Cancer|Leukemia|Lymphoma|Malignan|Solid Tumor)' THEN 1 ELSE 0 END) AS malignant_cancer,
  MAX(CASE WHEN p.pasthistorypath ~* 'Diabetes' THEN 1 ELSE 0 END) AS diabetes_any,
  MAX(CASE WHEN p.pasthistorypath ~* '(Cirrhosis|Hepatic Failure|Liver)' THEN 1 ELSE 0 END) AS liver_disease,
  MAX(CASE WHEN p.pasthistorypath ~* '(Dementia|Alzheimer)' THEN 1 ELSE 0 END) AS dementia,
  MAX(CASE WHEN p.pasthistorypath ~* '(Stroke|TIA)' THEN 1 ELSE 0 END) AS cerebrovascular_disease,
  MAX(CASE WHEN p.pasthistorypath ~* '(Immunosuppression|Steroid Use)' THEN 1 ELSE 0 END) AS immunosuppressed
FROM npsle2.cohort c
LEFT JOIN eicu_crd.pasthistory p ON p.patientunitstayid = c.patientunitstayid
GROUP BY c.patientunitstayid;
CREATE INDEX ON npsle2.fd_comorb(patientunitstayid);

/* ---------- 汇总宽表 ---------- */
DROP TABLE IF EXISTS npsle2.ml_eicu CASCADE;
CREATE TABLE npsle2.ml_eicu AS
SELECT
  c.patientunitstayid, c.uniquepid, c.hospitalid,
  /* 标签与结局 */
  l.inf_conf, l.abx_early, l.icd_inf, l.immune_tx_evi,
  c.hospital_expire_flag AS death_hosp, c.icu_expire_flag,
  c.los AS icu_los,
  /* 人口学/疾病谱 */
  c.age, c.gender, c.race, c.unittype, c.hospitaladmitsource,
  c.is_sle, c.is_ssc, c.is_myositis, c.is_sjogren_mctd, c.is_ra, c.is_vasculitis, c.is_cns_ctd,
  /* 合并症 */
  cm.congestive_heart_failure, cm.chronic_pulmonary_disease, cm.renal_disease,
  cm.malignant_cancer, cm.diabetes_any, cm.liver_disease, cm.dementia,
  cm.cerebrovascular_disease, cm.immunosuppressed,
  /* 生命体征 */
  v.heart_rate_max, v.heart_rate_mean, v.sbp_min, v.mbp_min, v.mbp_mean,
  v.resp_rate_max, v.resp_rate_mean, v.temperature_max, v.temperature_min, v.spo2_min,
  /* 神经 */
  g.gcs_min, g.gcs_motor, g.gcs_verbal, g.gcs_eyes,
  /* 实验室 */
  lb.wbc_max, lb.wbc_min, lb.neut_pct_max, lb.lymph_pct_min, lb.mono_pct_max, lb.eos_pct_min,
  lb.platelets_min, lb.hemoglobin_min, lb.creatinine_max, lb.bun_max,
  lb.sodium_min, lb.sodium_max, lb.potassium_max, lb.chloride_min, lb.bicarbonate_min,
  lb.aniongap_max, lb.glucose_max, lb.calcium_min,
  lb.bilirubin_total_max, lb.alt_max, lb.ast_max, lb.alp_max,
  lb.inr_max, lb.pt_max, lb.ptt_max,
  lb.lactate_max, lb.ph_min, lb.po2_min, lb.pco2_max, lb.baseexcess_min,
  /* 支持治疗 / 评分 */
  s.mv_invasive_24h, s.vaso_24h, s.rrt_24h, s.urineoutput,
  ap.apache_iv,
  /* 衍生指数 */
  ROUND((lb.neut_pct_max / NULLIF(lb.lymph_pct_min,0))::numeric, 2) AS nlr,
  ROUND((lb.platelets_min / NULLIF(lb.lymph_pct_min,0))::numeric, 2) AS plr_pct,
  ROUND((lb.mono_pct_max  / NULLIF(lb.lymph_pct_min,0))::numeric, 2) AS mlr,
  ROUND(GREATEST(ABS(v.temperature_max-37.0), ABS(v.temperature_min-37.0))::numeric,2) AS temp_dev,
  ROUND((v.heart_rate_max / NULLIF(v.sbp_min,0))::numeric, 2)        AS shock_index
FROM npsle2.cohort c
JOIN  npsle2.label_main l  ON l.patientunitstayid  = c.patientunitstayid
LEFT JOIN npsle2.fd_lab lb ON lb.patientunitstayid = c.patientunitstayid
LEFT JOIN npsle2.fd_vital v ON v.patientunitstayid = c.patientunitstayid
LEFT JOIN npsle2.fd_gcs  g  ON g.patientunitstayid = c.patientunitstayid
LEFT JOIN npsle2.fd_support s ON s.patientunitstayid = c.patientunitstayid
LEFT JOIN npsle2.fd_apache ap ON ap.patientunitstayid = c.patientunitstayid
LEFT JOIN npsle2.fd_comorb cm ON cm.patientunitstayid = c.patientunitstayid;

\echo '=== eICU 宽表 ==='
SELECT COUNT(*) n,
       (SELECT COUNT(*) FROM information_schema.columns
        WHERE table_schema='npsle2' AND table_name='ml_eicu') n_cols
FROM npsle2.ml_eicu;

\echo ''
\echo '=== 关键变量在两组的中位数（对照 MIMIC）==='
SELECT inf_conf, COUNT(*) n,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY nlr)::numeric,2)             AS nlr_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY wbc_max)::numeric,1)         AS wbc_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY temperature_max)::numeric,1) AS tmax_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY lactate_max)::numeric,2)     AS lac_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY gcs_min)::numeric,1)         AS gcs_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY creatinine_max)::numeric,2)  AS cr_med,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY apache_iv)::numeric,0)       AS apache_med
FROM npsle2.ml_eicu GROUP BY 1 ORDER BY 1;
