# Uitleg: hoe het hele systeem werkt

Dit document legt uit hoe het Proxmox-cluster in elkaar zit en wat elk script en playbook doet. De actuele bestanden staan in [Bugfixes/](Bugfixes/). In [demo-config/](demo-config/) staan oudere kopieën en een paar extra bestanden (zie deel C).

- **Deel A** – het systeem, laag voor laag
- **Deel B** – elk bestand in `Bugfixes/`
- **Deel C** – extra bestanden in `demo-config/`
- **Deel D** – commando's om alles zelf na te kijken

---

# Deel A – Het systeem

```
 Pc ──(Cisco AnyConnect VPN, 145.33.205.x)──► Hanze-netwerk ──► VLAN 2420 (10.24.20.0/24)
                                                                      │
 ┌────────────────────────────────────────────────────────────────────┼───────────┐
 │  Proxmox-cluster "SDICluster"                                      │           │
 │   S1 10.24.20.2          S2 10.24.20.3          S3 10.24.20.4                   │
 │   ├─ corosync: quorum, 2 van 3 stemmen nodig                                   │
 │   ├─ /etc/pve: één gedeelde configmap voor alle drie de nodes                  │
 │   └─ Ceph: pool "Vmpool" verdeeld over de sda4 van alle drie de nodes          │
 │                                                                                │
 │   Machines (disks staan in Ceph):                                              │
 │    Ansible-VM .5     Monitoring-VM .10     WordPress-LXC .120 – .124           │
 │    Twenty CRM-VM .30 / .31 / .32  (HA)                                         │
 └────────────────────────────────────────────────────────────────────────────────┘
```

## A1. Cluster en quorum

- **corosync** houdt de nodes met elkaar in contact. Een node mag alleen beslissen als hij een meerderheid ziet: 2 van de 3 stemmen. Eén node mag dus uitvallen.
- **`/etc/pve` is gedeeld** (het Proxmox Cluster File System). Een bestand dat je op S1 in `/etc/pve` zet, staat direct ook op S2 en S3. Daarom draaien de firewall- en HA-stappen maar op één node (`hosts: proxmox[0]`) en gelden ze toch voor het hele cluster.
- **`/var/lib/vz` (storage `local`) is niet gedeeld.** Alles wat daar staat (cloud-init-snippets, templates, ISO's) moet op elke node apart staan.

## A2. Ceph: gedeelde opslag

- Elke node levert partitie `sda4` als **OSD**. Ceph bewaart elk blok 3 keer, telkens op een andere node.
- **3 monitors** met een eigen quorum, **3 managers** (1 actief, 2 stand-by), een **metadata-server** voor CephFS.
- Alle VM- en containerdisks staan in de RBD-pool **`Vmpool`**. Elke node kan elke disk lezen. **Zonder deze gedeelde opslag kan HA een VM niet op een andere node starten.**

## A3. Netwerk

- Elke machine hangt aan **`vmbr0`**, een virtuele switch die aan de netwerkkaart van de node vastzit. De machines zitten dus in hetzelfde netwerk als de nodes (`10.24.20.0/24`, gateway `10.24.20.1`).
- **Waarom de pc Twenty kan openen zonder reverse proxy:** de pc maakt verbinding met de Cisco AnyConnect VPN van de Hanze en krijgt een adres in `145.33.205.0/24`. Het Hanze-netwerk routeert dat naar VLAN 2420. Elke VM heeft een eigen, bereikbaar IP, en Docker publiceert Twenty op poort 3000 van de VM. De firewall staat poort 3000 toe vanaf `145.33.205.0/24`. Je surft dus rechtstreeks naar `http://10.24.20.30:3000`.
  Een reverse proxy heb je alleen nodig als je één adres voor meerdere diensten wilt, HTTPS wilt, of als de VM achter NAT zit. Dat is hier niet zo.
- `firewall=1` op de netwerkkaart zet de Proxmox-firewall voor die machine aan. `rate=6.25` beperkt de kaart tot 6,25 MB/s, dus 50 Mbps.

## A4. Ansible: het beheerpunt

De Ansible-VM (`10.24.20.5`) bestuurt alles via SSH met de key `/root/.ssh/Ansible_VM`. De hoofdplaybooks roepen aan het eind de andere playbooks aan (`import_playbook`), zodat één commando alles uitrolt:

```
wordpress.yml   → containers maken en WordPress installeren → wordpress-afronden → monitoring-agents → firewall
twenty-crm.yml  → VM's maken met cloud-init                 → twenty-afronden   → monitoring-agents → firewall → ha-crm
```

## A5. Firewall: drie niveaus

| Niveau | Bestand | Instelling |
|--------|---------|------------|
| Datacenter | `/etc/pve/firewall/cluster.fw` | Aan: de hoofdschakelaar |
| Node | `/etc/pve/nodes/<node>/host.fw` | **Uit**, zodat Ceph en corosync nooit geblokkeerd worden |
| VM/LXC | `/etc/pve/firewall/<vmid>.fw` | Aan; inkomend `DROP`, daarna alleen wat nodig is |

De firewall filtert op de node, vóór het verkeer de VM in gaat. Ook als iemand in de VM iets verkeerd instelt, blijven de regels gelden.

## A6. HA en failover

**Let op de naam:** het HA-onderdeel van Proxmox heet ook **CRM** (Cluster Resource Manager), met een **LRM** (Local Resource Manager) per node. Dat heeft niets met Twenty CRM te maken.

**Waar het staat:**
- `/etc/pve/ha/resources.cfg` – welke VM's onder HA vallen.
- `/etc/pve/ha/rules.cfg` – de voorkeursvolgorde van nodes per VM.
- In de GUI: **Datacenter → HA**.
- Ingesteld door [ha-crm.yml](Bugfixes/ha-crm.yml).

**Wat er gebeurt als S3 uitvalt.** Dit is een herstart, geen live-migratie. Live-migratie gebeurt alleen als je zelf migreert of een node netjes afsluit.

1. S1 en S2 zien S3 niet meer. Samen hebben ze 2 van 3 stemmen en dus nog quorum.
2. **Fencing:** ze wachten tot S3 zeker uit is. S3 heeft geen quorum meer, en zijn watchdog herstart hem. Dat duurt 1 à 2 minuten.
3. HA start VM 132 op de volgende node uit `S3:3,S1:2,S2:1`, dus op S1. De disk staat in Ceph, dus S1 kan hem gebruiken.
4. De VM start opnieuw op en Twenty heeft een paar minuten nodig. In de test was dat ongeveer 7 minuten.
5. Komt S3 terug, dan zet HA de VM weer op S3, want die heeft de hoogste prioriteit.

Zo staan de drie CRM-VM's normaal op drie verschillende nodes. Bij één uitgevallen node staan er twee op één node. Pas bij twee uitgevallen nodes staan ze alle drie samen.

## A7. Monitoring

- Op elke machine draait **Node Exporter** (poort 9100), die cijfers over CPU, geheugen, disk en netwerk geeft.
- Prometheus (`10.24.20.10:9090`) haalt die cijfers elke 15 seconden op. De lijst met machines staat in `/etc/prometheus/targets/guests.yml`.
- Grafana (`10.24.20.10:3000`) toont de cijfers.
- De nodes S1 t/m S3 staan vast in `prometheus.yml` (job `linux_servers`).

---

# Deel B – De bestanden in `Bugfixes/`

## B1. [inventory.ini](Bugfixes/inventory.ini) – wie is wie

De lijst van alle machines, verdeeld in groepen. In een playbook kies je met `hosts:` een groep.

| Groep | Machines | Inlog |
|-------|----------|-------|
| `proxmox` | S1, S2, S3 | `root` |
| `wordpress_containers` | wp-site-1 t/m 5 (`.120`–`.124`) | `root`, plus `proxmox_vmid` per site |
| `twenty_crm` | twenty-crm-1 t/m 3 (`.30`–`.32`) | `crmadmin` (sudo) |
| `monitoring` | Grafana/Prometheus-VM (`.10`) | `root` |
| `monitor_container` | Test-monitoring-LXC (`.222`) | `root` |
| `docker_hosts` | Docker-VM's van het andere portfolio | `root` |
| `ansible_control` | De Ansible-VM zelf | lokaal |
| `guests` | Alle groepen hierboven behalve `proxmox` | – |

- `proxmox[0]` betekent: alleen de eerste host van de groep, dus S1.
- Alles in `guests` krijgt Node Exporter en komt in Prometheus. **Een nieuwe machine monitoren = de machine in een van die groepen zetten.**
- Het blok tussen `# BEGIN/END ANSIBLE WORDPRESS CONTAINERS` schrijft `wordpress.yml` zelf. Pas dat niet met de hand aan.
- `StrictHostKeyChecking=accept-new` bij de CRM-VM's: een nieuwe VM wordt automatisch vertrouwd, maar een gewijzigde hostkey bij een bekend IP geeft nog steeds een fout.

## B2. [vars.yml](Bugfixes/vars.yml) – instellingen voor WordPress

Geen geheimen, alleen instellingen:
- `proxmox_ostemplate` – de Debian 13-template voor de containers.
- Paden en namen voor WordPress, PHP 8.4 en de database.
- `wordpress_containers` – de lijst met VMID, naam en IP. **Nieuwe site = een regel toevoegen en `wordpress.yml` draaien.**
- `ssh_users` – `beheerder1` en `beheerder2` met het pad naar hun public key.

## B3. `vault.yml` – geheimen (niet in Git)

Versleuteld met `ansible-vault`. Bevat het Proxmox-API-token (`vault_proxmox_token_id`, `vault_proxmox_token_secret`), het databasewachtwoord en de WordPress-salts. Alleen `wordpress.yml` heeft dit nodig: start het met `--ask-vault-pass`.

## B4. [twenty-vars.yml](Bugfixes/twenty-vars.yml) – instellingen voor Twenty

- `twenty_image_url` / `twenty_image_path` – het Debian 13-cloud-image en waar het wordt opgeslagen.
- `twenty_vms` – per VM: VMID, naam, IP en **`preferred`**, de HA-voorkeur. `S1:3,S2:2,S3:1` betekent: hoogste prioriteit op S1, dan S2, dan S3. Elke VM heeft een andere eerste keus, daardoor worden ze verspreid.

## B5. [wordpress.yml](Bugfixes/wordpress.yml) – WordPress volledig uitrollen

```bash
ansible-playbook -i inventory.ini wordpress.yml --ask-vault-pass   # Rolt alle sites in vars.yml uit
```

Draait op `proxmox[0]` (S1), anders maken drie nodes tegelijk dezelfde container. De stappen in de container lopen via `delegate_to: <site>`.

| Stap | Wat | Waarom |
|------|-----|--------|
| Keys controleren | Bestaan `Ansible_VM.pub` en de keys van de beheerders? | Stopt meteen met een duidelijke melding in plaats van halverwege |
| Containers maken | Module `community.proxmox.proxmox` via de API met het token uit de vault: 1 core, 1 GB, 30 GB op `Vmpool`, unprivileged, `nesting=1`, vast IP, `firewall=1`, `rate=6.25` | `state: present` laat bestaande containers staan |
| Starten | `state: started` | Zonder start kan Ansible er niet in |
| Hostkeys | Oude key wissen, wachten op poort 22, nieuwe key ophalen met `ssh-keyscan` | Een nieuwe container op hetzelfde IP heeft een nieuwe hostkey; anders weigert SSH |
| Inventory bijwerken | Schrijft alle sites in `inventory.ini` | Volgende playbooks kennen de nieuwe sites zo vanzelf |
| Gebruikers | `sudo` installeren, `beheerder1` en `beheerder2` met elk een eigen key en sudo zonder wachtwoord | Twee unieke SSH-gebruikers per site |
| Software | Nginx, PHP-FPM, MariaDB en extensies | De webserver |
| Database | Database `wordpress` en gebruiker met het wachtwoord uit de vault | WordPress heeft een database nodig |
| WordPress | Downloaden, uitpakken, rechten (mappen 755, bestanden 644, eigenaar `www-data`) | Verkeerde rechten gaven eerder een 403 |
| `wp-config.php` | Database-gegevens en salts uit de vault; `no_log` | Geheimen komen niet in de uitvoer |
| Nginx | Site op poort 80 die PHP doorgeeft aan PHP-FPM; verbergt bestanden die met `.` beginnen; standaardsite weg; `nginx -t` en herstart | `nginx -t` vangt een typfout op voordat Nginx herstart |
| Inventory herladen | `meta: refresh_inventory` | De nieuwe sites doen mee in de playbooks die hierna komen |

Aan het eind: `wordpress-afronden.yml`, `monitoring-agents.yml` en `firewall.yml`.

## B6. [wordpress-afronden.yml](Bugfixes/wordpress-afronden.yml) – specs en installatie

Werkt ook op bestaande containers en heeft geen vault nodig.

**Deel 1, op S1:**
- `pct set --cores 1 --memory 1024`.
- Leest de huidige `net0` en voegt alleen `rate=6.25` toe. Zo blijft het MAC-adres gelijk; een nieuw MAC-adres kan het IP laten wegvallen.
- `pct resize ... 30G` als de disk nog geen 30 GB is. Een disk kan alleen groter worden.

**Deel 2, in elke container:**
- Rechten herstellen (dit was de 403-fout).
- `wp-cli` installeren.
- `wp core is-installed` controleren; zo niet, `wp core install` uitvoeren met gebruiker `wpadmin`. Dat vervangt de installatiewizard in de browser.
- Het wachtwoord maakt Ansible willekeurig aan (`lookup('password')`) en bewaart het op de Ansible-VM in `/root/.wordpress-admin/<site>`.

## B7. [twenty-crm.yml](Bugfixes/twenty-crm.yml) – Twenty CRM volledig uitrollen

```bash
ansible-playbook -i inventory.ini twenty-crm.yml   # Maakt ontbrekende VM's en maakt alles af
```

**Play 1 – op alle drie de nodes** (nodig voor failover):
- `pvesm set local --content ...,snippets` – zet snippets aan op `local`.
- Per VM een cloud-init-bestand uit het sjabloon in `/var/lib/vz/snippets/twenty-<vmid>-user.yaml`. Het moet op elke node staan, want na een failover leest de nieuwe node het bestand ook.
- `twenty-snapshot.sh` en de cron-taak (02:30) op elke node. `PATH` staat erin omdat cron `qm` anders niet vindt.

**Play 2 – alleen op S1:**
1. Stopt als `Ansible_VM.pub` ontbreekt.
2. `pvesh get /cluster/resources` haalt alle VMID's van **het hele cluster** op. `qm status` ziet alleen de eigen node, en na een failover staat een VM misschien op S2.
3. `nieuwe_vms` = de VM's uit `twenty-vars.yml` die nog niet bestaan. Alleen die worden gemaakt, dus het playbook is veilig om opnieuw te draaien.
4. Cloud-image downloaden (alleen als het er nog niet is).
5. `qm create` – 2 GB, 2 cores, netwerk met `firewall=1`, guest agent aan.
6. `qm importdisk` – het image als disk in `Vmpool`.
7. `qm set` – disk koppelen, booten van die disk, cloud-init-drive, eigen snippet, vast IP, seriële console.
8. `qm resize` naar 50 GB en `qm start`.
9. Wachten tot poort 22 open is.

Daarna: `twenty-afronden.yml`, `monitoring-agents.yml`, `firewall.yml` en `ha-crm.yml`.

## B8. [twenty-cloud-init.yaml.j2](Bugfixes/twenty-cloud-init.yaml.j2) – eerste boot van een CRM-VM

Een Jinja2-sjabloon: `{{ item.name }}` en `{{ item.ip }}` worden per VM ingevuld. De VM voert het zelf uit bij de eerste boot.

- **Hostname** van de VM instellen.
- **Gebruiker `crmadmin`**: in de groep `sudo`, `NOPASSWD:ALL`, SSH-key van de Ansible-VM, wachtwoord geblokkeerd (`lock_passwd`). Dit is het admin-account met rootrechten dat alleen met een key kan inloggen.
- **Pakketten:** curl, git, openssh-server, qemu-guest-agent.
- **`runcmd`:**
  - Docker installeren (alleen als het er nog niet is) en `crmadmin` in de groep `docker` zetten.
  - `docker-compose.yml` van Twenty downloaden naar `/opt/twenty`.
  - `.env` maken met `SERVER_URL=http://<ip>:3000`, `STORAGE_TYPE=local` en een willekeurige `ENCRYPTION_KEY`.
  - `docker compose up -d`.
- Elke stap begint met `test -f`. Draait cloud-init toch opnieuw, dan wordt de `ENCRYPTION_KEY` niet vervangen; een nieuwe key zou de opgeslagen gegevens onleesbaar maken.

## B9. [twenty-afronden.yml](Bugfixes/twenty-afronden.yml) – Twenty werkend maken

Draait in de CRM-VM's als `crmadmin` met `become` (sudo).

| Stap | Waarom |
|------|--------|
| Swapbestand van 2 GB, aan bij boot, `vm.swappiness=10` | Met 2 GB RAM werd Twenty afgeschoten (OOM). Swap vangt pieken op; door de lage swappiness gebruikt Linux swap alleen als het RAM echt vol is |
| QEMU guest agent | Proxmox kan de VM dan netjes uitzetten en consistente snapshots maken |
| `.env` maken als die ontbreekt (`creates:`), rechten 600 | Bestaande sleutel blijft staan; alleen root kan hem lezen |
| Eerst alleen `docker compose up -d server` | De eerste start duurt ±6 minuten; de worker zou anders opgeven |
| Wachten op `/healthz` (max 10 min) | Server is gestart |
| `/client-config` controleren en tabellen in schema `core` tellen | `/healthz` zegt alleen dat de server draait; `/client-config` gebruikt de database |
| Herstel als de inrichting halverwege is gecrasht | Alleen als `/client-config` faalt **en** `core` 0 tabellen heeft: leeg schema verwijderen en opnieuw laten inrichten. Bij 0 tabellen gaat er geen data verloren |
| `docker compose up -d` | Start de worker, de database en Redis |

## B10. [twenty-snapshot.sh](Bugfixes/twenty-snapshot.sh) – dagelijkse snapshot

Draait elke nacht om 02:30 op elke node.
- Gaat VM 130, 131 en 132 langs. `qm status` lukt alleen op de node waar de VM draait; de andere nodes slaan hem over. Zo maakt precies één node de snapshot, ook na een failover.
- Maakt `daily-JJJJ-MM-DD`, tenzij die van vandaag er al is.
- Sorteert de snapshots op datum en verwijdert alles behalve de nieuwste 7 (`head -n -7`).

## B11. [firewall.yml](Bugfixes/firewall.yml) – de firewall aanzetten

Draait op S1; de bestanden komen in `/etc/pve` en gelden dus overal.

1. **Nodefirewall uit:** schrijft `host.fw` met `enable: 0` per node, als dat bestand nog niet bestaat. Ceph en corosync mogen nooit geblokkeerd worden.
2. **WordPress** (`<vmid>.fw`, wordt overschreven):
   - inkomend `DROP`, uitgaand `ACCEPT`;
   - poort 80 voor iedereen;
   - poort 22 vanaf `10.24.20.0/24`;
   - poort 9100 alleen vanaf de monitoring-VM.
3. **CRM** (130–132): **vult aan** en overschrijft niet, zodat met de hand toegevoegde regels blijven staan:
   - bestaat het bestand niet, dan wordt het gemaakt met 22 en 3000 vanaf `10.24.20.0/24`;
   - ontbreekt 9100, dan wordt die regel toegevoegd;
   - ontbreekt het VPN-netwerk `145.33.205.0/24`, dan komt er poort 3000 voor dat netwerk bij.
4. `pvesh set /cluster/firewall/options --enable 1` – de hoofdschakelaar aan. Pas nu worden de regels actief.
5. `ceph health` tot 6 keer controleren. Raakt Ceph in de problemen, dan stopt het playbook. Terugdraaien: `pvesh set /cluster/firewall/options --enable 0`.

## B12. [ha-crm.yml](Bugfixes/ha-crm.yml) – HA en spreiding

Draait op S1.
1. `ha-manager config` – wat staat er al onder HA?
2. `ha-manager add vm:<vmid> --state started` voor elke CRM-VM die er nog niet in staat. HA houdt de VM nu altijd aan.
3. `ha-manager rules config` – welke regels bestaan al?
4. `ha-manager rules add node-affinity <naam> --resources vm:<vmid> --nodes "<preferred>"` – de voorkeursvolgorde uit `twenty-vars.yml`.

**Waarom node-affinity en geen anti-affinity:** strikte anti-affinity verbiedt twee CRM-VM's op één node. Valt er een node uit, dan heeft de derde VM geen plek en blijft hij uit. Met node-affinity mag hij tijdelijk bij een andere VM staan.

## B13. [monitoring-agents.yml](Bugfixes/monitoring-agents.yml) – automatisch monitoren

**Play 1 – op alle `guests`** (vanuit `wordpress.yml` alleen op `wordpress_containers`, via de variabele `monitor_hosts`):
- Wachten tot de machine bereikbaar is (max 5 min).
- `prometheus-node-exporter` installeren; `lock_timeout` wacht als cloud-init apt nog gebruikt.
- Starten en aanzetten bij boot.

**Play 2 – op de monitoring-VM:**
- Map `/etc/prometheus/targets` maken.
- `guests.yml` schrijven: een lus over de groep `guests` die per machine `<ip>:9100` en een label met de naam schrijft. Prometheus leest dit bestand vanzelf opnieuw in (`file_sd`).
- Eenmalig de job `guests` in `prometheus.yml` zetten, met `blockinfile` tussen markeringen. `promtool check config` controleert de configuratie eerst; bij een fout wordt er niets weggeschreven. Daarna herstart Prometheus (via een handler, alleen als er iets veranderd is).

## B14. [update-cluster.yml](Bugfixes/update-cluster.yml) – updates via Ansible

```bash
ansible-playbook -i inventory.ini update-cluster.yml --check --tags nodes   # Alleen kijken wat er zou veranderen
```

- **Nodes:** `serial: 1`, dus één node tegelijk. Eerst `ceph health`; is Ceph niet `HEALTH_OK`, dan stopt het. Daarna `apt dist-upgrade` (Proxmox-updates hebben dat nodig). Het meldt alleen of een herstart nodig is en herstart niet zelf.
- **Guests:** `serial: 5`, dus vijf tegelijk, met `apt upgrade safe`.
- Met `--tags nodes` of `--tags guests` draai je één deel.

## B15. [create-vm.sh](Bugfixes/create-vm.sh) – test-VM in bash

Draai op S1, want daar staat de Debian-ISO.
- `set -e` – stopt bij de eerste fout.
- `pvesh get /cluster/nextid --vmid 905` geeft een fout als 905 al ergens in het cluster bestaat, en dan stopt het script.
- `qm create` (2 GB, 2 cores, `vmbr0`), daarna een disk van 10 GB in `Vmpool`, de ISO als cd-rom en de bootvolgorde cd → disk.
- Toont de configuratie; starten doe je zelf met `qm start 905`.

## B16. [create-lxc.sh](Bugfixes/create-lxc.sh) – test-LXC in bash

- `set -euo pipefail` – stopt bij een fout, een lege variabele of een fout in een pipe.
- Dezelfde controle op het ID (906).
- Een willekeurig rootwachtwoord met `openssl rand`, dus geen wachtwoord in het script.
- `pct create` met de Debian-template, 8 GB op `Vmpool`, 1 GB, 2 cores, DHCP, unprivileged, `nesting=1`, en direct starten (`--start 1`).
- **Unprivileged:** root in de container is geen root op de node. Valt de container in verkeerde handen, dan kan die niet bij de node.

## B17. [test-diensten.py](Bugfixes/test-diensten.py) – bewijs dat de diensten werken

```bash
python3 test-diensten.py inventory.ini   # Draai op de Ansible-VM
```

- `laad_inventory` – laat `ansible-inventory --list` de inventory lezen, zodat groepen en subgroepen precies zo kloppen als bij Ansible.
- `hosts_in_groep` – alle hosts van een groep, ook die in subgroepen (nodig voor `guests`).
- `http_status` – geeft de HTTP-code of de foutmelding.
- `prometheus_up` – vraagt via de API van Prometheus `up{job="guests"}` op: 1 = UP, 0 = DOWN.
- **Tests:**
  1. WordPress `/` geeft 200.
  2. Twenty `:3000/client-config` geeft 200. Die gebruikt de database, `/healthz` niet.
  3. Elke guest staat UP in Prometheus.
- Eindigt met "X van Y geslaagd" en exitcode 1 als er iets fout is.

---

# Deel C – Extra bestanden in `demo-config/`

| Bestand | Wat |
|---------|-----|
| [scripts/ipset-koppelen.sh](demo-config/scripts/ipset-koppelen.sh) | Interactief: vraagt een naam en een IP, controleert ze, zet de naam in kleine letters (namen zijn hoofdlettergevoelig), maakt de IP-set aan als die nog niet bestaat (`pvesh create /cluster/firewall/ipset`) en voegt het IP toe. Een los IP wordt `/32`. Zo hoef je niet via de GUI. |
| [ansible/monitoring.yml](demo-config/ansible/monitoring.yml) | Oudere test: maakt monitoring-LXC 222 (`.222`), zet daar Node Exporter op en voegt hem met de hand toe aan Prometheus. Vervangen door `monitoring-agents.yml`. Bevat nog een wachtwoord in platte tekst. |
| [ansible/wordpress-users.yml](demo-config/ansible/wordpress-users.yml) | Alternatief met `wpadmin1`/`wpadmin2`: maakt per gebruiker een eigen key aan en zet wachtwoordlogin uit. Niet in gebruik; het cluster gebruikt `beheerder1/2` uit `wordpress.yml`. |
| [monitoring/prometheus.yml](demo-config/monitoring/prometheus.yml) | De Prometheus-configuratie: zichzelf (`:9090`), de monitoring-VM (`:9100`) en S1–S3 (`:9100`). De job `guests` komt erbij via `monitoring-agents.yml`. |
| [proxmox/storage.cfg](demo-config/proxmox/storage.cfg) | `local` (bestanden), `local-lvm` (lokale disks) en `Vmpool` (Ceph-RBD voor alle VM's en containers). |
| [proxmox/firewall/13x.fw](demo-config/proxmox/firewall/) | De CRM-firewall vóór de fixes. In `130.fw` staat een handmatige regel die SSH vanaf `10.151.17.49` blokkeert. |
| Overige bestanden | Oudere versies van de bestanden in `Bugfixes/`. Gebruik die in `Bugfixes/`. |

---

# Deel D – Zelf nakijken

```bash
pvecm status                             # Quorum: stemmen en "Quorate: Yes"
ceph -s                                  # Gezondheid van Ceph, OSD's en monitors
ha-manager status                        # Op welke node elke HA-VM nu draait
ha-manager rules config                  # De node-affinity-regels
cat /etc/pve/ha/resources.cfg            # Welke VM's onder HA vallen
cat /etc/pve/firewall/130.fw             # Firewallregels van CRM-VM 130
pvesh get /cluster/firewall/options      # Staat de datacenter-firewall aan?
qm config 130                            # Hardware, netwerk en cloud-init van VM 130
pct config 120                           # Specs en netwerk (rate=6.25) van WordPress-site 1
qm listsnapshot 130                      # Snapshots van VM 130 (op de node waar hij draait)
cat /etc/cron.d/twenty-vm-snapshots      # De snapshot-taak
cat /etc/prometheus/targets/guests.yml   # Op 10.24.20.10: welke machines Prometheus bewaakt
```
