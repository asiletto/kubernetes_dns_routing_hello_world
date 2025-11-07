#!/bin/bash
set -e

echo "======================================"
echo "K3s Hello World Ingress Deployment"
echo "======================================"

# Check if k3s is installed
if ! command -v k3s &> /dev/null; then
    echo "ERROR: k3s is not installed"
    echo "Install k3s with: curl -sfL https://get.k3s.io | sh -s - --disable traefik --write-kubeconfig-mode 644"
    exit 1
fi

echo ""
echo "[1/5] Checking k3s cluster status..."
if ! sudo k3s kubectl get nodes &> /dev/null; then
    echo "ERROR: k3s cluster is not running"
    exit 1
fi
echo "✓ k3s cluster is running"

echo ""
echo "[2/5] Deploying NGINX Ingress Controller..."
sudo k3s kubectl apply -f nginx-ingress-controller.yaml
echo "Waiting for NGINX Ingress Controller to be ready..."
sudo k3s kubectl wait --namespace ingress-nginx \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/component=controller \
    --timeout=180s
echo "✓ NGINX Ingress Controller is ready"

echo ""
echo "[3/5] Checking LoadBalancer External IP..."
EXTERNAL_IP=$(sudo k3s kubectl get svc -n ingress-nginx ingress-nginx-controller -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
if [ -z "$EXTERNAL_IP" ]; then
    echo "ERROR: No external IP assigned to Ingress Controller"
    exit 1
fi
echo "✓ External IP: $EXTERNAL_IP"

echo ""
echo "[4/5] Deploying application manifests..."
sudo k3s kubectl apply -f configmap-html-red.yaml
sudo k3s kubectl apply -f configmap-html-blue.yaml
sudo k3s kubectl apply -f deployment-nginx-red.yaml
sudo k3s kubectl apply -f deployment-nginx-blue.yaml
sudo k3s kubectl apply -f service-nginx-red.yaml
sudo k3s kubectl apply -f service-nginx-blue.yaml
sudo k3s kubectl apply -f ingress.yaml
echo "✓ Application manifests applied"

echo ""
echo "[5/5] Waiting for pods to be ready..."
sudo k3s kubectl wait --for=condition=ready pod -l app=nginx-red --timeout=90s
sudo k3s kubectl wait --for=condition=ready pod -l app=nginx-blue --timeout=90s
echo "✓ All pods are ready"

echo ""
echo "======================================"
echo "Deployment completed successfully!"
echo "======================================"
echo ""
echo "Resources deployed:"
sudo k3s kubectl get pods,svc,ingress
echo ""
echo "Test your endpoints:"
echo "  curl -H 'Host: test-nginx.300510300.xyz' http://$EXTERNAL_IP/"
echo "  curl -H 'Host: test-nginx-another.300510300.xyz' http://$EXTERNAL_IP/"
echo ""
echo "Or if DNS is configured correctly:"
echo "  curl http://test-nginx.300510300.xyz/"
echo "  curl http://test-nginx-another.300510300.xyz/"
