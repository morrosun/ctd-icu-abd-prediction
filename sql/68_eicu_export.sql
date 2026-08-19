-- 68_eicu_export.sql
-- 导出 eICU 外部验证集，并核对与 MIMIC 建模集的变量对齐情况
\pset pager off

\echo '=== [1] ml_eicu 列清单 ==='
SELECT string_agg(column_name, ', ' ORDER BY ordinal_position) AS cols
FROM information_schema.columns
WHERE table_schema='npsle2' AND table_name='ml_eicu';

\echo ''
\echo '=== [2] ml_eicu 每列缺失率 ==='
DO $$
DECLARE
  r RECORD; n_tot BIGINT; n_mis BIGINT;
BEGIN
  SELECT count(*) INTO n_tot FROM npsle2.ml_eicu;
  RAISE NOTICE 'N = %', n_tot;
  RAISE NOTICE '%-32s %8s %8s', 'column', 'n_miss', 'pct';
  FOR r IN
    SELECT column_name FROM information_schema.columns
    WHERE table_schema='npsle2' AND table_name='ml_eicu'
    ORDER BY ordinal_position
  LOOP
    EXECUTE format('SELECT count(*) FROM npsle2.ml_eicu WHERE %I IS NULL', r.column_name) INTO n_mis;
    IF n_mis > 0 THEN
      RAISE NOTICE '%-32s %8s %7s%%', r.column_name, n_mis, round(100.0*n_mis/n_tot,1);
    END IF;
  END LOOP;
END $$;
