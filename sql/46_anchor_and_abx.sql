\pset border 2
\echo '=== A. derived 层抗生素/感染怀疑表字段 ==='
\d mimiciv_derived.antibiotic
\echo ''
\d mimiciv_derived.suspicion_of_infection

\echo ''
\echo '=== B. 早期抗生素暴露（ICU intime -24h ~ +48h）==='
DROP TABLE IF EXISTS npsle2.abx_early;
CREATE TABLE npsle2.abx_early AS
SELECT c.stay_id,
       MAX(1) AS abx_early,
       MIN(a.starttime) AS abx_first
FROM npsle2.cohort c
JOIN mimiciv_derived.antibiotic a ON a.hadm_id = c.hadm_id
WHERE a.starttime BETWEEN c.intime - INTERVAL '24 hour'
                      AND c.intime + INTERVAL '48 hour'
GROUP BY c.stay_id;
CREATE INDEX ON npsle2.abx_early(stay_id);

SELECT COUNT(*) AS n_with_early_abx FROM npsle2.abx_early;

\echo ''
\echo '=== C. 时间锚定主标签 inf_conf 定义与规模 ==='
DROP TABLE IF EXISTS npsle2.label_main;
CREATE TABLE npsle2.label_main AS
SELECT
  c.stay_id, c.subject_id, c.hadm_id,
  p.is_sle, p.is_cns_ctd,
  COALESCE(p.cul_pos,0)                          AS cul_pos,
  GREATEST(COALESCE(i.icd10_inf,0), COALESCE(i.icd9_inf,0)) AS icd_inf,
  COALESCE(a.abx_early,0)                        AS abx_early,
  COALESCE(p.sepsis3,0)                          AS sepsis3,
  /* 主标签：培养阳性(窗口内) 或 (ICD感染码 且 早期抗生素) —— 不含 SOFA */
  CASE WHEN COALESCE(p.cul_pos,0)=1
         OR (GREATEST(COALESCE(i.icd10_inf,0),COALESCE(i.icd9_inf,0))=1
             AND COALESCE(a.abx_early,0)=1)
       THEN 1 ELSE 0 END                         AS inf_conf,
  /* 敏感性标签1：仅培养阳性 */
  COALESCE(p.cul_pos,0)                          AS inf_cul,
  /* 敏感性标签2：原 sepsis3 版本 */
  COALESCE(p.infection_evi,0)                    AS inf_sep3
FROM npsle2.cohort c
JOIN npsle2.phenotype p USING (stay_id)
LEFT JOIN npsle2.tmp_infdx i USING (stay_id)
LEFT JOIN npsle2.abx_early a USING (stay_id);
CREATE INDEX ON npsle2.label_main(stay_id);

SELECT inf_conf, COUNT(*) AS n,
       ROUND(100.0*AVG(c.hospital_expire_flag),1) AS inhosp_death_pct,
       ROUND(AVG(c.los)::numeric,2)               AS icu_los_d,
       ROUND(AVG(c.age)::numeric,1)               AS age
FROM npsle2.label_main l JOIN npsle2.cohort c USING (stay_id)
GROUP BY inf_conf ORDER BY inf_conf;

\echo ''
\echo '=== D. 【核心卖点】经验性抗生素 vs 确诊感染的错配 ==='
SELECT
  abx_early,
  inf_conf,
  COUNT(*) AS n
FROM npsle2.label_main
GROUP BY 1,2 ORDER BY 1,2;

\echo ''
\echo '--- 抗生素覆盖率与确诊率 ---'
SELECT
  ROUND(100.0*AVG(abx_early),1)  AS pct_got_abx,
  ROUND(100.0*AVG(inf_conf),1)   AS pct_confirmed_inf,
  SUM(CASE WHEN abx_early=1 AND inf_conf=0 THEN 1 ELSE 0 END) AS n_abx_but_no_inf,
  ROUND(100.0*SUM(CASE WHEN abx_early=1 AND inf_conf=0 THEN 1 ELSE 0 END)
        / NULLIF(SUM(abx_early),0),1) AS pct_abx_unnecessary
FROM npsle2.label_main;

\echo ''
\echo '=== E. 三种标签定义一致性（主 vs 敏感性）==='
SELECT inf_conf, inf_cul, inf_sep3, COUNT(*) AS n
FROM npsle2.label_main GROUP BY 1,2,3 ORDER BY 1,2,3;

\echo ''
\echo '=== F. SLE / CNS-CTD 亚组下主标签分布 ==='
SELECT 'ALL' AS grp, inf_conf, COUNT(*) AS n FROM npsle2.label_main GROUP BY 2
UNION ALL
SELECT 'CNS_CTD', inf_conf, COUNT(*) FROM npsle2.label_main WHERE is_cns_ctd=1 GROUP BY 2
UNION ALL
SELECT 'SLE', inf_conf, COUNT(*) FROM npsle2.label_main WHERE is_sle=1 GROUP BY 2
ORDER BY 1,2;

\echo ''
\echo '=== G. 90天死亡结局（次分析）在主标签两组的分布 ==='
SELECT l.inf_conf,
       COUNT(*) AS n,
       SUM(CASE WHEN c.dod IS NOT NULL
                 AND c.dod <= (c.intime + INTERVAL '90 day')::date THEN 1 ELSE 0 END) AS d90,
       ROUND(100.0*SUM(CASE WHEN c.dod IS NOT NULL
                 AND c.dod <= (c.intime + INTERVAL '90 day')::date THEN 1 ELSE 0 END)/COUNT(*),1) AS d90_pct
FROM npsle2.label_main l JOIN npsle2.cohort c USING (stay_id)
GROUP BY 1 ORDER BY 1;
