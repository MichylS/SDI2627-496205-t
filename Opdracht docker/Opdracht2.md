ot@docker-s2:~# sudo docker network create -d ipvlan \
> --subnet 192.168.94.0/24 \
> -o parent=eth0 -o ipvlan_mode=l3 \
> --subnet 192.168.95.0/24 \
> SQLNETWERK
694524b65c094d5a61ea015b2b9ec8ced4bd63274ff50e2a6f8762dc05c4b1c8

nnetwerk aanmaken

cointainers toevoegen

sudo docker run -itd --rm --network SQLNETWERK --ip 192.168.94.8 --name mysql-1 -e MYSQL_ROOT_PASSWORD=geheim mysql:8.0

sudo docker run -itd --rm --network SQLNETWERK --ip 192.168.95.8 --name mysql-1 -e MYSQL_ROOT_PASSWORD=geheim mysql:8.0

qemu agent instalren
