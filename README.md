# eider-sql

**Write plain SQL, have it checked against your schema without a database, and call it as typed [Eider](https://github.com/eider-lang/eider-lang) functions.**

[Guide](docs/sql.md) · [What the checker reads](docs/checker.md) · [Design](docs/design.md) · [eider-postgres](https://github.com/eider-lang/eider-postgres) (the client it uses)

> [!WARNING]
> **Alpha.** The API and the generated code change with Eider's minor versions. It is for PostgreSQL only, and the checker does not
> know subqueries, CTEs, `UNION` or window functions yet: it reports them as `unsupported`, and you write those queries by hand with
> `postgres.typed`.

- **Mistakes found before you run.** A wrong table, column or type is an error with its file, line and column, often with a suggestion.
- **No database needed to check.** The schema is read from your migrations, so checking works on a laptop and in CI.
- **Typed results.** Each query becomes a function with typed parameters and a record for its rows. A column that can be `NULL` is an
  `Option`.
- **No guesses.** What the checker can't analyze is refused, not assumed. Its types agree with PostgreSQL's own on
  [a corpus of 165 queries](docs/checker.md#against-the-server).
- **Migrations included.** They run forward only, one at a time across replicas, and an edited or missing migration is refused.
- **SQL built at run time, safely.** The builder binds every value as a parameter, and checks and quotes every name.

There is no ORM: you write SQL, and the generated code is ordinary Eider that you can read.

## Get started

Build the `eider-sql` program and put it on your `PATH`:

```sh
git clone https://github.com/eider-lang/eider-sql.git && cd eider-sql
eider fetch
eider build bin/main.ei -o eider-sql
```

The generated code uses eider-postgres, so add that to your own package. Add eider-sql too if you use its modules, such as the builder
or the checks at compile time:

```sh
eider add postgres --git https://github.com/eider-lang/eider-postgres.git --version 0.14.0
eider add sql --git https://github.com/eider-lang/eider-sql.git --version 0.14.0
```

Each is granted `clock`, `fs`, `io` and `net`.

## Examples

### From SQL to a typed function

A package `myapp` has a migration and a query file:

```sql
-- migrations/001_users.sql
CREATE TABLE users (
    id    bigint PRIMARY KEY,
    email text NOT NULL,
    name  text
);
```

```sql
-- queries/users.sql
-- name: GetUser :one
SELECT id, email, name FROM users WHERE id = :id;
```

`eider-sql gen` checks the query and writes `gen/users.ei`, which you commit. The program calls it:

```rust
import postgres
import postgres.client
import std.time
import myapp.gen.users

fn main() uses net, io, clock, fs {
    let dl = time.after_ms(5000)
    let cfg = postgres.parse_url("postgres://eider:secret@127.0.0.1/eiderdb").unwrap()
    let mut c = client.connect(cfg, dl).unwrap()
    match users.get_user(inout c, 42, dl) {
        Ok(u) => print("{u.id} {u.email}")       // id: i64, email: String, name: Option[String]
        Err(e) => print(postgres.error_text(e))
    }
    c.close()
}
```

With a typing mistake in the query, `eider-sql check` fails:

```text
queries/users.sql:3:12: column "emial" does not exist; did you mean "email"? (in GetUser)
```

### Without a generated file

The compiler can run the checker and make the same module. A query that doesn't fit the schema then fails the build. This program
prints the SQL and needs no database:

```rust
import postgres
import postgres.client
import postgres.typed
import std.serialization
import std.time
import sql.compiletime as sqlc
import users = comptime sqlc.typed_module(
    List[embed("migrations/001_users.sql")],
    List[embed("queries/users.sql")])

fn main() uses io {
    print(users.GET_USER_SQL)    // SELECT id, email, name FROM users WHERE id = $1
}
```

### A query built at run time

```rust
import postgres
import sql.build

fn main() uses io {
    let columns = build.names(List["id", "email"])
    let q = build.select(String.from("users"), columns.copy())
        .where_eq(String.from("name"), postgres.Text(String.from("x' OR '1'='1")))
        .order_by_allowed(String.from("email"), build.Desc, columns)
        .limit(10)
        .build()
    match q {
        Ok(b) => print("{b.sql}\n{b.params}")
        Err(e) => print(e.msg)
    }
}
```

```text
SELECT "id", "email" FROM "users" WHERE "name" = $1 ORDER BY "email" DESC LIMIT $2
[Text("x' OR '1'='1"), Int(10)]
```

## The program

| Command | What it does |
|---|---|
| `eider-sql check` | Checks migrations and queries, and says when a generated module is out of date. No database. |
| `eider-sql gen` | Writes the typed modules. |
| `eider-sql schema` | Prints the schema the migrations build. |
| `eider-sql migrate --url postgres://...` | Applies the pending migrations. `--dry-run` only says what it would apply. |
| `eider-sql status --url postgres://...` | Lists migrations as applied, pending or changed. |

The library also has [transactions with retries](docs/sql.md#transactions-load_many-builder) (`sql.tx`) and loading for many keys in one
query (`sql.load`). The [guide](docs/sql.md) covers query files and [everything that is in it](docs/sql.md#what-is-in-it).

## Limits

- PostgreSQL only, and [a subset of its SQL](docs/checker.md#what-it-refuses-as-unsupported).
- `gen` refuses column types that `postgres.typed` can't decode (`interval`, `inet`, `time` and others). Cast them to text.
- The checker trusts literals: `'x'` into an integer column is not rejected.
- Whether an expression can be `NULL` is inferred conservatively.

## Development

```sh
sh scripts/build.sh     # fetch the dependencies, check every module
sh scripts/test.sh      # the tests; those with a server need podman, and are skipped without it
```

[docs/development.md](docs/development.md) has the details.

## License

Copyright 2026 klxdev. Licensed under the [Apache License, Version 2.0](LICENSE).
