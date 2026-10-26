# opdracht 1

Definitieve VM-configuratie
Instelling	VM 801	    VM 802	        VM 803
Hostnaam	k8s-control	k8s-worker1	    k8s-worker2
Rol	Control plane	    Worker 1        Worker 2
IP-adres	10.24.20.51	10.24.20.52	    10.24.20.53
CPU	        2 cores	             1 core	            1 core
RAM	        2 GB	3 GB	3 GB
Disk	25 GB	25 GB	25 GB

Sscript gerund nu ip isntelnen
Stap 2 — Ubuntu Server installeren
Begin met VM 801 (k8s-control).
1. Selecteer VM 801 in Proxmox en klik op Start.
2. Open Console.
3. Kies Try or Install Ubuntu Server.
4. Doorloop de taal-, toetsenbord- en installatie-instellingen.
5. Bij de netwerkconfiguratie stel je IPv4 handmatig in.

bleef naar instaler gaan

Als de installer opnieuw start
Doe dan het volgende in de Proxmox-webinterface:
1. Selecteer VM 801.
2. Open Hardware.
3. Selecteer CD/DVD Drive en klik op Edit.
4. Kies Do not use any media en bevestig.
Daarna:
1. Ga naar Options.
2. Open Boot Order.
3. Zet de virtuele harde schijf (scsi0) bovenaan en schakel de cd-rom (ide2) uit als bootoptie.
4. Start de VM opnieuw.
Je kunt de bootvolgorde ook via de Proxmox-shell instellen:
qm set 801 --boot order=scsi0

alle vm staan

Stap 3 — Hostnamen instellen
Als de IP-adressen kloppen, stel je de hostnamen in. Voer op iedere VM het bijbehorende commando uit.

Op VM 801:
sudo hostnamectl set-hostname k8s-control
Op VM 802:
sudo hostnamectl set-hostname k8s-worker1
Op VM 803:
sudo hostnamectl set-hostname k8s-worker2
host toevoegen

sudo nano /etc/hosts



We gaan in deze fase:
1. Swap uitschakelen en netwerkmodules configureren.
2. Containerd installeren en instellen.
3. Kubernetes-pakketten installeren.
4. Daarna de controlplane op VM 801 opzetten.

sudo swapoff -a
sudo sed -i '/\sswap\s/s/^/#/' /etc/fstab

Waarom: de kubelet gaat er standaard van uit dat swap uit staat (failSwapOn: true). Staat swap aan, dan start de kubelet niet goed en blijft je node NotReady. Kubernetes wil bovendien zelf de resourceverdeling bepalen; swap maakt dat onvoorspelbaar.

kubectl  →  API-server / control plane  →  kubelet (op de node)  →  containerd  →  container


5.2 Netwerkverkeer voor Kubernetes toestaan
cat <<'EOF' | sudo tee /etc/sysctl.d/k8s.conf
net.ipv4.ip_forward = 1
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
EOF

sudo sysctl --system


Voer op alle drie de VM's het volgende blok uit via SSH.

sudo apt update
sudo apt install -y containerd

sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml > /dev/null

sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' \
  /etc/containerd/config.toml

sudo systemctl enable --now containerd
sudo systemctl restart containerd


Waarom zetten we SystemdCgroup op true?

Kubernetes en containerd moeten hun resourcebeheer op elkaar afstemmen. De systemd-cgroupdriver is de aanbevolen configuratie voor systemen die systemd gebruiken en cgroup v2 draaien.


Stap 6.1 — Kubernetes-pakketten installeren
Voer de volgende opdrachten op alle drie de VM’s uit via SSH. Je mag hetzelfde blok op iedere VM uitvoeren.

We gebruiken Kubernetes v1.36 en de officiële repository voor die versie. De repository bevat de pakketten kubelet, kubeadm en kubectl. 

Kubernetes
+1

sudo apt update
sudo apt install -y apt-transport-https ca-certificates curl gpg

sudo mkdir -p -m 755 /etc/apt/keyrings

curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key \
  | sudo gpg --dearmor --yes \
  -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg

echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /' \
  | sudo tee /etc/apt/sources.list.d/kubernetes.list


nu cluster maken op control-node 

nitialiseer daarna het cluster:
sudo kubeadm init \
  --apiserver-advertise-address=10.24.20.51 \
  --pod-network-cidr=10.244.0.0/16


Wat doet dit?
- kubeadm init maakt de eerste Kubernetes-node en het control plane aan.
- --apiserver-advertise-address geeft aan op welk IP-adres de andere nodes de Kubernetes API kunnen bereiken.
- --pod-network-cidr reserveert het netwerkbereik voor Pods; we gebruiken dit voor het Flannel-netwerkplugin.

UITPUT:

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

kubeadm join 10.24.20.51:6443 --token 724xyy.paq42pzf3pe8z0ow \
        --discovery-token-ca-cert-hash sha256:3c7fd4ee3c43ff71df2b2c2c551e812f3f280872369e0dfbb523c51144aa6a99 

Stap 7.2 — Kubectl instellen
Doe dit alleen als kubeadm init succesvol is afgerond. Gebruik hiervoor je normale SSH-gebruiker op k8s-control:
mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown "$(id -u):$(id -g)" $HOME/.kube/config


Hiermee krijgt kubectl de configuratie en certificaten die nodig zijn om met je cluster te communiceren. Het bestand bevat beheerdersrechten; deel het dus niet met anderen

Stap 7.3 — Flannel-netwerk installeren
Flannel zorgt ervoor dat Pods op verschillende nodes met elkaar kunnen communiceren. We gebruiken hiervoor hetzelfde netwerkbereik als bij kubeadm init: 10.244.0.0/16

Stap 8.1 — Worker-nodes toevoegen
Op k8s-control genereer je een join-commando:
sudo kubeadm token create --print-join-command
ms@k8s-control:~$ sudo kubeadm token create --print-join-command
[sudo] password for ms: 
kubeadm join 10.24.20.51:6443 --token w1pucw.3rhmzppl2ovidad3 --discovery-token-ca-cert-hash sha256:3c7fd4ee3c43ff71df2b2c2c551e812f3f280872369e0dfbb523c51144aa6a99 

op worker 1 wn 2 gedaan

# Portfolio opdracht

## Stap 1: Kubernetes cluster opzetten (Overslaan wanneer minikube wordt gebruikt)

**Doel:** Cluster draaien op minimaal 1 controlplane en 2 worker nodes.

**Acties:**
1. Creëer drie VM’s (Proxmox of andere virtualisatie).
2. Installeer Kubernetes via `kubeadm`.
3. Initieer de controlplane node en voeg de worker nodes toe.
4. Installeer een netwerk-plugin (bijvoorbeeld Calico of Flannel).

**Te laten zien:**
* `kubectl get nodes` – alle nodes moeten `Ready` zijn.
* Screenshot van cluster status.
![alt text](image.png)



**Documentatie:**
* Beschrijving van de rollen van een controlplane en worker nodes.

 De control plane = de baas / het brein
De control plane is eigenlijk gewoon de manager van je cluster. Die draait op één node (in jouw geval k8s-control / VM 801) en regelt alles:

API-server: het "loket" waar alles binnenkomt. Als jij kubectl typt, praat je eigenlijk met de API-server.

etcd: de database van het cluster. Hier staat al je configuratie in opgeslagen (welke nodes er zijn, welke Pods moeten draaien, etc.).

scheduler: kijkt naar "waar kan deze Pod het beste heen?" en wijst een worker node aan.

controller-manager: houdt continu in de gaten of de werkelijkheid klopt met wat je wilt. Wijkt het af? Dan grijpt hij in (bijv. een Pod opnieuw starten).

Kort gezegd: de control plane bepaalt wát er moet gebeuren, maar doet het zelf niet.

De worker nodes = de doeners
De worker nodes (in jouw geval VM 802 en 803) doen het echte werk:

Ze draaien de containers (via containerd, die je in stap 5.3 hebt geïnstalleerd).

Op elke worker draait een kubelet: die luistert naar de control plane en zorgt dat de Pods op die node ook echt starten.

kube-proxy regelt het netwerk op de node zodat Services bereikbaar zijn.

Kort gezegd: de workers voeren uit wat de control plane zegt.


* Uitleg waarom minimaal 2 workers nodig zijn.

Waarom minimaal 2 workers?
Dit is een belangrijke vraag, en het antwoord heeft niks te maken met "meer is beter". Er zitten echte redenen achter:

Als er 1 worker uitvalt, draait je app nog
Met 1 worker betekent een crash of reboot van die node dat al je Pods weg zijn. Je hele applicatie ligt plat. Met 2 workers kan Kubernetes de Pods van de uitgevallen node verplaatsen naar de andere node. Je app blijft dus draaien.

Dit is precies het hele punt van Kubernetes: hoge beschikbaarheid (High Availability).

Je kunt laten zien dat scheduling echt werkt
Met 1 worker kun je niet demonstreren dat de scheduler een Pod naar een andere node verplaatst. Met 2 workers kun je laten zien dat Kubernetes zelf kiest waar een Pod komt te staan, en dat Pods netjes worden herverdeeld als je een node wegneemt.

 Rolling updates en onderhoud worden mogelijk
Wil je een node updaten of rebooten? Met 2 workers kun je de ene node leeg laten lopen (drainen), onderhoud doen, en ondertussen blijft de andere node je app draaien. Met 1 worker is dat onmogelijk zonder downtime.

Je netwerk tussen nodes wordt echt getest
Dit is misschien wel de belangrijkste voor jouw opdracht: met 2 workers moet een Pod op node A kunnen praten met een Pod op node B. Dat is precies wat je netwerkplugin (Calico/Flannel) en je --pod-network-cidr regelen. Met 1 worker test je dat nooit — alles zit dan op dezelfde machine.



## Stap 2: NGINX Deployment maken

**Doel:** NGINX pods draaien en beheren via Deployment.

**Acties:**
1. Maak een NGINX Deployment met `x` replicas.
2. Controleer status van Deployment en Pods via `kubectl get deployments` en `kubectl get pods`.

**Te laten zien:**
* Output van `kubectl describe deployment <nginx-deployment>`
 kubectl describe deployment nginx -n web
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
ms@k8s-control:~$ 


* Output van `kubectl get pods -o wide`
 kubectl get pods -o wide -n web
NAME                    READY   STATUS    RESTARTS   AGE     IP           NODE          NOMINATED NODE   READINESS GATES
nginx-dc7b954b5-7t9rh   1/1     Running   0          4m31s   10.244.3.2   k8s-worker2   <none>           <none>
nginx-dc7b954b5-ttr22   1/1     Running   0          4m31s   10.244.1.2   k8s-worker1   <none>           <none>
ms@k8s-control:~$ 




**Documentatie:**
* Redenering waarom je hebt gekozen voor `x` replicas.
Ik heb twee replicas gekozen om de beschikbaarheid te verbeteren en te laten zien hoe Kubernetes meerdere instanties van dezelfde applicatie beheert. De Pods draaien op verschillende worker-nodes. Hierdoor is de applicatie minder afhankelijk van één worker-node. Een Deployment biedt bovendien automatische vervanging van uitgevallen Pods en ondersteunt updates.

* Voordeel van Deployment t.o.v. losse Pods.
Losse Pod: je maakt hem aan met kubectl run of een los YAML-bestand. Crasht hij, of wordt hij verwijderd? Dan is hij weg. Niemand maakt hem opnieuw aan.

Deployment: je zegt "ik wil 3 kopieën van deze Pod". Crasht er eentje, dan ziet de controller-manager dat en start automatisch een nieuwe op. Zonder dat jij iets doet.

Met een losse Pod ben jij de beheerder. Met een Deployment is Kubernetes dat.


NGINX Deployment en NodePort

Voer op k8s-control uit:
kubectl create namespace web

Stap 9.2 — NGINX Deployment aanmaken
Voer uit:
kubectl create deployment nginx --image=nginx:stable --replicas=2 --namespace=web


Dit maakt twee NGINX-Pods. Kubernetes probeert ze over de beschikbare nodes te verdelen; omdat we drie nodes hebben, kunnen we straks controleren waar ze terechtkomen.

Stap 9.3 — NodePort-service aanmaken
Voer uit:
kubectl expose deployment nginx \
  --name=nginx-nodeport \
  --type=NodePort \
  --port=80 \
  --target-port=80 \
  --namespace=web


De service maakt poort 80 van de NGINX-Pods bereikbaar via een NodePort op de nodes. Kubernetes kiest standaard een poort uit het bereik 30000–32767.

ms@k8s-control:~$ kubectl get deployments -n web
kubectl get pods -o wide -n web
kubectl get services -n web
NAME    READY   UP-TO-DATE   AVAILABLE   AGE
nginx   2/2     2            2           50s
NAME                    READY   STATUS    RESTARTS   AGE   IP           NODE          NOMINATED NODE   READINESS GATES
nginx-dc7b954b5-7t9rh   1/1     Running   0          50s   10.244.3.2   k8s-worker2   <none>           <none>
nginx-dc7b954b5-ttr22   1/1     Running   0          50s   10.244.1.2   k8s-worker1   <none>           <none>
NAME             TYPE       CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE
nginx-nodeport   NodePort   10.98.160.224   <none>        80:32759/TCP   24s

testen vanaf laptop curl http://10.24.20.51:32759


--

## Stap 3: NGINX Service configureren

**Doel:** NGINX bereikbaar maken via NodePort of ClusterIP.

**Acties:**
1. Maak een Service voor de NGINX Deployment (type NodePort).
2. Test via `curl http://<node-ip>:<port>` of in browser.

C:\Users\michy>curl http://10.24.20.51:32759
<!DOCTYPE html>
<html>
<head>
<title>Welcome to nginx!</title>
<style>
html { color-scheme: light dark; }
body { width: 35em; margin: 0 auto;
font-family: Tahoma, Verdana, Arial, sans-serif; }
</style>
</head>
<body>
<h1>Welcome to nginx!</h1>
<p>If you see this page, nginx is successfully installed and working.
Further configuration is required for the web server, reverse proxy, 
API gateway, load balancer, content cache, or other features.</p>

<p>For online documentation and support please refer to
<a href="https://nginx.org/">nginx.org</a>.<br/>
To engage with the community please visit
<a href="https://community.nginx.org/">community.nginx.org</a>.<br/>
For enterprise grade support, professional services, additional 
security features and capabilities please refer to
<a href="https://f5.com/nginx">f5.com/nginx</a>.</p>

<p><em>Thank you for using nginx.</em></p>
</body>
</html>

**Te laten zien:**
* `kubectl get svc`
ms@k8s-control:~$ kubectl get svc -n web
NAME             TYPE       CLUSTER-IP      EXTERNAL-IP   PORT(S)        AGE
nginx-nodeport   NodePort   10.98.160.224   <none>        80:32759/TCP   7m16s
ms@k8s-control:~$ 
* Screenshot van browser of curl die NGINX bereikt
![alt text](image-1.png)

**Documentatie:**
* Uitleg hoe Service verkeer naar de pods verdeelt.
De Service gebruikt de labels van de Deployment om de bijbehorende Pods als endpoints te selecteren. Kubernetes-netwerkregels zorgen ervoor dat verkeer naar de Service bij een geschikte Pod terechtkomt. De Service biedt zo één stabiel toegangspunt, ook wanneer Pods opnieuw worden aangemaakt of hun IP-adres verandert.
* Waarom NodePort handig is in een multi-node cluster.
NodePort maakt de applicatie bereikbaar via het IP-adres van iedere geschikte clusternode op dezelfde toegewezen poort. Dat is handig voor een leeromgeving zonder externe load balancer. Voor productieomgevingen zijn bijvoorbeeld een Ingress-controller of een externe load balancer vaak geschikter.




## Stap 4: Apache-webservers toevoegen

**Doel:** Twee Apache-webservers draaien in dezelfde namespace als NGINX en bereikbaar via NGINX reverse proxy.

**Acties:**
1. Start 2 Apache Deployments.
2. Koppel ze aan NGINX Deployment zodat NGINX verkeer naar beide Apache-pods verdeelt.
3. Test via browser of curl dat beide Apache servers bereikbaar zijn via NGINX.

**Te laten zien:**
* `kubectl get deployments` en `kubectl get pods`

 kubectl get deployments -n web
kubectl get pods -o wide -n web
kubectl get services -n web
kubectl get endpointslices -n web \
  -l kubernetes.io/service-name=apache-service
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

* Screenshot van NGINX die Apache-pods serveert
![alt text](image-2.png)
**Documentatie:**
* Waarom meerdere Apache-servers in dezelfde namespace.
De namespace web groepeert de onderdelen van dezelfde webapplicatie. De twee replicas bieden extra capaciteit en maken het mogelijk om de verdeling van verzoeken te demonstreren. Kubernetes kan een uitgevallen Pod vervangen, maar twee replicas garanderen op zichzelf geen volledige beschikbaarheid.

* Hoe NGINX het verkeer verdeelt.
NGINX stuurt verzoeken naar apache-service. Kubernetes gebruikt de Service-endpoints om het verkeer naar geschikte Apache-Pods te leiden. Omdat de backend meerdere replicas heeft, kan het verkeer over beide servers worden verdeeld. De gekozen Apache-hostname maakt zichtbaar welke Pod een verzoek heeft verwerkt.





We bouwen het in drie delen:
1. Twee Apache-Pods maken in dezelfde web-namespace.
2. Een interne Kubernetes Service maken die beide Apache-Pods kan bereiken.
3. NGINX configureren als reverse proxy en testen of de verzoeken bij beide Apache-servers 
aankomen.

We gebruiken een herkenbare webpagina per Pod, zodat je tijdens de demo kunt aantonen welke Apache-server het verzoek heeft verwerkt.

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


Wat gebeurt hier?
- replicas: 2 zorgt dat Kubernetes twee Apache-Pods probeert te draaien.
- De container gebruikt de officiële Apache HTTP Server-image httpd:2.4.
- De startopdracht schrijft de hostname van de Pod op de startpagina.
- httpd-foreground houdt Apache actief, zodat Kubernetes de container als draaiend kan beheren.

3. Maak een interne Service voor Apache
NGINX heeft een stabiel adres nodig om de Apache-Pods te bereiken. Daarom maken we een ClusterIP-Service. Deze is intern in het cluster bereikbaar en selecteert beide Apache-Pods op basis van het label app: apache.

kubectl expose deployment apache \
  --name=apache-service \
  --type=ClusterIP \
  --port=80 \
  --target-port=80 \
  --namespace=web


Controleer de Service en de endpoints:
kubectl get svc -n web
kubectl get endpoints apache-service -n web

Stap 4.2 — NGINX configureren als reverse proxy
We laten NGINX verzoeken naar / doorsturen naar apache-service. De interne DNS-naam van die Service is apache-service.web.svc.cluster.local; binnen dezelfde namespace werkt apache-service ook.

staat in direcrty ngix

cat <<'EOF' > nginx.conf
events {}

http {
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
}
EOF



Maak daarna de ConfigMap:
kubectl create configmap nginx-config \
  --from-file=default.conf=nginx.conf \
  -n web \
  --dry-run=client -o yaml | kubectl apply -f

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

Mijn eerdere configuratie bevatte events {} en http {}. Die horen in het hoofdbestand nginx.conf, niet in conf.d/default.conf. Excuses — we herstellen dit door alleen de ConfigMap aan te passen. Je Apache-Deployments en Service kunnen blijven staan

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

kubectl create configmap nginx-config \
  --from-file=default.conf=nginx.conf \
  -n web \
  --dry-run=client -o yaml | kubectl apply -f -

  zat in het veerkde blok 


## Stap 5: Database + Adminer in aparte namespace

**Doel:** Database en Adminer draaien in aparte namespace met PersistentVolumeClaim (PVC).

**Acties:**
1. Maak aparte namespace voor database.
2. Start een database Deployment en Adminer Deployment in die namespace.
3. Koppel persistent storage (PVC) aan de database.
4. Test toegang tot Adminer en communicatie met database.

**Te laten zien:**
* `kubectl get ns` – lijst van namespaces
* `kubectl get all -n <namespace>` – lijst van resources
* `kubectl get pvc` – lijst van PersistentVolumeClaims

s@k8s-control:~/kube$ kubectl get ns
kubectl get all -n database
kubectl get pvc -n database
kubectl get storageclass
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
ms@k8s-control:~/kube$ 

**Documentatie:**
* Hoe namespaces isolatie bieden.
Een namespace is eigenlijk een logische map binnen je Kubernetes-cluster. Je stopt daar je resources in (pods, services, PVC’s, enz.) en houdt ze gescheiden van de rest.
Objecten leven in een namespace. Een pod, service of PVC hoort bij één namespace.

Dezelfde naam mag dubbel voorkomen. Je kunt in namespace database een service db hebben en in namespace webshop ook een service db. Geen conflict.

Overzicht. kubectl get pods -n database laat alleen de pods van die namespace zien.

RBAC per namespace. Je kunt een student/team alleen rechten geven in bijvoorbeeld namespace webshop, en niet in database.

ResourceQuota per namespace. Je kunt per namespace een maximum zetten op CPU, memory of aantal pods.

Dat is dus al een vorm van scheiding: gebruikers, namen, rechten en quota zijn per namespace geregeld.


* Waarom PVC belangrijk is.

en pod is vluchtig. Als een pod crasht, opnieuw wordt gestart of verplaatst naar een andere node, dan is alles wat alleen in de pod zelf stond weg.

Voor je database is dat een ramp: dan ben je je tabellen en testdata kwijt.

Een PVC (Persistent Volume Claim) vraag je aan als het ware om opslag die blijft bestaan, los van de pod. Die opslag wordt gekoppeld aan een Persistent Volume (PV). De pod mount die opslag, maar de data leeft daarbuiten.




  Stap 5.1 — Namespace en opslag controleren
Eerst controleren we of Kubernetes op jouw cluster opslag voor een PVC kan aanmaken. Dat is belangrijk: een PVC aanvragen werkt niet automatisch als er geen StorageClass of andere opslagvoorziening is geconfigureerd.

kubectl get storageclass
kubectl get pv
No resources found
No resources found
ms@k8s-control:~$ 

tap 5.2a — Lokale opslagvoorziening installeren
We gebruiken de Local Path Provisioner van Rancher. Voer op k8s-control dit commando uit:

Gebruik de officiële stabiele versie van het manifest: Local Path Provisioner-installatiemanifest\

kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.37/deploy/local-path-storage.yaml

Controleren of de installatie gelukt is:
kubectl get pods -n local-path-storage
kubectl get storageclass

Stap 5.3 — Een PVC voor MariaDB maken
We maken nu een PersistentVolumeClaim van 2 GiB. Die opslag wordt gebruikt voor de databasebestanden.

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

2. Maak de PVC aan
kubectl apply -f database-pvc.yaml

Stap 5.4 — MariaDB-deployment maken
We gebruiken MariaDB met een interne Kubernetes-Service. De database wordt dus niet rechtstreeks vanaf je laptop opengesteld; Adminer zal er binnen het cluster mee verbinden.

1. Maak een wachtwoord aan voor de database
We slaan de wachtwoorden op in een Kubernetes Secret in plaats van ze rechtstreeks in het Deployment-bestand te zetten.

ms@k8s-control:~/kube$ kubectl create secret generic mariadb-secret \
  --namespace=database \
  --from-literal=MARIADB_ROOT_PASSWORD='Admin!1234'

  2. Maak het Deployment-bestand
cat <<'EOF' > mariadb-deployment.yaml

Maak vervolgens een interne Service:
kubectl expose deployment mariadb \
  --name=mariadb-service \
  --type=ClusterIP \
  --port=3306 \
  --target-port=3306 \
  --namespace=database

  4. Controleer de status
kubectl get pods -n database
kubectl get deployments -n database
kubectl get pvc -n database
kubectl get services -n database

alles is er

Stap 5.5 — Adminer installeren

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

Adminer gebruikt poort 8080. De omgevingsvariabele stelt mariadb-service in als standaard databaseserver. Dat is de interne Kubernetes-Service die we net hebben gemaakt.

Maak daarna een Service om Adminer te bereiken via een NodePort:
kubectl expose deployment adminer \
  --name=adminer-service \
  --type=NodePort \
  --port=8080 \
  --target-port=8080 \
  --namespace=database


3. Controleer of Adminer draait
kubectl get pods -n database
kubectl get deployments -n database
kubectl get services -n database

openen op http://10.24.20.51:32761/
Veld	Waarde
Systeem	MySQL
Server	mariadb-service
Gebruikersnaam	root
Wachtwoord	Admin!1234
Database	Leeg laten

![alt text](image-3.png)
![alt text](image-4.png)

om verder te gaan vergoot ik de root volume van de scijfen
# Geef alle vrije ruimte aan het root-volume en vergroot het bestandssysteem mee (-r)
sudo lvextend -r -l +100%FREE /dev/mapper/ubuntu--vg-ubuntu--lv

# Controleer: Size hoort nu ongeveer 23-24G te zijn
df -h /

# helmchart maken
Helm Charts & Jinja templating

Maak een Helm chart voor de webapps.
Laat zien: Helm chart structuur + helm install output.
Documenteer: Hoe templating helpt bij dev/prod verschillen.

Waar we de Helm-chart neerzetten: in nieuwe namespaces, helm-dev en helm-prod. Je huidige nginx in web laten we staan, want die hoort bij stap 2–4. Zo maken we de chart één keer en installeren we hem twee keer, met andere waarden voor dev en prod. Dat laat precies zien wat de docent vraagt: "Hoe templating helpt bij dev/prod verschillen".

Ik voeg naast de Deployment en de Service ook een kleine ConfigMap toe met een eigen index.html. Dan zie je in de browser of je naar dev of prod kijkt.

Stap 1 — Mappenstructuur

# Maak een map voor de chart met daarin de verplichte map templates/
mkdir -p ~/helm/nginx-chart/templates
cd ~/helm
Stap 2 — Chart.yaml (de "identiteitskaart" van de chart)

cat <<'EOF' > nginx-chart/Chart.yaml
# apiVersion v2 = Helm 3 chart-formaat
apiVersion: v2
name: nginx-chart
description: Eigen Helm chart voor NGINX (portfolio opdracht)
type: application
# version = versie van de chart zelf, appVersion = versie van de app erin
version: 0.1.0
appVersion: "stable"
EOF

Stap 3 — values.yaml (de standaardwaarden, hier voor dev)

cat <<'EOF' > nginx-chart/values.yaml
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
EOF

cat <<'EOF' > values-prod.yaml
# Prod: meer replicas voor beschikbaarheid, eigen poort en tekst
replicaCount: 2
service:
  nodePort: 30081
environment: prod
message: "Productie-omgeving via Helm"
EOF

Stap 5 — De templates
ConfigMap (de webpagina):


cat <<'EOF' > nginx-chart/templates/configmap.yaml
# Webpagina als ConfigMap; {{ }} wordt door Helm ingevuld uit values.yaml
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
EOF
Deployment:


cat <<'EOF' > nginx-chart/templates/deployment.yaml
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
EOF
Service:


cat <<'EOF' > nginx-chart/templates/service.yaml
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
EOF
Stap 6 — Controleren voordat je installeert

# Toon de structuur van de chart (screenshot voor je portfolio)
find nginx-chart -type f

# Controleer de chart op fouten
helm lint nginx-chart

# Toon de YAML die Helm genereert, zonder iets te installeren
helm template nginx-dev nginx-chart
Stap 7 — Installeren: dev en prod uit dezelfde chart

# Dev: gebruikt alleen values.yaml
helm install nginx-dev nginx-chart -n helm-dev --create-namespace

# Prod: values.yaml + overschrijvingen uit values-prod.yaml
helm install nginx-prod nginx-chart -f values-prod.yaml -n helm-prod --create-namespace

# Overzicht van alle Helm-releases
helm list -A

# Controleer de pods en services per omgeving
kubectl get all -n helm-dev
kubectl get all -n helm-prod
Daarna test je het vanaf je laptop:


curl http://10.24.20.51:30080
curl http://10.24.20.51:30081
Stap 8 — Laten zien dat Helm de app ook beheert (sterk voor de inzage)

![alt text](image-5.png)

# Upgrade: schaal dev naar 2 replicas zonder YAML met de hand aan te passen
helm upgrade nginx-dev nginx-chart -n helm-dev --set replicaCount=2

# Geschiedenis van de release (revision 1 en 2)
helm history nginx-dev -n helm-dev

# Terug naar de vorige versie
helm rollback nginx-dev 1 -n helm-dev

# Controleer dat er weer 1 pod draait
kubectl get pods -n helm-dev

De fout komt door mij. In de comment op regel 1 van configmap.yaml schreef ik {{ }}. Helm leest ook comments als template, en een lege {{ }} is ongeldig.

Je kunt die regel direct aanpassen:


# Vervang regel 1 door een comment zonder accolades
sed -i '1s/.*/# Webpagina als ConfigMap; waarden tussen dubbele accolades komen uit values.yaml/' nginx-chart/templates/configmap.yaml

# Controleer dat regel 1 goed is
head -3 nginx-chart/templates/configmap.yaml


Alles is gelukt. Hier is per stap wat er gebeurde.

1. helm install (dev en prod)
Helm vult de templates in met de values en stuurt de YAML die daaruit komt naar Kubernetes. Elke installatie heet een release en krijgt een eigen naam: nginx-dev en nginx-prod.

Dev gebruikte alleen values.yaml. Dat gaf 1 replica op poort 30080.
Prod gebruikte values.yaml, overschreven door values-prod.yaml. Dat gaf 2 replicas op poort 30081.
Het is dezelfde chart, alleen met andere waarden. Dat laat je curl-output zien: twee verschillende pagina's uit één chart. Dat is het antwoord op de vraag "hoe helpt templating bij dev/prod".

De pods stonden even op ContainerCreating. Dat is normaal, want de worker moest de nginx-image nog downloaden.

2. helm upgrade --set replicaCount=2
Je paste één waarde aan zonder een bestand te wijzigen. Helm maakte een nieuwe revision 2 en Kubernetes zette er een tweede pod bij.

Omdat het aantal replicas ook op de webpagina staat, veranderde de ConfigMap mee. Daardoor veranderde de checksum/config-annotatie, en Kubernetes verving de pods via een rolling update. Daarom zie je een nieuwe ReplicaSet-hash: 55bb5c496d in plaats van 687d95c5b5.

3. helm history
Hier zie je elke wijziging als een genummerde revision. Helm houdt die bij, zodat je altijd terug kunt.

4. helm rollback nginx-dev 1
Helm zet de release terug naar de toestand van revision 1, met 1 replica en de oude pagina. Je kubectl get pods liep midden in die overgang: je ziet pods die starten en pods die stoppen tegelijk.

Wacht een paar seconden en draai dan dit, voor een schone screenshot:


# Er hoort nu weer 1 pod te draaien
kubectl get pods -n helm-dev

# History toont nu revision 3 met "Rollback to 1"
helm history nginx-dev -n helm-dev

# Pagina toont weer "Replicas: 1"
curl http://10.24.20.51:30080

![ANtwoorden helm](image-6.png)

Helm maakt van losse YAML-bestanden één pakket (chart) met variabelen. Met dezelfde chart installeer ik dev en prod met andere instellingen (replicas, poort, tekst) via verschillende values-bestanden. Helm houdt elke wijziging bij als revision, waardoor upgraden en terugdraaien (rollback) met één commando kan.

Helm vult de templates in met de values en stuurt de YAML die daaruit komt naar Kubernetes. Elke installatie heet een release en krijgt een eigen naam: nginx-dev en nginx-prod.

Dev gebruikte alleen values.yaml. Dat gaf 1 replica op poort 30080.
Prod gebruikte values.yaml, overschreven door values-prod.yaml. Dat gaf 2 replicas op poort 30081.
Het is dezelfde chart, alleen met andere waarden. Dat laat je curl-output zien: twee verschillende pagina's uit één chart. Dat is het antwoord op de vraag "hoe helpt templating bij dev/prod".

# jinja2 Deel

We maken het als een klein Python-project op k8s-control:


~/jinja/
├── templates/k8s-app.yaml.j2   ← de Jinja-template
├── values/dev.yaml             ← instellingen dev
├── values/prod.yaml            ← instellingen prod
├── render.py                   ← script dat template + values combineert
└── output/                     ← gegenereerde Kubernetes-YAML
Om het verschil met Helm duidelijk te laten zien, draait dev op nginx en prod op Apache (httpd). Beide komen uit dezelfde template.

Stap 1 — Jinja installeren

# Jinja2 en PyYAML via apt (Ubuntu 24.04 blokkeert pip op systeemniveau)
sudo apt update
sudo apt install -y python3-jinja2 python3-yaml

# Mappen aanmaken
mkdir -p ~/jinja/templates ~/jinja/values ~/jinja/output
cd ~/jinja
Stap 2 — De Jinja-template

cat <<'EOF' > templates/k8s-app.yaml.j2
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
            # loop: maakt per item een omgevingsvariabele, naam in hoofdletters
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
EOF
Stap 3 — Waarden voor dev en prod

cat <<'EOF' > values/dev.yaml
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
EOF

cat <<'EOF' > values/prod.yaml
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
EOF
Stap 4 — Het render-script

cat <<'EOF' > render.py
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
EOF
Stap 5 — Genereren en controleren

# YAML genereren voor beide omgevingen
python3 render.py values/dev.yaml output/dev.yaml
python3 render.py values/prod.yaml output/prod.yaml

# Bekijk het resultaat (screenshot voor je portfolio)
cat output/dev.yaml

# Laat precies zien wat er verschilt tussen dev en prod
diff output/dev.yaml output/prod.yaml

# Controle door Kubernetes zelf, zonder iets aan te maken
kubectl apply --dry-run=server -f output/dev.yaml
kubectl apply --dry-run=server -f output/prod.yaml
Let op: de dry-run kan bij de Deployment en Service de melding namespaces "jinja-dev" not found geven. Dat komt doordat de namespace in de dry-run nog niet echt bestaat. Je kunt die melding dan negeren, want bij stap 6 wordt hij gewoon eerst aangemaakt.

Stap 6 — Toepassen en testen

# De gegenereerde YAML echt toepassen
kubectl apply -f output/dev.yaml
kubectl apply -f output/prod.yaml

# Controleer pods en services
kubectl get all -n jinja-dev
kubectl get all -n jinja-prod
Vanaf je laptop:


curl http://10.24.20.51:30090
curl http://10.24.20.51:30091
De eerste geeft de nginx-welkomstpagina, de tweede de Apache-pagina "It works!".

Het verschil met Helm, voor je documentatie
                                              Helm	                                                Jinja
Template-taal	                    Go templates	                                            Jinja2 (Python)
Wat het doet	                    Rendert en installeert, beheert de release	              Rendert alleen tekst; jij doet kubectl apply
Geschiedenis/rollback           	Ja (helm history/rollback)                       	        Nee, alleen via Git
Gebruikt in                     	Kubernetes-pakketten	                                    Ansible, configbestanden, algemene tooling
De overeenkomst: beide scheiden de structuur (template) van de instellingen (values). Daardoor maak je met één template meerdere omgevingen.


# RBAC