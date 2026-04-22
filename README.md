# Local AI Workload Kubernetes Deployment

This repository demonstrates how to deploy a lightweight Large Language Model (LLM) on a local Kubernetes cluster (k3s). The deployment exposes an inference server via an Ingress, and utilizes a PersistentVolumeClaim to cache the downloaded model weights locally across restarts.

## Prerequisites

- **k3s**: Needs to be installed and running on your local machine.
- **kubectl**: CLI tool for Kubernetes.
- **make**: To utilize the automation script for rapid deployment.
- **curl/jq**: For interacting with the APIs and testing.

Ensure your `kubeconfig` is pointing to your `k3s` context.

**Networking & Architecture Note:** This implementation utilizes a standard Kubernetes Ingress to securely expose the AI workload. While the assignment suggested NGINX or Gateway API, this solution has been explicitly **Tested on k3s (Traefik default)** as Traefik perfectly serves as a lightweight, production-ready Ingress Controller alternative that ships zero-config with k3s clusters.

## Local Host Configuration (Optional)

If your local Traefik ingress is exposing standard HTTP ports, you can add an entry to your local `/etc/hosts` file:

```bash
sudo sh -c 'echo "127.0.0.1 ollama.local" >> /etc/hosts'
```

Alternatively, the testing commands are configured to bypass the ingress and communicate locally directly with the Kubernetes service via `kubectl port-forward`.

## Why InitContainer Pre-Pull Was Chosen

This deployment uses an `initContainer` to pre-pull the model defined by `MODEL_NAME` (default: `tinyllama`) into the mounted PVC before the main inference container starts.

Reasons this approach was chosen:

- **Deterministic startup behavior**: The main Ollama container only starts after model bootstrap is complete, avoiding race conditions where the API comes up but the model is not yet available.
- **Clean separation of concerns**: Initialization (download/bootstrap) is isolated from steady-state serving logic, which improves operability and troubleshooting.
- **Persistent cache priming**: The pulled model is written to the PVC-backed `/models` path, so pod restarts do not trigger a re-download.
- **Controlled failure semantics**: The init script includes timeout and retry boundaries. If bootstrap fails repeatedly, the pod fails fast with explicit logs rather than silently running in a degraded state.

This pattern is intentionally SRE-friendly for local AI workloads where model fetch time is significant compared to app startup time.

### Model Selection Note

- The initContainer pre-pull model is controlled in `manifests/deployment.yaml` via `initContainers[].env` variable `MODEL_NAME` (default: `tinyllama`).
- `make get-model` uses the Makefile variable `MODEL_NAME` and can be used to pull additional models after deployment (for example `MODEL_NAME=qwen:0.5b make get-model`).

## Usage Instructions

This project includes a `Makefile` to automate the deployment process.

1. **Deploy to k3s**
   ```bash
   make all
   ```
   This command validates the Kubernetes manifests via Kustomize and applies them to the cluster in the `ollama` namespace. It will wait for the Inference Server pod to become ready.

2. **Pull the Model**
   By default, deployment pre-pulls **TinyLlama** (`tinyllama`) through the initContainer. To pull an additional model into the same PVC cache, run:
   ```bash
   make get-model
   ```
   *Note: Optionally run `MODEL_NAME=qwen:0.5b make get-model` to download Qwen.*

3. **Test the Inference Server**
   Use this curl command to execute a basic text generation. The `make test` command mimics this using `kubectl port-forward`.
   ```bash
   make test
   # Or manually (run in a separate terminal: kubectl port-forward svc/ollama 11434:80 -n ollama):
   curl -s -X POST http://127.0.0.1:11434/api/generate \
     -d '{"model": "tinyllama", "prompt": "Why is the sky blue?", "stream": false}' | jq .
   ```

### Sample Successful Local Endpoint Response

```bash
curl -s -X POST http://127.0.0.1:11434/api/generate \
   -H "Content-Type: application/json" \
   -d '{"model":"tinyllama","prompt":"Give one sentence about Kubernetes.","stream":false}' | jq .
```

Example successful output:

```json
{
   "model": "tinyllama",
   "created_at": "2026-04-22T12:00:00Z",
   "response": "Kubernetes is a container orchestration platform that automates deployment, scaling, and management of applications.",
   "done": true
}
```

## Tear Down

If you want to remove the deployment from your k3s cluster, simply run:
```bash
make undeploy
```

## Scope Decisions

- **No HPA**: intentionally omitted to keep design consistent with a single-replica local inference workload backed by one ReadWriteOnce PVC.
- **No PDB**: intentionally omitted because `minAvailable: 1` adds friction for voluntary disruptions in single-replica local environments without improving availability.
