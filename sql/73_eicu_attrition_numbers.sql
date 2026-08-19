/* =====================================================================
   73_eicu_attrition_numbers.sql   eICU 侧 STROBE 流程图所需精确数字
   仅查询，不重建任何表
   ===================================================================== */
\pset border 2

\echo '=== A. 逐级筛选（eICU-CRD） ==='
WITH s0 AS (SELECT DISTINCT patientunitstayid FROM npsle2.ctd_dx),
     s1 AS (SELECT patientunitstayid FROM s0
            WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.abd_dx)),
     s2 AS (SELECT s1.patientunitstayid,
                   CASE WHEN p.age='> 89' THEN 90 WHEN p.age ~ '^[0-9]+$' THEN p.age::int ELSE NULL END AS age,
                   p.unitdischargeoffset
            FROM s1 JOIN eicu_crd.patient p USING (patientunitstayid))
SELECT 1 AS ord, 'A0 全部 ICU stay (eICU-CRD)' AS step,
       (SELECT COUNT(*) FROM eicu_crd.patient) AS n
UNION ALL SELECT 2, 'S0 CTD 诊断',              (SELECT COUNT(*) FROM s0)
UNION ALL SELECT 3, 'S1 + 急性脑功能障碍',      (SELECT COUNT(*) FROM s1)
UNION ALL SELECT 4, 'S2 年龄>=18',              (SELECT COUNT(*) FROM s2 WHERE age>=18)
UNION ALL SELECT 5, 'S3 ICU LOS>=24h',          (SELECT COUNT(*) FROM s2 WHERE age>=18 AND unitdischargeoffset>=1440)
UNION ALL SELECT 6, 'S4 排除结构性脑损伤',      (SELECT COUNT(*) FROM s2 WHERE age>=18 AND unitdischargeoffset>=1440
                                                  AND patientunitstayid NOT IN (SELECT patientunitstayid FROM npsle2.struct_brain))
UNION ALL SELECT 7, 'S5 每患者首次合格 ICU',    (SELECT COUNT(*) FROM npsle2.cohort)
UNION ALL SELECT 8, 'S6 其中 CNS-CTD',          (SELECT COUNT(*) FROM npsle2.cohort WHERE is_cns_ctd=1)
ORDER BY ord;

\echo ''
\echo '=== B. 各级排除人数 ==='
WITH s1 AS (SELECT DISTINCT patientunitstayid FROM npsle2.ctd_dx
            WHERE patientunitstayid IN (SELECT patientunitstayid FROM npsle2.abd_dx)),
     s2 AS (SELECT s1.patientunitstayid,
                   CASE WHEN p.age='> 89' THEN 90 WHEN p.age ~ '^[0-9]+$' THEN p.age::int ELSE NULL END AS age,
                   p.unitdischargeoffset
            FROM s1 JOIN eicu_crd.patient p USING (patientunitstayid))
SELECT 'excl_age_lt18'      AS reason, COUNT(*) AS n FROM s2 WHERE age<18 OR age IS NULL
UNION ALL
SELECT 'excl_icu_lt24h',    COUNT(*) FROM s2 WHERE age>=18 AND unitdischargeoffset<1440
UNION ALL
SELECT 'excl_struct_brain', COUNT(*) FROM s2 WHERE age>=18 AND unitdischargeoffset>=1440
        AND patientunitstayid IN (SELECT patientunitstayid FROM npsle2.struct_brain)
UNION ALL
SELECT 'excl_repeat_icu',   (SELECT COUNT(*) FROM s2 WHERE age>=18 AND unitdischargeoffset>=1440
        AND patientunitstayid NOT IN (SELECT patientunitstayid FROM npsle2.struct_brain))
        - (SELECT COUNT(*) FROM npsle2.cohort);

\echo ''
\echo '=== C. 标签分布 ==='
SELECT COUNT(*) AS n_total, SUM(inf_conf) AS n_infection,
       COUNT(*)-SUM(inf_conf) AS n_noninfection,
       SUM(abx_early) AS n_abx_early,
       COUNT(DISTINCT hospitalid) AS n_hospitals
FROM npsle2.ml_eicu;

\echo ''
\echo '=== D. 病种构成 ==='
SELECT COUNT(*) n, SUM(is_sle) sle, SUM(is_vasculitis) vasc, SUM(is_sjogren_mctd) sjg,
       SUM(is_myositis) myo, SUM(is_ssc) ssc, SUM(is_ra) ra, SUM(is_cns_ctd) cns_ctd
FROM npsle2.cohort;
