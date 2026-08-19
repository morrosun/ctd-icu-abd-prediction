\pset border 2
\echo '=== 0. cohort / phenotype 列 ==='
\d npsle2.cohort
\echo ''
\d npsle2.phenotype

\echo ''
\echo '=== 1. PCT / CRP / 补体 / dsDNA 的 d_labitems 项目号 ==='
SELECT itemid, label, fluid, category
FROM mimiciv_hosp.d_labitems
WHERE lower(label) LIKE '%procalcitonin%'
   OR lower(label) LIKE '%c-reactive%'
   OR lower(label) LIKE '%crp%'
   OR lower(label) LIKE '%complement%'
   OR lower(label) LIKE '%c3%'
   OR lower(label) LIKE '%c4%'
   OR lower(label) LIKE '%dna%'
   OR lower(label) LIKE '%sed%rate%'
   OR lower(label) LIKE '%sedimentation%'
ORDER BY category, label;

\echo ''
\echo '=== 2. 免疫抑制/免疫调节药 —— prescriptions 药名探查 ==='
SELECT lower(drug) AS drug, COUNT(*) AS n
FROM mimiciv_hosp.prescriptions
WHERE lower(drug) ~ '(prednis|methylprednis|hydrocortison|dexamethason|solu.?medrol|solu.?cortef|cortef|cyclophosph|cytoxan|rituximab|rituxan|mycophenol|cellcept|myfortic|azathioprin|imuran|methotrexate|tacrolimus|prograf|cyclosporin|belimumab|benlysta|tocilizumab|actemra|hydroxychloroq|plaquenil|leflunomid|sulfasalaz|abatacept|infliximab|adalimumab|etanercept|anakinra|sirolimus|everolimus)'
GROUP BY 1 ORDER BY n DESC
LIMIT 80;
