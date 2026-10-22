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

