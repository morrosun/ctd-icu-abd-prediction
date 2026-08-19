/* =====================================================================
   70_eicu_temp_patch.sql
   修复 eICU 体温：vitalperiodic 仅覆盖 21/110，改用 nursecharting（108/110）
   注意：eICU 中 'Temperature (C)' 标签下混有华氏值，必须按数值域判定单位
   ===================================================================== */
\set ON_ERROR_STOP on
\pset pager off

DROP TABLE IF EXISTS npsle2.fd_temp CASCADE;
CREATE TABLE npsle2.fd_temp AS
WITH raw AS (
  SELECT n.patientunitstayid,
         n.nursingchartvalue::numeric AS v
  FROM eicu_crd.nursecharting n
  WHERE n.patientunitstayid IN (SELECT patientunitstayid FROM npsle2.cohort)
    AND n.nursingchartoffset BETWEEN -360 AND 1440
    AND n.nursingchartcelltypevallabel = 'Temperature'
    AND n.nursingchartcelltypevalname IN ('Temperature (C)','Temperature (F)')
    AND n.nursingchartvalue ~ '^[0-9]+(\.[0-9]+)?$'
), conv AS (
  SELECT patientunitstayid,
         CASE WHEN v BETWEEN 25  AND 45  THEN v                      -- 已是摄氏
              WHEN v BETWEEN 77  AND 113 THEN (v - 32) * 5.0 / 9.0   -- 华氏转摄氏
         END AS temp_c
  FROM raw
), vp AS (   -- 补充 vitalperiodic 里的摄氏值
  SELECT patientunitstayid, temperature AS temp_c
  FROM eicu_crd.vitalperiodic
  WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.cohort)
    AND observationoffset BETWEEN -360 AND 1440
    AND temperature BETWEEN 25 AND 45
), allt AS (
  SELECT * FROM conv WHERE temp_c IS NOT NULL
  UNION ALL
  SELECT * FROM vp
)
SELECT c.patientunitstayid,
       ROUND(MAX(a.temp_c)::numeric, 1) AS temperature_max,
       ROUND(MIN(a.temp_c)::numeric, 1) AS temperature_min
FROM npsle2.cohort c
LEFT JOIN allt a ON a.patientunitstayid = c.patientunitstayid
GROUP BY c.patientunitstayid;
CREATE INDEX ON npsle2.fd_temp(patientunitstayid);

\echo '=== 体温覆盖率修复前后 ==='
SELECT COUNT(*) AS n_total,
       COUNT(temperature_max) AS n_with_temp,
       ROUND(100.0*COUNT(temperature_max)/COUNT(*),1) AS pct_cov,
       ROUND(MIN(temperature_max),1) AS tmax_min,
       ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY temperature_max)::numeric,1) AS tmax_p50,
       ROUND(MAX(temperature_max),1) AS tmax_max
FROM npsle2.fd_temp;

/* ---------- 回填到宽表 ---------- */
UPDATE npsle2.ml_eicu m
SET temperature_max = t.temperature_max,
    temperature_min = t.temperature_min,
    temp_dev = ROUND(GREATEST(ABS(t.temperature_max-37.0), ABS(t.temperature_min-37.0))::numeric,2)
FROM npsle2.fd_temp t
WHERE t.patientunitstayid = m.patientunitstayid;

\echo ''
\echo '=== 修复后：体温/发热在两组的分布 ==='
SELECT inf_conf, COUNT(*) n,
  COUNT(temperature_max) AS n_temp,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY temperature_max)::numeric,1) AS tmax_p50,
  ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY temperature_max)::numeric,1) AS tmax_q1,
  ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY temperature_max)::numeric,1) AS tmax_q3,
  SUM(CASE WHEN temperature_max >= 38.0 THEN 1 ELSE 0 END) AS n_fever38,
  ROUND(100.0*SUM(CASE WHEN temperature_max >= 38.0 THEN 1 ELSE 0 END)/NULLIF(COUNT(temperature_max),0),1) AS pct_fever38,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY temperature_min)::numeric,1) AS tmin_p50
FROM npsle2.ml_eicu GROUP BY 1 ORDER BY 1;
