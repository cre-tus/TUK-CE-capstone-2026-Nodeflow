<div align="center">

# NodeFlow

### 이기종 PC를 연결하는 분산 컴퓨팅 플랫폼

개인 PC의 자원을 클러스터로 연결하고, 컨테이너 실행·분산 SQL·자원 배치 및 복구를 연구하는 컴퓨터공학 캡스톤디자인 프로젝트입니다.

[![CI](https://github.com/cre-tus/TUK-CE-capstone-2026-Nodeflow/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/cre-tus/TUK-CE-capstone-2026-Nodeflow/actions/workflows/ci.yml) [![Rust](https://img.shields.io/badge/Rust-1.100.1-CE422B?logo=rust&logoColor=white)](https://www.rust-lang.org/) [![Node.js](https://img.shields.io/badge/Node.js-24.12.0-5FA04E?logo=nodedotjs&logoColor=white)](https://nodejs.org/) [![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)

[개발 시작](#개발-시작) · [설정 파일 가이드](#설정-파일-가이드) · [저장소 구조](#저장소-구조) · [테스트 환경](#테스트-환경) · [협업 및 CI](#협업-및-ci)

</div>

---

> **개발 상태** — Rust·npm Workspace와 CI, 로컬 개발용 노드 환경을 준비한 초기 단계입니다. 각 모듈에는 실행 및 빌드 골격이 마련되어 있습니다.

## 개발 시작

### 1. 필수 도구

| 도구 | 고정 버전 | 용도 |
| :--- | :---: | :--- |
| [Rust / rustup](https://rust-lang.org/install) | `1.100.1` | Rust 툴체인 및 라이브러리 관리 |
| [Node.js](https://nodejs.org/) | `24.12.0` | 관리자 앱 및 실증 웹 개발 |
| [npm](https://www.npmjs.com/) | `11.6.2` | JavaScript 의존성 관리 |
| [Docker Compose](https://docs.docker.com/compose/) | Compose v2 | 로컬 개발용 노드 실행 |
| [Git](https://git-scm.com/) | 최신 안정 버전 권장 | 버전 관리 |

Windows에서는 WSL2의 Ubuntu 또는 Ubuntu VM을 공통 개발 환경으로 사용할 수 있습니다.

### 2. 저장소 복제

```bash
git clone https://github.com/cre-tus/TUK-CE-capstone-2026-Nodeflow.git
cd TUK-CE-capstone-2026-Nodeflow
```

### 3. 런타임 및 의존성 설치

**Rust** · rustup이 설치되어 있다면 저장소에서 고정한 툴체인을 준비합니다.

```bash
rustup toolchain install 1.100.1 --profile minimal --component rustfmt --component clippy
rustc --version
cargo --version
```

**Node.js** · Linux, macOS, WSL의 nvm을 사용하는 경우 `.nvmrc`로 버전을 맞춥니다.

```bash
nvm install
nvm use
npm ci
```

Windows 네이티브 환경에서 NVM for Windows를 사용한다면 `nvm install 24.12.0`과 `nvm use 24.12.0`으로 직접 버전을 지정합니다. 모든 환경에서 `node -v`와 `npm -v`로 설치된 버전을 확인합니다.

### 4. 빌드 및 실행 확인

```bash
cargo check --workspace --locked
cargo build --workspace --locked
cargo run -p nodeflow-agent
```

마지막 명령은 Agent 실행 파일의 개발 골격과 빌드 환경을 확인합니다.

---

## 설정 파일 가이드

저장소 루트에는 다음 공통 설정 파일을 유지합니다.

| 파일 | 하는 일 | 알아둘 점 |
| :--- | :--- | :--- |
| [`Cargo.toml`](Cargo.toml) | Rust 프로젝트와 Workspace 정의 | 팀원별 crate와 패키지 설정을 한곳에서 관리합니다. |
| [`Cargo.lock`](Cargo.lock) | Rust 의존성의 실제 버전 기록 | Cargo가 생성하고 Git에 커밋합니다. |
| [`rust-toolchain.toml`](rust-toolchain.toml) | Rust 버전 및 도구 고정 | rustfmt·Clippy까지 같은 환경을 사용합니다. |
| [`.nvmrc`](.nvmrc) | Node.js 버전 지정 | nvm이 이 파일을 읽어 프로젝트에 맞는 버전을 선택합니다. |
| [`package.json`](package.json) | Node.js 프로젝트와 npm Workspace 정의 | 앱별 패키지 및 명령을 관리합니다. |
| [`package-lock.json`](package-lock.json) | npm 의존성의 실제 버전 기록 | `npm ci`의 재현 가능한 설치에 사용됩니다. |
| [`compose.yaml`](compose.yaml) | 로컬 개발용 컨테이너 정의 | 독립적인 개발 노드 4개와 저장 볼륨을 시작합니다. |
| [`.gitignore`](.gitignore) | Git에서 제외할 파일 정의 | 빌드 출력, 로컬 데이터, 환경변수와 개인 키 등이 포함됩니다. |
| [`.dockerignore`](.dockerignore) | Docker 빌드 컨텍스트 제외 규칙 | 개발 중 생성된 불필요한 파일을 제외합니다. |
| [`.editorconfig`](.editorconfig) | 에디터 공통 스타일 설정 | 인코딩, 개행과 들여쓰기 기준을 맞춥니다. |
| [`.gitattributes`](.gitattributes) | Git 텍스트 및 개행 규칙 | Windows·Linux의 개행 차이를 관리합니다. |
| [`.github/workflows/ci.yml`](.github/workflows/ci.yml) | GitHub Actions 자동 검사 | Rust 검사와 npm·Compose 설정 검증을 실행합니다. |

### Cargo란?

Cargo는 Rust의 빌드 도구 및 패키지 관리자입니다. 여러 Rust crate를 **Cargo Workspace**로 묶어 독립적으로 실행하거나 전체를 한 번에 검사할 수 있습니다.

| 명령 | 설명 |
| :--- | :--- |
| `cargo check --workspace --locked` | 전체 crate 컴파일 가능 여부 확인 |
| `cargo build --workspace --locked` | 전체 Workspace 빌드 |
| `cargo run -p nodeflow-agent` | 지정한 패키지 실행 |
| `cargo test --workspace --locked` | 전체 Workspace 테스트 |
| `cargo fmt --all` | Rust 소스 코드 서식 정리 |
| `cargo clippy --workspace --all-targets --locked -- -D warnings` | 코드 품질 검사 |

`-p`는 패키지를 지정하고, `--workspace`는 전체 멤버를 대상으로 합니다. `--locked`는 기록된 잠금 파일을 기준으로 검사합니다. [Cargo 공식 문서](https://doc.rust-lang.org/cargo/)

### .nvmrc와 npm Workspace란?

`.nvmrc`에는 프로젝트가 사용할 Node.js 버전이 들어 있습니다. npm Workspace는 루트에서 `apps/admin`과 `apps/demo-web`의 의존성을 통합 관리합니다.

- `nvm install`, `nvm use`는 지정된 Node.js 버전을 설치하고 선택합니다. [nvm 공식 문서](https://github.com/nvm-sh/nvm#nvmrc)
- `npm ci`는 잠금 파일 기준으로 의존성을 설치합니다. [npm ci 공식 문서](https://docs.npmjs.com/cli/v11/commands/npm-ci)
- 새로운 앱 의존성을 추가한 경우, 해당 변경과 루트의 `package-lock.json`을 함께 커밋합니다.

---

## 저장소 구조

```text
NodeFlow/
├── crates/                 Rust Workspace
│   ├── common/             공통 타입·프로토콜
│   ├── agent/              노드 Agent
│   ├── network/            노드 간 통신
│   ├── relay/              중계 서버
│   ├── controller/         클러스터 제어·컨테이너·복구
│   ├── scheduler/          리소스 배치
│   ├── sql-engine/         분산 SQL
│   ├── raft/               Raft 연동
│   ├── sql-router/         SQL 요청 라우팅
│   └── gateway/            서비스 Gateway
├── apps/                   npm Workspace
│   ├── admin/              관리자 앱
│   └── demo-web/           실증 웹서비스
├── configs/                공통 설정 예시
├── benchmarks/             벤치마크 실행 스크립트
├── tests/                  통합 시험
├── .github/workflows/      자동 검사
└── compose.yaml            4개 로컬 개발 노드 구성
```

| 개발 영역 | 주요 디렉터리 |
| :--- | :--- |
| 🟦 Agent 및 네트워크 | [agent](crates/agent), [network](crates/network), [relay](crates/relay) |
| 🟩 Controller 및 스케줄링 | [controller](crates/controller), [scheduler](crates/scheduler) |
| 🟪 분산 SQL 및 Raft | [sql-engine](crates/sql-engine), [raft](crates/raft) |
| 🟧 Gateway 및 서비스 플랫폼 | [sql-router](crates/sql-router), [gateway](crates/gateway), [apps](apps) |
| 공통 개발 | [common](crates/common), [configs](configs), [benchmarks](benchmarks), [tests](tests) |

관리자 앱과 실증 웹은 npm Workspace 골격으로 준비되어 있으며, 앱 프레임워크 의존성과 빌드 명령은 각 모듈 개발 시 추가합니다.

---

## 테스트 환경

### 개인 PC에서 실행하는 개발용 노드

`compose.yaml`을 사용하면 개인 PC에서 동일한 Rust 이미지 기반 개발 노드 4개를 시작할 수 있습니다.

```mermaid
flowchart LR
    Host["개인 PC<br/>소스 코드 편집"] --> Compose["Docker Compose"]
    subgraph Nodes["개발용 컨테이너 네트워크"]
        A["node-a<br/>독립 볼륨"]
        B["node-b<br/>독립 볼륨"]
        C["node-c<br/>독립 볼륨"]
        D["node-d<br/>독립 볼륨"]
    end
    Compose --> A
    Compose --> B
    Compose --> C
    Compose --> D
```

```bash
docker compose up -d
docker compose ps
docker compose exec node-a cargo test --workspace --locked
docker compose exec node-b bash
docker compose down
```

각 컨테이너에는 독립적인 데이터 볼륨과 빌드 출력 경로가 있습니다. 코드는 호스트에서 편집하고 컨테이너에서는 읽기 전용으로 사용합니다. 실제 서비스 프로세스는 각 모듈을 구현하면서 실행 구성에 추가합니다.

### 통합 LAN 시험 구성안

```mermaid
flowchart TB
    LAN["동일 LAN"]
    Server["LAN 서버<br/>Relay · Gateway"]
    subgraph Main["VM 호스트"]
        A["VM A<br/>Agent · Controller · SQL"]
        B["VM B<br/>Agent · SQL · Backend"]
        C["VM C<br/>Agent · SQL · Backend"]
        D["VM D<br/>Agent · 복구 후보"]
    end
    LAN --- Server
    LAN --- A
    LAN --- B
    LAN --- C
    LAN --- D
```

동일 LAN의 VM 및 서버 구성은 팀 통합 시험에서 사용합니다. 로컬 Compose 개발 노드와 실제 VM은 각각의 환경에서 고유 ID와 저장 공간을 사용합니다. IP·토큰·인증서는 각자 로컬 설정으로 관리합니다.

---

## 협업 및 CI

### 브랜치 작업

| 브랜치 | 담당 개발 영역 |
| :--- | :--- |
| `main` | 공통 통합 및 릴리스 |
| `team/01-agent-network` | Agent · Network · Relay |
| `team/02-controller-scheduler` | Controller · Scheduler · 장애 복구 |
| `team/03-sql-raft` | 분산 SQL · Raft |
| `team/04-gateway-platform` | SQL Router · Gateway · 관리자 앱 · 실증 웹 |

처음에는 각자 담당 브랜치를 체크아웃합니다. 예를 들어 Agent 담당은 다음과 같이 시작합니다.

```bash
git fetch origin
git switch --track origin/team/01-agent-network
```

이미 체크아웃한 브랜치가 있다면 `git switch team/01-agent-network`로 다시 선택합니다. 담당 브랜치에서 작업한 후 `main`에 Pull Request를 생성하고, 공통 변경 사항은 주기적으로 `git fetch origin`과 `git merge origin/main`으로 가져옵니다.

여러 기능을 동시에 개발해야 할 경우 `feat/agent-startup`과 같은 기능 브랜치를 추가로 사용할 수 있습니다.

### 자동 검사

[![GitHub Actions](https://github.com/cre-tus/TUK-CE-capstone-2026-Nodeflow/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/cre-tus/TUK-CE-capstone-2026-Nodeflow/actions)

| 환경 | 자동 검사 |
| :--- | :--- |
| Ubuntu | Rust 포맷, Clippy, Workspace 테스트 |
| Windows | Rust 포맷, Clippy, Workspace 테스트 |
| 개발 환경 | npm 잠금 파일 설치, Docker Compose 구성 검증 |

PR을 올리기 전에는 가능하면 로컬에서도 동일한 검사를 실행합니다.

```bash
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
npm ci
docker compose config --quiet
```
