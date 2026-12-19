#!/bin/sh
# Runs inside the database container. Saves / restores the Immich database to / from the HDD (/backups).
set -e
U="${POSTGRES_USER:-postgres}"
D="${POSTGRES_DB:-immich}"
case "$1" in
  backup)
    ts=$(date +%Y%m%d-%H%M%S)
    if [ -n "$2" ]; then f="/backups/photosorter-db-$ts-$2.sql.gz.old"; else f="/backups/photosorter-db-$ts.sql.gz"; fi
    pg_dump --clean --if-exists --username="$U" "$D" | gzip > "$f.tmp"
    mv "$f.tmp" "$f"
    # keep the newest 5 of our own backups (Immich's daily ones are managed by Immich)
    ls -1t /backups/photosorter-db-*.sql.gz 2>/dev/null | tail -n +6 | xargs -r rm -f
    echo "Saved $(basename "$f")"
    ;;
  restore)
    [ -f "/backups/$2" ] || { echo "Backup not found: $2"; exit 1; }
    gunzip -c "/backups/$2" \
      | sed "s/SELECT pg_catalog.set_config('search_path', '', false);/SELECT pg_catalog.set_config('search_path', 'public, pg_catalog', true);/g" \
      | psql --dbname="$D" --username="$U" --single-transaction --set ON_ERROR_STOP=on -q >/dev/null
    echo "Restored $2"
    ;;
  apikey)
    # Makes a fresh API key for the first admin account so Photo Sorter can start Immich's jobs by itself.
    # Replaces the previous "Photo Sorter" key each time, and prints only the key (or NOADMIN before the first account exists).
    q() { psql --username="$U" --dbname="$D" -tAq -v ON_ERROR_STOP=1 -c "$1"; }
    uid=$(q "select id from \"user\" where \"isAdmin\" and \"deletedAt\" is null order by \"createdAt\" limit 1")
    [ -n "$uid" ] || { echo NOADMIN; exit 0; }
    k=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
    # Newer Immich stores the key's SHA-256 as bytes, older versions as base64 text
    if [ "$(q "select data_type from information_schema.columns where table_name='api_key' and column_name='key'")" = "bytea" ]; then
      h="sha256(convert_to('$k','UTF8'))"
    else
      h="encode(sha256(convert_to('$k','UTF8')),'base64')"
    fi
    q "delete from api_key where name='Photo Sorter'; insert into api_key (name, key, \"userId\", permissions) values ('Photo Sorter', $h, '$uid', '{all}')" >/dev/null
    echo "$k"
    ;;
  *) echo "usage: db-tools.sh backup|restore FILE|apikey"; exit 1 ;;
esac
