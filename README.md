# 아멘모아 (AmenMoa)

함께 모으는 기도 — 기도 제목을 나누고, 서로를 위해 기도하고, 기도 시간을 기록하는 소셜 기도 앱입니다.

*A social prayer app for sharing prayer topics, praying for one another, and tracking prayer time.*

## 주요 기능 / Features

- 기도 피드: 기도 제목 공유, 댓글·답글, 하트, 멘션
- 기도방/모임: 초대 링크, 실시간 기도방, 그룹 공지
- 기도 기록: 기도 타이머, 기록 캘린더, 상호 기도 캘린더
- 알림: 웹 푸시, 기도 알림 설정, 팔로우
- 인증: 이메일 가입/인증, 소셜 로그인(Apple/Google/Kakao/LINE), Supabase ↔ Spring 자체 인증 전환
- 다국어: 한국어/영어/일본어

## 시스템 구성도 / System Architecture

```mermaid
flowchart TB
    subgraph Client["클라이언트 / Client"]
        FL["Flutter App<br/>iOS · Android · Web"]
        LA["iOS Live Activity<br/>Prayer Timer Widget (Swift)"]
        FL --- LA
    end

    subgraph Backend["백엔드 / Backend (amenmoa_back)"]
        API["Kotlin · Spring Boot 4.1<br/>Spring Security (OAuth2) · JPA"]
        FW["Flyway Migrations<br/>V1–V36"]
        API --- FW
    end

    subgraph Data["데이터 / Data"]
        MY[("MySQL 8.4")]
        RD[("Redis")]
        SB["Supabase<br/>Auth"]
    end

    subgraph Infra["인프라 / Infrastructure (moa-gitops)"]
        GH["GitHub Actions<br/>CI: Backend · Flutter · iOS"]
        DK["Docker Images"]
        AR["Argo CD<br/>GitOps Sync"]
        K8["Kubernetes<br/>Kustomize base/overlay<br/>dev · stg · prod"]
        CM["cert-manager<br/>Let's Encrypt"]
        GH --> DK --> AR --> K8
        CM --- K8
    end

    FL -->|"REST API"| API
    FL -->|"Auth"| SB
    API --> MY
    API --> RD
    API -->|"JWT 검증"| SB
    K8 -.->|"배포 / Deploy"| API
    K8 -.->|"배포 / Deploy"| FL
```

## 기술 스택 / Tech Stack

| 영역 | 기술 |
| --- | --- |
| 프론트엔드 | Flutter (iOS/Android/Web), iOS Live Activity 위젯(Swift) |
| 백엔드 | Kotlin, Spring Boot 4.1, Spring Security(OAuth2), JPA, Flyway |
| 데이터 | MySQL 8.4, Redis, Supabase |
| 인프라 | Docker, Kubernetes, Argo CD(GitOps), cert-manager, GitHub Actions |
| 테스트 | JUnit 5, Testcontainers(MySQL/Redis), Flutter test |

## 아키텍처 / Architecture

- 프론트엔드: feature 단위 구조(auth, prayer_feed, prayer_topics, groups, profile), data/domain/presentation 계층 분리
- 백엔드: 도메인 중심 패키지 구조, Flyway 마이그레이션으로 스키마 버전 관리
- 배포: moa-gitops 저장소에서 Kustomize base/overlay로 환경 분리, Argo CD로 동기화
- CI: GitHub Actions로 백엔드/Flutter/iOS 빌드·테스트 자동화

## 개발 방식 / Development Approach

AI 코딩 도구(Codex, Antigravity)를 페어 프로그래밍 파트너로 활용해 개발했습니다.
아키텍처 설계, 기술 선택, 코드 리뷰와 검증은 직접 담당했습니다.

*Built with AI coding tools (Codex, Antigravity) as pair-programming partners.
Architecture, technology choices, code review, and verification were done by me.*
