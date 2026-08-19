/* 63_eicu_label.sql  eICU 标签（镜像 MIMIC: 培养阳性 OR 感染诊断+早期抗生素） */
\set ON_ERROR_STOP on
\pset border 2

/* ---------- 培养阳性：窗口 -24h ~ +72h ---------- */
DROP TABLE IF EXISTS npsle2.evi_infection CASCADE;
CREATE TABLE npsle2.evi_infection AS
SELECT c.patientunitstayid,
  MAX(CASE WHEN m.organism IS NOT NULL
            AND m.organism NOT ILIKE '%no growth%'
            AND m.organism NOT ILIKE '%mixed flora%' THEN 1 ELSE 0 END) AS cul_pos,
  MAX(CASE WHEN m.culturesite ILIKE '%blood%'
            AND m.organism NOT ILIKE '%no growth%'
            AND m.organism NOT ILIKE '%mixed flora%' THEN 1 ELSE 0 END) AS bld_pos,
  MAX(CASE WHEN (m.culturesite ILIKE '%CSF%' OR m.culturesite ILIKE '%spinal%')
            AND m.organism NOT ILIKE '%no growth%' THEN 1 ELSE 0 END)   AS csf_pos,
  MAX(CASE WHEN (m.culturesite ILIKE '%sputum%' OR m.culturesite ILIKE '%tracheal%'
              OR m.culturesite ILIKE '%bronch%' OR m.culturesite ILIKE '%respiratory%')
            AND m.organism NOT ILIKE '%no growth%'
            AND m.organism NOT ILIKE '%mixed flora%' THEN 1 ELSE 0 END) AS resp_pos,
  MAX(CASE WHEN m.culturesite ILIKE '%urine%'
            AND m.organism NOT ILIKE '%no growth%'
            AND m.organism NOT ILIKE '%mixed flora%' THEN 1 ELSE 0 END) AS urine_pos
FROM npsle2.cohort c
LEFT JOIN eicu_crd.microlab m
       ON m.patientunitstayid = c.patientunitstayid
      AND m.culturetakenoffset BETWEEN -1440 AND 4320
GROUP BY c.patientunitstayid;

/* ---------- 感染诊断 ---------- */
DROP TABLE IF EXISTS npsle2.evi_infdx CASCADE;
CREATE TABLE npsle2.evi_infdx AS
SELECT c.patientunitstayid,
  MAX(CASE WHEN d.patientunitstayid IS NOT NULL THEN 1 ELSE 0 END) AS icd_inf,
  MAX(CASE WHEN d.diagnosisstring ~* '\m(sepsis|septic)\M' THEN 1 ELSE 0 END) AS dx_sepsis,
  MAX(CASE WHEN d.diagnosisstring ~* '\mpneumonia\M'       THEN 1 ELSE 0 END) AS dx_pna,
  MAX(CASE WHEN d.diagnosisstring ~* '\m(urinary tract infection|pyelonephritis)\M' THEN 1 ELSE 0 END) AS dx_uti,
  MAX(CASE WHEN d.diagnosisstring ~* '\m(meningitis|CNS infection|brain abscess)\M'
            OR d.diagnosisstring ILIKE 'infectious diseases|CNS infections%' THEN 1 ELSE 0 END) AS dx_cns_inf
FROM npsle2.cohort c
LEFT JOIN eicu_crd.diagnosis d
       ON d.patientunitstayid = c.patientunitstayid
      AND ( d.diagnosisstring ILIKE 'infectious diseases|%'
         OR d.diagnosisstring ~* '\m(sepsis|septic|pneumonia|bacteremia|urinary tract infection|pyelonephritis|meningitis|cellulitis|endocarditis|abscess|empyema|peritonitis|osteomyelitis|cholangitis|C difficile)\M' )
      AND d.diagnosisstring NOT ILIKE '%prophyla%'
GROUP BY c.patientunitstayid;

/* ---------- 早期治疗性抗生素：窗口 -24h ~ +48h ---------- */
DROP TABLE IF EXISTS npsle2.abx_early CASCADE;
CREATE TABLE npsle2.abx_early AS
SELECT c.patientunitstayid,
  MAX(CASE WHEN t.patientunitstayid IS NOT NULL THEN 1 ELSE 0 END) AS abx_early
FROM npsle2.cohort c
LEFT JOIN eicu_crd.treatment t
       ON t.patientunitstayid = c.patientunitstayid
      AND t.treatmentoffset BETWEEN -1440 AND 2880
      AND ( t.treatmentstring ILIKE '%therapeutic antibacterials%'
         OR t.treatmentstring ILIKE 'pulmonary|medications|antibacterials%' )
      AND t.treatmentstring NOT ILIKE '%prophylactic%'
GROUP BY c.patientunitstayid;

/* ---------- 免疫治疗（用于描述，非主标签） ---------- */
DROP TABLE IF EXISTS npsle2.evi_immune CASCADE;
CREATE TABLE npsle2.evi_immune AS
SELECT c.patientunitstayid,
  MAX(CASE WHEN t.treatmentstring ~* '\m(corticosteroid|steroid|methylprednisolone|solumedrol)\M' THEN 1 ELSE 0 END) AS steroid,
  MAX(CASE WHEN t.treatmentstring ~* '\m(cyclophosphamide|rituximab|IVIG|immunoglobulin|plasmapheresis|plasma exchange)\M' THEN 1 ELSE 0 END) AS immune_tx_evi
FROM npsle2.cohort c
LEFT JOIN eicu_crd.treatment t
       ON t.patientunitstayid = c.patientunitstayid
      AND t.treatmentoffset BETWEEN -1440 AND 4320
GROUP BY c.patientunitstayid;

/* ---------- 主标签 ---------- */
DROP TABLE IF EXISTS npsle2.label_main CASCADE;
CREATE TABLE npsle2.label_main AS
SELECT c.patientunitstayid,
  COALESCE(i.cul_pos,0)  AS cul_pos,
  COALESCE(i.bld_pos,0)  AS bld_pos,
  COALESCE(i.csf_pos,0)  AS csf_pos,
  COALESCE(x.icd_inf,0)  AS icd_inf,
  COALESCE(a.abx_early,0) AS abx_early,
  COALESCE(m.immune_tx_evi,0) AS immune_tx_evi,
  CASE WHEN COALESCE(i.cul_pos,0)=1
         OR (COALESCE(x.icd_inf,0)=1 AND COALESCE(a.abx_early,0)=1)
       THEN 1 ELSE 0 END AS inf_conf,
  COALESCE(i.cul_pos,0)  AS inf_cul
FROM npsle2.cohort c
LEFT JOIN npsle2.evi_infection i USING (patientunitstayid)
LEFT JOIN npsle2.evi_infdx     x USING (patientunitstayid)
LEFT JOIN npsle2.abx_early     a USING (patientunitstayid)
LEFT JOIN npsle2.evi_immune    m USING (patientunitstayid);
CREATE INDEX ON npsle2.label_main(patientunitstayid);

\echo '=== eICU 主标签分布 ==='
SELECT l.inf_conf, COUNT(*) n,
       SUM(c.hospital_expire_flag) died,
       ROUND(100.0*SUM(c.hospital_expire_flag)/COUNT(*),1) died_pct,
       ROUND(AVG(c.los)::numeric,2) icu_los,
       ROUND(AVG(c.age)::numeric,1) age
FROM npsle2.label_main l JOIN npsle2.cohort c USING (patientunitstayid)
GROUP BY 1 ORDER BY 1;

\echo ''
\echo '=== 标签成分 ==='
SELECT SUM(cul_pos) culpos, SUM(bld_pos) bldpos, SUM(csf_pos) csfpos,
       SUM(icd_inf) icddx, SUM(abx_early) abx, SUM(inf_conf) inf, COUNT(*) n
FROM npsle2.label_main;

\echo ''
\echo '=== 抗生素 vs 确诊感染错配（对照 MIMIC）==='
SELECT abx_early, inf_conf, COUNT(*) n FROM npsle2.label_main GROUP BY 1,2 ORDER BY 1,2;

\echo ''
\echo '=== SLE / CNS-CTD 亚组 ==='
SELECT 'ALL' grp, inf_conf, COUNT(*) n FROM npsle2.label_main GROUP BY 2
UNION ALL SELECT 'CNS_CTD', l.inf_conf, COUNT(*) FROM npsle2.label_main l
          JOIN npsle2.cohort c USING (patientunitstayid) WHERE c.is_cns_ctd=1 GROUP BY 2
UNION ALL SELECT 'SLE', l.inf_conf, COUNT(*) FROM npsle2.label_main l
          JOIN npsle2.cohort c USING (patientunitstayid) WHERE c.is_sle=1 GROUP BY 2
ORDER BY 1,2;
