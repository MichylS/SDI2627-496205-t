# Kubernetes Portfolio – Documentatie

## Inhoudsopgave

- [Opdracht 1 – Cluster opzetten](#opdracht-1--cluster-opzetten)
  - [VM-configuratie](#vm-configuratie)
  - [Ubuntu Server installeren](#ubuntu-server-installeren)
  - [Hostnamen instellen](#hostnamen-instellen)
  - [Swap uitschakelen](#swap-uitschakelen)
  - [Netwerkverkeer voor Kubernetes toestaan](#netwerkverkeer-voor-kubernetes-toestaan)
  - [Containerd installeren](#containerd-installeren)
  - [Kubernetes-pakketten installeren](#kubernetes-pakketten-installeren)
  - [Cluster initialiseren](#cluster-initialiseren)
  - [Kubectl instellen](#kubectl-instellen)
  - [Flannel-netwerk installeren](#flannel-netwerk-installeren)
  - [Worker-nodes toevoegen](#worker-nodes-toevoegen)
- [Portfolio opdracht](#portfolio-opdracht)
  - [Stap 1: Kubernetes cluster opzetten](#stap-1-kubernetes-cluster-opzetten)
  - [Stap 2: NGINX Deployment maken](#stap-2-nginx-deployment-maken)
  - [Stap 3: NGINX Service configureren](#stap-3-nginx-service-configureren)
  - [Stap 4: Apache-webservers toevoegen](#stap-4-apache-webservers-toevoegen)
  - [Stap 5: Database + Adminer in aparte namespace](#stap-5-database--adminer-in-aparte-namespace)
- [Keuzeopdrachten](#keuzeopdrachten)
  - [Voorbereiding](#voorbereiding)
  - [Keuze 1A: Helm chart](#keuze-1a-helm-chart)
  - [Keuze 1B: Jinja templating](#keuze-1b-jinja-templating)
  - [Keuze 2: GitOps met ArgoCD](#keuze-2-gitops-met-argocd)
  - [Keuze 3: NetworkPolicies](#keuze-3-networkpolicies)
  - [Keuze 5: Role Based Access Control (RBAC)](#keuze-5-role-based-access-control-rbac)

---

# Opdracht 1 – Cluster opzetten

## VM-configuratie

| Instelling | VM 801        | VM 802      | VM 803      |
|------------|---------------|-------------|-------------|
| Hostnaam   | k8s-control   | k8s-worker1 | k8s-worker2 |
| Rol        | Control plane | Worker 1    | Worker 2    |
| IP-adres   | 10.24.20.51   | 10.24.20.52 | 10.24.20.53 |
| CPU        | 2 cores       | 1 core      | 1 core      |
| RAM        | 2 GB          | 3 GB        | 3 GB        |
| Disk       | 25 GB         | 25 GB       | 25 GB       |

Script gedraaid, daarna de IP-adressen ingesteld.

## Ubuntu Server installeren

Begin met VM 801 (k8s-control).

1. Selecteer VM 801 in Proxmox en klik op **Start**.
2. Open **Console**.
3. Kies **Try or Install Ubuntu Server**.
4. Doorloop de taal-, toetsenbord- en installatie-instellingen.
5. Bij de netwerkconfiguratie stel je IPv4 handmatig in.

### Probleem: VM bleef naar de installer gaan

Oplossing in de Proxmox-webinterface:

1. Selecteer VM 801.
2. Open **Hardware**.
3. Selecteer **CD/DVD Drive** en klik op **Edit**.
4. Kies **Do not use any media** en bevestig.

Daarna:

1. Ga naar **Options**.
2. Open **Boot Order**.
3. Zet de virtuele harde schijf (scsi0) bovenaan en schakel de cd-rom (ide2) uit als bootoptie.
4. Start de VM opnieuw.

De bootvolgorde kan ook via de Proxmox-shell:

```bash
qm set 801 --boot order=scsi0
```

Resultaat: alle VM's staan.

## Hostnamen instellen

Als de IP-adressen kloppen, stel je de hostnamen in. Voer op iedere VM het bijbehorende commando uit.

```bash
# Op VM 801
sudo hostnamectl set-hostname k8s-control
# Op VM 802
sudo hostnamectl set-hostname k8s-worker1
# Op VM 803
sudo hostnamectl set-hostname k8s-worker2
```

Hosts toevoegen:

```bash
sudo nano /etc/hosts
```

In deze fase:

1. Swap uitschakelen en netwerkmodules configureren.
2. Containerd installeren en instellen.
3. Kubernetes-pakketten installeren.
4. Daarna de control plane op VM 801 opzetten.

## Swap uitschakelen

```bash
sudo swapoff -a
sudo sed -i '/\sswap\s/s/^/#/' /etc/fstab
```

**Waarom:** de kubelet gaat er standaard van uit dat swap uit staat (`failSwapOn: true`). Staat swap aan, dan start de kubelet niet goed en blijft je node `NotReady`. Kubernetes wil bovendien zelf de resourceverdeling bepalen; swap maakt dat onvoorspelbaar.

```text
kubectl  →  API-server / control plane  →  kubelet (op de node)  →  containerd  →  container
```

## Netwerkverkeer voor Kubernetes toestaan

```bash
cat <<'EOF' | sudo tee /etc/sysctl.d/k8s.conf
net.ipv4.ip_forward = 1
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
EOF

sudo sysctl --system
```

## Containerd installeren

Voer op alle drie de VM's het volgende blok uit via SSH.

```bash
sudo apt update
sudo apt install -y containerd

sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml > /dev/null

sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' \
  /etc/containerd/config.toml

sudo systemctl enable --now containerd
sudo systemctl restart containerd
```

**Waarom zetten we SystemdCgroup op true?**
Kubernetes en containerd moeten hun resourcebeheer op elkaar afstemmen. De systemd-cgroupdriver is de aanbevolen configuratie voor systemen die systemd gebruiken en cgroup v2 draaien.

## Kubernetes-pakketten installeren

Voer de volgende opdrachten op alle drie de VM's uit via SSH. We gebruiken Kubernetes v1.36 en de officiële repository voor die versie. De repository bevat de pakketten kubelet, kubeadm en kubectl.

```bash
sudo apt update
sudo apt install -y apt-transport-https ca-certificates curl gpg

sudo mkdir -p -m 755 /etc/apt/keyrings

curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key \
  | sudo gpg --dearmor --yes \
  -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg

echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /' \
  | sudo tee /etc/apt/sources.list.d/kubernetes.list

# Pakketten installeren en vastzetten op deze versie
sudo apt update
sudo apt install -y kubelet kubeadm kubectl
sudo apt-mark hold kubelet kubeadm kubectl
```

## Cluster initialiseren

Op de control node (k8s-control):

```bash
sudo kubeadm init \
  --apiserver-advertise-address=10.24.20.51 \
  --pod-network-cidr=10.244.0.0/16
```

**Wat doet dit?**

- `kubeadm init` maakt de eerste Kubernetes-node en het control plane aan.
- `--apiserver-advertise-address` geeft aan op welk IP-adres de andere nodes de Kubernetes API kunnen bereiken.
- `--pod-network-cidr` reserveert het netwerkbereik voor Pods; we gebruiken dit voor de Flannel-netwerkplugin.

Output:

```text
Your Kubernetes control-plane has initialized successfully!

To start using your cluster, you need to run the following as a regular user:

  mkdir -p $HOME/.kube
  sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
  sudo chown $(id -u):$(id -g) $HOME/.kube/config

Alternatively, if you are the root user, you can run:

  export KUBECONFIG=/etc/kubernetes/admin.conf

You should now deploy a pod network to the cluster.
Run "kubectl apply -f [podnetwork].yaml" with one of the options listed at:
  https://kubernetes.io/docs/concepts/cluster-administration/addons/

Then you can join any number of worker nodes by running the following on each as root:

kubeadm join 10.24.20.51:6443 --token <token> \
        --discovery-token-ca-cert-hash sha256:<hash>
```

## Kubectl instellen

Doe dit alleen als `kubeadm init` succesvol is afgerond. Gebruik hiervoor je normale SSH-gebruiker op k8s-control:

```bash
mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown "$(id -u):$(id -g)" $HOME/.kube/config
```

Hiermee krijgt kubectl de configuratie en certificaten die nodig zijn om met het cluster te communiceren. Het bestand bevat beheerdersrechten; deel het dus niet met anderen.

## Flannel-netwerk installeren

Flannel zorgt ervoor dat Pods op verschillende nodes met elkaar kunnen communiceren. We gebruiken hiervoor hetzelfde netwerkbereik als bij `kubeadm init`: `10.244.0.0/16`.

```bash
kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
```

> Later vervangen door **Canal** (Flannel + Calico), omdat Flannel zelf geen NetworkPolicies uitvoert. Zie [Keuze 3: NetworkPolicies](#keuze-3-networkpolicies).

## Worker-nodes toevoegen

Op k8s-control genereer je een join-commando:

```bash
sudo kubeadm token create --print-join-command
```

```text
kubeadm join 10.24.20.51:6443 --token <token> --discovery-token-ca-cert-hash sha256:<hash>
```

Dit commando is uitgevoerd op worker 1 en worker 2.

---

# Portfolio opdracht

## Stap 1: Kubernetes cluster opzetten

**Doel:** Cluster draaien op minimaal 1 control plane en 2 worker nodes.

**Acties:**

1. Creëer drie VM's (Proxmox of andere virtualisatie).
2. Installeer Kubernetes via `kubeadm`.
3. Initieer de control plane node en voeg de worker nodes toe.
4. Installeer een netwerk-plugin (bijvoorbeeld Calico of Flannel).

### Te laten zien

- `kubectl get nodes` – alle nodes moeten `Ready` zijn.
- Screenshot van cluster status.

![Cluster status](image.png)

### Documentatie

#### Rollen van control plane en worker nodes

**De control plane = de baas / het brein**

De control plane is de manager van het cluster. Die draait op één node (k8s-control / VM 801) en regelt alles:

- **API-server:** het "loket" waar alles binnenkomt. Als je `kubectl` typt, praat je met de API-server.
- **etcd:** de database van het cluster. Hier staat alle configuratie in (welke nodes er zijn, welke Pods moeten draaien, etc.).
- **scheduler:** kijkt waar een Pod het beste heen kan en wijst een worker node aan.
- **controller-manager:** houdt continu in de gaten of de werkelijkheid klopt met wat je wilt. Wijkt het af, dan grijpt hij in (bijv. een Pod opnieuw starten).

Kort gezegd: de control plane bepaalt wát er moet gebeuren, maar doet het zelf niet.

**De worker nodes = de doeners**

De worker nodes (VM 802 en 803) doen het echte werk:

- Ze draaien de containers (via containerd).
- Op elke worker draait een **kubelet**: die luistert naar de control plane en zorgt dat de Pods op die node echt starten.
- **kube-proxy** regelt het netwerk op de node zodat Services bereikbaar zijn.

Kort gezegd: de workers voeren uit wat de control plane zegt.

#### Waarom minimaal 2 workers?

- **Als er 1 worker uitvalt, draait de app nog.** Met 1 worker betekent een crash of reboot dat alle Pods weg zijn. Met 2 workers kan Kubernetes de Pods verplaatsen naar de andere node. Dit is het hele punt van Kubernetes: hoge beschikbaarheid (High Availability).
- **Je kunt laten zien dat scheduling werkt.** Met 2 workers kiest Kubernetes zelf waar een Pod komt te staan, en worden Pods herverdeeld als je een node wegneemt.
- **Rolling updates en onderhoud worden mogelijk.** Je kunt één node leeg laten lopen (drainen) en onderhoud doen terwijl de andere node de app draait. Met 1 worker kan dat niet zonder downtime.
- **Het netwerk tussen nodes wordt echt getest.** Een Pod op node A moet kunnen praten met een Pod op node B. Dat regelen de netwerkplugin (Flannel) en de `--pod-network-cidr`. Met 1 worker test je dat nooit.

---

## Stap 2: NGINX Deployment maken

**Doel:** NGINX pods draaien en beheren via een Deployment.

**Acties:**

1. Maak een NGINX Deployment met `x` replicas.
2. Controleer status van Deployment en Pods via `kubectl get deployments` en `kubectl get pods`.

### Uitvoering

Namespace aanmaken (op k8s-control):

```bash
kubectl create namespace web
```

NGINX Deployment aanmaken:

```bash
kubectl create deployment nginx --image=nginx:stable --replicas=2 --namespace=web
```

Dit maakt twee NGINX-Pods. Kubernetes verdeelt ze over de beschikbare nodes.

### Te laten zien

Output van `kubectl describe deployment nginx -n web`:

```text
Name:                   nginx
Namespace:              web
CreationTimestamp:      Thu, 22 Oct 2026 18:58:24 +0000
Labels:                 app=nginx
Annotations:            deployment.kubernetes.io/revision: 1
Selector:               app=nginx
Replicas:               2 desired | 2 updated | 2 total | 2 available | 0 unavailable
StrategyType:           RollingUpdate
MinReadySeconds:        0
RollingUpdateStrategy:  25% max unavailable, 25% max surge
Pod Template:
  Labels:  app=nginx
  Containers:
   nginx:
    Image:         nginx:stable
    Port:          <none>
    Host Port:     <none>
    Environment:   <none>
    Mounts:        <none>
  Volumes:         <none>
  Node-Selectors:  <none>
  Tolerations:     <none>
Conditions:
  Type           Status  Reason
  ----           ------  ------
  Available      True    MinimumReplicasAvailable
  Progressing    True    NewReplicaSetAvailable
OldReplicaSets:  <none>
NewReplicaSet:   nginx-dc7b954b5 (2/2 replicas created)
Events:
  Type    Reason             Age    From                   Message
  ----    ------             ----   ----                   -------
  Normal  ScalingReplicaSet  3m13s  deployment-controller  Scaled up replica set nginx-dc7b954b5 from 0 to 2
```

Output van `kubectl get pods -o wide -n web`:

```text
NAME                    READY   STATUS    RESTARTS   AGE     IP           NODE          NOMINATED NODE   READINESS GATES
nginx-dc7b954b5-7t9rh   1/1     Running   0          4m31s   10.244.3.2   k8s-worker2   <none>           <none>
nginx-dc7b954b5-ttr22   1/1     Running   0          4m31s   10.244.1.2   k8s-worker1   <none>           <none>
```

### Documentatie

#### Waarom 2 replicas?

Ik heb twee replicas gekozen om de beschikbaarheid te verbeteren en te laten zien hoe Kubernetes meerdere instanties van dezelfde applicatie beheert. De Pods draaien op verschillende worker-nodes. Hierdoor is de applicatie minder afhankelijk van één worker-node. Een Deployment biedt bovendien automatische vervanging van uitgevallen Pods en ondersteunt updates.

#### Voordeel van een Deployment t.o.v. losse Pods

- **Losse Pod:** je maakt hem aan met `kubectl run` of een los YAML-bestand. Crasht hij of wordt hij verwijderd, dan is hij weg. Niemand maakt hem opnieuw aan.
- **Deployment:** je zegt "ik wil 2 kopieën van deze Pod". Crasht er eentje, dan ziet de controller-manager dat en start automatisch een nieuwe op, zonder dat jij iets doet.

Met een losse Pod ben jij de beheerder. Met een Deployment is Kubernetes dat.

---

## Stap 3: NGINX Service configureren

**Doel:** NGINX bereikbaar maken via NodePort of ClusterIP.

**Acties:**

1. Maak een Service voor de NGINX Deployment (type NodePort).
2. Test via `curl http://<node-ip>:<port>` of in de browser.

### Uitvoering

```bash
kubectl expose deployment nginx \
  --name=nginx-nodeport \
  --type=NodePort \
  --port=80 \
  --target-port=80 \
  --namespace=web
```

De Service maakt poort 80 van de NGINX-Pods bereikbaar via een NodePort op de nodes. Kubernetes kiest standaard een poort uit het bereik 30000–32767.

```text
ms@k8s-control:~$ kubectl get deployments -n web
NAME    READY   UP-TO-DATE   AVAILABLE   AGE
nginx   2/2     2            2           50s
ms@k8s-control:~$ kubectl get pods -o wide -n web
NAME                    READY   STATUS    RESTARTS   AGE   IP           NODE          NOMINATED NODE   READINESS GATES
nginx-dc7b954b5-7t9rh   1/1     Running   0          50s   10.244.3.2   k8s-worker2   <none>           <none>
nginx-dc7b954b5-ttr22   1/1     Running   0          50s   10.244.1.2   k8s-worker1   <none>           <none>
ms@k8s-control:~$ kubectl get services -n web
NAME             TYPE       CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE
nginx-nodeport   NodePort   10.98.160.224   <none>        80:32759/TCP   24s
```

Test vanaf de laptop:

```text
C:\Users\michy>curl http://10.24.20.51:32759
<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
...
<h1>Welcome to nginx!</h1>
<p>If you see this page, nginx is successfully installed and working.
...
</html>
```

### Te laten zien

`kubectl get svc -n web`:

```text
NAME             TYPE       CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE
nginx-nodeport   NodePort   10.98.160.224   <none>        80:32759/TCP   7m16s
```

Screenshot van browser of curl die NGINX bereikt:

![NGINX via NodePort](image-1.png)

### Documentatie

#### Hoe een Service verkeer naar de Pods verdeelt

De Service gebruikt de labels van de Deployment om de bijbehorende Pods als endpoints te selecteren. Kubernetes-netwerkregels zorgen ervoor dat verkeer naar de Service bij een geschikte Pod terechtkomt. De Service biedt zo één stabiel toegangspunt, ook wanneer Pods opnieuw worden aangemaakt of hun IP-adres verandert.

#### Waarom NodePort handig is in een multi-node cluster

NodePort maakt de applicatie bereikbaar via het IP-adres van iedere clusternode op dezelfde toegewezen poort. Dat is handig voor een leeromgeving zonder externe load balancer. Voor productieomgevingen zijn bijvoorbeeld een Ingress-controller of een externe load balancer vaak geschikter.

---

## Stap 4: Apache-webservers toevoegen

**Doel:** Twee Apache-webservers draaien in dezelfde namespace als NGINX en zijn bereikbaar via NGINX als reverse proxy.

**Acties:**

1. Start 2 Apache Deployments.
2. Koppel ze aan de NGINX Deployment zodat NGINX verkeer naar beide Apache-pods verdeelt.
3. Test via browser of curl dat beide Apache servers bereikbaar zijn via NGINX.

### Uitvoering

We bouwen het in drie delen:

1. Twee Apache-Pods maken in dezelfde `web`-namespace.
2. Een interne Kubernetes Service maken die beide Apache-Pods kan bereiken.
3. NGINX configureren als reverse proxy en testen of de verzoeken bij beide Apache-servers aankomen.

We gebruiken een herkenbare webpagina per Pod, zodat je tijdens de demo kunt aantonen welke Apache-server het verzoek heeft verwerkt.

#### Apache Deployment

```bash
cat <<'EOF' > apache-deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: apache
  namespace: web
spec:
  replicas: 2
  selector:
    matchLabels:
      app: apache
  template:
    metadata:
      labels:
        app: apache
    spec:
      containers:
        - name: apache
          image: httpd:2.4
          ports:
            - containerPort: 80
          command: ["sh", "-c"]
          args:
            - 'echo "Apache server: $HOSTNAME" > /usr/local/apache2/htdocs/index.html && httpd-foreground'
EOF

kubectl apply -f apache-deployment.yaml
```

**Wat gebeurt hier?**

- `replicas: 2` zorgt dat Kubernetes twee Apache-Pods draait.
- De container gebruikt de officiële Apache HTTP Server-image `httpd:2.4`.
- De startopdracht schrijft de hostname van de Pod op de startpagina.
- `httpd-foreground` houdt Apache actief, zodat Kubernetes de container als draaiend kan beheren.

#### Interne Service voor Apache

NGINX heeft een stabiel adres nodig om de Apache-Pods te bereiken. Daarom maken we een ClusterIP-Service. Deze is alleen intern in het cluster bereikbaar en selecteert beide Apache-Pods op basis van het label `app: apache`.

```bash
kubectl expose deployment apache \
  --name=apache-service \
  --type=ClusterIP \
  --port=80 \
  --target-port=80 \
  --namespace=web
```

Controleer de Service en de endpoints:

```bash
kubectl get svc -n web
kubectl get endpoints apache-service -n web
```

#### NGINX configureren als reverse proxy

NGINX stuurt verzoeken naar `/` door naar `apache-service`. De interne DNS-naam van die Service is `apache-service.web.svc.cluster.local`; binnen dezelfde namespace werkt `apache-service` ook. Het bestand staat in de map `~/ngix`.

```bash
cat <<'EOF' > nginx.conf
upstream apache_backend {
    server apache-service.web.svc.cluster.local:80;
}

server {
    listen 80;

    location / {
        proxy_pass http://apache_backend;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }
}
EOF
```

ConfigMap maken van dit bestand:

```bash
kubectl create configmap nginx-config \
  --from-file=default.conf=nginx.conf \
  -n web \
  --dry-run=client -o yaml | kubectl apply -f -
```

ConfigMap koppelen aan de NGINX Deployment:

```bash
kubectl patch deployment nginx -n web --type=strategic -p '
spec:
  template:
    spec:
      volumes:
        - name: nginx-config
          configMap:
            name: nginx-config
      containers:
        - name: nginx
          volumeMounts:
            - name: nginx-config
              mountPath: /etc/nginx/conf.d/default.conf
              subPath: default.conf
'
```

> **Probleem en oplossing:** de eerste versie van `nginx.conf` bevatte `events {}` en `http {}`. Die blokken horen in het hoofdbestand `/etc/nginx/nginx.conf`, niet in `conf.d/default.conf`. Door die blokken weg te halen (de versie hierboven) en de ConfigMap opnieuw toe te passen werkte de reverse proxy. De Apache Deployment en Service konden blijven staan.

### Te laten zien

`kubectl get deployments`, `kubectl get pods`, services en endpoints:

```text
NAME     READY   UP-TO-DATE   AVAILABLE   AGE
apache   2/2     2            2           67m
nginx    2/2     2            2           84m

NAME                      READY   STATUS    RESTARTS   AGE    IP           NODE          NOMINATED NODE   READINESS GATES
apache-7966cd85bc-p4zv4   1/1     Running   0          67m    10.244.3.3   k8s-worker2   <none>           <none>
apache-7966cd85bc-sz72t   1/1     Running   0          67m    10.244.1.3   k8s-worker1   <none>           <none>
nginx-6cf7778494-656xd    1/1     Running   0          3m6s   10.244.3.5   k8s-worker2   <none>           <none>
nginx-6cf7778494-859wv    1/1     Running   0          3m4s   10.244.1.5   k8s-worker1   <none>           <none>

NAME             TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)        AGE
apache-service   ClusterIP   10.100.187.108   <none>        80/TCP         65m
nginx-nodeport   NodePort    10.98.160.224    <none>        80:32759/TCP   84m

NAME                   ADDRESSTYPE   PORTS   ENDPOINTS               AGE
apache-service-ljmqm   IPv4          80      10.244.3.3,10.244.1.3   65m
```

Screenshot van NGINX die Apache-pods serveert:

![NGINX serveert Apache](image-2.png)

### Documentatie

#### Waarom meerdere Apache-servers in dezelfde namespace?

De namespace `web` groepeert de onderdelen van dezelfde webapplicatie. De twee replicas bieden extra capaciteit en maken het mogelijk om de verdeling van verzoeken te demonstreren. Kubernetes kan een uitgevallen Pod vervangen, maar twee replicas garanderen op zichzelf geen volledige beschikbaarheid.

#### Hoe NGINX het verkeer verdeelt

NGINX stuurt verzoeken naar `apache-service`. Kubernetes gebruikt de Service-endpoints om het verkeer naar geschikte Apache-Pods te leiden. Omdat de backend meerdere replicas heeft, wordt het verkeer over beide servers verdeeld. De hostname op de Apache-pagina maakt zichtbaar welke Pod een verzoek heeft verwerkt.

---

## Stap 5: Database + Adminer in aparte namespace

**Doel:** Database en Adminer draaien in een aparte namespace met een PersistentVolumeClaim (PVC).

**Acties:**

1. Maak een aparte namespace voor de database.
2. Start een database Deployment en een Adminer Deployment in die namespace.
3. Koppel persistent storage (PVC) aan de database.
4. Test toegang tot Adminer en communicatie met de database.

### Uitvoering

#### Opslag controleren

Eerst controleren we of Kubernetes op het cluster opslag voor een PVC kan aanmaken. Een PVC werkt niet automatisch als er geen StorageClass of andere opslagvoorziening is.

```bash
kubectl get storageclass
kubectl get pv
```

```text
No resources found
No resources found
```

#### Lokale opslagvoorziening installeren

We gebruiken de Local Path Provisioner van Rancher (officiële stabiele versie van het manifest):

```bash
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.37/deploy/local-path-storage.yaml
```

Controleren of de installatie gelukt is:

```bash
kubectl get pods -n local-path-storage
kubectl get storageclass
```

#### PVC voor MariaDB

PersistentVolumeClaim van 2 GiB voor de databasebestanden:

```bash
cat <<'EOF' > database-pvc.yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: mariadb-pvc
  namespace: database
spec:
  accessModes:
    - ReadWriteOnce
  storageClassName: local-path
  resources:
    requests:
      storage: 2Gi
EOF

kubectl apply -f database-pvc.yaml
```

#### MariaDB Deployment

We gebruiken MariaDB met een interne Kubernetes-Service. De database wordt niet rechtstreeks vanaf de laptop opengesteld; Adminer verbindt er binnen het cluster mee.

Wachtwoord opslaan in een Kubernetes Secret in plaats van rechtstreeks in het Deployment-bestand:

```bash
kubectl create secret generic mariadb-secret \
  --namespace=database \
  --from-literal=MARIADB_ROOT_PASSWORD='<wachtwoord>'
```

Deployment-bestand (`~/kube/mariadb-deployment.yaml`):

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: mariadb
  namespace: database
spec:
  replicas: 1
  # Eerst de oude pod stoppen, dan pas de nieuwe starten (zie "Probleem en oplossing" hieronder)
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app: mariadb
  template:
    metadata:
      labels:
        app: mariadb
    spec:
      containers:
        - name: mariadb
          image: mariadb:11.4
          ports:
            - containerPort: 3306
          env:
            # Root-wachtwoord uit de Secret, niet hardcoded in dit bestand
            - name: MARIADB_ROOT_PASSWORD
              valueFrom:
                secretKeyRef:
                  name: mariadb-secret
                  key: MARIADB_ROOT_PASSWORD
          volumeMounts:
            # Databasebestanden op de PVC, zodat ze een herstart overleven
            - name: database-storage
              mountPath: /var/lib/mysql
          # Pod krijgt pas verkeer als MariaDB echt antwoordt
          readinessProbe:
            exec:
              command:
                - sh
                - -c
                - mariadb-admin ping -h 127.0.0.1 --silent
            initialDelaySeconds: 10
            periodSeconds: 5
      volumes:
        - name: database-storage
          persistentVolumeClaim:
            claimName: mariadb-pvc
```

```bash
kubectl apply -f mariadb-deployment.yaml
```

**Wat gebeurt hier?**

- Het root-wachtwoord komt uit de Secret `mariadb-secret` via `secretKeyRef`.
- `/var/lib/mysql` (waar MariaDB zijn data opslaat) staat op de PVC `mariadb-pvc`.
- De `readinessProbe` zorgt dat de Service pas verkeer naar de pod stuurt als MariaDB echt klaar is.

> **Probleem en oplossing (later ontdekt):** bij een `kubectl rollout restart` startte Kubernetes een nieuwe MariaDB-pod terwijl de oude nog draaide (standaardstrategie `RollingUpdate`). Beide gebruiken dezelfde PVC (ReadWriteOnce), en MariaDB zet een lock op zijn databestanden. De nieuwe pod kwam daardoor in `CrashLoopBackOff`, en de oude werd pas gestopt als de nieuwe draaide: ze wachtten op elkaar.
>
> Oplossing: strategie `Recreate`, waarbij eerst de oude pod stopt en daarna pas de nieuwe start. De data staat op de PVC en blijft behouden.
>
> ```bash
> kubectl patch deployment mariadb -n database --type=merge \
>   -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
> ```
>
> In `mariadb-deployment.yaml` toegevoegd onder `replicas: 1`:
>
> ```yaml
>   strategy:
>     type: Recreate
> ```

Interne Service:

```bash
kubectl expose deployment mariadb \
  --name=mariadb-service \
  --type=ClusterIP \
  --port=3306 \
  --target-port=3306 \
  --namespace=database
```

Status controleren:

```bash
kubectl get pods -n database
kubectl get deployments -n database
kubectl get pvc -n database
kubectl get services -n database
```

#### Adminer installeren

```bash
cat <<'EOF' > adminer-deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: adminer
  namespace: database
spec:
  replicas: 1
  selector:
    matchLabels:
      app: adminer
  template:
    metadata:
      labels:
        app: adminer
    spec:
      containers:
        - name: adminer
          image: adminer:latest
          ports:
            - containerPort: 8080
          env:
            - name: ADMINER_DEFAULT_SERVER
              value: mariadb-service
EOF

kubectl apply -f adminer-deployment.yaml
```

Adminer gebruikt poort 8080. De omgevingsvariabele stelt `mariadb-service` in als standaard databaseserver.

Service om Adminer te bereiken via een NodePort:

```bash
kubectl expose deployment adminer \
  --name=adminer-service \
  --type=NodePort \
  --port=8080 \
  --target-port=8080 \
  --namespace=database
```

Openen via `http://10.24.20.51:32761/` met:

| Veld           | Waarde                 |
|----------------|------------------------|
| Systeem        | MySQL                  |
| Server         | mariadb-service        |
| Gebruikersnaam | root                   |
| Wachtwoord     | (uit `mariadb-secret`) |
| Database       | leeg laten             |

![Adminer login](image-3.png)
![Adminer verbonden met MariaDB](image-4.png)

### Te laten zien

`kubectl get ns`, `kubectl get all -n database` en `kubectl get pvc -n database`:

```text
NAME                 STATUS   AGE
database             Active   39m
default              Active   41h
kube-flannel         Active   41h
kube-node-lease      Active   41h
kube-public          Active   41h
kube-system          Active   41h
local-path-storage   Active   27m
web                  Active   41h

NAME                           READY   STATUS    RESTARTS   AGE
pod/adminer-86f5d5f866-xqhrv   1/1     Running   0          2m17s
pod/mariadb-5546769757-5mv4r   1/1     Running   0          20m

NAME                      TYPE        CLUSTER-IP      EXTERNAL-IP   PORT(S)          AGE
service/adminer-service   NodePort    10.100.96.117   <none>        8080:32761/TCP   117s
service/mariadb-service   ClusterIP   10.103.43.239   <none>        3306/TCP         20m

NAME                      READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/adminer   1/1     1            1           2m17s
deployment.apps/mariadb   1/1     1            1           20m

NAME                                 DESIRED   CURRENT   READY   AGE
replicaset.apps/adminer-86f5d5f866   1         1         1       2m17s
replicaset.apps/mariadb-5546769757   1         1         1       20m

NAME          STATUS   VOLUME                                     CAPACITY   ACCESS MODES   STORAGECLASS   VOLUMEATTRIBUTESCLASS   AGE
mariadb-pvc   Bound    pvc-f2cd2c0c-c75d-486f-95f1-b61e98e7e5b0   2Gi        RWO            local-path     <unset>                 24m

NAME         PROVISIONER             RECLAIMPOLICY   VOLUMEBINDINGMODE      ALLOWVOLUMEEXPANSION   AGE
local-path   rancher.io/local-path   Delete          WaitForFirstConsumer   false                  27m
```

### Documentatie

#### Hoe namespaces isolatie bieden

Een namespace is een logische map binnen het Kubernetes-cluster. Je stopt daar resources in (pods, services, PVC's, enz.) en houdt ze gescheiden van de rest.

- **Objecten leven in een namespace.** Een pod, service of PVC hoort bij één namespace.
- **Dezelfde naam mag dubbel voorkomen.** Je kunt in namespace `database` een service `db` hebben en in namespace `webshop` ook. Geen conflict.
- **Overzicht.** `kubectl get pods -n database` laat alleen de pods van die namespace zien.
- **RBAC per namespace.** Je kunt een student/team alleen rechten geven in bijvoorbeeld namespace `webshop`, en niet in `database`.
- **ResourceQuota per namespace.** Je kunt per namespace een maximum zetten op CPU, memory of aantal pods.

Gebruikers, namen, rechten en quota zijn dus per namespace geregeld.

> Let op: namespaces blokkeren standaard **geen netwerkverkeer**. Daarvoor zijn NetworkPolicies nodig.

#### Waarom een PVC belangrijk is

Een pod is vluchtig. Als een pod crasht, opnieuw wordt gestart of naar een andere node wordt verplaatst, is alles wat alleen in de pod zelf stond weg. Voor een database is dat een ramp: dan ben je de tabellen en data kwijt.

Met een PVC (PersistentVolumeClaim) vraag je opslag aan die blijft bestaan, los van de pod. Die opslag wordt gekoppeld aan een PersistentVolume (PV). De pod mount die opslag, maar de data leeft daarbuiten.

---

# Keuzeopdrachten

## Voorbereiding

De root-schijf van de VM's was maar 12 GB (Ubuntu gebruikt bij LVM standaard de helft van de disk). Om verder te gaan is het root-volume op alle drie de VM's vergroot:

```bash
# Toon de volume group; kolom VFree = ongebruikte ruimte
sudo vgs
# Geef alle vrije ruimte aan het root-volume en vergroot het bestandssysteem mee (-r)
sudo lvextend -r -l +100%FREE /dev/mapper/ubuntu--vg-ubuntu--lv
# Controleer: Size hoort nu ongeveer 23-24G te zijn
df -h /
```

Helm installeren op k8s-control:

```bash
# Download en draai het officiële installatiescript van Helm 3
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
helm version
```

> **Helm en Jinja apart:** Helm gebruikt Go-templates, geen Jinja. De syntax (`{{ .Values.x }}`) lijkt er sterk op, maar het zijn verschillende tools. Daarom zijn ze als twee aparte projecten uitgewerkt: A (Helm) en B (Jinja).

## Keuze 1A: Helm chart

**Doel:** Een eigen Helm chart voor NGINX, die met andere values zowel een dev- als een prod-omgeving installeert.

**Opdracht:**

- Maak een Helm chart voor de webapps.
- **Laat zien:** Helm chart structuur + `helm install` output.
- **Documenteer:** Hoe templating helpt bij dev/prod verschillen.

De chart wordt geïnstalleerd in nieuwe namespaces, `helm-dev` en `helm-prod`. De bestaande `nginx` in `web` blijft staan, want die hoort bij stap 2–4. Naast de Deployment en de Service bevat de chart een kleine ConfigMap met een eigen `index.html`, zodat je in de browser ziet of je naar dev of prod kijkt.

### Chart-structuur

```text
~/helm/
├── nginx-chart/
│   ├── Chart.yaml              ← naam en versie van de chart
│   ├── values.yaml             ← standaardwaarden (dev)
│   └── templates/
│       ├── configmap.yaml      ← webpagina met omgevingsinfo
│       ├── deployment.yaml
│       └── service.yaml
└── values-prod.yaml            ← overschrijvingen voor prod
```

```bash
# Maak een map voor de chart met daarin de verplichte map templates/
mkdir -p ~/helm/nginx-chart/templates
cd ~/helm
```

#### Chart.yaml

```yaml
# apiVersion v2 = Helm 3 chart-formaat
apiVersion: v2
name: nginx-chart
description: Eigen Helm chart voor NGINX (portfolio opdracht)
type: application
# version = versie van de chart zelf, appVersion = versie van de app erin
version: 0.1.0
appVersion: "stable"
```

#### values.yaml (dev)

```yaml
# Aantal NGINX-pods
replicaCount: 1

# Welke container-image gebruikt wordt
image:
  repository: nginx
  tag: stable

# Hoe de app van buitenaf bereikbaar is
service:
  type: NodePort
  port: 80
  nodePort: 30080

# Tekst op de webpagina, zodat je ziet welke omgeving draait
environment: dev
message: "Hallo vanuit de Helm chart"
```

#### values-prod.yaml

```yaml
# Prod: meer replicas voor beschikbaarheid, eigen poort en tekst
replicaCount: 2
service:
  nodePort: 30081
environment: prod
message: "Productie-omgeving via Helm"
```

#### templates/configmap.yaml

```yaml
# Webpagina als ConfigMap; waarden tussen dubbele accolades komen uit values.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: {{ .Release.Name }}-html
  labels:
    app: {{ .Release.Name }}
data:
  index.html: |
    <h1>{{ .Values.message }}</h1>
    <p>Omgeving: {{ .Values.environment }}</p>
    <p>Release: {{ .Release.Name }} | Replicas: {{ .Values.replicaCount }}</p>
```

> **Probleem en oplossing:** in de eerste versie stond in de comment op regel 1 een lege `{{ }}`. Helm leest ook comments als template, waardoor `helm lint` faalde met `missing value for command`. Opgelost door de accolades uit de comment te halen:
>
> ```bash
> sed -i '1s/.*/# Webpagina als ConfigMap; waarden tussen dubbele accolades komen uit values.yaml/' nginx-chart/templates/configmap.yaml
> ```

#### templates/deployment.yaml

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  # Releasenaam als naam, zo kun je de chart meerdere keren installeren
  name: {{ .Release.Name }}
  labels:
    app: {{ .Release.Name }}
spec:
  replicas: {{ .Values.replicaCount }}
  selector:
    matchLabels:
      app: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app: {{ .Release.Name }}
      annotations:
        # Hash van de ConfigMap: verandert de pagina, dan herstarten de pods automatisch
        checksum/config: {{ include (print $.Template.BasePath "/configmap.yaml") . | sha256sum }}
    spec:
      containers:
        - name: nginx
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
          ports:
            - containerPort: 80
          volumeMounts:
            # Zet index.html uit de ConfigMap op de plek waar NGINX zijn pagina's zoekt
            - name: html
              mountPath: /usr/share/nginx/html
      volumes:
        - name: html
          configMap:
            name: {{ .Release.Name }}-html
```

#### templates/service.yaml

```yaml
apiVersion: v1
kind: Service
metadata:
  name: {{ .Release.Name }}-svc
spec:
  type: {{ .Values.service.type }}
  # Stuurt verkeer naar pods met hetzelfde app-label als de Deployment
  selector:
    app: {{ .Release.Name }}
  ports:
    - port: {{ .Values.service.port }}
      targetPort: 80
      {{- if eq .Values.service.type "NodePort" }}
      # Alleen invullen als het type NodePort is (if-statement in de template)
      nodePort: {{ .Values.service.nodePort }}
      {{- end }}
```

### Controleren en installeren

```bash
# Toon de structuur van de chart
find nginx-chart -type f
# Controleer de chart op fouten
helm lint nginx-chart
# Toon de YAML die Helm genereert, zonder iets te installeren
helm template nginx-dev nginx-chart

# Dev: gebruikt alleen values.yaml
helm install nginx-dev nginx-chart -n helm-dev --create-namespace
# Prod: values.yaml + overschrijvingen uit values-prod.yaml
helm install nginx-prod nginx-chart -f values-prod.yaml -n helm-prod --create-namespace

# Overzicht van alle Helm-releases en resources per omgeving
helm list -A
kubectl get all -n helm-dev
kubectl get all -n helm-prod
```

Testen vanaf de laptop:

```bash
curl http://10.24.20.51:30080
curl http://10.24.20.51:30081
```

### Te laten zien

`helm install` en `helm list -A`:

```text
NAME: nginx-dev
LAST DEPLOYED: Mon Oct 26 15:19:54 2026
NAMESPACE: helm-dev
STATUS: deployed
REVISION: 1

NAME: nginx-prod
LAST DEPLOYED: Mon Oct 26 15:19:54 2026
NAMESPACE: helm-prod
STATUS: deployed
REVISION: 1

NAME            NAMESPACE       REVISION        UPDATED                                     STATUS          CHART                   APP VERSION
nginx-dev       helm-dev        1               2026-10-26 15:19:54.083016774 +0000 UTC     deployed        nginx-chart-0.1.0       stable
nginx-prod      helm-prod       1               2026-10-26 15:19:54.86908754 +0000 UTC      deployed        nginx-chart-0.1.0       stable
```

Dezelfde chart, twee verschillende resultaten:

```text
ms@k8s-control:~/helm$ curl http://10.24.20.51:30080
<h1>Hallo vanuit de Helm chart</h1>
<p>Omgeving: dev</p>
<p>Release: nginx-dev | Replicas: 1</p>

ms@k8s-control:~/helm$ curl http://10.24.20.51:30081
<h1>Productie-omgeving via Helm</h1>
<p>Omgeving: prod</p>
<p>Release: nginx-prod | Replicas: 2</p>
```

![Helm install dev en prod](image-5.png)

### Beheer met Helm: upgrade, history en rollback

```bash
# Upgrade: schaal dev naar 2 replicas zonder YAML met de hand aan te passen
helm upgrade nginx-dev nginx-chart -n helm-dev --set replicaCount=2
# Geschiedenis van de release (revision 1 en 2)
helm history nginx-dev -n helm-dev
# Terug naar de vorige versie
helm rollback nginx-dev 1 -n helm-dev
# Controleer dat er weer 1 pod draait
kubectl get pods -n helm-dev
```

```text
Release "nginx-dev" has been upgraded. Happy Helming!
REVISION: 2

REVISION        UPDATED                         STATUS          CHART               APP VERSION     DESCRIPTION
1               Mon Oct 26 15:19:54 2026        superseded      nginx-chart-0.1.0   stable          Install complete
2               Mon Oct 26 15:20:16 2026        deployed        nginx-chart-0.1.0   stable          Upgrade complete

Rollback was a success! Happy Helming!
```

Na de rollback (history toont revision 3 "Rollback to 1", pagina toont weer "Replicas: 1"):

![Helm rollback en history](image-6.png)

### Documentatie

#### Wat er gebeurt

- **`helm install`:** Helm vult de templates in met de values en stuurt de gegenereerde YAML naar Kubernetes. Elke installatie heet een **release** en krijgt een eigen naam: `nginx-dev` en `nginx-prod`. Dev gebruikte alleen `values.yaml` (1 replica, poort 30080); prod gebruikte `values.yaml` overschreven door `values-prod.yaml` (2 replicas, poort 30081).
- **`helm upgrade --set`:** één waarde aanpassen zonder een bestand te wijzigen. Helm maakt een nieuwe revision. Omdat het aantal replicas ook op de webpagina staat, verandert de ConfigMap mee. Daardoor verandert de `checksum/config`-annotatie en vervangt Kubernetes de pods via een rolling update (nieuwe ReplicaSet-hash).
- **`helm history`:** elke wijziging staat als genummerde revision opgeslagen, zodat je altijd terug kunt.
- **`helm rollback`:** zet de release terug naar de toestand van een eerdere revision.

#### Hoe templating helpt bij dev/prod-verschillen

Helm maakt van losse YAML-bestanden één pakket (chart) met variabelen. Met dezelfde chart installeer ik dev en prod met andere instellingen (replicas, poort, tekst) via verschillende values-bestanden. Er is dus één bron voor de structuur: een fix in de template geldt meteen voor alle omgevingen. Helm houdt elke wijziging bij als revision, waardoor upgraden en terugdraaien (rollback) met één commando kan.

---

## Keuze 1B: Jinja templating

**Doel:** Een Jinja-template die Kubernetes-YAML genereert met instelbare applicatienaam, namespace, containerimage, aantal replicas en poort.

Om het verschil met Helm duidelijk te laten zien, draait dev op **nginx** en prod op **Apache (httpd)**. Beide komen uit dezelfde template.

### Projectstructuur

```text
~/jinja/
├── templates/k8s-app.yaml.j2   ← de Jinja-template
├── values/dev.yaml             ← instellingen dev
├── values/prod.yaml            ← instellingen prod
├── render.py                   ← script dat template + values combineert
└── output/                     ← gegenereerde Kubernetes-YAML
```

```bash
# Jinja2 en PyYAML via apt (Ubuntu 24.04 blokkeert pip op systeemniveau)
sudo apt update
sudo apt install -y python3-jinja2 python3-yaml

# Mappen aanmaken
mkdir -p ~/jinja/templates ~/jinja/values ~/jinja/output
cd ~/jinja
```

#### templates/k8s-app.yaml.j2

```jinja
{# Jinja-comment: verschijnt niet in de output. Genereert Namespace, Deployment en Service #}
apiVersion: v1
kind: Namespace
metadata:
  name: {{ namespace }}
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ app_name }}
  namespace: {{ namespace }}
  labels:
    app: {{ app_name }}
    # filter default: valt terug op dev als environment niet is opgegeven
    environment: {{ environment | default("dev") }}
spec:
  replicas: {{ replicas }}
  selector:
    matchLabels:
      app: {{ app_name }}
  template:
    metadata:
      labels:
        app: {{ app_name }}
    spec:
      containers:
        - name: {{ app_name }}
          image: {{ image }}
          ports:
            - containerPort: {{ port }}
{% if env_vars %}
          env:
{% for key, value in env_vars.items() %}
{# loop: maakt per item een omgevingsvariabele, naam in hoofdletters #}
            - name: {{ key | upper }}
              value: "{{ value }}"
{% endfor %}
{% endif %}
---
apiVersion: v1
kind: Service
metadata:
  name: {{ app_name }}-svc
  namespace: {{ namespace }}
spec:
  type: {{ service_type }}
  selector:
    app: {{ app_name }}
  ports:
    - port: {{ port }}
      targetPort: {{ port }}
{% if service_type == "NodePort" %}
      nodePort: {{ node_port }}
{% endif %}
```

> **Verbetering:** de loop-comment was eerst een YAML-comment (`#`) en kwam daardoor per item in de output terecht. Als Jinja-comment (`{# #}`) staat hij alleen in de template.

#### values/dev.yaml

```yaml
# Instelbare waarden voor de dev-omgeving
app_name: web-jinja
namespace: jinja-dev
environment: dev
image: nginx:stable
replicas: 1
port: 80
service_type: NodePort
node_port: 30090
env_vars:
  app_env: development
  log_level: debug
```

#### values/prod.yaml

```yaml
# Instelbare waarden voor de prod-omgeving: andere image, meer replicas
app_name: web-jinja
namespace: jinja-prod
environment: prod
image: httpd:2.4
replicas: 2
port: 80
service_type: NodePort
node_port: 30091
env_vars:
  app_env: production
  log_level: warn
```

#### render.py

```python
#!/usr/bin/env python3
# Vult de Jinja-template in met waarden uit een YAML-bestand
import sys
import yaml
from jinja2 import Environment, FileSystemLoader, StrictUndefined

# Gebruik: python3 render.py <waardenbestand> <outputbestand>
values_file, output_file = sys.argv[1], sys.argv[2]

# Lees de instelbare waarden in
with open(values_file) as f:
    values = yaml.safe_load(f)

# StrictUndefined: stopt met een fout als een variabele ontbreekt
# trim_blocks/lstrip_blocks: voorkomt lege regels door {% %}-regels
env = Environment(
    loader=FileSystemLoader("templates"),
    undefined=StrictUndefined,
    trim_blocks=True,
    lstrip_blocks=True,
)
template = env.get_template("k8s-app.yaml.j2")

# Template invullen en resultaat wegschrijven
with open(output_file, "w") as f:
    f.write(template.render(values))
print(f"Gegenereerd: {output_file}")
```

### Genereren, controleren en toepassen

```bash
# YAML genereren voor beide omgevingen
python3 render.py values/dev.yaml output/dev.yaml
python3 render.py values/prod.yaml output/prod.yaml

# Bekijk het resultaat en het verschil tussen dev en prod
cat output/dev.yaml
diff output/dev.yaml output/prod.yaml

# YAML-controle door kubectl zonder iets aan te maken
kubectl apply --dry-run=client -f output/dev.yaml
kubectl apply --dry-run=client -f output/prod.yaml

# Echt toepassen
kubectl apply -f output/dev.yaml
kubectl apply -f output/prod.yaml

# Controleer pods en services
kubectl get all -n jinja-dev
kubectl get all -n jinja-prod
```

> **Waarom `--dry-run=client`?** Met `--dry-run=server` gaf Kubernetes `namespaces "jinja-dev" not found`, omdat de namespace in een dry-run niet echt wordt aangemaakt. De client-dry-run controleert alleen de YAML-structuur.

### Te laten zien

Gegenereerde YAML (`output/dev.yaml`):

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: jinja-dev
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web-jinja
  namespace: jinja-dev
  labels:
    app: web-jinja
    # filter default: valt terug op dev als environment niet is opgegeven
    environment: dev
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web-jinja
  template:
    metadata:
      labels:
        app: web-jinja
    spec:
      containers:
        - name: web-jinja
          image: nginx:stable
          ports:
            - containerPort: 80
          env:
            - name: APP_ENV
              value: "development"
            - name: LOG_LEVEL
              value: "debug"
---
apiVersion: v1
kind: Service
metadata:
  name: web-jinja-svc
  namespace: jinja-dev
spec:
  type: NodePort
  selector:
    app: web-jinja
  ports:
    - port: 80
      targetPort: 80
      nodePort: 30090
```

Verschil tussen dev en prod (`diff`), alleen de values verschillen:

```text
<   name: jinja-dev
>   name: jinja-prod
<   namespace: jinja-dev
>   namespace: jinja-prod
<     environment: dev
>     environment: prod
<   replicas: 1
>   replicas: 2
<           image: nginx:stable
>           image: httpd:2.4
<               value: "development"
>               value: "production"
<               value: "debug"
>               value: "warn"
<   namespace: jinja-dev
>   namespace: jinja-prod
<       nodePort: 30090
>       nodePort: 30091
```

Toegepast in het cluster:

```text
namespace/jinja-dev created
deployment.apps/web-jinja created
service/web-jinja-svc created
namespace/jinja-prod created
deployment.apps/web-jinja created
service/web-jinja-svc created

service/web-jinja-svc   NodePort   10.98.168.72   <none>        80:30090/TCP
service/web-jinja-svc   NodePort   10.99.115.31   <none>        80:30091/TCP
```

Test: dev geeft NGINX, prod geeft Apache, uit dezelfde template:

```text
ms@k8s-control:~/jinja$ curl http://10.24.20.51:30090
<title>Welcome to nginx!</title>
...
ms@k8s-control:~/jinja$ curl http://10.24.20.51:30091
<title>It works! Apache httpd</title>
...
```

### Documentatie

Met Jinja2 heb ik één template (`k8s-app.yaml.j2`) gemaakt die een Namespace, Deployment en Service genereert. Applicatienaam, namespace, image, aantal replicas, poort en omgevingsvariabelen staan in aparte values-bestanden. Het script `render.py` vult de template in en schrijft geldige Kubernetes-YAML weg, die ik met `kubectl apply` toepas.

In de template gebruik ik:

- **variabelen** (`{{ }}`)
- **filters** (`default`, `upper`)
- een **if-statement** (nodePort alleen bij type NodePort)
- een **for-loop** (omgevingsvariabelen)
- **Jinja-comments** (`{# #}`), die in tegenstelling tot YAML-comments niet in de output komen

#### Helm vs. Jinja

|                       | Helm                                        | Jinja                                       |
|-----------------------|---------------------------------------------|---------------------------------------------|
| Template-taal         | Go templates                                | Jinja2 (Python)                             |
| Wat het doet          | Rendert **en** installeert, beheert release | Rendert alleen tekst; zelf `kubectl apply`  |
| Geschiedenis/rollback | Ja (`helm history` / `helm rollback`)       | Nee, alleen via Git                         |
| Gebruikt in           | Kubernetes-pakketten                        | Ansible, configbestanden, algemene tooling  |

**Overeenkomst:** beide scheiden de **structuur** (template) van de **instellingen** (values). Daardoor maak je met één template meerdere omgevingen.

---

## Keuze 2: GitOps met ArgoCD

**Doel:** ArgoCD installeren en gebruiken voor GitOps: het cluster wordt automatisch gelijk gehouden aan wat in een Git-repo staat.

**Opdracht:**

- **Laat zien:** screenshot van de ArgoCD UI met sync-status + de repo-structuur in Git.
- **Documenteer:** Hoe Git de single source of truth is.

### Opzet

ArgoCD rolt een Helm chart (zelfde opzet als [Keuze 1A](#keuze-1a-helm-chart)) uit vanuit een aparte, **publieke** Git-repo: <https://github.com/MichylS/k8s-gitops>. De schoolrepo is privé; met een aparte publieke repo heeft ArgoCD geen token nodig om de bestanden te lezen.

```text
Git-repo (k8s-gitops)  →  ArgoCD (namespace argocd)  →  cluster (namespace gitops)
   values.yaml wijzigen       ziet nieuwe commit            pods worden aangepast
```

### ArgoCD installeren

```bash
# Eigen namespace voor ArgoCD
kubectl create namespace argocd

# Officiële installatie; --server-side omdat de CRD's te groot zijn voor een gewone apply
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml

# Dex (SSO-login) en notifications zijn niet nodig: uitzetten scheelt RAM op de kleine workers
kubectl scale deployment argocd-dex-server argocd-notifications-controller -n argocd --replicas=0

kubectl get pods -n argocd
```

```text
NAME                                                READY   STATUS    RESTARTS   AGE
argocd-application-controller-0                     1/1     Running   0          12m
argocd-applicationset-controller-58bb5c7479-g492f   1/1     Running   0          12m
argocd-redis-869b85489d-q6fwm                       1/1     Running   0          12m
argocd-repo-server-5bf66565cd-j5892                 1/1     Running   0          12m
argocd-server-7474bb8f76-pglw2                      1/1     Running   0          12m
```

| Component                  | Taak                                                           |
|----------------------------|----------------------------------------------------------------|
| `argocd-server`            | Web-UI en API                                                  |
| `argocd-repo-server`       | Haalt de Git-repo op en rendert de Helm chart naar YAML        |
| `argocd-application-controller` | Vergelijkt Git met het cluster en voert de sync uit       |
| `argocd-redis`             | Cache                                                          |
| `argocd-applicationset-controller` | Genereert Applications uit templates (hier niet gebruikt) |

> **Probleem en oplossing:** bij het plakken van het installatieblok werd de output afgebroken, waardoor niet alle onderdelen zeker geïnstalleerd waren. De `apply` is idempotent: opnieuw uitvoeren maakt alleen ontbrekende onderdelen aan.

UI bereikbaar maken via een NodePort en het admin-wachtwoord opvragen:

```bash
kubectl patch svc argocd-server -n argocd -p '{"spec":{"type":"NodePort"}}'
kubectl get svc argocd-server -n argocd
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

```text
NAME            TYPE       CLUSTER-IP     EXTERNAL-IP   PORT(S)                      AGE
argocd-server   NodePort   10.98.140.78   <none>        80:32079/TCP,443:31055/TCP   5m3s
<wachtwoord>
```

De UI is bereikbaar op `https://10.24.20.51:31055` (gebruiker `admin`, zelfondertekend certificaat).

### Repo-structuur in Git

```text
k8s-gitops/
├── README.md
├── apps/
│   └── nginx-gitops/           ← Helm chart die ArgoCD uitrolt
│       ├── Chart.yaml
│       ├── values.yaml         ← hier pas je de app aan (replicas, tekst, poort)
│       └── templates/
│           ├── configmap.yaml
│           ├── deployment.yaml
│           └── service.yaml
└── argocd/
    └── nginx-gitops-app.yaml   ← ArgoCD Application: koppelt apps/nginx-gitops aan namespace gitops
```

#### values.yaml

```yaml
# Pas deze waarden aan in Git; ArgoCD zet de wijziging automatisch door naar het cluster

# Aantal NGINX-pods
replicaCount: 1

# Welke container-image gebruikt wordt
image:
  repository: nginx
  tag: stable

# Hoe de app van buitenaf bereikbaar is
service:
  type: NodePort
  port: 80
  nodePort: 30085

# Tekst op de webpagina, zodat je ziet welke versie uit Git draait
environment: gitops
message: "Uitgerold door ArgoCD vanuit Git"
```

#### argocd/nginx-gitops-app.yaml

```yaml
# ArgoCD Application: koppelt een map in Git aan een namespace in het cluster
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: nginx-gitops
  namespace: argocd
spec:
  project: default
  # Bron: de Helm chart in deze Git-repo
  source:
    repoURL: https://github.com/MichylS/k8s-gitops.git
    targetRevision: main
    path: apps/nginx-gitops
    helm:
      valueFiles:
        - values.yaml
  # Doel: dit cluster, namespace gitops
  destination:
    server: https://kubernetes.default.svc
    namespace: gitops
  syncPolicy:
    automated:
      # Resources die uit Git verdwijnen, worden ook uit het cluster verwijderd
      prune: true
      # Handmatige wijzigingen in het cluster worden teruggezet naar wat in Git staat
      selfHeal: true
    syncOptions:
      # Namespace aanmaken als die nog niet bestaat
      - CreateNamespace=true
```

### Application toepassen

Dit is de enige handmatige stap; alles daarna komt uit Git:

```bash
kubectl apply -f https://raw.githubusercontent.com/MichylS/k8s-gitops/main/argocd/nginx-gitops-app.yaml
kubectl get applications -n argocd
kubectl get all -n gitops
```

Direct na het aanmaken is de status nog leeg (ArgoCD moet de repo nog ophalen); enkele seconden later:

```text
NAME           SYNC STATUS   HEALTH STATUS
nginx-gitops   Synced        Healthy

NAME                                READY   STATUS    RESTARTS   AGE
pod/nginx-gitops-6b56d64d69-bb5xj   1/1     Running   0          18s

NAME                       TYPE       CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE
service/nginx-gitops-svc   NodePort   10.100.57.205   <none>        80:30085/TCP   18s

NAME                           READY   UP-TO-DATE   AVAILABLE   AGE
deployment.apps/nginx-gitops   1/1     1            1           18s
```

```text
$ curl http://10.24.20.51:30085
<h1>Uitgerold door ArgoCD vanuit Git</h1>
<p>Omgeving: gitops</p>
<p>Release: nginx-gitops | Replicas: 1</p>
```

### Te laten zien

#### ArgoCD UI met sync-status

De app `nginx-gitops` is **Healthy** en **Synced**: het cluster is gelijk aan `main` in de Git-repo (path `apps/nginx-gitops`, namespace `gitops`).

![ArgoCD UI: nginx-gitops Synced en Healthy](image-8.png)

#### Demo 1: wijziging in Git → cluster volgt automatisch

In de lokale clone van `k8s-gitops` op de laptop:

```bash
# values.yaml aanpassen: 2 replicas en nieuwe tekst
# replicaCount: 2
# message: "Versie 2 - aangepast via Git"
git add apps/nginx-gitops/values.yaml
git commit -m "nginx-gitops: 2 replicas en nieuwe tekst"
git push
```

ArgoCD controleert de repo standaard elke ~3 minuten (of direct via **Refresh** in de UI). Daarna:

```bash
kubectl get pods -n gitops
curl http://10.24.20.51:30085
```

```text
$ kubectl get pods -n gitops
NAME                            READY   STATUS    RESTARTS   AGE
nginx-gitops-59cc49c4bc-8pgbj   1/1     Running   0          12s
nginx-gitops-59cc49c4bc-k5wdw   1/1     Running   0          10s

$ curl http://10.24.20.51:30085
<h1>Versie 2 - aangepast via Git</h1>
<p>Omgeving: gitops</p>
<p>Release: nginx-gitops | Replicas: 2</p>
```

Zonder één `kubectl`- of `helm`-commando: alleen een commit in Git, en ArgoCD heeft het cluster aangepast (nieuwe ReplicaSet `59cc49c4bc`, 2 pods, nieuwe tekst).

> **Probleem en oplossing:** de eerste `git push` werd geweigerd (`rejected ... fetch first`), omdat de README op de GitHub-website was aangepast. Opgelost met `git pull` vóór het pushen. Ook hier geldt: Git is de bron, dus de lokale kopie moet eerst bijgewerkt worden.

#### Demo 2: handmatige wijziging → ArgoCD zet het terug (self-heal)

```bash
# Iemand schaalt met de hand op naar 5 pods, buiten Git om
kubectl scale deployment nginx-gitops -n gitops --replicas=5
# Binnen enkele seconden zet ArgoCD het terug naar het aantal uit Git
kubectl get pods -n gitops -w
```

Direct na het opschalen ziet ArgoCD dat het cluster afwijkt van Git: de app springt naar **OutOfSync** en start zelf een sync (**Syncing**):

![ArgoCD self-heal: OutOfSync en Syncing](image-9.png)

Een paar seconden later zijn de extra pods weg en is de app weer **Synced / Healthy**:

![ArgoCD weer Synced en Healthy](image-10.png)

```text
$ kubectl get deployment nginx-gitops -n gitops
NAME           READY   UP-TO-DATE   AVAILABLE   AGE
nginx-gitops   2/2     2            2           10m

$ kubectl get applications -n argocd
NAME           SYNC STATUS   HEALTH STATUS
nginx-gitops   Synced        Healthy
```

De handmatige `--replicas=5` is ongedaan gemaakt: het deployment staat weer op de 2 replicas uit `values.yaml`. Een wijziging die niet in Git staat, blijft niet bestaan.

### Documentatie

#### Hoe Git de single source of truth is

- **De gewenste toestand staat alleen in Git.** Hoeveel replicas, welke image, welke tekst: dat staat in `values.yaml` in de repo. Niemand hoeft `kubectl apply` te doen; ArgoCD haalt de repo op en past het cluster aan.
- **Elke wijziging is een commit.** Wie wat wanneer heeft veranderd, is terug te zien in de Git-geschiedenis. Een fout terugdraaien is een `git revert`, waarna ArgoCD het cluster vanzelf terugzet.
- **Afwijkingen worden hersteld (self-heal).** Een handmatige wijziging met `kubectl` is "drift": het cluster wijkt af van Git. ArgoCD ziet dat (status `OutOfSync`) en zet het terug. Demo 2 laat dat zien.
- **Verwijderen gaat ook via Git (prune).** Haal je een resource uit de repo, dan verwijdert ArgoCD hem ook uit het cluster. Zo blijven er geen vergeten resources achter.
- **Pull in plaats van push.** ArgoCD draait ín het cluster en haalt de wijzigingen zelf op. Er hoeven dus geen cluster-credentials (kubeconfig) in een CI-pipeline of bij ontwikkelaars te staan.

#### Relatie met Helm

ArgoCD gebruikt hier dezelfde soort Helm chart als bij Keuze 1A. Het verschil: bij Keuze 1A installeerde ik de chart met de hand met `helm install`; nu doet ArgoCD dat automatisch bij elke commit. ArgoCD rendert de chart met `helm template` en past de YAML toe, waardoor de release niet in `helm list` verschijnt maar in de ArgoCD UI.

---

## Keuze 3: NetworkPolicies

**Doel:** NetworkPolicies schrijven die voorkomen dat de database-namespace met de webserver-namespace mag communiceren.

**Opdracht:**

- **Laat zien:** YAML van de policy + test met curl/ping van de situatie vóór en na het toepassen van de policy.
- **Documenteer:** Hoe de policy heeft geholpen bij de security van het cluster.

### Voorbereiding: van Flannel naar Canal

Flannel regelt alleen het pod-netwerk en **voert NetworkPolicies niet uit**: je kunt ze aanmaken, maar ze doen niets. Daarom is Flannel vervangen door **Canal**:

| Onderdeel         | Taak                                                                  |
|-------------------|-----------------------------------------------------------------------|
| **Flannel**       | Pod-netwerk tussen de nodes (zoals voorheen, zelfde `10.244.0.0/16`)   |
| **Calico (Felix)**| Voert NetworkPolicies uit met iptables-regels op elke node            |

Voordeel: het netwerk blijft hetzelfde (geen herinstallatie van het cluster nodig), en het is lichter dan volledig Calico.

```bash
mkdir -p ~/netpol && cd ~/netpol

# Nieuwste Calico-versie opzoeken (hier: v3.33.0)
curl -s https://api.github.com/repos/projectcalico/calico/releases/latest | grep '"tag_name"'
CALICO_VERSION=v3.33.0

# Canal-manifest downloaden en controleren dat het pod-netwerk overeenkomt
curl -fsSLO https://raw.githubusercontent.com/projectcalico/calico/${CALICO_VERSION}/manifests/canal.yaml
grep -n '"Network"' canal.yaml
```

```text
100:      "Network": "10.244.0.0/16",
```

```bash
# Oude Flannel verwijderen (canal.yaml bevat zelf al Flannel)
kubectl delete -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml

# Canal installeren
kubectl apply -f canal.yaml
kubectl get pods -n kube-system -l k8s-app=canal -o wide -w
```

```text
canal-7d9jl   2/2     Running   0   56s   10.24.20.52   k8s-worker1
canal-5xn5s   2/2     Running   0   64s   10.24.20.53   k8s-worker2
canal-nkhcx   2/2     Running   0   65s   10.24.20.51   k8s-control
```

Op alle drie de VM's de oude Flannel-CNI-config verwijderd (de map is alleen voor root leesbaar):

```bash
sudo rm -f /etc/cni/net.d/10-flannel.conflist
sudo ls /etc/cni/net.d/
```

```text
10-canal.conflist  calico-kubeconfig
```

Daarna alle deployments herstart, zodat de pods hun netwerk via Canal krijgen:

```bash
kubectl rollout restart deployment -n web
kubectl rollout restart deployment -n database
kubectl rollout restart deployment -n kube-system coredns
kubectl rollout restart deployment -n helm-dev
kubectl rollout restart deployment -n helm-prod
kubectl rollout restart deployment -n jinja-dev
kubectl rollout restart deployment -n jinja-prod
kubectl rollout restart deployment -n local-path-storage
```

> Hierbij kwam het MariaDB-lockprobleem aan het licht (zie [Stap 5](#stap-5-database--adminer-in-aparte-namespace)): opgelost met de strategie `Recreate`.

### Het ontwerp

| Policy                        | Namespace | Type    | Wat het doet                                                        |
|-------------------------------|-----------|---------|---------------------------------------------------------------------|
| `deny-egress-to-database`     | web       | Egress  | Pods in `web` mogen niets in `database` bereiken; al het andere wel |
| `deny-egress-to-web`          | database  | Egress  | Pods in `database` mogen niets in `web` bereiken; al het andere wel |
| `mariadb-allow-adminer-only`  | database  | Ingress | MariaDB accepteert alleen Adminer op poort 3306                     |

**Waarom egress voor de eerste twee?** NodePort-verkeer van buitenaf (laptop → nginx, laptop → Adminer) komt binnen via het IP van een node. Een ingress-policy op de hele namespace kan dat per ongeluk blokkeren. Met egress-policies blijven nginx en Adminer bereikbaar, terwijl de twee namespaces elkaar in beide richtingen niet kunnen bereiken.

### De policies

#### web-deny-egress-to-database.yaml

```yaml
# Pods in web mogen niets in de database-namespace bereiken; al het andere mag wel
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: deny-egress-to-database
  namespace: web
spec:
  # Lege podSelector = geldt voor alle pods in deze namespace
  podSelector: {}
  policyTypes:
    - Egress
  egress:
    - to:
        # Pods in elke namespace behalve database (kube-system blijft bereikbaar voor DNS)
        - namespaceSelector:
            matchExpressions:
              - key: kubernetes.io/metadata.name
                operator: NotIn
                values: ["database"]
        # Alles buiten het pod-netwerk (nodes, API-server, internet)
        - ipBlock:
            cidr: 0.0.0.0/0
            except:
              - 10.244.0.0/16
```

#### database-deny-egress-to-web.yaml

```yaml
# Pods in database mogen niets in de web-namespace bereiken; al het andere mag wel
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: deny-egress-to-web
  namespace: database
spec:
  podSelector: {}
  policyTypes:
    - Egress
  egress:
    - to:
        # Pods in elke namespace behalve web
        - namespaceSelector:
            matchExpressions:
              - key: kubernetes.io/metadata.name
                operator: NotIn
                values: ["web"]
        # Alles buiten het pod-netwerk
        - ipBlock:
            cidr: 0.0.0.0/0
            except:
              - 10.244.0.0/16
```

#### mariadb-allow-adminer-only.yaml

```yaml
# MariaDB accepteert alleen verkeer van Adminer op poort 3306, de rest wordt geweigerd
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: mariadb-allow-adminer-only
  namespace: database
spec:
  # Geldt alleen voor de MariaDB-pod
  podSelector:
    matchLabels:
      app: mariadb
  policyTypes:
    - Ingress
  ingress:
    - from:
        # Alleen pods met label app=adminer in dezelfde namespace
        - podSelector:
            matchLabels:
              app: adminer
      ports:
        - protocol: TCP
          port: 3306
```

### Te laten zien

#### Vóór de policy

De database-namespace kan de webserver gewoon bereiken:

```text
$ kubectl run nettest -n database --rm -i --restart=Never --image=busybox:1.36 -- wget -qO- -T 3 http://apache-service.web.svc.cluster.local
Apache server: apache-7677d497b9-rbss6
```

En de web-namespace kan de database bereiken. MariaDB stuurt direct zijn begroeting met versienummer:

```bash
# sleep 2 | nc: houdt de verbinding open zodat de begroeting binnenkomt; strings filtert binaire tekens weg
kubectl run nettest -n web --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; sleep 2 | nc -w 3 mariadb-service.database.svc.cluster.local 3306 | strings'
kubectl run nettest -n web --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://mariadb-service.database.svc.cluster.local:3306; echo exit=$?'
```

```text
11.4.13-MariaDB-ubu2404
6X:V%PGS
IUQuz&K&zX)a
mysql_native_password

wget: error getting response: Connection reset by peer
exit=1
```

`Connection reset by peer` betekent dat er wél verbinding was: MariaDB verbrak hem omdat `wget` HTTP spreekt in plaats van het MySQL-protocol. Na de policy wordt dit `download timed out`: er komt dan helemaal geen verbinding meer tot stand.

#### Policies toepassen

```bash
kubectl apply -f web-deny-egress-to-database.yaml -f database-deny-egress-to-web.yaml -f mariadb-allow-adminer-only.yaml
kubectl get networkpolicy -A
```

```text
networkpolicy.networking.k8s.io/deny-egress-to-database created
networkpolicy.networking.k8s.io/deny-egress-to-web created
networkpolicy.networking.k8s.io/mariadb-allow-adminer-only created

NAMESPACE   NAME                         POD-SELECTOR   AGE
database    deny-egress-to-web           <none>         0s
database    mariadb-allow-adminer-only   app=mariadb    0s
web         deny-egress-to-database      <none>         0s
```

#### Na de policy

```bash
# database -> web
kubectl run nettest -n database --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://apache-service.web.svc.cluster.local; echo exit=$?'
# web -> database
kubectl run nettest -n web --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://mariadb-service.database.svc.cluster.local:3306; echo exit=$?'
# andere namespace -> MariaDB
kubectl run nettest -n default --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://mariadb-service.database.svc.cluster.local:3306; echo exit=$?'
# andere namespace -> web
kubectl run nettest -n default --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://apache-service.web.svc.cluster.local; echo exit=$?'
```

```text
# database -> web
wget: download timed out
exit=1
# web -> database
wget: download timed out
exit=1
# andere namespace -> MariaDB
wget: download timed out
exit=1
# andere namespace -> web
Apache server: apache-7677d497b9-rbss6
exit=0
```

De applicatie zelf werkt nog (nginx → Apache binnen `web`, en Adminer → MariaDB binnen `database`):

```text
$ curl http://10.24.20.51:32759
Apache server: apache-7677d497b9-rbss6
```

| Verkeer                    | Vóór | Na                 |
|----------------------------|------|--------------------|
| database → web             | V   |  timed out        |
| web → database             | V   |  timed out        |
| andere namespace → MariaDB | V   |  timed out        |
| andere namespace → web     | V   |  V                  |
| laptop → nginx → Apache    | V   |  V                  |
| laptop → Adminer → MariaDB | V   |  V                  |

### Documentatie

#### Hoe de policies helpen bij de security van het cluster

- **Standaard mag alles met alles praten.** Zonder NetworkPolicies kan elke pod in het cluster elke andere pod bereiken, ook over namespaces heen. Een namespace is alleen een administratieve scheiding, geen netwerkscheiding. De test vóór de policy laat dat zien: een willekeurige pod in `database` kon de webserver bereiken.
- **Beperkte schade bij een inbraak (blast radius).** De webserver is het onderdeel dat van buitenaf bereikbaar is en dus het eerst aangevallen wordt. Als een aanvaller een webpod overneemt, kan hij vanuit `web` de database niet meer bereiken. Andersom kan een gecompromitteerde database niets in `web` aanpassen of afluisteren.
- **Least privilege voor de database.** `mariadb-allow-adminer-only` is een allow-list: alleen Adminer mag op poort 3306 verbinden. Ook pods uit andere namespaces (zoals `default`, `helm-dev`) worden geweigerd. Zodra een NetworkPolicy een pod selecteert, wordt alles geweigerd wat niet expliciet is toegestaan.
- **Labels en namespaces in plaats van IP-adressen.** Pods krijgen bij elke herstart een nieuw IP. De policies gebruiken labels (`app: adminer`) en namespacenamen, dus ze blijven kloppen na een restart of herschaling.
- **De rest blijft werken.** DNS (`kube-system`), andere namespaces en verkeer van buitenaf via NodePort zijn niet geraakt. De policy blokkeert precies wat moet, en niet meer.

#### Waarom Canal nodig was

Een NetworkPolicy is alleen een "wens" in de Kubernetes-API. De netwerkplugin moet die wens uitvoeren. Flannel doet dat niet; Calico wel. Canal combineert het bestaande Flannel-netwerk met de policy-engine van Calico, zodat het cluster niet opnieuw opgebouwd hoefde te worden.

---

## Keuze 5: Role Based Access Control (RBAC)

**Doel:** Drie users aanmaken (Admin, Developer, Viewer) met elk hun eigen rechten.

| User      | Mag                                                         | Rol                                | Binding            |
|-----------|-------------------------------------------------------------|------------------------------------|--------------------|
| admin     | Alles in het cluster beheren                                | ingebouwde `cluster-admin`         | ClusterRoleBinding |
| developer | Resources aanmaken, verwijderen en lezen; geen RBAC/users   | eigen ClusterRole `developer`      | ClusterRoleBinding |
| viewer    | Alleen resources inzien, geen aanpassingen (ook geen Secrets) | ingebouwde `view`                | ClusterRoleBinding |

### Hoe users werken in Kubernetes

Kubernetes heeft geen eigen gebruikersaccounts. Een "user" is een **certificaat dat ondertekend is door de CA van het cluster**. De gebruikersnaam staat in het veld `CN` van het certificaat. RBAC koppelt die naam via een binding aan een rol:

```text
certificaat (CN=developer)  →  ClusterRoleBinding  →  ClusterRole "developer"  →  toegestane acties
```

Alle commando's zijn uitgevoerd op k8s-control in de map `~/rbac`.

### Uitvoering

#### Certificaten voor de drie users

```bash
# Werkmap voor RBAC
mkdir -p ~/rbac && cd ~/rbac

for u in admin developer viewer; do
  # Privésleutel per gebruiker
  openssl genrsa -out $u.key 2048
  # Certificaataanvraag; CN = gebruikersnaam die Kubernetes ziet
  openssl req -new -key $u.key -out $u.csr -subj "/CN=$u"
  # Laat de cluster-CA het certificaat ondertekenen (1 jaar geldig)
  sudo openssl x509 -req -in $u.csr -CA /etc/kubernetes/pki/ca.crt \
    -CAkey /etc/kubernetes/pki/ca.key -CAcreateserial -out $u.crt -days 365
done

# Bestanden terug op naam van de eigen gebruiker zetten
sudo chown $USER:$USER ~/rbac/*
```

```text
Certificate request self-signature ok
subject=CN = admin
Certificate request self-signature ok
subject=CN = developer
Certificate request self-signature ok
subject=CN = viewer
```

#### Een eigen kubeconfig per user

```bash
for u in admin developer viewer; do
  # Clustergegevens: API-server adres + CA om de server te vertrouwen
  kubectl config set-cluster kubernetes --kubeconfig=$u.kubeconfig \
    --server=https://10.24.20.51:6443 \
    --certificate-authority=/etc/kubernetes/pki/ca.crt --embed-certs=true
  # Inloggegevens: certificaat + sleutel van deze user
  kubectl config set-credentials $u --kubeconfig=$u.kubeconfig \
    --client-certificate=$u.crt --client-key=$u.key --embed-certs=true
  # Context koppelt user aan cluster en wordt standaard gebruikt
  kubectl config set-context $u --kubeconfig=$u.kubeconfig --cluster=kubernetes --user=$u
  kubectl config use-context $u --kubeconfig=$u.kubeconfig
done
```

```text
admin.crt  admin.kubeconfig  developer.key         viewer.csr
admin.csr  developer.crt     developer.kubeconfig  viewer.key
admin.key  developer.csr     viewer.crt            viewer.kubeconfig
```

De eigen `~/.kube/config` blijft ongemoeid; elke user heeft een eigen kubeconfig-bestand.

#### ClusterRole voor developer

```yaml
# Developer: resources aanmaken, lezen en verwijderen, maar géén RBAC of users beheren
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: developer
rules:
  # Basisresources (pods, services, configs, opslag, namespaces)
  - apiGroups: [""]
    resources: ["pods", "pods/log", "pods/exec", "services", "configmaps", "secrets",
                "persistentvolumeclaims", "namespaces", "endpoints", "events"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  # Workloads
  - apiGroups: ["apps"]
    resources: ["deployments", "replicasets", "statefulsets", "daemonsets"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  - apiGroups: ["batch"]
    resources: ["jobs", "cronjobs"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  # Netwerk
  - apiGroups: ["networking.k8s.io"]
    resources: ["ingresses", "networkpolicies"]
    verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
  # Nodes alleen bekijken
  - apiGroups: [""]
    resources: ["nodes"]
    verbs: ["get", "list", "watch"]
  # Bewust GEEN rbac.authorization.k8s.io en certificates.k8s.io -> geen rollen/users beheren
```

```bash
kubectl apply -f developer-clusterrole.yaml
```

#### Bindings (user koppelen aan rol)

```yaml
# Admin: ingebouwde cluster-admin, mag alles
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: admin-binding
subjects:
  - kind: User
    name: admin
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: cluster-admin
  apiGroup: rbac.authorization.k8s.io
---
# Developer: eigen ClusterRole, in alle namespaces
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: developer-binding
subjects:
  - kind: User
    name: developer
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: developer
  apiGroup: rbac.authorization.k8s.io
---
# Viewer: ingebouwde view, alleen lezen
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: viewer-binding
subjects:
  - kind: User
    name: viewer
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: view
  apiGroup: rbac.authorization.k8s.io
```

```bash
kubectl apply -f rbac-bindings.yaml
```

```text
clusterrole.rbac.authorization.k8s.io/developer created
clusterrolebinding.rbac.authorization.k8s.io/admin-binding created
clusterrolebinding.rbac.authorization.k8s.io/developer-binding created
clusterrolebinding.rbac.authorization.k8s.io/viewer-binding created
```

### Te laten zien

#### `kubectl get clusterroles` en `kubectl get clusterrolebindings`

```bash
# De opdracht noemt "clusterbindings"; het echte commando is clusterrolebindings
kubectl get clusterroles | grep -E "NAME|cluster-admin|developer|^view"
kubectl get clusterrolebindings | grep -E "NAME|admin-binding|developer-binding|viewer-binding"
```

```text
NAME                 CREATED AT
cluster-admin        2026-10-22T18:24:36Z
developer            2026-10-26T16:02:32Z
view                 2026-10-22T18:24:36Z

NAME                ROLE                        AGE
admin-binding       ClusterRole/cluster-admin   9s
developer-binding   ClusterRole/developer       9s
viewer-binding      ClusterRole/view            9s
```

![Clusterroles en clusterrolebindings](image-7.png)

#### Elke user kan alleen zijn toegewezen rechten uitvoeren

**Admin** mag alles, ook RBAC beheren:

```text
$ kubectl --kubeconfig=admin.kubeconfig get nodes
NAME          STATUS   ROLES           AGE     VERSION
k8s-control   Ready    control-plane   3d21h   v1.36.5
k8s-worker1   Ready    <none>          3d21h   v1.36.5
k8s-worker2   Ready    <none>          3d21h   v1.36.5

$ kubectl --kubeconfig=admin.kubeconfig auth can-i create clusterrolebindings
yes
```

**Developer** mag aanmaken, lezen en verwijderen:

```text
$ kubectl --kubeconfig=developer.kubeconfig create namespace rbac-test
namespace/rbac-test created
$ kubectl --kubeconfig=developer.kubeconfig create deployment test-app --image=nginx:stable -n rbac-test
deployment.apps/test-app created
$ kubectl --kubeconfig=developer.kubeconfig get pods -n rbac-test
NAME                        READY   STATUS              RESTARTS   AGE
test-app-55c58459f5-fvsfg   0/1     ContainerCreating   0          0s
$ kubectl --kubeconfig=developer.kubeconfig delete deployment test-app -n rbac-test
deployment.apps "test-app" deleted from rbac-test namespace
```

...maar kan zichzelf geen extra rechten geven:

```text
$ kubectl --kubeconfig=developer.kubeconfig create clusterrolebinding hack --clusterrole=cluster-admin --user=developer
error: failed to create clusterrolebinding: clusterrolebindings.rbac.authorization.k8s.io is forbidden: User "developer" cannot create resource "clusterrolebindings" in API group "rbac.authorization.k8s.io" at the cluster scope
```

**Viewer** mag lezen:

```text
$ kubectl --kubeconfig=viewer.kubeconfig get pods -n web
NAME                      READY   STATUS    RESTARTS   AGE
apache-7966cd85bc-p4zv4   1/1     Running   0          3d20h
apache-7966cd85bc-sz72t   1/1     Running   0          3d20h
nginx-6cf7778494-656xd    1/1     Running   0          3d19h
nginx-6cf7778494-859wv    1/1     Running   0          3d19h
```

...maar niets verwijderen en geen Secrets inzien:

```text
$ kubectl --kubeconfig=viewer.kubeconfig delete pod -n web --all
Error from server (Forbidden): pods "apache-7966cd85bc-p4zv4" is forbidden: User "viewer" cannot delete resource "pods" in API group "" in the namespace "web"
...
$ kubectl --kubeconfig=viewer.kubeconfig get secrets -n database
Error from server (Forbidden): secrets is forbidden: User "viewer" cannot list resource "secrets" in API group "" in the namespace "database"
```

**Overzicht met `kubectl auth can-i`:**

```bash
for u in admin developer viewer; do
  echo "== $u =="
  echo -n "pods aanmaken:     "; kubectl --kubeconfig=$u.kubeconfig auth can-i create pods -n web
  echo -n "pods verwijderen:  "; kubectl --kubeconfig=$u.kubeconfig auth can-i delete pods -n web
  echo -n "rolebinding maken: "; kubectl --kubeconfig=$u.kubeconfig auth can-i create rolebindings -n web
done
```

| User      | pods aanmaken | pods verwijderen | rolebinding maken |
|-----------|---------------|------------------|-------------------|
| admin     | yes           | yes              | yes               |
| developer | yes           | yes              | **no**            |
| viewer    | **no**        | **no**           | **no**            |

Opruimen van de testnamespace (als admin):

```bash
kubectl delete namespace rbac-test
```

### Documentatie

#### Role vs. ClusterRole, RoleBinding vs. ClusterRoleBinding

|                    | Geldt voor              | Voorbeeld                                   |
|--------------------|-------------------------|---------------------------------------------|
| Role               | één namespace           | rechten binnen alleen `web`                 |
| ClusterRole        | hele cluster / herbruikbaar | `developer`, `view`, `cluster-admin`    |
| RoleBinding        | koppelt rol in één namespace | developer alleen in `web`              |
| ClusterRoleBinding | koppelt rol clusterbreed | developer in alle namespaces               |

Een ClusterRole is een herbruikbare "lijst met rechten". **Waar** die rechten gelden, bepaalt de binding.

#### De Developer toegang geven tot één specifieke namespace

In deze opdracht heeft de developer rechten in alle namespaces (ClusterRoleBinding). Wil je de developer alleen in bijvoorbeeld namespace `web` laten werken, dan vervang je de ClusterRoleBinding door een **RoleBinding in die namespace**, die naar dezelfde ClusterRole verwijst:

```yaml
# Developer krijgt de rechten uit ClusterRole "developer", maar ALLEEN in namespace web
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: developer-web
  namespace: web
subjects:
  - kind: User
    name: developer
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: developer
  apiGroup: rbac.authorization.k8s.io
```

```bash
# Clusterbrede binding weghalen en de namespace-binding toepassen
kubectl delete clusterrolebinding developer-binding
kubectl apply -f developer-web-rolebinding.yaml

# Controle: wel in web, niet in database
kubectl --kubeconfig=developer.kubeconfig auth can-i create deployments -n web       # yes
kubectl --kubeconfig=developer.kubeconfig auth can-i create deployments -n database  # no
```

Het voordeel: de rol hoeft maar één keer gedefinieerd te worden. Per team of namespace maak je alleen een RoleBinding. Zo past het **least privilege**-principe: iedereen krijgt alleen de rechten die nodig zijn, op de plek waar ze nodig zijn.

#### Waarom zo ingericht

- **Admin via een ClusterRoleBinding, niet via de groep `system:masters`.** Een certificaat met `O=system:masters` heeft altijd volledige rechten en kan niet via RBAC worden ingetrokken. Een binding kun je gewoon verwijderen.
- **Developer mag geen RBAC beheren.** Anders kan de developer zichzelf `cluster-admin` geven (privilege escalation). De test met `create clusterrolebinding hack` laat zien dat dit geblokkeerd wordt.
- **Viewer gebruikt de ingebouwde `view`.** Die laat bewust geen Secrets zien, omdat daar wachtwoorden in staan (zoals `mariadb-secret`).
- **Kubeconfig-bestanden en sleutels zijn geheim.** Wie `developer.key` heeft, is de developer. Ze horen dus niet in Git.