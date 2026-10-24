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