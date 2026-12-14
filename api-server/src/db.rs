use std::{
    collections::HashMap,
    fmt::Write,
    sync::{OnceLock, RwLock},
};

static PG_SQL_CACHE: OnceLock<RwLock<HashMap<String, &'static str>>> = OnceLock::new();

/// Converts `?` placeholders (outside single-quoted SQL string literals)
/// into PostgreSQL positional `$1, $2, $3, ...` parameters and caches the
/// translated SQL template as `&'static str`.
pub fn pg_sql(sql: &str) -> &'static str {
    let cache = PG_SQL_CACHE.get_or_init(|| RwLock::new(HashMap::with_capacity(512)));
    if let Ok(guard) = cache.read() {
        if let Some(&cached) = guard.get(sql) {
            return cached;
        }
    }

    let converted = convert_placeholders(sql);
    let mut guard = cache.write().expect("pg_sql cache poisoned");
    if let Some(&cached) = guard.get(sql) {
        return cached;
    }
    let leaked: &'static str = Box::leak(converted.into_boxed_str());
    guard.insert(sql.to_string(), leaked);
    leaked
}

fn convert_placeholders(sql: &str) -> String {
    let mut out = String::with_capacity(sql.len() + 32);
    let mut idx = 1usize;
    let mut in_single_quote = false;
    let mut chars = sql.chars().peekable();

    while let Some(ch) = chars.next() {
        if ch == '\'' {
            out.push(ch);
            if in_single_quote && chars.peek() == Some(&'\'') {
                if let Some(escaped) = chars.next() {
                    out.push(escaped);
                }
            } else {
                in_single_quote = !in_single_quote;
            }
        } else if ch == '?' && !in_single_quote {
            let _ = write!(out, "${}", idx);
            idx += 1;
        } else {
            out.push(ch);
        }
    }
    out
}

pub fn query<'q, DB>(
    sql: &str,
) -> sqlx::query::Query<'q, DB, <DB as sqlx::Database>::Arguments<'q>>
where
    DB: sqlx::Database,
{
    let s: &'q str = pg_sql(sql);
    sqlx::query(s)
}

pub fn query_scalar<'q, DB, O>(
    sql: &str,
) -> sqlx::query::QueryScalar<'q, DB, O, <DB as sqlx::Database>::Arguments<'q>>
where
    DB: sqlx::Database,
    (O,): for<'r> sqlx::FromRow<'r, DB::Row>,
{
    let s: &'q str = pg_sql(sql);
    sqlx::query_scalar(s)
}

pub fn query_as<'q, DB, O>(
    sql: &str,
) -> sqlx::query::QueryAs<'q, DB, O, <DB as sqlx::Database>::Arguments<'q>>
where
    DB: sqlx::Database,
    O: for<'r> sqlx::FromRow<'r, DB::Row>,
{
    let s: &'q str = pg_sql(sql);
    sqlx::query_as(s)
}

#[cfg(test)]
mod tests {
    use super::{convert_placeholders, pg_sql};

    #[test]
    fn converts_unquoted_question_marks_only() {
        let s = "INSERT INTO t (a, b, url) VALUES (?, '/dispatch?view=draft', ?)";
        assert_eq!(
            convert_placeholders(s),
            "INSERT INTO t (a, b, url) VALUES ($1, '/dispatch?view=draft', $2)"
        );
    }

    #[test]
    fn handles_escaped_single_quotes_and_caches_static_slice() {
        let s = "SELECT * FROM notes WHERE body = 'It''s ok?' AND id = ? AND status = ?";
        assert_eq!(
            convert_placeholders(s),
            "SELECT * FROM notes WHERE body = 'It''s ok?' AND id = $1 AND status = $2"
        );
        let p1 = pg_sql(s);
        let p2 = pg_sql(s);
        assert_eq!(p1.as_ptr(), p2.as_ptr());
    }
}
