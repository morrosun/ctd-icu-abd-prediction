-- 备选方案 C：CTD vs 非CTD 的急性脑功能障碍发生率与结局（信号测算）
WITH first_icu AS (
  SELECT DISTINCT ON (i.subject_id) i.subject_id, i.stay_id, i.hadm_id, i.intime, i.los
  FROM mimiciv_icu.icustays i WHERE i.los >= 1
  ORDER BY i.subject_id, i.intime
),
tag AS (
  SELECT f.subject_id, f.stay_id, f.hadm_id, f.los,
    CASE WHEN f.hadm_id IN (SELECT hadm_id FROM npsle2.ctd_dx) THEN 1 ELSE 0 END AS ctd,
    CASE WHEN f.hadm_id IN (SELECT hadm_id FROM npsle2.abd_dx) THEN 1 ELSE 0 END AS abd,
    a.hospital_expire_flag
  FROM first_icu f JOIN mimiciv_hosp.admissions a ON a.hadm_id=f.hadm_id
  WHERE f.hadm_id NOT IN (SELECT hadm_id FROM npsle2.struct_brain)
)
SELECT CASE WHEN ctd=1 THEN 'CTD' ELSE '非CTD' END AS 组别,
  count(*) AS ICU患者数,
  sum(abd) AS 急性脑功能障碍,
  round(100.0*sum(abd)/count(*),1) AS 发生率pct,
  count(*) FILTER (WHERE abd=1 AND hospital_expire_flag=1) AS 脑障碍者死亡,
  round(100.0*count(*) FILTER (WHERE abd=1 AND hospital_expire_flag=1)/NULLIF(sum(abd),0),1) AS 脑障碍者死亡率pct,
  round(100.0*count(*) FILTER (WHERE abd=0 AND hospital_expire_flag=1)/NULLIF(count(*)-sum(abd),0),1) AS 无脑障碍死亡率pct
FROM tag GROUP BY 1 ORDER BY 1;
