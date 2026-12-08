#!/usr/bin/env bash
# Real mongodump/mongorestore round-trip against a disposable MongoDB 8.0 container.
# This test never connects to the production host or its MongoDB URI.
set -Eeuo pipefail

command -v docker >/dev/null 2>&1 || { echo "Docker is required for this isolated test." >&2; exit 1; }
tmp="$(mktemp -d)"
container="genieacs-mongo-archive-test-$$"
cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT

mkdir -p "$tmp/backup"
cat > "$tmp/backup/mongo-tools.yml" <<'YAML'
uri: "mongodb://127.0.0.1:27017/?directConnection=true"
YAML
chmod 600 "$tmp/backup/mongo-tools.yml"

echo "[1/7] Start disposable MongoDB 8.0 container"
docker run -d --name "$container" -p 127.0.0.1::27017 -v "$tmp/backup:/backup" mongo:8.0 --bind_ip_all >/dev/null

port=""
for _ in $(seq 1 60); do
  port="$(docker port "$container" 27017/tcp 2>/dev/null | awk -F: 'NR==1 {print $NF}')"
  if [[ -n "$port" ]] && docker exec "$container" mongosh --quiet --eval 'db.adminCommand({ping:1}).ok' 2>/dev/null | grep -qx '1'; then
    break
  fi
  sleep 2
done
[[ -n "$port" ]] || { echo "MongoDB container did not become ready." >&2; docker logs "$container"; exit 1; }

echo "[2/7] Verify Database Tools exist inside the isolated container"
docker exec "$container" mongodump --version
docker exec "$container" mongorestore --version

echo "[3/7] Seed disposable source database with known documents"
docker exec "$container" mongosh --quiet --eval '
const d = db.getSiblingDB("archive_source");
d.devices.insertMany([
  {_id:"device-001", serial:"ACS-001", tags:["fiber","active"], metrics:{rx:-18.4}},
  {_id:"device-002", serial:"ACS-002", tags:["wireless"], metrics:{rx:-21.7}}
]);
d.settings.insertOne({_id:"singleton", version:7, nested:{enabled:true}});
if (d.devices.countDocuments({}) !== 2 || d.settings.countDocuments({}) !== 1) quit(21);
'

echo "[4/7] Create gzip archive using mongodump --config (installer pattern)"
docker exec "$container" mongodump \
  --config=/backup/mongo-tools.yml \
  --db=archive_source \
  --archive=/backup/genieacs.archive.gz \
  --gzip --quiet
test -s "$tmp/backup/genieacs.archive.gz"
docker exec "$container" chmod 600 /backup/genieacs.archive.gz

echo "[5/7] Validate archive with mongorestore --dryRun"
docker exec "$container" mongorestore \
  --config=/backup/mongo-tools.yml \
  --archive=/backup/genieacs.archive.gz \
  --gzip --dryRun --quiet

echo "[6/7] Restore to a different disposable database without --drop"
docker exec "$container" mongosh --quiet --eval '
const d = db.getSiblingDB("archive_restored");
d.keep.insertOne({_id:"must-survive", note:"unrelated pre-existing data"});
'
docker exec "$container" mongorestore \
  --config=/backup/mongo-tools.yml \
  --archive=/backup/genieacs.archive.gz \
  --gzip \
  --nsFrom='archive_source.*' \
  --nsTo='archive_restored.*' \
  --quiet

echo "[7/7] Verify restored document content and unrelated data preservation"
docker exec "$container" mongosh --quiet --eval '
const d = db.getSiblingDB("archive_restored");
const a = d.devices.findOne({_id:"device-001"});
const b = d.devices.findOne({_id:"device-002"});
const s = d.settings.findOne({_id:"singleton"});
const k = d.keep.findOne({_id:"must-survive"});
if (d.devices.countDocuments({}) !== 2) quit(31);
if (!a || a.serial !== "ACS-001" || a.metrics.rx !== -18.4 || a.tags[1] !== "active") quit(32);
if (!b || b.serial !== "ACS-002" || b.metrics.rx !== -21.7) quit(33);
if (!s || s.version !== 7 || s.nested.enabled !== true) quit(34);
if (!k || k.note !== "unrelated pre-existing data") quit(35);
print("PASS: archive dump, dry-run validation, restore, document integrity, unrelated data preserved.");
'
