# sql

Modules: `sql` (Error, positions), `sql.lex`, `sql.cursor`, `sql.schema`, `sql.ddl` (migrations to a schema),
`sql.parse`, `sql.check` (types, no database), `sql.queryfile` (annotated `.sql` files), `sql.gen` (typed modules),
`sql.compiletime` (the checker as a constant), `sql.migration` and `sql.migrate` (the runner), `sql.tx`, `sql.load`,
`sql.build` (dynamic SQL), `sql.project` and `sql.dburl` (what the program uses). The program is `bin/main.ei`.

## Query files

```sql
-- name: GetUser :one            :one  exactly one row (Result[Row, Error]); none is a Decode error
-- Comment lines here document the function.   :opt  at most one (Result[Option[Row], Error])
SELECT id, email FROM users WHERE id = :id;     :many Result[List[Row], Error]   :exec Result[u64, Error] (rows changed)
```

Parameters are `$1`... or `:name` (numbered by first appearance); a query uses one form. A `RETURNING` statement is
`:one`, `:opt` or `:many`; a statement without rows is `:exec`. Column names must be valid field names (alias
`id + 1 AS next_id`); two columns with one name need an alias; keyword names get `@[serialization(name = ...)]`.
Types: bool, int2/4/8, float4/8 (as f64), numeric, uuid, json, jsonb and text as String, bytea as `serialization.Bytes`
(`List[u8]` as a parameter), date, timestamp, timestamptz as `time.DateTime`, enums as String, arrays as `List`. Others
(interval, time, inet, money, ...) are refused with a hint to cast to text.

The generated modules need `postgres`, `postgres.client`, `postgres.typed` and `std.serialization`, so your `eider.toml` needs
eider-postgres. It brings eider-tls, and crypto, which is the toolchain's own package from Eider 0.7.6 on. The program also uses
eider-command.

## Migrations

```eider
let ms = List[migration.make(1, String.from("users"), String.from("CREATE TABLE ...")), ...]   // or project.load_migrations(dir)
let report = migrate.up(inout c, ms, migrate.options(), dl)?       // migrate.plan: a dry run; migrate.status: applied/pending/changed/missing
```

`migrate.options()` names the history table (`eider_migrations`). See docs/design.md for the rules.

## Transactions, load_many, builder

```eider
tx.run(inout c, dl, |inout t| -> Result[i64, postgres.Error] { ... })
tx.retry(inout c, 3, tx.Serializable, dl, |inout t| -> Result[i64, postgres.Error] { ... })
load.load_many_by[OrderRow, i64, str](inout c, ORDERS_BY_USERS_SQL, load.ints(ids), |o| -> i64 { o.user_id }, dl)?
build.select(String.from("users"), build.names(List["id"])).where_eq(String.from("active"), postgres.Bool(true)).limit(10).build()?
```

## What is in it

([design.md](design.md) says what the language allowed when this was designed and what was left for it.)

- **A checker with no database** (`sql.lex`, `sql.ddl`, `sql.parse`, `sql.check`): reads the DDL of the migrations (CREATE/ALTER/DROP TABLE, indexes, enums) and checks SELECT, INSERT, UPDATE and DELETE (joins, aliases, `RETURNING`, `ON CONFLICT`, aggregates, `CASE`, casts, `= ANY($1)`, about 100 functions): tables, columns, operand types, and it infers the type of every parameter and the name, type and nullability of every result column. Anything it cannot analyze is `unsupported: <what>`, never a guess. Checked against PostgreSQL's own Describe on a corpus of 165 queries: 276 of 276 result columns and 91 of 91 parameter types agree ([checker.md](checker.md)).
- **Compile-time checking** (`sql.compiletime`): `const OK: i32 = comptime sqlc.check_all(List[embed("migrations/001.sql")], List[embed("queries/users.sql")])` runs the checker while the program is compiled and fails the build with the problems.
- **At compile time**, with Eider 0.9: `import users = comptime sqlc.typed_module(migrations, queries)` (`sql.compiletime`) makes the same typed module while the program is compiled, with no generated file to commit. See the doc comment of `typed_module` for the imports the file needs.
- **`eider-sql gen`** writes the typed module (records for rows, a function per query with typed parameters, `Option[T]` for nullable ones), the way sqlc does; `check` also says when a generated module is stale.
- **Migrations** (`sql.migrate`, `sql.migration`): forward-only, from a directory or embedded strings, ordered by version, recorded in `eider_migrations` with a checksum, run under `pg_advisory_lock` (replicas starting together take turns), each in its own transaction with its history row, edited or missing or out-of-order migrations refused before anything runs, `plan` (dry run) and `status`.
- **Transactions and N+1** (`sql.tx`, `sql.load`): `tx.run`, isolation levels, `tx.retry` on serialization failures and deadlocks, the pool; `load_many` runs one `= ANY($1)` query for a list of keys, in chunks.
- **A typed builder for dynamic SQL** (`sql.build`): select/where/order/limit/offset, batch insert, update, delete; every value a bound parameter, every identifier validated and quoted, sort columns from an allowed list, optionally checked against the schema.

## Limits

PostgreSQL only; the subset in [checker.md](checker.md) (no CTEs, subqueries, set operations or window functions yet: they are `unsupported`, so write those queries with `postgres.typed` by hand); `gen` refuses column types `postgres.typed` cannot decode (interval, inet, time, ...: cast to text); the checker trusts literals (`'x'` into an integer column is not rejected); nullability of expressions is inferred conservatively.
