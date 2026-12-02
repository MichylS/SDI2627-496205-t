# Demo-commando's Docker

Begin altijd op de **Ansible VM** (`ssh -i ~/.ssh/claude_demo root@10.24.20.5`), daar staan de keys en de inventory (`/Ansible_scripts`).
Vanaf daar SSH je door naar de Docker-VM's met de key `Ansible_VM`. Handig: zet eerst
`alias dssh='ssh -i /root/.ssh/Ansible_VM'` en gebruik dan `dssh root@10.24.20.70`.
Gewone `ssh root@10.24.20.7x` werkt **niet** (dan pakt hij de key niet), gebruik dus altijd `dssh`. `dssh` bestaat alleen op de Ansible VM, niet op de Docker-VM's zelf. Per onderdeel staat erbij wat je laat zien en een korte zin die je erbij kunt zeggen.

| VM          | IP          | Rol                                          |
|-------------|-------------|----------------------------------------------|
| docker-s1   | 10.24.20.70 | Swarm-manager s1                             |
| docker-s1a  | 10.24.20.73 | Worker s1                                    |
| docker-s1b  | 10.24.20.74 | Worker s1                                    |
| docker-s2   | 10.24.20.71 | Swarm-manager s2 + **Opdracht 2** (ipvlan MySQL) |
| docker-s2a  | 10.24.20.75 | Worker s2                                    |
| docker-s2b  | 10.24.20.76 | Worker s2                                    |
| docker-s3   | 10.24.20.72 | Swarm-manager s3 + **Opdracht 3** (reverse proxy) |
| docker-s3a  | 10.24.20.77 | Worker s3                                    |
| docker-s3b  | 10.24.20.78 | Worker s3                                    |

| Wat                    | Adres                              |
|------------------------|------------------------------------|
| Frontend via Nginx     | http://10.24.20.72/                |
| API via load balancer  | http://10.24.20.72/api/users       |
| MySQL 1 / MySQL 2      | 192.168.94.10:3306 / 192.168.95.10:3306 |

---

## Inloggen op de VM's

### Stap 1: vanaf je laptop naar de Ansible VM

```bash
# Inloggen als root op de Ansible VM met de sleutel op je laptop
ssh -i ~/.ssh/claude_demo root@10.24.20.5
```

### Stap 2: vanaf de Ansible VM naar een Docker-VM

```bash
# Inloggen met de Ansible_VM-sleutel, bijvoorbeeld op docker-s3
ssh -i /root/.ssh/Ansible_VM root@10.24.20.72
# Terug naar de Ansible VM
exit
```

### Handig: alias zodat je de sleutel niet steeds hoeft te typen

```bash
# Korte naam voor ssh met de juiste sleutel (geldt tot je uitlogt)
alias dssh='ssh -i /root/.ssh/Ansible_VM'
# Alias blijvend opslaan, zodat hij er na opnieuw inloggen ook is
echo "alias dssh='ssh -i /root/.ssh/Ansible_VM'" >> /root/.bashrc
```

### Snel naar iedere VM (met de alias)

```bash
dssh root@10.24.20.70   # docker-s1  (Swarm-manager)
dssh root@10.24.20.71   # docker-s2  (Opdracht 2, MySQL ipvlan)
dssh root@10.24.20.72   # docker-s3  (Opdracht 3, reverse proxy)
dssh root@10.24.20.73   # docker-s1a
dssh root@10.24.20.74   # docker-s1b
dssh root@10.24.20.75   # docker-s2a
dssh root@10.24.20.76   # docker-s2b
dssh root@10.24.20.77   # docker-s3a
dssh root@10.24.20.78   # docker-s3b
```

---

## 0. Voor de demo: alles checken (op de Ansible VM)

```bash
# Naar de map met playbooks en inventory
cd /Ansible_scripts
# Kunnen alle Docker-hosts bereikt worden? Iedere host moet "pong" geven
ansible -i inventory.ini docker_hosts -m ping
# Docker- en Compose-versie op iedere host (verwacht: Docker 29.9.0, Compose v5.6.0)
ansible -i inventory.ini docker_hosts -m shell -a "docker --version; docker compose version"
# Draaiende containers per host (naam, image, status)
ansible -i inventory.ini docker_hosts -a "docker ps"
# Swarm-status per host: managers en workers moeten "Swarm: active" tonen
ansible -i inventory.ini docker_hosts -m shell -a "docker info | grep -i 'swarm:'"
```

Snelle check of de bestanden van de opdrachten er nog staan:

```bash
# Dockerfile van Opdracht 1 (staat op docker-s1, s2 en s3)
ansible -i inventory.ini docker-s1,docker-s2,docker-s3 -a "ls /storage_docker_image/simplidocker"
# Project van Opdracht 3 op docker-s3
dssh root@10.24.20.72 "ls /etc/Proxyproject/NginxTestApp"
```

> Geeft een host geen `pong`, of is een container niet `Up`? Los dat op vóór de demo (zie de stappen hieronder om opnieuw te starten).

---

## 1. Opdracht 1: Automatisering met Ansible

### VM's en Docker-installatie

```bash
cd /Ansible_scripts
# Laat de playbooks zien die de VM's maken en Docker installeren
ls *.yml
# VM's aanmaken op de Proxmox-nodes: NIET draaien, de VM's bestaan al. Alleen de inhoud laten zien
less create_docker_vms.yml
# Docker installeren op alle Docker-VM's
ansible-playbook -i inventory.ini install-docker.yml
```

> "Met Ansible maak ik de Docker-VM's aan op Proxmox en installeer ik Docker automatisch. Zo hoef ik niets met de hand op iedere VM te doen."

### Dockerfile en image

```bash
# Bouwt de image uit de Dockerfile en start de container op alle hosts
# --limit: alleen op docker-s1, anders bouwt hij op alle 9 VM's (duurt lang)
ansible-playbook -i inventory.ini playbook-dockerfile.yml --limit docker-s1
# Op één host controleren dat de image bestaat (staat nu op docker-s1 en docker-s3)
dssh root@10.24.20.70 "docker images simpli_image"
# Container opnieuw draaien: print "Welcome to Simplilearn"
dssh root@10.24.20.70 "docker run --rm simpli_image"
```

> "Een Dockerfile is een tekstbestand met stappen. Docker bouwt daar een image van, en uit die image start ik een container."

### Docker Compose

```bash
# Installeert de compose-plugin en toont de versie per host
ansible-playbook -i inventory.ini docker_compose.yml
```

> "Compose start meerdere containers op één host, die samen één applicatie vormen. De configuratie staat in één YAML-bestand."

### Docker Swarm

> Stand 3-11 (hersteld): 3 aparte swarms, ieder met 1 Leader en 2 Ready workers. De swarm-bestanden staan nu ook in `/Ansible_scripts`.

```bash
# Maakt de drie losse swarms (s1, s2, s3) met elk één manager
ansible-playbook -i inventory.ini Dockerswarm.yml
# Op de manager van s1: toon alle nodes in deze swarm (manager = Leader, workers = Ready)
dssh root@10.24.20.70 "docker node ls"
# Hetzelfde voor s2 en s3 (ieder: 1 Leader + 2 workers)
dssh root@10.24.20.71 "docker node ls"
dssh root@10.24.20.72 "docker node ls"
```

> "Compose is voor één host, Swarm verdeelt containers over meerdere hosts. De manager beslist waar de containers draaien, de workers voeren ze uit."

### Swarm-service laten zien (optioneel)

```bash
dssh root@10.24.20.70
# Start een nginx-service met 3 replicas, verdeeld over de nodes
docker service create --name demo-web --replicas 3 -p 8080:80 nginx
# Toon op welke node iedere replica draait
docker service ps demo-web
# Opruimen na de demo
docker service rm demo-web
exit
```

---

## 2. Opdracht 2: MySQL in aparte subnetten (ipvlan L3)

Draait op **docker-s2** (`dssh root@10.24.20.71`).

> **Let op, stand 3-11: Opdracht 2 draait NIET.** Op docker-s2 staan geen MySQL-containers (ook niet gestopt).
> - Wel aanwezig: image `mysql:8.0`, het oude handmatige netwerk `SQLNETWERK` (ipvlan l3, 10.24.20.0/24 + 10.24.21.0/24) en de volumes `mysql94-data` / `mysql95-data`.
> - `/opt/mysql-ipvlan/docker-compose.yml` is **niet** de ipvlan-versie uit de repo, maar een bridge-variant met Alpine-router (192.168.96/97).
> - Op de Ansible VM staat geen route naar 192.168.x.
>
> Zet vóór de demo de repo-versie neer en start hem (zie "Opnieuw starten" hieronder).

```bash
# Toon het ipvlan-netwerk dat compose heeft gemaakt
docker network ls | grep ipvlan
# Details: driver ipvlan, mode l3, subnetten 192.168.94.0/24 en 192.168.95.0/24
docker network inspect $(docker network ls -q --filter driver=ipvlan)
# Beide MySQL-containers moeten Up zijn
docker ps --filter name=mysql
# IP-adres van iedere container
docker inspect -f '{{.Name}} {{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' mysql-94 mysql-95
```

> "Ik gebruik ipvlan in L3-modus. Daarmee kan ik makkelijk meerdere subnetten maken; iedere MySQL-server staat in zijn eigen subnet."

### Kunnen de servers elkaar bereiken?

```bash
# Vanuit mysql-94 inloggen op mysql-95 (ander subnet): moet de databases tonen
docker exec mysql-94 mysql -h 192.168.95.10 -uroot -psecret -e "SHOW DATABASES;"
# En andersom
docker exec mysql-95 mysql -h 192.168.94.10 -uroot -psecret -e "SHOW DATABASES;"
```

> "In L3-modus routeert de Docker-host tussen de subnetten, daarom kunnen de twee servers elkaar bereiken."

### Bereikbaar vanuit het eigen subnet (10.24.20.0/24)

Op **proxmox-server-1** (`dssh root@10.24.20.2`), want daar staat `nc` (op de Ansible VM niet):

```bash
# Zonder route weet deze machine niet waar 192.168.94.x is
ip route get 192.168.94.10
# Route-script: stuurt de subnetten via docker-s2 (10.24.20.71)
bash /root/instelroute.sh
# Poort 3306 van beide MySQL-servers testen
nc -zv 192.168.94.10 3306
nc -zv 192.168.95.10 3306
```

> "Een bridge is een switch, geen router. Daarom moest ik op de andere machines een route zetten naar de subnetten via de Docker-host. Dat heb ik in een script gezet."

### Opnieuw starten als het niet draait

Op je **laptop**, in de repomap `SDI2627-496205` (de repo staat niet op de Ansible VM):

```bash
# Compose-file en route-script naar de Ansible VM kopiëren
scp -i ~/.ssh/claude_demo "Opdrachten Docker/dockercompse.yml" "Opdrachten Docker/instelroute.sh" root@10.24.20.5:/Ansible_scripts/
```

Dan op de **Ansible VM**:

```bash
# Map maken op docker-s2 en de compose-file erin zetten
dssh root@10.24.20.71 "mkdir -p /opt/mysql-ipvlan94"
scp -i /root/.ssh/Ansible_VM /Ansible_scripts/dockercompse.yml root@10.24.20.71:/opt/mysql-ipvlan94/docker-compose.yml
# Route-script naar proxmox-server-1 en uitvoeren
scp -i /root/.ssh/Ansible_VM /Ansible_scripts/instelroute.sh root@10.24.20.2:/root/
dssh root@10.24.20.2 "bash /root/instelroute.sh"
```

Daarna op **docker-s2**:

```bash
cd /opt/mysql-ipvlan94
# Het oude SQLNETWERK gebruikt ook ipvlan op eth0; weghalen voorkomt een conflict
docker network rm SQLNETWERK
# Start mysql-94 en mysql-95 op de achtergrond
docker compose up -d
# Wacht tot beide "Up" zijn (MySQL heeft ~30 sec nodig om op te starten)
docker compose ps
```


---

## 3. Opdracht 3: Reverse proxy en load balancing

Draait op **docker-s3** (`dssh root@10.24.20.72`).

> Stand 3-11: werkt. Alle 6 services `Up`, `nginx -t` ok, de API wisselt tussen api1/api2/api3 en de frontend geeft HTTP 200 vanaf de laptop.

```bash
cd /etc/Proxyproject/NginxTestApp
# Alle services: web, api1, api2, api3, db en nginx moeten Up zijn
docker compose ps
# Controleer de Nginx-configuratie: "syntax is ok" en "test is successful"
docker compose exec nginx nginx -t
# Toon de config met de upstream-groep backend_servers
docker compose exec nginx cat /etc/nginx/conf.d/default.conf
```

> "Alleen Nginx heeft poort 80 open. De frontend en API zijn alleen binnen het Docker-netwerk bereikbaar; Nginx stuurt de verzoeken door."

### Reverse proxy laten zien

Op de **laptop** (via VPN): open http://10.24.20.72/ en http://10.24.20.72/api/users

```bash
# Op docker-s3: alleen nginx publiceert een poort naar buiten
docker compose ps --format "table {{.Service}}\t{{.Ports}}"
```

### Load balancing laten zien

```bash
# 12 verzoeken via Nginx: de naam moet wisselen tussen api1, api2 en api3
for i in {1..12}; do curl -s http://127.0.0.1/api/users; echo; done
```

> "Nginx gebruikt standaard round-robin: ieder verzoek gaat naar de volgende API-container."

### Failover laten zien

```bash
# Stop één backend
docker compose stop api2
# Verzoeken blijven werken, alleen via api1 en api3
for i in {1..6}; do curl -s http://127.0.0.1/api/users; echo; done
# Backend weer starten
docker compose start api2
```

> "Valt één API-container weg, dan slaat Nginx hem over en blijft de site werken."

### Opnieuw starten als het niet draait

```bash
cd /etc/Proxyproject/NginxTestApp
# Bouwt de images opnieuw en start alle services op de achtergrond
docker compose up -d --build
```
