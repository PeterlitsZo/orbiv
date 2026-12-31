English | [简体中文](./docs/index.zh_CN.md) | [繁體中文](./docs/index.zh_TW.md) | [日本語](./docs/index.ja_JP.md) | [한국어](./docs/index.ko_KR.md) | [Español](./docs/index.es_ES.md) | [Français](./docs/index.fr_FR.md) | [Deutsch](./docs/index.de_DE.md) | [Português](./docs/index.pt_BR.md)

# Orbiv

Orbiv is a flexible, async Rust migration framework for managing databases—or
any other stateful system.

## Features

- **Backend-agnostic**: Decouples migration logic (`Migration<H>` with any custom handler `H`) from
  migration history storage (`MigratorSource`).
- **Validated history & failure safeguards**: Validates consecutive versions and names against persisted history before
  running; records failed migrations and halts further operations until resolved.
- **Stepped apply & rollback**: Apply or revert all pending migrations (`MigratorSteps::All`) or a specific
  number of steps (`MigratorSteps::Number(n)`).
- **Multi-component isolation**: Partition migration history by component name so multiple services can safely
  share the same storage backend.
- **Ergonomic macro**: `#[orbiv::migration(...)]` generates metadata methods and `async_trait` support
  automatically.

## Crates

- `orbiv`: Core crate providing migration traits, `Migrator`, and the `#[orbiv::migration]` macro.
- `orbiv-migrator-source-sqlx`: SQL-based source powered by `sqlx` (enable the `postgres`, `mysql`, or `sqlite`
  feature for your database).
- `orbiv-migrator-source-rusqlite`: Lightweight SQLite source using `rusqlite` with no SQLx or async runtime
  dependency (optional `bundled` feature).
- `orbiv-migrator-source-redis`: Redis-based source powered by the `redis` crate.

## Tutorial

### 1. Add dependencies

Use `cargo` to add dependencies to your project (enable `postgres`, `mysql`, or
`sqlite` on `orbiv-migrator-source-sqlx` according to your database):

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. Define a handler

Define a handler to access the database (or any other target system):

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. Define a migration

Define a migration with its metadata and apply/rollback logic:

```rust,ignore
use orbiv::{Migration, Migrator, MigratorSteps, OrbivError, OrbivResult};

struct MigrationV001;

#[orbiv::migration(
    version = 1,
    name = "add foobar",
    description = "Adds a 'foobar' table.",
)]
impl Migration<PostgresHandler> for MigrationV001 {
    async fn up(&self, handler: &PostgresHandler) -> OrbivResult<()> {
        sqlx::query("CREATE TABLE foobar (id SERIAL PRIMARY KEY, value TEXT)")
            .execute(&handler.pool)
            .await
            .map_err(|e| OrbivError::internal("failed to create foobar table").source(e))?;
        Ok(())
    }

    async fn down(&self, handler: &PostgresHandler) -> OrbivResult<()> {
        sqlx::query("DROP TABLE foobar")
            .execute(&handler.pool)
            .await
            .map_err(|e| OrbivError::internal("failed to drop foobar table").source(e))?;
        Ok(())
    }
}
```

Versions start at `1` and increase by one. Keep versions and names stable after
applying migrations. `description` defaults to `""`; omitting `down` returns an
`Unimplemented` error. The macro supplies the metadata methods and `async_trait`,
so neither needs to be written separately.

### 4. Create a source and run migrations

Create a source to store migration history and list the migrations in order:

````rust,ignore
use orbiv_migrator_source_sqlx::{OrbivMigratorSourceSqlx, OrbivMigratorSourceSqlxOptions};

// You can use this command to run a PostgreSQL server locally:
//
// ```bash
// docker run --name some-postgres -p 5432:5432 -e POSTGRES_PASSWORD=mysecretpassword -d postgres
// ```
let pool = sqlx::Pool::connect("postgres://postgres:mysecretpassword@localhost:5432/postgres").await?;
let handler = PostgresHandler { pool: pool.clone() };

// Build the migrator source and migrations.
let source = OrbivMigratorSourceSqlx::new(
    "default",
    OrbivMigratorSourceSqlxOptions { pool: pool.clone() },
).unwrap();
let migrations: Vec<Box<dyn Migration<PostgresHandler>>> =
    vec![Box::new(MigrationV001)];
````

Build the `Migrator`, inspect the current version, and apply or revert migrations:

```rust,ignore
let migrator = Migrator::builder()
    .handler(handler.clone())
    .source(source.clone())
    .migrations(migrations)
    .build()
    .unwrap();

// No migrations have been applied yet. This also prepares the migrator source;
// callers do not need to call MigratorSource::install themselves.
assert_eq!(migrator.current_version().await.unwrap(), 0);

// Apply all pending migrations.
migrator.up(MigratorSteps::All).await.unwrap();
assert_eq!(migrator.current_version().await.unwrap(), 1);

// Revert the latest migration.
migrator.down(MigratorSteps::Number(1)).await.unwrap();
assert_eq!(migrator.current_version().await.unwrap(), 0);
```

## Custom sources

If the built-in SQLx, rusqlite, or Redis sources do not fit your stack, implement
the `MigratorSource` trait (`component`, `install`, `list_records`, `add_record`,
`remove_record`) to persist migration history in any backend.

## License

Dual-licensed under MIT or Apache-2.0.

