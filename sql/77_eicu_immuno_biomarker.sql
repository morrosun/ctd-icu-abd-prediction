\pset border 2
\echo '=== eICU cohort 列 ==='
\d npsle2.cohort

\echo ''
\echo '=== eICU 免疫抑制药名探查（medication.drugname）==='
SELECT lower(drugname) drug, COUNT(*) n
FROM eicu_crd.medication m
JOIN npsle2.cohort c ON c.patientunitstayid = m.patientunitstayid
WHERE lower(drugname) ~ '(predniso|methylpred|solu.?medrol|dexameth|hydrocort|mycophenol|cellcept|azathioprin|imuran|methotrexate|cyclophosph|cytoxan|tacrolimus|cyclospor|rituximab|belimumab|tocilizumab|infliximab|adalimumab|etanercept|hydroxychloroq|plaquenil)'
GROUP BY 1 ORDER BY n DESC LIMIT 40;

\echo ''
\echo '=== eICU CRP / 免疫抑制 覆盖率（分组）==='
DROP TABLE IF EXISTS npsle2.bio_eicu;
CREATE TABLE npsle2.bio_eicu AS
WITH crp AS (
  SELECT c.patientunitstayid AS uid,
    MAX((l.labresultoffset BETWEEN -360 AND 4320)::int) AS crp_any,   -- 至 +72h
    MAX((l.labresultoffset BETWEEN -360 AND 1440)::int) AS crp_24h,
    MAX(CASE WHEN l.labresultoffset BETWEEN -360 AND 4320 THEN l.labresult END) AS crp_max
  FROM npsle2.cohort c
  LEFT JOIN eicu_crd.lab l ON l.patientunitstayid=c.patientunitstayid
       AND lower(l.labname) IN ('crp','crp-hs')
  GROUP BY 1
),
immu AS (
  SELECT c.patientunitstayid AS uid,
    MAX((lower(m.drugname) ~ '(predniso|methylpred|solu.?medrol|dexameth|hydrocort)')::int) AS steroid_sys,
    MAX((lower(m.drugname) ~ '(mycophenol|cellcept|azathioprin|imuran|methotrexate|tacrolimus|cyclospor)')::int) AS csdmard_cni,
    MAX((lower(m.drugname) ~ '(rituximab|belimumab|tocilizumab|infliximab|adalimumab|etanercept)')::int) AS biologic,
    MAX((lower(m.drugname) ~ '(cyclophosph|cytoxan)')::int) AS cyclophos,
    MAX((lower(m.drugname) ~ '(hydroxychloroq|plaquenil)')::int) AS hcq
  FROM npsle2.cohort c
  LEFT JOIN eicu_crd.medication m ON m.patientunitstayid=c.patientunitstayid
       AND m.drugstartoffset <= 1440
  GROUP BY 1
)
SELECT c.patientunitstayid AS uid, l.inf_conf,
  COALESCE(crp.crp_any,0) crp_any, COALESCE(crp.crp_24h,0) crp_24h, crp.crp_max,
  COALESCE(immu.steroid_sys,0) steroid_sys, COALESCE(immu.csdmard_cni,0) csdmard_cni,
  COALESCE(immu.biologic,0) biologic, COALESCE(immu.cyclophos,0) cyclophos, COALESCE(immu.hcq,0) hcq,
  GREATEST(COALESCE(immu.steroid_sys,0),COALESCE(immu.csdmard_cni,0),COALESCE(immu.biologic,0),
           COALESCE(immu.cyclophos,0)) AS immuno_any
FROM npsle2.cohort c
JOIN npsle2.label_main l ON l.patientunitstayid=c.patientunitstayid
LEFT JOIN crp ON crp.uid=c.patientunitstayid
LEFT JOIN immu ON immu.uid=c.patientunitstayid;

SELECT 'ALL' grp, COUNT(*) n,
  ROUND(100.0*AVG(crp_any),1) crp_any_pct, ROUND(100.0*AVG(crp_24h),1) crp24_pct,
  ROUND(100.0*AVG(steroid_sys),1) steroid_pct, ROUND(100.0*AVG(immuno_any),1) immuno_any_pct,
  ROUND(100.0*AVG(hcq),1) hcq_pct
FROM npsle2.bio_eicu
UNION ALL
SELECT 'inf'||inf_conf, COUNT(*),
  ROUND(100.0*AVG(crp_any),1), ROUND(100.0*AVG(crp_24h),1),
  ROUND(100.0*AVG(steroid_sys),1), ROUND(100.0*AVG(immuno_any),1), ROUND(100.0*AVG(hcq),1)
FROM npsle2.bio_eicu GROUP BY inf_conf ORDER BY 1;

\echo ''
\echo '--- eICU 有 CRP 亚集：两组 CRP 中位数 ---'
SELECT inf_conf, COUNT(*) n_crp,
  ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY crp_max)::numeric,1) crp_median
FROM npsle2.bio_eicu WHERE crp_max IS NOT NULL GROUP BY 1 ORDER BY 1;
