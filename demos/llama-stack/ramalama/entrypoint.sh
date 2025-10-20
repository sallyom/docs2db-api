#!/bin/bash
# PostgreSQL entrypoint script that starts the database and loads the RAG data

set -euxo pipefail

# Use environment variables with defaults
DB_HOST=${DB_HOST:-127.0.0.1}
DB_PORT=${DB_PORT:-5432}
DB_USER=${DB_USER:-postgres}
DB_PASSWORD=${DB_PASSWORD:-postgres}

echo "🔍 Checking for required variables..."
required_vars=("DB_HOST" "DB_PORT" "DB_USER" "DB_PASSWORD")
for var in "${required_vars[@]}"; do
    if [ -z "${!var}" ]; then
        echo "🚨 Error: ${var} environment variable is not set"
        exit 1
    fi
done

# Initialize PostgreSQL if data directory is empty
if [ ! -s "/var/lib/postgresql/data/PG_VERSION" ]; then
    echo "🔧 Initializing PostgreSQL database..."
    chown -R postgres:postgres /var/lib/postgresql/data
    chmod 700 /var/lib/postgresql/data
    gosu postgres initdb -D /var/lib/postgresql/data --auth-local=trust --auth-host=md5

    # Configure PostgreSQL
    echo "host all all 0.0.0.0/0 md5" >> /var/lib/postgresql/data/pg_hba.conf
    echo "listen_addresses = '*'" >> /var/lib/postgresql/data/postgresql.conf
    echo "port = ${DB_PORT}" >> /var/lib/postgresql/data/postgresql.conf
fi

# Start PostgreSQL in the background
echo "🚀 Starting PostgreSQL..."
gosu postgres pg_ctl -D /var/lib/postgresql/data -l /var/lib/postgresql/data/postgresql.log start

# Wait for PostgreSQL to be ready
echo "⏳ Waiting for PostgreSQL to start..."
until gosu postgres pg_isready -h ${DB_HOST} -p ${DB_PORT}; do
    echo "PostgreSQL is unavailable - sleeping"
    sleep 1
done
echo "✅ PostgreSQL is ready"

# Set password for the user
echo "🔧 Setting up database user and authentication..."
gosu postgres psql -c "ALTER USER ${DB_USER} WITH PASSWORD '${DB_PASSWORD}';"

echo "🚚 Deploying RAG database: ragdb"

RAG_DATABASE_FILENAME="ragdb.dump"

echo "🔐 Setting postgres password..."
export PGPASSWORD="${DB_PASSWORD}"

# Get PostgreSQL server version
echo "📊 Checking PostgreSQL server version..."
pg_version=$(gosu postgres psql \
    --host="${DB_HOST}" \
    --port="${DB_PORT}" \
    --username="${DB_USER}" \
    --dbname="postgres" \
    --tuples-only \
    --command="SELECT version();" |
    tr -d ' ')
echo "PostgreSQL server version: ${pg_version}"

# List all databases
echo "📋 Listing all databases..."
databases=$(gosu postgres psql \
    --host="${DB_HOST}" \
    --port="${DB_PORT}" \
    --username="${DB_USER}" \
    --dbname="postgres" \
    --tuples-only \
    --command="SELECT datname FROM pg_database WHERE datistemplate = false;")

# Check if the database already exists
DATABASE_EXISTS=$(echo "${databases}" | grep -q "ragdb" && echo "1" || echo "0")

# Database does not exist, so let's load it
if [[ "${DATABASE_EXISTS}" = "0" ]]; then
    echo "🚀 Restoring the database from ${RAG_DATABASE_FILENAME}..."
    gosu postgres psql \
        --host="${DB_HOST}" \
        --port="${DB_PORT}" \
        --username="${DB_USER}" \
        --dbname="postgres" \
        --command="\set AUTOCOMMIT on" \
        --command="CREATE DATABASE ragdb;"

    # Check if the dump file is text format or binary format
    if head -1 "/tmp/${RAG_DATABASE_FILENAME}" | grep -q "^--"; then
        echo "📄 Text format dump detected, using psql..."
        gosu postgres psql \
            --host="${DB_HOST}" \
            --port="${DB_PORT}" \
            --username="${DB_USER}" \
            --dbname="ragdb" \
            < "/tmp/${RAG_DATABASE_FILENAME}"
    else
        echo "🔧 Binary format dump detected, using pg_restore..."
        gosu postgres pg_restore -vvv \
            --host="${DB_HOST}" \
            --port="${DB_PORT}" \
            --username="${DB_USER}" \
            --dbname="ragdb" \
            "/tmp/${RAG_DATABASE_FILENAME}"
    fi
else
    echo "🛑 Database 'ragdb' already exists, skipping restore."
fi

echo "🎉 Database setup completed at $(date)"

# Function to handle shutdown gracefully
shutdown() {
    echo "🛑 Shutting down PostgreSQL..."
    gosu postgres pg_ctl -D /var/lib/postgresql/data stop -m fast
    exit 0
}

# Trap SIGTERM and SIGINT to shutdown gracefully
trap shutdown SIGTERM SIGINT

echo "✅ PostgreSQL is running and ready to accept connections"
echo "📊 Database server is listening on ${DB_HOST}:${DB_PORT}"

# Keep the container running by following the PostgreSQL log
tail -f /var/lib/postgresql/data/postgresql.log
