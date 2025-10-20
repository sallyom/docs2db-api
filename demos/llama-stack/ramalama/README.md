# Llama Stack with PGVector RAG Demo

This demo shows how to run Llama Stack with PGVector as the vector database for RAG operations using Podman.

## Overview

This setup creates a Podman pod with four containers:
- **pgvector**: PostgreSQL with pgvector extension and pre-loaded ragdb database
- **ramalama-model**: Model server (serves Phi-4-mini-instruct)
- **llama-stack**: Main API server orchestrating all components
- **ui**: Streamlit web interface

## Prerequisites

1. **Podman** installed and running
2. **Database dump**: ragdb_dump.sql file with your vector database content
3. **PVC**: Persistent volume for model storage

## Quick Start

### 1. Build Container Images

Build the custom pgvector image with your database:
```bash
cd /path/to/demos/llama-stack/pgvector

# Build pgvector container
podman build -f Containerfile -t localhost/rag-pgvector:latest .

# Build llama-stack container (includes psycopg2 fix)
podman build -f Containerfile.llamastack -t localhost/llama-stack-pgvector:latest .
```

### 2. Create PVC for Model Storage

Create a persistent volume claim for caching downloaded models:
```bash
cat <<YAML | podman kube play -
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: ramalama-models-pvc
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 20Gi
YAML
```

### 3. Start the Pod

```bash
# Deploy using ConfigMap and Pod YAML
podman kube play --configmap ./configmap.yaml ./pod.yaml

# Check status
podman pod ps
podman ps --filter "pod=ls-rag-pgvector"
```

### 4. Monitor Startup

```bash
# Watch llama-stack logs
podman logs -f ls-rag-pgvector-llama-stack

# You should see:
# === Llama Stack Wrapper Starting ===
# [timestamp] Background monitor: psycopg2 is accessible from system packages!
# INFO ... Listening on ['::', '0.0.0.0']:8321
```

## Service Endpoints

Once running:
- **PostgreSQL**: `localhost:5432`
- **RamaLama Model Server**: `localhost:8080`
- **Llama Stack API**: `localhost:8321`
- **Streamlit UI**: `localhost:8501`

## Testing

```bash
# Test model server
curl http://localhost:8080/health

# List available models
curl http://localhost:8321/v1/models

# List vector databases
curl http://localhost:8321/v1/vector_dbs

# Access web UI
open http://localhost:8501
```

## Configuration

### Database Settings
- Database: `ragdb`
- User: `postgres`
- Password: `postgres`
- Port: `5432`

### Model Settings
- LLM: `unsloth/Phi-4-mini-instruct-GGUF/Phi-4-mini-instruct-Q4_K_M.gguf`
- Embedding Model: `all-MiniLM-L6-v2` (384 dimensions)

### Llama Stack Configuration

The stack is configured via `configmap.yaml` with:
- **Inference**: RamaLama provider
- **Vector Store**: PGVector
- **Tool Runtime**: RAG, web search (Tavily)
- **Agents**: Meta reference implementation

## Troubleshooting

### psycopg2 Import Error

If you see `ModuleNotFoundError: No module named 'psycopg2'` in llama-stack logs:

**Solution**: The `Containerfile.llamastack` includes a fix using `llamastack-wrapper.sh` that:
1. Installs psycopg2-binary in system Python
2. Enables system-site-packages in the venv
3. Verifies psycopg2 is accessible before server starts

Rebuild the llama-stack image:
```bash
podman build -f Containerfile.llamastack -t localhost/llama-stack-pgvector:latest .
```

### Container Keeps Restarting

Check logs for specific errors:
```bash
# Check each container
podman logs ls-rag-pgvector-pgvector
podman logs ls-rag-pgvector-llama-stack
podman logs ls-rag-pgvector-ramalama-model
podman logs ls-rag-pgvector-ui
```

### Database Not Loading

Ensure `ragdb_dump.sql` is in the build context and the path in `Containerfile` is correct.

## Stopping and Cleanup

```bash
# Stop the pod
podman kube down pod.yaml

# Remove images (optional)
podman rmi localhost/rag-pgvector:latest localhost/llama-stack-pgvector:latest

# Remove PVC (optional - will delete downloaded models)
podman volume rm ramalama-models-pvc
```

## Files

- `pod.yaml` - Pod definition with all four containers
- `configmap.yaml` - Llama Stack configuration
- `Containerfile` - PostgreSQL/pgvector image build
- `Containerfile.llamastack` - Llama Stack image with psycopg2 fix
- `llamastack-wrapper.sh` - Entrypoint wrapper that enables system packages
- `entrypoint.sh` - PostgreSQL initialization script
- `ragdb_dump.sql` - Database dump (not included - provide your own)

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                     Podman Pod: ls-rag-pgvector                     │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐  ┌─────────┐  │
│  │  pgvector    │  │  ramalama-   │  │ llama-stack  │  │   ui    │  │
│  │  :5432       │  │  model       │  │   :8321      │  │ :8501   │  │
│  │              │  │  :8080       │  │              │  │         │  │
│  │  ragdb       │  │              │  │ + psycopg2   │  │         │  │
│  │  pgvector    │  │ Phi-4-mini   │  │   wrapper    │  │         │  │
│  └──────────────┘  └──────────────┘  └──────────────┘  └─────────┘  │
│                                                                      │
│  Shared Network: localhost                                           │
└──────────────────────────────────────────────────────────────────────┘
```

## Notes

- The first startup downloads the model (~3-5 GB) which may take several minutes
- Model files are cached in the PVC for subsequent runs
- The wrapper script enables system-site-packages to access psycopg2 from base Python
- PostgreSQL initializes and loads the database dump on first run
