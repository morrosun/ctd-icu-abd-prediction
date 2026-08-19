-- 建模变量可得性（CTD 队列，基于 mimiciv_derived first_day_* ）
\echo '=== first_day_* 派生表在队列中的覆盖 ==='
SELECT 'cohort_all' AS grp, count(*) AS n FROM npsle2.cohort
UNION ALL SELECT 'first_day_sofa', count(*) FROM npsle2.cohort c JOIN mimiciv_derived.first_day_sofa f USING (stay_id)
UNION ALL SELECT 'first_day_gcs', count(*) FROM npsle2.cohort c JOIN mimiciv_derived.first_day_gcs f USING (stay_id)
UNION ALL SELECT 'first_day_vitalsign', count(*) FROM npsle2.cohort c JOIN mimiciv_derived.first_day_vitalsign f USING (stay_id)
UNION ALL SELECT 'first_day_lab', count(*) FROM npsle2.cohort c JOIN mimiciv_derived.first_day_lab f USING (stay_id)
UNION ALL SELECT 'charlson', count(*) FROM npsle2.cohort c JOIN mimiciv_derived.charlson f USING (hadm_id)
UNION ALL SELECT 'sapsii', count(*) FROM npsle2.cohort c JOIN mimiciv_derived.sapsii f USING (stay_id)
UNION ALL SELECT 'apsiii', count(*) FROM npsle2.cohort c JOIN mimiciv_derived.apsiii f USING (stay_id);

\echo '=== first_day_lab 各项非缺失率 (全CTD队列 n=617) ==='
SELECT
  round(100.0*count(wbc_min)/count(*),1)         AS wbc,
  round(100.0*count(platelets_min)/count(*),1)   AS platelet,
  round(100.0*count(hemoglobin_min)/count(*),1)  AS hgb,
  round(100.0*count(creatinine_max)/count(*),1)  AS creat,
  round(100.0*count(bun_max)/count(*),1)         AS bun,
  round(100.0*count(sodium_min)/count(*),1)      AS sodium,
  round(100.0*count(bicarbonate_min)/count(*),1) AS bicarb,
  round(100.0*count(lactate_max)/count(*),1)     AS lactate,
  round(100.0*count(albumin_min)/count(*),1)     AS albumin,
  round(100.0*count(bilirubin_total_max)/count(*),1) AS bili,
  round(100.0*count(inr_max)/count(*),1)         AS inr,
  round(100.0*count(glucose_max)/count(*),1)     AS glucose
FROM npsle2.cohort c JOIN mimiciv_derived.first_day_lab f USING (stay_id);

\echo '=== 中性粒/淋巴细胞绝对值 24h 覆盖 (用于 NLR) ==='
WITH n AS (SELECT count(*)::numeric t FROM npsle2.cohort)
SELECT x.lab, count(DISTINCT c.stay_id) AS cnt,
       round(100.0*count(DISTINCT c.stay_id)/(SELECT t FROM n),1) AS pct
FROM npsle2.cohort c
JOIN mimiciv_hosp.labevents l ON l.hadm_id=c.hadm_id AND l.valuenum IS NOT NULL
 AND l.charttime BETWEEN c.intime - interval '6 hour' AND c.intime + interval '24 hour'
JOIN (VALUES (51256,'Neutrophils_pct'),(51244,'Lymphocytes_pct'),(51254,'Monocytes_pct'),
             (52075,'AbsNeutrophil'),(51133,'AbsLymphocyte'),(50889,'CRP'),(51288,'ESR')
     ) AS x(id,lab) ON l.itemid=x.id
GROUP BY x.lab ORDER BY cnt DESC;

\echo '=== 结局分布 ==='
SELECT '全CTD' AS grp, count(*) n,
  count(*) FILTER (WHERE hospital_expire_flag=1) AS 院内死亡,
  count(*) FILTER (WHERE dod IS NOT NULL AND dod <= admittime + interval '90 day') AS 死亡90天
FROM npsle2.cohort
UNION ALL
SELECT 'CNS-CTD', count(*), count(*) FILTER (WHERE hospital_expire_flag=1),
  count(*) FILTER (WHERE dod IS NOT NULL AND dod <= admittime + interval '90 day')
FROM npsle2.cohort WHERE is_cns_ctd=1
UNION ALL
SELECT 'SLE', count(*), count(*) FILTER (WHERE hospital_expire_flag=1),
  count(*) FILTER (WHERE dod IS NOT NULL AND dod <= admittime + interval '90 day')
FROM npsle2.cohort WHERE is_sle=1;

\echo '=== 感染相关 vs 非感染相关 的结局差异（初步信号） ==='
SELECT p.infection_evi AS 感染证据, count(*) AS n,
  count(*) FILTER (WHERE c.hospital_expire_flag=1) AS 死亡,
  round(100.0*count(*) FILTER (WHERE c.hospital_expire_flag=1)/count(*),1) AS 死亡率pct,
  round(avg(c.los)::numeric,2) AS ICU天数
FROM npsle2.phenotype p JOIN npsle2.cohort c USING (stay_id)
GROUP BY 1 ORDER BY 1;
