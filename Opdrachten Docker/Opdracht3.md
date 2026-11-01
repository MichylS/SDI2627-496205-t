# turtrial https://www.youtube.com/watch?v=-sY9OBgohX0

coomands

apt install nginx
systemctl status nginx - is running

http://10.24.20.72/ get ninx webstie

nginx -V
=/etc/nginx/nginx.conf
git clone https://github.com/sarvinstylecoding/NginxTestApp.git

root@docker-s3:/var/www/html# ls
index.nginx-debian.html
root@docker-s3:/var/www/html# cd ..
root@docker-s3:/var/www# sudo mkdir first_site

cd sites-available/
root@docker-s3:/etc/nginx/sites-available# 

put websites here
server {
        listen 90;
        server_name localhost;
        location / {
                root /var/www/first_site;
                index index.html;
        }
}

nu moet nu een symbolic link maken van first site naar siten enabled

root@docker-s3:/etc/nginx/sites-available# ln -s /etc/nginx/sites-available/first_site /etc/nginx/sites-enabled/
root@docker-s3:/etc/nginx/sites-available# systemctl reload nginx
root@docker-s3:/etc/nginx/sites-available# 

http://10.24.20.72:90/ served webiste

in haar projectmap root@docker-s3:/etc/Proxyproject/NginxTestApp# docker compose up --build -d

een service wil niet opstarten