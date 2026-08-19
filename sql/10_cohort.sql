-- ============================================================
-- NPSLE2 主队列：CTD + ICU + 急性脑功能障碍
-- 目标：感染相关 vs 免疫活动相关 脑功能障碍的早期鉴别
-- 修订：首次ICU按"合格队列内"排序；区分 CNS-CTD(核心) 与 全CTD(敏感性)
-- ============================================================
\set ON_ERROR_STOP on
CREATE SCHEMA IF NOT EXISTS npsle2;

-- ---------- 1. CTD 诊断 ----------
DROP TABLE IF EXISTS npsle2.ctd_dx CASCADE;
CREATE TABLE npsle2.ctd_dx AS
SELECT d.subject_id, d.hadm_id,
  max(CASE WHEN (d.icd_version=10 AND d.icd_code LIKE 'M32%')
            OR (d.icd_version=9  AND d.icd_code LIKE '7100%') THEN 1 ELSE 0 END) AS is_sle,
  max(CASE WHEN (d.icd_version=10 AND d.icd_code LIKE 'M34%')
            OR (d.icd_version=9  AND d.icd_code LIKE '7101%') THEN 1 ELSE 0 END) AS is_ssc,
  max(CASE WHEN (d.icd_version=10 AND d.icd_code LIKE 'M33%')
            OR (d.icd_version=9  AND (d.icd_code LIKE '7103%' OR d.icd_code LIKE '7104%')) THEN 1 ELSE 0 END) AS is_myositis,
  max(CASE WHEN (d.icd_version=10 AND d.icd_code LIKE 'M35%')
            OR (d.icd_version=9  AND d.icd_code LIKE '7102%') THEN 1 ELSE 0 END) AS is_sjogren_mctd,
  max(CASE WHEN (d.icd_version=10 AND (d.icd_code LIKE 'M05%' OR d.icd_code LIKE 'M06%'))
            OR (d.icd_version=9  AND d.icd_code LIKE '714%') THEN 1 ELSE 0 END) AS is_ra,
  max(CASE WHEN (d.icd_version=10 AND (d.icd_code LIKE 'M30%' OR d.icd_code LIKE 'M31%'))
            OR (d.icd_version=9  AND d.icd_code LIKE '446%') THEN 1 ELSE 0 END) AS is_vasculitis
FROM mimiciv_hosp.diagnoses_icd d
WHERE (d.icd_version=10 AND (d.icd_code LIKE 'M32%' OR d.icd_code LIKE 'M33%' OR d.icd_code LIKE 'M34%'
        OR d.icd_code LIKE 'M35%' OR d.icd_code LIKE 'M05%' OR d.icd_code LIKE 'M06%'
        OR d.icd_code LIKE 'M30%' OR d.icd_code LIKE 'M31%'))
   OR (d.icd_version=9 AND (d.icd_code LIKE '7100%' OR d.icd_code LIKE '7101%' OR d.icd_code LIKE '7102%'
        OR d.icd_code LIKE '7103%' OR d.icd_code LIKE '7104%' OR d.icd_code LIKE '714%'
        OR d.icd_code LIKE '446%'))
GROUP BY d.subject_id, d.hadm_id;

-- ---------- 2. 急性脑功能障碍 ----------
DROP TABLE IF EXISTS npsle2.abd_dx CASCADE;
CREATE TABLE npsle2.abd_dx AS
SELECT DISTINCT d.hadm_id
FROM mimiciv_hosp.diagnoses_icd d
JOIN mimiciv_hosp.d_icd_diagnoses x ON d.icd_code=x.icd_code AND d.icd_version=x.icd_version
WHERE x.long_title ~* '(encephalopathy|delirium|altered mental|coma|seizure|convuls|psychosis|stupor|cerebritis)';

-- ---------- 3. 排除：结构性脑损伤 ----------
DROP TABLE IF EXISTS npsle2.struct_brain CASCADE;
CREATE TABLE npsle2.struct_brain AS
SELECT DISTINCT d.hadm_id
FROM mimiciv_hosp.diagnoses_icd d
WHERE (d.icd_version=10 AND (d.icd_code LIKE 'I60%' OR d.icd_code LIKE 'I61%' OR d.icd_code LIKE 'I62%'
       OR d.icd_code LIKE 'I63%' OR d.icd_code LIKE 'S06%' OR d.icd_code LIKE 'C71%' OR d.icd_code LIKE 'D33%'))
   OR (d.icd_version=9 AND (d.icd_code LIKE '430%' OR d.icd_code LIKE '431%' OR d.icd_code LIKE '432%'
       OR d.icd_code LIKE '851%' OR d.icd_code LIKE '852%' OR d.icd_code LIKE '853%'
       OR d.icd_code LIKE '191%'));

-- ---------- 4. 主队列：合格stay内按患者取首次 ----------
DROP TABLE IF EXISTS npsle2.cohort CASCADE;
CREATE TABLE npsle2.cohort AS
WITH elig AS (
  SELECT c.subject_id, c.hadm_id, i.stay_id, i.intime, i.outtime, i.los,
         c.is_sle, c.is_ssc, c.is_myositis, c.is_sjogren_mctd, c.is_ra, c.is_vasculitis,
         p.gender, p.dod,
         a.admittime, a.dischtime, a.deathtime, a.hospital_expire_flag, a.race, a.admission_type,
         (p.anchor_age + EXTRACT(YEAR FROM a.admittime) - p.anchor_year)::int AS age
  FROM npsle2.ctd_dx c
  JOIN mimiciv_icu.icustays i ON c.hadm_id = i.hadm_id
  JOIN mimiciv_hosp.patients  p ON p.subject_id = c.subject_id
  JOIN mimiciv_hosp.admissions a ON a.hadm_id = c.hadm_id
  WHERE c.hadm_id IN (SELECT hadm_id FROM npsle2.abd_dx)
    AND (p.anchor_age + EXTRACT(YEAR FROM a.admittime) - p.anchor_year) >= 18
    AND i.los >= 1
    AND c.hadm_id NOT IN (SELECT hadm_id FROM npsle2.struct_brain)
),
ranked AS (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY subject_id ORDER BY intime) AS rn FROM elig
)
SELECT *,
  -- CNS-CTD：疾病活动本身可致中枢受累的病种（排除仅 RA 者）
  CASE WHEN (is_sle + is_vasculitis + is_sjogren_mctd + is_myositis + is_ssc) > 0
       THEN 1 ELSE 0 END AS is_cns_ctd
FROM ranked WHERE rn = 1;

CREATE INDEX ON npsle2.cohort (stay_id);
CREATE INDEX ON npsle2.cohort (hadm_id);
CREATE INDEX ON npsle2.cohort (subject_id);

-- ---------- 5. Attrition ----------
\echo '=== 逐级筛选（MIMIC-IV） ==='
WITH s1 AS (SELECT DISTINCT i.stay_id FROM npsle2.ctd_dx c JOIN mimiciv_icu.icustays i ON c.hadm_id=i.hadm_id
            WHERE c.hadm_id IN (SELECT hadm_id FROM npsle2.abd_dx)),
     s2 AS (SELECT i.stay_id, i.los, i.hadm_id,
                   (p.anchor_age + EXTRACT(YEAR FROM a.admittime) - p.anchor_year)::int AS age
            FROM npsle2.ctd_dx c JOIN mimiciv_icu.icustays i ON c.hadm_id=i.hadm_id
            JOIN mimiciv_hosp.patients p ON p.subject_id=c.subject_id
            JOIN mimiciv_hosp.admissions a ON a.hadm_id=c.hadm_id
            WHERE c.hadm_id IN (SELECT hadm_id FROM npsle2.abd_dx))
SELECT 'S1 CTD + ICU + 急性脑功能障碍 (全部stay)' AS step, (SELECT count(*) FROM s1) AS n
UNION ALL SELECT 'S2 排除 年龄<18', (SELECT count(*) FROM s2 WHERE age>=18)
UNION ALL SELECT 'S3 排除 ICU住院<24h', (SELECT count(*) FROM s2 WHERE age>=18 AND los>=1)
UNION ALL SELECT 'S4 排除 结构性脑损伤', (SELECT count(*) FROM s2 WHERE age>=18 AND los>=1
            AND hadm_id NOT IN (SELECT hadm_id FROM npsle2.struct_brain))
UNION ALL SELECT 'S5 每患者仅取首次合格ICU => 全CTD队列', (SELECT count(*) FROM npsle2.cohort)
UNION ALL SELECT 'S6 其中 CNS-CTD 核心队列(排除仅RA)', (SELECT count(*) FROM npsle2.cohort WHERE is_cns_ctd=1);

\echo '=== 病种构成（可重叠） ==='
SELECT '全CTD队列' AS grp, count(*) AS n, sum(is_sle) AS SLE, sum(is_vasculitis) AS vasculitis,
       sum(is_sjogren_mctd) AS sjogren_mctd, sum(is_myositis) AS myositis, sum(is_ssc) AS ssc, sum(is_ra) AS RA
FROM npsle2.cohort
UNION ALL
SELECT 'CNS-CTD核心队列', count(*), sum(is_sle), sum(is_vasculitis), sum(is_sjogren_mctd),
       sum(is_myositis), sum(is_ssc), sum(is_ra)
FROM npsle2.cohort WHERE is_cns_ctd=1;

\echo '=== 基本特征对比 ==='
SELECT '全CTD' AS grp, count(*) n, round(avg(age)::numeric,1) age_mean,
       count(*) FILTER (WHERE gender='F') female, round(avg(los)::numeric,2) icu_los,
       count(*) FILTER (WHERE hospital_expire_flag=1) died,
       round(100.0*count(*) FILTER (WHERE hospital_expire_flag=1)/count(*),1) died_pct
FROM npsle2.cohort
UNION ALL
SELECT 'CNS-CTD', count(*), round(avg(age)::numeric,1), count(*) FILTER (WHERE gender='F'),
       round(avg(los)::numeric,2), count(*) FILTER (WHERE hospital_expire_flag=1),
       round(100.0*count(*) FILTER (WHERE hospital_expire_flag=1)/count(*),1)
FROM npsle2.cohort WHERE is_cns_ctd=1
UNION ALL
SELECT 'SLE亚组', count(*), round(avg(age)::numeric,1), count(*) FILTER (WHERE gender='F'),
       round(avg(los)::numeric,2), count(*) FILTER (WHERE hospital_expire_flag=1),
       round(100.0*count(*) FILTER (WHERE hospital_expire_flag=1)/count(*),1)
FROM npsle2.cohort WHERE is_sle=1;
