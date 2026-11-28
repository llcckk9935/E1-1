#!/usr/bin/env bash
# Ubuntu/WSL에서 실행. 실습용 컨테이너와 임시 폴더만 생성·정리한다.
#
# 이 스크립트는 '바인드 마운트'가 제대로 동작하는지 자동으로 검증합니다.
# 바인드 마운트: 내 컴퓨터(호스트)의 폴더를 컨테이너 안에 그대로 연결하는 것.
# 검증 방법:
#   1) 호스트 임시 폴더에 파일을 만들고 컨테이너에 연결해 웹으로 확인
#   2) 이미지 재빌드·컨테이너 재시작 없이 호스트 파일만 바꾸기
#   3) 웹 응답도 바로 바뀌는지 확인 → 바뀌면 PASS
# 실행: bash scripts/verify-bind-v2.sh

# -e: 명령이 하나라도 실패하면 즉시 중단
# -u: 정의하지 않은 변수를 쓰면 오류
# -o pipefail: 파이프(|) 중간 명령이 실패해도 실패로 처리
set -euo pipefail

# 이 스크립트가 있는 폴더의 한 단계 위(저장소 최상위) 경로를 구합니다.
repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# 실행 기록(로그)을 저장할 파일 경로입니다.
log_path="$repo_root/evidence/ch07/bind-v2-runtime.log"
# 내 컴퓨터에서 사용할 포트 번호. BIND_HOST_PORT를 지정하지 않으면 8083.
host_port="${BIND_HOST_PORT:-8083}"
# 로그 파일을 저장할 폴더가 없으면 만듭니다.
mkdir -p -- "$(dirname -- "$log_path")"
# 이후 모든 출력(정상·오류)을 화면에 보여 주면서 동시에 로그 파일에도 씁니다.
exec > >(tee "$log_path") 2>&1
# 시작 시각(UTC)과 로그 위치를 기록합니다.
printf 'BIND_V2_VERIFICATION_STARTED=%s\n' "$(date -u +%FT%TZ)"
printf 'LOG_PATH=%s\n' "$log_path"

# 정리(cleanup)에 필요한 변수들을 미리 준비합니다.
mount_dir=""  # 나중에 만들 임시 폴더 경로
# 다른 컨테이너와 이름이 겹치지 않도록 현재 시각과 프로세스 번호를 붙입니다.
container_name="workshop-bind-v2-$(date +%s)-$$"
container_created=false  # 컨테이너를 실제로 만들었는지 여부

# cleanup: 스크립트가 끝날 때(성공이든 실패든) 자동으로 실행되는 정리 함수.
# 실습용 컨테이너와 임시 폴더를 지워 컴퓨터에 흔적을 남기지 않습니다.
cleanup() {
    result=$?  # 스크립트가 끝난 상태 코드(0이면 성공)
    trap - EXIT  # 정리 함수가 두 번 실행되지 않도록 해제
    set +e  # 정리 중에는 오류가 나도 멈추지 않고 끝까지 진행
    set -x  # 실행하는 명령을 화면에 보여 줌(증거 기록용)
    if [ "$container_created" = true ]; then
        # 실패했다면 원인 파악을 위해 컨테이너 로그를 먼저 출력합니다.
        if [ "$result" -ne 0 ]; then docker logs "$container_name"; fi
        # 컨테이너를 강제로 중지하고 삭제합니다.
        docker rm -f "$container_name"
        cleanup_result=$?
        if [ "$cleanup_result" -ne 0 ]; then result=1; fi
    fi
    if [ -n "$mount_dir" ]; then
        # 임시 파일과 임시 폴더를 삭제합니다.
        rm -f -- "$mount_dir/bind-check.txt"
        rmdir -- "$mount_dir"
        cleanup_result=$?
        if [ "$cleanup_result" -ne 0 ]; then result=1; fi
    fi
    set +x
    # 최종 결과를 PASS/FAIL로 기록합니다.
    if [ "$result" -eq 0 ]; then
        printf 'VERIFICATION_RESULT=PASS\n'
    else
        printf 'VERIFICATION_RESULT=FAIL (exit=%s)\n' "$result"
    fi
    exit "$result"
}
# 스크립트가 종료(EXIT)될 때 cleanup 함수를 실행하도록 등록합니다.
trap cleanup EXIT

# 지금부터 실행하는 명령을 모두 화면·로그에 표시합니다.
set -x
# Dockerfile이 있는 web 폴더로 이동해 이미지를 빌드합니다.
cd -- "$repo_root/web"
docker build -t workshop-web:2.0 .
# 바인드 마운트에 쓸 임시 폴더를 만듭니다(이름 뒤 XXXXXX는 무작위 글자).
mount_dir="$(mktemp -d "${TMPDIR:-/tmp}/workshop-bind-v2.XXXXXX")"
# 확인용 파일을 만들고 처음 내용 'bind-v2-before'를 씁니다.
printf '%s\n' 'bind-v2-before' > "$mount_dir/bind-check.txt"
# 권한 변경 전 폴더 권한을 기록합니다.
ls -ld "$mount_dir"
# 컨테이너 안 nginx가 읽을 수 있도록 권한을 엽니다.
# 755: 폴더 주인은 모두 가능, 다른 사용자는 읽기·들어가기만 가능
# 644: 파일 주인은 읽기·쓰기, 다른 사용자는 읽기만 가능
chmod 755 "$mount_dir"
chmod 644 "$mount_dir/bind-check.txt"
# 권한 변경 후 상태를 기록합니다.
ls -ld "$mount_dir"
ls -l "$mount_dir/bind-check.txt"
# 컨테이너를 실행합니다.
#   -d: 백그라운드 실행
#   --env: nginx가 8080 포트를 쓰도록 설정
#   --publish: 내 컴퓨터(127.0.0.1)의 host_port → 컨테이너 8080 연결
#   --mount: 임시 폴더를 nginx 웹 폴더에 '읽기 전용'으로 바인드 마운트
docker run -d --name "$container_name" \
    --env NGINX_PORT=8080 \
    --publish "127.0.0.1:${host_port}:8080" \
    --mount "type=bind,source=${mount_dir},target=/usr/share/nginx/html,readonly" \
    workshop-web:2.0
container_created=true
# 컨테이너의 이름·이미지·포트·마운트 정보를 증거로 출력합니다.
docker inspect --format 'name={{.Name}} image={{.Config.Image}} ports={{json .HostConfig.PortBindings}} mounts={{json .Mounts}}' "$container_name"
# 웹으로 파일을 요청합니다. 서버가 켜질 때까지 최대 10번 재시도합니다.
before="$(curl --fail --silent --show-error --retry 10 --retry-connrefused --retry-delay 1 "http://127.0.0.1:${host_port}/bind-check.txt")"
printf 'BEFORE_HTTP_BODY=%s\n' "$before"
# 응답이 처음 내용과 같은지 확인합니다(다르면 스크립트 실패).
test "$before" = 'bind-v2-before'
# 템플릿으로 만들어진 실제 nginx 설정을 확인용으로 출력합니다.
docker exec "$container_name" cat /etc/nginx/conf.d/default.conf

# 여기서는 재빌드·재시작 없이 호스트 파일만 변경한다.
printf '%s\n' 'bind-v2-after' > "$mount_dir/bind-check.txt"
# 다시 요청해서 바뀐 내용이 바로 보이는지 확인합니다.
after="$(curl --fail --silent --show-error "http://127.0.0.1:${host_port}/bind-check.txt")"
printf 'AFTER_HTTP_BODY=%s\n' "$after"
test "$after" = 'bind-v2-after'
set +x
# 여기까지 왔다면 바인드 마운트가 실시간으로 반영된 것입니다.
printf 'HTTP_COMPARISON=PASS (no build/restart between requests)\n'
