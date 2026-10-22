# Buurman en Buurman IT: Kubernetes Leer- en Implementatieproject

## Context
Buurman en Buurman IT wil lokale bedrijven helpen met weboplossingen. Om hun infrastructuur te moderniseren en beter schaalbaar te maken, wordt een Kubernetes-cluster opgezet op een bestaand kubernetes-cluster. Dit project biedt de mogelijkheid om van een “Pod + nginx” opstelling naar een volledige GitOps-omgeving kan groeien.

## Opzetten Kubernetes cluster
De student kan kiezen uit twee opties:

**1. Minikube** 
* Werkt lokaal op je machine.
* Wordt niet meegenomen in het beoordelingsmodel (geen punten).

**2. Cluster op meerdere Virtual Machines**
* Gebruik minimaal drie VM’s via kubeadm: één controlplane en twee worker nodes.
* Levert punten op in het beoordelingsmodel (gebruik bijvoorbeeld kubeadm)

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

**Documentatie:**
* Beschrijving van de rollen van een controlplane en worker nodes.
* Uitleg waarom minimaal 2 workers nodig zijn.

---

## Stap 2: NGINX Deployment maken

**Doel:** NGINX pods draaien en beheren via Deployment.

**Acties:**
1. Maak een NGINX Deployment met `x` replicas.
2. Controleer status van Deployment en Pods via `kubectl get deployments` en `kubectl get pods`.

**Te laten zien:**
* Output van `kubectl describe deployment <nginx-deployment>`
* Output van `kubectl get pods -o wide`

**Documentatie:**
* Redenering waarom je hebt gekozen voor `x` replicas.
* Voordeel van Deployment t.o.v. losse Pods.

---

## Stap 3: NGINX Service configureren

**Doel:** NGINX bereikbaar maken via NodePort of ClusterIP.

**Acties:**
1. Maak een Service voor de NGINX Deployment (type NodePort).
2. Test via `curl http://<node-ip>:<port>` of in browser.

**Te laten zien:**
* `kubectl get svc`
* Screenshot van browser of curl die NGINX bereikt

**Documentatie:**
* Uitleg hoe Service verkeer naar de pods verdeelt.
* Waarom NodePort handig is in een multi-node cluster.

---

## Stap 4: Apache-webservers toevoegen

**Doel:** Twee Apache-webservers draaien in dezelfde namespace als NGINX en bereikbaar via NGINX reverse proxy.

**Acties:**
1. Start 2 Apache Deployments.
2. Koppel ze aan NGINX Deployment zodat NGINX verkeer naar beide Apache-pods verdeelt.
3. Test via browser of curl dat beide Apache servers bereikbaar zijn via NGINX.

**Te laten zien:**
* `kubectl get deployments` en `kubectl get pods`
* Screenshot van NGINX die Apache-pods serveert

**Documentatie:**
* Waarom meerdere Apache-servers in dezelfde namespace.
* Hoe NGINX het verkeer verdeelt.

---

## Stap 5: Database + Adminer in aparte namespace

**Doel:** Database en Adminer draaien in aparte namespace met PersistentVolumeClaim (PVC).

**Acties:**
1. Maak aparte namespace voor database.
2. Start een database Deployment en Adminer Deployment in die namespace.
3. Koppel persistent storage (PVC) aan de database.
4. Test toegang tot Adminer en communicatie met database.

**Te laten zien:**
* `kubectl get ns` – lijst van namespaces
* `kubectl get all -n <namespace>` – lijst van resources
* `kubectl get pvc` – lijst van PersistentVolumeClaims

**Documentatie:**
* Hoe namespaces isolatie bieden.
* Waarom PVC belangrijk is.

---

### Keuze voor complexere setup

1. **Helm Charts & Jinja templating**  
    - Maak een Helm chart voor de webapps.  
    - **Laat zien:** Helm chart structuur + `helm install` output.  
    - **Documenteer:** Hoe templating helpt bij dev/prod verschillen.  

2. **GitOps met ArgoCD**  
    - Installeer ArgoCD.  
    - **Laat zien:**  
        - Screenshot van ArgoCD UI met sync-status.  
        - Repo-structuur in Git.  
    - **Documenteer:** Hoe Git = single source of truth.  

3. **NetworkPolicies**  
    - Schrijf network policies die voorkomen dat de database namespace met de webserver namespace mag communiceren.  
    - **Laat zien:** YAML van policy + test met curl/ping van de situatie voor en na het toepassen van de policy.  
    - **Documenteer:** Leg uit hoe je policy geholpen heeft bij de security van het cluster

4. **Monitoring en Autoscaling**  
    - Installeer Prometheus.  
    - Gebruik KEDA voor autoscaling.  
    - **Laat zien:**  
        - Screenshot van Prometheus dashboard.  
        - `kubectl get hpa` output met scaling.  
    - **Documenteer:** Hoe metrics leiden tot automatische scaling.  

5. **Role Based Access Control**
    - Maak drie users aan: Admin, Developer, Viewer
    - Zorg ervoor dat de volgende permissies zijn toegepast:
        - Admin: mag alles in het cluster beheren
        - Developer: Mag resources aanmaken, verwijderen en lezen. Geen RBAC en Users beheren
        - Viewer: Mag alleen resources inzien, geen aanpassingen aanbrengen.
    - **Laat zien:**
        - Elke gebruiker kan alleen zijn toegewezen rechten uitvoeren
        - `kubectl get clusterroles`
        - `kubectl get clusterbindings`
    - **Documenteer:** Hoe je bijvoorbeeld de Developer toegang geeft tot beheer van een specifieke namespace
---

## Beoordelingsmodel – Buurman en Buurman IT

| Onderdeel                          | Beschrijving                                                                                                                                                                                                    | Punten |
|------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|--------|
| Kubernetes cluster                 | Cluster draait op proxmox of via virtual machines en is opgezet via bijvoorbeeld kubeadm hierbij bestaat het cluster uit minimaal 2 workers en 1 controlplane. (Het gebruik van minikube levert geen punten op) | 3      |
| Database + Adminer                 | De Database en Adminer draaien in een aparte namespace met PVC en werkende communicatie.                                                                                                                        | 1      |
| Apache-webservers                  | Twee Apache-servers in één namespace, benaderbaar via een nginx-deployment. Deze nginx deployment is bereikbaar via een nodeport.                                                                               | 2      |
| Service configuratie               | De apache servers zijn bereikbaar via een NGINX deployment die als reverse proxy het verkeer naar de Apache pods afhandelt. De NGINX deployment is bereikbaar via een NodePort of cluster IP.                   | 1      |
| Helm chart                         | Student gebruikt een Helm chart voor apps/services.                                                                                                                                                             | 4      |
| Jinja templating                   | Helm chart gebruikt Jinja voor dynamische variabelen.                                                                                                                                                           | 2      |
| ArgoCD                             | ArgoCD geïnstalleerd en gebruikt voor GitOps.                                                                                                                                                                   | 2      |
| NetworkPolicies                    | Policies ingesteld en onderbouwd voor beveiliging tussen apps/namespaces.                                                                                                                                       | 3      |
| Prometheus                         | Monitoring ingericht met Prometheus.                                                                                                                                                                            | 3      |
| KEDA                               | Autoscaling van Apache-servers op gekozen metric met argumentatie.                                                                                                                                              | 3      |
| RBAC                               | RBAC uitgevoerd op de vastgestelde requirements.                                                                                                                                                                | 3      |
| **Totaal**                         |                                                                                                                                                                                                                 | **27** |
