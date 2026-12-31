# Controller 설계 문서 (김찬결)

Controller, Container Orchestrator, Scheduler, 장애 복구의 설계 문서입니다. 번호 순서대로 읽으면 됩니다.

| 파일 | 내용 |
| :--- | :--- |
| [01_요구사항명세.md](01_요구사항명세.md) | 만들 함수 목록과 인수 기준 |
| [02_ERD_데이터모델.md](02_ERD_데이터모델.md) | Controller가 저장하는 테이블 |
| [03_스케줄링_순서도.md](03_스케줄링_순서도.md) | 서비스를 실행할 PC를 고르는 순서 |
| [04_장애복구_순서도.md](04_장애복구_순서도.md) | PC가 꺼졌을 때 복구하는 순서 |
| [05_API_명세.md](05_API_명세.md) | 다른 모듈, 관리자 앱과 주고받는 요청과 응답 |
| [06_상세설계서.md](06_상세설계서.md) | Controller 안의 부품과 맡는 일 |
| [nodeflow.proto](nodeflow.proto) | 모듈 사이 메시지 정의. API 명세와 다르면 이 파일이 기준 |
| [nodeflow_controller_schema.sql](nodeflow_controller_schema.sql) | ERD를 옮긴 SQLite 테이블 정의 |

다른 담당 영역과 맞닿는 규칙 중에는 아직 담당자의 확인을 받지 않은 것이 있습니다.
