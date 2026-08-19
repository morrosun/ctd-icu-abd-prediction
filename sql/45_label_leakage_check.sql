\pset border 2
\echo '=== A. infection_evi 构成拆解（617 例）==='
SELECT
  COUNT(*)                                                        AS n_all,
  SUM(infection_evi)                                              AS n_inf,
  SUM(cul_pos)                                                    AS n_culpos,
  SUM(sepsis3)                                                    AS n_sepsis3,
  SUM(CASE WHEN cul_pos=1 AND sepsis3=1 THEN 1 ELSE 0 END)        AS n_both,
  SUM(CASE WHEN cul_pos=1 AND sepsis3=0 THEN 1 ELSE 0 END)        AS n_cul_only,
  SUM(CASE WHEN cul_pos=0 AND sepsis3=1 THEN 1 ELSE 0 END)        AS n_sep_only
FROM npsle2.phenotype;

\echo ''
\echo '=== B. 各培养部位阳性数 ==='
SELECT SUM(bld_pos) AS blood, SUM(csf_pos) AS csf, SUM(resp_pos) AS resp,
       SUM(urine_pos) AS urine, SUM(cul_pos) AS any_culture
FROM npsle2.phenotype;

\echo ''
\echo '=== C. 若标签仅用"培养阳性"（无 SOFA 泄漏），组间规模 ==='
SELECT cul_pos, COUNT(*) AS n,
       ROUND(100.0*AVG(c.hospital_expire_flag),1) AS inhosp_death_pct
FROM npsle2.phenotype p JOIN npsle2.cohort c USING (stay_id)
GROUP BY cul_pos ORDER BY cul_pos;

\echo ''
\echo '=== D. ICD 感染诊断编码覆盖（本次住院任意位置）==='
DROP TABLE IF EXISTS npsle2.tmp_infdx;
CREATE TABLE npsle2.tmp_infdx AS
SELECT DISTINCT c.stay_id,
  MAX(CASE WHEN d.icd_version=10 AND (
        d.icd_code LIKE 'A4%'  OR d.icd_code LIKE 'A41%' OR d.icd_code LIKE 'B95%'
     OR d.icd_code LIKE 'B96%' OR d.icd_code LIKE 'B97%' OR d.icd_code LIKE 'J1%'
     OR d.icd_code LIKE 'J15%' OR d.icd_code LIKE 'J18%' OR d.icd_code LIKE 'N39%'
     OR d.icd_code LIKE 'T814%' OR d.icd_code LIKE 'R652%' OR d.icd_code LIKE 'G00%'
     OR d.icd_code LIKE 'G01%' OR d.icd_code LIKE 'G02%' OR d.icd_code LIKE 'G03%'
     OR d.icd_code LIKE 'G04%' OR d.icd_code LIKE 'A87%' OR d.icd_code LIKE 'K65%'
     OR d.icd_code LIKE 'L03%' OR d.icd_code LIKE 'I33%')
     THEN 1 ELSE 0 END) AS icd10_inf,
  MAX(CASE WHEN d.icd_version=9 AND (
        d.icd_code LIKE '038%' OR d.icd_code LIKE '99591%' OR d.icd_code LIKE '99592%'
     OR d.icd_code LIKE '78552%' OR d.icd_code LIKE '480%' OR d.icd_code LIKE '481%'
     OR d.icd_code LIKE '482%' OR d.icd_code LIKE '483%' OR d.icd_code LIKE '485%'
     OR d.icd_code LIKE '486%' OR d.icd_code LIKE '5990%' OR d.icd_code LIKE '320%'
     OR d.icd_code LIKE '321%' OR d.icd_code LIKE '322%' OR d.icd_code LIKE '3239%'
     OR d.icd_code LIKE '567%' OR d.icd_code LIKE '682%' OR d.icd_code LIKE '4210%')
     THEN 1 ELSE 0 END) AS icd9_inf
FROM npsle2.cohort c
JOIN mimiciv_hosp.diagnoses_icd d ON d.hadm_id = c.hadm_id
GROUP BY c.stay_id;

SELECT COUNT(*) AS n,
       SUM(GREATEST(icd10_inf, icd9_inf)) AS n_icd_infection
FROM npsle2.tmp_infdx;

\echo ''
\echo '=== E. 三种标签定义交叉（培养 / ICD / sepsis3）==='
SELECT
  p.cul_pos,
  GREATEST(i.icd10_inf, i.icd9_inf) AS icd_inf,
  p.sepsis3,
  COUNT(*) AS n
FROM npsle2.phenotype p
LEFT JOIN npsle2.tmp_infdx i USING (stay_id)
GROUP BY 1,2,3 ORDER BY 1,2,3;

\echo ''
\echo '=== F. 候选主标签：培养阳性 OR ICD感染码（不含SOFA）==='
SELECT
  CASE WHEN p.cul_pos=1 OR GREATEST(i.icd10_inf,i.icd9_inf)=1 THEN 1 ELSE 0 END AS lab_inf,
  COUNT(*) AS n,
  ROUND(100.0*AVG(c.hospital_expire_flag),1) AS inhosp_death_pct,
  ROUND(AVG(c.los)::numeric,2) AS icu_los_d
FROM npsle2.phenotype p
JOIN npsle2.cohort c USING (stay_id)
LEFT JOIN npsle2.tmp_infdx i USING (stay_id)
GROUP BY 1 ORDER BY 1;

\echo ''
\echo '=== G. 同上，限 SLE 亚组 ==='
SELECT
  CASE WHEN p.cul_pos=1 OR GREATEST(i.icd10_inf,i.icd9_inf)=1 THEN 1 ELSE 0 END AS lab_inf,
  COUNT(*) AS n
FROM npsle2.phenotype p
LEFT JOIN npsle2.tmp_infdx i USING (stay_id)
WHERE p.is_sle=1
GROUP BY 1 ORDER BY 1;
