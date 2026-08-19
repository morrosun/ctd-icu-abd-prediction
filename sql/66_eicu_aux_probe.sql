\pset border 2
\echo '=== A. vitalperiodic / vitalaperiodic 字段 ==='
\d eicu_crd.vitalperiodic
\echo ''
\d eicu_crd.vitalaperiodic

\echo ''
\echo '=== B. 本队列升压药（infusiondrug）==='
SELECT i.drugname, COUNT(DISTINCT i.patientunitstayid) n
FROM npsle2.cohort c JOIN eicu_crd.infusiondrug i ON i.patientunitstayid=c.patientunitstayid
WHERE i.drugname ~* '(norepinephrine|levophed|epinephrine|dopamine|dobutamine|phenylephrine|neosynephrine|vasopressin|milrinone)'
GROUP BY 1 ORDER BY n DESC LIMIT 20;

\echo ''
\echo '=== C. 尿量来源 intakeoutput ==='
SELECT celllabel, COUNT(DISTINCT patientunitstayid) n
FROM eicu_crd.intakeoutput
WHERE celllabel ILIKE '%urine%' GROUP BY 1 ORDER BY n DESC LIMIT 10;

\echo ''
\echo '=== D. APACHE 结果表 ==='
\d eicu_crd.apachepatientresult
SELECT apacheversion, COUNT(*) n FROM eicu_crd.apachepatientresult GROUP BY 1;

\echo ''
\echo '=== E. 本队列 pasthistory 合并症路径样例 ==='
SELECT pasthistorypath, COUNT(DISTINCT p.patientunitstayid) n
FROM npsle2.cohort c JOIN eicu_crd.pasthistory p ON p.patientunitstayid=c.patientunitstayid
GROUP BY 1 ORDER BY n DESC LIMIT 25;

\echo ''
\echo '=== F. 机械通气来源 ==='
SELECT COUNT(DISTINCT a.patientunitstayid) FILTER (WHERE a.vent=1)      AS aps_vent,
       COUNT(DISTINCT a.patientunitstayid) FILTER (WHERE a.intubated=1) AS aps_intub,
       COUNT(DISTINCT a.patientunitstayid) FILTER (WHERE a.dialysis=1)  AS aps_dialysis,
       COUNT(*) AS n_with_aps
FROM npsle2.cohort c JOIN eicu_crd.apacheapsvar a ON a.patientunitstayid=c.patientunitstayid;

\echo ''
\echo '=== G. 本队列关键实验室覆盖率（-6h ~ +24h）==='
SELECT l.labname, COUNT(DISTINCT l.patientunitstayid) n_pts,
       ROUND(100.0*COUNT(DISTINCT l.patientunitstayid)/110.0,1) pct
FROM npsle2.cohort c JOIN eicu_crd.lab l ON l.patientunitstayid=c.patientunitstayid
WHERE l.labresultoffset BETWEEN -360 AND 1440
  AND l.labname IN ('WBC x 1000','-polys','-lymphs','-monos','-eos','platelets x 1000','Hgb',
                    'creatinine','BUN','sodium','potassium','chloride','bicarbonate','anion gap',
                    'glucose','calcium','albumin','total bilirubin','ALT (SGPT)','AST (SGOT)',
                    'alkaline phos.','PT - INR','PT','PTT','lactate','pH','paO2','paCO2','Base Excess')
GROUP BY 1 ORDER BY n_pts DESC;
