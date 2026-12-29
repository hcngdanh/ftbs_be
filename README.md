# ftbs-be

Backend hệ thống đặt vé máy bay. Yêu cầu nghiệp vụ: [`.docs/PRD.md`](.docs/PRD.md).

Spring Boot 4.2, Java 25, PostgreSQL 17, Redis 7, Flyway, Spring Data JPA.

## Chạy local

1. Copy `.env.example` thành `.env` (đã gitignore) và điền `DB_PASSWORD`.
2. Bật PostgreSQL và Redis:
   ```bash
   docker compose up -d
   ```
3. Chạy app (Flyway tự chạy migration khi khởi động):
   ```bash
   ./mvnw spring-boot:run      # PowerShell: .\mvnw.cmd spring-boot:run
   ```

Test dùng Testcontainers (PostgreSQL thật), cần Docker đang chạy:

```bash
./mvnw test
```

## Cấu trúc

```
com.ftbs
├── FtbsApplication
└── common      # ApiPaths, ErrorCode, BusinessException, GlobalExceptionHandler (ProblemDetail), WebConfig
```

Mỗi module nghiệp vụ là một package riêng dưới `com.ftbs` (ví dụ `com.ftbs.booking`).

## Database

Schema quản lý bằng Flyway trong `src/main/resources/db/migration` (hiện chưa có migration nào).

- Đổi schema: tạo file `V<n>__mo_ta.sql` mới, không sửa file đã chạy.
- Hibernate chạy ở chế độ `validate`, nên entity phải khớp với migration.
- Reset DB local: `docker compose down -v && docker compose up -d`.

## API

| Method | URL | Mô tả |
| --- | --- | --- |
| GET | `/actuator/health` | Health check (gồm DB và Redis) |

Lỗi trả về dạng ProblemDetail (RFC 9457) có trường `code` (`VALIDATION_FAILED`, `NOT_FOUND`, `CONFLICT`).
