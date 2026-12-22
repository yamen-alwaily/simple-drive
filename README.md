# Simple Drive

API-only Ruby on Rails object storage service providing a single HTTP interface over pluggable storage backends (`local`, `database`, `s3`, `ftp`).

## Architecture

Requests flow through a thin controller and service layer into a storage adapter instantiated via the Factory/Adapter pattern:

```text
V1::BlobsController (Bearer auth via Authenticatable)
  ├── Blobs::StoreService    -> Blob (PostgreSQL metadata) + Storage::Factory.build(backend).store
  └── Blobs::RetrieveService -> Blob (lookup backend)       + Storage::Factory.build(blob.storage_backend).retrieve
                                                                ├── Storage::LocalAdapter
                                                                ├── Storage::DatabaseAdapter (BlobContent / blob_contents)
                                                                ├── Storage::S3Adapter + Storage::S3::Signer (Net::HTTP + SigV4)
                                                                └── Storage::FtpAdapter (Net::FTP)
```

Key design decisions:

- **Zero S3 SDKs:** `Storage::S3Adapter` uses Ruby stdlib `Net::HTTP` only. `Storage::S3::Signer` implements AWS Signature Version 4 (`AWS4-HMAC-SHA256`) manually using `OpenSSL::HMAC`, `Digest::SHA256`, and RFC 3986 path/query encoding (path-style addressing for MinIO, AWS S3, DigitalOcean Spaces, and Linode Object Storage). Non-default ports (e.g., `:9000`) are included in the signed `Host` header; default ports (`:80`, `:443`) are omitted.
- **No ActiveStorage:** ActiveStorage is disabled in `config/application.rb` and omitted from the application code.
- **Strict Table Separation:** `blobs` stores only metadata (`id`, `size`, `storage_backend`, `created_at`, `updated_at`). Binary payloads for the `database` backend live in the separate `blob_contents` table (`blob_id`, `data` `bytea`, timestamps) with no foreign key coupling so `Storage::DatabaseAdapter` operates independently of metadata.
- **Per-Blob Backend Tracking:** `blobs.storage_backend` records where each object was stored. Retrievals dispatch to that backend, so changing `STORAGE_BACKEND` only affects new writes.
- **Traversal & Encoding Safety:** Physical filenames/keys for `local`, `s3`, and `ftp` are derived with `Digest::SHA256.hexdigest(id)`, preventing path traversal (`../../etc/passwd`) and URI dot-segment collapsing while preserving arbitrary logical IDs (including `/` and file extensions via wildcard routing with `format: false`). All binary I/O enforces `ASCII-8BIT` (`Encoding::BINARY`).
- **Atomic Writes & Conflict Safety:** `Blobs::StoreService` validates strict Base64 (`Base64.strict_decode64`), inserts the `Blob` metadata row inside an ActiveRecord transaction before calling `adapter.store`, and returns `409 Conflict` on duplicate IDs without overwriting existing storage objects. Backend failures roll back the metadata transaction.
- **Constant-Time Auth:** Every endpoint requires `Authorization: Bearer <token>`. Tokens are hashed with SHA-256 and compared via `ActiveSupport::SecurityUtils.secure_compare` to keep comparisons constant-time regardless of input length.

## Requirements

- Ruby 3.4+ (see `.ruby-version`)
- Bundler
- PostgreSQL 16
- Docker & Docker Compose (for local PostgreSQL, MinIO, and FTP services)

## Quick Start

1. Start local infrastructure (`postgres`, `minio` + `minio-init`, and `ftp`):

   ```sh
   docker compose up -d
   ```

   `docker-compose.yml` starts:
   - PostgreSQL 16 on `127.0.0.1:5432` (`postgres` / `postgres`)
   - MinIO (Chainguard image) on `127.0.0.1:9000` (API) and `127.0.0.1:9001` (console) (`minioadmin` / `minioadmin`), with bucket `simple-drive` created automatically by `minio-init`
   - Alpine vsftpd server on `127.0.0.1:21` with passive ports `21000-21010` (`ftpuser` / `ftppass`, home `/ftp/ftpuser`)

2. Install dependencies and configure environment:

   ```sh
   cp .env.example .env
   bundle install
   bin/rails db:prepare
   ```

3. Start the API server:

   ```sh
   bin/rails server -p 3000
   ```

## Environment Variables

| Variable | Default | Description |
| --- | --- | --- |
| `API_BEARER_TOKEN` | `dev-secret-token` (non-prod only) | Required Bearer token for all requests. |
| `STORAGE_BACKEND` | `local` | Active write backend: `local`, `database`, `s3`, or `ftp`. |
| `DB_HOST` | `127.0.0.1` | PostgreSQL host. |
| `DB_PORT` | `5432` | PostgreSQL port. |
| `DB_USERNAME` | `postgres` | PostgreSQL user. |
| `DB_PASSWORD` | `postgres` | PostgreSQL password. |
| `DB_NAME` | `simple_drive_development` | PostgreSQL database name. |
| `TEST_DB_NAME` | `simple_drive_test` | PostgreSQL database name for RSpec. |
| `LOCAL_STORAGE_PATH` | `storage/local_blobs` | Directory for `local` backend files (created automatically). |
| `S3_ENDPOINT` | — | Base S3 endpoint URL (e.g., `http://127.0.0.1:9000`). |
| `S3_BUCKET` | — | Target bucket name. |
| `S3_REGION` | `us-east-1` | Signing region for SigV4. |
| `S3_ACCESS_KEY` | — | S3 access key ID. |
| `S3_SECRET_KEY` | — | S3 secret access key. |
| `FTP_HOST` | — | FTP server host. |
| `FTP_PORT` | `21` | FTP server port. |
| `FTP_USER` | — | FTP login username. |
| `FTP_PASSWORD` | `""` | FTP login password. |
| `FTP_BASE_DIR` | `/blobs` | Remote directory for stored blobs (`blobs` relative to home for the Compose `alpine-ftp-server`). |

## API Usage

### Store a Blob (`POST /v1/blobs`)

```sh
curl -i -X POST http://127.0.0.1:3000/v1/blobs \
  -H "Authorization: Bearer dev-secret-token" \
  -H "Content-Type: application/json" \
  -d '{"id":"docs/2026/report.pdf","data":"SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh"}'
```

Response (`201 Created`):

```json
{
  "id": "docs/2026/report.pdf",
  "data": "SGVsbG8gU2ltcGxlIFN0b3JhZ2UgV29ybGQh",
  "size": "27",
  "created_at": "2026-12-22T08:48:31Z"
}
```

`size` is the decoded raw byte length serialized as a string, and `created_at` is UTC ISO-8601.

### Retrieve a Blob (`GET /v1/blobs/*id`)

```sh
curl -i http://127.0.0.1:3000/v1/blobs/docs/2026/report.pdf \
  -H "Authorization: Bearer dev-secret-token"
```

Response (`200 OK`): same JSON representation as `POST /v1/blobs`.

### Error Responses

| Status | Condition |
| --- | --- |
| `401 Unauthorized` | Missing, non-Bearer, or invalid token. |
| `404 Not Found` | Blob metadata or backing object not found. |
| `409 Conflict` | `id` already exists. |
| `422 Unprocessable Entity` | Missing/invalid `id`, malformed JSON, or invalid strict Base64 `data`. |
| `502 Bad Gateway` | Storage backend configuration or transport failure. |

### Switching Backends

Set `STORAGE_BACKEND` before starting the server (or per invocation):

```sh
# Local filesystem
STORAGE_BACKEND=local LOCAL_STORAGE_PATH=/tmp/simple_drive_storage bin/rails server -p 3000

# PostgreSQL separate table (blob_contents)
STORAGE_BACKEND=database bin/rails server -p 3000

# S3-compatible / MinIO (manual SigV4 over Net::HTTP)
STORAGE_BACKEND=s3 \
  S3_ENDPOINT=http://127.0.0.1:9000 \
  S3_BUCKET=simple-drive \
  S3_REGION=us-east-1 \
  S3_ACCESS_KEY=minioadmin \
  S3_SECRET_KEY=minioadmin \
  bin/rails server -p 3000

# FTP
STORAGE_BACKEND=ftp \
  FTP_HOST=127.0.0.1 \
  FTP_PORT=21 \
  FTP_USER=ftpuser \
  FTP_PASSWORD=ftppass \
  FTP_BASE_DIR=blobs \
  bin/rails server -p 3000
```

## Running Tests

Ensure PostgreSQL is running, prepare the test database if needed, and run RSpec:

```sh
RAILS_ENV=test bin/rails db:prepare
bundle exec rspec
```

The test suite covers model validations, `Storage::Factory`, all four adapters (`LocalAdapter`, `DatabaseAdapter`, `S3Adapter`, `FtpAdapter`), deterministic AWS SigV4 signing vectors (`Storage::S3::Signer`), and request/integration specs for authentication, wildcard routing, strict Base64 validation, duplicate handling, and cross-backend retrieval.
