#!/bin/bash
set -e

echo "======================================"
echo "Testing K3s Ingress Endpoints"
echo "======================================"

# Get the external IP
EXTERNAL_IP=$(sudo k3s kubectl get svc -n ingress-nginx ingress-nginx-controller -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null)

if [ -z "$EXTERNAL_IP" ]; then
    echo "ERROR: Could not get external IP from Ingress Controller"
    exit 1
fi

echo "External IP: $EXTERNAL_IP"
echo ""

# Test red endpoint
echo "[Test 1/4] Testing red endpoint with Host header..."
RESPONSE=$(curl -s -H "Host: test-nginx.300510300.xyz" http://$EXTERNAL_IP/)
if echo "$RESPONSE" | grep -q "HELLOWORLD1" && echo "$RESPONSE" | grep -q "#dc2626"; then
    echo "✓ Red endpoint (HELLOWORLD1) is working correctly"
else
    echo "✗ Red endpoint test failed"
    exit 1
fi

# Test blue endpoint
echo ""
echo "[Test 2/4] Testing blue endpoint with Host header..."
RESPONSE=$(curl -s -H "Host: test-nginx-another.300510300.xyz" http://$EXTERNAL_IP/)
if echo "$RESPONSE" | grep -q "HELLOWORLD2" && echo "$RESPONSE" | grep -q "#2563eb"; then
    echo "✓ Blue endpoint (HELLOWORLD2) is working correctly"
else
    echo "✗ Blue endpoint test failed"
    exit 1
fi

# Test with actual DNS (if configured)
echo ""
echo "[Test 3/4] Testing red endpoint via DNS..."
if curl -s --connect-timeout 5 http://test-nginx.300510300.xyz/ 2>/dev/null | grep -q "HELLOWORLD1"; then
    echo "✓ DNS resolution for test-nginx.300510300.xyz is working"
else
    echo "⚠ DNS test failed (DNS might point to wrong IP or not configured)"
    echo "  Current DNS resolution:"
    nslookup test-nginx.300510300.xyz 2>/dev/null | grep "Address:" | tail -1 || echo "  Could not resolve"
    echo "  Expected IP: $EXTERNAL_IP"
fi

echo ""
echo "[Test 4/4] Testing blue endpoint via DNS..."
if curl -s --connect-timeout 5 http://test-nginx-another.300510300.xyz/ 2>/dev/null | grep -q "HELLOWORLD2"; then
    echo "✓ DNS resolution for test-nginx-another.300510300.xyz is working"
else
    echo "⚠ DNS test failed (DNS might point to wrong IP or not configured)"
    echo "  Current DNS resolution:"
    nslookup test-nginx-another.300510300.xyz 2>/dev/null | grep "Address:" | tail -1 || echo "  Could not resolve"
    echo "  Expected IP: $EXTERNAL_IP"
fi

echo ""
echo "======================================"
echo "Testing completed!"
echo "======================================"
echo ""
echo "Summary:"
echo "  - Red endpoint (HELLOWORLD1): ✓"
echo "  - Blue endpoint (HELLOWORLD2): ✓"
echo ""
echo "Access via browser:"
echo "  http://test-nginx.300510300.xyz/ (should show red background)"
echo "  http://test-nginx-another.300510300.xyz/ (should show blue background)"
