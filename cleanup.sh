#!/bin/bash
set -e

echo "======================================"
echo "Cleanup K3s Hello World Resources"
echo "======================================"

# Check if k3s is installed
if ! command -v k3s &> /dev/null; then
    echo "ERROR: k3s is not installed"
    exit 1
fi

echo ""
echo "This will delete the following resources:"
echo "  - Ingress: helloworld-ingress"
echo "  - Services: nginx-red, nginx-blue"
echo "  - Deployments: nginx-red, nginx-blue"
echo "  - ConfigMaps: html-red, html-blue"
echo "  - NGINX Ingress Controller (namespace: ingress-nginx)"
echo ""
read -p "Are you sure you want to continue? (yes/no): " CONFIRM

if [ "$CONFIRM" != "yes" ]; then
    echo "Cleanup cancelled"
    exit 0
fi

echo ""
echo "[1/3] Deleting application resources..."
sudo k3s kubectl delete -f ingress.yaml --ignore-not-found=true
sudo k3s kubectl delete -f service-nginx-red.yaml --ignore-not-found=true
sudo k3s kubectl delete -f service-nginx-blue.yaml --ignore-not-found=true
sudo k3s kubectl delete -f deployment-nginx-red.yaml --ignore-not-found=true
sudo k3s kubectl delete -f deployment-nginx-blue.yaml --ignore-not-found=true
sudo k3s kubectl delete -f configmap-html-red.yaml --ignore-not-found=true
sudo k3s kubectl delete -f configmap-html-blue.yaml --ignore-not-found=true
echo "✓ Application resources deleted"

echo ""
echo "[2/3] Deleting NGINX Ingress Controller..."
sudo k3s kubectl delete -f nginx-ingress-controller.yaml --ignore-not-found=true
echo "✓ NGINX Ingress Controller deleted"

echo ""
echo "[3/3] Verifying cleanup..."
echo "Remaining pods:"
sudo k3s kubectl get pods --all-namespaces | grep -E "(nginx|ingress)" || echo "  None"

echo ""
echo "======================================"
echo "Cleanup completed!"
echo "======================================"
echo ""
echo "Note: To completely remove k3s, run:"
echo "  sudo /usr/local/bin/k3s-uninstall.sh"
