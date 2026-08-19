-- 69_eicu_temp_fix.sql
-- eICU 体温覆盖率修复探查：vitalperiodic / vitalaperiodic / nursecharting
\pset pager off

\echo '=== [1] nursecharting 中与体温相关的 celllabel 取值 ==='
SELECT nursingchartcelltypevallabel, nursingchartcelltypevalname, count(*) AS n
FROM eicu_crd.nursecharting
WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.ml_eicu)
  AND (lower(nursingchartcelltypevallabel) LIKE '%temp%'
       OR lower(nursingchartcelltypevalname) LIKE '%temp%')
GROUP BY 1,2 ORDER BY n DESC LIMIT 30;

\echo ''
\echo '=== [2] 各来源体温覆盖人数（窗口 -360 ~ 1440 min） ==='
WITH coh AS (SELECT patientunitstayid FROM npsle2.ml_eicu),
vp AS (
  SELECT DISTINCT patientunitstayid FROM eicu_crd.vitalperiodic
  WHERE patientunitstayid IN (SELECT patientunitstayid FROM coh)
    AND observationoffset BETWEEN -360 AND 1440 AND temperature IS NOT NULL
),
va AS (
  SELECT DISTINCT patientunitstayid FROM eicu_crd.vitalaperiodic
  WHERE patientunitstayid IN (SELECT patientunitstayid FROM coh)
    AND observationoffset BETWEEN -360 AND 1440
),
nc AS (
  SELECT DISTINCT patientunitstayid FROM eicu_crd.nursecharting
  WHERE patientunitstayid IN (SELECT patientunitstayid FROM coh)
    AND nursingchartoffset BETWEEN -360 AND 1440
    AND nursingchartcelltypevallabel = 'Temperature'
    AND nursingchartcelltypevalname IN ('Temperature (C)','Temperature (F)')
    AND nursingchartvalue ~ '^[0-9.]+$'
)
SELECT
  (SELECT count(*) FROM coh)                                  AS n_cohort,
  (SELECT count(*) FROM vp)                                   AS n_vitalperiodic,
  (SELECT count(*) FROM nc)                                   AS n_nursecharting,
  (SELECT count(*) FROM (SELECT patientunitstayid FROM vp UNION SELECT patientunitstayid FROM nc) u) AS n_union;

\echo ''
\echo '=== [3] nursecharting 体温单位分布与数值范围 ==='
SELECT nursingchartcelltypevalname,
       count(*) AS n,
       round(min(nursingchartvalue::numeric),1) AS v_min,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY nursingchartvalue::numeric)::numeric,1) AS v_p50,
       round(max(nursingchartvalue::numeric),1) AS v_max
FROM eicu_crd.nursecharting
WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.ml_eicu)
  AND nursingchartoffset BETWEEN -360 AND 1440
  AND nursingchartcelltypevallabel = 'Temperature'
  AND nursingchartcelltypevalname IN ('Temperature (C)','Temperature (F)')
  AND nursingchartvalue ~ '^[0-9.]+$'
GROUP BY 1;

\echo ''
\echo '=== [4] 乳酸/其它稀疏项：放宽窗口到 -720~1440 是否改善 ==='
WITH coh AS (SELECT patientunitstayid FROM npsle2.ml_eicu)
SELECT labname,
       count(DISTINCT patientunitstayid) FILTER (WHERE labresultoffset BETWEEN -360 AND 1440) AS n_w1,
       count(DISTINCT patientunitstayid) FILTER (WHERE labresultoffset BETWEEN -720 AND 1440) AS n_w2
FROM eicu_crd.lab
WHERE patientunitstayid IN (SELECT patientunitstayid FROM coh)
  AND labname IN ('lactate','PT - INR','PT','PTT','ALT (SGPT)','AST (SGOT)','total bilirubin',
                  'alkaline phos.','pH','paO2','paCO2','Base Excess','anion gap')
GROUP BY 1 ORDER BY n_w2 DESC;
