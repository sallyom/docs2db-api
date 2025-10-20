#!/bin/bash
set -e

echo "=== Llama Stack Wrapper Starting ==="

# Start monitoring for venv creation in the background
# This will enable system-site-packages so psycopg2 from system Python is visible
(
    echo "[$(date)] Background monitor: Waiting for venv..."
    while [ ! -f "/.venv/pyvenv.cfg" ]; do
        sleep 0.05
    done

    echo "[$(date)] Background monitor: Venv config found! Enabling system-site-packages..."
    # Enable system-site-packages in the venv config
    sed -i 's/include-system-site-packages = false/include-system-site-packages = true/' /.venv/pyvenv.cfg || true

    # Verify psycopg2 is now accessible
    if /.venv/bin/python -c "import psycopg2" 2>/dev/null; then
        echo "[$(date)] Background monitor: psycopg2 is accessible from system packages!"
    else
        echo "[$(date)] Background monitor: Trying direct install as fallback..."
        /.venv/bin/pip install --no-cache-dir psycopg2-binary > /tmp/psycopg2-install.log 2>&1
        echo "[$(date)] Background monitor: psycopg2-binary installed"
    fi
) &
MONITOR_PID=$!

# Start llama-stack
echo "[$(date)] Starting llama-stack entrypoint..."
/usr/bin/entrypoint.sh "$@"
