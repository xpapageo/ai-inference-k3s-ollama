# Makefile for deploying Ollama on k3s

NAMESPACE ?= ollama
MODEL_NAME ?= tinyllama

.PHONY: all validate deploy undeploy test get-model info

all: validate deploy info

validate:
	@echo "Validating Kubernetes manifests..."
	@kubectl apply --dry-run=client -k manifests/ || (echo "Validation failed"; exit 1)

deploy:
	@echo "Deploying to k3s..."
	@kubectl apply -k manifests/
	@echo "Waiting for Ollama deployment to be ready..."
	@kubectl rollout status deployment/ollama -n $(NAMESPACE)

get-model:
	@echo "Pulling model $(MODEL_NAME)..."
	@kubectl exec -n $(NAMESPACE) $$(kubectl get pods -n $(NAMESPACE) -l app=ollama -o jsonpath='{.items[0].metadata.name}') -- ollama pull $(MODEL_NAME)

undeploy:
	@echo "Removing deployment..."
	@kubectl delete -k manifests/ --ignore-not-found=true

test:
	@echo "Testing the model API via port-forwarding..."
	@kubectl port-forward svc/ollama 11434:80 -n $(NAMESPACE) > /dev/null 2>&1 & \
	 PID=$$!; \
	 sleep 2; \
	 curl -s -X POST http://127.0.0.1:11434/api/generate -d '{"model": "$(MODEL_NAME)", "prompt": "Why is the sky blue?", "stream": false}' | jq .response; \
	 kill $$PID

info:
	@echo ""
	@echo "✨ Deployment Complete! ✨"
	@echo "Run 'make get-model' to pull the $(MODEL_NAME) model into the PVC."
