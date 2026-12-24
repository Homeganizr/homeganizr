-- Development and CI only: anywhere else the operator creates the roles
-- (docs/deployment.md). The postgres image runs this once, as the bootstrap
-- superuser, when it creates the database.
--
-- Creates the two roles the app uses, neither of them a superuser: the
-- application role, which `homeganizr serve` connects as, and the owner role,
-- which runs the migrations and owns the database.
--
-- The names and the passwords come from the environment.
\getenv app_user POSTGRES_APP_USER
\getenv app_password POSTGRES_APP_PASSWORD
\getenv owner_user POSTGRES_OWNER_USER
\getenv owner_password POSTGRES_OWNER_PASSWORD

CREATE ROLE :"app_user" LOGIN PASSWORD :'app_password';
CREATE ROLE :"owner_user" LOGIN PASSWORD :'owner_password';
SELECT format('ALTER DATABASE %I OWNER TO %I', current_database(), :'owner_user')
\gexec
