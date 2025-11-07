# Kubernetes Ingress Hello World

Progetto dimostrativo per configurare routing basato su DNS tramite Kubernetes Ingress Controller con k3s, con supporto HTTPS tramite Let's Encrypt.

## Indice

- [Architettura](#architettura)
- [Componenti Dettagliati](#componenti-dettagliati)
- [Diagramma Architetturale](#diagramma-architetturale)
- [Quick Start con k3s](#quick-start-con-k3s)
- [Configurazione HTTPS](#configurazione-https)
- [Struttura File](#struttura-file)
- [Deploy Manuale Dettagliato](#deploy-manuale-dettagliato)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)
- [Portabilità](#portabilità)

---

## Architettura

Questo progetto implementa un sistema di routing HTTP/HTTPS basato su hostname utilizzando Kubernetes Ingress. Due applicazioni web statiche vengono servite da pod nginx diversi, accessibili tramite hostname differenti:

- **`https://test-nginx.300510300.xyz/`** → HELLOWORLD1 (pagina HTML con sfondo rosso)
- **`https://test-nginx-another.300510300.xyz/`** → HELLOWORLD2 (pagina HTML con sfondo blu)

### Obiettivi del Progetto

1. Dimostrare l'uso di Ingress Controller per routing basato su hostname
2. Implementare una soluzione portabile tra k3s, minikube e cluster di produzione
3. Utilizzare il pattern ConfigMap per iniettare contenuto HTML nei pod nginx
4. Configurare LoadBalancer con ServiceLB nativo di k3s (alternativa a MetalLB)
5. Configurare HTTPS con certificati Let's Encrypt tramite cert-manager e DNS-01 challenge

---

## Componenti Dettagliati

### 1. NGINX Ingress Controller

**File**: `nginx-ingress-controller.yaml`

L'Ingress Controller è il componente centrale che gestisce il traffico HTTP/HTTPS in ingresso al cluster.

**Cosa fa:**
- Ascolta sulla porta 80 (HTTP) e 443 (HTTPS) dell'IP esterno
- Legge le risorse `Ingress` dal cluster Kubernetes
- Configura dinamicamente NGINX per instradare il traffico in base alle regole definite
- Supporta routing basato su hostname, path, header HTTP, ecc.

**Namespace**: `ingress-nginx`

**Risorse create:**
- `Deployment`: Pod che esegue NGINX con moduli Kubernetes-specific
- `Service` (tipo LoadBalancer): Espone l'Ingress Controller all'esterno del cluster
- `ConfigMap`: Configurazione globale di NGINX
- `ServiceAccount`, `Role`, `ClusterRole`: Permessi RBAC per leggere Ingress resources
- `IngressClass`: Definisce la classe "nginx" per identificare questo controller
- `ValidatingWebhookConfiguration`: Valida le risorse Ingress prima della creazione

**Perché NGINX Ingress:**
- Più popolare e maturo tra gli Ingress Controller
- Ampia compatibilità con qualsiasi distribuzione Kubernetes
- Supporto avanzato per annotazioni e configurazioni
- Portabile tra minikube, k3s, cloud providers

### 2. ServiceLB (k3s Load Balancer)

**Componente integrato in k3s** (nessun file di configurazione richiesto)

**Cosa fa:**
- Assegna automaticamente IP esterni ai servizi di tipo `LoadBalancer`
- Utilizza l'IP della macchina host (192.168.1.100 nel nostro caso)
- Crea regole iptables per instradare il traffico verso i pod

**Differenze con MetalLB:**
| Caratteristica | ServiceLB (k3s) | MetalLB |
|----------------|-----------------|---------|
| Installazione | Integrato | Richiede deploy manuale |
| Configurazione | Automatica | Richiede IPAddressPool |
| IP Pool | IP del nodo | Range personalizzabile |
| Multi-node | Limitato | Completo supporto |
| Protocolli | L2 (ARP) | L2 (ARP) o BGP |

### 3. ConfigMaps

**File**: `configmap-html-red.yaml`, `configmap-html-blue.yaml`

**Cosa fanno:**
- Memorizzano le pagine HTML statiche come dati di configurazione
- Vengono montati come volumi all'interno dei container nginx
- Permettono di aggiornare il contenuto senza ricostruire le immagini Docker

**Struttura:**
```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: html-red
data:
  index.html: |
    <!DOCTYPE html>
    <html>
    ...contenuto HTML...
    </html>
```

**Vantaggi:**
- Separazione tra configurazione e runtime
- Facile aggiornamento del contenuto (kubectl edit/apply)
- Versionabile con Git
- Non richiede registry Docker privato

### 4. Deployments

**File**: `deployment-nginx-red.yaml`, `deployment-nginx-blue.yaml`

**Cosa fanno:**
- Gestiscono il ciclo di vita dei pod applicativi
- Garantiscono che 2 repliche (pod) siano sempre in esecuzione
- Gestiscono rolling updates e rollback
- Rimpiazzano automaticamente pod falliti

**Componenti chiave:**
```yaml
spec:
  replicas: 2  # Numero di pod desiderati
  selector:
    matchLabels:
      app: nginx-red  # Selettore per identificare i pod gestiti
  template:
    spec:
      containers:
      - name: nginx
        image: nginx:1.27-alpine  # Immagine leggera
        volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html  # Directory servita da nginx
      volumes:
      - name: html
        configMap:
          name: html-red  # Riferimento al ConfigMap
```

**Resource Limits:**
- Memory request: 32Mi, limit: 64Mi
- CPU request: 50m, limit: 100m
- Previene che un singolo pod consumi troppe risorse

### 5. Services

**File**: `service-nginx-red.yaml`, `service-nginx-blue.yaml`

**Cosa fanno:**
- Forniscono un endpoint stabile (ClusterIP) per i pod del Deployment
- Load balanciano il traffico tra le repliche
- Permettono la service discovery tramite DNS interno

**Tipo**: ClusterIP (accessibile solo dall'interno del cluster)

**Service Discovery:**
- DNS interno: `nginx-red.default.svc.cluster.local`
- IP virtuale stabile anche se i pod vengono rimpiazzati

**Selettori:**
```yaml
selector:
  app: nginx-red  # Tutti i pod con questo label ricevono traffico
ports:
- port: 80        # Porta del service
  targetPort: 80  # Porta del container
```

### 6. Ingress

**File**: `ingress.yaml`

**Cosa fa:**
- Definisce le regole di routing HTTP basate su hostname
- Configura l'NGINX Ingress Controller per instradare le richieste ai Services corretti

**Configurazione:**
```yaml
spec:
  ingressClassName: nginx  # Usa NGINX Ingress Controller
  rules:
  - host: test-nginx.300510300.xyz
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: nginx-red
            port:
              number: 80
  - host: test-nginx-another.300510300.xyz
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: nginx-blue
            port:
              number: 80
```

**Come funziona il routing:**
1. Client invia richiesta a `http://test-nginx.300510300.xyz/`
2. DNS risolve a 192.168.1.100 (IP del LoadBalancer)
3. Traffico arriva all'Ingress Controller
4. NGINX Controller legge l'header HTTP `Host: test-nginx.300510300.xyz`
5. Consulta le regole Ingress e trova match con primo rule
6. Inoltra richiesta a Service `nginx-red` sulla porta 80
7. Service load-balance verso uno dei pod nginx-red
8. Pod risponde con pagina HTML rossa

---

## Diagramma Architetturale

```mermaid
graph TB
    subgraph Internet
        Browser[Browser/Client]
        DNS[DNS Server]
    end

    subgraph "Host Machine 192.168.1.100"
        subgraph "k3s Cluster"
            subgraph "Namespace: ingress-nginx"
                IngressController[NGINX Ingress Controller Pod]
                IngressSvc[ingress-nginx-controller Service<br/>Type: LoadBalancer<br/>External-IP: 192.168.1.100]
            end

            subgraph "Namespace: default"
                Ingress[Ingress Resource<br/>helloworld-ingress]

                subgraph "App Red"
                    SvcRed[nginx-red Service<br/>ClusterIP: 10.43.x.x]
                    DeployRed[Deployment nginx-red<br/>Replicas: 2]
                    PodRed1[Pod nginx-red-xxx-1]
                    PodRed2[Pod nginx-red-xxx-2]
                    CMRed[ConfigMap html-red]
                end

                subgraph "App Blue"
                    SvcBlue[nginx-blue Service<br/>ClusterIP: 10.43.x.x]
                    DeployBlue[Deployment nginx-blue<br/>Replicas: 2]
                    PodBlue1[Pod nginx-blue-xxx-1]
                    PodBlue2[Pod nginx-blue-xxx-2]
                    CMBlue[ConfigMap html-blue]
                end
            end
        end

        ServiceLB[ServiceLB k3s<br/>iptables rules]
    end

    Browser -->|1. DNS query| DNS
    DNS -->|2. Responds: 192.168.1.100| Browser
    Browser -->|3. HTTP GET<br/>Host: test-nginx.300510300.xyz| ServiceLB
    ServiceLB -->|4. Forward to port 80| IngressSvc
    IngressSvc -->|5. Route to Pod| IngressController
    IngressController -->|6. Read routing rules| Ingress
    Ingress -.->|Rule 1: test-nginx.300510300.xyz| SvcRed
    Ingress -.->|Rule 2: test-nginx-another.300510300.xyz| SvcBlue
    IngressController -->|7. Forward based on Host header| SvcRed
    SvcRed -->|8. Load balance| PodRed1
    SvcRed -->|8. Load balance| PodRed2
    DeployRed -.->|Manages| PodRed1
    DeployRed -.->|Manages| PodRed2
    CMRed -.->|Mounted as volume| PodRed1
    CMRed -.->|Mounted as volume| PodRed2
    PodRed1 -->|9. HTTP 200 + HTML| Browser

    IngressController -->|Alt: Forward for different host| SvcBlue
    SvcBlue -->|Load balance| PodBlue1
    SvcBlue -->|Load balance| PodBlue2
    DeployBlue -.->|Manages| PodBlue1
    DeployBlue -.->|Manages| PodBlue2
    CMBlue -.->|Mounted as volume| PodBlue1
    CMBlue -.->|Mounted as volume| PodBlue2

    style Browser fill:#e1f5ff
    style DNS fill:#e1f5ff
    style ServiceLB fill:#fff4e1
    style IngressController fill:#ffe1f5
    style Ingress fill:#f5e1ff
    style SvcRed fill:#ffe1e1
    style SvcBlue fill:#e1e1ff
    style PodRed1 fill:#ffcccc
    style PodRed2 fill:#ffcccc
    style PodBlue1 fill:#ccccff
    style PodBlue2 fill:#ccccff
```

### Flusso del Traffico

1. **DNS Resolution**: Il browser risolve `test-nginx.300510300.xyz` → `192.168.1.100`
2. **LoadBalancer**: ServiceLB intercetta il traffico sulla porta 80 dell'host
3. **Ingress Controller**: NGINX riceve la richiesta HTTP
4. **Host-based Routing**: Legge l'header `Host` e consulta le regole Ingress
5. **Service Selection**: Inoltra al Service corretto (nginx-red o nginx-blue)
6. **Pod Load Balancing**: Il Service distribuisce il traffico tra le repliche
7. **Response**: Il pod nginx serve la pagina HTML dal ConfigMap montato

---

## Quick Start con k3s

### Prerequisiti

- Sistema Linux (Ubuntu/Debian preferito)
- Permessi sudo
- 2GB RAM liberi
- DNS configurato per puntare a 192.168.1.100

### Passo 1: Installazione k3s

```bash
# Installa k3s disabilitando Traefik (useremo NGINX Ingress)
curl -sfL https://get.k3s.io | sh -s - --disable traefik --write-kubeconfig-mode 644
```

**Spiegazione parametri:**
- `--disable traefik`: k3s include Traefik come Ingress Controller di default. Lo disabilitiamo per usare NGINX.
- `--write-kubeconfig-mode 644`: Rende il file kubeconfig leggibile senza sudo (facilita l'uso di kubectl)

**Verifica installazione:**
```bash
sudo k3s kubectl get nodes
```

Output atteso:
```
NAME      STATUS   ROLES                  AGE   VERSION
rtx3060   Ready    control-plane,master   30s   v1.33.5+k3s1
```

### Passo 2: Deploy Automatico

```bash
cd /home/alessandro/headless-ai-platform/01_kubernetes_ingress
./deploy.sh
```

Lo script esegue automaticamente tutti i passaggi del deploy (vedi sezione Deploy Manuale per dettagli).

### Passo 3: Verifica Deployment

```bash
# Controlla che tutti i pod siano Running
sudo k3s kubectl get pods

# Controlla i Services
sudo k3s kubectl get svc

# Controlla l'Ingress
sudo k3s kubectl get ingress
```

Output atteso:
```
NAME              READY   STATUS    RESTARTS   AGE
nginx-red-xxx-1   1/1     Running   0          30s
nginx-red-xxx-2   1/1     Running   0          30s
nginx-blue-xxx-1  1/1     Running   0          30s
nginx-blue-xxx-2  1/1     Running   0          30s

NAME         TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)   AGE
nginx-red    ClusterIP   10.43.121.24    <none>        80/TCP    30s
nginx-blue   ClusterIP   10.43.255.57    <none>        80/TCP    30s

NAME                   CLASS   HOSTS                              ADDRESS         PORTS   AGE
helloworld-ingress     nginx   test-nginx.300510300.xyz,...       192.168.1.100   80      30s
```

### Passo 4: Testing

**Test con Host header (funziona sempre):**
```bash
curl -H "Host: test-nginx.300510300.xyz" http://192.168.1.100/
curl -H "Host: test-nginx-another.300510300.xyz" http://192.168.1.100/
```

**Test con DNS (richiede DNS configurato):**
```bash
curl http://test-nginx.300510300.xyz/
curl http://test-nginx-another.300510300.xyz/
```

**Test automatico completo:**
```bash
./test.sh
```

### Passo 5: Accesso da Browser (HTTP)

Apri il browser e naviga a:
- http://test-nginx.300510300.xyz/ → Dovresti vedere una pagina con sfondo rosso e "HELLOWORLD1"
- http://test-nginx-another.300510300.xyz/ → Dovresti vedere una pagina con sfondo blu e "HELLOWORLD2"

## Configurazione HTTPS

Questo progetto supporta HTTPS con certificati trusted da Let's Encrypt utilizzando cert-manager e DNS-01 challenge via Cloudflare.

### Quick Start HTTPS

```bash

# Configura variabili
export CLOUDFLARE_API_TOKEN="your_cloudflare_api_token"
export LETSENCRYPT_EMAIL="your-email@example.com"

# 2. Deploy completo con HTTPS
./deploy-https.sh

# 3. Monitora emissione certificato (1-2 minuti)
sudo k3s kubectl get certificate --watch

# 4. Testa HTTPS
./test-https.sh
```

### Perché DNS-01 Challenge?

Il progetto usa DNS-01 invece di HTTP-01 perché:
- L'IP 192.168.1.100 non è pubblicamente accessibile da internet
- DNS-01 permette di ottenere certificati trusted anche per IP privati
- Funziona creando record TXT in Cloudflare che Let's Encrypt verifica

---

## Struttura File

```
01_kubernetes_ingress/
# Manifest Kubernetes
├── nginx-ingress-controller.yaml  # NGINX Ingress Controller (namespace: ingress-nginx)
├── configmap-html-red.yaml         # ConfigMap con HTML sfondo rosso
├── configmap-html-blue.yaml        # ConfigMap con HTML sfondo blu
├── deployment-nginx-red.yaml       # Deployment 2 repliche nginx-red
├── deployment-nginx-blue.yaml      # Deployment 2 repliche nginx-blue
├── service-nginx-red.yaml          # Service ClusterIP per nginx-red
├── service-nginx-blue.yaml         # Service ClusterIP per nginx-blue
├── ingress.yaml                    # Regole Ingress con host-based routing + TLS

# Configurazione HTTPS/TLS
├── install-cert-manager.sh         # Script installazione cert-manager
├── letsencrypt-cloudflare-issuer.yaml # ClusterIssuer Let's Encrypt con DNS-01

# Script deployment e testing
├── deploy.sh                       # Script deploy HTTP
├── deploy-https.sh                 # Script deploy HTTPS completo
├── test.sh                         # Test HTTP endpoints
├── test-https.sh                   # Test HTTPS endpoints
├── cleanup.sh                      # Script di cleanup risorse

# Documentazione
├── README.md                       # Questa documentazione
└── CLAUDE.md                       # Istruzioni per Claude Code AI
```

---

## Deploy Manuale Dettagliato

Se preferisci eseguire il deploy manualmente (invece di usare `deploy.sh`):

### Step 1: Verifica Cluster

```bash
sudo k3s kubectl cluster-info
sudo k3s kubectl get nodes
```

### Step 2: Deploy NGINX Ingress Controller

```bash
sudo k3s kubectl apply -f nginx-ingress-controller.yaml
```

**Attendi che sia pronto:**
```bash
sudo k3s kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=180s
```

**Verifica External IP:**
```bash
sudo k3s kubectl get svc -n ingress-nginx
```

Dovresti vedere `EXTERNAL-IP: 192.168.1.100` per il servizio `ingress-nginx-controller`.

### Step 3: Deploy ConfigMaps

```bash
sudo k3s kubectl apply -f configmap-html-red.yaml
sudo k3s kubectl apply -f configmap-html-blue.yaml
```

**Verifica:**
```bash
sudo k3s kubectl get configmaps
sudo k3s kubectl describe configmap html-red
```

### Step 4: Deploy Deployments

```bash
sudo k3s kubectl apply -f deployment-nginx-red.yaml
sudo k3s kubectl apply -f deployment-nginx-blue.yaml
```

**Attendi che i pod siano pronti:**
```bash
sudo k3s kubectl wait --for=condition=ready pod -l app=nginx-red --timeout=90s
sudo k3s kubectl wait --for=condition=ready pod -l app=nginx-blue --timeout=90s
```

**Verifica:**
```bash
sudo k3s kubectl get pods
sudo k3s kubectl get deployments
```

### Step 5: Deploy Services

```bash
sudo k3s kubectl apply -f service-nginx-red.yaml
sudo k3s kubectl apply -f service-nginx-blue.yaml
```

**Verifica:**
```bash
sudo k3s kubectl get svc
sudo k3s kubectl get endpoints
```

Gli endpoints dovrebbero mostrare gli IP dei pod.

### Step 6: Deploy Ingress

```bash
sudo k3s kubectl apply -f ingress.yaml
```

**Verifica:**
```bash
sudo k3s kubectl get ingress
sudo k3s kubectl describe ingress helloworld-ingress
```

Output atteso:
```
Name:             helloworld-ingress
Namespace:        default
Address:          192.168.1.100
Default backend:  <default>
Rules:
  Host                              Path  Backends
  ----                              ----  --------
  test-nginx.300510300.xyz
                                    /   nginx-red:80
  test-nginx-another.300510300.xyz
                                    /   nginx-blue:80
```

### Test Automatico HTTPS

Lo script `test-https.sh` verifica il funzionamento completo di HTTPS:

```bash
./test-https.sh
```

**Test eseguiti:**
1. Verifica certificato emesso e valido
2. Test HTTPS red endpoint
3. Test HTTPS blue endpoint
4. Verifica redirect HTTP → HTTPS
5. Test con DNS (se configurato)

### Test Manuali Dettagliati

** Test HTTPS con curl:**
```bash
# Con certificati production (no -k necessario)
curl -v https://test-nginx.300510300.xyz/
curl -v https://test-nginx-another.300510300.xyz/

# Verifica redirect HTTP → HTTPS
curl -I http://test-nginx.300510300.xyz/
# Dovresti vedere: HTTP/1.1 308 Permanent Redirect
```

**3. Verifica certificato con OpenSSL:**
```bash
echo | openssl s_client -servername test-nginx.300510300.xyz \
  -connect test-nginx.300510300.xyz:443 2>/dev/null | \
  openssl x509 -noout -issuer -subject -dates

# Output atteso:
# issuer=C = US, O = Let's Encrypt, CN = R12
# subject=CN = test-nginx.300510300.xyz
# notBefore=...
# notAfter=...
```

**4. Test Load Balancing:**
```bash
# Ripeti richiesta 10 volte e controlla quale pod risponde
for i in {1..10}; do
  curl -s https://test-nginx.300510300.xyz/ | grep HELLOWORLD
done
```

**5. Test da interno cluster:**
```bash
# Crea pod temporaneo per test
sudo k3s kubectl run test-pod --image=curlimages/curl:latest --rm -it --restart=Never -- sh

# Dall'interno del pod:
curl http://nginx-red.default.svc.cluster.local/
curl http://nginx-blue.default.svc.cluster.local/
```

**6. Verifica logs:**
```bash
# Logs Ingress Controller
sudo k3s kubectl logs -n ingress-nginx -l app.kubernetes.io/component=controller --tail=50

# Logs cert-manager
sudo k3s kubectl logs -n cert-manager -l app=cert-manager --tail=50
```

**7. Verifica stato certificati:**
```bash
# Stato certificato
sudo k3s kubectl get certificate

# Dettagli certificato
sudo k3s kubectl describe certificate helloworld-tls-cert

# Verifica Secret TLS
sudo k3s kubectl get secret helloworld-tls-cert
```

---

## Portabilità

Questi manifest sono progettati per massima portabilità.

### k3s (Ambiente attuale)

**Vantaggi:**
- ServiceLB integrato (nessuna configurazione LoadBalancer richiesta)
- Lightweight (consuma meno risorse di Kubernetes completo)
- Ideale per edge computing, IoT, sviluppo locale


### Cluster Talon/Produzione

**Differenze:**
- Installare NGINX Ingress via Helm (versioning migliore)
- Configurare MetalLB per bare-metal o usare LoadBalancer cloud
- Configurare monitoring (Prometheus/Grafana)

---

## Cleanup

### Rimozione Risorse

```bash
./cleanup.sh
```

Lo script rimuove:
- Ingress resource
- Services (nginx-red, nginx-blue)
- Deployments
- ConfigMaps
- NGINX Ingress Controller (namespace ingress-nginx)

### Disinstallazione k3s

```bash
sudo /usr/local/bin/k3s-uninstall.sh
```

**ATTENZIONE**: Questo rimuove completamente k3s e tutti i dati del cluster.

