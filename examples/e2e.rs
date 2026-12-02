// Copyright (c) 2024 Vladimir Krinitsyn (DBinvent.com)
//! [e2e] An application of marg for the end-to-end test (e2e/run.sh): its configuration read as
//! any application reads it - the command line, the environment, a config file - and said back,
//! one `name=value` a line, for the test to compare. A refusal: its message, exit code 1.
fn main() {
    let c = match marg::ArgConfig::from_args2("marg-e2e", env!("CARGO_PKG_VERSION")) {
        Ok(c) => c,
        Err(e) => {
            eprintln!("{e}");
            std::process::exit(1);
        }
    };
    println!("db_url={}", c.db_url());
    println!("db_name={}", c.db_name().unwrap_or_default());
    println!("table={}", c.table);
    println!("uuid={}", c.uuid);
    println!("uuid_gen={}", c.uuid_gen);
    println!("token_cmd={}", c.token.cmd);
    println!("token_min={}", c.token.min);
    println!("token_value={}", c.token.value.clone().unwrap_or_default());
    println!("key={}", c.pk.as_ref().map(|k| k.file.clone()).unwrap_or_default());
    println!("secret={}", c.secret.clone().unwrap_or_default());
    println!("secret_in_env={}", std::env::var_os("SECRET").is_some());
    println!("verbose={}", c.verbose.is_set());
    println!("quiet={}", c.quiet.is_set());
    println!("help={}", c.help.is_set());
    let mut keys: Vec<_> = c.cfg.iter().collect();
    keys.sort();
    for (k, v) in keys {
        println!("cfg.{k}={v}");
    }
}
