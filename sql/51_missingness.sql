/* 51_missingness.sql  —— 计算 ml_mimic 每列缺失率，标记 >40% 待剔除 */
\pset border 2

DROP TABLE IF EXISTS npsle2.miss_rate;
CREATE TABLE npsle2.miss_rate(col text, n_miss int, pct_miss numeric);

DO $$
DECLARE r record; q text; m int; tot int;
BEGIN
  SELECT COUNT(*) INTO tot FROM npsle2.ml_mimic;
  FOR r IN
    SELECT column_name FROM information_schema.columns
    WHERE table_schema='npsle2' AND table_name='ml_mimic'
    ORDER BY ordinal_position
  LOOP
    q := format('SELECT COUNT(*) FROM npsle2.ml_mimic WHERE %I IS NULL', r.column_name);
    EXECUTE q INTO m;
    INSERT INTO npsle2.miss_rate
      VALUES (r.column_name, m, ROUND(100.0*m/tot, 1));
  END LOOP;
END $$;

\echo '=== A. 缺失率 >40%（按硬规则剔除）==='
SELECT col, n_miss, pct_miss FROM npsle2.miss_rate
WHERE pct_miss > 40 ORDER BY pct_miss DESC;

\echo ''
\echo '=== B. 缺失率 10~40%（保留，需多重插补）==='
SELECT col, n_miss, pct_miss FROM npsle2.miss_rate
WHERE pct_miss > 10 AND pct_miss <= 40 ORDER BY pct_miss DESC;

\echo ''
\echo '=== C. 缺失率 0~10%（可直接用）计数 ==='
SELECT COUNT(*) AS n_cols_low_miss FROM npsle2.miss_rate WHERE pct_miss <= 10;

\echo ''
\echo '=== D. 汇总 ==='
SELECT
  SUM(CASE WHEN pct_miss=0            THEN 1 ELSE 0 END) AS complete,
  SUM(CASE WHEN pct_miss>0  AND pct_miss<=10 THEN 1 ELSE 0 END) AS lt10,
  SUM(CASE WHEN pct_miss>10 AND pct_miss<=40 THEN 1 ELSE 0 END) AS p10_40,
  SUM(CASE WHEN pct_miss>40           THEN 1 ELSE 0 END) AS gt40,
  COUNT(*) AS total
FROM npsle2.miss_rate;
