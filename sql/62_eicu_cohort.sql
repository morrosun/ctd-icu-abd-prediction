/* =====================================================================
   62_eicu_cohort.sql  eICU 外部验证队列（镜像 MIMIC 纳排标准）
   纳入：CTD + ICU + 急性脑功能障碍
   排除：年龄<18 / ICU LOS<24h / 结构性脑损伤 / 非首次合格ICU
   标签：inf_conf = 培养阳性 OR (感染诊断 AND 早期治疗性抗生素)
   ===================================================================== */
\set ON_ERROR_STOP on
\pset border 2
CREATE SCHEMA IF NOT EXISTS npsle2;

/* ---------- 1. CTD 诊断 ---------- */
DROP TABLE IF EXISTS npsle2.ctd_dx CASCADE;
CREATE TABLE npsle2.ctd_dx AS
SELECT patientunitstayid,
  MAX(CASE WHEN diagnosisstring ILIKE '%systemic lupus%' OR diagnosisstring ~ '\mSLE\M'
            OR icd9code LIKE '%710.0%' OR icd9code LIKE '%M32%' THEN 1 ELSE 0 END) AS is_sle,
  MAX(CASE WHEN diagnosisstring ILIKE '%scleroderma%' OR diagnosisstring ILIKE '%systemic sclerosis%'
            OR icd9code LIKE '%710.1%' OR icd9code LIKE '%M34%' THEN 1 ELSE 0 END) AS is_ssc,
  MAX(CASE WHEN diagnosisstring ~* '\m(dermatomyositis|polymyositis|myositis)\M'
            OR icd9code LIKE '%710.3%' OR icd9code LIKE '%710.4%' OR icd9code LIKE '%M33%' THEN 1 ELSE 0 END) AS is_myositis,
  MAX(CASE WHEN diagnosisstring ILIKE '%sjogren%' OR diagnosisstring ILIKE '%mixed connective tissue%'
            OR icd9code LIKE '%710.2%' OR icd9code LIKE '%710.8%' OR icd9code LIKE '%M35%' THEN 1 ELSE 0 END) AS is_sjogren_mctd,
  MAX(CASE WHEN diagnosisstring ILIKE '%rheumatoid arthritis%'
            OR icd9code LIKE '%714.%' OR icd9code LIKE '%M05%' OR icd9code LIKE '%M06%' THEN 1 ELSE 0 END) AS is_ra,
  MAX(CASE WHEN diagnosisstring ~* '\m(vasculitis|wegener|granulomatosis|polyarteritis|arteritis|churg|goodpasture|henoch)\M'
            OR icd9code LIKE '%446.%' OR icd9code LIKE '%M30%' OR icd9code LIKE '%M31%' THEN 1 ELSE 0 END) AS is_vasculitis
FROM eicu_crd.diagnosis
WHERE diagnosisstring ILIKE '%systemic lupus%' OR diagnosisstring ~ '\mSLE\M'
   OR diagnosisstring ILIKE '%scleroderma%'    OR diagnosisstring ILIKE '%systemic sclerosis%'
   OR diagnosisstring ~* '\m(dermatomyositis|polymyositis|myositis)\M'
   OR diagnosisstring ILIKE '%sjogren%'        OR diagnosisstring ILIKE '%mixed connective tissue%'
   OR diagnosisstring ILIKE '%rheumatoid arthritis%'
   OR diagnosisstring ~* '\m(vasculitis|wegener|granulomatosis|polyarteritis|arteritis|churg|goodpasture|henoch)\M'
   OR icd9code LIKE '%710.0%' OR icd9code LIKE '%M32%'
   OR icd9code LIKE '%710.1%' OR icd9code LIKE '%M34%'
   OR icd9code LIKE '%710.3%' OR icd9code LIKE '%710.4%' OR icd9code LIKE '%M33%'
   OR icd9code LIKE '%710.2%' OR icd9code LIKE '%710.8%' OR icd9code LIKE '%M35%'
   OR icd9code LIKE '%714.%'  OR icd9code LIKE '%M05%'   OR icd9code LIKE '%M06%'
   OR icd9code LIKE '%446.%'  OR icd9code LIKE '%M30%'   OR icd9code LIKE '%M31%'
GROUP BY patientunitstayid;

/* ---------- 2. 急性脑功能障碍（词边界正则，防误纳） ---------- */
DROP TABLE IF EXISTS npsle2.abd_dx CASCADE;
CREATE TABLE npsle2.abd_dx AS
SELECT DISTINCT patientunitstayid
FROM eicu_crd.diagnosis
WHERE ( diagnosisstring ~* '\m(encephalopathy|encephalopathies|delirium|coma|obtundation|stupor|psychosis|encephalitis|cerebritis|seizures?|convulsions?)\M'
        OR diagnosisstring ILIKE '%change in mental status%' )
  AND diagnosisstring NOT ILIKE '%high risk for%';

/* ---------- 3. 排除：结构性脑损伤 ---------- */
DROP TABLE IF EXISTS npsle2.struct_brain CASCADE;
CREATE TABLE npsle2.struct_brain AS
SELECT DISTINCT patientunitstayid
FROM eicu_crd.diagnosis
WHERE diagnosisstring ~* '\m(stroke|intracranial injury|subdural hematoma|subarachnoid hemorrhage|intracerebral hemorrhage|intraventricular hemorrhage|cerebral contusion|diffuse axonal injury|brain tumor|CNS mass|craniotomy|skull fracture|cerebral infarct)\M'
   OR diagnosisstring ILIKE 'neurologic|trauma - CNS%'
   OR diagnosisstring ILIKE 'neurologic|CNS mass lesions%'
   OR diagnosisstring ILIKE 'neurologic|post-neurosurgery%';

/* ---------- 4. 主队列 ---------- */
DROP TABLE IF EXISTS npsle2.cohort CASCADE;
CREATE TABLE npsle2.cohort AS
WITH elig AS (
  SELECT p.patientunitstayid, p.uniquepid, p.patienthealthsystemstayid, p.unitvisitnumber,
         c.is_sle, c.is_ssc, c.is_myositis, c.is_sjogren_mctd, c.is_ra, c.is_vasculitis,
         CASE WHEN p.gender='Female' THEN 'F' WHEN p.gender='Male' THEN 'M' ELSE NULL END AS gender,
         CASE WHEN p.age = '> 89' THEN 90
              WHEN p.age ~ '^[0-9]+$' THEN p.age::int ELSE NULL END AS age,
         p.ethnicity AS race,
         p.unitdischargeoffset/1440.0                     AS los,
         CASE WHEN p.hospitaldischargestatus='Expired' THEN 1 ELSE 0 END AS hospital_expire_flag,
         CASE WHEN p.unitdischargestatus='Expired'     THEN 1 ELSE 0 END AS icu_expire_flag,
         p.hospitaladmitsource, p.unittype, p.hospitalid,
         p.hospitaldischargeoffset
  FROM eicu_crd.patient p
  JOIN npsle2.ctd_dx c ON c.patientunitstayid = p.patientunitstayid
  WHERE p.patientunitstayid IN (SELECT patientunitstayid FROM npsle2.abd_dx)
    AND p.patientunitstayid NOT IN (SELECT patientunitstayid FROM npsle2.struct_brain)
    AND (CASE WHEN p.age = '> 89' THEN 90
              WHEN p.age ~ '^[0-9]+$' THEN p.age::int ELSE NULL END) >= 18
    AND p.unitdischargeoffset >= 1440
),
ranked AS (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY uniquepid
              ORDER BY patienthealthsystemstayid, unitvisitnumber) AS rn
  FROM elig
)
SELECT *,
  CASE WHEN (is_sle + is_vasculitis + is_sjogren_mctd + is_myositis + is_ssc) > 0
       THEN 1 ELSE 0 END AS is_cns_ctd
FROM ranked WHERE rn = 1;

CREATE INDEX ON npsle2.cohort(patientunitstayid);

/* ---------- 5. Attrition ---------- */
\echo '=== 逐级筛选（eICU） ==='
WITH s0 AS (SELECT DISTINCT patientunitstayid FROM npsle2.ctd_dx),
     s1 AS (SELECT patientunitstayid FROM s0 WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.abd_dx)),
     s2 AS (SELECT s1.patientunitstayid,
                   CASE WHEN p.age='> 89' THEN 90 WHEN p.age ~ '^[0-9]+$' THEN p.age::int ELSE NULL END AS age,
                   p.unitdischargeoffset
            FROM s1 JOIN eicu_crd.patient p USING (patientunitstayid))
SELECT 'S0 CTD 诊断（全部ICU stay）' AS step, (SELECT COUNT(*) FROM s0) AS n
UNION ALL SELECT 'S1 + 急性脑功能障碍',        (SELECT COUNT(*) FROM s1)
UNION ALL SELECT 'S2 排除 年龄<18',            (SELECT COUNT(*) FROM s2 WHERE age>=18)
UNION ALL SELECT 'S3 排除 ICU<24h',            (SELECT COUNT(*) FROM s2 WHERE age>=18 AND unitdischargeoffset>=1440)
UNION ALL SELECT 'S4 排除 结构性脑损伤',        (SELECT COUNT(*) FROM s2 WHERE age>=18 AND unitdischargeoffset>=1440
                                                 AND patientunitstayid NOT IN (SELECT patientunitstayid FROM npsle2.struct_brain))
UNION ALL SELECT 'S5 每患者取首次合格ICU',      (SELECT COUNT(*) FROM npsle2.cohort)
UNION ALL SELECT 'S6 其中 CNS-CTD',            (SELECT COUNT(*) FROM npsle2.cohort WHERE is_cns_ctd=1);

\echo ''
\echo '=== 病种构成 ==='
SELECT COUNT(*) n, SUM(is_sle) sle, SUM(is_vasculitis) vasc, SUM(is_sjogren_mctd) sjg,
       SUM(is_myositis) myo, SUM(is_ssc) ssc, SUM(is_ra) ra
FROM npsle2.cohort;

\echo ''
\echo '=== 基本特征 ==='
SELECT COUNT(*) n, ROUND(AVG(age)::numeric,1) age_mean,
       COUNT(*) FILTER (WHERE gender='F') female,
       ROUND(AVG(los)::numeric,2) icu_los,
       SUM(hospital_expire_flag) died_hosp,
       ROUND(100.0*SUM(hospital_expire_flag)/COUNT(*),1) died_pct,
       COUNT(DISTINCT hospitalid) n_hospitals
FROM npsle2.cohort;
