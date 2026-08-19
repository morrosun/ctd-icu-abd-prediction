\pset border 2
\echo '=== A. 结构性脑损伤相关诊断路径 ==='
SELECT diagnosisstring, icd9code, COUNT(*) n
FROM eicu_crd.diagnosis
WHERE diagnosisstring ~* '\m(stroke|hemorrhage|haemorrhage|hematoma|infarct|neoplasm|tumor|trauma)\M'
  AND diagnosisstring ILIKE 'neurologic%'
GROUP BY 1,2 ORDER BY n DESC LIMIT 30;

\echo ''
\echo '=== B. 用词边界正则测试 ABD 匹配结果（防止 glaucoma/dementia 误纳）==='
SELECT diagnosisstring, COUNT(*) n
FROM eicu_crd.diagnosis
WHERE diagnosisstring ~* '\m(encephalopathy|encephalopathies|delirium|coma|obtundation|stupor|psychosis|encephalitis|cerebritis|seizures?|convulsions?)\M'
   OR diagnosisstring ILIKE '%change in mental status%'
GROUP BY 1 ORDER BY n DESC LIMIT 30;

\echo ''
\echo '=== C. 反向检查：会不会误纳 dementia/depression/pain/sedated ==='
SELECT diagnosisstring, COUNT(*) n
FROM eicu_crd.diagnosis
WHERE (diagnosisstring ~* '\m(encephalopathy|delirium|coma|obtundation|stupor|psychosis|encephalitis|seizures?)\M'
       OR diagnosisstring ILIKE '%change in mental status%')
  AND diagnosisstring ~* '\m(dementia|depression|anxiety|pain|sedated|agitation|bipolar|schizophrenia|glaucoma|carcinoma|sarcoma|lymphoma|melanoma)\M'
GROUP BY 1 ORDER BY n DESC LIMIT 20;

\echo ''
\echo '=== D. 感染类诊断路径（用于标签）==='
SELECT split_part(diagnosisstring,'|',1) AS category,
       split_part(diagnosisstring,'|',2) AS subcat,
       COUNT(*) n
FROM eicu_crd.diagnosis
WHERE diagnosisstring ILIKE 'infectious diseases|%'
GROUP BY 1,2 ORDER BY n DESC LIMIT 20;

\echo ''
\echo '=== E. 脓毒症/肺炎/尿路感染等具体诊断 ==='
SELECT diagnosisstring, COUNT(*) n
FROM eicu_crd.diagnosis
WHERE diagnosisstring ~* '\m(sepsis|septic|pneumonia|bacteremia|urinary tract infection|UTI|meningitis|cellulitis|endocarditis|abscess|empyema|peritonitis)\M'
GROUP BY 1 ORDER BY n DESC LIMIT 25;

\echo ''
\echo '=== F. microlab 字段与阳性判定 ==='
\d eicu_crd.microlab
SELECT organism, COUNT(*) n FROM eicu_crd.microlab GROUP BY 1 ORDER BY n DESC LIMIT 12;

\echo ''
\echo '=== G. GCS 来源：nursecharting ==='
SELECT nursingchartcelltypevallabel, nursingchartcelltypevalname, COUNT(*) n
FROM eicu_crd.nursecharting
WHERE nursingchartcelltypevallabel ILIKE '%glasgow%' OR nursingchartcelltypevalname ILIKE '%GCS%'
GROUP BY 1,2 ORDER BY n DESC LIMIT 12;
