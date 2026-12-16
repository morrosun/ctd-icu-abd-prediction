\pset border 2
\set ON_ERROR_STOP on

-- =====================================================================
-- #1 ICD 感染码错分（相对培养）+ #7 处置变量时间窗 + 导出免疫/CRP
-- =====================================================================

\echo '=== #1 复合标签第二分支的错分：培养(金标准近似) × ICD感染码 ==='
\echo '--- 全队列 2x2：行=cul_pos, 列=icd_inf ---'
SELECT cul_pos, icd_inf, COUNT(*) n
FROM npsle2.label_main GROUP BY 1,2 ORDER BY 1,2;

\echo ''
\echo '--- 复合标签 inf_conf 的构成拆解 ---'
SELECT
  SUM((cul_pos=1)::int)                                            AS cul_pos_total,
  SUM((cul_pos=1 AND icd_inf=1 AND abx_early=1)::int)             AS cul_and_icd_and_abx,
  SUM((cul_pos=0 AND icd_inf=1 AND abx_early=1)::int)             AS icd_abx_only_no_cul,  -- 仅靠第二分支纳入
  SUM((cul_pos=1 AND NOT(icd_inf=1 AND abx_early=1))::int)        AS cul_only,
  SUM(inf_conf)                                                   AS inf_conf_total
FROM npsle2.label_main;

\echo ''
\echo '--- 在"培养阴性"人群中，ICD+abx 判为感染者的比例（潜在假阳方向）---'
SELECT
  ROUND(100.0*SUM((cul_pos=0 AND icd_inf=1 AND abx_early=1)::int)
        / NULLIF(SUM((cul_pos=0)::int),0),1) AS pct_labelled_inf_among_culneg
FROM npsle2.label_main;

\echo ''
\echo '--- 在"培养阳性"人群中，未被 ICD 码捕获的比例（潜在假阴方向；但仍被 cul_pos 纳入）---'
SELECT
  SUM((cul_pos=1)::int) AS n_culpos,
  SUM((cul_pos=1 AND icd_inf=0)::int) AS n_culpos_icd_miss,
  ROUND(100.0*SUM((cul_pos=1 AND icd_inf=0)::int)/NULLIF(SUM((cul_pos=1)::int),0),1) AS pct_icd_miss_among_culpos
FROM npsle2.label_main;

\echo ''
\echo '=== #7 处置类变量相对抗生素启动的时点（升压药/机械通气 vs abx_first）==='
-- 升压药首次时点
DROP TABLE IF EXISTS npsle2.tmp_vaso_t;
CREATE TEMP TABLE tmp_vaso_t AS
SELECT c.stay_id, MIN(n.starttime) AS vaso_start
FROM npsle2.cohort c
JOIN mimiciv_derived.norepinephrine_equivalent_dose n ON n.stay_id = c.stay_id
WHERE n.starttime <= c.intime + INTERVAL '24 hour'
GROUP BY c.stay_id;

-- 机械通气首次时点
DROP TABLE IF EXISTS npsle2.tmp_mv_t;
CREATE TEMP TABLE tmp_mv_t AS
SELECT c.stay_id, MIN(v.starttime) AS mv_start
FROM npsle2.cohort c
JOIN mimiciv_derived.ventilation v ON v.stay_id = c.stay_id
WHERE v.ventilation_status IN ('InvasiveVent','Tracheostomy')
  AND v.starttime <= c.intime + INTERVAL '24 hour'
GROUP BY c.stay_id;

\echo '--- 升压药启动 vs 抗生素启动（小时差 = vaso - abx；负=升压药在抗生素前）---'
SELECT
  COUNT(*) n_with_both,
  ROUND(percentile_cont(0.5) WITHIN GROUP (
    ORDER BY EXTRACT(EPOCH FROM (v.vaso_start - a.abx_first))/3600.0)::numeric,1) AS median_hours_vaso_minus_abx,
  SUM((v.vaso_start < a.abx_first)::int) AS n_vaso_before_abx,
  SUM((v.vaso_start >= a.abx_first)::int) AS n_vaso_after_abx
FROM tmp_vaso_t v JOIN npsle2.abx_early a USING (stay_id);

\echo '--- 机械通气启动 vs 抗生素启动 ---'
SELECT
  COUNT(*) n_with_both,
  ROUND(percentile_cont(0.5) WITHIN GROUP (
    ORDER BY EXTRACT(EPOCH FROM (m.mv_start - a.abx_first))/3600.0)::numeric,1) AS median_hours_mv_minus_abx,
  SUM((m.mv_start < a.abx_first)::int) AS n_mv_before_abx,
  SUM((m.mv_start >= a.abx_first)::int) AS n_mv_after_abx
FROM tmp_mv_t m JOIN npsle2.abx_early a USING (stay_id);

\echo ''
\echo '=== 导出：免疫抑制 + CRP(24h/72h) 供 R 敏感性分析 ==='
DROP TABLE IF EXISTS npsle2.crp72;
CREATE TABLE npsle2.crp72 AS
WITH lab AS (
  SELECT c.stay_id, le.charttime, le.valuenum,
         (le.charttime BETWEEN c.intime - INTERVAL '6 hour' AND c.intime + INTERVAL '72 hour') AS in72
  FROM npsle2.cohort c
  JOIN mimiciv_hosp.labevents le ON le.hadm_id = c.hadm_id
  WHERE le.itemid IN (50889,51652) AND le.valuenum IS NOT NULL
)
SELECT c.stay_id,
  MAX(CASE WHEN in72 THEN valuenum END) AS crp_max_72h
FROM npsle2.cohort c LEFT JOIN lab ON lab.stay_id=c.stay_id
GROUP BY c.stay_id;
CREATE INDEX ON npsle2.crp72(stay_id);

\copy (SELECT l.stay_id, l.inf_conf, l.inf_cul, i.immuno_any, i.intensive_immunosupp, i.steroid_sys, i.hcq, b.crp_max_24h, cr.crp_max_72h FROM npsle2.label_main l JOIN npsle2.immuno_all i USING(stay_id) JOIN npsle2.biomarker_cov b USING(stay_id) JOIN npsle2.crp72 cr USING(stay_id) ORDER BY l.stay_id) TO 'data/mimic_immuno_bio.csv'  -- client-side path relative to psql working directory WITH (FORMAT csv, HEADER true);

\echo 'exported data/mimic_immuno_bio.csv'
SELECT COUNT(*) AS crp72_available FROM npsle2.crp72 WHERE crp_max_72h IS NOT NULL;
