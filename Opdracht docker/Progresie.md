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


