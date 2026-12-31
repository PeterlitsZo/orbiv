# Orbiv

Orbiv 是一个灵活的异步 Rust 迁移框架，可用于管理数据库或其他任意有状态系统的迁移。

## 特性

- **后端无关**: 将迁移逻辑（使用任意自定义处理器 `H` 的 `Migration<H>`）与迁移历史存储
  （`MigratorSource`）解耦。
- **历史校验与失败保护**: 执行前校验本地迁移与持久化历史的版本号和名称是否一致；一旦某次迁移失败，会记录
  失败原因并阻止后续操作，直到问题解决。
- **分步应用与回滚**: 支持一次性执行全部待处理迁移（`MigratorSteps::All`），或按指定步数应用与回滚
  （`MigratorSteps::Number(n)`）。
- **多组件隔离**: 通过组件名隔离迁移记录，允许多个服务安全共享同一个存储后端。
- **简洁的属性宏**: `#[orbiv::migration(...)]` 自动生成元数据方法并附加 `async_trait` 支持，减少样板
  代码。

## Crate 一览

- `orbiv`: 核心 crate，提供迁移 trait、`Migrator` 及 `#[orbiv::migration]` 宏。
- `orbiv-migrator-source-sqlx`: 基于 `sqlx` 的 SQL 迁移记录源（按需启用 `postgres`、`mysql` 或 `sqlite`
  feature）。
- `orbiv-migrator-source-rusqlite`: 基于 `rusqlite` 的轻量级 SQLite 迁移记录源，不依赖 SQLx 或异步运行时（可选启用
  `bundled` feature）。
- `orbiv-migrator-source-redis`: 基于 `redis` crate 的 Redis 迁移记录源。

## 快速开始

### 1. 添加依赖

使用 `cargo` 将依赖添加到项目中（根据你使用的数据库，为
`orbiv-migrator-source-sqlx` 启用 `postgres`、`mysql` 或 `sqlite` feature）：

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. 定义处理器

定义一个用于在迁移中访问数据库（或其他目标系统）的处理器：

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. 定义迁移

使用 `#[orbiv::migration(...)]` 宏定义迁移的元数据以及升级/回滚逻辑：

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

版本号从 `1` 开始并按 `1` 递增。迁移应用后请保持版本号与名称稳定不变。
`description` 默认为 `""`；省略 `down` 时默认返回 `Unimplemented` 错误。该属性宏
会自动生成元数据方法并附加 `async_trait`，无需手动编写。

### 4. 创建迁移源并执行迁移

创建一个用于存储迁移历史的源，并按顺序注册迁移列表：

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

构建 `Migrator`，查询当前版本，并按需应用或回滚迁移：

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

## 自定义迁移记录源

如果内置的 SQLx、rusqlite 或 Redis 源不符合你的场景，可以实现 `MigratorSource`
trait（`component`、`install`、`list_records`、`add_record`、`remove_record`），
将迁移历史持久化到任意存储后端。

## 许可证

本项目采用 MIT 或 Apache-2.0 双重许可证。
