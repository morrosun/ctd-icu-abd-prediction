\pset border 2
\d eicu_crd.medication

\echo ''
\echo '=== 本队列 110 例在 medication 表中的抗生素药名 ==='
SELECT m.drugname, COUNT(DISTINCT m.patientunitstayid) n_pts, COUNT(*) n_rows
FROM npsle2.cohort c
JOIN eicu_crd.medication m ON m.patientunitstayid = c.patientunitstayid
WHERE m.drugname ~* '(vancomycin|piperacillin|tazobactam|zosyn|cefepime|ceftriaxone|rocephin|meropenem|imipenem|ertapenem|levofloxacin|ciprofloxacin|moxifloxacin|azithromycin|metronidazole|flagyl|ampicillin|unasyn|nafcillin|oxacillin|clindamycin|linezolid|daptomycin|gentamicin|tobramycin|amikacin|aztreonam|ceftazidime|cefazolin|ancef|doxycycline|tigecycline|colistin|polymyxin|sulfamethoxazole|bactrim|trimethoprim|penicillin|amoxicillin|augmentin|cefuroxime|cefotaxime|cefoxitin|ceftaroline|micafungin|fluconazole|caspofungin|acyclovir)'
GROUP BY 1 ORDER BY n_pts DESC LIMIT 40;

\echo ''
\echo '=== 覆盖率对比：treatment 表 vs medication 表 ==='
WITH t_abx AS (
  SELECT DISTINCT c.patientunitstayid FROM npsle2.cohort c
  JOIN eicu_crd.treatment t ON t.patientunitstayid=c.patientunitstayid
   AND t.treatmentoffset BETWEEN -1440 AND 2880
   AND (t.treatmentstring ILIKE '%therapeutic antibacterials%'
     OR t.treatmentstring ILIKE 'pulmonary|medications|antibacterials%')
   AND t.treatmentstring NOT ILIKE '%prophylactic%'
), m_abx AS (
  SELECT DISTINCT c.patientunitstayid FROM npsle2.cohort c
  JOIN eicu_crd.medication m ON m.patientunitstayid=c.patientunitstayid
   AND m.drugstartoffset BETWEEN -1440 AND 2880
   AND m.drugname ~* '(vancomycin|piperacillin|tazobactam|zosyn|cefepime|ceftriaxone|rocephin|meropenem|imipenem|ertapenem|levofloxacin|ciprofloxacin|moxifloxacin|azithromycin|metronidazole|flagyl|ampicillin|unasyn|nafcillin|oxacillin|clindamycin|linezolid|daptomycin|gentamicin|tobramycin|amikacin|aztreonam|ceftazidime|cefazolin|ancef|doxycycline|tigecycline|colistin|polymyxin|sulfamethoxazole|bactrim|penicillin|amoxicillin|augmentin|cefuroxime|cefotaxime|cefoxitin|ceftaroline)'
)
SELECT
  (SELECT COUNT(*) FROM t_abx) AS treatment_tbl,
  (SELECT COUNT(*) FROM m_abx) AS medication_tbl,
  (SELECT COUNT(*) FROM (SELECT patientunitstayid FROM t_abx UNION SELECT patientunitstayid FROM m_abx) u) AS union_both,
  (SELECT COUNT(*) FROM npsle2.cohort) AS total;

\echo ''
\echo '=== microlab 在本队列的覆盖 ==='
SELECT COUNT(DISTINCT m.patientunitstayid) AS n_with_any_micro
FROM npsle2.cohort c JOIN eicu_crd.microlab m ON m.patientunitstayid=c.patientunitstayid;

\echo ''
\echo '=== 感染诊断在本队列的细分 ==='
SELECT d.diagnosisstring, COUNT(DISTINCT d.patientunitstayid) n
FROM npsle2.cohort c JOIN eicu_crd.diagnosis d ON d.patientunitstayid=c.patientunitstayid
WHERE d.diagnosisstring ILIKE 'infectious diseases|%'
   OR d.diagnosisstring ~* '\m(sepsis|septic|pneumonia|bacteremia|urinary tract infection|meningitis|cellulitis|endocarditis|abscess|empyema|peritonitis)\M'
GROUP BY 1 ORDER BY n DESC LIMIT 25;
