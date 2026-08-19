-- 标签定义敏感性网格：找出能否形成可建模的两组
\echo '=== G1. 感染定义严格程度 vs 免疫治疗 交叉表 (CNS-CTD, n=325) ==='
WITH p AS (SELECT * FROM npsle2.phenotype WHERE is_cns_ctd=1)
SELECT '感染=Sepsis3或培养阳性' AS 感染定义,
  count(*) FILTER (WHERE infection_evi=1 AND immune_tx_evi=0) AS 仅感染,
  count(*) FILTER (WHERE infection_evi=0 AND immune_tx_evi=1) AS 仅免疫,
  count(*) FILTER (WHERE infection_evi=1 AND immune_tx_evi=1) AS 两者兼有,
  count(*) FILTER (WHERE infection_evi=0 AND immune_tx_evi=0) AS 两者皆无
FROM p
UNION ALL
SELECT '感染=仅培养阳性(无菌/呼吸道)',
  count(*) FILTER (WHERE cul_pos=1 AND immune_tx_evi=0),
  count(*) FILTER (WHERE cul_pos=0 AND immune_tx_evi=1),
  count(*) FILTER (WHERE cul_pos=1 AND immune_tx_evi=1),
  count(*) FILTER (WHERE cul_pos=0 AND immune_tx_evi=0)
FROM p
UNION ALL
SELECT '感染=仅血培养/CSF阳性',
  count(*) FILTER (WHERE (bld_pos=1 OR csf_pos=1) AND immune_tx_evi=0),
  count(*) FILTER (WHERE (bld_pos=0 AND csf_pos=0) AND immune_tx_evi=1),
  count(*) FILTER (WHERE (bld_pos=1 OR csf_pos=1) AND immune_tx_evi=1),
  count(*) FILTER (WHERE (bld_pos=0 AND csf_pos=0) AND immune_tx_evi=0)
FROM p;

\echo '=== G2. 放宽"免疫活动"定义后的规模 (CNS-CTD) ==='
WITH win AS (
  SELECT c.stay_id, c.hadm_id, c.intime - interval '24 hour' AS t0, c.intime + interval '72 hour' AS t1
  FROM npsle2.cohort c WHERE c.is_cns_ctd=1
),
d AS (
  SELECT w.stay_id,
    max(CASE WHEN p.drug ~* '(methylpred|solu.medrol)' AND p.route ~* 'IV'
              AND p.dose_val_rx ~ '^[0-9. ]+$'
              AND NULLIF(regexp_replace(p.dose_val_rx,'[^0-9.]','','g'),'')::numeric >= 1000 THEN 1 ELSE 0 END) AS mp1000,
    max(CASE WHEN p.drug ~* '(methylpred|solu.medrol)' AND p.route ~* 'IV'
              AND p.dose_val_rx ~ '^[0-9. ]+$'
              AND NULLIF(regexp_replace(p.dose_val_rx,'[^0-9.]','','g'),'')::numeric >= 250 THEN 1 ELSE 0 END) AS mp250,
    max(CASE WHEN p.drug ~* '(methylpred|solu.medrol)' AND p.route ~* 'IV'
              AND p.dose_val_rx ~ '^[0-9. ]+$'
              AND NULLIF(regexp_replace(p.dose_val_rx,'[^0-9.]','','g'),'')::numeric >= 125 THEN 1 ELSE 0 END) AS mp125,
    max(CASE WHEN p.drug ~* '(methylpred|solu.medrol)' AND p.route ~* 'IV' THEN 1 ELSE 0 END) AS mp_any_iv,
    max(CASE WHEN p.drug ~* '(methylpred|prednis|dexameth|hydrocort|solu.medrol)' THEN 1 ELSE 0 END) AS steroid_any
  FROM win w LEFT JOIN mimiciv_hosp.prescriptions p
    ON p.hadm_id=w.hadm_id AND p.starttime BETWEEN w.t0 AND w.t1
  GROUP BY w.stay_id
)
SELECT sum(mp1000) AS "甲强龙>=1000mg", sum(mp250) AS "甲强龙>=250mg", sum(mp125) AS "甲强龙>=125mg",
       sum(mp_any_iv) AS "任何静脉甲强龙", sum(steroid_any) AS "任何糖皮质激素", count(*) AS 总数
FROM d;

\echo '=== G3. 若把窗口放宽到 ICU 前24h~后7天 ==='
WITH win AS (
  SELECT c.stay_id, c.hadm_id, c.intime - interval '24 hour' AS t0, c.intime + interval '7 day' AS t1
  FROM npsle2.cohort c WHERE c.is_cns_ctd=1
),
d AS (
  SELECT w.stay_id,
    max(CASE WHEN p.drug ~* '(methylpred|solu.medrol)' AND p.route ~* 'IV'
              AND p.dose_val_rx ~ '^[0-9. ]+$'
              AND NULLIF(regexp_replace(p.dose_val_rx,'[^0-9.]','','g'),'')::numeric >= 250 THEN 1 ELSE 0 END) AS mp250,
    max(CASE WHEN p.drug ~* '(cyclophosph|rituximab|immune globulin|gamunex|privigen|octagam|gammaked|gammagard)' THEN 1 ELSE 0 END) AS immsup
  FROM win w LEFT JOIN mimiciv_hosp.prescriptions p
    ON p.hadm_id=w.hadm_id AND p.starttime BETWEEN w.t0 AND w.t1
  GROUP BY w.stay_id
)
SELECT sum(mp250) AS "7天内甲强龙>=250mg", sum(immsup) AS "7天内免疫抑制剂/IVIG",
       sum(CASE WHEN mp250=1 OR immsup=1 THEN 1 ELSE 0 END) AS "任一免疫强化治疗", count(*) AS 总数
FROM d;

\echo '=== G4. 若不限脑病、只看 CNS-CTD 入ICU 全体，免疫强化治疗有多少 ==='
WITH ctd_icu AS (
  SELECT DISTINCT ON (i.subject_id) i.subject_id, i.stay_id, i.hadm_id, i.intime
  FROM npsle2.ctd_dx c JOIN mimiciv_icu.icustays i ON c.hadm_id=i.hadm_id
  WHERE (c.is_sle+c.is_vasculitis+c.is_sjogren_mctd+c.is_myositis+c.is_ssc)>0 AND i.los>=1
  ORDER BY i.subject_id, i.intime
),
d AS (
  SELECT w.stay_id,
    max(CASE WHEN p.drug ~* '(methylpred|solu.medrol)' AND p.route ~* 'IV'
              AND p.dose_val_rx ~ '^[0-9. ]+$'
              AND NULLIF(regexp_replace(p.dose_val_rx,'[^0-9.]','','g'),'')::numeric >= 250 THEN 1 ELSE 0 END) AS mp250,
    max(CASE WHEN p.drug ~* '(cyclophosph|rituximab|immune globulin|gamunex|privigen|octagam|gammaked|gammagard)' THEN 1 ELSE 0 END) AS immsup
  FROM ctd_icu w LEFT JOIN mimiciv_hosp.prescriptions p
    ON p.hadm_id=w.hadm_id AND p.starttime BETWEEN w.intime - interval '24 hour' AND w.intime + interval '72 hour'
  GROUP BY w.stay_id
)
SELECT count(*) AS "CNS-CTD入ICU总数", sum(mp250) AS "甲强龙>=250mg", sum(immsup) AS "免疫抑制剂/IVIG",
       sum(CASE WHEN mp250=1 OR immsup=1 THEN 1 ELSE 0 END) AS "任一"
FROM d;
