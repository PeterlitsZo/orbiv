# Orbiv

Orbiv は、データベースやその他のステートフルなシステムを管理するための、柔軟な非同期 Rust マイグレーションフレームワークです。

## 特徴

- **バックエンド非依存**: マイグレーション処理（任意のハンドラー `H` を使う `Migration<H>`）と、履歴
  ストレージ（`MigratorSource`）を分離しています。
- **履歴検証と失敗時の安全機構**: 実行前にローカルのマイグレーションと保存済み履歴のバージョンおよび名前の一致を
  検証します。失敗したマイグレーションは記録され、解消されるまで以降の操作を停止
  します。
- **ステップ単位の適用とロールバック**: すべての未適用マイグレーションを一括実行（`MigratorSteps::All`）したり、指定した
  ステップ数だけ適用・ロールバック（`MigratorSteps::Number(n)`）したりできます。
- **コンポーネント単位の分離**: コンポーネント名で履歴を分離できるため、複数のサービスで同じストレージを安全に
  共有できます。
- **簡潔な属性マクロ**: `#[orbiv::migration(...)]` がメタデータ用メソッドと `async_trait` を自動生成し、
  ボイラープレートを削減します。

## クレート一覧

- `orbiv`: コアマイグレーションロジック、`Migrator`、`#[orbiv::migration]` マクロを提供するコアクレート。
- `orbiv-migrator-source-sqlx`: `sqlx` ベースの SQL 履歴ソース（使用するデータベースに応じて `postgres`、`mysql`、
  `sqlite` フィーチャーを有効化）。
- `orbiv-migrator-source-rusqlite`: `rusqlite` を使った軽量な SQLite 履歴ソース。SQLx や非同期ランタイムに依存しま
  せん（必要に応じて `bundled` フィーチャーを利用可能）。
- `orbiv-migrator-source-redis`: `redis` クレートを使った Redis ベースの履歴ソース。

## チュートリアル

### 1. 依存関係を追加する

`cargo` でプロジェクトに依存関係を追加します（使用するデータベースに合わせて
`orbiv-migrator-source-sqlx` の `postgres`、`mysql`、`sqlite` のいずれかの
フィーチャーを有効にしてください）。

```bash
cargo add orbiv
cargo add orbiv-migrator-source-sqlx --features postgres
```

### 2. ハンドラーを定義する

データベース（またはその他の対象システム）へアクセスするためのハンドラーを定義します。

```rust
#[derive(Clone)]
struct PostgresHandler {
    pub pool: sqlx::Pool<sqlx::Postgres>,
}
```

### 3. マイグレーションを定義する

`#[orbiv::migration(...)]` マクロでメタデータと適用・ロールバック処理を定義します。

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

バージョンは `1` から始まり、1 ずつ増加します。適用済みのマイグレーションのバー
ジョンと名前は変更しないでください。`description` の既定値は `""` で、`down` を
省略すると `Unimplemented` エラーを返します。マクロがメタデータ用メソッドと
`async_trait` を補うため、別途記述する必要はありません。

### 4. ソースを作成してマイグレーションを実行する

マイグレーション履歴を保存するソースを作成し、マイグレーションを順番に並べます。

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

`Migrator` を構築し、現在のバージョンを確認して適用またはロールバックします。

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

## カスタムソースの実装

組み込みの SQLx、rusqlite、Redis 以外のストレージを使いたい場合は、
`MigratorSource` トレイト（`component`、`install`、`list_records`、`add_record`、
`remove_record`）を実装することで任意のバックエンドに履歴を保存できます。

## ライセンス

MIT または Apache-2.0 のデュアルライセンスで提供されています。
