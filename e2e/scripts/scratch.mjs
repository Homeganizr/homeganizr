// Databases and a cache of their own for the browser tests, so that they never touch the development data.
//
// scripts/e2e.mjs makes one migrated database at the start. Each test runs on a copy of it (support/server.ts), because a
// server has one household only. A copy takes a moment, the migrations take much longer. All are made inside the Compose PostgreSQL
// that `mise run db:up` starts (the same on a developer machine and on the CI runner). The bootstrap superuser only creates
// and drops them; they belong to the owner role (not a superuser, no BYPASSRLS), which migrates the first, so forced
// row-level security binds the migrations' functions as in production. The backend connects as the restricted
// application role, so its start-up role check passes as in production. The name carries
// the Compose project's hash, so two worktrees (each has its own PostgreSQL anyway) can never share one.
import { spawn, spawnSync } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";

const repoRoot = new URL("../../", import.meta.url).pathname;
const backendDir = new URL("../../backend/", import.meta.url).pathname;
const env = process.env;

const owner = env.POSTGRES_OWNER_USER ?? "homeganizr_owner";
const ownerPassword = env.POSTGRES_OWNER_PASSWORD ?? "homeganizr_owner";
const appUser = env.POSTGRES_APP_USER ?? "homeganizr_app";
const appPassword = env.POSTGRES_APP_PASSWORD ?? "homeganizr_app";
const port = env.POSTGRES_PORT ?? "5432";
// Valkey database 0 is the development one; the runs use this one and empty it at both ends.
const cacheIndex = "1";

/** `homeganizr_e2e` in the main checkout, `homeganizr_e2e_<hash of the Compose project>` in a linked worktree. */
function databaseName(base) {
  const project = env.COMPOSE_PROJECT_NAME;
  const suffix =
    project && project !== "homeganizr" ? `_${createHash("sha256").update(project).digest("hex").slice(0, 8)}` : "";
  return `${base}${suffix}`;
}

function compose(args, input) {
  const result = spawnSync("docker", ["compose", ...args], { cwd: repoRoot, input, encoding: "utf8", env });
  if (result.status !== 0)
    throw new Error(`docker compose ${args.join(" ")} failed: ${result.stderr || result.stdout}`);
  return result.stdout;
}

// Bootstrap superuser (POSTGRES_USER): the only thing here that needs it is creating and dropping databases and granting
// CONNECT; everything else runs as the owner or the application role.
function psql(sql) {
  compose(
    ["exec", "-T", "postgres", "sh", "-c", 'psql -v ON_ERROR_STOP=1 -q --username "$POSTGRES_USER" --dbname postgres'],
    sql,
  );
}

function migrate(name) {
  return new Promise((resolve, reject) => {
    const child = spawn("go", ["run", "./cmd/homeganizr", "migrate", "up"], {
      cwd: backendDir,
      stdio: "inherit",
      env: {
        ...env,
        HOMEGANIZR_MIGRATE_DATABASE_URL: url(owner, ownerPassword, name),
        HOMEGANIZR_MIGRATE_APP_ROLE: appUser,
      },
    });
    child.once("error", reject);
    child.once("exit", (code) => (code === 0 ? resolve() : reject(new Error(`migrate up exited with ${code}`))));
  });
}

function flushCache() {
  compose(["exec", "-T", "valkey", "valkey-cli", "-n", cacheIndex, "flushdb"]);
}

const url = (user, password, name) => `postgres://${user}:${password}@localhost:${port}/${name}?sslmode=disable`;

/** Drops the migrated database and every copy of it that a stopped test left. */
const dropAll = (name) =>
  psql(
    `SELECT format('DROP DATABASE %I WITH (FORCE)', datname) FROM pg_database WHERE datname = '${name}' OR starts_with(datname, '${name}_copy_') \\gexec\n`,
  );

/**
 * Creates the migrated database (dropping what a crashed run left first) and empties the scratch cache. Returns its name,
 * for `copyDatabase`, and `drop()` to remove it with its copies.
 */
export async function createScratch(base) {
  const name = databaseName(base);
  dropAll(name);
  const drop = () => {
    try {
      dropAll(name);
      flushCache();
    } catch (error) {
      console.error(`could not clean up ${name}: ${error.message}`);
    }
  };
  try {
    psql(`CREATE DATABASE "${name}" OWNER "${owner}";\n`);
    await migrate(name);
    flushCache();
  } catch (error) {
    drop();
    throw error;
  }
  return { name, drop };
}

/**
 * Copies the migrated database `name`. Returns the environment that a backend needs to use the copy, and `drop()` to
 * remove it.
 *
 * @param {string} name
 */
export function copyDatabase(name) {
  const copy = `${name}_copy_${randomBytes(4).toString("hex")}`;
  psql(
    `CREATE DATABASE "${copy}" TEMPLATE "${name}" OWNER "${owner}";\nGRANT CONNECT ON DATABASE "${copy}" TO "${appUser}";\n`,
  );
  const valkey = new URL(env.HOMEGANIZR_VALKEY_URL ?? `redis://localhost:${env.VALKEY_PORT ?? "6379"}/0`);
  valkey.pathname = `/${cacheIndex}`;
  return {
    drop: () => psql(`DROP DATABASE "${copy}" WITH (FORCE);\n`),
    env: {
      HOMEGANIZR_DATABASE_URL: url(appUser, appPassword, copy),
      HOMEGANIZR_VALKEY_URL: valkey.toString(),
    },
  };
}
