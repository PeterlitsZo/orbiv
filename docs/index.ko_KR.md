# Orbiv

Orbiv는 데이터베이스나 그 밖의 상태 기반 시스템을 관리하기 위한 유연한 비동기 Rust 마이그레이션 프레임워크입니다.

## 주요 기능

- **백엔드 독립성**: 마이그레이션 로직(임의의 핸들러 `H`를 사용하는 `Migration<H>`)과 이력 저장소
  (`MigratorSource`)를 분리합니다.
- **이력 검증 및 실패 보호**: 실행 전 로컬 마이그레이션과 저장된 이력의 버전 및 이름이 일치하는지 검증합니다.
  실패한 마이그레이션은 기록되며, 해결될 때까지 이후 작업을 중단합니다.
- **단계별 적용 및 롤백**: 대기 중인 모든 마이그레이션을 한 번에 실행(`MigratorSteps::All`)하거나 지정한
  단계 수만큼 적용 및 롤백(`MigratorSteps::Number(n)`)할 수 있습니다.
- **다중 컴포넌트 격리**: 컴포넌트 이름으로 이력을 분리하여 여러 서비스가 동일한 저장소를 안전하게 공유할
  수 있습니다.
- **간결한 속성 매크로**: `#[orbiv::migration(...)]` 매크로가 메타데이터 메서드와 `async_trait`를 자동으로
  생성해 보일러플레이트를 줄여 줍니다.

## 크레이트 구성

- `orbiv`: 핵심 마이그레이션 트레이트, `Migrator`, `#[orbiv::migration]` 매크로를 제공하는 코어 크레이트.
- `orbiv-migrator-source-sqlx`: `sqlx` 기반 SQL 이력 소스(데이터베이스에 맞게 `postgres`, `mysql`, `sqlite`
  피처를 활성화).
- `orbiv-migrator-source-rusqlite`: `rusqlite` 기반의 경량 SQLite 이력 소스로 SQLx나 비동기 런타임에 의존하지 않습니다
  (선택적으로 `bundled` 피처 지원).
- `orbiv-migrator-source-redis`: `redis` 크레이트를 사용하는 Redis 기반 이력 소스.

## 튜토리얼

### 1. 의존성 추가

`cargo`로 프로젝트에 의존성을 추가합니다(사용하는 데이터베이스에 맞춰
`orbiv-migrator-source-sqlx`에서 `postgres`, `mysql`, `sqlite` 중 하나를
활성화하세요).

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. 핸들러 정의

데이터베이스(또는 다른 대상 시스템)에 접근하기 위한 핸들러를 정의합니다.

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. 마이그레이션 정의

`#[orbiv::migration(...)]` 매크로로 메타데이터와 적용/롤백 로직을 정의합니다.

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

버전은 `1`부터 시작하여 1씩 증가합니다. 이미 적용된 마이그레이션의 버전과 이름은
변경하지 마세요. `description`의 기본값은 `""`이며, `down`을 생략하면
`Unimplemented` 오류를 반환합니다. 매크로가 메타데이터 메서드와 `async_trait`를
자동으로 제공하므로 따로 작성할 필요가 없습니다.

### 4. 소스 생성 및 마이그레이션 실행

마이그레이션 이력을 저장할 소스를 만들고 마이그레이션을 순서대로 나열합니다.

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

`Migrator`를 구성하고 현재 버전을 확인한 뒤 마이그레이션을 적용하거나 롤백합니다.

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

## 커스텀 소스 구현

기본 제공되는 SQLx, rusqlite, Redis 외의 저장소를 사용하려면 `MigratorSource`
트레이트(`component`, `install`, `list_records`, `add_record`, `remove_record`)를
구현하여 원하는 백엔드에 이력을 저장할 수 있습니다.

## 라이선스

MIT 또는 Apache-2.0 듀얼 라이선스로 배포됩니다.
