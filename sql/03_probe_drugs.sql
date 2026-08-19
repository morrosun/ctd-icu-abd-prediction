-- 探查：激素/免疫抑制剂命名与剂量字段、血浆置换、CSF 培养
\echo '--- 1. 糖皮质激素 drug 名称与剂量单位 ---'
SELECT drug, dose_val_rx, dose_unit_rx, route, count(*) n
FROM mimiciv_hosp.prescriptions
WHERE drug ~* '(methylpred|solu.medrol)'
GROUP BY 1,2,3,4 ORDER BY n DESC LIMIT 25;

\echo '--- 2. 免疫抑制剂 / IVIG 命名 ---'
SELECT drug, count(*) n, count(DISTINCT hadm_id) hadm
FROM mimiciv_hosp.prescriptions
WHERE drug ~* '(cyclophosph|rituximab|mycophenol|azathioprine|tacrolimus|cyclosporin|immune globulin|gamunex|privigen|octagam|belimumab|anakinra|tocilizumab)'
GROUP BY 1 ORDER BY n DESC LIMIT 30;

\echo '--- 3. 血浆置换 / CRRT 相关操作 (procedureevents) ---'
SELECT di.label, count(*) n, count(DISTINCT pe.hadm_id) hadm
FROM mimiciv_icu.procedureevents pe JOIN mimiciv_icu.d_items di ON di.itemid=pe.itemid
WHERE di.label ~* '(plasma|pheresis|apheresis|dialysis|CRRT)'
GROUP BY 1 ORDER BY n DESC LIMIT 20;

\echo '--- 4. 微生物标本类型分布 ---'
SELECT spec_type_desc, count(*) n, count(*) FILTER (WHERE org_name IS NOT NULL) pos
FROM mimiciv_hosp.microbiologyevents
GROUP BY 1 ORDER BY n DESC LIMIT 20;

\echo '--- 5. derived 表可用性 (SOFA/sepsis3/GCS 等) ---'
SELECT table_name FROM information_schema.tables
WHERE table_schema='mimiciv_derived'
  AND table_name ~* '(sofa|sepsis|gcs|charlson|apsiii|sapsii|vital|first_day|antibiotic|suspicion)'
ORDER BY 1;
