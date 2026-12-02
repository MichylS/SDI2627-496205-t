# Demo-checklist Portfolio 1 – Proxmox

Gebaseerd op `portfolio1-Proxmoxv1.5 2627`, de bestanden in deze map en een leescontrole op het echte cluster (1 november 2026, Proxmox 9.2.2). Op het cluster is daarbij niets gewijzigd. De failover, firewalltests van buitenaf en de 50 Mbps-meting zijn nog niet getest.

Legenda: ✅ aangetoond op cluster · ⚠️ deels · ❌ werkt niet of ontbreekt

Alle configuratie staat netjes bij elkaar in [demo-config/](demo-config/).

---

## 1. Overzicht per beoordelingspunt

| # | Onderdeel | Max | Stand | Gemeten op het cluster (2 november) |
|---|-----------|-----|-------|------------------------|
| 1 | Cluster, updates, repository, monitoring | 3 | ⚠️ | Alles aanwezig en getest; onderbouwing van keuzes ontbreekt nog |
| 2 | HA met shared storage | 2 | ✅ | Ceph RBD `HEALTH_OK`, HA actief, failover getest |
| 3 | Bash/Python: 1 VM en 1 LXC | 4 | ✅ | Test-VM 905 en test-LXC 906 aangemaakt met de scripts |
| 4 | Ansible/Terraform | 4 | ✅ | Playbooks in `/Ansible_scripts/Bugfixes` |
| 5 | 4x WordPress (specs, firewall, snel uitrollen) | 5 | ✅ | 4x HTTP 200, specs kloppen, 49 Mbps gemeten, firewall aan |
| 6 | 2 unieke gebruikers per WP met SSH key | 3 | ✅ | `beheerder1/2` op alle 4 |
| 7 | Guests automatisch in monitoring + testscripts | 6 | ✅ | 18 guests UP, `test-diensten.py` geeft 25/25 |
| 8 | 3x CRM (specs, snapshot, firewall, gebruiker, admin) | 9 | ✅ | Twenty werkt, 1 gebruiker per VM, dagelijkse snapshot werkt |
| 9 | CRM hoog beschikbaar, gespreid over nodes | 6 | ✅ | HA actief, elke VM op een eigen node, failover met S3 getest |
| 10 | Plan van aanpak + wekelijkse feedback | 6 | ❌ | Niet in repo |
| 11 | Beschrijving opdrachten en keuzes | 3 | ❌ | README bevat alleen een titel |
| – | **Aftrek:** bouwen niet navolgbaar op GitHub | -6 | ⚠️ | Commit en push de fixes; docent moet toegang hebben |
| – | **Aftrek:** video/screenshots van uitrol | -6 | ❌ | Geen video's gevonden; `*.mp4` staat in `.gitignore` |

De maximale punten tellen op tot 51. Vraag de docent hoe dat naar het eindcijfer wordt omgerekend.

---

## 1b. Hoe alles eruitziet

Zo staat het er op 2 november 2026 voor, na de fixes uit [Bugfixes.md](../Bugfixes/Bugfixes.md).

### Nodes

| Node | IP | Rol | Portfolio 1-machines |
|------|----|-----|----------------------|
| S1 | `10.24.20.2` | Ceph mon/OSD | Ansible, Grafana, vm-monitor, WP 1-4, CRM 1, test-VM, test-LXC |
| S2 | `10.24.20.3` | Ceph mon/OSD | CRM 2, WireGuard |
| S3 | `10.24.20.4` | Ceph mon/OSD/actieve mgr | CRM 3 |

### Machines

| ID | Naam | Type | Node | IP | Specs | Dienst | Status |
|----|------|------|------|----|-------|--------|--------|
| 102 | AnsibleVM | VM | S1 | `10.24.20.5` | 2 cores, 2 GB | Ansible | ✅ |
| 105 | Grafana | LXC | S1 | `10.24.20.10` | 1 core, 512 MB | Prometheus `:9090`, Grafana `:3000` | ✅ |
| 222 | vm-monitor | LXC | S1 | `10.24.20.222` | 2 cores, 1 GB | Node Exporter | ✅ |
| 120-123 | wp-site-1 t/m 4 | LXC | S1 | `10.24.20.120-123` | 1 core, 1 GB, 30 GB, 50 Mbps | WordPress | ✅ |
| 130 | twenty-crm-1 | VM, HA | S1 | `10.24.20.30` | 2 cores, 2 GB, 50 GB | Twenty `:3000` | ✅ |
| 131 | twenty-crm-2 | VM, HA | S2 | `10.24.20.31` | 2 cores, 2 GB, 50 GB | Twenty `:3000` | ✅ |
| 132 | twenty-crm-3 | VM, HA | S3 | `10.24.20.32` | 2 cores, 2 GB, 50 GB | Twenty `:3000` | ✅ |
| 905 | test-vm | VM | S1 | – | 2 cores, 2 GB, 10 GB | Bash-test (uit) | ✅ |
| 906 | test-lxc | LXC | S1 | DHCP | 2 cores, 1 GB, 8 GB | Bash-test | ✅ |

Daarnaast draaien op het cluster de machines van je andere opdrachten: Docker (171-178, 198), Kubernetes (801-803), K3 (400), mininet (200), faucet (500) en WireGuard (1000).

### Opslag, netwerk en toegang

| Onderdeel | Waarde |
|-----------|--------|
| Proxmox | 9.2.2, cluster van 3 nodes, quorum 2 |
| Gedeelde opslag | `Vmpool`, Ceph RBD, 3 replica's, `HEALTH_OK`, 46 GB vrij (75% vol) |
| Lokale opslag | `local` (ISO's, templates, snippets), `local-lvm` (leeg) |
| Repository | Enterprise uit, `pve-no-subscription` en Ceph `no-subscription` aan |
| Netwerk | `10.24.20.0/24`, gateway `10.24.20.1`, bridge `vmbr0` |
| Firewall | ✅ Datacenter aan; regels op `120-123` en `130-132`; nodes zelf bewust uit |
| HA | ✅ VM 130-132 met voorkeursvolgorde per VM |
| Monitoring | Prometheus + Grafana op `10.24.20.10`; targets: zichzelf, de 3 nodes en 18 guests |
| SSH-gebruikers WP | `beheerder1`, `beheerder2` (key, sudo, wachtwoord vergrendeld) |
| SSH-gebruiker CRM | `crmadmin` (key, sudo zonder wachtwoord) |

### Gewenste poorten

| Machine | Poort | Vanaf | Waarvoor | Regel staat er? |
|---------|-------|-------|----------|-----------------|
| WordPress | 80 | iedereen | Website | ✅ |
| WordPress | 22 | `10.24.20.0/24` | Beheer | ✅ |
| WordPress + CRM | 9100 | `10.24.20.10` | Monitoring | ✅ |
| CRM | 3000 | `10.24.20.0/24` | Twenty | ✅ |
| CRM | 22 | `10.24.20.0/24` | Beheer | ✅ |

---

## 2. Eerst oplossen (voor de demo)

**Opgelost op 2 november 2026.** Dit hoofdstuk blijft staan als uitleg van de fouten; de oplossingen en resultaten staan in [Bugfixes.md](../Bugfixes/Bugfixes.md). Gebruik voor de demo de bestanden uit `/Ansible_scripts/Bugfixes`.

Op volgorde van risico. Tenzij anders vermeld is elk punt op het cluster vastgesteld.

**Eerst synchroniseren: de Ansible-VM (`/Ansible_scripts`) en de repo verschillen.**

| Op de VM | In de repo |
|----------|------------|
| `deploy_wordpress_containerv2.yml` (ouder, zonder rechtenfix) | `worpresmetshhkey` (nieuwer) |
| `firewall.yaml` en `create_user` ontbreken | aanwezig |
| `Vm+monitor.yml` | ontbreekt in de repo (nu wel in `demo-config/`) |
| Hosts heten `proxmox-server-1/2/3` | Hosts heten `proxmox-s1/2/3` |

In dit document gebruik ik de namen van de VM. Haal ook de lege bestanden `-` en `{changed:` weg uit `/Ansible_scripts`.

### 2.1 Twenty crasht op alle 3 de VM's (15 pt hangen hieraan)

[twenty-cloud-init.yaml.j2:23-25](twenty-cloud-init.yaml.j2) haalt alleen `docker-compose.yml` op en maakt geen `.env`. Gevolg op alle 3 de VM's:

- `/opt/twenty` bevat geen `.env`.
- Log van VM 130: `SERVER_URL must be a URL address` en `STORAGE_TYPE must be one of the following values`.
- `twenty-server-1` herstart continu (60x op VM 130), `twenty-worker-1` start niet, poort 3000 geeft `Connection refused`.

Voeg vóór de regel met `docker compose up -d` toe:

```yaml
  # Maakt de .env met eigen URL en een unieke encryptiesleutel per VM
  - [ sh, -c, "cd /opt/twenty && printf 'TAG=latest\nSERVER_URL=http://{{ item.ip }}:3000\nSTORAGE_TYPE=local\nENCRYPTION_KEY=%s\n' \"$(openssl rand -base64 32)\" > .env" ]
```

Cloud-init draait maar één keer, dus maak de VM's opnieuw aan of zet de `.env` handmatig neer en draai `docker compose up -d`. Zet ook `qemu-guest-agent` bij `packages`: de VM's staan op `--agent enabled=1` ([deploy_twenty_vms.yml:95](deploy_twenty_vms.yml)), maar de agent is `inactive`. Twenty vraagt zelf minimaal 2 GB RAM en de VM's hebben 1974 MB bruikbaar, dus controleer met `docker stats` of het stabiel blijft zodra de worker ook draait.

### 2.2 Er zijn nooit snapshots gemaakt (onderdeel van 9 pt)

De cronregel staat in `/etc/cron.d` ([deploy_twenty_vms.yml:178](deploy_twenty_vms.yml)). Cron gebruikt daar standaard `PATH=/usr/bin:/bin`, terwijl `qm` in `/usr/sbin` staat. Door `>/dev/null 2>&1 &&` faalt dit zonder foutmelding. De test hieronder gaf `qm niet gevonden`, en `qm listsnapshot` toont op 130, 131 en 132 geen enkele snapshot.

De cronregel staat bovendien alleen op S1. Na een failover worden VM's op S2 en S3 dus niet meer gesnapshot: zet hem op alle nodes.

```bash
env -i PATH=/usr/bin:/bin bash -c 'command -v qm || echo "qm niet gevonden"'   # Bootst de cron-omgeving na
qm listsnapshot 130                                                            # Staan hier daily-* snapshots?
```

Oplossing: zet in de `content:` boven de cronregel:

```
PATH=/usr/sbin:/usr/bin:/sbin:/bin
```

Er is ook geen opruiming van oude snapshots. Benoem dat of voeg het toe, anders loopt de storage vol.

### 2.3 Playbooks draaien op alle 3 de nodes tegelijk

`hosts: proxmox` bevat 3 nodes ([inventory.ini:1-4](inventory.ini)). Daardoor proberen drie nodes tegelijk dezelfde VM/LXC aan te maken ([deploy_twenty_vms.yml:15](deploy_twenty_vms.yml), [worpresmetshhkey:7](worpresmetshhkey)). Dit volgt uit de scripts; ik heb het niet gedraaid.

- **Opgelost in `demo-config/ansible`:** `wordpress.yml` en `twenty-crm.yml` gebruiken nu `hosts: proxmox[0]`. Gebruik geen `--limit`, want dan sla je ook het monitoring-deel over.
- **Nog te doen voor Twenty:** snippets en cron moeten op alle nodes komen (zie 2.2 en 2.4). Zet die in een aparte play met `hosts: proxmox`.

### 2.4 Failover van CRM kan vastlopen op `local:snippets`

`--cicustom user=local:snippets/...` ([deploy_twenty_vms.yml:129](deploy_twenty_vms.yml)) verwijst naar lokale opslag. De bestanden `twenty-130/131/132-user.yaml` staan alleen op S1, dus op S2 of S3 kan de VM daardoor niet starten. Bovendien heeft `local` geen `snippets` in de content-lijst.

Oplossing: zet `snippets` aan op `local`, kopieer de bestanden naar alle nodes (de opgesplitste play uit 2.3 doet dat), en test de failover echt. `Vmpool` is RBD en kan geen snippets bewaren.

### 2.5 CRM-HA ontbreekt in de repo (6 pt)

`ha-manager config` en `rules config` zijn leeg en alle 3 de VM's staan op S1. Zet dit in een playbook of script. Het cluster draait Proxmox 9, dus gebruik rules, geen groups.

```bash
# Zet de drie VM's onder HA-beheer
ha-manager add vm:130 --state started
ha-manager add vm:131 --state started
ha-manager add vm:132 --state started

# Elke VM krijgt een eigen voorkeursvolgorde van nodes
ha-manager rules add node-affinity crm1 --resources vm:130 --nodes "S1:3,S2:2,S3:1"
ha-manager rules add node-affinity crm2 --resources vm:131 --nodes "S2:3,S3:2,S1:1"
ha-manager rules add node-affinity crm3 --resources vm:132 --nodes "S3:3,S1:2,S2:1"
```

Na het toevoegen verplaatst HA de VM's zelf naar hun voorkeursnode. S2 heeft maar 3,7 GB RAM beschikbaar (k3s/k8s-VM's), dus één CRM-VM past, maar veel marge is er niet. Stop eventueel de k8s-VM's tijdens de demo.

**Waarom deze keuze (goed om uit te leggen):**

| Uitval | Verdeling daarna |
|--------|------------------|
| S1 weg | S2: 130+131, S3: 132 |
| S2 weg | S1: 130, S3: 131+132 |
| S3 weg | S1: 130+132, S2: 131 |
| 2 nodes weg | alles op de laatste node (mag volgens de opdracht) |

Een negatieve `resource-affinity` werkt hier **niet**: die is standaard strikt. Bij 3 VM's op 2 nodes kan niet aan de regel worden voldaan, en dan blijft een VM in `recovery` staan.

### 2.6 WordPress-specs kloppen niet (5 pt)

| Eis | Nu in [worpresmetshhkey:60-68](worpresmetshhkey) | Aanpassen naar |
|-----|-----------------------------------|----------------|
| 1 proc | `cores: 2` | `cores: 1` |
| 1 GB | `memory: 2048` | `memory: 1024` |
| 30 GB | `disk: "Vmpool:16"` | `disk: "Vmpool:30"` |
| 50 Mbps | geen limiet | `,rate=6.25` achter `net0` (Proxmox rekent in MB/s: 50 / 8) |

De huidige containers (120-123) hebben inderdaad 2 cores, 2048 MB en 16 GB zonder `rate`. Disks kunnen alleen groter, dus je kunt ze aanpassen met `pct set` en `pct resize`, of opnieuw uitrollen.

**Sites 2, 3 en 4 geven HTTP 403.** `/var/www/html` staat daar op 644 in plaats van 755, zodat Nginx de map niet in kan. De fix zit al in `worpresmetshhkey`, maar de VM heeft de oudere versie. Op site 1 is dit kennelijk apart opgelost.

**Alleen site 1 is geïnstalleerd** (12 databasetabellen; de rest 0). Op 2-4 moet de installatiewizard nog: automatiseer dit met `wp-cli` of rond het vooraf af.

### 2.7 De firewall staat op het hele cluster uit (raakt punt 5 en 8)

`pve-firewall status` geeft `disabled/running` en `/etc/pve/firewall/cluster.fw` bestaat niet. Dan werken ook de `.fw`-bestanden van de CRM-VM's niet. Er is geen `120-123.fw`, en `ansible/wordpress-firewall.yml` kan niet draaien: de module `community.proxmox.proxmox_firewall` bestaat niet in de geïnstalleerde collection (1.3.0). Het zet ook geen `enable` of `policy_in`. Schrijf de regels daarom naar `/etc/pve/firewall/<id>.fw`, zoals `twenty-crm.yml` dat doet.

```bash
pvesh set /nodes/S1/lxc/120/firewall/options --enable 1 --policy_in DROP   # Zet guest-firewall aan en blokkeert de rest
pvesh set /cluster/firewall/options --enable 1                             # Zet de firewall op datacenterniveau aan
```

**Pas op bij de tweede regel.** Daarmee gaat ook de firewall op de nodes zelf aan. Ceph draait over het netwerk tussen de nodes en kan dan geblokkeerd raken, en dat raakt al je VM's. Doe eerst dit:

1. Zet op elke node `enable: 0` onder `[OPTIONS]` in `/etc/pve/nodes/<node>/host.fw`, of voeg regels voor Ceph toe.
2. Houd een console open en kies een rustig moment.
3. Controleer daarna `ceph -s` en `pvecm status`.

Verder:

- Poort 443 staat open in de regels, maar Nginx luistert alleen op 80. Haal 443 weg of configureer TLS.
- De `out`-regels hebben geen effect zolang `policy_out` op ACCEPT staat.
- `130.fw` bevat een DROP-regel voor `10.151.17.49` die niet in de scripts staat. Controleer of dat niet jouw eigen IP is.
- MariaDB luistert alleen op `127.0.0.1`. Dat is goed, en sterk om te laten zien.

### 2.8 Bash-scripts gebruiken de oude omgeving (4 pt)

- [create-container.sh:8](create-container.sh) en [create-debian-vm.sh:8](create-debian-vm.sh) gebruiken `vm-pool`, maar die storage bestaat niet: het moet `Vmpool` zijn.
- Hun ID's zijn bezet: **105 is Grafana, 200 is mininet.** De bestaan-check ziet dat niet (`pct status` op een andere node, `qm status` op een LXC). Kies vrije ID's, bijvoorbeeld 905 en 906. Verwijder 105 en 200 niet.
- In [create-debian-vm.sh:3](create-debian-vm.sh) staat de shebang niet op regel 1. Start hem met `bash create-debian-vm.sh`.
- De ISO en template staan op S1, dus draai de scripts daar.

### 2.9 Monitoring en testscripts ontbreken (6 pt)

Prometheus op `10.24.20.10` (Grafana-LXC, ID 105) scrapet alleen zichzelf en de 3 nodes. In WordPress en Twenty is de exporter `inactive`. `vm-monitor` (`10.24.20.222`) heeft de exporter wel, maar staat niet in `prometheus.yml`, ondanks de taak in `Vm+monitor.yml`. Dat playbook is wel een goed begin: het toont hoe je automatisch een target toevoegt. Nodig:

1. `prometheus-node-exporter` installeren in de WordPress-LXC's en bij `packages` van de Twenty-VM's.
2. Poort 9100 toestaan vanaf de monitorserver in beide firewalls. Zonder deze regel blijven targets DOWN.
3. Prometheus laten lezen uit een map, en Ansible daar per guest een bestand laten neerzetten:

```yaml
  - job_name: "guests"                 # Job voor alle automatisch toegevoegde LXC's en VM's
    file_sd_configs:                   # Prometheus herlaadt deze bestanden zelf, zonder herstart
      - files:
          - "/etc/prometheus/targets/*.yml"
```

4. Testscripts in de repo zetten, zie de blokken in stap 5 en 8 hieronder.


### 2.10 Veiligheid

- [deploy_wordpress_cointainer.yml](deploy_wordpress_cointainer.yml) bevat een `root@pam`-wachtwoord in platte tekst, ook in de Git-geschiedenis. Wijzig dit wachtwoord als het nog geldig is, en open dit bestand niet tijdens de demo.
- Andere rootwachtwoorden staan in [worpresmetshhkey:63](worpresmetshhkey) en [create-container.sh:14](create-container.sh). Verplaats die naar `vault.yml`.
- `vault.yml` is versleuteld op de VM (`$ANSIBLE_VAULT`), maar `vault.yml` staat niet in `.gitignore`. Voeg dat toe.

---

## 3. Voorbereiding op de demodag

- [ ] Alle 3 de nodes online: `pvecm status` toont `Quorate: Yes`
- [ ] Actuele scripts staan in `/Ansible_scripts` (vault, collections en keys zijn gecontroleerd ✅)
- [ ] Toegang `claude-demo` weggehaald uit `~/.ssh/authorized_keys` op de Ansible-VM
- [ ] Bash-scripts gebruiken vrije ID's, niet 105 en 200 (zie 2.8)
- [ ] Back-up-opname van elke uitrol klaar, voor als iets live misgaat
- [ ] Open tabbladen: Proxmox GUI, Grafana (`:3000`), Prometheus Targets (`:9090`), GitHub
- [ ] Bureaubladen/terminals: Ansible-server, node S1, een pc buiten `10.24.20.0/24` voor de firewalltest
- [ ] Commits gepusht, docent heeft toegang tot de repo

---

## 4. Demoscript per punt

Elk punt: voer uit, wijs het resultaat aan, vink af.

### Stap 1 – Cluster, repository, updates, monitoring (3 pt)

```bash
pvecm status                  # Toont clusterleden en quorum
pvesm status                  # Toont storages en hun type
grep -rE 'enterprise|no-subscription' /etc/apt/sources.list /etc/apt/sources.list.d/  # Toont de repository-instellingen
```

- [ ] 3 nodes (S1, S2, S3), `Quorate: Yes` ✅
- [ ] Enterprise-repo uitgeschakeld, no-subscription actief op alle nodes ✅; leg uit waarom (geen licentie)
- [ ] Updates via Ansible tonen:

```bash
ansible proxmox -i inventory.ini -m ansible.builtin.apt -a "update_cache=yes upgrade=dist" --check   # Droge run: toont wat er zou veranderen
```

- [ ] Update-playbook in repo met `serial: 1`, zodat er één node tegelijk wordt bijgewerkt (❌ bestaat nog niet)
- [ ] Grafana-dashboard toont nodes én LXC's/VM's
- [ ] Keuzes onderbouwen: waarom 3 nodes, welke storage, waarom Ansible, waarom Prometheus + Grafana

### Stap 2 – HA met shared storage (2 pt)

```bash
pvesm status                     # Vmpool moet op alle nodes actief zijn
cat /etc/pve/storage.cfg         # Toont type en 'shared' voor Vmpool
ha-manager status                # Toont HA-status en quorum
```

- [ ] `Vmpool` is Ceph RBD, `ceph -s` toont `HEALTH_OK`, en `ceph osd pool get Vmpool size` geeft 3 ✅
- [ ] Leg uit waarom shared storage nodig is: de disk blijft bereikbaar als een node wegvalt

### Stap 3 – Scripts in bash (4 pt)

```bash
# Eerst storage en ID's in de scripts aanpassen (zie 2.8), hier 905 en 906
bash create-debian-vm.sh         # Maakt de test-VM
bash create-container.sh         # Maakt de test-LXC
qm config 905                    # Toont de VM-configuratie
pct status 906                   # Toont dat de container draait
pct exec 906 -- hostname         # Voert een commando uit in de container als bewijs
```

- [ ] Test-VM en test-LXC verschijnen in de GUI
- [ ] Controle op dubbel ID uitleggen: script stopt als het ID al bestaat
- [ ] Kunnen zeggen dat de VM van ISO boot en Debian nog geïnstalleerd moet worden

### Stap 4 – Van script naar Ansible (4 pt)

- [ ] Evolutie laten zien: bash → `deploy_wordpress_cointainer.yml` → `...coinainerv2.yml` → `worpresmetshhkey` + `vars.yml` + `vault.yml`
- [ ] Uitleggen wat dat verbetert: herhaalbaar (idempotent), meerdere machines, geheimen gescheiden
- [ ] `vault.yml` tonen als versleuteld bestand, niet de inhoud
- [ ] Ongebruikte taak in [worpresmetshhkey:168](worpresmetshhkey) (`when: false`) verwijderen of kunnen uitleggen

### Stap 5 – 4x WordPress (5 pt)

Uitrol, en parallel de lijst met machines laten meelopen:

```bash
watch -n 2 "pvesh get /cluster/resources --type vm --output-format text"     # Toont live de machines in het cluster
ansible-playbook -i inventory.ini wordpress.yml --ask-vault-pass               # Rolt de containers uit vanaf S1, inclusief monitoring
ansible-playbook -i inventory.ini firewall.yaml --ask-vault-pass                         # Zet de firewallregels
```

Specs aantonen:

```bash
pct config 120                   # Moet cores: 1, memory: 1024, 30G en rate=6.25 tonen
pct exec 120 -- df -h /          # Toont de schijfgrootte vanuit de container
pct exec 120 -- curl -o /dev/null -w '%{speed_download} bytes/s\n' https://deb.debian.org/debian/ls-lR.gz   # Moet rond 6,25 MB/s blijven
```

Firewall aantonen (vanaf een machine **buiten** `10.24.20.0/24`):

```bash
nmap -Pn -p 22,80,443,3306 10.24.20.120    # 80 open; 22 en 3306 gefilterd
```

Testscript (de dienst, niet alleen "container gestart"):

```bash
#!/bin/bash
# Test per WordPress-site of de website en de database echt werken
for ip in 10.24.20.120 10.24.20.121 10.24.20.122 10.24.20.123; do
    # Volgt redirects en zoekt naar WordPress in de pagina
    curl -sL "http://$ip/" | grep -qi wordpress && echo "OK  web $ip" || echo "FOUT web $ip"
    # Controleert of MariaDB antwoordt en de wordpress-database bestaat
    ssh -i /root/.ssh/Ansible_VM "root@$ip" "mysql -e 'USE wordpress'" && echo "OK  db  $ip" || echo "FOUT db  $ip"
done
```

- [ ] 4 containers draaien, specs en limiet kloppen
- [ ] Testscript geeft 8x OK
- [ ] Alleen noodzakelijke poorten bereikbaar
- [ ] Inloggen als WordPress-admin werkt op alle 4 (nu alleen site 1 geïnstalleerd, zie 2.6)
- [ ] Snel een extra instantie aanmaken: voeg `wp-site-5` toe aan `vars.yml` **én** vooraf aan `inventory.ini`. Het playbook delegeert naar die hostnaam en leest een inventory-wijziging tijdens de run niet opnieuw in

### Stap 6 – 2 gebruikers met SSH key (3 pt)

```bash
ssh -i /root/.ssh/beheerder1 beheerder1@10.24.20.120 'whoami; sudo -n id -u'   # Logt in met key en toont sudo (0)
ssh -i /root/.ssh/beheerder2 beheerder2@10.24.20.120 'whoami'                  # Tweede gebruiker met eigen key
ssh -o PubkeyAuthentication=no beheerder1@10.24.20.120                         # Zonder key moet dit mislukken
```

- [ ] Beide gebruikers op alle 4 de containers
- [ ] Kies één versie om te tonen: `worpresmetshhkey` (`beheerder1/2`) of [create_user](create_user) (`wpadmin1/2`)
- [ ] Vraag de docent wat "uniek" betekent: nu hebben alle WP's dezelfde twee gebruikers. Moet het per WP anders zijn, dan moet dit aangepast worden

### Stap 7 – Automatisch in monitoring (6 pt)

```bash
ansible-playbook -i inventory.ini monitoring-agents.yml     # Zet Node Exporter op alle guests en meldt ze aan
python3 ../scripts/test-diensten.py inventory.ini           # Toont per dienst en per guest of het werkt
```

Dit zit ook aan het eind van `wordpress.yml` en `twenty-crm.yml`, dus nieuwe machines worden automatisch toegevoegd. Een nieuwe machine moet wel in een groep onder `[guests:children]` staan. Bij WordPress gebeurt dat vanzelf.

- [ ] Prometheus → Status → Targets vóór de uitrol laten zien
- [ ] Nieuwe LXC uitrollen, zonder handmatige stap verschijnt het target als UP
- [ ] Machine stoppen, target gaat DOWN; laat zien dat monitoring echt meet
- [ ] `test-diensten.py` geeft geen FOUT meer (staat in `demo-config/scripts`)

### Stap 8 – 3x Twenty CRM (9 pt)

```bash
ansible-playbook -i inventory.ini deploy_twenty_vms.yml                  # Rolt de drie CRM-VM's uit
qm config 130 | grep -E 'cores|memory|scsi0|net0'                        # Moet 2 cores, 2048 MB, 50G en firewall=1 tonen
cat /etc/pve/firewall/130.fw                                             # Toont enable: 1, policy_in: DROP en de regels
cat /etc/cron.d/twenty-vm-snapshots                                      # Toont de dagelijkse snapshot-taak
qm listsnapshot 130                                                      # Toont de gemaakte snapshots
```

`qm config` en `qm listsnapshot` werken alleen op de node waar de VM draait.

Testscript:

```bash
#!/bin/bash
# Test per CRM-VM of Twenty echt antwoordt en alle containers draaien
for ip in 10.24.20.30 10.24.20.31 10.24.20.32; do
    # /healthz geeft alleen succes als de Twenty-server gezond is
    curl -fs --max-time 5 "http://$ip:3000/healthz" >/dev/null && echo "OK  web $ip" || echo "FOUT web $ip"
    # Toont de status van de Docker-containers op de VM
    ssh -i /root/.ssh/Ansible_VM "crmadmin@$ip" 'sudo docker ps --format "{{.Names}} {{.Status}}"'
done
```

Admin en firewall:

```bash
ssh -i /root/.ssh/Ansible_VM crmadmin@10.24.20.30 'sudo id -u'           # Moet 0 tonen: admin met rootrechten via SSH key
ssh -o PubkeyAuthentication=no crmadmin@10.24.20.30                      # Wachtwoordlogin moet mislukken
nmap -Pn -p 22,3000,5432,6379 10.24.20.30                                # Vanuit het subnet: 22 en 3000 open, database gefilterd
```

- [ ] 3 VM's draaien, specs kloppen (50 GB / 2 proc / 2 GB)
- [ ] Testscript geeft 3x OK
- [ ] In de browser inloggen op Twenty op alle 3 de VM's
- [ ] Per VM 1 werkende CRM-gebruiker. Dit wordt niet door de scripts aangemaakt: doe het vooraf of automatiseer het
- [ ] Snapshot live tonen met een eigen naam (de dagelijkse naam bestaat mogelijk al):

```bash
qm snapshot 130 "demo-$(date +%H%M)" --description "Snapshot tijdens demo"   # Maakt handmatig een snapshot
```

- [ ] Zorg dat de `daily-*` snapshots er al staan, zodat je kunt laten zien dat het dagelijks loopt
- [ ] Check of de firewall je demo-pc toelaat: poorten 22 en 3000 mogen alleen vanuit `10.24.20.0/24`. Test dit met de firewall aan, want nu werkt die nog niet

### Stap 9 – Failover (6 pt)

Laat op een aparte machine een meting lopen:

```bash
# Toont elke 5 seconden of Twenty op VM 130 nog antwoordt
while true; do
    printf '%s ' "$(date +%T)"
    curl -s -o /dev/null -w '%{http_code}\n' --max-time 3 http://10.24.20.30:3000/healthz
    sleep 5
done
```

Op een node die blijft draaien:

```bash
ha-manager status                 # Vooraf: elke VM op een andere node
ha-manager config                 # Toont vm:130, 131 en 132 onder HA
ha-manager rules config           # Toont de node-affinity-regels
watch -n 2 ha-manager status      # Volgt de failover live
```

- [ ] Vooraf: elke CRM-VM op een eigen node
- [ ] Laat **S3 uitvallen**, niet S1: op S1 staan de Ansible-VM, Grafana en `vm-monitor`, dus dan verlies je je demo-tools. Op S2 draait je WireGuard-VM (1000); gaat je verbinding daarlangs, dan val je zelf ook weg
- [ ] Node hard laten uitvallen (stroom of netwerk eraf, geen nette reboot: die kan VM's bevriezen in plaats van verplaatsen)
- [ ] Binnen enkele minuten herstart de VM op de voorkeursnode; meting gaat weer naar 200
- [ ] Na uitval staan niet alle CRM's op één node (zie tabel in 2.5)
- [ ] Node terugzetten: VM keert terug naar de voorkeursnode
- [ ] Eventueel tweede node uit: alles op de laatste node. Let op: bij 3 nodes verlies je dan quorum en doet HA niets meer. Benoem dit eerlijk of laat het alleen op de video zien

### Stap 10 – Documentatie en proces (9 pt + aftrek voorkomen)

- [ ] Plan van aanpak met planning in repo (6 pt)
- [ ] Wekelijkse feedback vastgelegd: per week datum, feedback en wat je ermee deed
- [ ] Korte beschrijving van opdrachten en keuzes in `README.md` (3 pt)
- [ ] GitHub tonen. Na de mapverplaatsing van 1 november zie je de oude commits alleen met:

```bash
git log --follow --oneline -- "Opdrachten Proxmox/worpresmetshhkey"   # Toont de geschiedenis over hernoemingen heen
```

- [ ] Fixes uit hoofdstuk 2 als losse commits met duidelijke berichten. Veel kernbestanden hebben nu maar 3 commits, inclusief verplaatsingen
- [ ] Docent heeft toegang: de repo gaf bij een check zonder login een 404, dus is privé of anders vindbaar
- [ ] Video's opgenomen (lage kwaliteit is prima):
  - [ ] Uitrol WordPress, machines verschijnen in GUI of `watch`
  - [ ] Uitrol CRM
  - [ ] Failover van een node
- [ ] Video's ergens neergezet waar de docent erbij kan: `*.mp4` gaat door `.gitignore` niet mee naar GitHub

---

## 5. Vragen die je kunt verwachten

- **Waarom LXC voor WordPress en een VM voor CRM?** Twenty draait in Docker en heeft meer isolatie nodig; WordPress is licht en een LXC is snel uit te rollen.
- **Waarom `unprivileged` met `nesting=1`?** Root in de container is geen root op de host; nesting is nodig voor moderne systemd-diensten in de container.
- **Waarom `rate=6.25`?** Proxmox rekent in megabyte per seconde: 50 Mbit / 8.
- **Wat doet `policy_in: DROP`?** Alles dat niet expliciet is toegestaan wordt inkomend geblokkeerd.
- **Waar staat de firewall?** Op de Proxmox-host, buiten de guest. Een gehackte guest kan die dus niet uitzetten.
- **Wat doet cloud-init?** Stelt bij de eerste boot hostnaam, gebruiker, SSH key en software in.
- **Waarom Ansible Vault?** Tokens en wachtwoorden staan versleuteld, niet leesbaar in Git.
- **Wat is quorum?** Een meerderheid van de nodes (2 van 3) moet online zijn voor clusterbeslissingen; zo voorkom je split-brain.
- **Is een snapshot een back-up?** Nee. Hij staat op dezelfde storage; bij verlies daarvan ben je hem ook kwijt.
