\pset border 2
\set ON_ERROR_STOP on

-- =====================================================================
-- #6 免疫抑制暴露（基线/入ICU前后24h）+ #3 炎症标志物覆盖率
-- =====================================================================

\echo '=== A. 基线免疫抑制暴露（系统性，排除外用/眼用/直肠）==='
DROP TABLE IF EXISTS npsle2.immuno_exp;
CREATE TABLE npsle2.immuno_exp AS
WITH rx AS (
  SELECT c.stay_id, lower(p.drug) AS drug, lower(COALESCE(p.route,'')) AS route,
         p.starttime
  FROM npsle2.cohort c
  JOIN mimiciv_hosp.prescriptions p ON p.hadm_id = c.hadm_id
  WHERE p.starttime <= c.intime + INTERVAL '24 hour'
    AND lower(COALESCE(p.route,'')) NOT IN ('ou','os','od','both eyes','left eye','right eye','tp','pr')
    AND lower(p.drug) !~ '(cream|ophth|rectal|suppositor|emulsion|otic|nasal|inhal|1% |0\.5%|2\.5%)'
)
SELECT c.stay_id,
  MAX((drug ~ '(prednison|prednisolon|methylprednisolon|solu.?medrol|dexamethason|hydrocortison|solu.?cortef)')::int) AS steroid_sys,
  MAX((drug ~ '(mycophenol|azathioprin|methotrexate|leflunomid|sulfasalaz)')::int)                                   AS csdmard,
  MAX((drug ~ '(tacrolimus|cyclosporin|sirolimus|everolimus)')::int)                                                 AS cni,
  MAX((drug ~ '(rituximab|belimumab|tocilizumab|infliximab|adalimumab|etanercept|abatacept|anakinra)')::int)         AS biologic,
  MAX((drug ~ '(cyclophosph|cytoxan)')::int)                                                                          AS cyclophos_rx,
  MAX((drug ~ '(hydroxychloroq|plaquenil)')::int)                                                                     AS hcq
FROM npsle2.cohort c
LEFT JOIN rx ON rx.stay_id = c.stay_id
GROUP BY c.stay_id;

-- 合并 phenotype 的冲击/强化治疗信号 + 汇总任一免疫抑制
DROP TABLE IF EXISTS npsle2.immuno_all;
CREATE TABLE npsle2.immuno_all AS
SELECT e.stay_id,
  e.steroid_sys, e.csdmard, e.cni, e.biologic, e.cyclophos_rx, e.hcq,
  COALESCE(ph.pulse_steroid,0)   AS pulse_steroid,
  COALESCE(ph.cyclophosphamide,0) AS cyc_pheno,
  COALESCE(ph.rituximab,0)       AS rtx_pheno,
  COALESCE(ph.ivig,0)            AS ivig,
  COALESCE(ph.plasmapheresis,0)  AS plasmapheresis,
  GREATEST(e.steroid_sys,e.csdmard,e.cni,e.biologic,e.cyclophos_rx,
           COALESCE(ph.pulse_steroid,0),COALESCE(ph.cyclophosphamide,0),
           COALESCE(ph.rituximab,0),COALESCE(ph.ivig,0),COALESCE(ph.plasmapheresis,0)) AS immuno_any,
  -- 强化/flare 导向治疗（冲击激素/CYC/RTX/IVIG/血浆置换）= 治疗强度
  GREATEST(COALESCE(ph.pulse_steroid,0),COALESCE(ph.cyclophosphamide,0),
           COALESCE(ph.rituximab,0),COALESCE(ph.ivig,0),COALESCE(ph.plasmapheresis,0),
           e.cyclophos_rx) AS intensive_immunosupp
FROM npsle2.immuno_exp e
LEFT JOIN npsle2.phenotype ph ON ph.stay_id = e.stay_id;
CREATE INDEX ON npsle2.immuno_all(stay_id);

\echo '--- 两组免疫抑制暴露率（inf_conf 0=非感染 1=感染）---'
SELECT l.inf_conf,
  COUNT(*) AS n,
  ROUND(100.0*AVG(i.steroid_sys),1)          AS steroid_sys_pct,
  ROUND(100.0*AVG(i.csdmard),1)              AS csdmard_pct,
  ROUND(100.0*AVG(i.cni),1)                  AS cni_pct,
  ROUND(100.0*AVG(i.biologic),1)             AS biologic_pct,
  ROUND(100.0*AVG(i.hcq),1)                  AS hcq_pct,
  ROUND(100.0*AVG(i.intensive_immunosupp),1) AS intensive_pct,
  ROUND(100.0*AVG(i.immuno_any),1)           AS any_immuno_pct
FROM npsle2.label_main l JOIN npsle2.immuno_all i USING (stay_id)
GROUP BY 1 ORDER BY 1;

\echo ''
\echo '--- 卡方检验用原始计数（任一免疫抑制 / 强化治疗）---'
SELECT l.inf_conf, i.immuno_any, i.intensive_immunosupp, COUNT(*) n
FROM npsle2.label_main l JOIN npsle2.immuno_all i USING (stay_id)
GROUP BY 1,2,3 ORDER BY 1,2,3;

\echo ''
\echo '=== B. 炎症/免疫标志物覆盖率（住院期间任一次 & 首24h）==='
DROP TABLE IF EXISTS npsle2.biomarker_cov;
CREATE TABLE npsle2.biomarker_cov AS
WITH lab AS (
  SELECT c.stay_id, le.itemid, le.charttime, le.valuenum,
         (le.charttime BETWEEN c.intime - INTERVAL '6 hour' AND c.intime + INTERVAL '24 hour') AS in24
  FROM npsle2.cohort c
  JOIN mimiciv_hosp.labevents le ON le.hadm_id = c.hadm_id
  WHERE le.itemid IN (50889,51652,50890,50891,50918,51288)  -- CRP,hsCRP,C3,C4,dsDNA,ESR
)
SELECT c.stay_id,
  MAX((itemid IN (50889,51652))::int)                          AS crp_any,
  MAX((itemid IN (50889,51652) AND in24)::int)                 AS crp_24h,
  MAX((itemid=50890)::int)                                     AS c3_any,
  MAX((itemid=50891)::int)                                     AS c4_any,
  MAX((itemid=50918)::int)                                     AS dsdna_any,
  MAX((itemid=51288)::int)                                     AS esr_any,
  MAX(CASE WHEN itemid IN (50889,51652) AND in24 THEN valuenum END) AS crp_max_24h,
  MAX(CASE WHEN itemid IN (50889,51652) THEN valuenum END)     AS crp_max_any
FROM npsle2.cohort c
LEFT JOIN lab ON lab.stay_id = c.stay_id
GROUP BY c.stay_id;
CREATE INDEX ON npsle2.biomarker_cov(stay_id);

\echo '--- 标志物覆盖率（整体 & 分组）；PCT 在 MIMIC-IV 无项目号=0% ---'
SELECT 'ALL' AS grp, COUNT(*) n,
  ROUND(100.0*AVG(crp_any),1) crp_any_pct, ROUND(100.0*AVG(crp_24h),1) crp24_pct,
  ROUND(100.0*AVG(c3_any),1) c3_pct, ROUND(100.0*AVG(c4_any),1) c4_pct,
  ROUND(100.0*AVG(dsdna_any),1) dsdna_pct, ROUND(100.0*AVG(esr_any),1) esr_pct
FROM npsle2.biomarker_cov
UNION ALL
SELECT 'inf'||l.inf_conf, COUNT(*),
  ROUND(100.0*AVG(b.crp_any),1), ROUND(100.0*AVG(b.crp_24h),1),
  ROUND(100.0*AVG(b.c3_any),1), ROUND(100.0*AVG(b.c4_any),1),
  ROUND(100.0*AVG(b.dsdna_any),1), ROUND(100.0*AVG(b.esr_any),1)
FROM npsle2.biomarker_cov b JOIN npsle2.label_main l USING (stay_id)
GROUP BY l.inf_conf
ORDER BY 1;

\echo ''
\echo '--- 有 CRP(24h) 亚集：两组 CRP 中位数（探索性）---'
SELECT l.inf_conf, COUNT(*) n_with_crp,
  ROUND(percentile_cont(0.5) WITHIN GROUP (ORDER BY b.crp_max_24h)::numeric,1) crp_median,
  ROUND(percentile_cont(0.25) WITHIN GROUP (ORDER BY b.crp_max_24h)::numeric,1) crp_p25,
  ROUND(percentile_cont(0.75) WITHIN GROUP (ORDER BY b.crp_max_24h)::numeric,1) crp_p75
FROM npsle2.biomarker_cov b JOIN npsle2.label_main l USING (stay_id)
WHERE b.crp_24h=1
GROUP BY 1 ORDER BY 1;
