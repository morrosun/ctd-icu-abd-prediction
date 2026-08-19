-- 53_mimic_fever_check.sql  MIMIC 侧发热/低体温二分类核查 + 变量清单
\pset pager off

\echo '=== [1] MIMIC 发热率（对照 eICU 22.1% vs 42.5%）==='
SELECT inf_conf, COUNT(*) n,
  COUNT(temperature_max) AS n_temp,
  ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY temperature_max)::numeric,1) AS tmax_p50,
  SUM(CASE WHEN temperature_max >= 38.0 THEN 1 ELSE 0 END) AS n_fever38,
  ROUND(100.0*SUM(CASE WHEN temperature_max >= 38.0 THEN 1 ELSE 0 END)/NULLIF(COUNT(temperature_max),0),1) AS pct_fever38,
  SUM(CASE WHEN temperature_max >= 38.3 THEN 1 ELSE 0 END) AS n_fever383,
  ROUND(100.0*SUM(CASE WHEN temperature_max >= 38.3 THEN 1 ELSE 0 END)/NULLIF(COUNT(temperature_max),0),1) AS pct_fever383,
  SUM(CASE WHEN temperature_min < 36.0 THEN 1 ELSE 0 END) AS n_hypo36,
  ROUND(100.0*SUM(CASE WHEN temperature_min < 36.0 THEN 1 ELSE 0 END)/NULLIF(COUNT(temperature_min),0),1) AS pct_hypo36,
  SUM(CASE WHEN temperature_max >= 38.0 OR temperature_min < 36.0 THEN 1 ELSE 0 END) AS n_abn_temp,
  ROUND(100.0*SUM(CASE WHEN temperature_max >= 38.0 OR temperature_min < 36.0 THEN 1 ELSE 0 END)/NULLIF(COUNT(temperature_max),0),1) AS pct_abn_temp
FROM npsle2.ml_final GROUP BY 1 ORDER BY 1;

\echo ''
\echo '=== [2] ml_final 列清单 ==='
SELECT string_agg(column_name, ', ' ORDER BY ordinal_position) AS cols
FROM information_schema.columns
WHERE table_schema='npsle2' AND table_name='ml_final';
