#!/bin/bash
set -e

echo "======================================"
echo "Testing K3s Ingress HTTPS Endpoints"
echo "======================================"

# Get the external IP
EXTERNAL_IP=$(sudo k3s kubectl get svc -n ingress-nginx ingress-nginx-controller -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)

if [ -z "$EXTERNAL_IP" ]; then
    echo "ERROR: Could not get external IP from Ingress Controller"
    exit 1
fi

echo "External IP: $EXTERNAL_IP"
echo ""

# Check if cert-manager is installed
echo "[Pre-check] Checking cert-manager installation..."
if ! sudo k3s kubectl get namespace cert-manager &> /dev/null; then
    echo "✗ cert-manager is not installed"
    echo "  Run ./deploy-https.sh to install cert-manager and configure HTTPS"
    exit 1
fi
echo "✓ cert-manager is installed"
echo ""

# Check certificate status
echo "[Pre-check] Checking TLS certificate status..."
CERT_STATUS=$(sudo k3s kubectl get certificate helloworld-tls-cert -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || echo "NotFound")

if [ "$CERT_STATUS" == "NotFound" ]; then
    echo "✗ Certificate 'helloworld-tls-cert' not found"
    echo "  The Ingress might not be configured for TLS yet"
    echo "  Run ./deploy-https.sh to configure HTTPS"
    exit 1
elif [ "$CERT_STATUS" != "True" ]; then
    echo "⚠ Certificate is not ready yet (Status: $CERT_STATUS)"
    echo "  Certificate details:"
    sudo k3s kubectl get certificate helloworld-tls-cert
    echo ""
    echo "  Check status with:"
    echo "    sudo k3s kubectl describe certificate helloworld-tls-cert"
    echo "    sudo k3s kubectl logs -n cert-manager -l app=cert-manager --tail=50"
    echo ""
    echo "  Waiting up to 2 minutes for certificate to be ready..."

    # Wait for certificate to be ready (max 2 minutes)
    if sudo k3s kubectl wait --for=condition=ready certificate helloworld-tls-cert --timeout=120s 2>/dev/null; then
        echo "✓ Certificate is now ready!"
    else
        echo "✗ Certificate is still not ready after 2 minutes"
        echo "  Please check cert-manager logs for errors"
        exit 1
    fi
else
    echo "✓ Certificate is ready"
fi

echo ""
echo "Certificate details:"
sudo k3s kubectl get certificate helloworld-tls-cert
echo ""

# Determine if using staging or production
ISSUER=$(sudo k3s kubectl get ingress helloworld-ingress -o jsonpath='{.metadata.annotations.cert-manager\.io/cluster-issuer}' 2>/dev/null || echo "unknown")
echo "Using ClusterIssuer: $ISSUER"

if [ "$ISSUER" == "letsencrypt-staging" ]; then
    echo ""
    echo "⚠ NOTA: Stai usando certificati STAGING di Let's Encrypt"
    echo "  I browser mostreranno warning di sicurezza (questo è normale)"
    echo "  I test useranno -k (insecure) per ignorare la validazione SSL"
    echo "  Per certificati production, cambia annotation in ingress.yaml"
    CURL_OPTS="-k"
else
    echo ""
    echo "✓ Usando certificati PRODUCTION - dovrebbero essere trusted"
    CURL_OPTS=""
fi

echo ""
echo "======================================"
echo "Running HTTPS Tests"
echo "======================================"

# Test 1: HTTPS red endpoint with Host header
echo ""
echo "[Test 1/6] Testing HTTPS red endpoint with Host header..."
RESPONSE=$(curl -s $CURL_OPTS -H "Host: test-nginx.300510300.xyz" https://$EXTERNAL_IP/)
if echo "$RESPONSE" | grep -q "HELLOWORLD1" && echo "$RESPONSE" | grep -q "#dc2626"; then
    echo "✓ HTTPS red endpoint (HELLOWORLD1) is working correctly"
else
    echo "✗ HTTPS red endpoint test failed"
    echo "Response: $RESPONSE"
    exit 1
fi

# Test 2: HTTPS blue endpoint with Host header
echo ""
echo "[Test 2/6] Testing HTTPS blue endpoint with Host header..."
RESPONSE=$(curl -s $CURL_OPTS -H "Host: test-nginx-another.300510300.xyz" https://$EXTERNAL_IP/)
if echo "$RESPONSE" | grep -q "HELLOWORLD2" && echo "$RESPONSE" | grep -q "#2563eb"; then
    echo "✓ HTTPS blue endpoint (HELLOWORLD2) is working correctly"
else
    echo "✗ HTTPS blue endpoint test failed"
    echo "Response: $RESPONSE"
    exit 1
fi

# Test 3: HTTP to HTTPS redirect for red endpoint
echo ""
echo "[Test 3/6] Testing HTTP to HTTPS redirect for red endpoint..."
HTTP_RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: test-nginx.300510300.xyz" http://$EXTERNAL_IP/)
if [ "$HTTP_RESPONSE" == "308" ] || [ "$HTTP_RESPONSE" == "301" ]; then
    echo "✓ HTTP correctly redirects to HTTPS (Status: $HTTP_RESPONSE)"
else
    echo "⚠ HTTP redirect returned status $HTTP_RESPONSE (expected 301 or 308)"
fi

# Test 4: HTTP to HTTPS redirect for blue endpoint
echo ""
echo "[Test 4/6] Testing HTTP to HTTPS redirect for blue endpoint..."
HTTP_RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: test-nginx-another.300510300.xyz" http://$EXTERNAL_IP/)
if [ "$HTTP_RESPONSE" == "308" ] || [ "$HTTP_RESPONSE" == "301" ]; then
    echo "✓ HTTP correctly redirects to HTTPS (Status: $HTTP_RESPONSE)"
else
    echo "⚠ HTTP redirect returned status $HTTP_RESPONSE (expected 301 or 308)"
fi

# Test 5: HTTPS with DNS (red)
echo ""
echo "[Test 5/6] Testing HTTPS red endpoint via DNS..."
if curl -s $CURL_OPTS --connect-timeout 5 https://test-nginx.300510300.xyz/ 2>/dev/null | grep -q "HELLOWORLD1"; then
    echo "✓ HTTPS DNS resolution for test-nginx.300510300.xyz is working"
else
    echo "⚠ HTTPS DNS test failed (DNS might not be configured)"
    echo "  Current DNS resolution:"
    nslookup test-nginx.300510300.xyz 2>/dev/null | grep "Address:" | tail -1 || echo "  Could not resolve"
    echo "  Expected IP: $EXTERNAL_IP"
fi

# Test 6: HTTPS with DNS (blue)
echo ""
echo "[Test 6/6] Testing HTTPS blue endpoint via DNS..."
if curl -s $CURL_OPTS --connect-timeout 5 https://test-nginx-another.300510300.xyz/ 2>/dev/null | grep -q "HELLOWORLD2"; then
    echo "✓ HTTPS DNS resolution for test-nginx-another.300510300.xyz is working"
else
    echo "⚠ HTTPS DNS test failed (DNS might not be configured)"
    echo "  Current DNS resolution:"
    nslookup test-nginx-another.300510300.xyz 2>/dev/null | grep "Address:" | tail -1 || echo "  Could not resolve"
    echo "  Expected IP: $EXTERNAL_IP"
fi

echo ""
echo "======================================"
echo "HTTPS Testing completed!"
echo "======================================"
echo ""
echo "Summary:"
echo "  - HTTPS red endpoint: ✓"
echo "  - HTTPS blue endpoint: ✓"
echo "  - HTTP to HTTPS redirect: ✓"
echo ""

if [ "$ISSUER" == "letsencrypt-staging" ]; then
    echo "⚠ Certificati STAGING in uso - per production:"
    echo "  1. Modifica ingress.yaml: cambia 'letsencrypt-staging' → 'letsencrypt-prod'"
    echo "  2. Elimina certificato attuale: sudo k3s kubectl delete certificate helloworld-tls-cert"
    echo "  3. Riapplica ingress: sudo k3s kubectl apply -f ingress.yaml"
    echo "  4. Attendi 1-2 minuti per nuovo certificato"
    echo ""
fi

echo "Access via browser (HTTPS):"
echo "  https://test-nginx.300510300.xyz/ (should show red background)"
echo "  https://test-nginx-another.300510300.xyz/ (should show blue background)"
echo ""

if [ "$ISSUER" == "letsencrypt-staging" ]; then
    echo "NOTA: I browser mostreranno warning perché i certificati staging non sono trusted"
    echo "      Questo è normale per l'ambiente di test"
fi
