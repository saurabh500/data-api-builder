use std::{env, net::SocketAddr, sync::Arc};

use axum::{
    Json, Router,
    extract::{Path, Query, State},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
};
use base64::{Engine, engine::general_purpose::STANDARD};
use mssql_rs::{AuthMethod, Config, Pool, TdsManager};
use serde::{Deserialize, Serialize};
use tokio::{net::TcpListener, signal};

const DEFAULT_LIMIT: i64 = 100;
const MAX_LIMIT: i64 = 1000;

#[derive(Clone)]
struct AppState {
    pool: Pool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct DatabaseConfig {
    pub host: String,
    pub port: u16,
    pub database: String,
    pub user: String,
    pub password: String,
    pub pool_size: usize,
}

impl DatabaseConfig {
    pub fn from_env() -> Result<Self, String> {
        let pool_size = parse_env("MSSQL_POOL_SIZE", 100)?;
        if pool_size == 0 {
            return Err("MSSQL_POOL_SIZE must be greater than zero".into());
        }

        Ok(Self {
            host: env_or("MSSQL_HOST", "127.0.0.1"),
            port: parse_env("MSSQL_PORT", 14330)?,
            database: env_or("MSSQL_DATABASE", "DabBench"),
            user: env_or("MSSQL_USER", "sa"),
            password: required_env("MSSQL_PASSWORD")?,
            pool_size,
        })
    }
}

fn env_or(name: &str, default: &str) -> String {
    env::var(name).unwrap_or_else(|_| default.to_owned())
}

fn required_env(name: &str) -> Result<String, String> {
    env::var(name).map_err(|_| format!("{name} is required"))
}

fn parse_env<T>(name: &str, default: T) -> Result<T, String>
where
    T: std::str::FromStr + ToString,
    T::Err: std::fmt::Display,
{
    env::var(name)
        .unwrap_or_else(|_| default.to_string())
        .parse()
        .map_err(|error| format!("{name} is invalid: {error}"))
}

fn parse_env_string<T>(name: &str, value: &str) -> Result<T, String>
where
    T: std::str::FromStr,
    T::Err: std::fmt::Display,
{
    value
        .parse()
        .map_err(|error| format!("{name} is invalid: {error}"))
}

#[derive(Debug, Deserialize, Serialize, PartialEq)]
struct Author {
    id: i32,
    name: String,
    birthdate: String,
}

#[derive(Debug, Serialize, PartialEq)]
struct RestEnvelope<T> {
    value: T,
    #[serde(skip_serializing_if = "Option::is_none", rename = "nextLink")]
    next_link: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "PascalCase")]
struct PaginationToken {
    entity_name: &'static str,
    field_name: &'static str,
    field_value: i32,
    direction: i32,
}

#[derive(Debug, Deserialize)]
struct ListParams {
    #[serde(rename = "$first")]
    first: Option<i64>,
}

#[derive(Debug)]
struct AppError {
    status: StatusCode,
    message: String,
}

impl AppError {
    fn database(error: impl std::fmt::Display) -> Self {
        Self {
            status: StatusCode::INTERNAL_SERVER_ERROR,
            message: error.to_string(),
        }
    }
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        tracing::error!(message = %self.message);
        (
            self.status,
            Json(serde_json::json!({
                "error": {
                    "code": self.status.as_u16(),
                    "message": self.message
                }
            })),
        )
            .into_response()
    }
}

async fn health(State(state): State<Arc<AppState>>) -> Result<StatusCode, AppError> {
    let mut connection = state.pool.get().await.map_err(AppError::database)?;
    connection
        .simple_query("SELECT 1")
        .await
        .map_err(AppError::database)?;
    Ok(StatusCode::NO_CONTENT)
}

async fn author_by_id(
    State(state): State<Arc<AppState>>,
    Path(id): Path<i32>,
) -> Result<Json<RestEnvelope<Vec<Author>>>, AppError> {
    let mut connection = state.pool.get().await.map_err(AppError::database)?;
    let query = "SELECT id, name, birthdate FROM dbo.authors WHERE id = @P1";
    let result = connection
        .query(query, &[&id])
        .await
        .map_err(AppError::database)?;
    let authors = result
        .into_first_result()
        .into_iter()
        .map(author_from_row)
        .collect();
    Ok(Json(RestEnvelope {
        value: authors,
        next_link: None,
    }))
}

async fn authors(
    State(state): State<Arc<AppState>>,
    Query(params): Query<ListParams>,
    headers: HeaderMap,
) -> Result<Json<RestEnvelope<Vec<Author>>>, AppError> {
    let limit = params.first.unwrap_or(DEFAULT_LIMIT).clamp(1, MAX_LIMIT);
    let mut connection = state.pool.get().await.map_err(AppError::database)?;
    let query = "SELECT TOP (@P1) id, name, birthdate FROM dbo.authors ORDER BY id";
    let result = connection
        .query(query, &[&limit])
        .await
        .map_err(AppError::database)?;
    let authors: Vec<Author> = result
        .into_first_result()
        .into_iter()
        .map(author_from_row)
        .collect();
    let next_link = if authors.len() as i64 == limit {
        let last_id = authors.last().map(|author| author.id);
        last_id.map(|id| next_link(&headers, limit, id))
    } else {
        None
    };
    Ok(Json(RestEnvelope {
        value: authors,
        next_link,
    }))
}

fn next_link(headers: &HeaderMap, limit: i64, last_id: i32) -> String {
    let token = PaginationToken {
        entity_name: "Author",
        field_name: "id",
        field_value: last_id,
        direction: 0,
    };
    let encoded = serde_json::to_vec(&[token]).expect("pagination token serializes");
    let cursor = STANDARD.encode(encoded);
    let host = headers
        .get("host")
        .and_then(|value| value.to_str().ok())
        .unwrap_or("127.0.0.1:5001");
    format!("http://{host}/api/Author?$first={limit}&$after={cursor}")
}

fn author_from_row(row: mssql_rs::Row) -> Author {
    Author {
        id: row.get("id").expect("id is a non-null int"),
        name: row
            .get::<&str, _>("name")
            .expect("name is a non-null varchar")
            .to_owned(),
        birthdate: row
            .get::<&str, _>("birthdate")
            .expect("birthdate is a non-null varchar")
            .to_owned(),
    }
}

fn database_config(config: &DatabaseConfig) -> Config {
    let mut driver = Config::new();
    driver
        .host(&config.host)
        .port(config.port)
        .database(&config.database)
        .authentication(AuthMethod::sql_server(&config.user, &config.password))
        .application_name("dab-rust-spike")
        .trust_cert();
    driver
}

fn build_router(pool: Pool) -> Router {
    let state = Arc::new(AppState { pool });
    Router::new()
        .route("/health", get(health))
        .route("/api/Author/id/{id}", get(author_by_id))
        .route("/api/Author", get(authors))
        .with_state(state)
}

pub async fn run() -> Result<(), String> {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()),
        )
        .init();

    let config = DatabaseConfig::from_env()?;
    let pool = TdsManager::create_pool(database_config(&config), config.pool_size)
        .map_err(|error| format!("failed to build SQL pool: {error}"))?;
    let address = SocketAddr::from(([127, 0, 0, 1], listen_port()?));
    let listener = TcpListener::bind(address)
        .await
        .map_err(|error| format!("failed to bind {address}: {error}"))?;
    tracing::info!(%address, pool_size = config.pool_size, "Rust spike listening");

    axum::serve(listener, build_router(pool))
        .with_graceful_shutdown(shutdown_signal())
        .await
        .map_err(|error| format!("server failed: {error}"))
}

fn listen_port() -> Result<u16, String> {
    parse_env_string(
        "SPIKE_PORT",
        &env::var("SPIKE_PORT").unwrap_or_else(|_| "5001".into()),
    )
}

async fn shutdown_signal() {
    let interrupt = async {
        signal::ctrl_c()
            .await
            .expect("failed to install Ctrl-C handler");
    };

    #[cfg(unix)]
    let terminate = async {
        signal::unix::signal(signal::unix::SignalKind::terminate())
            .expect("failed to install SIGTERM handler")
            .recv()
            .await;
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        () = interrupt => {}
        () = terminate => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::body::Body;
    use axum::http::Request;
    use http_body_util::BodyExt;
    use tower::ServiceExt;

    #[test]
    fn limit_stays_within_query_contract() {
        assert_eq!((-5_i64).clamp(1, MAX_LIMIT), 1);
        assert_eq!(5000_i64.clamp(1, MAX_LIMIT), MAX_LIMIT);
    }

    #[tokio::test]
    async fn unknown_route_is_not_a_successful_response() {
        let router = Router::new().route("/", get(|| async { StatusCode::NO_CONTENT }));
        let response = router
            .oneshot(
                Request::builder()
                    .uri("/not-a-route")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::NOT_FOUND);
        assert!(
            response
                .into_body()
                .collect()
                .await
                .unwrap()
                .to_bytes()
                .is_empty()
        );
    }
}
