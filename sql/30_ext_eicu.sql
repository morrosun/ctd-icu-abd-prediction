-- eICU 外部验证队列规模
WITH ctd AS (
  SELECT DISTINCT patientunitstayid,
    max(CASE WHEN diagnosisstring ~* 'lupus' OR icd9code ~ '710\.0' THEN 1 ELSE 0 END) AS is_sle,
    max(CASE WHEN diagnosisstring ~* '(vasculitis|wegener|granulomatosis with polyangiitis|polyarteritis|giant cell arteritis|takayasu)' THEN 1 ELSE 0 END) AS is_vasc,
    max(CASE WHEN diagnosisstring ~* '(scleroderma|systemic sclerosis)' THEN 1 ELSE 0 END) AS is_ssc,
    max(CASE WHEN diagnosisstring ~* '(dermatomyositis|polymyositis)' THEN 1 ELSE 0 END) AS is_myo,
    max(CASE WHEN diagnosisstring ~* '(sjogren|mixed connective)' THEN 1 ELSE 0 END) AS is_sjo,
    max(CASE WHEN diagnosisstring ~* 'rheumatoid arthritis' THEN 1 ELSE 0 END) AS is_ra
  FROM eicu_crd.diagnosis
  WHERE diagnosisstring ~* '(lupus|vasculitis|wegener|polyangiitis|polyarteritis|arteritis|takayasu|scleroderma|systemic sclerosis|dermatomyositis|polymyositis|sjogren|mixed connective|rheumatoid arthritis)'
     OR icd9code ~ '710\.0'
  GROUP BY patientunitstayid
),
abd AS (
  SELECT DISTINCT patientunitstayid FROM eicu_crd.diagnosis
  WHERE diagnosisstring ~* '(encephalopathy|delirium|altered mental|coma|seizure|psychosis|cerebritis|obtundation)'
),
struct AS (
  SELECT DISTINCT patientunitstayid FROM eicu_crd.diagnosis
  WHERE diagnosisstring ~* '(stroke|intracerebral hemorrhage|subarachnoid|traumatic brain|brain tumor|intracranial hemorrhage)'
),
elig AS (
  SELECT c.*, p.unitdischargeoffset, p.age, p.gender, p.hospitaldischargestatus
  FROM ctd c JOIN eicu_crd.patient p ON p.patientunitstayid=c.patientunitstayid
  WHERE c.patientunitstayid IN (SELECT patientunitstayid FROM abd)
    AND c.patientunitstayid NOT IN (SELECT patientunitstayid FROM struct)
    AND p.unitdischargeoffset >= 1440
)
SELECT 'eICU CTD+ABD (ICU>=24h, 排除结构性)' AS item, count(*)::text AS n FROM elig
UNION ALL SELECT '  ↳ CNS-CTD(非纯RA)', count(*)::text FROM elig WHERE (is_sle+is_vasc+is_ssc+is_myo+is_sjo)>0
UNION ALL SELECT '  ↳ SLE', count(*)::text FROM elig WHERE is_sle=1
UNION ALL SELECT '  ↳ 院内死亡(CNS-CTD)', count(*)::text FROM elig
  WHERE (is_sle+is_vasc+is_ssc+is_myo+is_sjo)>0 AND hospitaldischargestatus='Expired'
UNION ALL SELECT '  ↳ 培养阳性(CNS-CTD)', count(DISTINCT e.patientunitstayid)::text FROM elig e
  JOIN eicu_crd.microlab m ON m.patientunitstayid=e.patientunitstayid
  WHERE (e.is_sle+e.is_vasc+e.is_ssc+e.is_myo+e.is_sjo)>0 AND m.organism IS NOT NULL
    AND m.organism NOT ILIKE '%no growth%';
