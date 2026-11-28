# 이 파일은 웹 서버 Docker 이미지를 만드는 '설계도'입니다.
# 실행 예: docker build -t workshop-web:2.0 .

# 1) 가볍고 작은 alpine 리눅스 위에 nginx 웹 서버가 설치된 공식 이미지를
#    출발점으로 사용합니다.
FROM nginx:alpine
# 2) 우리가 만든 웹 페이지(index.html)를 nginx가 보여 주는 폴더로 복사합니다.
COPY index.html /usr/share/nginx/html/
# 3) nginx 설정 템플릿을 복사합니다. 컨테이너가 시작될 때 nginx 이미지가
#    템플릿 속 환경 변수(NGINX_PORT)를 실제 값으로 바꿔 설정 파일을 만듭니다.
COPY default.conf.template /etc/nginx/templates/default.conf.template
