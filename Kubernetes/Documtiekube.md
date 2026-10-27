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
# TODO: inhoud plakken uit: cat ~/kube/mariadb-deployment.yaml
```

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

## Keuze 5: Role Based Access Control (RBAC)

Hoe het werkt
Kubernetes heeft geen eigen gebruikersaccounts. Een "user" is een certificaat dat ondertekend is door de CA van het cluster. De naam van de gebruiker staat in het certificaat, in het veld CN. RBAC koppelt die naam vervolgens aan een rol.

User	Rol	Binding
admin	ingebouwde cluster-admin	ClusterRoleBinding
developer	eigen ClusterRole developer: aanmaken, lezen en verwijderen, maar geen RBAC	ClusterRoleBinding
viewer	ingebouwde view: alleen lezen, en ook geen Secrets	ClusterRoleBinding



