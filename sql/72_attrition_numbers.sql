/* =====================================================================
   72_attrition_numbers.sql   MIMIC-IV 侧 STROBE 流程图所需精确数字
   仅查询，不重建任何表
   ===================================================================== */
\pset border 2

\echo '=== A. 逐级筛选（MIMIC-IV） ==='
WITH s1 AS (SELECT DISTINCT i.stay_id
            FROM npsle2.ctd_dx c JOIN mimiciv_icu.icustays i ON c.hadm_id=i.hadm_id
            WHERE c.hadm_id IN (SELECT hadm_id FROM npsle2.abd_dx)),
     s2 AS (SELECT i.stay_id, i.los, i.hadm_id, c.subject_id,
                   (p.anchor_age + EXTRACT(YEAR FROM a.admittime) - p.anchor_year)::int AS age
            FROM npsle2.ctd_dx c JOIN mimiciv_icu.icustays i ON c.hadm_id=i.hadm_id
            JOIN mimiciv_hosp.patients p ON p.subject_id=c.subject_id
            JOIN mimiciv_hosp.admissions a ON a.hadm_id=c.hadm_id
            WHERE c.hadm_id IN (SELECT hadm_id FROM npsle2.abd_dx))
SELECT 1 AS ord, 'A0 全部 ICU stay (MIMIC-IV)' AS step,
       (SELECT COUNT(*) FROM mimiciv_icu.icustays) AS n
UNION ALL SELECT 2, 'A1 CTD 诊断 (hadm)',
       (SELECT COUNT(*) FROM npsle2.ctd_dx)
UNION ALL SELECT 3, 'S1 CTD + ICU + 急性脑功能障碍 (全部 stay)',
       (SELECT COUNT(*) FROM s1)
UNION ALL SELECT 4, 'S2 年龄>=18',
       (SELECT COUNT(*) FROM s2 WHERE age>=18)
UNION ALL SELECT 5, 'S3 ICU LOS>=24h',
       (SELECT COUNT(*) FROM s2 WHERE age>=18 AND los>=1)
UNION ALL SELECT 6, 'S4 排除结构性脑损伤',
       (SELECT COUNT(*) FROM s2 WHERE age>=18 AND los>=1
          AND hadm_id NOT IN (SELECT hadm_id FROM npsle2.struct_brain))
UNION ALL SELECT 7, 'S5 每患者首次合格 ICU => 分析队列',
       (SELECT COUNT(*) FROM npsle2.cohort)
UNION ALL SELECT 8, 'S6 其中 CNS-CTD 核心队列',
       (SELECT COUNT(*) FROM npsle2.cohort WHERE is_cns_ctd=1)
ORDER BY ord;

\echo ''
\echo '=== B. 各级排除人数（差值） ==='
WITH s2 AS (SELECT i.stay_id, i.los, i.hadm_id, c.subject_id,
                   (p.anchor_age + EXTRACT(YEAR FROM a.admittime) - p.anchor_year)::int AS age
            FROM npsle2.ctd_dx c JOIN mimiciv_icu.icustays i ON c.hadm_id=i.hadm_id
            JOIN mimiciv_hosp.patients p ON p.subject_id=c.subject_id
            JOIN mimiciv_hosp.admissions a ON a.hadm_id=c.hadm_id
            WHERE c.hadm_id IN (SELECT hadm_id FROM npsle2.abd_dx))
SELECT 'excl_age_lt18'      AS reason, COUNT(*) AS n FROM s2 WHERE age<18
UNION ALL
SELECT 'excl_icu_lt24h',    COUNT(*) FROM s2 WHERE age>=18 AND los<1
UNION ALL
SELECT 'excl_struct_brain', COUNT(*) FROM s2 WHERE age>=18 AND los>=1
        AND hadm_id IN (SELECT hadm_id FROM npsle2.struct_brain)
UNION ALL
SELECT 'excl_repeat_icu',   (SELECT COUNT(*) FROM s2 WHERE age>=18 AND los>=1
        AND hadm_id NOT IN (SELECT hadm_id FROM npsle2.struct_brain))
        - (SELECT COUNT(*) FROM npsle2.cohort);

\echo ''
\echo '=== C. 标签分布（分析队列 n=617） ==='
SELECT COUNT(*) AS n_total,
       SUM(inf_conf) AS n_infection,
       COUNT(*)-SUM(inf_conf) AS n_noninfection,
       SUM(cul_pos)  AS n_culture_pos,
       SUM(abx_early) AS n_abx_early,
       SUM(icd_inf)   AS n_icd_infection
FROM npsle2.label_main;

\echo ''
\echo '=== D. 病种构成 ==='
SELECT COUNT(*) n, SUM(is_sle) sle, SUM(is_vasculitis) vasc, SUM(is_sjogren_mctd) sjg,
       SUM(is_myositis) myo, SUM(is_ssc) ssc, SUM(is_ra) ra,
       SUM(is_cns_ctd) cns_ctd
FROM npsle2.cohort;

\echo ''
\echo '=== E. 培养阳性 x 早期抗生素 交叉表 ==='
SELECT cul_pos, abx_early, COUNT(*) AS n
FROM npsle2.label_main GROUP BY 1,2 ORDER BY 1,2;
