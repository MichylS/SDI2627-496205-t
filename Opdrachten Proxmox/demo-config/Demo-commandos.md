# Demo-commando's portfolio 1 – Proxmox

Spiekbriefje voor tijdens de demo, op volgorde van het rubriek. Bovenaan elk blok staat **waar** je het uitvoert.

| Afkorting | Machine | Inloggen |
|-----------|---------|----------|
| **Ansible** | Ansible-VM `10.24.20.5` | `ssh ms@10.24.20.5`, daarna `su -` (root is nodig voor de keys) |
| **S1 / S2 / S3** | Proxmox-node `10.24.20.2` / `.3` / `.4` | Vanaf Ansible: `ssh -i /root/.ssh/Ansible_VM root@10.24.20.2` |
| **Pc** | Je eigen laptop | – |

Open vooraf in de browser:

- Proxmox: `https://10.24.20.2:8006`
- Grafana: `http://10.24.20.10:3000`
- Prometheus: `http://10.24.20.10:9090`, dan Status en Targets
- WordPress: `http://10.24.20.120` t/m `.124`
- Twenty: `http://10.24.20.30:3000`, `.31` en `.32`. Laad deze vooraf, want Twenty start traag

---

## 0. Alles in één keer testen

**Ansible**
```bash
cd /Ansible_scripts/Bugfixes                  # Map met de werkende playbooks
python3 test-diensten.py inventory.ini        # Test WordPress, Twenty en monitoring: verwacht 27 van 27
```

---

## 1. Cluster, repository, updates, monitoring (3 pt)

**S1**
```bash
pvecm status                                  # 3 nodes, Quorate: Yes
pveversion                                    # Proxmox-versie
grep -rhE '^(URIs|Components|Enabled)' /etc/apt/sources.list.d/   # Enterprise uit, no-subscription aan
```

**Ansible**
```bash
cd /Ansible_scripts/Bugfixes
ansible-playbook -i inventory.ini update-cluster.yml --check --tags nodes   # Droge run: nodes één voor één bijwerken
cat update-cluster.yml                        # Laat serial: 1 en de Ceph-controle zien
```

---

## 2. HA met shared storage (2 pt)

**S1**
```bash
pvesm status                                  # Vmpool is type rbd (Ceph)
ceph -s                                       # HEALTH_OK, 3 OSD's
ceph osd pool get Vmpool size                 # size: 3, dus 3 kopieën van elke disk
ha-manager status                             # HA actief, vm:130/131/132 started
```

---

## 3. Bash-scripts: test-VM en test-LXC (4 pt)

**S1**
```bash
qm config 905                                 # Test-VM, gemaakt met create-vm.sh
pct status 906                                # Test-LXC draait, gemaakt met create-lxc.sh
pct exec 906 -- hostname                      # Commando in de container: test-lxc
bash /root/create-vm.sh                       # Opnieuw draaien: weigert, want ID 905 bestaat al
```

Live opnieuw aanmaken (optioneel, verwijdert alleen de testmachines):
```bash
qm destroy 905                                # Verwijdert de test-VM
pct stop 906 && pct destroy 906               # Stopt en verwijdert de test-LXC
bash /root/create-vm.sh                       # Maakt test-VM 905 opnieuw
bash /root/create-lxc.sh                      # Maakt test-LXC 906 opnieuw
```

---

## 4. Van script naar Ansible (4 pt)

**Ansible**
```bash
cd /Ansible_scripts/Bugfixes
ls                                            # Alle playbooks
ansible -i inventory.ini guests --list-hosts  # Alle machines die Ansible beheert
head -c 40 vault.yml; echo                    # Begint met $ANSIBLE_VAULT: geheimen zijn versleuteld
```

---

## 5. WordPress: specs, firewall, snel uitrollen (5 pt)

**S1**
```bash
for i in 120 121 122 123 124; do echo "--$i"; pct config $i | grep -E '^(cores|memory|rootfs|net0)'; done   # 1 core, 1024 MB, 30G, rate=6.25
pct exec 120 -- df -h /                       # Disk van 30 GB vanuit de container
pct exec 120 -- curl -s -o /dev/null -w '%{speed_download} bytes/s\n' https://deb.debian.org/debian/ls-lR.gz   # Ongeveer 6.250.000 = 50 Mbps
cat /etc/pve/firewall/120.fw                  # Firewall: alleen 80, 22 (beheer) en 9100 (monitoring)
pve-firewall status                           # enabled/running
```

**Pc**, in de opdrachtprompt. Geen `#`-commentaar erachter, dat begrijpt Windows niet.
```text
nmap -Pn -p 22,80,443,3306 10.24.20.120
```
Verwacht: 80 open, de rest `filtered`.

**Snel een nieuwe site** (ongeveer 10 minuten, alleen als er tijd is). Zet hem in `vars.yml` **en** in `inventory.ini` met een vrij ID en IP, bijvoorbeeld 125 en `.125`, en draai dan op **Ansible**:
```bash
ansible-playbook -i inventory.ini wordpress.yml --ask-vault-pass   # Uitrol inclusief monitoring en firewall
```

---

## 6. Twee gebruikers per WordPress met SSH key (3 pt)

**Ansible** (als root)
```bash
ssh -i /root/.ssh/beheerder1 beheerder1@10.24.20.120 'whoami; sudo -n id -u'   # beheerder1 en 0 (sudo)
ssh -i /root/.ssh/beheerder2 beheerder2@10.24.20.120 'whoami; sudo -n id -u'   # beheerder2 en 0 (sudo)
ssh -o PubkeyAuthentication=no beheerder1@10.24.20.120                          # Zonder key: mislukt, stop met Ctrl+C
```

Alle sites in één keer:
```bash
for ip in 120 121 122 123 124; do for u in beheerder1 beheerder2; do printf "10.24.20.$ip $u: "; ssh -i /root/.ssh/$u -o BatchMode=yes $u@10.24.20.$ip 'echo "$(whoami) sudo-uid=$(sudo -n id -u)"'; done; done   # 10 regels met sudo-uid=0
```

---

## 7. Automatisch in monitoring en testscripts (6 pt)

**Browser:** Prometheus, Status en Targets: job `guests` met alle machines `UP`. In Grafana kies je de job `guests` en een machine.

**Ansible**
```bash
cd /Ansible_scripts/Bugfixes
cat monitoring-agents.yml                     # Installeert Node Exporter en meldt aan bij Prometheus
grep import_playbook wordpress.yml twenty-crm.yml   # Zit automatisch aan het eind van elke uitrol
python3 test-diensten.py inventory.ini        # Bewijst dat de diensten werken, niet alleen dat machines aan staan
```

---

## 8. Twenty CRM: specs, snapshot, firewall, gebruiker, admin (9 pt)

**S1**
```bash
qm config 130 | grep -E '^(cores|memory|scsi0|net0|agent)'   # 2 cores, 2048 MB, 50G, firewall=1
cat /etc/pve/firewall/130.fw                  # Alleen 22 en 3000 (beheer, jouw netwerk) en 9100
cat /etc/cron.d/twenty-vm-snapshots           # Dagelijks om 02:30, met PATH-regel
qm listsnapshot 130                           # daily-snapshots
qm snapshot 130 "demo-$(date +%H%M)" --description "Snapshot tijdens demo"   # Live een snapshot maken
```
`qm listsnapshot 131` werkt op **S2**, `qm listsnapshot 132` op **S3**.

**Ansible** (als root)
```bash
ssh -i /root/.ssh/Ansible_VM crmadmin@10.24.20.30 'whoami; sudo -n id -u'   # Admin met rootrechten via SSH key: crmadmin en 0
ssh -o PubkeyAuthentication=no crmadmin@10.24.20.30                          # Zonder key: mislukt, stop met Ctrl+C
```

**Browser:** inloggen op `http://10.24.20.30:3000` laat de werkende CRM-gebruiker zien.

**Pc**
```text
nmap -Pn -p 22,3000,5432 10.24.20.30
```
Verwacht: 3000 open (jouw netwerk), 22 en 5432 `filtered`.

---

## 9. Hoog beschikbaar en gespreid (6 pt)

**S1**
```bash
ha-manager status                             # 130 op S1, 131 op S2, 132 op S3
ha-manager rules config                       # Per VM een eigen voorkeursvolgorde van nodes
```

Failover live (ongeveer 15 minuten, of laat je opname zien):

**S1**, venster 1
```bash
watch -n 2 ha-manager status                  # Volgt waar de VM's staan
```

**Ansible**, venster 2
```bash
cd /Ansible_scripts/Bugfixes && watch -n 10 'python3 test-diensten.py inventory.ini | grep -E "twenty|geslaagd"'   # Volgt of Twenty antwoordt
```

**S3**
```bash
ip link set nic0 down                         # S3 valt weg; je sessie verbreekt, dat hoort zo
```

Verwacht: vm:132 start op S1 en `twenty-crm-3` is na 5 tot 10 minuten weer OK. S3 herstart zichzelf, daarna gaat 132 terug naar S3.

---

## Als iets misgaat

| Probleem | Commando |
|----------|----------|
| Twenty geeft `FOUT` direct na een herstart | Even wachten: opstarten duurt 5 tot 10 minuten |
| Test faalt als `ms` | Eerst `su -`, het script moet als root draaien |
| Ceph geeft `HEALTH_WARN` na een failover | `ceph -s` herhalen; herstelt binnen enkele minuten |
| Firewall moet even uit | `pvesh set /cluster/firewall/options --enable 0` op S1, daarna weer `--enable 1` |
