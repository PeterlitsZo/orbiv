# Orbiv

Orbiv est un framework de migration asynchrone et flexible en Rust pour gérer
vos bases de données ou tout autre système à état.

## Fonctionnalités

- **Indépendant du backend**: Découple la logique de migration (`Migration<H>` avec n’importe quel gestionnaire
  `H`) du stockage de l’historique (`MigratorSource`).
- **Validation de l’historique et sécurité**: Vérifie la cohérence des versions et des noms avec l’historique persisté avant
  exécution ; enregistre les échecs et bloque les opérations suivantes jusqu’à
  résolution.
- **Application et retour arrière par étapes**: Appliquez ou annulez toutes les migrations en attente (`MigratorSteps::All`) ou un
  nombre précis d’étapes (`MigratorSteps::Number(n)`).
- **Isolation par composant**: Sépare l’historique par nom de composant afin que plusieurs services partagent le
  même stockage sans conflit.
- **Macro ergonomique**: `#[orbiv::migration(...)]` génère automatiquement les méthodes de métadonnées et
  le support d’`async_trait`.

## Crates

- `orbiv`: Crate principal fournissant les traits de migration, `Migrator` et la macro `#[orbiv::migration]`.
- `orbiv-migrator-source-sqlx`: Source SQL basée sur `sqlx` (activez la fonctionnalité `postgres`, `mysql` ou
  `sqlite` selon votre base de données).
- `orbiv-migrator-source-rusqlite`: Source SQLite légère avec `rusqlite`, sans dépendance à SQLx ni à un runtime
  asynchrone (fonctionnalité optionnelle `bundled`).
- `orbiv-migrator-source-redis`: Source basée sur Redis utilisant le crate `redis`.

## Tutoriel

### 1. Ajouter les dépendances

Ajoutez les dépendances avec `cargo` (activez `postgres`, `mysql` ou `sqlite` sur
`orbiv-migrator-source-sqlx` selon votre base de données) :

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. Définir un gestionnaire

Définissez un gestionnaire pour accéder à la base de données (ou à un autre système) :

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. Définir une migration

Définissez une migration avec ses métadonnées et sa logique d’application et de retour arrière :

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

Les versions commencent à `1` et s’incrémentent de un en un. Conservez les
versions et les noms inchangés après application. `description` vaut `""` par
défaut ; omettre `down` renvoie une erreur `Unimplemented`. La macro fournit les
méthodes de métadonnées et `async_trait`, inutile de les écrire séparément.

### 4. Créer une source et exécuter les migrations

Créez une source pour stocker l’historique des migrations et listez les migrations dans l’ordre :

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

Construisez le `Migrator`, vérifiez la version actuelle et appliquez ou annulez les migrations :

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

## Sources personnalisées

Si les sources intégrées (SQLx, rusqlite ou Redis) ne correspondent pas à votre
besoin, implémentez le trait `MigratorSource` (`component`, `install`,
`list_records`, `add_record`, `remove_record`) pour stocker l’historique sur
n’importe quel backend.

## Licence

Sous double licence MIT ou Apache-2.0.
