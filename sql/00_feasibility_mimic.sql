-- NPSLE2 可行性核查：MIMIC-IV
-- 队列：SLE(ICD9 7100x / ICD10 M32x) + ICU + 脑病类诊断
\set ON_ERROR_STOP on

DROP TABLE IF EXISTS npsle_coh;
CREATE TEMP TABLE npsle_coh AS
WITH sle AS (
  SELECT DISTINCT subject_id, hadm_id
  FROM mimiciv_hosp.diagnoses_icd
  WHERE (icd_version=9  AND icd_code LIKE '7100%')
     OR (icd_version=10 AND icd_code LIKE 'M32%')
),
enc AS (
  SELECT DISTINCT d.hadm_id
  FROM mimiciv_hosp.diagnoses_icd d
  JOIN mimiciv_hosp.d_icd_diagnoses x
    ON d.icd_code=x.icd_code AND d.icd_version=x.icd_version
  WHERE x.long_title ~* '(encephalopathy|delirium|altered mental|coma|seizure|convuls|psychosis|stupor|cerebritis)'
)
SELECT DISTINCT s.subject_id, s.hadm_id, i.stay_id, i.intime
FROM sle s
JOIN mimiciv_icu.icustays i ON s.hadm_id = i.hadm_id
WHERE s.hadm_id IN (SELECT hadm_id FROM enc);

\echo '--- A. 入科24h内实验室变量覆盖率 ---'
WITH n AS (SELECT count(*)::numeric t FROM npsle_coh)
SELECT z.lab, z.cnt, round(100.0*z.cnt/(SELECT t FROM n),1) AS pct_24h
FROM (
  SELECT x.lab, count(DISTINCT c.stay_id) cnt
  FROM npsle_coh c
  JOIN mimiciv_hosp.labevents l
    ON l.hadm_id=c.hadm_id AND l.valuenum IS NOT NULL
   AND l.charttime BETWEEN c.intime - interval '6 hour' AND c.intime + interval '24 hour'
  JOIN (VALUES (51301,'WBC'),(51244,'Lymphocytes_pct'),(51256,'Neutrophils_pct'),
               (51265,'Platelet'),(50813,'Lactate'),(50862,'Albumin'),
               (50889,'CRP'),(51288,'ESR'),(50890,'C3'),(50891,'C4'),(50918,'dsDNA'),
               (51006,'BUN'),(50912,'Creatinine'),(50885,'Bilirubin_total'),
               (50954,'LDH'),(50924,'Ferritin'),(51222,'Hemoglobin'),
               (50931,'Glucose'),(50971,'Potassium'),(50983,'Sodium'),(51237,'INR')
       ) AS x(id,lab) ON l.itemid=x.id
  GROUP BY 1
) z
ORDER BY z.cnt DESC;

\echo '--- B. 微生物学与治疗暴露 ---'
SELECT 'cohort_stays' AS item, count(*) AS n FROM npsle_coh
UNION ALL SELECT 'culture_sent_pm72h', count(DISTINCT c.stay_id) FROM npsle_coh c
  JOIN mimiciv_hosp.microbiologyevents m ON m.hadm_id=c.hadm_id
   AND m.charttime BETWEEN c.intime - interval '24 hour' AND c.intime + interval '72 hour'
UNION ALL SELECT 'culture_positive_pm72h', count(DISTINCT c.stay_id) FROM npsle_coh c
  JOIN mimiciv_hosp.microbiologyevents m ON m.hadm_id=c.hadm_id
   AND m.charttime BETWEEN c.intime - interval '24 hour' AND c.intime + interval '72 hour'
  WHERE m.org_name IS NOT NULL
UNION ALL SELECT 'any_corticosteroid', count(DISTINCT c.stay_id) FROM npsle_coh c
  JOIN mimiciv_hosp.prescriptions p ON p.hadm_id=c.hadm_id
  WHERE p.drug ~* '(methylpred|prednis|dexameth|hydrocort|solu.medrol)'
UNION ALL SELECT 'methylprednisolone', count(DISTINCT c.stay_id) FROM npsle_coh c
  JOIN mimiciv_hosp.prescriptions p ON p.hadm_id=c.hadm_id
  WHERE p.drug ~* '(methylpred|solu.medrol)'
UNION ALL SELECT 'immunosuppressant_or_IVIG', count(DISTINCT c.stay_id) FROM npsle_coh c
  JOIN mimiciv_hosp.prescriptions p ON p.hadm_id=c.hadm_id
  WHERE p.drug ~* '(cyclophosph|rituximab|mycophenol|azathioprine|tacrolimus|immune globulin)'
UNION ALL SELECT 'hospital_death', count(DISTINCT c.stay_id) FROM npsle_coh c
  JOIN mimiciv_hosp.admissions a ON a.hadm_id=c.hadm_id
  WHERE a.hospital_expire_flag=1;

\echo '--- C. GCS 与 CAM-ICU 可得性(ICU 24h) ---'
SELECT 'GCS_24h' AS item, count(DISTINCT c.stay_id) AS n
FROM npsle_coh c JOIN mimiciv_icu.chartevents ce ON ce.stay_id=c.stay_id
WHERE ce.itemid IN (220739,223900,223901)
  AND ce.charttime BETWEEN c.intime AND c.intime + interval '24 hour'
UNION ALL
SELECT 'CAM_ICU_any', count(DISTINCT c.stay_id)
FROM npsle_coh c JOIN mimiciv_icu.chartevents ce ON ce.stay_id=c.stay_id
JOIN mimiciv_icu.d_items di ON di.itemid=ce.itemid
WHERE di.label ~* 'CAM-ICU';
