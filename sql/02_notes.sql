-- 出院小结可得性（用于表型判读 / SLEDAI 组分抽提）
WITH sle AS (
  SELECT DISTINCT hadm_id FROM mimiciv_hosp.diagnoses_icd
  WHERE (icd_version=9 AND icd_code LIKE '7100%') OR (icd_version=10 AND icd_code LIKE 'M32%')
),
enc AS (
  SELECT DISTINCT d.hadm_id FROM mimiciv_hosp.diagnoses_icd d
  JOIN mimiciv_hosp.d_icd_diagnoses x ON d.icd_code=x.icd_code AND d.icd_version=x.icd_version
  WHERE x.long_title ~* '(encephalopathy|delirium|altered mental|coma|seizure|convuls|psychosis|stupor|cerebritis)'
),
coh AS (
  SELECT DISTINCT i.stay_id, i.hadm_id FROM sle s
  JOIN mimiciv_icu.icustays i ON s.hadm_id=i.hadm_id
  WHERE s.hadm_id IN (SELECT hadm_id FROM enc)
)
SELECT 'cohort_hadm' AS item, count(DISTINCT hadm_id) AS n FROM coh
UNION ALL
SELECT 'has_discharge_note', count(DISTINCT c.hadm_id)
FROM coh c JOIN mimiciv_note.discharge d ON d.hadm_id = c.hadm_id
UNION ALL
SELECT 'note_mentions_flare', count(DISTINCT c.hadm_id)
FROM coh c JOIN mimiciv_note.discharge d ON d.hadm_id = c.hadm_id
WHERE d.text ~* '(lupus flare|flare of lupus|SLE flare|disease flare|lupus cerebritis|neuropsychiatric lupus|NPSLE)'
UNION ALL
SELECT 'note_mentions_pulse_steroid', count(DISTINCT c.hadm_id)
FROM coh c JOIN mimiciv_note.discharge d ON d.hadm_id = c.hadm_id
WHERE d.text ~* '(pulse (dose )?steroid|pulse methylpred|solumedrol 1 ?g|methylprednisolone 1000)';
