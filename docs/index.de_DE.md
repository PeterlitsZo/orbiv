# Orbiv

Orbiv ist ein flexibles, asynchrones Rust-Migrationsframework zur Verwaltung von
Datenbanken oder beliebigen anderen zustandsbehafteten Systemen.

## Funktionen

- **Backend-unabhängig**: Trennt die Migrationslogik (`Migration<H>` mit einem beliebigen Handler `H`) von
  der Speicherung des Migrationsverlaufs (`MigratorSource`).
- **Verlaufsvalidierung und Ausfallsicherheit**: Prüft vor der Ausführung, ob lokale Migrationen und gespeicherter Verlauf in
  Version und Namen übereinstimmen; fehlgeschlagene Migrationen werden protokolliert
  und blockieren weitere Schritte bis zur Behebung.
- **Schrittweises Anwenden und Zurücksetzen**: Wende alle ausstehenden Migrationen an (`MigratorSteps::All`) oder führe eine
  bestimmte Anzahl Schritte vor- oder rückwärts aus (`MigratorSteps::Number(n)`).
- **Komponenten-Isolation**: Trennt den Migrationsverlauf nach Komponentennamen, sodass mehrere Dienste sicher
  dasselbe Speicher-Backend teilen können.
- **Ergonomisches Makro**: `#[orbiv::migration(...)]` erzeugt Metadaten-Methoden und `async_trait`-Support
  automatisch.

## Crates

- `orbiv`: Kern-Crate mit den Migrations-Traits, `Migrator` und dem Makro `#[orbiv::migration]`.
- `orbiv-migrator-source-sqlx`: SQL-Quelle auf Basis von `sqlx` (aktiviere das Feature `postgres`, `mysql` oder
  `sqlite` passend zur Datenbank).
- `orbiv-migrator-source-rusqlite`: Leichtgewichtige SQLite-Quelle mit `rusqlite`, ohne SQLx- oder Async-Runtime-
  Abhängigkeit (optionales Feature `bundled`).
- `orbiv-migrator-source-redis`: Redis-basierte Quelle mit dem `redis`-Crate.

## Tutorial

### 1. Abhängigkeiten hinzufügen

Füge die Abhängigkeiten mit `cargo` hinzu (aktiviere `postgres`, `mysql` oder
`sqlite` für `orbiv-migrator-source-sqlx` passend zu deiner Datenbank):

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. Einen Handler definieren

Definiere einen Handler für den Zugriff auf die Datenbank (oder ein anderes System):

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. Eine Migration definieren

Definiere eine Migration mit ihren Metadaten sowie der Anwenden- und Rollback-Logik:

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

Versionen beginnen bei `1` und steigen jeweils um eins. Halte Versionen und Namen
nach dem Anwenden stabil. `description` ist standardmäßig `""`; ohne `down` wird
ein `Unimplemented`-Fehler zurückgegeben. Das Makro liefert die Metadaten-Methoden
und `async_trait` automatisch mit.

### 4. Quelle erstellen und Migrationen ausführen

Erstelle eine Quelle für den Migrationsverlauf und liste die Migrationen in Reihenfolge auf:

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

Erstelle den `Migrator`, frage die aktuelle Version ab und wende Migrationen an oder setze sie zurück:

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

## Eigene Quellen

Wenn die mitgelieferten Quellen (SQLx, rusqlite oder Redis) nicht passen, kannst
du den Trait `MigratorSource` (`component`, `install`, `list_records`,
`add_record`, `remove_record`) implementieren, um den Verlauf in einem beliebigen
Backend zu speichern.

## Lizenz

Doppelt lizenziert unter MIT oder Apache-2.0.
