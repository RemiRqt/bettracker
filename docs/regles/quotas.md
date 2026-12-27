# Règles — Quotas (Supabase gratuit) et fluidité

Toutes les apps perso partagent UNE base Supabase gratuite (500 Mo, 5 Go d'egress/mois, petite instance CPU) et
Vercel Hobby. Audit du 2026-12-21 (56 → 36 Mo) : le coût venait du polling, des écritures cachées dans les lectures,
du Realtime oublié et des journaux jamais purgés, pas des données métier. Objectif : **le moins d'appels et d'écritures
possible côté base, sans que l'utilisateur attende jamais**.

## Principe : le front réagit, le backend fait transiter

- **Clic = réaction immédiate** : `useOptimistic` + réducteur pur, popup fermée avant la réponse, rollback + toast si
  l'action échoue. L'utilisateur ne voit jamais un spinner pour une mutation.
- **La donnée passe par le backend** : server actions / services (`service.ts`), jamais d'accès Supabase direct depuis
  un composant. Une action = un aller-retour : elle mute puis invalide le cache ; pas de relecture complète côté client.
- **Lectures en cache** (cache Next de l'app : `"use cache"`, `unstable_cache` ou cache client) : la base n'est relue
  qu'à l'invalidation après une action ou à l'expiration.
- **Agréger en base** quand l'écran a besoin d'un total ou d'un classement : une RPC ou une vue qui renvoie le résultat,
  pas toutes les lignes pour calculer côté client. Colonnes explicites, jamais `select *`, pagination dès ~50 lignes.

## TOUJOURS

- **Rafraîchir à l'événement, pas à l'horloge** : à la connexion, au retour sur l'onglet (`visibilitychange`), après
  une action. Un compteur secondaire (non lus, badges) se lit **une fois à la connexion** et se remet à zéro localement.
- Polling seulement s'il est indispensable au cœur de l'usage (chat ouvert, partie en cours), **uniquement onglet
  visible**, coupé dès que l'écran est quitté, intervalle le plus long acceptable.
- **Lecture ≠ écriture** : une RPC de lecture n'écrit pas. Un « vu le » / `last_seen` se met à jour au plus toutes les
  N minutes (`where last_seen < now() - interval '5 minutes'`), jamais à chaque appel.
- **Realtime** : seulement si deux personnes doivent voir le changement de l'autre en direct. Toute table publiée doit
  avoir un abonné dans le code ; quand on arrête d'écouter, **retirer la table de `supabase_realtime`** (le serveur
  décode le WAL pour chaque table publiée, même sans abonné).
- **Toute table de journal ou de log** (crons, notifications envoyées, push_log, historiques) a une purge datée
  (job pg_cron quotidien) dès sa création. Le journal pg_cron est déjà purgé à 7 jours (`purge-cron-journal`).
- **Index utiles, pas réflexes** : un index par FK et par colonne de RLS (`bdd.md`). Pas d'index GIN plein texte sur
  du texte long tant que la table fait moins de ~20 000 lignes : la recherche séquentielle suffit.
- **Fichiers** : images compressées et redimensionnées côté client avant l'upload (WebP, ~1600 px max), miniatures
  pour les listes, bucket privé + URLs signées à longue durée mises en cache.
- **Crons** : fréquence calée sur le besoin réel (heures utiles, pas `*/5 * * * *` toute la journée).
- **App mise en pause** : couper ses crons, retirer ses tables du Realtime ; à l'archivage, exporter puis supprimer
  son schéma et ses buckets (`~/projects/_exports-bdd/AAAA-MM-JJ/`).

## JAMAIS

- `setInterval` qui appelle la base sans condition de visibilité, ou pour un compteur secondaire.
- Une écriture (UPDATE, INSERT de log) dans une fonction appelée à chaque affichage.
- Laisser une table dans la publication Realtime sans abonné, ou une table de log sans purge.
- Relire toute une liste après une mutation quand l'invalidation + l'état optimiste suffisent.

## Dans BetTracker

- **App en pause depuis le 27/12/2026** : les trois crons sont coupés (`resolve-bets` et `calendar-odds` désactivés dans
  `cron.job`, `daily-summary` retiré de `vercel.json`, `30 13 * * *`). À la reprise, les réactiver.
- Les crons (`resolve-bets` 16 h-22 h toutes les 30 min, `calendar-odds` 10 h et 11 h, `daily-summary` via Vercel)
  restent calés sur les heures de match ; ne pas les élargir sans besoin.
- `odds_cache` / `team_mappings.cached_fixtures` : cache partagé, relu avant tout appel à une API externe payante.
- BetTracker porte l'infra commune de la base : purge `purge-cron-journal` (migration `20261221121041_menage_quotas.sql`).

## Contrôle

Avant un push qui ajoute un cron, un polling, du Realtime ou une table de log : vérifier la règle ci-dessus. Une fois
par mois : page Usage du dashboard Supabase (base, egress, CPU) et `pg_stat_statements` (requêtes les plus appelées).
