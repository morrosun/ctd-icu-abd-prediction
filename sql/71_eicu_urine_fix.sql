/* =====================================================================
   71_eicu_urine_fix.sql
   修复 eICU 24h 尿量：
   - apacheapsvar.urine 用 -1 表示缺失
   - 补充 intakeoutput 表按 cellpath 汇总 0~1440min 尿量
   ===================================================================== */
\set ON_ERROR_STOP on
\pset pager off

\echo '=== [1] apacheapsvar.urine 取值分布 ==='
SELECT CASE WHEN a.urine IS NULL THEN 'NULL'
            WHEN a.urine < 0 THEN 'neg(-1 哨兵)'
            WHEN a.urine = 0 THEN 'zero'
            ELSE 'positive' END AS cat,
       count(*) AS n
FROM npsle2.cohort c LEFT JOIN eicu_crd.apacheapsvar a USING (patientunitstayid)
GROUP BY 1 ORDER BY n DESC;

\echo ''
\echo '=== [2] intakeoutput 中尿量相关 cellpath（本队列）==='
SELECT cellpath, count(DISTINCT patientunitstayid) AS n_pt, count(*) AS n_row
FROM eicu_crd.intakeoutput
WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.cohort)
  AND intakeoutputoffset BETWEEN 0 AND 1440
  AND lower(cellpath) LIKE '%urine%'
GROUP BY 1 ORDER BY n_pt DESC LIMIT 15;

\echo ''
\echo '=== [3] 构建修复后的尿量 ==='
DROP TABLE IF EXISTS npsle2.fd_urine CASCADE;
CREATE TABLE npsle2.fd_urine AS
WITH io AS (
  SELECT patientunitstayid, SUM(cellvaluenumeric) AS uo_io
  FROM eicu_crd.intakeoutput
  WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.cohort)
    AND intakeoutputoffset BETWEEN 0 AND 1440
    AND lower(cellpath) LIKE '%output%'
    AND lower(cellpath) ~ '(urine|foley|void)'
    AND cellvaluenumeric BETWEEN 0 AND 15000
  GROUP BY 1
), ap AS (
  SELECT patientunitstayid, NULLIF(GREATEST(urine, -1), -1) AS uo_ap
  FROM eicu_crd.apacheapsvar
  WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.cohort)
)
SELECT c.patientunitstayid,
       COALESCE(io.uo_io, ap.uo_ap) AS urineoutput
FROM npsle2.cohort c
LEFT JOIN io ON io.patientunitstayid = c.patientunitstayid
LEFT JOIN ap ON ap.patientunitstayid = c.patientunitstayid;
CREATE INDEX ON npsle2.fd_urine(patientunitstayid);

SELECT count(*) AS n, count(urineoutput) AS n_have,
       ROUND(100.0*count(urineoutput)/count(*),1) AS pct,
       ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY urineoutput)::numeric,0) AS q1,
       ROUND(PERCENTILE_CONT(0.5)  WITHIN GROUP (ORDER BY urineoutput)::numeric,0) AS p50,
       ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY urineoutput)::numeric,0) AS q3
FROM npsle2.fd_urine;

UPDATE npsle2.ml_eicu m
SET urineoutput = u.urineoutput
FROM npsle2.fd_urine u
WHERE u.patientunitstayid = m.patientunitstayid;

\echo ''
\echo '=== [4] 修复后按感染分组 ==='
SELECT inf_conf, count(*) n, count(urineoutput) n_have,
       ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY urineoutput)::numeric,0) AS uo_p50
FROM npsle2.ml_eicu GROUP BY 1 ORDER BY 1;
