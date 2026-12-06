-- Creates the application role that `homeganizr serve` connects as, when it
-- does not exist yet. Development and CI only: anywhere else the operator
-- creates it by hand (docs/deployment.md). Safe to run again: an existing
-- role keeps its password, and has its attributes put back to what the app
-- requires (not a superuser, cannot create databases or roles, cannot bypass
-- row-level security).
--
-- Run with psql as the database's admin, with two variables:
--   psql -v ON_ERROR_STOP=1 -v app_user=homeganizr_app -v app_password=... -f app-role.sql
--
-- psql does not substitute variables inside a DO block, so each statement is
-- built with format() and run with \gexec.

SELECT format(
  'CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD %L',
  :'app_user', :'app_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'app_user')
\gexec

SELECT format(
  'ALTER ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS',
  :'app_user')
\gexec

SELECT format('GRANT CONNECT ON DATABASE %I TO %I', current_database(), :'app_user')
\gexec
