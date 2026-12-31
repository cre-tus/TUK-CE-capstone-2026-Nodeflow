-- NodeFlow Controller 장부 (SQLite). 시각은 모두 UTC 밀리초(INTEGER).
-- 연결할 때마다 실행: PRAGMA foreign_keys = ON;

CREATE TABLE cluster (
  cluster_id       TEXT PRIMARY KEY,
  name             TEXT NOT NULL UNIQUE CHECK (length(trim(name)) > 0),
  placement_policy TEXT NOT NULL DEFAULT 'resource'
                   CHECK (placement_policy IN ('round_robin','resource','integrated')),
  config_json      TEXT NOT NULL DEFAULT '{}',
  created_at       INTEGER NOT NULL
);

CREATE TABLE invite_token (
  token_id   TEXT PRIMARY KEY,
  cluster_id TEXT NOT NULL REFERENCES cluster(cluster_id),
  token_hash TEXT NOT NULL UNIQUE,          -- 원문은 저장하지 않는다
  expires_at INTEGER NOT NULL,
  max_uses   INTEGER NOT NULL CHECK (max_uses > 0),
  used_count INTEGER NOT NULL DEFAULT 0 CHECK (used_count BETWEEN 0 AND max_uses),
  created_at INTEGER NOT NULL
);

CREATE TABLE node (
  node_id           TEXT PRIMARY KEY,        -- Agent가 처음 실행할 때 만든 값
  cluster_id        TEXT NOT NULL REFERENCES cluster(cluster_id),
  token_id          TEXT REFERENCES invite_token(token_id),
  name              TEXT NOT NULL,
  public_key        TEXT NOT NULL UNIQUE,
  state             TEXT NOT NULL DEFAULT 'Joining'
                    CHECK (state IN ('Joining','Online','Suspect','Offline','Draining','Left')),
  state_reason      TEXT,                    -- 이유 코드. 목록은 API 명세의 '이벤트와 이유 목록'
  state_changed_at  INTEGER NOT NULL,
  approved_at       INTEGER,
  last_heartbeat_at INTEGER,
  cpu_cores         INTEGER,
  mem_total_mb      INTEGER,
  disk_total_mb     INTEGER,
  cpu_used_pct      REAL,
  mem_free_mb       INTEGER,
  disk_free_mb      INTEGER,
  docker_up         INTEGER NOT NULL DEFAULT 0 CHECK (docker_up IN (0,1)),
  guard_level       TEXT CHECK (guard_level IN ('Normal','Warn','BlockNew','Relocate')), -- Agent가 보고
  agent_version     TEXT,
  CHECK (state = 'Joining' OR approved_at IS NOT NULL)
);
CREATE INDEX idx_node_cluster_state ON node(cluster_id, state);

CREATE TABLE service (
  service_id      TEXT PRIMARY KEY,
  cluster_id      TEXT NOT NULL REFERENCES cluster(cluster_id),
  name            TEXT NOT NULL,
  image           TEXT NOT NULL,
  env_json        TEXT NOT NULL DEFAULT '{}',
  ports_json      TEXT NOT NULL DEFAULT '[]',
  cpu_millicores  INTEGER NOT NULL CHECK (cpu_millicores > 0),
  mem_mb          INTEGER NOT NULL CHECK (mem_mb > 0),
  disk_mb         INTEGER NOT NULL DEFAULT 0 CHECK (disk_mb >= 0),
  replicas        INTEGER NOT NULL DEFAULT 1 CHECK (replicas >= 0),
  single_instance INTEGER NOT NULL DEFAULT 0 CHECK (single_instance IN (0,1)),
  state           TEXT NOT NULL DEFAULT 'Pending'
                  CHECK (state IN ('Pending','Healthy','Degraded','Recovering','ResourceLimited','Unavailable')),
  state_reason    TEXT,                      -- 이유 코드. 예: no_candidate, stopped_by_operator
  route_version   INTEGER NOT NULL DEFAULT 0 CHECK (route_version >= 0), -- Gateway에 보낸 주소 목록 번호, 바뀔 때마다 +1
  created_at      INTEGER NOT NULL,
  UNIQUE (cluster_id, name),
  CHECK (single_instance = 0 OR replicas <= 1)
);

CREATE TABLE container (
  container_id  TEXT PRIMARY KEY,            -- Controller가 만든 값
  docker_id     TEXT,                        -- Docker가 돌려준 값, 생성 전에는 NULL
  service_id    TEXT NOT NULL REFERENCES service(service_id),
  node_id       TEXT NOT NULL REFERENCES node(node_id),
  state         TEXT NOT NULL DEFAULT 'Creating'
                CHECK (state IN ('Creating','Running','Exited','Error')),
  desired_state TEXT NOT NULL DEFAULT 'Running'
                CHECK (desired_state IN ('Running','Stopped')),  -- Stopped면 꺼져도 자동 재시작하지 않는다
  health        TEXT NOT NULL DEFAULT 'Unknown'
                CHECK (health IN ('Unknown','Healthy','Unhealthy')),
  is_current    INTEGER NOT NULL DEFAULT 1 CHECK (is_current IN (0,1)), -- 0 = 옮긴 뒤 정리 대상
  released_at   INTEGER,                     -- 실행 권한 회수를 확인한 시각
  restart_count INTEGER NOT NULL DEFAULT 0 CHECK (restart_count >= 0), -- restart_window_at 이후 다시 켠 횟수
  restart_window_at INTEGER,                 -- 세기 시작한 시각. 5분이 지나면 새로 센다
  last_restart_at INTEGER,
  created_at    INTEGER NOT NULL,
  UNIQUE (container_id, node_id)
);
CREATE INDEX idx_container_node ON container(node_id, is_current);
CREATE INDEX idx_container_service ON container(service_id, is_current);

CREATE TABLE port_mapping (
  node_id        TEXT NOT NULL REFERENCES node(node_id),
  host_port      INTEGER NOT NULL CHECK (host_port BETWEEN 1 AND 65535),
  container_id   TEXT NOT NULL,
  container_port INTEGER NOT NULL CHECK (container_port BETWEEN 1 AND 65535),
  PRIMARY KEY (node_id, host_port),
  UNIQUE (container_id, container_port),
  -- 컨테이너가 실제로 있는 노드의 포트만 등록할 수 있다
  FOREIGN KEY (container_id, node_id) REFERENCES container(container_id, node_id) ON DELETE CASCADE
);

-- 노드가 미리 받아 둔 이미지 (UF-02-10)
CREATE TABLE node_image (
  node_id   TEXT NOT NULL REFERENCES node(node_id) ON DELETE CASCADE,
  image     TEXT NOT NULL,
  pulled_at INTEGER NOT NULL,
  PRIMARY KEY (node_id, image)
);

CREATE TABLE command (
  command_id   TEXT PRIMARY KEY,
  node_id      TEXT NOT NULL REFERENCES node(node_id),
  container_id TEXT REFERENCES container(container_id) ON DELETE SET NULL,
  kind         TEXT NOT NULL CHECK (kind IN ('pull','create','start','stop','restart','remove')),
  payload_json TEXT NOT NULL DEFAULT '{}',
  status       TEXT NOT NULL DEFAULT 'Recorded'
               CHECK (status IN ('Recorded','Sent','Done','Failed')),
  detail       TEXT,
  created_at   INTEGER NOT NULL,
  finished_at  INTEGER
);
CREATE INDEX idx_command_node ON command(node_id, status);

-- 처음 배포 한 번의 기록. 장애 복구는 recovery에 적는다
CREATE TABLE deployment (
  deploy_id        TEXT PRIMARY KEY,
  service_id       TEXT NOT NULL REFERENCES service(service_id),
  status           TEXT NOT NULL DEFAULT 'Running'
                   CHECK (status IN ('Running','Succeeded','Failed')),
  retry_count      INTEGER NOT NULL DEFAULT 0 CHECK (retry_count BETWEEN 0 AND 2),
  tried_nodes_json TEXT NOT NULL DEFAULT '[]',  -- 이번 배포에서 거절하거나 실패한 노드 ID 목록
  reason           TEXT,                        -- 실패 이유 코드
  created_at       INTEGER NOT NULL,
  finished_at      INTEGER
);
-- 배포 버튼을 두 번 눌러도 한 서비스의 배포는 하나만 진행한다
CREATE UNIQUE INDEX uq_deployment_running ON deployment(service_id) WHERE status = 'Running';

CREATE TABLE recovery (
  recovery_id      TEXT PRIMARY KEY,
  service_id       TEXT NOT NULL REFERENCES service(service_id),
  failed_node_id   TEXT NOT NULL REFERENCES node(node_id),  -- 문제가 생긴 노드
  kind             TEXT NOT NULL DEFAULT 'node_failure'
                   CHECK (kind IN ('node_failure','shutdown','container_exit')),
  old_container_id TEXT REFERENCES container(container_id) ON DELETE SET NULL,
  new_container_id TEXT REFERENCES container(container_id) ON DELETE SET NULL,
  status           TEXT NOT NULL DEFAULT 'Running'
                   CHECK (status IN ('Running','Succeeded','Failed')),
  retry_count      INTEGER NOT NULL DEFAULT 0 CHECK (retry_count BETWEEN 0 AND 2),
  tried_nodes_json TEXT NOT NULL DEFAULT '[]',  -- 이번 복구에서 실패한 노드 ID 목록. 다시 고를 때 뺀다
  reason           TEXT,
  detected_at      INTEGER NOT NULL,
  quorum_at        INTEGER,
  released_at      INTEGER,
  placed_at        INTEGER,
  started_at       INTEGER,
  healthy_at       INTEGER,
  switched_at      INTEGER
);
-- 같은 컨테이너의 복구 작업이 동시에 두 개 생기지 않게 한다
CREATE UNIQUE INDEX uq_recovery_running ON recovery(old_container_id) WHERE status = 'Running';

CREATE TABLE event (
  event_id     INTEGER PRIMARY KEY AUTOINCREMENT,
  cluster_id   TEXT NOT NULL REFERENCES cluster(cluster_id),
  target_type  TEXT NOT NULL CHECK (target_type IN ('node','service','container','shard')),
  target_id    TEXT NOT NULL,                -- 대상이 삭제돼도 기록은 남도록 FK를 걸지 않는다
  kind         TEXT NOT NULL,                -- 이벤트 이름. 목록은 API 명세의 '이벤트와 이유 목록'
  old_state    TEXT,
  new_state    TEXT,
  reason       TEXT,                         -- 이유 코드
  detail_json  TEXT NOT NULL DEFAULT '{}',   -- 영향받은 서비스와 샤드, 고른 노드와 점수, 거부 사유 등
  created_at   INTEGER NOT NULL
);
CREATE INDEX idx_event_target ON event(target_type, target_id, kind); -- 거부 기록 찾기
CREATE INDEX idx_event_time ON event(cluster_id, created_at);

-- 샤드 정보의 원본은 윤진영 파트(Raft)다. Controller는 배치와 복구 판단용 사본만 둔다.
-- (term, revision)이 저장된 값보다 작은 보고는 늦게 온 옛 보고이므로 버린다.
CREATE TABLE shard (
  shard_id     TEXT PRIMARY KEY,
  cluster_id   TEXT NOT NULL REFERENCES cluster(cluster_id),
  state        TEXT NOT NULL                 -- 윤진영 SF-53의 정상·저하·복구 중·자원 부족·이용 불가
               CHECK (state IN ('Healthy','Degraded','Recovering','ResourceLimited','Unavailable')),
  state_reason TEXT,
  term         INTEGER NOT NULL CHECK (term >= 0),      -- 리더를 새로 뽑을 때마다 커진다
  revision     INTEGER NOT NULL CHECK (revision >= 0),  -- 샤드 정보가 바뀔 때마다 커진다
  updated_at   INTEGER NOT NULL
);

CREATE TABLE shard_replica (
  shard_id   TEXT NOT NULL REFERENCES shard(shard_id) ON DELETE CASCADE,
  node_id    TEXT NOT NULL REFERENCES node(node_id),
  role       TEXT NOT NULL CHECK (role IN ('Leader','Follower','Learner')), -- Learner는 투표하지 않아 정족수에서 뺀다
  PRIMARY KEY (shard_id, node_id)
);
CREATE UNIQUE INDEX uq_shard_leader ON shard_replica(shard_id) WHERE role = 'Leader';
