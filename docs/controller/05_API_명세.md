# NodeFlow Controller API 명세 (김찬결 파트)

Controller는 Agent, Gateway, SQL Router, 분산 SQL과는 Protobuf 메시지로, 관리자 앱과는 HTTP와 JSON으로 주고받는다. 4월 데모 범위를 다룬다.

## 1. 통신 대상

![Controller와 말하는 상대 5곳](images/api-image1.png)

관리자 앱만 HTTP를 쓰고 나머지는 Protobuf를 쓴다. Controller가 백엔드의 상태를 볼 때는 강동원의 포트 연결(SF-01-42)을 거쳐 백엔드의 /health를 HTTP로 부른다.

메시지 정의는 [nodeflow.proto](nodeflow.proto)에 있다. 이 문서와 다르면 nodeflow.proto가 기준이다.

## 2. 공통 규칙

### 2.1 Protobuf 공통 메시지(Envelope)

모든 메시지는 Envelope 하나에 담아 보낸다.

| 필드 | 뜻 |
| --- | --- |
| protocol_version | 통신 버전. 지금은 1 |
| message_id | 메시지마다 새로 만드는 번호 |
| reply_to | 답장일 때, 원래 메시지의 message_id |
| sent_at_ms | 보낸 시각. 기록용이며 장애 판정에는 쓰지 않는다 |
| body | 실제 내용. 3장, 4장, 6장의 메시지 중 하나 |

읽을 수 없거나 받아들일 수 없는 메시지에는 ErrorReply(code, message)로 답한다.

| code | 언제 |
| --- | --- |
| UNSUPPORTED_VERSION | 통신 버전이 맞지 않음 |
| INVALID_MESSAGE | 형식이 틀리거나 필수 값이 없음 |
| UNKNOWN_NODE | 장부에 없거나 탈퇴한 노드 |
| NOT_APPROVED | 아직 승인 대기 중인 노드 |
| NOT_READY | Controller가 켜지는 중. 잠시 뒤 다시 보낸다 |
| INTERNAL | Controller 내부 오류 |

### 2.2 이름과 단위

- 필드와 상태 이름은 ERD 문서와 같다. 하나의 값을 두 이름으로 부르지 않는다.

- 메모리와 디스크는 MB, CPU는 1000이 코어 1개, 시각은 UTC 밀리초, 기간은 초다.

- 필드는 추가만 한다. 이미 쓴 필드의 번호와 뜻은 바꾸지 않는다.

## 3. Agent와 주고받는 메시지

| 메시지 | 방향 | 언제 | 답장 | 관련 함수 |
| --- | --- | --- | --- | --- |
| JoinRequest | Agent → Controller | 초대 코드로 참여할 때 | JoinReply | UF-02-03, UF-01-03 |
| JoinDecision | Controller → Agent | 관리자가 승인하거나 거부했을 때 | Ack | UF-02-30, UF-02-31 |
| PeerList | Controller → Agent | 승인 직후, 재접속 직후, 노드 목록이 바뀔 때 | Ack | SF-02-77, SF-01-28 |
| Heartbeat | Agent → Controller | 5초마다 | HeartbeatAck | SF-02-04, SF-01-04 |
| StateSync | Agent → Controller | 승인 직후, 다시 연결됐을 때, Agent가 다시 켜졌을 때 | StateSyncReply | SF-02-75, SF-01-47 |
| Command | Controller → Agent | 컨테이너를 다룰 때 | CommandResult | SF-02-08, SF-01-45 |
| ShutdownNotice | Agent → Controller | Agent를 끄거나 PC가 절전할 때 | Ack | SF-02-71, UF-01-02 |
| StopReport | Agent → Controller | 종료 전에 컨테이너를 다 멈췄을 때 | Ack | SF-02-74 |

### 3.1 참여와 승인

**JoinRequest:** token(초대 코드), node_id, name, public_key, agent_version, capacity(cpu_cores, mem_total_mb, disk_total_mb)

**JoinReply:** result, cluster_id, controller_public_key, reason

| result | 뜻 | Agent가 할 일 |
| --- | --- | --- |
| PENDING_APPROVAL | 승인 대기(Joining)로 등록됨 | JoinDecision을 기다린다 |
| ALREADY_APPROVED | 이미 승인된 노드 | 바로 StateSync를 보낸다 |
| TOKEN_INVALID, TOKEN_EXPIRED, TOKEN_USED_UP | 코드가 틀림, 만료됨, 횟수를 다 씀 | 새 코드를 입력받는다 |
| REJECTED | 이 코드로 낸 요청을 관리자가 거부함 | 이유를 보여 주고 멈춘다 |

**JoinDecision:** approved, reason

- 기다리는 동안 연결이 끊겼다면 같은 JoinRequest를 다시 보낸다. 같은 node_id가 이미 승인 대기 중이면 초대 코드 횟수를 또 쓰지 않는다.

- 승인되면 Controller가 PeerList로 승인된 노드 전체의 node_id와 public_key를 알려 준다. Agent는 이 목록에 있는 노드하고만 연결한다.

- 거부한 노드는 event에 남은 거부 기록(node_id와 초대 코드)으로 찾는다. 같은 코드로 다시 오면 REJECTED와 거부 이유를 답하고, 새 초대 코드로 오면 새 요청으로 받는다.

### 3.2 하트비트

**Heartbeat**

| 필드 | 뜻 |
| --- | --- |
| node_id, seq | 어느 노드의 몇 번째 신호인지 |
| cpu_used_pct, mem_free_mb, disk_free_mb | 사용 중인 CPU %, 남은 메모리와 디스크 |
| docker_up | Docker가 켜져 있는지 |
| guard_level | 보호 단계. Normal, Warn, BlockNew, Relocate |
| containers | nodeflow.container_id 라벨이 붙은 컨테이너만. 각각 container_id, docker_id, state, exit_code |

**HeartbeatAck**

| 필드 | 뜻 |
| --- | --- |
| seq | 답장하는 신호의 번호. 25초 자동 정지는 이 번호의 신호를 보낸 때부터 잰다 |
| node_state | Controller가 판정한 노드 상태. Agent는 이 값을 따른다 |
| sync_required | true면 StateSync를 보내야 한다. Offline이었던 노드가 돌아왔을 때 켜진다 |

- 승인 전 노드의 하트비트에는 NOT_APPROVED로 답하고 장부를 바꾸지 않는다.

- 스케줄러의 자리 예약은 containers에 그 컨테이너가 Running으로 실려 온 하트비트부터 푼다.

- 명령을 실행하는 중인 컨테이너가 Exited로 보고되면 장애로 보지 않고 명령 결과를 기다린다.

### 3.3 재접속

**StateSync:** node_id, agent_version, capacity, docker_up, guard_level, containers

**StateSyncReply:** node_state

Controller는 이미 다른 노드로 옮긴 옛 컨테이너가 있으면 stop, remove 명령으로 먼저 지운다. 그동안 node_state는 Offline이고, 정리가 끝나면 다음 HeartbeatAck부터 Online이 된다.

### 3.4 명령

모든 Command에는 command_id와 timeout_sec이 있다.

| 명령 | 보내는 값 | timeout_sec | 함수 |
| --- | --- | --- | --- |
| pull | image | 600 | UF-02-10 |
| create | container_id, image, env, ports(host_port, container_port), cpu_millicores, mem_mb, disk_mb, single_instance | 10 | SF-02-18 |
| start | container_id | 10 | UF-02-11 |
| stop | container_id, grace_sec | grace_sec + 5 | UF-02-12 |
| restart | container_id, grace_sec | grace_sec + 10 | SF-02-24 |
| remove | container_id | 10 | UF-02-13 |

grace_sec은 강제로 끄기 전에 기다리는 시간이다. 보통 10초, single_instance 서비스는 3초다.

**CommandResult:** command_id, status, reason, detail, docker_id(create 성공 때만), duplicate

| status | reason | Controller가 할 일 |
| --- | --- | --- |
| DONE | 없음 | 장부에 Done으로 적고 다음 단계로 간다 |
| REJECTED | GUARD_BLOCKED, OVER_LIMIT, INSUFFICIENT_DISK, UNAUTHORIZED | Failed와 이유를 적는다. 배포 중이면 다른 노드를 고른다 |
| FAILED | IMAGE_NOT_FOUND, REGISTRY_UNREACHABLE, DISK_FULL, PORT_IN_USE, INVALID_SPEC, CONTAINER_NOT_FOUND, CONTAINER_RUNNING, ENGINE_DOWN, TIMEOUT, DOCKER_ERROR | 위와 같다 |

- 배포 중의 거절과 실패는 합쳐서 재시도 2회까지다.

- 같은 command_id가 다시 오면 Agent는 실행하지 않고 처음 결과에 duplicate = true를 붙여 답한다. 아직 실행 중이면 끝난 뒤에 답한다.

- 노드가 Offline이면 보내지 않고 Failed로 적는다. 끊긴 동안 못 보낸 명령을 나중에 몰아서 보내지 않는다. 단, 다시 연결돼 StateSync를 보낸 노드에는 Offline이어도 옛 컨테이너를 정리하는 stop, remove를 보낸다.

- 결과가 timeout_sec보다 5초 넘게 늦으면 Controller는 TIMEOUT으로 본다. 다른 노드에서 띄우기 전에 원래 노드에 stop, remove를 보낸다. 그 서비스가 single_instance면 정지를 확인할 때까지 새로 띄우지 않는다.

- create를 받은 Agent는 라벨 두 개(nodeflow.container_id, nodeflow.single_instance)를 붙이고 Docker 자동 재시작을 끈다. 두 번째 라벨이 있어야 Agent가 다시 켜져도 어떤 컨테이너를 자동 정지할지 안다.

- 켜져 있는 노드에서 다른 노드로 옮길 때도 원래 노드에 stop, remove를 먼저 보낸다. 5분 안에 3번 켰는데 또 꺼져서 옮기는 경우가 그렇다. 명령이 실패하면 그 컨테이너가 하트비트에 보일 때마다 다시 지운다.

### 3.5 정상 종료

1.  Agent가 ShutdownNotice(node_id, reason)를 보내고 하트비트를 멈춘다. reason은 USER_STOP 또는 SLEEP이다.

2.  Controller는 노드를 Offline(정상 종료)으로 바꾸고 복구를 시작한다.

3.  Agent가 NodeFlow 컨테이너를 모두 멈춘다.

4.  Agent가 StopReport(node_id, stopped_container_ids)를 보내고 꺼진다. 전체 10초 이내다.

StopReport에는 정지를 확인한 컨테이너만 적는다. 보고가 없는 single_instance 컨테이너는 복구를 시작한 때부터 30초가 지나야 다른 곳에서 띄운다.

## 4. Gateway, SQL Router와 주고받는 메시지

| 메시지 | 방향 | 언제 | 답장 | 관련 함수 |
| --- | --- | --- | --- | --- |
| RouteUpdate | Controller → Gateway | 백엔드 주소나 서비스 상태가 바뀔 때 | RouteUpdateReply | SF-02-53, SF-04-03 |
| RouteSyncRequest | Gateway → Controller | Gateway가 켜지거나 다시 연결됐을 때 | 서비스마다 RouteUpdate | SF-02-78, SF-04-01 |
| RouterAddressRequest | Controller → SQL Router | 백엔드 컨테이너를 만들기 직전 | RouterAddressReply | SF-02-19, SF-04-18 |

샤드 리더가 바뀐 것은 윤진영의 분산 SQL이 SQL Router에 직접 알린다(윤진영 SF-28, 조범수 SF-04-16). Controller는 SQL Router에 보내지 않고 자기 장부만 바꾼다(SF-02-40).

### 4.1 백엔드 주소 바꾸기

**RouteUpdate:** service_id, service_name, route_version, service_state, targets(container_id, node_id, host_port)

**RouteUpdateReply:** service_id, result, current_version, detail

| result | 뜻 | Controller가 할 일 |
| --- | --- | --- |
| APPLIED | 새 목록을 쓰기 시작함 | 전환 완료로 적는다 |
| STALE | Gateway가 더 새 번호를 이미 쓰고 있음 | Controller에 더 새 번호가 있으면 다시 보내지 않는다. 없으면 current_version보다 1 큰 번호로 지금 목록을 다시 보낸다 |
| TARGET_UNHEALTHY | 새 주소가 응답하지 않아 옛 목록을 유지함 | 1초 뒤 다시 보낸다 |
| FAILED | 그 밖의 오류 | 1초 뒤 다시 보낸다 |

- targets는 바뀐 것만이 아니라 지금 정상인 주소 전체다. is_current가 1이고 health가 Healthy, desired_state가 Running인 컨테이너 중에서 노드가 Online이나 Suspect인 것만 넣는다. Gateway는 목록을 통째로 바꾼다.

- targets가 비면 Gateway는 옛 주소를 지우고 service_state에 맞는 안내('복구 중' 또는 '이용 불가')를 보여 준다. 빈 목록에는 TARGET_UNHEALTHY로 답하지 않는다.

- 2초 안에 답이 없으면 같은 번호로 다시 보낸다. 이미 적용한 번호가 다시 오면 Gateway는 APPLIED로 답한다.

- Gateway는 node_id와 host_port로 연결한다. 다른 PC로 가는 길은 강동원의 포트 연결(SF-01-42)이 만든다.

### 4.2 SQL Router 주소 받기

**RouterAddressRequest:** cluster_id, node_id(백엔드를 띄울 노드)

**RouterAddressReply:** host, port. 예: host.docker.internal, 5433

Controller는 받은 값을 환경변수 NODEFLOW_SQL_HOST, NODEFLOW_SQL_PORT로 넣는다. 2초 안에 답이 없거나 오류가 오면 이 변수 없이 만들고 경고를 남긴다.

### 4.3 백엔드 상태 확인

5초마다 GET /health를 부르고 3초 안에 답이 없으면 실패로 센다. 3번 연속 실패하면 Unhealthy다.

```json
{ "ok": true, "db_reachable": true }
```

백엔드가 살아 있으면 DB 연결과 상관없이 200으로 답한다. 새로 띄운 백엔드는 db_reachable까지 true여야 Gateway에 알린다.

## 5. 관리자 앱이 부르는 API

API 23개의 요청, 응답 예시, 에러 코드는 [관리자 앱 API 상세](#관리자-앱-api-상세)에 하나씩 적었다.

| 묶음 | 개수 | 하는 일 |
| --- | --- | --- |
| 클러스터와 노드 | 8 | 클러스터 생성, 초대 코드, 노드 조회와 승인·거부, 이미지 미리 받기 |
| 서비스와 컨테이너 | 10 | 서비스 등록·배포·조회, 컨테이너 시작·중지·삭제, 명령 결과 |
| 샤드, 복구, 이벤트 | 5 | 샤드 위치, 장애 이력, 지난 이벤트와 실시간 이벤트 |

관리자 앱은 Gateway로 요청을 보낸다. Gateway가 로그인을 확인하고 Controller에 넘긴다. 모든 주소는 /api/v1로 시작하고, Controller는 5초 안에 답한다.

오래 걸리는 일은 202와 작업 번호만 먼저 돌려주고, 진행 상황은 이벤트로 알린다.

## 6. 분산 SQL과 주고받는 샤드 정보

복제본 역할과 샤드 상태는 윤진영 명세를 따른다. 샤드 정보는 SQL Router뿐 아니라 Controller에도 보내기로 추가로 정했다.

### 6.1 샤드 보고 받기

Controller는 이 정보를 장부에 저장하고(SF-02-79), 정족수를 셀 때 쓴다(SF-02-48). 보고를 한 번도 받지 못했으면 정족수 확인을 통과시키고 경고 로그를 남긴다.

**ShardReport:** full, shards(shard_id, term, revision, leader_node_id, replicas(node_id, role), state, state_reason). 답장은 Ack다.

- 각 샤드의 리더가 있는 노드에서 자기 샤드를 보고한다. 리더, 복제본, 상태가 바뀌면 바로, 바뀐 것이 없어도 30초마다 전체를 보낸다.

- term은 Raft가 리더를 새로 뽑을 때마다 커지는 번호다. revision은 샤드 정보가 바뀔 때마다 커지는 번호로, 윤진영이 샤드 정보에 붙이는 버전(SF-13)을 쓴다. 더 작은 번호로 온 보고는 무시한다.

- replicas에는 꺼진 노드의 복제본도 넣는다. 살아 있는지는 Controller가 노드 상태로 센다.

- role은 VOTER나 LEARNER다. LEARNER는 새로 만들어 동기화 중인 복제본이다. 투표하지 않으므로 정족수에 넣지 않는다.

- state는 윤진영 명세(SF-53)의 다섯 상태다. 정상, 저하(예: 복제본 2/3), 복구 중, 자원 부족, 이용 불가. 서비스 상태와 따로 표시한다.

### 6.2 샤드를 처음 만들 때

**CreateShardRequest:** shard_id, node_ids(노드 3대). Controller가 분산 SQL에 보낸다.

**CreateShardReply:** shard_id, result(CREATED, ALREADY_EXISTS, REJECTED), detail

- Controller는 Online 노드 중 서로 다른 3대를 고른다(SF-02-37). 저장 공간을 검사하고 샤드를 만드는 일은 윤진영이 한다(SF-15, SF-12).

- REJECTED면 이유를 기록하고 다른 노드로 바꿔 다시 보낸다. 바꿀 노드가 없으면 만들기를 보류한다.

- 샤드를 몇 개 만들고 어떤 키로 나눌지는 윤진영이 정한다.

## 7. 노드 B가 꺼졌을 때 메시지 순서

4월 데모의 장애 시나리오다. 단계 번호는 장애 복구 순서도와 같다.

| 단계 | 오가는 메시지 | 관리자 앱이 받는 이벤트 |
| --- | --- | --- |
| 1\. 감지 | B의 Heartbeat가 끊긴다. 15초, 30초를 Controller가 잰다 | node_state_changed (B: Online → Suspect → Offline) |
| 2\. 영향 확인 | Gateway에 RouteUpdate(B를 뺀 목록). 백엔드가 1개면 빈 목록 | service_state_changed (백엔드: Healthy → Recovering), recovery_started, node_impact_found |
| 3\. 정족수 확인 | 새 메시지 없음. 마지막 ShardReport로 센다 | quorum_checked (2/3 유지) |
| 4\. 옛 실행 종료 확인 | 새 메시지 없음. 데모 백엔드는 single_instance = 0이라 바로 통과 | execution_released |
| 5\. 대상 선정 | 새 메시지 없음. 마지막 Heartbeat의 자원 값으로 고른다 | node_selected (D) |
| 6\. 시작 | SQL Router에 RouterAddressRequest, D에 Command create와 start | container_state_changed (Creating → Running) |
| 7\. 상태 확인 | D의 백엔드에 GET /health. create 명령을 보낸 때부터 60초까지 | container_health_changed (Healthy) |
| 8\. 요청 전환 | Gateway에 RouteUpdate(D의 주소) | route_switched, service_state_changed (백엔드: Recovering → Healthy), recovery_finished |

B가 돌아오면 HeartbeatAck의 sync_required가 true로 온다. B가 StateSync를 보내면 Controller는 옛 백엔드에 stop, remove 명령을 내리고, 끝나면 B를 Online으로 바꾼다.

## 8. 추가로 정한 규칙

### 8.1 Controller 규칙

명세와 순서도에 없어 추가로 정한 내용이다.

1.  **명령 제한 시간:** 만들기, 켜기, 지우기는 10초, 이미지 받기는 600초. 실험한 값이 아니라 시작값이다.

2.  **다시 보내는 간격:** Gateway는 2초 기다리고 1초 뒤 다시 보낸다. /health는 3초 기다린다.

3.  **서비스 상태가 바뀔 때도 route_version을 올린다.** 그래야 Gateway가 '복구 중'과 '이용 불가'를 구분해 보여 준다.

4.  **nodeflow.single_instance 라벨:** Agent가 다시 켜져도 자동 정지할 컨테이너를 알 수 있다.

5.  **화면에 필요한 조회 7개:** 요구사항 명세에 UF-02-32부터 UF-02-38까지 새 함수로 넣었다.

6.  **장부의 deployment 테이블:** ERD와 SQL에 추가했다. 처음 배포할 때의 작업 번호, 재시도 횟수, 실패한 노드를 적는다. 그래서 배포 도중 Controller가 다시 켜져도 이어서 할 수 있다.

7.  관리자 앱 API의 공통 응답 형식과 에러 코드 19개: '관리자 앱 API 상세'에 적었다. 이미 실행 중인 서비스를 또 배포하면 SERVICE4092로, 작업 중인 서비스를 시작·중지·삭제하면 SERVICE4093으로 거절하는 것도 새 규칙이다.

8.  돌아온 노드 정리: StateSync를 보낸 Offline 노드에는 stop과 remove만 보낸다.

9.  이벤트를 처음 받을 때: since_seq가 없으면 실시간 이벤트는 새로 생기는 것만, 이벤트 목록은 가장 최근 것을 보낸다. 앱을 켤 때 지난 장애 알림이 다시 뜨지 않게 하기 위해서다.

### 8.2 다른 팀원과 함께 지키는 규칙

| 관련 팀원 | 정한 내용 |
| --- | --- |
| 강동원 | 남은 자원과 보호 단계를 5초 하트비트에 싣기 |
| 강동원 | Envelope에 reply_to를 추가하고, kind와 payload는 body 하나로 합치기 |
| 강동원 | 같은 명령이 다시 오면 상태를 Duplicate로 바꾸는 대신, 처음 결과에 duplicate 표시를 붙이기 |
| 강동원 | PeerList를 중계 서버에도 보내, 승인된 노드만 연결하게 하기 |
| 조범수 | 실시간 이벤트를 SSE로 받기 |
| 조범수 | 백엔드가 SQL Router 주소를 NODEFLOW_SQL_HOST, NODEFLOW_SQL_PORT에서 읽기 |
| 조범수 | /health는 DB 연결이 끊겨도 200으로 답하기 |
| 조범수 | 주소 목록이 비어 오면 옛 주소를 지우기 |
| 윤진영 | 샤드 보고(SF-13, SF-28의 정보)를 Controller에도 보내기. 바뀌면 바로, 전체는 30초마다 |
| 조범수 | 관리자 앱 API의 공통 응답 형식과 에러 코드. AUTH4011과 AUTH4031은 Gateway가 답하기 |
| 조범수 | 이벤트 이름, 이유 코드, 알림을 띄울 이벤트는 '관리자 앱 API 상세' 6장을 따르기 |
| 윤진영 | 샤드를 처음 만들 때 노드 3대를 CreateShardRequest로 받기. 샤드 개수는 윤진영이 정하기 |
| 윤진영 | 샤드 상태의 이유는 윤진영이 정하는 코드를 그대로 쓰기 |
| 조범수 | 샤드 리더 변경은 Controller가 아니라 윤진영에게서 받기 |

nodeflow.proto는 문법 검사를 통과했고, 상태와 명령 이름이 ERD의 SQL과 같은 것도 확인했다. 실제 통신으로 시험한 것은 아니다.

# 관리자 앱 API 상세

관리자 앱이 부르는 API 23개를 하나씩 적었다. 4월 데모 범위다.

## 1. 공통 규칙

- 관리자 앱은 Gateway로 요청을 보낸다. Gateway가 로그인을 확인하고 Controller에 넘긴다.

- 필드 이름은 ERD와 똑같이 쓴다(예: node_id).

- 시각은 UTC 밀리초, 기간은 초, 메모리와 디스크는 MB다.

- 오래 걸리는 일은 202로 먼저 답하고, 끝났는지는 이벤트나 명령 결과 조회로 확인한다.

### 1.1 Header

모든 요청에 넣는다. Body가 없으면 Content-Type은 빼도 된다.

```json
{
  "Content-Type": "application/json",
  "Authorization": "Bearer {ACCESS_TOKEN}"
}
```

### 1.2 공통 응답 형식

성공

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {}
}
```

실패

```json
{
  "is_success": false,
  "code": "COMMON4001",
  "message": "요청 값이 올바르지 않습니다.",
  "result": {
    "errors": [
      {
        "field": "max_uses",
        "rejected_value": 0,
        "reason": "1 이상이어야 합니다."
      }
    ]
  }
}
```

| 필드 | 뜻 |
| --- | --- |
| is_success | 성공했는지 |
| code | 성공 코드나 에러 코드 |
| message | 화면에 보여 줄 수 있는 문장 |
| result | 실제 데이터. 없으면 null |

### 1.3 API 목록

| 기능 | Method | URL | 함수 |
| --- | --- | --- | --- |
| 클러스터 생성 | POST | /api/v1/clusters | UF-02-01 |
| 클러스터 목록 조회 | GET | /api/v1/clusters | UF-02-32 |
| 초대 코드 발급 | POST | /api/v1/clusters/{cluster_id}/invite-tokens | UF-02-02 |
| 노드 목록 조회 | GET | /api/v1/clusters/{cluster_id}/nodes | UF-02-04 |
| 노드 상세 조회 | GET | /api/v1/nodes/{node_id} | UF-02-05 |
| 노드 참여 승인 | POST | /api/v1/nodes/{node_id}/approve | UF-02-30 |
| 노드 참여 거부 | POST | /api/v1/nodes/{node_id}/reject | UF-02-31 |
| 이미지 미리 받기 | POST | /api/v1/nodes/{node_id}/images | UF-02-10 |
| 서비스 등록 | POST | /api/v1/clusters/{cluster_id}/services | UF-02-19, UF-02-09 |
| 서비스 목록 조회 | GET | /api/v1/clusters/{cluster_id}/services | UF-02-36 |
| 서비스 상세 조회 | GET | /api/v1/services/{service_id} | UF-02-37 |
| 서비스 배포 | POST | /api/v1/services/{service_id}/deploy | UF-02-20 |
| 서비스 위치 조회 | GET | /api/v1/services/{service_id}/locations | UF-02-22 |
| 컨테이너 상태 조회 | GET | /api/v1/containers/{container_id} | UF-02-14 |
| 컨테이너 시작 | POST | /api/v1/containers/{container_id}/start | UF-02-11 |
| 컨테이너 중지 | POST | /api/v1/containers/{container_id}/stop | UF-02-12 |
| 컨테이너 삭제 | DELETE | /api/v1/containers/{container_id} | UF-02-13 |
| 명령 결과 조회 | GET | /api/v1/commands/{command_id} | UF-02-33 |
| 샤드 목록 조회 | GET | /api/v1/clusters/{cluster_id}/shards | UF-02-38 |
| 샤드 상세 조회 | GET | /api/v1/shards/{shard_id} | UF-02-27 |
| 복구 기록 조회 | GET | /api/v1/clusters/{cluster_id}/recoveries | UF-02-34 |
| 이벤트 목록 조회 | GET | /api/v1/clusters/{cluster_id}/events | UF-02-35 |
| 실시간 이벤트 받기 | GET | /api/v1/clusters/{cluster_id}/events/stream | SF-02-68 |

UF-02-32부터 UF-02-38까지 7개는 화면을 그리는 데 필요해서 새로 넣은 조회다. 요구사항 명세에도 추가했다.

## 2. 클러스터와 노드

### 2.1 클러스터 생성

**POST /api/v1/clusters**

- 목적: 새 클러스터를 만든다.

- 사용 상황: 클러스터 생성 화면에서 이름을 입력하고 만들기를 눌렀을 때

- 관련 함수: UF-02-01

#### Request

Path Variable: 없음

Query String: 없음

Request Body

```json
{
  "name": "nodeflow-demo"
}
```

| 필드 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| name | string | O | 클러스터 이름. 다른 클러스터와 같을 수 없다 |

#### Response

HTTP 201

```json
{
  "is_success": true,
  "code": "COMMON201",
  "message": "요청에 성공했습니다.",
  "result": {
    "cluster_id": "c-7f3a",
    "name": "nodeflow-demo"
  }
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 400 | COMMON4001 | 요청 값이 올바르지 않습니다. |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 409 | CLUSTER4091 | 같은 이름의 클러스터가 이미 있습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 만든 직후에는 노드가 0개다.

### 2.2 클러스터 목록 조회

**GET /api/v1/clusters**

- 목적: 클러스터 목록을 가져온다.

- 사용 상황: 관리자 앱을 켜고 로그인한 직후

- 관련 함수: UF-02-32

#### Request

Path Variable: 없음

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "clusters": [
      {
        "cluster_id": "c-7f3a",
        "name": "nodeflow-demo"
      }
    ]
  }
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 클러스터가 없으면 빈 배열을 준다.

### 2.3 초대 코드 발급

**POST /api/v1/clusters/{cluster_id}/invite-tokens**

- 목적: PC 주인에게 줄 초대 코드를 만든다.

- 사용 상황: 노드 등록 화면에서 유효 시간과 횟수를 정하고 발급을 눌렀을 때

- 관련 함수: UF-02-02

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String: 없음

Request Body

```json
{
  "ttl_sec": 3600,
  "max_uses": 3
}
```

| 필드 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| ttl_sec | integer | O | 유효 시간(초). 1 이상 |
| max_uses | integer | O | 쓸 수 있는 횟수. 1 이상 |

#### Response

HTTP 201

```json
{
  "is_success": true,
  "code": "COMMON201",
  "message": "요청에 성공했습니다.",
  "result": {
    "token": "NF-8K2P-QX71",
    "expires_at": 1798529357049
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| token | string | 초대 코드 원문 |
| expires_at | integer | 만료 시각(UTC 밀리초) |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 400 | COMMON4001 | 요청 값이 올바르지 않습니다. |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 코드 원문은 이 응답에서만 볼 수 있다. 장부에는 해시만 저장한다.

- 화면에서 분으로 입력받으면 초로 바꿔 보낸다.

### 2.4 노드 목록 조회

**GET /api/v1/clusters/{cluster_id}/nodes**

- 목적: 참여 중인 노드와 상태를 가져온다.

- 사용 상황: 노드 목록 화면을 열었을 때

- 관련 함수: UF-02-04

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "nodes": [
      {
        "node_id": "n-b21c",
        "name": "PC-B",
        "state": "Offline",
        "state_reason": "failure",
        "cpu_cores": 8,
        "cpu_used_pct": 20.5,
        "mem_total_mb": 8192,
        "mem_free_mb": 5120,
        "disk_total_mb": 512000,
        "disk_free_mb": 204800
      }
    ]
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| state | string | Joining, Online, Suspect, Offline, Draining 중 하나 |
| state_reason | string | 지금 상태가 된 이유 코드. 값은 6.2에 있다. Online이면 null |
| cpu_used_pct | number | 사용 중인 CPU. 0~100 |
| mem_free_mb, disk_free_mb | integer | 남은 메모리와 디스크(MB) |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 탈퇴한(Left) 노드는 목록에 넣지 않는다.

- 승인 대기(Joining) 노드도 나온다. 이 노드에 승인·거부 버튼을 보여 준다.

### 2.5 노드 상세 조회

**GET /api/v1/nodes/{node_id}**

- 목적: 노드 한 대의 자원과 상태를 자세히 가져온다.

- 사용 상황: 노드 목록에서 한 대를 눌렀을 때

- 관련 함수: UF-02-05

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| node_id | string | O | 노드 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "node_id": "n-b21c",
    "name": "PC-B",
    "state": "Offline",
    "state_reason": "failure",
    "cpu_cores": 8,
    "cpu_used_pct": 20.5,
    "mem_total_mb": 8192,
    "mem_free_mb": 5120,
    "disk_total_mb": 512000,
    "disk_free_mb": 204800,
    "docker_up": true,
    "guard_level": "Normal",
    "agent_version": "0.1.0",
    "last_heartbeat_at": 1798525757049
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| state | string | Joining, Online, Suspect, Offline, Draining 중 하나 |
| state_reason | string | 지금 상태가 된 이유 코드. 값은 6.2에 있다. Online이면 null |
| cpu_used_pct | number | 사용 중인 CPU. 0~100 |
| mem_free_mb, disk_free_mb | integer | 남은 메모리와 디스크(MB) |
| docker_up | boolean | Docker가 켜져 있는지 |
| guard_level | string | 보호 단계. Normal, Warn, BlockNew, Relocate. 보고 전이면 null |
| last_heartbeat_at | integer | 마지막 신호를 받은 시각(UTC 밀리초) |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | NODE4041 | 노드를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- Offline이면 마지막으로 받은 값을 준다.

### 2.6 노드 참여 승인

**POST /api/v1/nodes/{node_id}/approve**

- 목적: 승인 대기 중인 노드를 참여시킨다.

- 사용 상황: 노드 목록에서 승인 버튼을 눌렀을 때

- 관련 함수: UF-02-30

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| node_id | string | O | 노드 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "node_id": "n-b21c",
    "state": "Online"
  }
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | NODE4041 | 노드를 찾을 수 없습니다. |
| 409 | NODE4091 | 승인 대기 중인 노드가 아닙니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 승인되면 Controller가 Agent에 JoinDecision을 보낸다.

### 2.7 노드 참여 거부

**POST /api/v1/nodes/{node_id}/reject**

- 목적: 승인 대기 중인 노드의 참여를 거부한다.

- 사용 상황: 노드 목록에서 거부 버튼을 눌렀을 때

- 관련 함수: UF-02-31

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| node_id | string | O | 노드 ID |

Query String: 없음

Request Body

```json
{
  "reason": "모르는 PC입니다."
}
```

| 필드 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| reason | string | O | 거부 이유. PC 주인에게 보인다 |

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": null
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 400 | COMMON4001 | 요청 값이 올바르지 않습니다. |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | NODE4041 | 노드를 찾을 수 없습니다. |
| 409 | NODE4091 | 승인 대기 중인 노드가 아닙니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 거부한 노드는 목록에서 사라지고 이벤트에만 남는다.

- 거부된 노드가 같은 초대 코드로 다시 오면 거부 이유를 답한다. 새 초대 코드로 오면 새 요청으로 받는다.

### 2.8 이미지 미리 받기

**POST /api/v1/nodes/{node_id}/images**

- 목적: 배포 전에 노드가 이미지를 받아 두게 한다.

- 사용 상황: 데모 전에 C와 D에 백엔드 이미지를 받아 둘 때

- 관련 함수: UF-02-10

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| node_id | string | O | 노드 ID |

Query String: 없음

Request Body

```json
{
  "image": "nodeflow/demo-backend:1.0"
}
```

| 필드 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| image | string | O | 이미지 이름과 태그 |

#### Response

HTTP 202

```json
{
  "is_success": true,
  "code": "COMMON202",
  "message": "요청에 성공했습니다.",
  "result": {
    "command_id": "cmd-5510"
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| command_id | string | 명령 번호. 이미 받아 둔 이미지면 null |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 400 | SERVICE4001 | 이미지 이름 또는 태그 형식이 올바르지 않습니다. |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | NODE4041 | 노드를 찾을 수 없습니다. |
| 409 | NODE4092 | 지금 명령을 받을 수 없는 노드입니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 이미 받아 둔 이미지면 200으로 답하고 command_id는 null이다.

- 끝났는지는 명령 결과 조회로 확인한다.

## 3. 서비스와 컨테이너

### 3.1 서비스 등록

**POST /api/v1/clusters/{cluster_id}/services**

- 목적: 실행할 서비스를 등록한다. 아직 실행하지는 않는다.

- 사용 상황: 서비스 생성 화면에서 저장을 눌렀을 때

- 관련 함수: UF-02-19, UF-02-09

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String: 없음

Request Body

```json
{
  "name": "demo-backend",
  "image": "nodeflow/demo-backend:1.0",
  "env": {
    "LOG_LEVEL": "info"
  },
  "ports": [
    8080
  ],
  "cpu_millicores": 400,
  "mem_mb": 1024,
  "disk_mb": 2048,
  "replicas": 1,
  "single_instance": false
}
```

| 필드 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| name | string | O | 서비스 이름. 같은 클러스터 안에서 겹칠 수 없다 |
| image | string | O | 이미지 이름과 태그 |
| env | object | X | 환경변수. 기본값 {} |
| ports | integer\[\] | X | 컨테이너가 여는 포트. 기본값 \[\] |
| cpu_millicores | integer | O | 필요한 CPU. 1000이 코어 1개 |
| mem_mb | integer | O | 필요한 메모리(MB) |
| disk_mb | integer | X | 필요한 디스크(MB). 기본값 0 |
| replicas | integer | X | 띄울 개수. 기본값 1 |
| single_instance | boolean | X | 동시에 한 곳에서만 실행할지. 기본값 false. true면 replicas는 1 이하 |

#### Response

HTTP 201

```json
{
  "is_success": true,
  "code": "COMMON201",
  "message": "요청에 성공했습니다.",
  "result": {
    "service_id": "s-41aa",
    "state": "Pending"
  }
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 400 | COMMON4001 | 요청 값이 올바르지 않습니다. |
| 400 | SERVICE4001 | 이미지 이름 또는 태그 형식이 올바르지 않습니다. |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 409 | SERVICE4091 | 같은 이름의 서비스가 이미 있습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- SQL Router 주소는 Controller가 배포할 때 환경변수에 넣는다.

### 3.2 서비스 목록 조회

**GET /api/v1/clusters/{cluster_id}/services**

- 목적: 등록된 서비스와 상태를 가져온다.

- 사용 상황: 서비스 목록 화면을 열었을 때

- 관련 함수: UF-02-36

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "services": [
      {
        "service_id": "s-41aa",
        "name": "demo-backend",
        "state": "Healthy",
        "state_reason": null
      }
    ]
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| state | string | Pending, Healthy, Degraded, Recovering, ResourceLimited, Unavailable 중 하나 |
| state_reason | string | 지금 상태가 된 이유 코드. 값은 6.2에 있다. Healthy이면 null |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

### 3.3 서비스 상세 조회

**GET /api/v1/services/{service_id}**

- 목적: 서비스 정보와 컨테이너 목록을 가져온다.

- 사용 상황: 서비스 목록에서 하나를 눌렀을 때

- 관련 함수: UF-02-37

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| service_id | string | O | 서비스 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "service_id": "s-41aa",
    "name": "demo-backend",
    "image": "nodeflow/demo-backend:1.0",
    "env": {
      "LOG_LEVEL": "info"
    },
    "ports": [
      8080
    ],
    "cpu_millicores": 400,
    "mem_mb": 1024,
    "disk_mb": 2048,
    "replicas": 1,
    "single_instance": false,
    "state": "Healthy",
    "state_reason": null,
    "placement_policy": "resource",
    "containers": [
      {
        "container_id": "ct-8e02",
        "node_id": "n-d90e",
        "state": "Running",
        "health": "Healthy",
        "stale": false
      }
    ]
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| placement_policy | string | 배치 방식. 4월 데모는 항상 resource |
| containers | array | 지금 배치된 컨테이너. 값의 뜻은 컨테이너 상태 조회와 같다 |
| state_reason | string | 지금 상태가 된 이유 코드. 값은 6.2에 있다. Healthy이면 null |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | SERVICE4041 | 서비스를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

### 3.4 서비스 배포

**POST /api/v1/services/{service_id}/deploy**

- 목적: 노드를 골라 서비스를 실행한다.

- 사용 상황: 서비스 화면에서 배포 버튼을 눌렀을 때

- 관련 함수: UF-02-20

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| service_id | string | O | 서비스 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 202

```json
{
  "is_success": true,
  "code": "COMMON202",
  "message": "요청에 성공했습니다.",
  "result": {
    "deploy_id": "d-1f20"
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| deploy_id | string | 배포 작업 번호 |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | SERVICE4041 | 서비스를 찾을 수 없습니다. |
| 409 | SERVICE4092 | 이미 실행 중인 서비스입니다. |
| 409 | SERVICE4093 | 배포나 복구가 진행 중인 서비스입니다. 끝난 뒤 다시 시도해 주세요. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 응답은 배포를 시작했다는 뜻이다. 진행 상황은 이벤트로 받는다.

- 이미 배포 중이면 같은 deploy_id를 다시 준다. 버튼을 두 번 눌러도 한 번만 배포된다.

- 자원이 부족하면 에러가 아니라 서비스 상태가 ResourceLimited로 바뀐다.

- deploy_id는 장부의 deployment 테이블에 저장한다. 배포 도중 Controller가 다시 켜져도 이어서 한다.

- 운영자가 끈 컨테이너가 남아 있으면 SERVICE4092로 거절한다. 그 컨테이너를 먼저 시작하거나 삭제한다.

- 복구가 진행 중이면 SERVICE4093으로 거절한다. 같은 서비스를 두 작업이 동시에 띄우지 않게 하기 위해서다.

### 3.5 서비스 위치 조회

**GET /api/v1/services/{service_id}/locations**

- 목적: 요청을 받을 수 있는 정상 컨테이너의 위치를 가져온다.

- 사용 상황: 배치 위치 화면을 열었을 때

- 관련 함수: UF-02-22

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| service_id | string | O | 서비스 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "state": "Healthy",
    "route_version": 4,
    "targets": [
      {
        "container_id": "ct-8e02",
        "node_id": "n-d90e",
        "host_port": 31080
      }
    ]
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| route_version | integer | 주소 목록 번호. 바뀔 때마다 1씩 커진다 |
| targets | array | 정상(Healthy) 컨테이너만. 없으면 빈 배열 |
| host_port | integer | 그 PC에서 열린 포트 |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | SERVICE4041 | 서비스를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

### 3.6 컨테이너 상태 조회

**GET /api/v1/containers/{container_id}**

- 목적: 컨테이너 하나의 상태를 가져온다.

- 사용 상황: 컨테이너 목록에서 하나를 눌렀을 때

- 관련 함수: UF-02-14

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| container_id | string | O | 컨테이너 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "container_id": "ct-8e02",
    "node_id": "n-d90e",
    "state": "Running",
    "health": "Healthy",
    "stale": false
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| state | string | Creating, Running, Exited, Error 중 하나 |
| health | string | Unknown, Healthy, Unhealthy 중 하나 |
| stale | boolean | 노드가 Offline이라 마지막 상태를 보여 주는 것이면 true |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | CONTAINER4041 | 컨테이너를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

### 3.7 컨테이너 시작

**POST /api/v1/containers/{container_id}/start**

- 목적: 멈춘 컨테이너를 켠다.

- 사용 상황: 컨테이너 화면에서 시작을 눌렀을 때

- 관련 함수: UF-02-11

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| container_id | string | O | 컨테이너 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 202

```json
{
  "is_success": true,
  "code": "COMMON202",
  "message": "요청에 성공했습니다.",
  "result": {
    "command_id": "cmd-5510"
  }
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | CONTAINER4041 | 컨테이너를 찾을 수 없습니다. |
| 409 | NODE4092 | 지금 명령을 받을 수 없는 노드입니다. |
| 409 | SERVICE4093 | 배포나 복구가 진행 중인 서비스입니다. 끝난 뒤 다시 시도해 주세요. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

### 3.8 컨테이너 중지

**POST /api/v1/containers/{container_id}/stop**

- 목적: 컨테이너를 끈다.

- 사용 상황: 컨테이너 화면에서 중지를 눌렀을 때

- 관련 함수: UF-02-12

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| container_id | string | O | 컨테이너 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 202

```json
{
  "is_success": true,
  "code": "COMMON202",
  "message": "요청에 성공했습니다.",
  "result": {
    "command_id": "cmd-5510"
  }
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | CONTAINER4041 | 컨테이너를 찾을 수 없습니다. |
| 409 | NODE4092 | 지금 명령을 받을 수 없는 노드입니다. |
| 409 | SERVICE4093 | 배포나 복구가 진행 중인 서비스입니다. 끝난 뒤 다시 시도해 주세요. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 운영자가 끈 컨테이너는 자동으로 다시 켜지지 않는다.

- 서비스의 컨테이너를 모두 끄면 서비스는 Unavailable, 일부만 끄면 Degraded가 된다. 이유는 둘 다 stopped_by_operator다. Gateway 주소 목록에서도 뺀다.

- 끈 컨테이너는 그 노드가 꺼져도 다른 노드로 옮기지 않는다.

### 3.9 컨테이너 삭제

**DELETE /api/v1/containers/{container_id}**

- 목적: 멈춘 컨테이너를 지운다.

- 사용 상황: 컨테이너 화면에서 삭제를 눌렀을 때

- 관련 함수: UF-02-13

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| container_id | string | O | 컨테이너 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 202

```json
{
  "is_success": true,
  "code": "COMMON202",
  "message": "요청에 성공했습니다.",
  "result": {
    "command_id": "cmd-5510"
  }
}
```

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. |
| 404 | CONTAINER4041 | 컨테이너를 찾을 수 없습니다. |
| 409 | NODE4092 | 지금 명령을 받을 수 없는 노드입니다. |
| 409 | SERVICE4093 | 배포나 복구가 진행 중인 서비스입니다. 끝난 뒤 다시 시도해 주세요. |
| 409 | CONTAINER4091 | 실행 중인 컨테이너는 지울 수 없습니다. 먼저 중지해 주세요. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 실행 중이면 먼저 중지해야 한다.

- 컨테이너를 다 지우면 서비스는 Pending으로 돌아가고, 다시 배포할 수 있다.

### 3.10 명령 결과 조회

**GET /api/v1/commands/{command_id}**

- 목적: 시작, 중지, 삭제, 이미지 받기가 끝났는지 확인한다.

- 사용 상황: 202 응답을 받은 뒤 결과를 확인할 때

- 관련 함수: UF-02-33

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| command_id | string | O | 명령 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "command_id": "cmd-5510",
    "kind": "pull",
    "status": "Failed",
    "detail": "IMAGE_NOT_FOUND"
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| kind | string | pull, create, start, stop, restart, remove 중 하나 |
| status | string | Recorded, Sent, Done, Failed 중 하나 |
| detail | string | 실패한 이유. 없으면 null |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | COMMAND4041 | 명령을 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 명령이 실패해도 조회 자체는 성공이므로 200이다.

## 4. 샤드, 복구, 이벤트

### 4.1 샤드 목록 조회

**GET /api/v1/clusters/{cluster_id}/shards**

- 목적: 샤드별 리더와 복제본 위치를 가져온다.

- 사용 상황: 복제본 현황 화면을 열었을 때

- 관련 함수: UF-02-38

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "shards": [
      {
        "shard_id": "S1",
        "leader_node_id": "n-d90e",
        "replicas": [
          {
            "node_id": "n-a11f",
            "role": "Follower",
            "online": true
          },
          {
            "node_id": "n-b21c",
            "role": "Follower",
            "online": false
          },
          {
            "node_id": "n-d90e",
            "role": "Leader",
            "online": true
          }
        ],
        "online_count": 2,
        "state": "Degraded",
        "state_reason": "replica_short",
        "has_quorum": true
      }
    ]
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| leader_node_id | string | 리더가 있는 노드. 리더를 뽑는 중이면 null |
| online_count | integer | 살아 있는 복제본 수 |
| has_quorum | boolean | 복제본이 과반수 살아 있는지 |
| replicas\[\].role | string | Leader, Follower, Learner. Learner는 동기화 중인 복제본이라 online_count와 has_quorum에서 뺀다 |
| state | string | 분산 SQL이 마지막으로 알려 준 샤드 상태. Healthy(정상), Degraded(저하), Recovering(복구 중), ResourceLimited(자원 부족), Unavailable(이용 불가) |
| state_reason | string | 그 상태가 된 이유. Healthy면 null |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 샤드 상태의 이유 코드는 예시다. 윤진영이 정하는 코드를 그대로 쓴다.

### 4.2 샤드 상세 조회

**GET /api/v1/shards/{shard_id}**

- 목적: 샤드 하나의 리더와 복제본 위치를 가져온다.

- 사용 상황: 복제본 현황에서 샤드 하나를 눌렀을 때

- 관련 함수: UF-02-27

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| shard_id | string | O | 샤드 ID |

Query String: 없음

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "shard_id": "S1",
    "leader_node_id": "n-d90e",
    "replicas": [
      {
        "node_id": "n-a11f",
        "role": "Follower",
        "online": true
      },
      {
        "node_id": "n-b21c",
        "role": "Follower",
        "online": false
      },
      {
        "node_id": "n-d90e",
        "role": "Leader",
        "online": true
      }
    ],
    "online_count": 2,
    "state": "Degraded",
    "state_reason": "replica_short",
    "has_quorum": true
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| leader_node_id | string | 리더가 있는 노드. 리더를 뽑는 중이면 null |
| online_count | integer | 살아 있는 복제본 수 |
| has_quorum | boolean | 복제본이 과반수 살아 있는지 |
| replicas\[\].role | string | Leader, Follower, Learner. Learner는 동기화 중인 복제본이라 online_count와 has_quorum에서 뺀다 |
| state | string | 분산 SQL이 마지막으로 알려 준 샤드 상태. Healthy(정상), Degraded(저하), Recovering(복구 중), ResourceLimited(자원 부족), Unavailable(이용 불가) |
| state_reason | string | 그 상태가 된 이유. Healthy면 null |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | SHARD4041 | 샤드를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 샤드 상태의 이유 코드는 예시다. 윤진영이 정하는 코드를 그대로 쓴다.

### 4.3 복구 기록 조회

**GET /api/v1/clusters/{cluster_id}/recoveries**

- 목적: 장애 이력과 지금 진행 중인 복구를 가져온다.

- 사용 상황: 장애 이력 화면이나 복구 진행 화면을 열었을 때

- 관련 함수: UF-02-34

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| service_id | string | X | 이 서비스의 복구만 볼 때 |

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "recoveries": [
      {
        "recovery_id": "r-77",
        "service_id": "s-41aa",
        "failed_node_id": "n-b21c",
        "kind": "node_failure",
        "status": "Succeeded",
        "retry_count": 0,
        "reason": null,
        "old_container_id": "ct-2b19",
        "new_container_id": "ct-8e02",
        "new_node_id": "n-d90e",
        "detected_at": 1798525757049,
        "quorum_at": 1798525757249,
        "released_at": 1798525757249,
        "placed_at": 1798525757449,
        "started_at": 1798525760449,
        "healthy_at": 1798525778449,
        "switched_at": 1798525778949
      }
    ]
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| kind | string | node_failure(노드 장애), shutdown(정상 종료), container_exit(컨테이너 종료) |
| status | string | Running, Succeeded, Failed 중 하나 |
| retry_count | integer | 재시도 횟수. 최대 2 |
| new_node_id | string | 복구가 고른 새 노드. 이 복구의 마지막 node_selected 이벤트에서 찾는다. 다른 노드로 옮기지 않았으면 null |
| detected_at ~ switched_at | integer | 감지, 정족수, 옛 실행 종료, 대상 선정, 시작, 상태 확인, 전환 시각(UTC 밀리초). 아직 안 한 단계는 null |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 최근 것부터 준다.

### 4.4 이벤트 목록 조회

**GET /api/v1/clusters/{cluster_id}/events**

- 목적: 지난 이벤트를 시간순으로 가져온다.

- 사용 상황: 이벤트 타임라인 화면을 열었을 때

- 관련 함수: UF-02-35

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| since_seq | integer | X | 마지막으로 받은 event_id. 그다음 것부터 준다. 안 보내면 가장 최근 size개를 시간순으로 준다. 처음부터 보려면 0 |
| size | integer | X | 가져올 개수. 기본값 50, 최대 200 |
| kind | string | X | 이 이름의 이벤트만 가져온다. 값은 6.1에 있다. 안 보내면 전체 |

Request Body: 불필요

#### Response

HTTP 200

```json
{
  "is_success": true,
  "code": "COMMON200",
  "message": "요청에 성공했습니다.",
  "result": {
    "events": [
      {
        "event_id": 121,
        "created_at": 1798525757049,
        "target_type": "node",
        "target_id": "n-b21c",
        "kind": "node_state_changed",
        "old_state": "Suspect",
        "new_state": "Offline",
        "reason": "failure",
        "detail": {}
      }
    ],
    "next_seq": 121,
    "has_next": false
  }
}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| event_id | integer | 이벤트 번호. 뒤에 생긴 것일수록 크다 |
| target_type | string | node, service, container, shard 중 하나 |
| reason | string | 바뀐 이유 코드. 값은 6.2에 있다. 없으면 null |
| detail | object | 추가 내용. 이벤트마다 다르며 6.1에 있다. 없으면 빈 객체 {} |
| next_seq | integer | 다음 조회 때 since_seq로 보낼 값 |
| has_next | boolean | 더 가져올 것이 있는지 |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 400 | COMMON4001 | 요청 값이 올바르지 않습니다. |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

### 4.5 실시간 이벤트 받기

**GET /api/v1/clusters/{cluster_id}/events/stream**

- 목적: 새 이벤트를 실시간으로 받는다.

- 사용 상황: 로그인한 뒤 앱이 켜져 있는 동안 계속

- 관련 함수: SF-02-68

#### Request

Path Variable

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| cluster_id | string | O | 클러스터 ID |

Query String

| 이름 | 타입 | 필수 | 설명 |
| --- | --- | --- | --- |
| since_seq | integer | X | 마지막으로 받은 event_id. 그다음 것부터 준다. 안 보내면 연결한 뒤 새로 생기는 것만 준다 |

Request Body: 불필요

#### Response

```text
id: 121
event: node_state_changed
data: {"event_id": 121, "created_at": 1798525757049, "target_type": "node", "target_id": "n-b21c", "kind": "node_state_changed", "old_state": "Suspect", "new_state": "Offline", "reason": "failure", "detail": {}}
```

| 필드 | 타입 | 설명 |
| --- | --- | --- |
| event_id | integer | 이벤트 번호. 뒤에 생긴 것일수록 크다 |
| target_type | string | node, service, container, shard 중 하나 |
| reason | string | 바뀐 이유 코드. 값은 6.2에 있다. 없으면 null |
| detail | object | 추가 내용. 이벤트마다 다르며 6.1에 있다. 없으면 빈 객체 {} |

#### Error Code

| HTTP | Code | 설명 |
| --- | --- | --- |
| 400 | COMMON4001 | 요청 값이 올바르지 않습니다. |
| 401 | AUTH4011 | 로그인이 필요합니다. |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. |

#### 참고 사항

- 연결을 끊지 않고 이벤트가 생길 때마다 보낸다(SSE). 그래서 공통 응답 형식을 쓰지 않는다.

- 끊기면 마지막 event_id를 since_seq에 넣어 다시 연결한다.

- 앱을 처음 켤 때는 이벤트 목록을 먼저 조회하고, 받은 next_seq를 since_seq로 보낸다. 그러면 빠지는 이벤트가 없고 지난 알림도 다시 뜨지 않는다.

- 브라우저의 기본 EventSource는 Authorization 헤더를 넣을 수 없으므로 앱에서는 fetch로 받는다.

## 5. 에러 코드 전체

AUTH로 시작하는 두 개는 Gateway가, 나머지는 Controller가 답한다.

| HTTP | Code | 메시지 | 쓰는 API |
| --- | --- | --- | --- |
| 400 | COMMON4001 | 요청 값이 올바르지 않습니다. | 클러스터 생성, 초대 코드 발급, 노드 참여 거부, 서비스 등록, 이벤트 목록 조회, 실시간 이벤트 받기 |
| 400 | SERVICE4001 | 이미지 이름 또는 태그 형식이 올바르지 않습니다. | 이미지 미리 받기, 서비스 등록 |
| 401 | AUTH4011 | 로그인이 필요합니다. | 전체 |
| 403 | AUTH4031 | 이 작업을 할 권한이 없습니다. | POST, DELETE 전체 |
| 404 | CLUSTER4041 | 클러스터를 찾을 수 없습니다. | 초대 코드 발급, 노드 목록 조회, 서비스 등록, 서비스 목록 조회, 샤드 목록 조회, 복구 기록 조회, 이벤트 목록 조회, 실시간 이벤트 받기 |
| 404 | NODE4041 | 노드를 찾을 수 없습니다. | 노드 상세 조회, 노드 참여 승인, 노드 참여 거부, 이미지 미리 받기 |
| 404 | SERVICE4041 | 서비스를 찾을 수 없습니다. | 서비스 상세 조회, 서비스 배포, 서비스 위치 조회 |
| 404 | CONTAINER4041 | 컨테이너를 찾을 수 없습니다. | 컨테이너 상태 조회, 컨테이너 시작, 컨테이너 중지, 컨테이너 삭제 |
| 404 | COMMAND4041 | 명령을 찾을 수 없습니다. | 명령 결과 조회 |
| 404 | SHARD4041 | 샤드를 찾을 수 없습니다. | 샤드 상세 조회 |
| 409 | CLUSTER4091 | 같은 이름의 클러스터가 이미 있습니다. | 클러스터 생성 |
| 409 | NODE4091 | 승인 대기 중인 노드가 아닙니다. | 노드 참여 승인, 노드 참여 거부 |
| 409 | NODE4092 | 지금 명령을 받을 수 없는 노드입니다. | 이미지 미리 받기, 컨테이너 시작, 컨테이너 중지, 컨테이너 삭제 |
| 409 | SERVICE4091 | 같은 이름의 서비스가 이미 있습니다. | 서비스 등록 |
| 409 | SERVICE4092 | 이미 실행 중인 서비스입니다. | 서비스 배포 |
| 409 | SERVICE4093 | 배포나 복구가 진행 중인 서비스입니다. 끝난 뒤 다시 시도해 주세요. | 서비스 배포, 컨테이너 시작, 컨테이너 중지, 컨테이너 삭제 |
| 409 | CONTAINER4091 | 실행 중인 컨테이너는 지울 수 없습니다. 먼저 중지해 주세요. | 컨테이너 삭제 |
| 500 | COMMON5001 | 서버 내부 오류가 발생했습니다. | 전체 |
| 503 | COMMON5031 | Controller가 켜지는 중입니다. 잠시 뒤 다시 시도해 주세요. | 전체 |

## 6. 이벤트와 이유 목록

이벤트 이름과 이유 코드는 아래 목록에 있는 것만 쓴다.

### 6.1 이벤트 이름(kind)

| kind | 언제 | 대상 | detail에 담는 것 |
| --- | --- | --- | --- |
| node_join_requested | 새 PC가 참여를 요청함 | node | 없음 |
| node_rejected | 관리자가 참여를 거부함 | node | token_id, message |
| node_state_changed | 노드 상태가 바뀜 | node | 없음 |
| node_impact_found | 꺼진 노드의 영향 범위를 찾음 | node | services, shards, recovery_ids |
| service_registered | 서비스를 등록함 | service | 없음 |
| service_state_changed | 서비스 상태가 바뀜 | service | ResourceLimited일 때 PC별 이유 |
| deployment_started | 배포를 시작함 | service | deploy_id |
| deployment_finished | 배포가 끝남(Succeeded, Failed) | service | deploy_id |
| recovery_started | 복구를 시작함 | service | recovery_id |
| recovery_finished | 복구가 끝남(Succeeded, Failed) | service | recovery_id |
| quorum_checked | 정족수를 확인함 | service | 샤드별 online_count, total |
| execution_released | 옛 실행이 끝난 것을 확인함 | container | 없음 |
| node_selected | 올릴 노드를 고름 | service | node_id, score, recovery_id 또는 deploy_id |
| container_state_changed | 컨테이너 상태가 바뀜 | container | 없음 |
| container_health_changed | 상태 확인 결과가 바뀜 | container | 없음 |
| container_removed | 컨테이너를 지움 | container | node_id |
| route_switched | Gateway가 새 주소로 바꿈 | service | route_version |
| command_failed | 명령이 실패함 | node | command_id |
| shard_leader_changed | 샤드 리더가 바뀜 | shard | leader_node_id, term |
| shard_replicas_changed | 켜진 복제본 수가 바뀜 | shard | online_count, total |
| shard_state_changed | 샤드 상태가 바뀜 | shard | 없음 |

### 6.2 이유 코드(state_reason, reason)

이유는 항상 아래 코드로 적는다. 사람이 쓴 문장은 detail의 message에 넣는다.

| 어디에 | 상태 | 코드 |
| --- | --- | --- |
| 노드 | Online | approved, heartbeat_resumed, rejoined |
| 노드 | Suspect | heartbeat_missed, controller_restarted |
| 노드 | Offline | failure(장애), shutdown(정상 종료) |
| 노드 참여 거부 | 없음 | rejected_by_admin |
| 서비스 | Pending | deploying, containers_removed. 처음 등록했을 때는 null |
| 서비스 | Healthy | deployed, recovered, operator_started |
| 서비스 | Degraded | replica_short, stopped_by_operator |
| 서비스 | Recovering | node_failure, shutdown, container_exit |
| 서비스 | ResourceLimited | no_candidate, retry_exceeded |
| 서비스 | Unavailable | quorum_lost, stopped_by_operator |
| 복구 | Failed | quorum_lost, no_candidate, retry_exceeded |
| 명령 실패 | 없음 | CommandResult의 reason과 같다 |
| 샤드 | Healthy 외 4개 | 윤진영이 정하는 코드를 그대로 쓴다. 제안: replica_short, catching_up, storage_low, quorum_lost |

Online과 Healthy의 이유는 이벤트에만 적는다. 노드와 서비스 조회의 state_reason은 null이다.

### 6.3 알림을 띄울 이벤트

- **띄운다:** 노드가 failure로 Offline이 됨, 서비스가 ResourceLimited가 됨, quorum_lost로 Unavailable이 됨, 복구가 Failed로 끝남

- **안 띄운다:** shutdown(정상 종료), stopped_by_operator(운영자가 끔). 타임라인에만 보여 준다.
