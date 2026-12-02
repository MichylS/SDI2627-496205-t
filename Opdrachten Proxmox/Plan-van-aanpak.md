# Portfolio 1 – Proxmox: plan van aanpak, planning en onderbouwing

Michyl Stuurop – 496205 – SDI 2026-2027

Dit document dekt drie onderdelen van de beoordeling:

| Onderdeel | Punten | Hoofdstuk |
|-----------|--------|-----------|
| Inrichting cluster: onderbouwen van keuzes (deel van punt 1) | deel van 3 | 3 |
| Plan van aanpak en planning met wekelijkse feedback | 6 | 1 en 2 |
| Korte beschrijving van de opdrachten en gemaakte keuzes | 3 | 4 |

---

## 1. Plan van aanpak

### Doel

Een Proxmox-cluster van drie nodes met gedeelde opslag, waarop WordPress-containers en CRM-VM's (Twenty CRM) automatisch worden uitgerold, beveiligd, gemonitord en hoog beschikbaar zijn.

### Omgeving

| Onderdeel | Waarde |
|-----------|--------|
| Nodes | S1 `10.24.20.2`, S2 `10.24.20.3`, S3 `10.24.20.4` (`/24`) |
| VLAN | 2420, getagd op de VM's |
| Domein | `sils.hanze.nl` |
| Ansible-VM (control node) | `10.24.20.5` |
| Monitoring-VM (Prometheus + Grafana) | `10.24.20.10` |
| WordPress-containers | `10.24.20.120` en verder |
| CRM-VM's (Twenty) | `10.24.20.30` – `10.24.20.32` (VMID 130–132) |

### Aanpak in fases

Ik werk van onder naar boven: eerst een stabiel fundament, dan automatiseren, dan de diensten erop. Elke fase bouwt voort op de vorige.

| Fase | Wat | Waarom in deze volgorde |
|------|-----|-------------------------|
| 1 | Cluster en quorum | Zonder quorum werken HA en Ceph niet |
| 2 | Ceph als gedeelde opslag | HA heeft opslag nodig die elke node kan lezen |
| 3 | Test-VM en test-LXC met bash | Eerst handmatig snappen wat `qm` en `pct` doen, daarna pas automatiseren |
| 4 | Ansible-control-node | Eén plek van waaruit alles wordt uitgerold |
| 5 | WordPress-containers + firewall + SSH-gebruikers | Eerste dienst, lichtste machines |
| 6 | Monitoring (Prometheus + Grafana) | Nieuwe machines moeten automatisch zichtbaar worden |
| 7 | CRM-VM's (Twenty), snapshots, HA-spreiding | Zwaarste onderdeel, bouwt voort op alles hiervoor |
| 8 | Testscripts, bugfixes, video's | Aantonen dat de diensten echt werken |

### Werkwijze

- Elk script en playbook komt in deze repo, zodat het bouwen navolgbaar is.
- Na elke stap controleer ik het resultaat (bijvoorbeeld `pvecm status`, `ceph -s`, HTTP-status van de dienst).
- Geheimen (wachtwoorden, API-token, Ceph-key) staan in Ansible Vault en niet in Git.

---

## 2. Planning en wekelijkse feedback

De data komen uit mijn aantekeningen en de commitgeschiedenis.

| Week | Periode | Gepland | Gerealiseerd | Feedback docent | Wat ik ermee deed |
|------|---------|---------|--------------|-----------------|-------------------|
| 37 | 7 – 13 sep | Cluster + quorum | Cluster `SDICluster` met 3 nodes, quorate; no-subscription-repo | *[invullen]* | *[invullen]* |
| 38 | 14 – 20 sep | Ceph | Partitie `sda4`, OSD's, 3 monitors, 3 managers, MDS en CephFS; RBD-pool voor VM-disks | *[invullen]* | *[invullen]* |
| 39 | 21 – 27 sep | Bash-scripts, start Ansible | Test-VM- en test-LXC-script; Ansible-VM met SSH-key; eerste WordPress-playbook | *[invullen]* | *[invullen]* |
| 40 | 28 sep – 4 okt | WordPress-firewall, SSH-gebruikers | IP-set-script, firewallregels per container, dynamisch script, API-token in Vault | *[invullen]* | *[invullen]* |
| 41 | 5 – 11 okt | Monitoring, CRM | Prometheus + Grafana, automatisch aanmelden; Twenty CRM; WordPress op eigen Debian i.p.v. TurnKey | *[invullen]* | *[invullen]* |
| 42 – 44 | 12 okt – 1 nov | (Docker en Kubernetes) | Aan het andere portfolio gewerkt | *[invullen]* | *[invullen]* |
| 45 | 2 – 3 nov | Afronden | 30 bugfixes, HA-spreiding, dagelijkse snapshots, testscript, failover-test | *[invullen]* | *[invullen]* |

---

## 3. Onderbouwing inrichting cluster (punt 1)

### 3.1 Drie nodes en quorum

Het cluster heet `SDICluster` en bestaat uit drie nodes. Proxmox gebruikt corosync: een node mag alleen beslissingen nemen als hij een meerderheid van de stemmen ziet. Met drie nodes is dat 2 van 3. Daardoor kan één node uitvallen zonder dat het cluster stopt. Met twee nodes zou bij uitval van één node het hele cluster stilvallen.

```bash
pvecm create SDICluster        # Op S1: maakt het cluster aan
pvecm add 10.24.20.2           # Op S2 en S3: voegt de node toe aan het cluster van S1
pvecm status                   # Controle: toont stemmen en quorum
pvecm nodes                    # Controle: toont alle nodes in het cluster
```

Resultaat van `pvecm status`:

| Veld | Waarde |
|------|--------|
| Transport | knet |
| Expected votes | 3 |
| Total votes | 3 |
| Quorum | 2 |
| Quorate | Yes |

### 3.2 Repository: no-subscription in plaats van enterprise

De enterprise-repository vraagt om een betaalde licentie; zonder licentie geeft `apt update` een fout. Ik heb op alle nodes de enterprise-repo uitgezet en de no-subscription-repo aangezet. Die krijgt dezelfde pakketten, alleen iets eerder en minder uitgebreid getest. Voor een leeromgeving is dat geen probleem.

### 3.3 Updates via orchestration

`update-cluster.yml` werkt de nodes **één voor één** bij. Zo houdt het cluster altijd quorum (2 van 3 blijven draaien). Het playbook herstart niet automatisch: het meldt alleen of een herstart nodig is. Een herstart verplaatst HA-VM's, en dat wil ik zelf kunnen inplannen.

### 3.4 Ceph als gedeelde opslag

Ik heb gekozen voor een hyperconverged Ceph-cluster: elke node levert zelf opslag en draait de Ceph-diensten.

| Keuze | Reden |
|-------|-------|
| Ceph i.p.v. NFS of lokale opslag | Geen single point of failure. Bij NFS valt alles weg als de NFS-server uitvalt; bij lokale opslag kan HA een VM niet op een andere node starten. |
| Partitie `sda4` op de resterende schijfruimte | De systeemschijf had nog vrije ruimte; zo hoefde er geen extra schijf bij |
| Een OSD per node | Ceph bewaart data op drie nodes, dus elke node kan uitvallen |
| Monitor op elke node | Ceph heeft net als Proxmox een eigen quorum; met 3 monitors mag er één uitvallen |
| Manager op elke node | Er is één actieve manager, de andere twee staan stand-by voor failover |
| Metadata-server + CephFS | Gedeeld bestandssysteem, gebruikt om te testen dat bestanden op alle nodes zichtbaar zijn |
| RBD-pool `Vmpool` | Blokopslag voor VM- en containerdisks |

```bash
parted /dev/sda                                       # Partitietool op de systeemschijf openen
mkpart primary 107GB 100%                             # Partitie 4 op de resterende ruimte
pveceph osd create /dev/sda4                          # Op elke node: partitie als OSD toevoegen
pveceph mon create                                    # Op elke node: Ceph-monitor
pveceph mgr create                                    # Op elke node: Ceph-manager (stand-by)
ceph osd pool create cephfs_metadata 32               # Pool voor CephFS-metadata
ceph osd pool create cephfs_data 32                   # Pool voor CephFS-data
ceph fs new PrimaryFS cephfs_metadata cephfs_data     # CephFS-bestandssysteem aanmaken
pveceph pool create vm-pool                           # Pool voor VM-disks
pvesm add rbd vm-pool --pool vm-pool --content images,rootdir   # Pool als storage in Proxmox zetten
```

Leerpunt: bij het mounten van CephFS gaf de admin-key een parse error. De `=` aan het eind van de key hoort erbij; zonder die tekens vindt de client de pool niet.

### 3.5 Monitoring van het cluster en de guests

Prometheus en Grafana draaien op een **VM** (`10.24.20.10`), niet in een container. Een container deelt de kernel van de host en kan daardoor geen eigen kernelmodules of kernelinstellingen gebruiken; sommige systeemaanroepen zijn beperkt. Een VM heeft een eigen kernel. Bovendien blijft de monitoring zo gescheiden van wat hij bewaakt.

Elke node, VM en container krijgt Node Exporter (poort 9100). `monitoring-agents.yml` zet die op nieuwe machines en voegt ze automatisch toe aan `prometheus.yml`. Zo verschijnt elke nieuwe machine vanzelf in Grafana.

---

## 4. Korte beschrijving van de opdrachten en keuzes

### 4.1 HA met gedeelde opslag

Door Ceph staan alle disks op elke node. Valt een node uit, dan start Proxmox HA de VM op een andere node. Getest op 3 november door S3 uit te zetten: Ceph bleef `HEALTH_OK`, quorum bleef `Yes`, en Twenty was na ongeveer 7 minuten weer bereikbaar.

### 4.2 Orchestration in bash

`create-vm.sh` en `create-lxc.sh` maken een test-VM (905) en een test-LXC (906). Ik ben met bash begonnen om eerst te begrijpen wat `qm` en `pct` precies doen. Het script controleert op het hele cluster of het ID al bestaat, omdat `qm status` alleen de eigen node ziet.

### 4.3 Orchestration in Ansible

| Keuze | Reden |
|-------|-------|
| Ansible i.p.v. Terraform | Ansible kan zowel de machines aanmaken als de software erin installeren; Terraform alleen het eerste |
| Aparte Ansible-VM | Eén beheerpunt; als een node uitvalt, kan ik nog steeds beheren |
| SSH-key i.p.v. wachtwoord | Geen wachtwoord in scripts; root-login met wachtwoord kan uit |
| API-token in Ansible Vault | Het token is in te trekken zonder het rootwachtwoord te wijzigen |
| Python-venv | De Proxmox-modules hebben `proxmoxer >= 2.3` nodig; die versie zit niet in de Debian-pakketten |

### 4.4 WordPress in containers

- **LXC i.p.v. VM:** een container start in seconden en gebruikt weinig geheugen. WordPress heeft geen eigen kernel nodig. Dat past bij de eis dat er snel nieuwe instanties moeten kunnen komen.
- **Eigen Debian-installatie i.p.v. TurnKey:** TurnKey mocht niet. Het playbook installeert nu zelf Apache, MariaDB en WordPress, en `wp-cli` voert de installatie uit.
- **Specs:** 1 core, 1 GB RAM, 30 GB disk, netwerk `rate=6.25` (MB/s = 50 Mbps). Gemeten: ongeveer 49 Mbps.
- **Twee SSH-gebruikers per site** met elk een eigen key; de keys staan in `vars.yml`.
- **Geheimen:** databasewachtwoord en WordPress-salts worden met `openssl rand` gemaakt en in Vault gezet.

### 4.5 Firewall

| Richting | Poort | Toegang | Doel |
|----------|-------|---------|------|
| In | TCP 22 | Alleen `10.24.20.0/24` | SSH-beheer |
| In | TCP 80 | Iedereen | WordPress |
| In | TCP 3000 | `10.24.20.0/24` en `145.33.205.0/24` (beheer-pc via VPN) | Twenty CRM |
| In | TCP 9100 | Alleen `10.24.20.10` | Node Exporter voor Prometheus |
| Uit | Alles | Overal | Updates, DNS, downloads |

Inkomend standaardbeleid is DROP: alles wat niet in de tabel staat, is dicht, zoals de database (3306/5432). Uitgaand staat alles open (`policy_out: ACCEPT`), zodat de machines updates en Docker-images kunnen downloaden. HTTPS (443) staat niet open, omdat Nginx alleen op poort 80 luistert.

De firewall staat aan per VM en per container, **niet op de nodes**. Ceph en corosync lopen over hetzelfde netwerk; een fout in de nodefirewall kan quorum en opslag van het hele cluster laten wegvallen. Met `ipset-koppelen.sh` maak je IP-sets aan zonder de GUI. Let op: namen van IP-sets zijn hoofdlettergevoelig, daarom zet het script ze om naar kleine letters.

### 4.6 CRM: Twenty CRM op drie VM's

- **Product:** Twenty CRM (COL-lid 2), gedraaid met Docker Compose.
- **VM i.p.v. container:** de opdracht vraagt om VM's (50 GB, 2 cores, 2 GB), en Docker draait betrouwbaarder in een VM dan in een LXC.
- **Cloud-init:** de VM's worden uit een Debian-cloud-image gemaakt en richten zichzelf in. Een controle voorkomt dat cloud-init bij een herstart de sleutel van Twenty overschrijft.
- **Swap van 2 GB:** met 2 GB RAM werd Twenty door het geheugentekort afgeschoten. De opdracht eist 2 GB RAM, dus heb ik swap toegevoegd in plaats van meer RAM.
- **Admin-account met root-rechten** dat alleen met een SSH-key inlogt, plus één werkende CRM-gebruiker per VM.
- **Dagelijkse snapshot:** een cron-taak op **alle** nodes om 02:30, zodat de snapshot ook werkt als de VM na een failover op een andere node staat. Het script bewaart de laatste 7.

### 4.7 Spreiding van de CRM-servers

Elke CRM-VM heeft een eigen voorkeursnode: 130 op S1, 131 op S2, 132 op S3. Valt één node uit, dan verhuist alleen die VM, en draaien er nooit alle drie op één node. Pas als twee nodes uitvallen, draaien ze samen op de laatste node.

Ik heb bewust **node-affinity** gekozen en geen strikte anti-affinity. Strikte anti-affinity verbiedt twee CRM-VM's op dezelfde node. Valt er dan één node uit, dan kan de derde VM nergens heen en blijft hij uit.

### 4.8 Testscripts

`test-diensten.py` toont aan dat de **dienst** werkt, niet alleen dat de machine draait:

- WordPress: de site geeft HTTP 200.
- Twenty: `/client-config` geeft 200. Eerst testte ik `/healthz`, maar dat endpoint gebruikt de database niet en gaf daardoor een vals OK.
- Monitoring: elke guest staat UP in Prometheus.

Vóór de bugfixes slaagde 1 van de 25 tests. Na de fixes gaven alle WordPress-sites en alle drie de Twenty-VM's 200, en stonden alle 18 guests UP in Prometheus.
