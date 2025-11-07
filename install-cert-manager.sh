#!/bin/bash
set -e

echo "======================================"
echo "Installing cert-manager for k3s"
echo "======================================"

CERT_MANAGER_VERSION="v1.13.3"

echo ""
echo "[1/2] Installing cert-manager CRDs and resources..."
sudo k3s kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/${CERT_MANAGER_VERSION}/cert-manager.yaml

echo ""
echo "[2/2] Waiting for cert-manager to be ready..."
echo "This may take up to 3 minutes..."
sudo k3s kubectl wait --namespace cert-manager \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/instance=cert-manager \
  --timeout=180s

echo ""
echo "======================================"
echo "cert-manager installed successfully!"
echo "======================================"
echo ""
echo "Verify installation:"
sudo k3s kubectl get pods -n cert-manager
echo ""
echo "Next steps:"
echo "1. Configure Cloudflare API token secret"
echo "2. Apply letsencrypt-cloudflare-issuer.yaml"
echo "3. Apply updated ingress.yaml with TLS"
