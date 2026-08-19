-- NWICU 外部验证队列规模（结构同 MIMIC-IV）
WITH ctd AS (
  SELECT d.hadm_id,
    max(CASE WHEN d.icd_code LIKE 'M32%' OR d.icd_code LIKE '7100%' THEN 1 ELSE 0 END) AS is_sle,
    max(CASE WHEN d.icd_code LIKE 'M30%' OR d.icd_code LIKE 'M31%' OR d.icd_code LIKE '446%' THEN 1 ELSE 0 END) AS is_vasc,
    max(CASE WHEN d.icd_code LIKE 'M34%' OR d.icd_code LIKE '7101%' THEN 1 ELSE 0 END) AS is_ssc,
    max(CASE WHEN d.icd_code LIKE 'M33%' THEN 1 ELSE 0 END) AS is_myo,
    max(CASE WHEN d.icd_code LIKE 'M35%' OR d.icd_code LIKE '7102%' THEN 1 ELSE 0 END) AS is_sjo,
    max(CASE WHEN d.icd_code LIKE 'M05%' OR d.icd_code LIKE 'M06%' OR d.icd_code LIKE '714%' THEN 1 ELSE 0 END) AS is_ra
  FROM hosp.diagnoses_icd d
  WHERE d.icd_code LIKE 'M32%' OR d.icd_code LIKE 'M33%' OR d.icd_code LIKE 'M34%' OR d.icd_code LIKE 'M35%'
     OR d.icd_code LIKE 'M30%' OR d.icd_code LIKE 'M31%' OR d.icd_code LIKE 'M05%' OR d.icd_code LIKE 'M06%'
     OR d.icd_code LIKE '7100%' OR d.icd_code LIKE '7101%' OR d.icd_code LIKE '7102%' OR d.icd_code LIKE '714%'
     OR d.icd_code LIKE '446%'
  GROUP BY d.hadm_id
),
abd AS (
  SELECT DISTINCT d.hadm_id FROM hosp.diagnoses_icd d
  JOIN hosp.d_icd_diagnoses x ON d.icd_code=x.icd_code
  WHERE x.long_title ~* '(encephalopathy|delirium|altered mental|coma|seizure|convuls|psychosis|stupor|cerebritis)'
),
struct AS (
  SELECT DISTINCT hadm_id FROM hosp.diagnoses_icd
  WHERE icd_code LIKE 'I60%' OR icd_code LIKE 'I61%' OR icd_code LIKE 'I62%' OR icd_code LIKE 'I63%'
     OR icd_code LIKE 'S06%' OR icd_code LIKE 'C71%'
),
elig AS (
  SELECT DISTINCT ON (i.subject_id) i.subject_id, i.stay_id, i.hadm_id AS adm_id, i.los,
         c.is_sle, c.is_vasc, c.is_ssc, c.is_myo, c.is_sjo, c.is_ra
  FROM ctd c JOIN icu.icustays i ON c.hadm_id=i.hadm_id
  WHERE c.hadm_id IN (SELECT hadm_id FROM abd)
    AND c.hadm_id NOT IN (SELECT hadm_id FROM struct)
    AND i.los >= 1
  ORDER BY i.subject_id, i.intime
)
SELECT 'NWICU CTD+ABD (ICU>=24h, 排除结构性)' AS item, count(*) AS n FROM elig
UNION ALL SELECT '  ↳ CNS-CTD(非纯RA)', count(*) FROM elig WHERE (is_sle+is_vasc+is_ssc+is_myo+is_sjo)>0
UNION ALL SELECT '  ↳ SLE', count(*) FROM elig WHERE is_sle=1
UNION ALL SELECT '  ↳ 院内死亡', count(*) FROM elig e JOIN hosp.admissions a ON a.hadm_id=e.adm_id
  WHERE a.hospital_expire_flag=1;
