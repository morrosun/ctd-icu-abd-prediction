-- ============================================================
-- NPSLE2 表型标签：感染相关 vs 免疫活动相关
-- 判读窗口：ICU 入科 -24h ~ +72h
-- 策略：治疗锚定 + 出院小结 NLP 双重判读
-- ============================================================
\set ON_ERROR_STOP on

-- ---------- A. 感染证据 ----------
DROP TABLE IF EXISTS npsle2.evi_infection CASCADE;
CREATE TABLE npsle2.evi_infection AS
WITH win AS (
  SELECT stay_id, hadm_id, subject_id,
         intime - interval '24 hour' AS t0, intime + interval '72 hour' AS t1
  FROM npsle2.cohort
),
-- A1 无菌部位/呼吸道培养阳性（排除尿培养与筛查拭子，避免定植/污染）
cul AS (
  SELECT w.stay_id,
    max(CASE WHEN m.org_name IS NOT NULL THEN 1 ELSE 0 END) AS cul_pos,
    max(CASE WHEN m.org_name IS NOT NULL AND m.spec_type_desc='BLOOD CULTURE' THEN 1 ELSE 0 END) AS bld_pos,
    max(CASE WHEN m.org_name IS NOT NULL AND m.spec_type_desc='CSF;SPINAL FLUID' THEN 1 ELSE 0 END) AS csf_pos,
    max(CASE WHEN m.org_name IS NOT NULL AND m.spec_type_desc IN
        ('SPUTUM','BRONCHOALVEOLAR LAVAGE','BRONCHIAL WASHINGS') THEN 1 ELSE 0 END) AS resp_pos,
    count(*) AS n_spec
  FROM win w JOIN mimiciv_hosp.microbiologyevents m
    ON m.hadm_id = w.hadm_id AND m.charttime BETWEEN w.t0 AND w.t1
   AND m.spec_type_desc IN ('BLOOD CULTURE','CSF;SPINAL FLUID','SPUTUM','BRONCHOALVEOLAR LAVAGE',
                            'BRONCHIAL WASHINGS','TISSUE','ABSCESS','PLEURAL FLUID',
                            'PERITONEAL FLUID','JOINT FLUID')
  GROUP BY w.stay_id
),
-- A2 Sepsis-3
sep AS (
  SELECT w.stay_id, 1 AS sepsis3
  FROM win w JOIN mimiciv_derived.sepsis3 s
    ON s.stay_id = w.stay_id AND s.sepsis3 IS TRUE
   AND s.suspected_infection_time BETWEEN w.t0 AND w.t1
  GROUP BY w.stay_id
),
-- A3 尿培养阳性（仅作次要证据记录，不单独定性）
uri AS (
  SELECT w.stay_id, 1 AS urine_pos
  FROM win w JOIN mimiciv_hosp.microbiologyevents m
    ON m.hadm_id=w.hadm_id AND m.charttime BETWEEN w.t0 AND w.t1
   AND m.spec_type_desc='URINE' AND m.org_name IS NOT NULL
  GROUP BY w.stay_id
)
SELECT c.stay_id,
  COALESCE(cul.cul_pos,0)  AS cul_pos,
  COALESCE(cul.bld_pos,0)  AS bld_pos,
  COALESCE(cul.csf_pos,0)  AS csf_pos,
  COALESCE(cul.resp_pos,0) AS resp_pos,
  COALESCE(sep.sepsis3,0)  AS sepsis3,
  COALESCE(uri.urine_pos,0) AS urine_pos,
  CASE WHEN COALESCE(cul.cul_pos,0)=1 OR COALESCE(sep.sepsis3,0)=1 THEN 1 ELSE 0 END AS infection_evi
FROM npsle2.cohort c
LEFT JOIN cul ON cul.stay_id=c.stay_id
LEFT JOIN sep ON sep.stay_id=c.stay_id
LEFT JOIN uri ON uri.stay_id=c.stay_id;

-- ---------- B. 免疫活动治疗证据 ----------
DROP TABLE IF EXISTS npsle2.evi_immune CASCADE;
CREATE TABLE npsle2.evi_immune AS
WITH win AS (
  SELECT stay_id, hadm_id, intime,
         intime - interval '24 hour' AS t0, intime + interval '72 hour' AS t1
  FROM npsle2.cohort
),
-- B1 大剂量/冲击 甲强龙（IV, 单次剂量 >=250 mg）
pulse AS (
  SELECT w.stay_id,
    max(CASE WHEN NULLIF(regexp_replace(p.dose_val_rx,'[^0-9.]','','g'),'')::numeric >= 250 THEN 1 ELSE 0 END) AS pulse_steroid,
    max(CASE WHEN NULLIF(regexp_replace(p.dose_val_rx,'[^0-9.]','','g'),'')::numeric >= 500 THEN 1 ELSE 0 END) AS pulse_hi
  FROM win w JOIN mimiciv_hosp.prescriptions p
    ON p.hadm_id=w.hadm_id AND p.starttime BETWEEN w.t0 AND w.t1
  WHERE p.drug ~* '(methylpred|solu.medrol)'
    AND p.route ~* 'IV'
    AND p.dose_unit_rx ~* 'mg'
    AND p.dose_val_rx ~ '^[0-9. ]+$'
  GROUP BY w.stay_id
),
-- B2 新增免疫抑制剂 / 生物制剂 / IVIG
immsup AS (
  SELECT w.stay_id,
    max(CASE WHEN p.drug ~* 'cyclophosph' THEN 1 ELSE 0 END) AS cyc,
    max(CASE WHEN p.drug ~* 'rituximab'   THEN 1 ELSE 0 END) AS rtx,
    max(CASE WHEN p.drug ~* '(immune globulin|gamunex|privigen|octagam|gammaked|gammagard)' THEN 1 ELSE 0 END) AS ivig,
    max(CASE WHEN p.drug ~* '(tocilizumab|anakinra|belimumab)' THEN 1 ELSE 0 END) AS bio
  FROM win w JOIN mimiciv_hosp.prescriptions p
    ON p.hadm_id=w.hadm_id AND p.starttime BETWEEN w.t0 AND w.t1
  WHERE p.drug ~* '(cyclophosph|rituximab|immune globulin|gamunex|privigen|octagam|gammaked|gammagard|tocilizumab|anakinra|belimumab)'
  GROUP BY w.stay_id
),
-- B3 血浆置换
plex AS (
  SELECT w.stay_id, 1 AS plasmapheresis
  FROM win w JOIN mimiciv_icu.procedureevents pe ON pe.stay_id=w.stay_id
  JOIN mimiciv_icu.d_items di ON di.itemid=pe.itemid
  WHERE di.label ~* '(plasma pheresis|pheresis)' AND di.label !~* 'catheter'
    AND pe.starttime BETWEEN w.t0 AND w.t1
  GROUP BY w.stay_id
)
SELECT c.stay_id,
  COALESCE(pulse.pulse_steroid,0) AS pulse_steroid,
  COALESCE(pulse.pulse_hi,0)      AS pulse_hi,
  COALESCE(immsup.cyc,0) AS cyclophosphamide,
  COALESCE(immsup.rtx,0) AS rituximab,
  COALESCE(immsup.ivig,0) AS ivig,
  COALESCE(immsup.bio,0)  AS biologic,
  COALESCE(plex.plasmapheresis,0) AS plasmapheresis,
  CASE WHEN COALESCE(pulse.pulse_steroid,0)=1 OR COALESCE(immsup.cyc,0)=1 OR COALESCE(immsup.rtx,0)=1
         OR COALESCE(immsup.ivig,0)=1 OR COALESCE(immsup.bio,0)=1 OR COALESCE(plex.plasmapheresis,0)=1
       THEN 1 ELSE 0 END AS immune_tx_evi
FROM npsle2.cohort c
LEFT JOIN pulse  ON pulse.stay_id=c.stay_id
LEFT JOIN immsup ON immsup.stay_id=c.stay_id
LEFT JOIN plex   ON plex.stay_id=c.stay_id;

-- ---------- C. 出院小结 NLP 判读 ----------
DROP TABLE IF EXISTS npsle2.evi_note CASCADE;
CREATE TABLE npsle2.evi_note AS
SELECT c.stay_id,
  max(CASE WHEN d.text IS NOT NULL THEN 1 ELSE 0 END) AS has_note,
  max(CASE WHEN d.text ~* '(lupus flare|SLE flare|flare of (lupus|SLE)|disease flare|lupus cerebritis|neuropsychiatric lupus|NPSLE|CNS lupus|cerebral lupus|CNS vasculitis|vasculitis flare|active vasculitis|autoimmune encephalitis|disease activity)' THEN 1 ELSE 0 END) AS note_flare,
  max(CASE WHEN d.text ~* '(pulse (dose )?steroid|pulse methylpred|solu.?medrol 1 ?g|methylprednisolone 1000|pulse dose solumedrol)' THEN 1 ELSE 0 END) AS note_pulse,
  max(CASE WHEN d.text ~* '(septic shock|severe sepsis|bacteremia|bacteraemia|meningitis|septicemia|positive blood culture)' THEN 1 ELSE 0 END) AS note_infection
FROM npsle2.cohort c
LEFT JOIN mimiciv_note.discharge d ON d.hadm_id = c.hadm_id
GROUP BY c.stay_id;

-- ---------- D. 合成表型 ----------
DROP TABLE IF EXISTS npsle2.phenotype CASCADE;
CREATE TABLE npsle2.phenotype AS
SELECT c.stay_id, c.subject_id, c.hadm_id, c.is_cns_ctd, c.is_sle,
  i.infection_evi, i.bld_pos, i.csf_pos, i.resp_pos, i.cul_pos, i.sepsis3, i.urine_pos,
  m.immune_tx_evi, m.pulse_steroid, m.cyclophosphamide, m.rituximab, m.ivig, m.plasmapheresis,
  n.has_note, n.note_flare, n.note_pulse, n.note_infection,
  CASE
    WHEN i.infection_evi=1 AND m.immune_tx_evi=0 THEN 'Infection'
    WHEN i.infection_evi=0 AND m.immune_tx_evi=1 THEN 'Immune'
    WHEN i.infection_evi=1 AND m.immune_tx_evi=1 THEN 'Both'
    ELSE 'Neither'
  END AS pheno_raw
FROM npsle2.cohort c
JOIN npsle2.evi_infection i ON i.stay_id=c.stay_id
JOIN npsle2.evi_immune   m ON m.stay_id=c.stay_id
JOIN npsle2.evi_note     n ON n.stay_id=c.stay_id;

\echo '=== 表型分布 ==='
SELECT pheno_raw,
  count(*) FILTER (WHERE is_cns_ctd=1) AS "CNS-CTD(325)",
  count(*) AS "全CTD(617)",
  count(*) FILTER (WHERE is_sle=1) AS "SLE(112)"
FROM npsle2.phenotype GROUP BY 1 ORDER BY 2 DESC;

\echo '=== 感染侧证据构成 (CNS-CTD) ==='
SELECT sum(bld_pos) AS 血培养阳性, sum(csf_pos) AS 脑脊液阳性, sum(resp_pos) AS 呼吸道阳性,
       sum(cul_pos) AS 任一无菌部位阳性, sum(sepsis3) AS Sepsis3, sum(urine_pos) AS 尿培养阳性,
       sum(infection_evi) AS 感染证据合计
FROM npsle2.phenotype WHERE is_cns_ctd=1;

\echo '=== 免疫治疗侧证据构成 (CNS-CTD) ==='
SELECT sum(pulse_steroid) AS 甲强龙250mg以上, sum(cyclophosphamide) AS 环磷酰胺, sum(rituximab) AS 利妥昔,
       sum(ivig) AS IVIG, sum(plasmapheresis) AS 血浆置换, sum(immune_tx_evi) AS 免疫治疗合计
FROM npsle2.phenotype WHERE is_cns_ctd=1;

\echo '=== NLP 与治疗锚定的一致性 (CNS-CTD, 有小结者) ==='
SELECT pheno_raw, count(*) AS n,
       sum(note_flare) AS 小结提及疾病活动, sum(note_infection) AS 小结提及感染, sum(note_pulse) AS 小结提及激素冲击
FROM npsle2.phenotype WHERE is_cns_ctd=1 AND has_note=1 GROUP BY 1 ORDER BY 2 DESC;
