# Orbiv

Orbiv 是一個靈活的非同步 Rust 遷移框架，可用於管理資料庫或其他任意有狀態系統的遷移。

## 特性

- **後端無關**: 將遷移邏輯（使用任意自訂處理器 `H` 的 `Migration<H>`）與遷移歷史儲存
  （`MigratorSource`）解耦。
- **歷史驗證與失敗保護**: 執行前驗證本地遷移與持久化歷史的版本號和名稱是否一致；一旦某次遷移失敗，會記錄
  失敗原因並阻止後續操作，直到問題解決。
- **分步套用與回滾**: 支援一次性執行全部待處理遷移（`MigratorSteps::All`），或按指定步數套用與回滾
  （`MigratorSteps::Number(n)`）。
- **多元件隔離**: 透過元件名稱隔離遷移記錄，讓多個服務能安全共享同一個儲存後端。
- **簡潔的屬性巨集**: `#[orbiv::migration(...)]` 自動產生中繼資料方法並附加 `async_trait` 支援，減少
  樣板程式碼。

## Crate 一覽

- `orbiv`: 核心 crate，提供遷移 trait、`Migrator` 與 `#[orbiv::migration]` 巨集。
- `orbiv-migrator-source-sqlx`: 基於 `sqlx` 的 SQL 遷移記錄源（依需求啟用 `postgres`、`mysql` 或 `sqlite`
  feature）。
- `orbiv-migrator-source-rusqlite`: 基於 `rusqlite` 的輕量級 SQLite 遷移記錄源，不依賴 SQLx 或非同步執行階段（可選
  啟用 `bundled` feature）。
- `orbiv-migrator-source-redis`: 基於 `redis` crate 的 Redis 遷移記錄源。

## 快速開始

### 1. 新增依賴

使用 `cargo` 將依賴新增至專案中（依據你使用的資料庫，為
`orbiv-migrator-source-sqlx` 啟用 `postgres`、`mysql` 或 `sqlite` feature）：

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. 定義處理器

定義一個用於在遷移中存取資料庫（或其他目標系統）的處理器：

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. 定義遷移

使用 `#[orbiv::migration(...)]` 巨集定義遷移的中繼資料以及升級/回滾邏輯：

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

版本號從 `1` 開始並依 `1` 遞增。遷移套用後請保持版本號與名稱穩定不變。
`description` 預設為 `""`；省略 `down` 時預設回傳 `Unimplemented` 錯誤。此屬性
巨集會自動產生中繼資料方法並附加 `async_trait`，無需手動撰寫。

### 4. 建立遷移源並執行遷移

建立一個用於儲存遷移歷史的源，並依順序註冊遷移列表：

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

建構 `Migrator`，查詢目前版本，並依需求套用或回滾遷移：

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

## 自訂遷移記錄源

如果內建的 SQLx、rusqlite 或 Redis 源不符合你的場景，可以實作 `MigratorSource`
trait（`component`、`install`、`list_records`、`add_record`、`remove_record`），
將遷移歷史持久化至任意儲存後端。

## 授權條款

本專案採用 MIT 或 Apache-2.0 雙重授權。
