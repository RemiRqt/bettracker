-- Audit quotas de la base partagée (2026-12-21), validé par Rémi (« fais tout »).
-- Exports complets avant suppression : ~/projects/_exports-bdd/2026-12-21/
--   (schemas_structure.sql + schemas_donnees.sql, public_*.sql, bucket-tahitrip-photos/).
begin;

-- 1. Journal pg_cron : ~2,5 Mo/mois sans purge. Purge quotidienne, 7 jours gardés.
select cron.schedule(
  'purge-cron-journal',
  '15 3 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$
);
delete from cron.job_run_details where end_time < now() - interval '7 days';

-- 2. Cron d'une app en pause (désactivé depuis le 2026-10-22).
select cron.unschedule('cocktapp-notifications');

-- 3. Apps en pause (base coupée le 2026-10-22, repos archivés le 2026-11-13) : schémas non exposés.
drop schema cocktapp cascade;
drop schema tahiti cascade;
drop schema tableronde cascade;

-- 4. Restes de tahitrip et de l'app dinos (ark-tribe-ladia, en pause) dans public.
drop table public.tahitrip_likes, public.tahitrip_comments, public.tahitrip_photos;
drop table public.accouplements, public.dinos, public.tribe_members;

commit;

-- Appliqué hors transaction, après la migration :
-- 5. Buckets tahitrip-photos (9 photos, 17 Mo, exportées) et tahiti-media (vide) supprimés via la CLI
--    (`storage rm -r ss:///<bucket> --experimental --linked --yes` : suppression directe en SQL interdite).
-- 6. Politiques orphelines de storage.objects : "tahiti-media auth insert/update/delete own path" supprimées.
-- 7. vacuum analyze global (statistiques périmées, lignes mortes de odds_cache, market_prices…),
--    puis vacuum full cron.job_run_details (6,4 Mo → 0,3 Mo). Base : 56 Mo → 36 Mo.
