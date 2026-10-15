# Opdracht 1 Automatisering Docker

Eerst de inventory aanpassen door alle Proxmox-nodes en Debian-VM's toe te
voegen. De public key moet op iedere VM staan.

![Inventory](image.png)

hierbij ook de ip adressen van de docker vms toepassen want daaruit haalt docker-vm.yml het vmid en ip uit voor de playbook

uitvoering:

cd /Ansible_scripts

ansible-playbook \
  -i inventory.ini \
  create_docker_vms.yml

  ansible-playbook \
  -i inventory.ini \
  instal_docker_vms.yml
  \
toch met cloud innit werken

Problemen met dns en dat de clodu imaage apt bezig houdnaar deb.debian.prg waardor apt upgrade in script net werkt
dus handmatig na 2 uur apr upgrade en apt update gedaan daarna script gerunt van install_docker

# Dockerfile maken

<mark>  Dockerfile maakt van een script in text een docker image. </mark>

turtiol gevoolg komt uit dat je label moet gebruiken inps maintainer
playbook gemaakt zodat autmatisch dit op elke vm komt


playbook voor dokcer compose
Docker compose ix eiglijk een fucntie zodat je twee aprte cointarens/meerder kunt maken op een single host! die dan met elkaar comunincen om een werkent systeem te maken. Ook is het berheder er van makklijker.
gebruikt yml
verschil tussen swarm is: OP swarm is het op multiple hosts, geen files

nu swarm opzetten van docker
door een manager 2 nodes op te zetten
s1 wordt manger adnre twee workers
docker swarm join --token SWMTKN-1-45xd459zfbixu58yq9m66eg8kod2woj7ppduhfemi4swvgyn69-57saj7ec6soxccyoccmmha2cn 10.24.20.70:2377

sudo Docker Swarm init --advertise-addr 192.168.2.151

![alt text](image-1.png)

Maar moet dus 3 managers hebben dus 4 docker vms per node waarin er een een manager is.
gezeijk met keygen


ssh-keygen -R 10.24.20.73
ssh-keygen -R 10.24.20.74
ssh-keygen -R 10.24.20.75
ssh-keygen -R 10.24.20.76
ssh-keygen -R 10.24.20.77
ssh-keygen -R 10.24.20.78

ssh-keygen -R docker-s1a
ssh-keygen -R docker-s1b
ssh-keygen -R docker-s2a
ssh-keygen -R docker-s2b
ssh-keygen -R docker-s3a
ssh-keygen -R docker-s3b

ook met docker instal is het dat het niet domain kan resolven omdat het proebeert op gateway dus code aangpast dat het dns op 1.1.1.1 en 8.8.8.8 doet

OPdracht 2 maak gebruik van ipvlan 3 want die kan makelijk subnetten en moet alleen een fix vinden zodat nodes kunnen zien waar het heen moet.
dit los ik op om de ip route meetgeven omdat die bridege een switch is en geen router. 



#!/bin/bash
set -euo pipefail

DOCKER_HOST_IP="10.24.20.71"

ip route replace 192.168.94.0/24 via "$DOCKER_HOST_IP"
ip route replace 192.168.95.0/24 via "$DOCKER_HOST_IP"

echo "Routes ingesteld:"
ip route get 192.168.94.10
ip route get 192.168.95.10


Deze routes blijven actief totdat ze worden verwijderd of het systeem opnieuw wordt gestart. Voor permanente configuratie kun je het script als systemd-service laten uitvoeren bij het opstarten, of de routes opnemen in de bestaande netwerkconfiguratie van de betreffende nodes.

problemen met opslag dus die nog verhogen met rezise

qm resize 173 scsi0 20G
apt-get update
apt-get install -y cloud-guest-utils
growpart /dev/sda 1
resize2fs /dev/sda1

daarna compose gemaakt emt commands turtial

![alt text](image-2.png)

Het toevegen werkt lettrijk niet dus vraag er later aan
verder uitleg . Maak een korte beschrijving hoe je meerdere subnetten kunt creëren met Docker en waarom dit nuttig kan zijn. Plaats
deze ook op je reposito

Hierdoor zijn de cointainer van elkaaf af heb je niet alleen maar broadcast verkeer verder zou je firewl setting op de subnetten kunnen zetten en ristriteis

cointainer wil niet toevagen aan subnetets

docker network create -d ipvlan -- subnet 192.168.96.0/24 -o parent=eth0 -o ipvlan_mode=l3 -- subnet 192.168.97.0 sql



dan traffic ![alt text](image-3.png)

gwn turturial gevolg
![alt text](image-4.png)

Wat is een reverse proxy?
Een reverse proxy is een server die tussen clients en backendservers staat. Clients sturen hun verzoek naar de reverse proxy, en die stuurt het door naar de juiste backendserver. De client weet niet welke server hij uiteindelijk te spreken krijgt — hij praat alleen met de proxy.

Het simpele plaatje
text
Zonder reverse proxy:

Client ──────────────► Backendserver


Met reverse proxy:

Client ───► Reverse proxy ───► Backendserver 1
                          ├──► Backendserver 2
                          └──► Backendserver 3