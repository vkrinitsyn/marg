// Copyright (c) 2024 Vladimir Krinitsyn (DBinvent.com)
use std::fs::File;
/*
Set of features
*/
#[cfg(feature="postgres")]
const FEATURE_POSTGRES: bool = true;

#[cfg(not(feature="postgres"))]
const FEATURE_POSTGRES: bool = false;

#[cfg(feature="sqlite")]
const FEATURE_SQLITE: bool = true;

#[cfg(not(feature="sqlite"))]
const FEATURE_SQLITE: bool = false;

// [db] a database a binary, each with its feature (owner, 2026-11-17): sge's per database
#[cfg(feature="mysql")]
const FEATURE_MYSQL: bool = true;

#[cfg(not(feature="mysql"))]
const FEATURE_MYSQL: bool = false;

#[cfg(feature="oracle")]
const FEATURE_ORACLE: bool = true;

#[cfg(not(feature="oracle"))]
const FEATURE_ORACLE: bool = false;


pub enum SupportedDb {
    /// no db pattern configured
    Custom,
    /// postgres:
    Postgres,
    Sqlite,
    /// mysql: or mariadb:
    Mysql,
    /// oracle:
    Oracle,
}

pub(crate) fn featured() -> SupportedDb {
    if FEATURE_POSTGRES {
        return SupportedDb::Postgres;
    }
    if FEATURE_SQLITE {
        return SupportedDb::Sqlite;
    }
    if FEATURE_MYSQL {
        return SupportedDb::Mysql;
    }
    if FEATURE_ORACLE {
        return SupportedDb::Oracle;
    }
    SupportedDb::Custom
}

impl SupportedDb {
    pub(crate) fn is_valid_url(&self, url: &String) -> bool {
        match &self {
            // if no feature set any first param is a valid connection url
            SupportedDb::Custom => true,
            SupportedDb::Postgres => url.starts_with("postgresql://"),
            SupportedDb::Sqlite =>
                url.contains("Data Source") || File::open(url).is_ok(),
            SupportedDb::Mysql => url.starts_with("mysql://") || url.starts_with("mariadb://"),
            SupportedDb::Oracle => url.starts_with("oracle://"),
        }
    }

    pub(crate) fn default_url(&self, user: &str) -> String {
        match &self {
            SupportedDb::Postgres => {
                let url = SupportedDb::DEFAULT_PG_URL.to_string();
                if !user.is_empty() && url.contains("$USER") {
                    url.replace("$USER", user)
                } else {
                    url
                }
            },
            // the local server's socket, as $USER - its own system database, as postgres's
            SupportedDb::Mysql => SupportedDb::DEFAULT_MYSQL_URL.replace("$USER", user),
            // no local default: an Oracle database is named by its service, always given
            SupportedDb::Custom | SupportedDb::Sqlite | SupportedDb::Oracle => "".to_string()
        }
    }

    pub const DEFAULT_PG_URL: &'static str = "postgresql://$USER:$PGPASSWORD@localhost/postgres?host=/var/run/postgresql";
    pub const DEFAULT_MYSQL_URL: &'static str = "mysql://$USER@localhost/mysql?socket=/var/run/mysqld/mysqld.sock";

    /// the environment variable a database's password is read from: the one its own
    /// client reads (MySQL's MYSQL_PWD); Oracle's client reads none, its password comes
    /// with the URL or the secret; the others PGPASSWORD, as before
    pub(crate) fn env_pwd(&self) -> String {
        match &self {
            SupportedDb::Mysql => "MYSQL_PWD".into(),
            SupportedDb::Oracle => "".into(),
            SupportedDb::Postgres | SupportedDb::Sqlite | SupportedDb::Custom => "PGPASSWORD".into(),
        }
    }
}