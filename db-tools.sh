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
  *) echo "usage: db-tools.sh backup|restore FILE"; exit 1 ;;
esac
