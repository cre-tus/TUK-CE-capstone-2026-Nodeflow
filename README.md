# NodeFlow

분산 컴퓨팅 캡스톤 프로젝트의 개발 저장소입니다. 현재 단계는 공통 개발 도구와 모듈 골격을 구성하는 시점입니다.

## 개발 환경

- Rust 1.100.1 (rustup)
- Node.js 24.12.0, npm 11.6.2
- Docker Engine 및 Docker Compose
- Git

Windows 팀원은 WSL2 Ubuntu 또는 Ubuntu VM에서 개발해도 됩니다.

```bash
git clone https://github.com/cre-tus/TUK-CE-capstone-2026-Nodeflow.git
cd TUK-CE-capstone-2026-Nodeflow

cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
npm ci
```

Rust 실행 파일은 각 모듈의 시작점입니다. 예를 들어 `cargo run -p nodeflow-agent`로 실행 여부를 확인할 수 있습니다.

## 디렉터리

| 경로 | 개발 영역 |
| --- | --- |
| `crates/common` | 공통 타입 및 프로토콜 |
| `crates/agent` | Agent |
| `crates/network` | 네트워크 전송 |
| `crates/relay` | Relay |
| `crates/controller` | Controller, 컨테이너 관리 및 복구 |
| `crates/scheduler` | 리소스 배치 |
| `crates/sql-engine` | 분산 SQL |
| `crates/raft` | Raft 연동 |
| `crates/sql-router` | SQL Router |
| `crates/gateway` | Gateway |
| `apps/admin` | 관리자 앱 |
| `apps/demo-web` | 실증 웹서비스 |
| `configs` | 공통 설정 예시 |
| `benchmarks` | 벤치마크 코드 및 실행 스크립트 |
| `tests` | 통합 시험 |

관리자 앱과 웹서비스는 npm workspace 골격으로 준비되어 있습니다. 실제 앱 의존성 및 빌드 스크립트는 해당 모듈 개발 시 추가합니다.

## 개인 PC의 로컬 노드 환경

Docker Compose는 별도 IP를 가진 개발용 컨테이너 4개와 각 노드의 독립 데이터 볼륨을 준비합니다.

```bash
docker compose up -d
docker compose ps
docker compose exec node-a cargo test --workspace --locked
docker compose exec node-b bash
docker compose down
```

소스는 각 컨테이너에 읽기 전용으로 마운트되므로 편집은 호스트에서 합니다. 빌드 결과는 노드별 볼륨에 저장됩니다. 실제 NodeFlow 네트워크 서비스는 해당 모듈 구현 후 기동하도록 추가합니다.

팀의 VM 4대 및 LAN 서버 통합 환경은 각 장비에서 동일한 저장소와 도구 버전을 사용합니다. 실제 IP·토큰·인증서는 개발자별 로컬 설정에 보관합니다.

## 협업

`main`을 기준으로 작업 브랜치를 만들고 PR로 변경 사항을 검토합니다.

```bash
git switch main
git pull --ff-only
git switch -c feat/agent-startup
```

PR과 `main` 변경 시 GitHub Actions에서 Ubuntu/Windows Rust 빌드·테스트 및 npm/Compose 설정 검사를 실행합니다.
