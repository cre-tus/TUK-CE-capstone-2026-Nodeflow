# NodeFlow ERD 및 데이터 모델 (김찬결 파트)

Controller의 장부는 SQLite 테이블 13개에 저장한다. 중심은 Cluster, Node, Service, Container 4개이고, 나머지 9개는 참여·포트·이미지·명령·배포·복구·기록·샤드를 맡는다.

## 1. ERD

서비스 하나는 여러 컨테이너로 실행되고, 컨테이너 하나는 노드 한 대에만 놓인다. 그래서 노드가 꺼지면 container만 조회해도 어떤 서비스가 영향을 받는지 알 수 있다.

![Controller 장부 ERD · 테이블 13개](images/erd-image1.png)

그림에는 주요 관계만 그렸다. 보조 테이블의 나머지 외래 키는 3.5에 있다.

## 2. 저장 위치

Controller를 다시 켜도 남아야 하는 데이터는 SQLite 파일에, 계산할 때만 쓰는 데이터는 메모리에 둔다.

| 데이터 | 위치 | 이유 | 쓰는 알고리즘·자료구조 |
| --- | --- | --- | --- |
| 클러스터, 노드, 서비스, 컨테이너 | SQLite | 재시작 후 복원(SF-02-02, SF-02-03). 노드가 4대라 SQLite를 바로 읽어도 충분 | ID(기본 키)로 한 행 찾기 |
| 명령, 배포 작업, 복구 작업, 이벤트 | SQLite | 결과 확인, 복구 시간 계산, 타임라인 | 시간순 목록 |
| 초대 코드, 포트 연결, 노드별 이미지 | SQLite | 재시작 후에도 만료 확인, 포트 중복 방지, 이미지 목록 유지 | 키로 한 행 찾기 |
| 자원 수치, 하트비트 시각 | 메모리에서 판정, SQLite에 최신값 저장 | 판정은 빠르게, 화면에는 마지막 값 표시 | 15초·30초 경과 비교 |
| 배치 후보와 점수 | 메모리만 | 배치할 때마다 새로 계산 | 조건으로 거른 뒤 점수순 정렬 |
| 샤드 위치 | SQLite(사본) | 정족수 확인과 복구 판단 | 샤드별로 투표하는 Online 복제본 수 세기 |

위 표의 하트비트 시각은 두 군데에 둔다. 15초·30초가 지났는지는 메모리에서 잰다. 이때 PC 시계를 바꿔도 영향이 없는 스톱워치 방식(monotonic clock)을 쓴다. last_heartbeat_at은 화면 표시용이다.

## 3. 테이블별 필드

시각은 모두 UTC 밀리초 정수로 저장한다. created_at 같은 기록용 시각 필드는 표에서 생략했다. 요구 ID는 찬결이의 요구 사항 명세 번호, SF-01로 시작하는 것은 동원이의 명세 번호

### 3.1 cluster

| 필드 | 의미 | 관련 요구 ID |
| --- | --- | --- |
| cluster_id (PK) | 클러스터 식별자 | UF-02-01 |
| name | 이름. 비거나 중복되면 저장 거절 | UF-02-01 |
| placement_policy | round_robin / resource / integrated. 기본은 resource | UF-02-29 |
| config_json | 자원 상한 등 운영 설정 | UF-02-07 |

### 3.2 node

| 필드 | 의미 | 관련 요구 ID |
| --- | --- | --- |
| node_id (PK) | Agent가 처음 실행할 때 만든 ID. 재접속해도 같다 | UF-02-03 |
| cluster_id, token_id (FK) | 속한 클러스터, 참여할 때 쓴 초대 코드 | UF-02-03 |
| name | 화면에 보여 줄 노드 이름 | UF-02-04 |
| public_key | 노드 인증용 공개키 | UF-02-03 |
| state, state_reason | 노드 상태와 이유 코드. 코드 목록은 API 명세 '관리자 앱 API 상세' 6장 | SF-02-70 |
| approved_at | 승인 시각. 비어 있으면 Joining만 가능 | UF-02-30 |
| last_heartbeat_at | 마지막 하트비트 수신 시각 | SF-02-04 |
| cpu_cores, mem_total_mb, disk_total_mb | 전체 자원 | UF-02-05 |
| cpu_used_pct, mem_free_mb, disk_free_mb | 최근 자원 상태 | SF-02-01, SF-02-28 |
| docker_up | Docker 실행 여부. 꺼져 있으면 배치 후보에서 제외 | SF-02-27 |
| guard_level | Agent가 보고하는 자원 보호 단계. Normal / Warn / BlockNew / Relocate | SF-01-09, SF-02-17 |
| agent_version | 노드에 설치된 Agent 버전. 화면 표시용 | SF-01-07 |

### 3.3 service

| 필드 | 의미 | 관련 요구 ID |
| --- | --- | --- |
| service_id (PK) | 서비스 식별자 | UF-02-19 |
| cluster_id (FK) | 서비스를 돌릴 클러스터 | UF-02-19 |
| name | 서비스 이름. 같은 클러스터 안에서 중복 불가 | UF-02-19 |
| image, env_json, ports_json | 이미지, 환경변수, 컨테이너 포트 | UF-02-19 |
| cpu_millicores, mem_mb, disk_mb | 필요한 자원. 노드의 여유와 비교. CPU는 1000이 코어 1개이고, 노드의 여유 CPU는 cpu_cores × 1000 × (1 − cpu_used_pct ÷ 100)으로 계산 | SF-02-28 |
| replicas | 띄워야 할 컨테이너 수 | UF-02-21 |
| single_instance | 1이면 동시에 한 곳에서만 실행. replicas는 1 이하 | SF-02-74 |
| state, state_reason | 서비스 상태와 이유 코드. 코드 목록은 API 명세 '관리자 앱 API 상세' 6장 | SF-02-67 |
| route_version | Gateway에 보낸 주소 목록의 번호. 바뀔 때마다 1씩 올려 늦게 온 옛 목록을 무시하게 함 | SF-02-53 |

### 3.4 container

| 필드 | 의미 | 관련 요구 ID |
| --- | --- | --- |
| container_id (PK) | Controller가 만든 식별자. 명세의 container_id는 이 값이다 | SF-02-18 |
| docker_id | Docker가 돌려준 ID. 생성 전에는 비어 있음 | SF-02-18 |
| service_id, node_id (FK) | 어떤 서비스가 어느 노드에 있는지 | SF-02-47 |
| state, health | 실행 상태와 Health Check 결과 | UF-02-14, SF-02-22 |
| is_current | 1은 현재 배치, 0은 다른 노드로 옮긴 뒤 정리할 옛 컨테이너 | SF-02-75 |
| released_at | 기존 실행이 끝났음을 확인한 시각. single_instance 서비스는 이 값이 있어야 재배치 | SF-02-74 |
| restart_count | restart_window_at 이후 같은 노드에서 다시 켠 횟수 | SF-02-24 |
| restart_window_at | 재시작을 세기 시작한 시각. 5분이 지나면 이 시각과 횟수를 새로 적는다 | SF-02-24 |
| last_restart_at | 마지막으로 다시 켠 시각. 60초 제한을 잴 때 쓴다 | SF-02-24 |
| desired_state | Running / Stopped. 운영자가 끈 컨테이너(Stopped)는 자동으로 다시 켜지 않음 | UF-02-12, SF-02-55 |

### 3.5 보조 테이블

| 테이블 | 저장하는 이유 | 주요 필드 | 관련 요구 ID |
| --- | --- | --- | --- |
| invite_token | 초대 코드의 만료와 사용 횟수 확인. 코드 원문 대신 해시만 저장 | token_id(PK), cluster_id(FK), token_hash, expires_at, max_uses, used_count | UF-02-02 |
| port_mapping | 같은 노드에서 포트가 겹치지 않게 하고 Gateway에 주소 제공 | node_id(FK) + host_port(PK), container_id(FK), container_port | SF-02-20, UF-02-22 |
| node_image | 노드가 미리 받아 둔 이미지 목록. 이미 있으면 다시 받지 않음 | node_id(FK) + image(PK), pulled_at | UF-02-10 |
| command | Agent에 보낸 명령과 결과 추적 | command_id(PK), node_id(FK), container_id(FK), kind, payload_json(명령 내용), status, detail | SF-02-08, SF-02-09 |
| deployment | 처음 배포의 작업 번호와 재시도 기록. Controller가 다시 켜져도 이어서 셈 | deploy_id(PK), service_id(FK), status, retry_count, tried_nodes_json(이번에 거절하거나 실패한 노드 목록), reason, finished_at | UF-02-20 |
| recovery | 복구 단계별 시각으로 목표 확인. 노드 장애는 180초, 컨테이너 종료는 120초 | recovery_id(PK), service_id(FK), failed_node_id(FK), kind(노드 장애·정상 종료·컨테이너 종료), 옛·새 container_id(FK), status, retry_count, tried_nodes_json(이번에 실패한 노드 목록), reason, detected_at ~ switched_at | SF-02-52, SF-02-55, SF-02-56, SF-02-69 |
| event | 상태 변화 타임라인. 대상이 삭제돼도 남도록 대상에는 FK를 걸지 않음 | event_id(PK), cluster_id(FK), target_type, target_id, kind, old_state, new_state, reason, detail_json(영향받은 서비스와 샤드, 고른 노드, 거부 사유 등) | SF-02-68 |
| shard | 샤드 상태와 보고 번호의 사본. 늦게 온 옛 보고를 번호로 걸러 냄. 원본은 윤진영의 분산 SQL | shard_id(PK), cluster_id(FK), state, state_reason, term, revision, updated_at | UF-02-38, SF-02-59, SF-02-79 |
| shard_replica | 샤드 복제본이 있는 노드와 역할의 사본. Learner는 동기화 중인 복제본이라 정족수에서 뺀다 | shard_id + node_id(PK), shard_id(FK), node_id(FK), role(Leader / Follower / Learner) | UF-02-27, SF-02-37, SF-02-40, SF-02-47, SF-02-48 |

### 3.6 데이터 규칙

다음 규칙을 어기는 데이터는 SQLite가 저장을 거절한다. 외래 키 검사는 기본으로 꺼져 있으므로, 연결할 때마다 PRAGMA foreign_keys = ON을 실행해야 한다.

| 규칙 | 막는 문제 | 테이블 |
| --- | --- | --- |
| 초대 코드는 정해진 횟수까지만 쓸 수 있다 | 허용한 수보다 많은 PC가 참여 | invite_token |
| 승인되지 않은 노드는 Online이 될 수 없다 | 모르는 PC에 작업을 배치 | node |
| single_instance 서비스의 replicas는 1 이하다 | 같은 작업을 두 번 처리 | service |
| 한 노드에서 같은 호스트 포트를 두 번 쓸 수 없다 | 요청이 다른 프로그램으로 감 | port_mapping |
| 컨테이너가 있는 노드의 포트만 등록할 수 있다 | 요청을 엉뚱한 노드로 안내 | port_mapping |
| 샤드 하나에 Leader는 하나다 | 어느 쪽 데이터가 맞는지 알 수 없음 | shard_replica |
| 한 컨테이너의 복구 작업은 동시에 하나만 진행한다 | 같은 서비스를 두 곳에서 다시 띄움 | recovery |
| 한 서비스의 배포는 동시에 하나만 진행한다 | 배포 버튼을 두 번 누르면 두 번 배포됨 | deployment |

single_instance 서비스를 옮기기 전에 released_at을 확인하는 일은 SQLite가 막아 주지 않는다. Controller 코드의 confirm_execution_released(SF-02-74)가 검사해야 한다.

샤드 보고의 번호가 저장된 값보다 작으면 버리는 일도 코드가 한다(SF-02-79). term을 먼저 비교하고, 같으면 revision을 비교한다.

복구 도중 옛 컨테이너를 지우면 old_container_id가 비어, SQLite가 복구 중복을 막지 못한다. 이때는 Controller 코드가 새 복구를 만들기 전에 같은 서비스에 진행 중인 복구가 있는지 확인한다.

## 4. 상태값

### 4.1 노드 상태

![노드 상태 전이 · 상태 6개](images/erd-image2.png)

시간은 마지막 하트비트를 받은 때부터 잰다. 참여가 거부된 노드는 행을 지우고 event에만 남긴다. 같은 초대 코드로 다시 요청하면 이 기록을 찾아 '거부됨'으로 답한다. 자원 회수로 이전이 끝난 노드는 Draining에 머물고, 회수를 취소하면(cancel_drain) Online이 된다. Left 노드는 행을 남기고 목록에서만 숨긴다. Controller를 다시 켜면 Online이던 노드도 Suspect에서 시작하고, 하트비트를 받으면 Online이 된다.

### 4.2 서비스, 컨테이너, 샤드 상태

| 대상 | 상태 | 뜻 |
| --- | --- | --- |
| 서비스 | Pending | 아직 배포 전이거나 배포 중이거나, 운영자가 컨테이너를 모두 지움 |
| 서비스 | Healthy | 필요한 컨테이너가 모두 정상 |
| 서비스 | Degraded | 동작하지만 필요한 컨테이너 수가 부족 |
| 서비스 | Recovering | 장애를 복구하는 중. 같은 노드에서 다시 켜거나 다른 노드에서 새로 띄움 |
| 서비스 | ResourceLimited | 배포하거나 옮길 노드가 없음, 또는 재시도 2회까지 모두 실패 |
| 서비스 | Unavailable | 정족수를 잃었거나, 운영자가 컨테이너를 모두 꺼서 서비스할 수 없음 |
| 컨테이너 | Creating | 노드에 자리를 예약한 때부터 실행되기 전까지 |
| 컨테이너 | Running / Exited / Error | 실행 중 / 종료됨 / 오류 |
| 샤드 | Healthy / Degraded / Recovering / ResourceLimited / Unavailable | 정상 / 저하(예: 복제본 2/3) / 복구 중 / 자원 부족 / 이용 불가(예: 과반수 상실). 윤진영 명세 SF-53의 다섯 상태이고, 서비스 상태와 따로 본다 |

컨테이너가 Running이어도 앱은 준비되지 않았을 수 있다. 그래서 Health Check 결과는 health에 따로 저장하고, Gateway에는 다음을 모두 만족하는 컨테이너의 주소만 알려 준다.

- is_current가 1이고 health가 Healthy

- desired_state가 Running(운영자가 끄지 않음)

- 노드가 Online이나 Suspect. 노드가 갑자기 꺼지면 health가 한동안 Healthy로 남으므로 노드 상태도 함께 본다

## 5. 추가로 정한 규칙

| 항목 | 정한 내용 | 관련 팀원 | 바뀌면 고칠 곳 |
| --- | --- | --- | --- |
| 노드 상태 이름과 승인 절차 | 정함: Joining 등 6개, 최종 판정은 Controller. 초대 코드가 맞으면 Joining으로 답하고 승인 결과는 나중에 알림 | 강동원, 조범수 | node.state |
| 연결이 끊긴 노드의 자동 정지 | 정함: single_instance가 1인 서비스만. 4월 데모 전에 구현 | 강동원 | service, container.released_at |
| 자원 정보 전송 | 정함: 5초 하트비트에 포함해 최신값만 저장 | 강동원 | node 자원 필드 |
| 초대 코드 발급·저장 | 정함: Controller가 담당 | 강동원, 조범수 | invite_token |
| 샤드 위치와 상태의 사본 | 역할(Learner 포함)과 상태 5개는 윤진영 명세에 맞춤. 바뀌면 바로, 전체 목록은 30초마다 Controller에 보내기로 추가로 정함 | 윤진영 | shard, shard_replica |
| 배포 완료 상태 이름 | 정함: 서비스는 Healthy, Running은 컨테이너에만 사용. 김찬결 명세에 반영함. 조범수 명세의 Pending → Running은 수정 필요 | 조범수 | service.state, UF-02-20, UF-04-12 |
| 정상 종료·자원 회수·재참여 | 정함: 정상 종료 때 NodeFlow 컨테이너를 멈추고 정지 보고. 회수한 노드는 cancel_drain으로 Online. 탈퇴한 노드는 새 초대 코드로 같은 행을 Joining부터 다시 쓰고 approved_at을 비움 | 강동원 | node.state, container.released_at |

6월까지의 후속 기능을 만들 때 부하 이력(SF-02-30), 작업 큐(SF-02-13), 배치 결정 기록(SF-02-46), 볼륨(UF-02-17) 테이블과 자원 회수 기한 필드(SF-02-72)를 추가한다. 4월 데모에는 필요하지 않아 이 문서에서는 제외한다.
