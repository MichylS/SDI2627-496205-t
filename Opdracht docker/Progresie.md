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


