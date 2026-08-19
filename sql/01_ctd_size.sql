-- 备选方案 C 规模测算：结缔组织病(CTD) + ICU + 急性脑功能障碍
WITH ctd AS (
  SELECT DISTINCT hadm_id FROM mimiciv_hosp.diagnoses_icd
  WHERE (icd_version=10 AND (icd_code LIKE 'M32%' OR icd_code LIKE 'M33%' OR icd_code LIKE 'M34%'
        OR icd_code LIKE 'M35%' OR icd_code LIKE 'M05%' OR icd_code LIKE 'M06%'
        OR icd_code LIKE 'M31%' OR icd_code LIKE 'M30%'))
     OR (icd_version=9 AND (icd_code LIKE '7100%' OR icd_code LIKE '7101%' OR icd_code LIKE '7103%'
        OR icd_code LIKE '7104%' OR icd_code LIKE '7102%' OR icd_code LIKE '7140%'
        OR icd_code LIKE '4460%' OR icd_code LIKE '4464%' OR icd_code LIKE '4465%'))
),
enc AS (
  SELECT DISTINCT d.hadm_id FROM mimiciv_hosp.diagnoses_icd d
  JOIN mimiciv_hosp.d_icd_diagnoses x ON d.icd_code=x.icd_code AND d.icd_version=x.icd_version
  WHERE x.long_title ~* '(encephalopathy|delirium|altered mental|coma|seizure|convuls|psychosis|stupor|cerebritis)'
),
ctd_icu AS (
  SELECT DISTINCT i.stay_id, i.hadm_id, i.intime
  FROM ctd c JOIN mimiciv_icu.icustays i ON c.hadm_id=i.hadm_id
),
ctd_icu_enc AS (
  SELECT * FROM ctd_icu WHERE hadm_id IN (SELECT hadm_id FROM enc)
)
SELECT 'CTD_hadm' AS item, count(*) AS n FROM ctd
UNION ALL SELECT 'CTD_ICU_stays', count(*) FROM ctd_icu
UNION ALL SELECT 'CTD_ICU_enceph_stays', count(*) FROM ctd_icu_enc
UNION ALL SELECT 'CTD_enc_culture_pos', count(DISTINCT c.stay_id) FROM ctd_icu_enc c
  JOIN mimiciv_hosp.microbiologyevents m ON m.hadm_id=c.hadm_id
   AND m.charttime BETWEEN c.intime - interval '24 hour' AND c.intime + interval '72 hour'
  WHERE m.org_name IS NOT NULL
UNION ALL SELECT 'CTD_enc_methylpred', count(DISTINCT c.stay_id) FROM ctd_icu_enc c
  JOIN mimiciv_hosp.prescriptions p ON p.hadm_id=c.hadm_id
  WHERE p.drug ~* '(methylpred|solu.medrol)'
UNION ALL SELECT 'CTD_enc_death', count(DISTINCT c.stay_id) FROM ctd_icu_enc c
  JOIN mimiciv_hosp.admissions a ON a.hadm_id=c.hadm_id WHERE a.hospital_expire_flag=1;
