# Supabase backend foundation

This directory is the version-controlled starting point for the public backend of ことばの森.

## Current scope

- PostgreSQL schema for profiles, friend requests, friendships, study history, per-word progress, ranking aggregates, battle rooms, battle membership, answers, results, and push subscriptions.
- RLS enabled on every application table.
- Auth-user trigger creates a profile.
- Friend-request acceptance is handled by a constrained SQL function.
- Authoritative ranking and battle tables have no client write policies.

## Important: not deployed

Committing these files does **not** apply them to the Supabase project. This repository change is isolated on a GitHub branch. Do not run `supabase db push --remote` until the project schema has been inspected and the migration has been reviewed against that exact remote database.

The dashboard currently showed no migrations, but that does not prove every schema in the hosted database is empty. First inspect the remote schema and migration history, then reconcile it with this migration. A destructive reset is not part of this setup.

## Local validation

Requires a supported Supabase CLI and Docker-compatible runtime.

```sh
supabase start
supabase db reset
supabase test db
```

If `supabase test db` is not available in the installed CLI version, use the documented CLI test command for that version and run SQL linting plus the app's browser tests.

## Automated validation

Pull requests that change `supabase/**` run a GitHub Actions job that starts an isolated local Supabase stack, rebuilds the database from migrations, and runs the pgTAP checks in `supabase/tests/`. This workflow uses no production credentials and does not connect to the hosted project.

A green workflow verifies that the migration can be applied to a fresh local database and that the listed schema/RLS assertions pass. It is not a substitute for reviewing authorization behavior with separate real user sessions, load testing, or a staging deployment.

## Link and deploy (administrator only)

A project owner/administrator must authenticate the Supabase CLI and link the intended project. Do not share database passwords, access tokens, or service-role keys in chat or commit them to Git.

Before production deployment:

1. Confirm the Supabase project reference and region.
2. Inspect the remote schema and migration history.
3. Reconcile any pre-existing objects without dropping user data.
4. Review RLS and test with separate anonymous and authenticated users.
5. Configure Auth email settings and allowed redirect URLs.
6. Configure secrets for trusted server-side functions only.
7. Apply reviewed migrations to a staging project first.
8. Run backup/restore and load tests before public launch.

The production database is not changed by this pull request.

## Security boundaries

- The publishable/anon key is designed to be public; RLS is the security boundary.
- A service-role/secret key bypasses RLS and must never be sent to browsers.
- No client-side code should calculate authoritative competition scores.
- Battle room creation, joining, answer validation, score finalization, and ranking writes require trusted server-side endpoints. These endpoints are not implemented in this foundation migration.
- Push delivery requires a server-side Web Push sender and VAPID secrets. This migration only stores per-user subscriptions.
- Profile display names are public only when `is_public = true`; a user can still read their own profile.

## Current app compatibility

The existing static PWA remains unchanged by this foundation. It still uses local browser storage and its existing share-basket ranking mechanism. This migration does not silently convert those existing records into verified accounts or server-authoritative scores. Account linking and data migration require a separate, explicit application release.
