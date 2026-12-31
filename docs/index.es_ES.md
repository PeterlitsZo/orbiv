# Orbiv

Orbiv es un framework asíncrono y flexible de migraciones en Rust para gestionar
bases de datos o cualquier otro sistema con estado.

## Características

- **Independiente del backend**: Desacopla la lógica de migración (`Migration<H>` con cualquier manejador `H`) del
  almacenamiento del historial (`MigratorSource`).
- **Validación de historial y protección ante fallos**: Valida versiones y nombres frente al historial persistido antes de ejecutar;
  registra las migraciones fallidas y detiene operaciones posteriores hasta que se
  resuelvan.
- **Aplicación y reversión por pasos**: Aplica o revierte todas las migraciones pendientes (`MigratorSteps::All`) o un
  número concreto de pasos (`MigratorSteps::Number(n)`).
- **Aislamiento por componente**: Separa el historial por nombre de componente para que varios servicios compartan
  el mismo backend de almacenamiento sin conflictos.
- **Macro ergonómica**: `#[orbiv::migration(...)]` genera automáticamente los métodos de metadatos y el
  soporte de `async_trait`.

## Crates

- `orbiv`: Crate principal con los traits de migración, `Migrator` y la macro `#[orbiv::migration]`.
- `orbiv-migrator-source-sqlx`: Fuente SQL basada en `sqlx` (habilita la característica `postgres`, `mysql` o
  `sqlite` según tu base de datos).
- `orbiv-migrator-source-rusqlite`: Fuente ligera de SQLite con `rusqlite`, sin dependencias de SQLx ni de un runtime
  asíncrono (característica opcional `bundled`).
- `orbiv-migrator-source-redis`: Fuente basada en Redis mediante el crate `redis`.

## Tutorial

### 1. Añadir dependencias

Usa `cargo` para añadir las dependencias a tu proyecto (habilita `postgres`,
`mysql` o `sqlite` en `orbiv-migrator-source-sqlx` según tu base de datos):

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. Definir un manejador

Define un manejador para acceder a la base de datos (o a cualquier otro sistema):

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. Definir una migración

Define una migración con sus metadatos y su lógica de aplicación y reversión:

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

Las versiones empiezan en `1` y aumentan de uno en uno. Mantén estables las
versiones y los nombres una vez aplicadas las migraciones. `description` tiene
`""` como valor predeterminado; omitir `down` devuelve un error `Unimplemented`.
La macro añade los métodos de metadatos y `async_trait`, por lo que no hace falta
escribirlos aparte.

### 4. Crear una fuente y ejecutar migraciones

Crea una fuente para almacenar el historial de migraciones y ordena las migraciones:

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

Construye el `Migrator`, consulta la versión actual y aplica o revierte migraciones:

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

## Fuentes personalizadas

Si las fuentes integradas (SQLx, rusqlite o Redis) no se ajustan a tu entorno,
implementa el trait `MigratorSource` (`component`, `install`, `list_records`,
`add_record`, `remove_record`) para guardar el historial en cualquier backend.

## Licencia

Con licencia dual bajo MIT o Apache-2.0.
