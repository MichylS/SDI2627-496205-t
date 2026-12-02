# Bugfixes portfolio 1 – Proxmox

Overzicht van alle reparaties aan de scripts en playbooks.

**Stand op 2 november 2026: de fixes zijn uitgevoerd op het cluster en getest.** Vóór de fixes slaagde 1 van de 25 tests. Let op: de eerdere 25 van 25 was te rooskleurig, zie fix 27 en 28. De map staat ook op de Ansible-VM in `/Ansible_scripts/Bugfixes`.

## Gemeten na de fixes

| Controle | Resultaat |
|----------|-----------|
| WordPress 1-4 | HTTP 200, alle 4 geïnstalleerd |
| Specs WordPress | 1 core, 1024 MB, 30 GB, `rate=6.25` op alle 4 |
| 50 Mbps-limiet | Download op site 1: 6,13 MB/s, ongeveer 49 Mbps |
| Twenty 1-3 | `/client-config` geeft 200, op elke VM 1 gebruiker met actieve workspace (3 november) |
| Prometheus | Alle 18 guests UP |
| Firewall | Status `enabled/running` |
| Firewall WordPress vanaf `10.24.20.5` | 80 en 22 open; 3306 en 9100 gefilterd |
| Firewall CRM vanaf `10.24.20.5` | 3000 en 22 open; 5432 en 9100 gefilterd |
| Ceph en quorum na de firewall | `HEALTH_OK`, `Quorate: Yes` |
| HA | 130 op S1, 131 op S2, 132 op S3, allemaal `started` |
| Snapshots | Handmatige test `daily-2026-11-02`; de cron zelf maakte `daily-2026-11-03` om 02:30 op alle drie de VM's, elk op een eigen node |
| Bash-scripts | Test-VM 905 aangemaakt (uit), test-LXC 906 draait; dubbel ID wordt geweigerd |
| `update-cluster.yml --check --tags nodes` | Geslaagd op 3 nodes; updates zijn niet geïnstalleerd |

`wordpress.yml` is op 3 november met `wp-site-5` volledig gedraaid, met de automatische stappen voor monitoring en firewall.

Failover is op 3 november getest door S3 te laten uitvallen. Daarna stond VM 132 weer op S3, Ceph en quorum waren in orde, en Twenty gaf na ongeveer 7 minuten opstarten weer 200. Swap kwam na de herstart vanzelf terug. Het tussenstadium (132 tijdelijk op S1) is niet door Claude waargenomen.

Niet getest: het opnieuw aanmaken van VM's met `twenty-crm.yml` (de VM's bestonden al, dus die taken zijn overgeslagen). Ook de firewall van buiten `10.24.20.0/24` is niet getest.

---

## 1. Wat is er aangepast

| # | Probleem | Oorzaak | Oplossing | Bestand |
|---|----------|---------|-----------|---------|
| 1 | Twenty crasht op alle VM's | Geen `.env`, dus `SERVER_URL` en `STORAGE_TYPE` leeg | `.env` met eigen URL en unieke sleutel per VM; bestaande sleutel wordt nooit overschreven | `twenty-afronden.yml`, `twenty-cloud-init.yaml.j2` |
| 2 | Cloud-init kon bij een herstart opnieuw draaien en de sleutel vervangen | Gewijzigd snippet geeft een nieuwe instance-id | `test -f`-controles in `runcmd` | `twenty-cloud-init.yaml.j2` |
| 3 | QEMU guest agent inactief | Pakket werd niet geïnstalleerd | Toegevoegd aan cloud-init en het afrondplaybook | `twenty-cloud-init.yaml.j2`, `twenty-afronden.yml` |
| 4 | Nooit snapshots gemaakt | Cron vindt `qm` niet in `/etc/cron.d`; fout werd onderdrukt | `PATH`-regel in de cron, apart script | `twenty-crm.yml`, `twenty-snapshot.sh` |
| 5 | Snapshots alleen op S1, oude bleven staan | Cron stond op één node, geen opruiming | Script en cron op alle nodes, bewaart de laatste 7 | `twenty-crm.yml`, `twenty-snapshot.sh` |
| 6 | Playbook maakte VM's vanaf 3 nodes tegelijk | `hosts: proxmox` met 3 nodes | Opgesplitst: voorbereiding op alle nodes, VM's alleen op `proxmox[0]` | `twenty-crm.yml`, `wordpress.yml` |
| 7 | Playbook faalde op bestaande VM's na een failover | `qm status` ziet alleen de eigen node | Controle op het hele cluster met `pvesh` | `twenty-crm.yml` |
| 8 | Failover zou mislukken | Snippets stonden alleen op S1, `local` stond ze niet toe | `snippets` aan op `local`, bestanden op alle nodes | `twenty-crm.yml` |
| 9 | Geen HA | Niet ingesteld | HA plus voorkeursvolgorde per VM | `ha-crm.yml`, `twenty-vars.yml` |
| 10 | WordPress-specs fout | 2 cores, 2 GB, 16 GB, geen limiet | 1 core, 1 GB, 30 GB, `rate=6.25`; bestaande containers worden aangepast | `wordpress.yml`, `wordpress-afronden.yml` |
| 11 | Sites 2-4 geven HTTP 403 | Mappen stonden op 644 | Rechten hersteld | `wordpress-afronden.yml` |
| 12 | Sites 2-4 niet geïnstalleerd | Wizard was niet geautomatiseerd | `wp-cli` installeert de site, met een eigen admin-wachtwoord per site | `wordpress-afronden.yml` |
| 13 | Firewall uit op het hele cluster | Geen `cluster.fw`, geen `120-123.fw` | Regels per container, datacenter-firewall aan, nodes bewust uit | `firewall.yml` |
| 14 | `firewall.yaml` kon niet draaien | Module `proxmox_firewall` bestaat niet in collection 1.3.0 | Vervangen door `.fw`-bestanden | `firewall.yml` |
| 15 | Geen guests in Prometheus | Geen exporter, geen koppeling | Exporter op alle guests, automatisch aanmelden | `monitoring-agents.yml` |
| 16 | Geen testscript | Ontbrak | Test WordPress, Twenty en Prometheus | `test-diensten.py` |
| 17 | Geen updates via orchestration | Ontbrak | Playbook, nodes één voor één | `update-cluster.yml` |
| 18 | Bash-scripts werkten niet | Storage `vm-pool` bestaat niet, ID's 105 en 200 bezet | `Vmpool`, ID's 905 en 906, controle op het hele cluster | `create-vm.sh`, `create-lxc.sh` |
| 19 | Shebang stond op regel 3 | Commentaar stond ervoor | Staat nu op regel 1 | `create-vm.sh` |
| 20 | Wachtwoorden in platte tekst | Vast wachtwoord in scripts | Weggehaald uit `wordpress.yml`, willekeurig in `create-lxc.sh` | `wordpress.yml`, `create-lxc.sh` |
| 21 | Dode taak in WordPress-playbook | Taak met `when: false` | Verwijderd | `wordpress.yml` |
| 22 | `vault.yml` kon in Git komen | Stond niet in `.gitignore` | Toegevoegd | `.gitignore` (hoofdmap repo) |
| 23 | `docker compose up` gaf een fout tijdens de uitrol | Eerste start duurt ongeveer 6 minuten, de healthcheck van compose geeft na ongeveer 2 minuten op | Eerst alleen de server starten, wachten op `/healthz`, daarna de worker | `twenty-afronden.yml` |
| 24 | Lege bestanden `-` en `{changed:` in `/Ansible_scripts` | Typefouten bij eerdere commando's | Verwijderd | Ansible-VM |
| 25 | Twenty niet bereikbaar vanaf de beheerders-pc | Pc zit in `145.33.205.0/24`, de regel stond alleen `10.24.20.0/24` toe | Poort 3000 open voor `145.33.205.0/24`, handmatig op het cluster gezet; SSH loopt via de Ansible-VM | `firewall.yml` |
| 26 | WordPress-sites dubbel in de inventory | Oude regels stonden nog onder het blok dat Ansible beheert | Dubbele regels verwijderd | `inventory.ini` |
| 27 | Twenty toonde `Unable to load Twenty` | Eerste start crashte na het aanmaken van schema `core`; daarna sloeg Twenty de inrichting over, terwijl `/healthz` 200 bleef geven | Leeg schema verwijderd (alleen bij 0 tabellen), database opnieuw ingericht | `twenty-afronden.yml` |
| 28 | Testscript gaf vals OK voor Twenty | `/healthz` gebruikt de database niet | Test gebruikt nu `/client-config` | `test-diensten.py` |
| 29 | `Workspace creation failed` op CRM 1, `twenty-crm-2` DOWN | Geheugen op: 2 GB RAM, geen swap, dus OOM-kills bij pieken | Swapbestand van 2 GB op elke VM, `vm.swappiness=10`; RAM blijft 2 GB zoals de opdracht eist | `twenty-afronden.yml` |
| 30 | Workspace aanmaken bleef mislukken op CRM 1 en 2 | De eerste poging werd door de OOM-kill halverwege afgebroken; elke retry botste op de half aangemaakte workspace (`WorkspaceMigrationBuilderException`) | Database van `.30` en `.31` gewist (`docker compose down -v`) met toestemming; `.env` behouden. Op `.32`, waar alleen na de swap-fix iets is geprobeerd, werkte het aanmaken direct | VM's 130 en 131 |
| 31 | `wordpress.yml` stopte bij een nieuwe container (`ssh-keyscan returned 1`) | Poort 22 is open voordat SSH sleutels kan geven; het playbook probeerde het één keer | Opnieuw proberen tot een minuut lang, daarna pas de sleutels opslaan | `wordpress.yml` |

### Bewuste keuzes

- **Node-affinity in plaats van anti-affinity:** strikte anti-affinity laat bij 3 VM's op 2 nodes één VM stilstaan.
- **Firewall op de nodes uit:** Ceph en corosync lopen over `10.24.20.0/24`. `firewall.yml` schrijft daarom eerst `host.fw` met `enable: 0`, en controleert daarna Ceph.
- **Handmatige firewallregels blijven staan:** de CRM-firewall wordt aangevuld, niet overschreven. De regel voor `10.151.17.49` in `130.fw` blijft dus bestaan.
- **Geen automatische herstart:** `update-cluster.yml` meldt alleen of een herstart nodig is.

---

## 2. Bestanden in deze map

| Bestand | Waarvoor | Vault nodig |
|---------|----------|-------------|
| `inventory.ini` | Alle hosts en de groep `guests` | – |
| `vars.yml`, `twenty-vars.yml` | Instellingen | – |
| `wordpress.yml` | Nieuwe WordPress-uitrol, compleet | Ja |
| `wordpress-afronden.yml` | Specs en installatie van WordPress | Nee |
| `twenty-crm.yml` | Uitrol Twenty, compleet (firewall, monitoring en HA inbegrepen) | Nee |
| `twenty-afronden.yml` | Maakt Twenty werkend | Nee |
| `twenty-cloud-init.yaml.j2` | Cloud-init van de CRM-VM's | – |
| `twenty-snapshot.sh` | Dagelijkse snapshots | – |
| `firewall.yml` | Firewall aan | Nee |
| `ha-crm.yml` | HA en spreiding | Nee |
| `monitoring-agents.yml` | Node Exporter en Prometheus | Nee |
| `update-cluster.yml` | Updates via Ansible | Nee |
| `create-vm.sh`, `create-lxc.sh` | Test-VM en test-LXC (draaien op S1) | – |
| `test-diensten.py` | Bewijst dat de diensten werken | – |

---

## 3. Uitvoervolgorde

Dit is al uitgevoerd, vanuit `/Ansible_scripts/Bugfixes`. Je hoeft het niet opnieuw te doen, maar het kan veilig nogmaals.

```bash
ansible-playbook -i inventory.ini twenty-afronden.yml          # Stap 1: Twenty werkend maken
ansible-playbook -i inventory.ini wordpress-afronden.yml       # Stap 2: WordPress afmaken
ansible-playbook -i inventory.ini monitoring-agents.yml        # Stap 3: Monitoring
ansible-playbook -i inventory.ini twenty-crm.yml               # Stap 4: Nodes, cron, firewall en HA
python3 test-diensten.py inventory.ini                         # Stap 5: Alles testen
```

Terugdraaien van de firewall:

```bash
pvesh set /cluster/firewall/options --enable 0                 # Zet de datacenter-firewall weer uit
```

### Wat er verder op het cluster is veranderd

- De admin-wachtwoorden van WordPress 2-4 (gebruiker `wpadmin`) staan op de Ansible-VM in `/root/.wordpress-admin/`. Site 1 houdt de bestaande gebruiker `ms`.
- `/root/create-vm.sh` en `/root/create-lxc.sh` staan op S1.
- HA is nu actief, dus de nodes gebruiken een watchdog. Verliest een node het quorum, dan herstart die zichzelf.

### Risico's

- **Geheugen S2:** 30,9 van 32 GB in gebruik. Valt S1 uit, dan gaat VM 130 naar S2 en past die daar mogelijk niet. Stop de k8s-VM's (801-803) of K3 (400) voor de failover-test, of laat S3 uitvallen.
- **Geheugen CRM-VM's:** ongeveer 1,8 van 2 GB in gebruik, en swap wordt actief gebruikt. Twenty werkt, maar kan traag zijn. Opstarten op S2 duurde ruim 10 minuten doordat die node zwaar belast is.

---

## 4. Nog open

| Onderdeel | Waarom nog open |
|-----------|-----------------|
| Video's | Moet je zelf opnemen |
| Plan van aanpak, planning, weekfeedback | Alleen jij kent de planning en de feedback |
| Onderbouwing van keuzes in README | Moet jouw motivatie zijn |
| Rootwachtwoord wijzigen | Staat in de Git-geschiedenis |
| Updates echt installeren | Bewust niet gedaan; draai `update-cluster.yml` op een rustig moment |
| Wachtwoord in `Vm+monitor.yml` | Staat nog in platte tekst |
