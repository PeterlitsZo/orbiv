# Orbiv

Orbiv é um framework assíncrono e flexível de migrações em Rust para gerenciar
bancos de dados ou qualquer outro sistema com estado.

## Recursos

- **Independente de backend**: Desacopla a lógica de migração (`Migration<H>` com qualquer handler `H`) do
  armazenamento do histórico (`MigratorSource`).
- **Validação de histórico e proteção contra falhas**: Valida versões e nomes em relação ao histórico persistido antes da execução;
  registra falhas e interrompe operações futuras até que o problema seja resolvido.
- **Aplicação e reversão por etapas**: Aplique ou reverta todas as migrações pendentes (`MigratorSteps::All`) ou um
  número específico de etapas (`MigratorSteps::Number(n)`).
- **Isolamento por componente**: Separa o histórico por nome de componente para que vários serviços compartilhem o
  mesmo backend de armazenamento com segurança.
- **Macro ergonômica**: `#[orbiv::migration(...)]` gera automaticamente os métodos de metadados e o
  suporte a `async_trait`.

## Crates

- `orbiv`: Crate principal com os traits de migração, `Migrator` e a macro `#[orbiv::migration]`.
- `orbiv-migrator-source-sqlx`: Fonte SQL baseada em `sqlx` (habilite a feature `postgres`, `mysql` ou `sqlite`
  conforme o banco de dados).
- `orbiv-migrator-source-rusqlite`: Fonte SQLite leve com `rusqlite`, sem dependência de SQLx ou runtime assíncrono
  (feature opcional `bundled`).
- `orbiv-migrator-source-redis`: Fonte baseada em Redis usando o crate `redis`.

## Tutorial

### 1. Adicionar dependências

Use `cargo` para adicionar as dependências ao projeto (habilite `postgres`,
`mysql` ou `sqlite` em `orbiv-migrator-source-sqlx` conforme o seu banco):

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. Definir um handler

Defina um handler para acessar o banco de dados (ou qualquer outro sistema):

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. Definir uma migração

Defina uma migração com seus metadados e a lógica de aplicação e reversão:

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

As versões começam em `1` e aumentam de um em um. Mantenha versões e nomes
estáveis após aplicar as migrações. `description` tem `""` como padrão; omitir
`down` retorna um erro `Unimplemented`. A macro fornece os métodos de metadados e
`async_trait`, dispensando escrevê-los separadamente.

### 4. Criar uma fonte e executar migrações

Crie uma fonte para armazenar o histórico de migrações e liste as migrações em ordem:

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

Construa o `Migrator`, consulte a versão atual e aplique ou reverta migrações:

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

## Fontes personalizadas

Se as fontes integradas (SQLx, rusqlite ou Redis) não atenderem ao seu caso,
implemente o trait `MigratorSource` (`component`, `install`, `list_records`,
`add_record`, `remove_record`) para persistir o histórico em qualquer backend.

## Licença

Licenciado duplamente sob MIT ou Apache-2.0.
