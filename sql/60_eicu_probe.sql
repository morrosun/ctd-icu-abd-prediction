\pset border 2
\echo '=== A. 关键表字段 ==='
\d eicu_crd.diagnosis
\echo ''
\d eicu_crd.patient
\echo ''
\d eicu_crd.apacheapsvar

\echo ''
\echo '=== B. CTD 诊断字符串样例（看命名习惯）==='
SELECT diagnosisstring, icd9code, COUNT(*) AS n
FROM eicu_crd.diagnosis
WHERE diagnosisstring ILIKE '%lupus%'
   OR diagnosisstring ILIKE '%scleroderma%'
   OR diagnosisstring ILIKE '%vasculitis%'
   OR diagnosisstring ILIKE '%myositis%'
   OR diagnosisstring ILIKE '%sjogren%'
   OR diagnosisstring ILIKE '%connective tissue%'
GROUP BY 1,2 ORDER BY n DESC LIMIT 30;

\echo ''
\echo '=== C. 脑功能障碍诊断字符串样例 ==='
SELECT diagnosisstring, COUNT(*) AS n
FROM eicu_crd.diagnosis
WHERE diagnosisstring ILIKE '%encephalopath%'
   OR diagnosisstring ILIKE '%delirium%'
   OR diagnosisstring ILIKE '%altered mental%'
   OR diagnosisstring ILIKE '%coma%'
   OR diagnosisstring ILIKE '%seizure%'
GROUP BY 1 ORDER BY n DESC LIMIT 25;

\echo ''
\echo '=== D. 实验室项目命名（建模关键变量）==='
SELECT labname, COUNT(*) AS n
FROM eicu_crd.lab
WHERE labname IN ('WBC x 1000','-polys','-lymphs','-monos','-eos','-bands',
                  'platelets x 1000','Hgb','creatinine','BUN','sodium','potassium',
                  'chloride','bicarbonate','anion gap','glucose','albumin',
                  'total bilirubin','ALT (SGPT)','AST (SGOT)','alkaline phos.',
                  'PT - INR','PT','PTT','lactate','pH','paO2','paCO2','Base Excess',
                  'calcium','LDH')
GROUP BY 1 ORDER BY n DESC;

\echo ''
\echo '=== E. 绝对值中性/淋巴计数是否存在 ==='
SELECT labname, COUNT(*) n FROM eicu_crd.lab
WHERE labname ILIKE '%polys%' OR labname ILIKE '%lymph%'
   OR labname ILIKE '%neutro%' OR labname ILIKE '%eos%' OR labname ILIKE '%mono%'
GROUP BY 1 ORDER BY n DESC LIMIT 20;

\echo ''
\echo '=== F. 微生物表规模 ==='
SELECT COUNT(*) AS n_rows, COUNT(DISTINCT patientunitstayid) AS n_pts
FROM eicu_crd.microlab;

\echo ''
\echo '=== G. 抗生素来源：treatment / medication 命名 ==='
SELECT treatmentstring, COUNT(*) n FROM eicu_crd.treatment
WHERE treatmentstring ILIKE '%antibacterial%' OR treatmentstring ILIKE '%antibiotic%'
GROUP BY 1 ORDER BY n DESC LIMIT 15;
