# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Kubernetes Ingress demonstration project for hostname-based HTTP routing using k3s and NGINX Ingress Controller. Two static nginx applications serve different HTML pages, routed by hostname through a single Ingress resource.

## Commands

### Deployment (HTTP)
```bash
# Full automated deployment (HTTP only)
./deploy.sh

# Manual deployment (in order)
sudo k3s kubectl apply -f nginx-ingress-controller.yaml
sudo k3s kubectl wait --namespace ingress-nginx --for=condition=ready pod --selector=app.kubernetes.io/component=controller --timeout=180s
sudo k3s kubectl apply -f configmap-html-red.yaml
sudo k3s kubectl apply -f configmap-html-blue.yaml
sudo k3s kubectl apply -f deployment-nginx-red.yaml
sudo k3s kubectl apply -f deployment-nginx-blue.yaml
sudo k3s kubectl apply -f service-nginx-red.yaml
sudo k3s kubectl apply -f service-nginx-blue.yaml
sudo k3s kubectl apply -f ingress.yaml
```

### Deployment (HTTPS with Let's Encrypt)
```bash
# Full automated HTTPS deployment with cert-manager
./deploy-https.sh

# Manual HTTPS setup
# 1. Install cert-manager
./install-cert-manager.sh

# 2. Configure Cloudflare API token
# Edit cloudflare-api-token-secret.yaml and add your token
sudo k3s kubectl apply -f cloudflare-api-token-secret.yaml

# 3. Configure Let's Encrypt issuer
# Edit letsencrypt-cloudflare-issuer.yaml and add your email
sudo k3s kubectl apply -f letsencrypt-cloudflare-issuer.yaml

# 4. Deploy application with TLS-enabled Ingress
sudo k3s kubectl apply -f ingress.yaml

# 5. Monitor certificate issuance (takes 1-2 minutes)
sudo k3s kubectl get certificate --watch
sudo k3s kubectl describe certificate helloworld-tls-cert
```

### Testing
```bash
# Test HTTP endpoints
./test.sh

# Test HTTPS endpoints
./test-https.sh

# Manual HTTP tests with Host header
curl -H "Host: test-nginx.300510300.xyz" http://192.168.1.100/
curl -H "Host: test-nginx-another.300510300.xyz" http://192.168.1.100/

# Manual HTTPS tests
curl -k https://test-nginx.300510300.xyz/
curl -k https://test-nginx-another.300510300.xyz/

# Verify deployment status
sudo k3s kubectl get pods,svc,ingress
sudo k3s kubectl get svc -n ingress-nginx
sudo k3s kubectl get certificate

# View Ingress Controller logs
sudo k3s kubectl logs -n ingress-nginx -l app.kubernetes.io/component=controller --tail=50

# View cert-manager logs
sudo k3s kubectl logs -n cert-manager -l app=cert-manager --tail=50

# Describe Ingress rules
sudo k3s kubectl describe ingress helloworld-ingress
```

### Cleanup
```bash
# Remove all resources
./cleanup.sh

# Uninstall k3s completely
sudo /usr/local/bin/k3s-uninstall.sh
```

## Architecture

### Traffic Flow
1. Client DNS resolves hostname → 192.168.1.100 (LoadBalancer External IP)
2. k3s ServiceLB (built-in LoadBalancer) forwards port 80 traffic to Ingress Controller Service
3. NGINX Ingress Controller inspects HTTP `Host` header
4. Ingress resource rules route to appropriate backend Service
5. Service load-balances to pod replicas (2 per deployment)
6. Nginx pod serves HTML from mounted ConfigMap

### Hostname Routing
- `test-nginx.300510300.xyz` → nginx-red Service → red pods (red background HTML)
- `test-nginx-another.300510300.xyz` → nginx-blue Service → blue pods (blue background HTML)

### Key Components
- **NGINX Ingress Controller** (namespace: `ingress-nginx`): Deployed as LoadBalancer Service, receives external traffic on port 80/443, handles TLS termination
- **ServiceLB**: k3s built-in LoadBalancer implementation (alternative to MetalLB), automatically assigns host IP to LoadBalancer Services
- **Ingress Resource**: Defines hostname-based routing rules, uses `ingressClassName: nginx`, configured for TLS with cert-manager annotations
- **cert-manager**: Automated certificate management, integrates with Let's Encrypt using DNS-01 challenge via Cloudflare API
- **ConfigMaps**: Store static HTML content (`html-red`, `html-blue`), mounted as volumes at `/usr/share/nginx/html`
- **Deployments**: Manage 2 replicas each of nginx:1.27-alpine pods with resource limits
- **Services**: ClusterIP type for internal cluster routing from Ingress to pods

## Important Configuration Details

### k3s Setup
- Install with Traefik disabled: `curl -sfL https://get.k3s.io | sh -s - --disable traefik --write-kubeconfig-mode 644`
- Uses ServiceLB instead of MetalLB for LoadBalancer services
- Default namespace for application resources

### Resource Specifications
- Each nginx deployment: 2 replicas
- Memory: 32Mi request, 64Mi limit
- CPU: 50m request, 100m limit
- Image: nginx:1.27-alpine

### Ingress Configuration
- Uses `nginx.ingress.kubernetes.io/rewrite-target: /` annotation
- PathType: Prefix with path `/`
- TLS support with cert-manager and Let's Encrypt DNS-01 challenge
- SSL redirect enabled when using HTTPS configuration

## File Structure
```
# Core Kubernetes manifests
nginx-ingress-controller.yaml  # Upstream NGINX Ingress Controller manifest
configmap-html-{red,blue}.yaml # HTML content for each application
deployment-nginx-{red,blue}.yaml # Pod deployment specifications
service-nginx-{red,blue}.yaml   # ClusterIP services
ingress.yaml                    # Hostname routing rules with TLS support

# HTTPS/TLS configuration
install-cert-manager.sh         # Script to install cert-manager
cloudflare-api-token-secret.yaml # Cloudflare API token for DNS-01 challenge
letsencrypt-cloudflare-issuer.yaml # Let's Encrypt ClusterIssuer with Cloudflare DNS-01

# Deployment and testing scripts
deploy.sh                       # HTTP-only deployment script
deploy-https.sh                 # HTTPS deployment with cert-manager
test.sh                        # HTTP endpoint validation tests
test-https.sh                  # HTTPS endpoint validation tests
cleanup.sh                     # Resource cleanup script
```

## HTTPS/TLS Configuration

### Prerequisites for Let's Encrypt DNS-01
1. Cloudflare account managing the domain `300510300.xyz`
2. Cloudflare API token with DNS:Edit permissions
3. Email address for Let's Encrypt notifications

### DNS-01 Challenge Workflow
When using Let's Encrypt with DNS-01 challenge (required for non-public IPs):
1. cert-manager requests certificate from Let's Encrypt
2. Let's Encrypt provides DNS challenge (e.g., create TXT record `_acme-challenge.test-nginx.300510300.xyz`)
3. cert-manager uses Cloudflare API to create the TXT record
4. Let's Encrypt verifies DNS record exists
5. Certificate is issued and stored in Kubernetes Secret
6. NGINX Ingress Controller uses the certificate for TLS termination

### Cloudflare API Token Setup
1. Go to https://dash.cloudflare.com/profile/api-tokens
2. Create token with template "Edit zone DNS" or custom token:
   - Permissions: Zone > DNS > Edit
   - Zone Resources: Include > Specific zone > 300510300.xyz
3. Add token to `cloudflare-api-token-secret.yaml`

### Switching from Staging to Production Certificates
Let's Encrypt staging certificates are not trusted by browsers but have no rate limits (good for testing).

To switch to production certificates:
```bash
# 1. Edit ingress.yaml
# Change: cert-manager.io/cluster-issuer: "letsencrypt-staging"
# To: cert-manager.io/cluster-issuer: "letsencrypt-prod"

# 2. Delete existing certificate
sudo k3s kubectl delete certificate helloworld-tls-cert

# 3. Reapply ingress
sudo k3s kubectl apply -f ingress.yaml

# 4. Wait for new certificate (1-2 minutes)
sudo k3s kubectl get certificate --watch
```

## Troubleshooting

### Check Ingress Controller Status
```bash
sudo k3s kubectl get pods -n ingress-nginx
sudo k3s kubectl get svc -n ingress-nginx
```

### Verify External IP Assignment
```bash
EXTERNAL_IP=$(sudo k3s kubectl get svc -n ingress-nginx ingress-nginx-controller -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo $EXTERNAL_IP  # Should show 192.168.1.100
```

### Check Pod Logs
```bash
sudo k3s kubectl logs -l app=nginx-red
sudo k3s kubectl logs -n ingress-nginx -l app.kubernetes.io/component=controller
```

### Verify ConfigMap Mounting
```bash
sudo k3s kubectl describe configmap html-red
sudo k3s kubectl exec -it deployment/nginx-red -- cat /usr/share/nginx/html/index.html
```

### Debug Certificate Issues
```bash
# Check certificate status
sudo k3s kubectl get certificate
sudo k3s kubectl describe certificate helloworld-tls-cert

# Check certificate request
sudo k3s kubectl get certificaterequest
sudo k3s kubectl describe certificaterequest

# Check cert-manager logs
sudo k3s kubectl logs -n cert-manager -l app=cert-manager --tail=100

# Verify Cloudflare API token
curl "https://api.cloudflare.com/client/v4/user/tokens/verify" \
  -H "Authorization: Bearer YOUR_TOKEN_HERE"

# Check DNS records created by cert-manager
# Look for _acme-challenge TXT records in Cloudflare dashboard

# Verify secret was created
sudo k3s kubectl get secret helloworld-tls-cert
sudo k3s kubectl describe secret helloworld-tls-cert
```

## Portability Notes

This setup is designed for k3s but portable to other Kubernetes distributions:
- **k3s**: Uses built-in ServiceLB (current environment)
- **Minikube**: Replace ServiceLB with `minikube tunnel` or NodePort
- **Production clusters**: Replace ServiceLB with MetalLB (bare-metal) or cloud LoadBalancer
- **NGINX Ingress**: Use Helm chart for production deployments instead of static YAML
