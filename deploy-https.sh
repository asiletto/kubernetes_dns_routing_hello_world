#!/bin/bash
set -e

echo "======================================"
echo "K3s Hello World HTTPS Deployment"
echo "======================================"

# Check if k3s is installed
if ! command -v k3s &> /dev/null; then
    echo "ERROR: k3s is not installed"
    echo "Install k3s with: curl -sfL https://get.k3s.io | sh -s - --disable traefik --write-kubeconfig-mode 644"
    exit 1
fi

echo ""
echo "[1/8] Checking k3s cluster status..."
if ! sudo k3s kubectl get nodes &> /dev/null; then
    echo "ERROR: k3s cluster is not running"
    exit 1
fi
echo "✓ k3s cluster is running"

echo ""
echo "[2/8] Checking if cert-manager is installed..."
if ! sudo k3s kubectl get namespace cert-manager &> /dev/null; then
    echo "cert-manager not found. Installing..."
    ./install-cert-manager.sh
else
    echo "✓ cert-manager already installed"
    sudo k3s kubectl get pods -n cert-manager
fi

echo ""
echo "[3/8] Configuring Cloudflare API token..."
if sudo k3s kubectl get secret cloudflare-api-token -n cert-manager &> /dev/null; then
    echo "✓ Cloudflare API token secret already exists"
else
    # Check for environment variable
    if [ -z "$CLOUDFLARE_API_TOKEN" ]; then
        echo "ERROR: CLOUDFLARE_API_TOKEN environment variable not set"
        echo ""
        echo "Please set it with:"
        echo "  export CLOUDFLARE_API_TOKEN='your_token_here'"
        echo ""
        echo "Or source a .env file:"
        echo "  cp .env.example .env"
        echo "  # Edit .env with your token"
        echo "  source .env"
        echo ""
        echo "Get your token from: https://dash.cloudflare.com/profile/api-tokens"
        exit 1
    fi

    # Create secret from environment variable
    sudo k3s kubectl create secret generic cloudflare-api-token \
        --from-literal=api-token="$CLOUDFLARE_API_TOKEN" \
        --namespace=cert-manager

    echo "✓ Cloudflare API token secret created from environment variable"
fi

echo ""
echo "[4/8] Configuring Let's Encrypt ClusterIssuers..."
if sudo k3s kubectl get clusterissuer letsencrypt-staging &> /dev/null; then
    echo "✓ ClusterIssuers already exist"
else
    # Check for environment variable
    if [ -z "$LETSENCRYPT_EMAIL" ]; then
        echo "WARNING: LETSENCRYPT_EMAIL environment variable not set"
        echo "Using default: your-email@example.com"
        echo ""
        echo "To set your email:"
        echo "  export LETSENCRYPT_EMAIL='your-email@example.com'"
        echo ""
        read -p "Continue with default email? (yes/no): " CONTINUE

        if [ "$CONTINUE" != "yes" ]; then
            echo "Deployment annullato."
            exit 1
        fi
        LETSENCRYPT_EMAIL="your-email@example.com"
    fi

    # Create temporary issuer file with email substitution
    sed "s/your-email@example.com/$LETSENCRYPT_EMAIL/g" letsencrypt-cloudflare-issuer.yaml | sudo k3s kubectl apply -f -
    echo "✓ Let's Encrypt ClusterIssuers created with email: $LETSENCRYPT_EMAIL"
fi

echo ""
echo "[5/8] Deploying NGINX Ingress Controller..."
sudo k3s kubectl apply -f nginx-ingress-controller.yaml
echo "Waiting for NGINX Ingress Controller to be ready..."
sudo k3s kubectl wait --namespace ingress-nginx \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/component=controller \
    --timeout=180s
echo "✓ NGINX Ingress Controller is ready"

echo ""
echo "[6/8] Checking LoadBalancer External IP..."
EXTERNAL_IP=$(sudo k3s kubectl get svc -n ingress-nginx ingress-nginx-controller -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
if [ -z "$EXTERNAL_IP" ]; then
    echo "ERROR: No external IP assigned to Ingress Controller"
    exit 1
fi
echo "✓ External IP: $EXTERNAL_IP"

echo ""
echo "[7/8] Deploying application manifests..."
sudo k3s kubectl apply -f configmap-html-red.yaml
sudo k3s kubectl apply -f configmap-html-blue.yaml
sudo k3s kubectl apply -f deployment-nginx-red.yaml
sudo k3s kubectl apply -f deployment-nginx-blue.yaml
sudo k3s kubectl apply -f service-nginx-red.yaml
sudo k3s kubectl apply -f service-nginx-blue.yaml
echo "✓ Application manifests applied"

echo ""
echo "[8/8] Deploying Ingress with TLS configuration..."
sudo k3s kubectl apply -f ingress.yaml
echo "✓ Ingress with TLS applied"

echo ""
echo "Waiting for pods to be ready..."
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
echo "Checking certificate status..."
echo "(Il certificato può richiedere 1-2 minuti per essere emesso)"
sudo k3s kubectl get certificate
echo ""
echo "Per monitorare lo stato del certificato:"
echo "  sudo k3s kubectl describe certificate helloworld-tls-cert"
echo "  sudo k3s kubectl get certificaterequest"
echo ""
echo "Per vedere i log di cert-manager:"
echo "  sudo k3s kubectl logs -n cert-manager -l app=cert-manager --tail=50"
echo ""
echo "Quando il certificato è pronto (Ready=True), testa con:"
echo "  curl https://test-nginx.300510300.xyz/"
echo "  curl https://test-nginx-another.300510300.xyz/"
echo ""
echo "NOTA: Se stai usando letsencrypt-staging, i browser mostreranno"
echo "      un warning perché i certificati staging non sono trusted."
echo "      Per certificati production, cambia l'annotation in ingress.yaml"
echo "      da 'letsencrypt-staging' a 'letsencrypt-prod' e riapplica."
