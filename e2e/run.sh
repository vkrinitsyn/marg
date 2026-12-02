#!/usr/bin/env bash
# Copyright (c) 2024 Vladimir Krinitsyn (DBinvent.com)
#
# marg end to end: an application of marg (examples/e2e.rs) and the marg binary, run as a user runs
# them - each a process with its own command line, environment and config file - and what they
# resolved compared. GitHub Actions runs it (.github/workflows/e2e.yml) once a database feature,
# with the binaries built for line coverage. By hand: `cargo build --bins --example e2e
# [--features ...]`, then E2E_FEATURES="postgres token key gen_secret" e2e/run.sh - the features
# the build has, which decide what is asserted.
#
# ## What is asserted
#
# P1 nothing given: the database's own local default (postgres, mysql) or none (sqlite, oracle),
#    $USER in it; the table public.<app>; a uuid made
# P2 a config file (--file): its db, config, uuid, ttl and any key of its own
# P3 the environment over the file; the command line over both, as --name value, --name=value
#    and by its form alone (a url, schema.table, a uuid)
# P4 $USER in a url is the user; the password variable (PGPASSWORD, MYSQL_PWD) fills :$PWD@
# P5 refusals, exit 1: a value flag without its value, a uuid that is none, a ttl that is no number
# P6 SECRET read, and taken out of the environment (kept with keep_env_secret); --secret wins
# P7 -V: the app's name and version; flags -v -q -h
# T1 token: the script's output is the password
# K1 key: a key file named by --key is taken, one that is no key refused
# G1 the marg binary: a secret generated (gen_secret) - 32 random bytes, base64, another each
#    run - or SECRET's parsed
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
APP="${MARG_E2E_APP:-$ROOT/target/debug/examples/e2e}"
MARG="${MARG_BIN:-$ROOT/target/debug/marg}"
F=" ${E2E_FEATURES:-postgres} "
has() { [[ "$F" == *" $1 "* ]]; }
WORK="${E2E_WORK:-$(mktemp -d /tmp/marg-e2e.XXXXXX)}"
mkdir -p "$WORK/empty"

PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "  ok   $*"; }
bad() { FAIL=$((FAIL + 1)); echo "  FAIL $*"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: expected [$2], got [$3]"; fi; }
# run <env...> -- <args...>: the app in an empty directory, a clean environment but for the
# variables given; its output to $OUT, its exit code to $RC
run() {
	local envs=()
	while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do envs+=("$1"); shift; done
	shift
	OUT="$(cd "$WORK/empty" && env -i PATH="$PATH" USER=e2euser "${envs[@]}" "$APP" "$@" 2>"$WORK/err")"; RC=$?
}
get() { sed -n "s/^$1=//p" <<< "$OUT" | head -1; }

DB=postgres; has sqlite && DB=sqlite; has mysql && DB=mysql; has oracle && DB=oracle; has postgres && DB=postgres
case "$DB" in
	postgres) SCHEME=postgresql://; PWDVAR=PGPASSWORD ;;
	mysql) SCHEME=mysql://; PWDVAR=MYSQL_PWD ;;
	oracle) SCHEME=oracle://; PWDVAR="" ;;
	sqlite) SCHEME=""; PWDVAR=PGPASSWORD ;;
esac
echo "== marg e2e: features [${F# }], database $DB, work in $WORK"
U1=11111111-1111-4111-8111-111111111111
U2=22222222-2222-4222-8222-222222222222
U3=33333333-3333-4333-8333-333333333333

# ── P1 defaults ─────────────────────────────────────────────────────────────
run --
check "P1 the app runs with nothing given" "0" "$RC"
case "$DB" in
	postgres) check "P1 postgres: the local default, as \$USER" "postgresql://e2euser:" "$(get db_url | cut -c1-21)" ;;
	mysql) check "P1 mysql: the local default, as \$USER" "mysql://e2euser@localhost/mysql" "$(get db_url | cut -d'?' -f1)" ;;
	*) check "P1 $DB: no local default" "" "$(get db_url)" ;;
esac
check "P1 the table: public.<app>" "public.e2e" "$(get table)"
check "P1 a uuid made" "true" "$(get uuid_gen)"

# ── P2 a config file ────────────────────────────────────────────────────────
if [ "$DB" = sqlite ]; then FDB="$WORK/file.db"; EDB="$WORK/env.db"; ADB="$WORK/arg.db"; touch "$FDB" "$EDB" "$ADB"
else FDB="${SCHEME}filehost/filedb"; EDB="${SCHEME}envhost/envdb"; ADB="${SCHEME}arghost/argdb"; fi
cat > "$WORK/app.conf" <<EOF
# the app's settings
db: $FDB
config: fs.ft
uuid: $U1
ttl= 15
custom: of the app
EOF
run -- --file "$WORK/app.conf"
check "P2 the file's db" "$FDB" "$(get db_url)"
check "P2 ...its config table" "fs.ft" "$(get table)"
check "P2 ...its uuid" "$U1" "$(get uuid)"
check "P2 ...its ttl" "15" "$(get token_min)"
check "P2 ...a key of the app's own" "of the app" "$(get cfg.custom)"

# ── P3 the environment, then the command line ───────────────────────────────
run "db=$EDB" "config=es.et" "uuid=$U2" -- --file "$WORK/app.conf"
check "P3 the environment over the file: db" "$EDB" "$(get db_url)"
check "P3 ...config" "es.et" "$(get table)"
check "P3 ...uuid" "$U2" "$(get uuid)"
check "P3 ...and the file's ttl still" "15" "$(get token_min)"
run "db=$EDB" "config=es.et" -- --file "$WORK/app.conf" --db "$ADB" --config=as.at --uuid "$U3" --ttl 30
check "P3 the command line over both: --db value" "$ADB" "$(get db_url)"
check "P3 ...--config=value" "as.at" "$(get table)"
check "P3 ...--uuid" "$U3" "$(get uuid)"
check "P3 ...--ttl" "30" "$(get token_min)"
run -- "$ADB" ps.pt "$U3"
check "P3 by its form alone: the url" "$ADB" "$(get db_url)"
check "P3 ...schema.table" "ps.pt" "$(get table)"
check "P3 ...the uuid" "$U3" "$(get uuid)"

# ── P4 $USER and the password ───────────────────────────────────────────────
if [ "$DB" != sqlite ]; then
	run USER=alice -- --db "${SCHEME}\$USER@h/d"
	check "P4 \$USER in a url is the user" "${SCHEME}alice@h/d" "$(get db_url)"
	if [ -n "$PWDVAR" ] && ! has token; then
		# the url's placeholder is $PWD (README: config.db_url() resolves it), whichever variable
		run "$PWDVAR=s3cret" -- --db "${SCHEME}u:\$PWD@h/d"
		check "P4 $PWDVAR fills the url's :\$PWD@" "${SCHEME}u:s3cret@h/d" "$(get db_url)"
	fi
	check "P4 the database's name from the url" "d" "$(get db_name)"
fi

# ── P5 refusals ─────────────────────────────────────────────────────────────
run -- --db
check "P5 --db without a value is refused" "1" "$RC"
grep -q 'needs a value' "$WORK/err" && ok "P5 ...saying so" || bad "P5 the refusal: $(cat "$WORK/err")"
run -- --uuid not-a-uuid
check "P5 a uuid that is none is refused" "1" "$RC"
run uuid=nope --
check "P5 ...from the environment too" "1" "$RC"
run -- --ttl soon
check "P5 a ttl that is no number is refused" "1" "$RC"

# ── P6 SECRET ───────────────────────────────────────────────────────────────
run SECRET=from-env --
check "P6 SECRET read" "from-env" "$(get secret)"
if has keep_env_secret; then check "P6 ...and kept in the environment (keep_env_secret)" "true" "$(get secret_in_env)"
else check "P6 ...and taken out of the environment" "false" "$(get secret_in_env)"; fi
run SECRET=from-env -- --secret from-arg
check "P6 --secret wins over SECRET" "from-arg" "$(get secret)"
run SECRET= --
check "P6 an empty SECRET is refused" "1" "$RC"

# ── P7 -V and flags ─────────────────────────────────────────────────────────
run -- -V
check "P7 -V says the app and its version" "marg-e2e $(sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/Cargo.toml" | head -1)" "$(head -1 <<< "$OUT")"
run -- -v --quiet --help=true
check "P7 -v --quiet --help=true" "true true true" "$(get verbose) $(get quiet) $(get help)"

# ── T1 token ────────────────────────────────────────────────────────────────
if has token; then
	run -- --db "${SCHEME:-postgresql://}u:\$PWD@h/d" --token "printf 'tok-%s' 123"
	check "T1 the token script's output is the password" "${SCHEME:-postgresql://}u:tok-123@h/d" "$(get db_url)"
	run -- --token "exit 3"
	check "T1 a token script that fails is refused" "1" "$RC"
fi

# ── K1 key ──────────────────────────────────────────────────────────────────
if has key; then
	openssl genrsa -out "$WORK/app.key" 2048 2>/dev/null
	run -- --key "$WORK/app.key"
	check "K1 a key file named by --key is taken" "$WORK/app.key" "$(get key)"
	echo "not a key" > "$WORK/bad.key"
	run -- --key "$WORK/bad.key"
	check "K1 a file that is no key is refused" "1" "$RC"
fi

# ── G1 the marg binary ──────────────────────────────────────────────────────
if [ -x "$MARG" ]; then
	g1="$(cd "$WORK/empty" && env -i PATH="$PATH" "$MARG" 2>/dev/null)"
	if has gen_secret; then
		g2="$(cd "$WORK/empty" && env -i PATH="$PATH" "$MARG" 2>/dev/null)"
		s1="$(sed -n 's/^Generated: \([^ ]*\) .*/\1/p' <<< "$g1")"
		check "G1 marg generates a secret of 32 bytes" "32" "$(printf '%s' "$s1" | base64 -d 2>/dev/null | wc -c | tr -d ' ')"
		[ -n "$s1" ] && [ "$s1" != "$(sed -n 's/^Generated: \([^ ]*\) .*/\1/p' <<< "$g2")" ] && ok "G1 ...another each run" || bad "G1 the same secret twice: $s1"
	fi
	o="$(cd "$WORK/empty" && env -i PATH="$PATH" SECRET=AQEBAQEBAQEBAQEBAQEBAQ== "$MARG" 2>/dev/null)"
	check "G1 marg parses SECRET: its bytes" "Parsed:    AQEBAQEBAQEBAQEBAQEBAQ== [16]" "$o"
	(cd "$WORK/empty" && env -i PATH="$PATH" SECRET='not base64!' "$MARG" >/dev/null 2>&1) && bad "G1 a SECRET that is no base64 was taken" || ok "G1 a SECRET that is no base64 is refused"
fi

echo "== e2e: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
