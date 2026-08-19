/* =====================================================================
   65_eicu_label_v2.sql  eICU 标签（修订版）
   修订点：
     1) 感染诊断排除 fever / leukocytosis / bandemia / SIRS 等非确诊条目
     2) 抗生素 = treatment 表 ∪ medication 表（eICU treatment 表漏报严重）
     3) 培养证据在 eICU 仅覆盖 3/110，标签实际由"感染诊断+早期抗生素"驱动
   ===================================================================== */
\set ON_ERROR_STOP on
\pset border 2

/* ---------- 感染诊断（严格：确诊感染综合征） ---------- */
DROP TABLE IF EXISTS npsle2.evi_infdx CASCADE;
CREATE TABLE npsle2.evi_infdx AS
SELECT c.patientunitstayid,
  MAX(CASE WHEN d.patientunitstayid IS NOT NULL THEN 1 ELSE 0 END) AS icd_inf,
  MAX(CASE WHEN d.diagnosisstring ~* '\m(sepsis|septic)\M'
            AND d.diagnosisstring !~* 'signs and symptoms' THEN 1 ELSE 0 END) AS dx_sepsis,
  MAX(CASE WHEN d.diagnosisstring ~* '\mpneumonia\M'  THEN 1 ELSE 0 END) AS dx_pna,
  MAX(CASE WHEN d.diagnosisstring ~* '\m(urinary tract infection|pyelonephritis)\M' THEN 1 ELSE 0 END) AS dx_uti,
  MAX(CASE WHEN d.diagnosisstring ILIKE 'infectious diseases|CNS infections%'
            OR d.diagnosisstring ~* '\m(meningitis|brain abscess)\M' THEN 1 ELSE 0 END) AS dx_cns_inf,
  MAX(CASE WHEN d.diagnosisstring ~* '\mbacteremia\M' THEN 1 ELSE 0 END) AS dx_bacteremia
FROM npsle2.cohort c
LEFT JOIN eicu_crd.diagnosis d
       ON d.patientunitstayid = c.patientunitstayid
      /* 纳入：明确感染综合征 */
      AND d.diagnosisstring ~* '\m(sepsis|septic|pneumonia|bacteremia|urinary tract infection|pyelonephritis|meningitis|encephalitis|cellulitis|endocarditis|abscess|empyema|peritonitis|osteomyelitis|cholangitis|cholecystitis|colitis|fasciitis|septicemia)\M'
      /* 排除：非确诊/非感染条目 */
      AND d.diagnosisstring !~* '\m(fever|leukocytosis|bandemia|SIRS|prophyla)\M'
      AND d.diagnosisstring !~* 'signs and symptoms of sepsis'
      AND d.diagnosisstring !~* 'high risk'
      /* 排除：SLE 相关的非感染性脑炎（属免疫活动，不是感染） */
      AND NOT (d.diagnosisstring ~* '\mencephalitis\M'
               AND d.diagnosisstring ~* '(lupus|SLE|non-infectious|vasculitis|autoimmune)')
GROUP BY c.patientunitstayid;

/* ---------- 早期抗生素：treatment ∪ medication，窗口 -24h ~ +48h ---------- */
DROP TABLE IF EXISTS npsle2.abx_early CASCADE;
CREATE TABLE npsle2.abx_early AS
WITH t_abx AS (
  SELECT DISTINCT t.patientunitstayid
  FROM eicu_crd.treatment t
  JOIN npsle2.cohort c ON c.patientunitstayid = t.patientunitstayid
  WHERE t.treatmentoffset BETWEEN -1440 AND 2880
    AND ( t.treatmentstring ILIKE '%therapeutic antibacterials%'
       OR t.treatmentstring ILIKE 'pulmonary|medications|antibacterials%' )
    AND t.treatmentstring NOT ILIKE '%prophylactic%'
), m_abx AS (
  SELECT DISTINCT m.patientunitstayid
  FROM eicu_crd.medication m
  JOIN npsle2.cohort c ON c.patientunitstayid = m.patientunitstayid
  WHERE m.drugstartoffset BETWEEN -1440 AND 2880
    AND m.drugname ~* '(vancomycin|piperacillin|tazobactam|zosyn|cefepime|ceftriaxone|rocephin|meropenem|imipenem|ertapenem|levofloxacin|ciprofloxacin|moxifloxacin|azithromycin|metronidazole|flagyl|ampicillin|unasyn|nafcillin|oxacillin|clindamycin|linezolid|daptomycin|gentamicin|tobramycin|amikacin|aztreonam|ceftazidime|cefazolin|ancef|doxycycline|tigecycline|colistin|polymyxin|sulfamethoxazole|bactrim|penicillin|amoxicillin|augmentin|cefuroxime|cefotaxime|cefoxitin|ceftaroline|maxipime)'
)
SELECT c.patientunitstayid,
       CASE WHEN c.patientunitstayid IN (SELECT patientunitstayid FROM t_abx)
                OR c.patientunitstayid IN (SELECT patientunitstayid FROM m_abx)
            THEN 1 ELSE 0 END AS abx_early
FROM npsle2.cohort c;
CREATE INDEX ON npsle2.abx_early(patientunitstayid);

/* ---------- 主标签 ---------- */
DROP TABLE IF EXISTS npsle2.label_main CASCADE;
CREATE TABLE npsle2.label_main AS
SELECT c.patientunitstayid,
  COALESCE(i.cul_pos,0)   AS cul_pos,
  COALESCE(x.icd_inf,0)   AS icd_inf,
  COALESCE(x.dx_sepsis,0) AS dx_sepsis,
  COALESCE(x.dx_pna,0)    AS dx_pna,
  COALESCE(x.dx_uti,0)    AS dx_uti,
  COALESCE(x.dx_cns_inf,0) AS dx_cns_inf,
  COALESCE(a.abx_early,0) AS abx_early,
  COALESCE(m.immune_tx_evi,0) AS immune_tx_evi,
  CASE WHEN COALESCE(i.cul_pos,0)=1
         OR (COALESCE(x.icd_inf,0)=1 AND COALESCE(a.abx_early,0)=1)
       THEN 1 ELSE 0 END AS inf_conf
FROM npsle2.cohort c
LEFT JOIN npsle2.evi_infection i USING (patientunitstayid)
LEFT JOIN npsle2.evi_infdx     x USING (patientunitstayid)
LEFT JOIN npsle2.abx_early     a USING (patientunitstayid)
LEFT JOIN npsle2.evi_immune    m USING (patientunitstayid);
CREATE INDEX ON npsle2.label_main(patientunitstayid);

\echo '=== eICU 主标签分布（修订后）==='
SELECT l.inf_conf, COUNT(*) n,
       SUM(c.hospital_expire_flag) died,
       ROUND(100.0*SUM(c.hospital_expire_flag)/COUNT(*),1) died_pct,
       ROUND(AVG(c.los)::numeric,2) icu_los,
       ROUND(AVG(c.age)::numeric,1) age
FROM npsle2.label_main l JOIN npsle2.cohort c USING (patientunitstayid)
GROUP BY 1 ORDER BY 1;

\echo ''
\echo '=== 标签成分 ==='
SELECT SUM(icd_inf) infdx, SUM(abx_early) abx, SUM(dx_sepsis) sepsis,
       SUM(dx_pna) pna, SUM(dx_uti) uti, SUM(dx_cns_inf) cns_inf,
       SUM(inf_conf) inf_conf, COUNT(*) n
FROM npsle2.label_main;

\echo ''
\echo '=== 抗生素 vs 确诊感染错配（对照 MIMIC 82.3%/60.6%）==='
SELECT ROUND(100.0*AVG(abx_early),1) pct_abx,
       ROUND(100.0*AVG(inf_conf),1)  pct_inf,
       SUM(CASE WHEN abx_early=1 AND inf_conf=0 THEN 1 ELSE 0 END) n_abx_no_inf,
       ROUND(100.0*SUM(CASE WHEN abx_early=1 AND inf_conf=0 THEN 1 ELSE 0 END)
             /NULLIF(SUM(abx_early),0),1) pct_abx_unnecessary
FROM npsle2.label_main;

\echo ''
\echo '=== 亚组 ==='
SELECT 'ALL' grp, inf_conf, COUNT(*) n FROM npsle2.label_main GROUP BY 2
UNION ALL SELECT 'CNS_CTD', l.inf_conf, COUNT(*) FROM npsle2.label_main l
          JOIN npsle2.cohort c USING (patientunitstayid) WHERE c.is_cns_ctd=1 GROUP BY 2
UNION ALL SELECT 'SLE', l.inf_conf, COUNT(*) FROM npsle2.label_main l
          JOIN npsle2.cohort c USING (patientunitstayid) WHERE c.is_sle=1 GROUP BY 2
ORDER BY 1,2;
